/*
 * Ren'Py for iOS 5 and later: the shell.
 *
 * main() hands the process to SDL (SDL_RunApp: UIApplicationMain and SDL's
 * app delegate), which calls SDL_main on the main thread once the app has
 * finished launching. SDL_main finds the app's directories, starts the
 * interpreter with Ren'Py's modules built in, and runs ios_main.py, which
 * gets the writable copies ready and runs renpy.py, as renpy-w10m's shell
 * does on Windows 10 Mobile.
 *
 * Directories:
 *
 *   the bundle   read-only: the interpreter's library (lib/python3.12),
 *                Ren'Py (renpy.pyc, renpy/), the launcher and the games
 *                that come with the app
 *   RENPY_IOS_DATA
 *                Documents/RenPy: saves, logs, the writable copies of
 *                renpy/common and of the games, and games/, where a game
 *                copied onto the device (iTunes file sharing, a file
 *                manager) is found by the launcher. An app installed from
 *                a deb into /Applications has /var/mobile as its home, so
 *                that is /var/mobile/Documents/RenPy; an app from an ipa
 *                has its own Documents.
 *
 * _renpy_ios is the module the Python side asks the system through (see
 * the method table below). renpy-ios.log in the data directory holds what
 * the shell and ios_main.py say, a line at a time.
 */

#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>

#include <Python.h>
#define SDL_MAIN_HANDLED
#include <SDL3/SDL.h>
#include <SDL3/SDL_main.h>

#include <dlfcn.h>
#include <execinfo.h>
#include <mach/mach.h>
#include <malloc/malloc.h>
#include <pthread.h>
#include <signal.h>
#include <stdarg.h>
#include <stdio.h>
#include <sys/sysctl.h>
#include <sys/time.h>
#include <fcntl.h>
#include <sys/param.h>
#include <unistd.h>

void renpy_ios_init_modules(void);

static NSString *g_bundle;
static NSString *g_data;
static NSString *g_version;
static FILE *g_log;
static pthread_mutex_t g_log_lock = PTHREAD_MUTEX_INITIALIZER;

/* Writes a line to renpy-ios.log (and the system log), stamped. */
static void Log(const char *fmt, ...)
{
    char text[2048];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(text, sizeof(text), fmt, ap);
    va_end(ap);

    struct timeval tv;
    gettimeofday(&tv, NULL);
    struct tm tm;
    localtime_r(&tv.tv_sec, &tm);

    pthread_mutex_lock(&g_log_lock);
    if (g_log) {
        fprintf(g_log, "%02d:%02d:%02d.%03d %s\n", tm.tm_hour, tm.tm_min, tm.tm_sec, (int)(tv.tv_usec / 1000), text);
        fflush(g_log);
    }
    pthread_mutex_unlock(&g_log_lock);
    NSLog(@"RenPy: %s", text);
}

/* ---------------------------------------------------------------------------
 * What ends the app goes to renpy-ios.log too, with where it was: iOS's own
 * crash reports are hard to get off a device, and iOS 6 often loses them.
 * An address is given as the library and the offset in it, which atos or
 * the build's dSYM turn into a name. The signal is raised again after, so
 * that iOS still writes its report. The log's lock is not taken: whoever
 * holds it may be what crashed.
 */

static void LogStack(void *const *stack, int count)
{
    for (int i = 0; i < count; i++) {
        Dl_info info;
        if (dladdr(stack[i], &info) && info.dli_fname) {
            const char *name = strrchr(info.dli_fname, '/');
            fprintf(g_log, "    %s+0x%lx %s\n", name ? name + 1 : info.dli_fname,
                    (unsigned long)((uintptr_t)stack[i] - (uintptr_t)info.dli_fbase), info.dli_sname ? info.dli_sname : "");
        } else {
            fprintf(g_log, "    %p\n", stack[i]);
        }
    }
    fflush(g_log);
}

static void CrashSignal(int sig, siginfo_t *info, void *context)
{
    (void)context;
    signal(sig, SIG_DFL);

    if (g_log) {
        void *stack[64];
        fprintf(g_log, "crashed: signal %d, code %d, address %p, %s thread\n", sig, info->si_code, info->si_addr,
                pthread_main_np() ? "the main" : "another");
        LogStack(stack, backtrace(stack, 64));
    }
    raise(sig);
}

static void CrashException(NSException *e)
{
    if (!g_log) {
        return;
    }
    fprintf(g_log, "crashed: %s: %s\n", e.name.UTF8String, e.reason.UTF8String);

    void *stack[64];
    int count = 0;
    for (NSNumber *address in e.callStackReturnAddresses) {
        if (count < 64) {
            stack[count++] = (void *)(uintptr_t)address.unsignedLongLongValue;
        }
    }
    LogStack(stack, count);
}

static void WatchCrashes(void)
{
    NSSetUncaughtExceptionHandler(CrashException);

    // Its own stack: a stack that ran out is one of the things that end here.
    static char alternate[64 * 1024];
    stack_t ss = { .ss_sp = alternate, .ss_size = sizeof(alternate), .ss_flags = 0 };
    sigaltstack(&ss, NULL);

    struct sigaction action;
    memset(&action, 0, sizeof(action));
    action.sa_sigaction = CrashSignal;
    action.sa_flags = SA_SIGINFO | SA_ONSTACK;
    int signals[] = { SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGABRT, SIGFPE };
    for (size_t i = 0; i < sizeof(signals) / sizeof(signals[0]); i++) {
        sigaction(signals[i], &action, NULL);
    }
}

/* ---------------------------------------------------------------------------
 * The heartbeat. Ren'Py runs on the main thread, and compiling a big game's
 * scripts the first time takes minutes on an A4. iOS ends an app whose main
 * thread does not answer for a while (watchdog, 0x8badf00d), so while Python
 * runs, a thread asks it every half second -- through a pending call, which
 * the interpreter runs between bytecodes on the main thread -- to pump the
 * run loop once, as SDL_PumpEvents does. A frame Ren'Py draws pumps it
 * anyway; this matters only while it doesn't.
 */

static volatile int g_heartbeat;
static double g_last_pump;

static double Now(void)
{
    struct timeval tv;
    gettimeofday(&tv, NULL);
    return tv.tv_sec + tv.tv_usec / 1e6;
}

static int Pump(void *unused)
{
    (void)unused;
    if (Now() - g_last_pump > 0.4) {
        g_last_pump = Now();
        SDL_PumpEvents();
    }
    return 0;
}

static void *Heartbeat(void *unused)
{
    (void)unused;
    while (g_heartbeat) {
        usleep(500000);
        Py_AddPendingCall(Pump, NULL);
    }
    return NULL;
}

/* ---------------------------------------------------------------------------
 * Background time. iOS suspends an app soon after it leaves the screen. When
 * it starts to (it resigns being active), the shell asks for the time Ren'Py
 * needs to save (a background task, iOS 4 and later); Ren'Py says it is done
 * through _renpy_ios.finish_suspend, or iOS ends the task when the time is up.
 */

static UIBackgroundTaskIdentifier g_task;
static bool g_task_active;
static bool g_busy;            // copying or unpacking a game: see ios_keep_awake
// Off the screen: from didEnterBackground to willEnterForeground. iOS ends an
// app that draws with OpenGL ES then (gpus_ReturnNotPermittedKillClient), and
// Ren'Py hears of it only between frames: see ios_in_background.
static volatile bool g_background;
static bool g_ready_to_suspend; // Ren'Py has saved

static void EndTask(void)
{
    if (g_task_active) {
        g_task_active = false;
        [[UIApplication sharedApplication] endBackgroundTask:g_task];
    }
}

// The task ends when Ren'Py has saved, unless a copy is still running.
static void EndBackgroundTask(void)
{
    if (!g_busy) {
        EndTask();
    }
}

/* Log for the shell's other files (video.m). */
void RenPyIosLog(const char *fmt, ...)
{
    char text[1024];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(text, sizeof(text), fmt, ap);
    va_end(ap);
    Log("%s", text);
}

PyObject *ios_set_video_cache(PyObject *self, PyObject *args);
PyObject *ios_video_copy_path(PyObject *self, PyObject *args);
PyObject *ios_transcode_video(PyObject *self, PyObject *args);
PyObject *ios_transcode_progress(PyObject *self, PyObject *args);
PyObject *ios_transcode_cancel(PyObject *self, PyObject *args);
PyObject *ios_video_bench(PyObject *self, PyObject *args);

/* What the app has open as it leaves the screen, for renpy-ios.log: iOS
 * ends an app that holds a file lock as it is suspended (0xdead10cc). */
static void LogOpenFiles(void)
{
    char path[MAXPATHLEN];
    for (int fd = 0; fd < 1024; fd++) {
        if (fcntl(fd, F_GETPATH, path) == 0) {
            Log("  open %d: %s", fd, path);
        }
    }
}

/* SDL_Log (SDL's own messages, and the video decoder's) goes to
 * renpy-ios.log: iOS 6 keeps no system log to find them in. */
static void LogFromSDL(void *userdata, int category, SDL_LogPriority priority, const char *message)
{
    (void)userdata;
    (void)category;
    (void)priority;
    Log("SDL: %s", message);
}

static void WatchLifecycle(void)
{
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];

    // The screen stays on while Ren'Py is on it, as Ren'Py's wakelock keeps
    // it on Android: a story is read, and listened to, without a touch for
    // minutes. (iOS lets the screen lock again when the app leaves it.)
    [UIApplication sharedApplication].idleTimerDisabled = YES;

    [center addObserverForName:UIApplicationWillResignActiveNotification
                        object:nil
                         queue:nil
                    usingBlock:^(NSNotification *note) {
                      Log("resigning active");
                      if (!g_task_active) {
                          g_task = [[UIApplication sharedApplication] beginBackgroundTaskWithExpirationHandler:^{
                            Log("background time is up");
                            EndTask();
                          }];
                          g_task_active = g_task != UIBackgroundTaskInvalid;
                      }
                    }];

    [center addObserverForName:UIApplicationDidEnterBackgroundNotification
                        object:nil
                         queue:nil
                    usingBlock:^(NSNotification *note) {
                      g_background = true;
                      Log("in the background");
                      LogOpenFiles();
                    }];

    [center addObserverForName:UIApplicationWillEnterForegroundNotification
                        object:nil
                         queue:nil
                    usingBlock:^(NSNotification *note) {
                      g_background = false;
                      Log("coming back");
                    }];

    [center addObserverForName:UIApplicationDidBecomeActiveNotification
                        object:nil
                         queue:nil
                    usingBlock:^(NSNotification *note) {
                      Log("active");
                      g_ready_to_suspend = false;
                      EndTask();
                    }];

    // Which way up the interface is: a game is drawn across the screen only
    // when the interface has turned to the game's shape.
    [center addObserverForName:UIApplicationDidChangeStatusBarOrientationNotification
                        object:nil
                         queue:nil
                    usingBlock:^(NSNotification *note) {
                      CGSize size = [UIScreen mainScreen].bounds.size;
                      Log("interface orientation %d (screen %.0fx%.0f)",
                          (int)[UIApplication sharedApplication].statusBarOrientation, size.width, size.height);
                    }];

    [center addObserverForName:UIApplicationDidReceiveMemoryWarningNotification
                        object:nil
                         queue:nil
                    usingBlock:^(NSNotification *note) {
                      Log("memory warning");
                    }];
}

/* ---------------------------------------------------------------------------
 * _renpy_ios
 */

static PyObject *ios_log(PyObject *self, PyObject *args)
{
    const char *text;
    if (!PyArg_ParseTuple(args, "s", &text)) {
        return NULL;
    }
    Log("%s", text);
    Py_RETURN_NONE;
}

/* The device's memory, in bytes. */
static PyObject *ios_physical_memory(PyObject *self, PyObject *args)
{
    return PyLong_FromUnsignedLongLong([NSProcessInfo processInfo].physicalMemory);
}

/* (resident, free) bytes: what this app takes, and what the system has free. */
static PyObject *ios_memory(PyObject *self, PyObject *args)
{
    unsigned long long resident = 0, free_bytes = 0;

    struct task_basic_info info;
    mach_msg_type_number_t count = TASK_BASIC_INFO_COUNT;
    if (task_info(mach_task_self(), TASK_BASIC_INFO, (task_info_t)&info, &count) == KERN_SUCCESS) {
        resident = info.resident_size;
    }

    vm_statistics_data_t vm;
    count = HOST_VM_INFO_COUNT;
    vm_size_t page = 0;
    host_page_size(mach_host_self(), &page);
    if (host_statistics(mach_host_self(), HOST_VM_INFO, (host_info_t)&vm, &count) == KERN_SUCCESS) {
        free_bytes = (unsigned long long)vm.free_count * page;
    }

    return Py_BuildValue("KK", resident, free_bytes);
}

/* vm_summary(): [(tag, regions, virtual, resident, dirty)] in bytes, the
 * process's memory by what it is for (VM_MEMORY_* tags: 1-9 malloc, 21
 * IOKit -- the GPU's --, 30 stack, ...), largest resident first: where the
 * memory iOS counts against the app is. */
static PyObject *ios_vm_summary(PyObject *self, PyObject *args)
{
    enum { TAGS = 256 };
    unsigned long long virt[TAGS] = { 0 }, resident[TAGS] = { 0 }, dirty[TAGS] = { 0 };
    unsigned int count[TAGS] = { 0 };
    vm_size_t page = 4096;
    host_page_size(mach_host_self(), &page);

    vm_address_t address = 0;
    natural_t depth = 0;
    for (;;) {
        vm_size_t size = 0;
        struct vm_region_submap_info_64 info;
        mach_msg_type_number_t n = VM_REGION_SUBMAP_INFO_COUNT_64;
        if (vm_region_recurse_64(mach_task_self(), &address, &size, &depth, (vm_region_recurse_info_t)&info, &n) != KERN_SUCCESS) {
            break;
        }
        if (info.is_submap) {
            depth++;
            continue;
        }
        unsigned tag = info.user_tag % TAGS;
        count[tag]++;
        virt[tag] += size;
        resident[tag] += (unsigned long long)info.pages_resident * page;
        dirty[tag] += (unsigned long long)info.pages_dirtied * page;
        address += size;
    }

    PyObject *rv = PyList_New(0);
    for (int t = 0; t < TAGS; t++) {
        if (count[t]) {
            PyObject *item = Py_BuildValue("(iIKKK)", t, count[t], virt[t], resident[t], dirty[t]);
            PyList_Append(rv, item);
            Py_DECREF(item);
        }
    }
    return rv;
}

static PyObject *ios_finish_suspend(PyObject *self, PyObject *args)
{
    Log("Ren'Py is ready to be suspended%s", g_busy ? "; busy, so not yet" : "");
    dispatch_async(dispatch_get_main_queue(), ^{
      g_ready_to_suspend = true;
      EndBackgroundTask();
    });
    Py_RETURN_NONE;
}

/* release_memory(): malloc gives the pages of what was freed back to the
 * system (it keeps them for the next allocation otherwise); the bytes it
 * gave. For the low-memory warning, after Python's own collection. */
static PyObject *ios_release_memory(PyObject *self, PyObject *args)
{
    size_t released;
    Py_BEGIN_ALLOW_THREADS
    released = malloc_zone_pressure_relief(NULL, 0);
    Py_END_ALLOW_THREADS
    return PyLong_FromSize_t(released);
}

/* in_background(): whether the app is off the screen, where a frame drawn
 * with OpenGL ES ends it. SDL hears of it while Ren'Py pumps events, which
 * is in the middle of a frame; Ren'Py's suspension comes a frame later. */
static PyObject *ios_in_background(PyObject *self, PyObject *args)
{
    return PyBool_FromLong(g_background);
}

/* keep_awake(True) while a game is copied or unpacked: if the app leaves the
 * screen, it keeps the background time it has (10 minutes) to finish. (The
 * screen does not lock by itself while Ren'Py is on it anyway.)
 * keep_awake(False) after. */
static PyObject *ios_keep_awake(PyObject *self, PyObject *args)
{
    int busy;
    if (!PyArg_ParseTuple(args, "p", &busy)) {
        return NULL;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
      g_busy = busy;
      if (!busy && g_ready_to_suspend) {
          EndBackgroundTask();
      }
    });
    Py_RETURN_NONE;
}

static PyObject *ios_open_url(PyObject *self, PyObject *args)
{
    const char *url;
    if (!PyArg_ParseTuple(args, "s", &url)) {
        return NULL;
    }
    Log("opening %s", url);
    return PyBool_FromLong(SDL_OpenURL(url));
}

/* Whether a path should be left out of iCloud and iTunes backups
 * (iOS 5.0.1's attribute; 5.1 has NSURLIsExcludedFromBackupKey). */
static PyObject *ios_exclude_from_backup(PyObject *self, PyObject *args)
{
    const char *path;
    if (!PyArg_ParseTuple(args, "s", &path)) {
        return NULL;
    }
    NSURL *url = [NSURL fileURLWithPath:[NSString stringWithUTF8String:path]];
    BOOL ok = NO;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wunguarded-availability"
    if (&NSURLIsExcludedFromBackupKey != NULL) {
        ok = [url setResourceValue:[NSNumber numberWithBool:YES] forKey:NSURLIsExcludedFromBackupKey error:nil];
    }
#pragma clang diagnostic pop
    return PyBool_FromLong(ok);
}

/* Testing: a touch, as SDL reports a finger to Ren'Py (as the mouse), at x, y
 * (fractions of the window). phase: 0 down, 1 moved, 2 up. From any thread. */
/* Testing: inject_finger(phase, finger, x, y) -- 0 down, 2 up -- a finger
 * event, as UIKit's touches give SDL, without the mouse SDL makes of the
 * first finger (inject_touch is that). */
static PyObject *ios_inject_finger(PyObject *self, PyObject *args)
{
    int phase, finger;
    float x, y;
    if (!PyArg_ParseTuple(args, "iiff", &phase, &finger, &x, &y)) {
        return NULL;
    }

    SDL_Event ev;
    SDL_zero(ev);
    ev.type = phase == 0 ? SDL_EVENT_FINGER_DOWN : SDL_EVENT_FINGER_UP;
    ev.tfinger.touchID = 1;
    ev.tfinger.fingerID = (SDL_FingerID)finger;
    ev.tfinger.x = x;
    ev.tfinger.y = y;
    ev.tfinger.pressure = phase == 0 ? 1.0f : 0.0f;
    SDL_Window *window = SDL_GetKeyboardFocus();
    ev.tfinger.windowID = window ? SDL_GetWindowID(window) : 0;
    return PyBool_FromLong(SDL_PushEvent(&ev));
}

static PyObject *ios_inject_touch(PyObject *self, PyObject *args)
{
    int phase;
    float x, y;
    if (!PyArg_ParseTuple(args, "iff", &phase, &x, &y)) {
        return NULL;
    }

    SDL_Window *window = SDL_GetKeyboardFocus();
    if (!window) {
        int count = 0;
        SDL_Window **windows = SDL_GetWindows(&count);
        if (windows && count) {
            window = windows[0];
        }
        SDL_free(windows);
    }
    if (!window) {
        Py_RETURN_FALSE;
    }

    int w = 0, h = 0;
    SDL_GetWindowSize(window, &w, &h);

    SDL_Event ev;
    SDL_zero(ev);
    if (phase == 1) {
        ev.type = SDL_EVENT_MOUSE_MOTION;
        ev.motion.windowID = SDL_GetWindowID(window);
        ev.motion.which = SDL_TOUCH_MOUSEID;
        ev.motion.state = SDL_BUTTON_LMASK;
        ev.motion.x = x * w;
        ev.motion.y = y * h;
    } else {
        ev.type = phase == 0 ? SDL_EVENT_MOUSE_BUTTON_DOWN : SDL_EVENT_MOUSE_BUTTON_UP;
        ev.button.windowID = SDL_GetWindowID(window);
        ev.button.which = SDL_TOUCH_MOUSEID;
        ev.button.button = SDL_BUTTON_LEFT;
        ev.button.down = phase == 0;
        ev.button.clicks = 1;
        ev.button.x = x * w;
        ev.button.y = y * h;
    }
    ev.common.timestamp = SDL_GetTicksNS();
    return PyBool_FromLong(SDL_PushEvent(&ev));
}

/* ---------------------------------------------------------------------------
 * Text to speech: AVSpeechSynthesizer, which iOS 7 brought. Its classes are
 * looked up by name, so that the armv7 slice, linked against iOS 6.1, does
 * not import them; before iOS 7 there are no voices, and Ren'Py has no
 * self-voicing.
 */

static id g_synth;

static PyObject *ios_tts_available(PyObject *self, PyObject *args)
{
    if (@available(iOS 7.0, *)) {
        return PyBool_FromLong(NSClassFromString(@"AVSpeechSynthesizer") != nil);
    }
    Py_RETURN_FALSE;
}

/* [(language, name, identifier)] of every voice; the identifier (iOS 9) is
 * the language before iOS 9. */
static PyObject *ios_tts_voices(PyObject *self, PyObject *args)
{
    PyObject *rv = PyList_New(0);
    if (@available(iOS 7.0, *)) {
        Class voice_class = NSClassFromString(@"AVSpeechSynthesisVoice");
        for (id voice in [voice_class speechVoices]) {
            NSString *language = [voice language];
            NSString *name = language, *identifier = language;
            if ([voice respondsToSelector:@selector(name)]) {
                name = [voice name];
            }
            if ([voice respondsToSelector:@selector(identifier)]) {
                identifier = [voice identifier];
            }
            PyObject *item = Py_BuildValue("(sss)", language.UTF8String, name.UTF8String, identifier.UTF8String);
            PyList_Append(rv, item);
            Py_DECREF(item);
        }
    }
    return rv;
}

/* speak(text, voice, volume, rate): voice is an identifier, a language, or
 * empty for the system's own. */
static PyObject *ios_tts_speak(PyObject *self, PyObject *args)
{
    const char *text, *voice;
    float volume, rate;
    if (!PyArg_ParseTuple(args, "ssff", &text, &voice, &volume, &rate)) {
        return NULL;
    }
    if (@available(iOS 7.0, *)) {
        NSString *s = [NSString stringWithUTF8String:text];
        NSString *v = [NSString stringWithUTF8String:voice];
        dispatch_async(dispatch_get_main_queue(), ^{
          Class voice_class = NSClassFromString(@"AVSpeechSynthesisVoice");
          if (!g_synth) {
              g_synth = [[NSClassFromString(@"AVSpeechSynthesizer") alloc] init];
          }
          id utterance = [NSClassFromString(@"AVSpeechUtterance") speechUtteranceWithString:s];
          [utterance setVolume:volume];
          [utterance setRate:rate];
          id av_voice = nil;
          if (@available(iOS 9.0, *)) {
              if (v.length) {
                  av_voice = [voice_class voiceWithIdentifier:v];
              }
          }
          if (v.length && !av_voice) {
              av_voice = [voice_class voiceWithLanguage:v];
          }
          if (av_voice) {
              [utterance setVoice:av_voice];
          }
          [g_synth speakUtterance:utterance];
        });
        Py_RETURN_TRUE;
    }
    Py_RETURN_FALSE;
}

static PyObject *ios_tts_stop(PyObject *self, PyObject *args)
{
    dispatch_async(dispatch_get_main_queue(), ^{
      if (g_synth) {
          [g_synth stopSpeakingAtBoundary:0]; // AVSpeechBoundaryImmediate
      }
    });
    Py_RETURN_NONE;
}

static PyObject *ios_tts_speaking(PyObject *self, PyObject *args)
{
    return PyBool_FromLong(g_synth && [g_synth isSpeaking]);
}

/* ---------------------------------------------------------------------------
 * Importing a game from another app (iOS 11 and later): the system's
 * document picker, for a .zip or (iOS 13) a game's folder. What is picked is
 * copied into the folder pick_game names, on a thread; the launcher polls
 * pick_status and takes it from there. The picker's class is looked up by
 * name: the armv7 slice is linked against iOS 6.1, which has none.
 */

static NSString *g_pick_state = @"idle";
static NSString *g_pick_path = @"";
static NSString *g_pick_error = @"";
static NSString *g_pick_dest;

static void SetPickState(NSString *state, NSString *path, NSString *error)
{
    @synchronized([NSObject class]) {
        g_pick_state = state;
        g_pick_path = path ? path : @"";
        g_pick_error = error ? error : @"";
    }
}

static void PickFinished(NSArray *urls)
{
    if (!urls.count) {
        SetPickState(@"cancelled", nil, nil);
        return;
    }

    NSURL *url = [urls objectAtIndex:0];
    SetPickState(@"copying", nil, nil);
    Log("picked %s", url.path.UTF8String);

    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
      BOOL scoped = NO;
      if (@available(iOS 8.0, *)) {
          scoped = [url startAccessingSecurityScopedResource];
      }

      NSFileManager *fm = [[NSFileManager alloc] init];
      NSString *dest = [g_pick_dest stringByAppendingPathComponent:url.lastPathComponent];
      [fm removeItemAtPath:dest error:nil];
      NSError *error = nil;
      BOOL ok = [fm copyItemAtURL:url toURL:[NSURL fileURLWithPath:dest] error:&error];

      if (@available(iOS 8.0, *)) {
          if (scoped) {
              [url stopAccessingSecurityScopedResource];
          }
      }

      if (ok) {
          Log("copied it to %s", dest.UTF8String);
          SetPickState(@"done", dest, nil);
      } else {
          Log("copying it failed: %s", error.localizedDescription.UTF8String);
          SetPickState(@"failed", nil, error.localizedDescription);
      }
    });
}

@interface RenPyPickDelegate : NSObject
@end

@implementation RenPyPickDelegate
- (void)documentPicker:(id)controller didPickDocumentsAtURLs:(NSArray *)urls
{
    PickFinished(urls);
}

- (void)documentPicker:(id)controller didPickDocumentAtURL:(NSURL *)url
{
    PickFinished([NSArray arrayWithObject:url]);
}

- (void)documentPickerWasCancelled:(id)controller
{
    PickFinished([NSArray array]);
}
@end

static RenPyPickDelegate *g_pick_delegate;

static PyObject *ios_can_pick_game(PyObject *self, PyObject *args)
{
    if (@available(iOS 11.0, *)) {
        return PyBool_FromLong(NSClassFromString(@"UIDocumentPickerViewController") != nil);
    }
    Py_RETURN_FALSE;
}

static PyObject *ios_pick_game(PyObject *self, PyObject *args)
{
    const char *dest;
    if (!PyArg_ParseTuple(args, "s", &dest)) {
        return NULL;
    }
    g_pick_dest = [NSString stringWithUTF8String:dest];
    SetPickState(@"picking", nil, nil);

    dispatch_async(dispatch_get_main_queue(), ^{
      NSMutableArray *types = [NSMutableArray arrayWithObject:@"public.zip-archive"];
      if (@available(iOS 13.0, *)) {
          [types addObject:@"public.folder"];
      }

      // UIDocumentPickerModeOpen (1): the picked item where it is, copied here.
      id picker = nil;
      if (@available(iOS 11.0, *)) {
          picker = [[NSClassFromString(@"UIDocumentPickerViewController") alloc] initWithDocumentTypes:types inMode:1];
      }
      if (!picker) {
          SetPickState(@"failed", nil, @"this iOS has no document picker");
          return;
      }
      if (!g_pick_delegate) {
          g_pick_delegate = [[RenPyPickDelegate alloc] init];
      }
      [picker setDelegate:(id)g_pick_delegate];

      UIViewController *top = [UIApplication sharedApplication].keyWindow.rootViewController;
      while (top.presentedViewController) {
          top = top.presentedViewController;
      }
      [top presentViewController:picker animated:YES completion:nil];
    });
    Py_RETURN_NONE;
}

static PyObject *ios_pick_status(PyObject *self, PyObject *args)
{
    @synchronized([NSObject class]) {
        return Py_BuildValue("(sss)", g_pick_state.UTF8String, g_pick_path.UTF8String, g_pick_error.UTF8String);
    }
}

static PyObject *ios_pick_reset(PyObject *self, PyObject *args)
{
    SetPickState(@"idle", nil, nil);
    Py_RETURN_NONE;
}

/* Testing: how UIKit stands, for the log -- the interface's orientation,
 * and every window with its root controller and view. */
static PyObject *ios_describe_ui(PyObject *self, PyObject *args)
{
    __block NSString *text = nil;
    // The main thread runs Ren'Py, and may want the GIL before it gets to
    // the main queue: the GIL is let go while this waits for it.
    Py_BEGIN_ALLOW_THREADS
    dispatch_sync(dispatch_get_main_queue(), ^{
      UIApplication *app = [UIApplication sharedApplication];
      NSMutableString *s = [NSMutableString stringWithFormat:@"status bar %d, device %d; ",
                                                             (int)app.statusBarOrientation,
                                                             (int)[UIDevice currentDevice].orientation];
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wunguarded-availability"
      for (UIWindow *w in app.windows) {
          UIViewController *vc = w.rootViewController;
          CGRect b = vc.view.bounds;
          CGAffineTransform t = vc.view.transform;
          [s appendFormat:@"window %@%@%@ level %.0f, %@: view %.0fx%.0f transform [%.2f %.2f %.2f %.2f], "
                          @"supported %lu, autorotate %d; ",
                          NSStringFromClass([w class]), w.isKeyWindow ? @" key" : @"", w.hidden ? @" hidden" : @"",
                          w.windowLevel, NSStringFromClass([vc class]), b.size.width, b.size.height, t.a, t.b, t.c, t.d,
                          (unsigned long)[vc supportedInterfaceOrientations], (int)[vc shouldAutorotate]];
      }
#pragma clang diagnostic pop
      text = s;
    });
    Py_END_ALLOW_THREADS
    return PyUnicode_FromString(text.UTF8String);
}

static PyMethodDef ios_methods[] = {
    { "can_pick_game", ios_can_pick_game, METH_NOARGS, "Whether the system's document picker can import (iOS 11 and later)." },
    { "pick_game", ios_pick_game, METH_VARARGS, "pick_game(dest): the picker; what is picked is copied into dest." },
    { "pick_status", ios_pick_status, METH_NOARGS, "(state, path, error): idle, picking, copying, done, failed, cancelled." },
    { "pick_reset", ios_pick_reset, METH_NOARGS, "Back to idle." },
    { "describe_ui", ios_describe_ui, METH_NOARGS, "Testing: UIKit's orientation and windows, for the log." },
    { "tts_available", ios_tts_available, METH_NOARGS, "Whether the system speaks (iOS 7 and later)." },
    { "tts_voices", ios_tts_voices, METH_NOARGS, "[(language, name, identifier)] of the system's voices." },
    { "tts_speak", ios_tts_speak, METH_VARARGS, "speak(text, voice, volume, rate)." },
    { "tts_stop", ios_tts_stop, METH_NOARGS, "Stops speaking." },
    { "tts_speaking", ios_tts_speaking, METH_NOARGS, "Whether the system is speaking." },
    { "inject_touch", ios_inject_touch, METH_VARARGS, "Testing: a touch at (x, y), fractions of the window." },
    { "log", ios_log, METH_VARARGS, "Writes a line to renpy-ios.log." },
    { "physical_memory", ios_physical_memory, METH_NOARGS, "The device's memory in bytes." },
    { "memory", ios_memory, METH_NOARGS, "(resident, free): this app's memory and the system's free memory." },
    { "set_video_cache", ios_set_video_cache, METH_VARARGS, "set_video_cache(dir): where the H.264 copies of the game's movies are (None: none)." },
    { "video_copy_path", ios_video_copy_path, METH_VARARGS, "video_copy_path(dir, name): the H.264 copy of the movie played as name." },
    { "transcode_video", ios_transcode_video, METH_VARARGS, "transcode_video(src, dst): makes an H.264 copy, by the hardware encoder; (ok, error)." },
    { "transcode_progress", ios_transcode_progress, METH_NOARGS, "(frames done, frames in all) of the movie being made over." },
    { "video_bench", ios_video_bench, METH_VARARGS, "Testing: video_bench(name, frames) reads a copy's frames; (frames, seconds)." },
    { "transcode_cancel", ios_transcode_cancel, METH_NOARGS, "Stops transcode_video, which then fails." },
    { "release_memory", ios_release_memory, METH_NOARGS, "malloc gives freed pages back to the system; the bytes given." },
    { "inject_finger", ios_inject_finger, METH_VARARGS, "Testing: inject_finger(phase, finger, x, y), 0 down, 2 up." },
    { "in_background", ios_in_background, METH_NOARGS, "Whether the app is off the screen, where OpenGL ES may not draw." },
    { "keep_awake", ios_keep_awake, METH_VARARGS, "keep_awake(busy): no auto-lock, and background time held, while busy." },
    { "vm_summary", ios_vm_summary, METH_NOARGS, "[(tag, regions, virtual, resident, dirty)]: memory by VM tag." },
    { "finish_suspend", ios_finish_suspend, METH_NOARGS, "Ren'Py has saved: the app may be suspended." },
    { "open_url", ios_open_url, METH_VARARGS, "Opens a URL with the system's handler for it." },
    { "exclude_from_backup", ios_exclude_from_backup, METH_VARARGS, "Leaves a path out of backups." },
    { NULL, NULL, 0, NULL },
};

static struct PyModuleDef ios_module = {
    PyModuleDef_HEAD_INIT, "_renpy_ios", "Ren'Py for iOS: what the shell knows.", -1, ios_methods,
};

static PyObject *PyInit__renpy_ios(void)
{
    PyObject *m = PyModule_Create(&ios_module);
    if (!m) {
        return NULL;
    }

    UIDevice *device = [UIDevice currentDevice];

    char machine[64] = "";
    size_t size = sizeof(machine);
    sysctlbyname("hw.machine", machine, &size, NULL, 0);

    PyModule_AddStringConstant(m, "bundle", g_bundle.UTF8String);
    PyModule_AddStringConstant(m, "data", g_data.UTF8String);
    PyModule_AddStringConstant(m, "version", g_version.UTF8String);
    PyModule_AddStringConstant(m, "system_version", device.systemVersion.UTF8String);
    PyModule_AddStringConstant(m, "machine", machine);
    PyModule_AddIntConstant(m, "idiom", (long)device.userInterfaceIdiom);
    PyModule_AddObject(m, "scale", PyFloat_FromDouble([UIScreen mainScreen].scale));
    return m;
}

/* ---------------------------------------------------------------------------
 * Start-up.
 */

static bool Check(PyStatus status, const char *what)
{
    if (PyStatus_Exception(status)) {
        Log("Python: %s failed: %s %s", what, status.func ? status.func : "", status.err_msg ? status.err_msg : "");
        return false;
    }
    return true;
}

static bool AppendPath(PyConfig *config, NSString *path)
{
    wchar_t *w = Py_DecodeLocale(path.UTF8String, NULL);
    PyStatus status = PyWideStringList_Append(&config->module_search_paths, w);
    PyMem_RawFree(w);
    return Check(status, "module_search_paths");
}

static void FindDirectories(void)
{
    g_bundle = [[NSBundle mainBundle] bundlePath];
    g_version = [[[NSBundle mainBundle] infoDictionary] objectForKey:@"CFBundleVersion"];
    if (!g_version) {
        g_version = @"0";
    }

    NSArray *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    NSString *documents = docs.count ? [docs objectAtIndex:0] : [NSHomeDirectory() stringByAppendingPathComponent:@"Documents"];
    g_data = [documents stringByAppendingPathComponent:@"RenPy"];
    [[NSFileManager defaultManager] createDirectoryAtPath:g_data withIntermediateDirectories:YES attributes:nil error:nil];
}

/* OpenGL ES keeps its shader cache, Library/Caches/<app>/com.apple.opengl,
 * open and locked for as long as a context lives. In an app's own container
 * that is allowed; an app without one (the debs: its home is /var/mobile)
 * has it in the shared Library, and iOS 6 ends such an app that holds the
 * lock as it is suspended (0xdead10cc): Home, the screen locking, a call.
 * A file where the folder would be, and the cache is never made. */
static void KeepOpenGLCacheOut(void)
{
    NSString *home = [NSHomeDirectory() stringByStandardizingPath];
    BOOL container = [home rangeOfString:@"/Applications/"].location != NSNotFound ||
                     [home rangeOfString:@"/Containers/"].location != NSNotFound;
    if (container) {
        return;
    }

    NSArray *caches = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
    if (!caches.count) {
        return;
    }
    NSString *bundle_id = [[NSBundle mainBundle] bundleIdentifier];
    NSString *dir = [[[caches objectAtIndex:0] stringByAppendingPathComponent:bundle_id]
        stringByAppendingPathComponent:@"com.apple.opengl"];

    NSFileManager *fm = [NSFileManager defaultManager];
    BOOL is_dir = NO;
    if ([fm fileExistsAtPath:dir isDirectory:&is_dir] && !is_dir) {
        return;
    }
    if (is_dir) {
        [fm removeItemAtPath:dir error:nil];
    }
    [fm createDirectoryAtPath:[dir stringByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:nil error:nil];
    BOOL ok = [fm createFileAtPath:dir contents:[NSData data] attributes:nil];
    Log("no container (home %s): OpenGL's shader cache kept out%s", home.UTF8String, ok ? "" : " -- failed");
}

static void SetEnvironment(void)
{
    NSString *language = @"en";
    NSArray *languages = [NSLocale preferredLanguages];
    if (languages.count) {
        language = [languages objectAtIndex:0];
    }

    setenv("RENPY_PLATFORM", "ios-armv7", 1);
    setenv("RENPY_IOS_DATA", g_data.UTF8String, 1);
    setenv("RENPY_IOS_IDIOM", [NSString stringWithFormat:@"%ld", (long)[UIDevice currentDevice].userInterfaceIdiom].UTF8String, 1);
    setenv("RENPY_IOS_LANGUAGE", language.UTF8String, 1);
    // The screen's shape, landscape (the app is), for the launcher to match:
    // "1024x768" in points on an iPad.
    CGSize screen = [UIScreen mainScreen].bounds.size;
    setenv("RENPY_IOS_SCREEN", [NSString stringWithFormat:@"%.0fx%.0f", MAX(screen.width, screen.height),
                                                            MIN(screen.width, screen.height)].UTF8String, 1);
    setenv("HOME", NSHomeDirectory().UTF8String, 1);
    setenv("TMPDIR", NSTemporaryDirectory().UTF8String, 1);
    // OpenSSL can't read iOS's own certificates: certifi's, from the bundle.
    setenv("SSL_CERT_FILE",
           [g_bundle stringByAppendingPathComponent:@"lib/python3.12/site-packages/certifi/cacert.pem"].UTF8String, 1);
    // Ren'Py's own log goes to stdout, which ios_main.py writes to log.txt.
    setenv("RENPY_LOG_TO_STDOUT", "1", 1);
}

static int RunIosMain(void)
{
    PyObject *module = PyImport_ImportModule("ios_main");
    if (!module) {
        PyErr_Print();
        Log("ios_main failed to import");
        return 1;
    }

    PyObject *result = PyObject_CallMethod(module, "run", NULL);
    Py_DECREF(module);
    if (!result) {
        PyErr_Print();
        Log("ios_main.run failed");
        return 1;
    }

    int rv = PyLong_Check(result) ? (int)PyLong_AsLong(result) : 0;
    Py_DECREF(result);
    return rv;
}

/* Ren'Py gave up: why, on the screen. It ends with status 1 and its reason
 * in log.txt, which looks like a crash to whoever started it. The reason is
 * the last line there. */
static void ShowFailure(void)
{
    NSString *log = [NSString stringWithContentsOfFile:[g_data stringByAppendingPathComponent:@"log.txt"]
                                              encoding:NSUTF8StringEncoding
                                                 error:nil];
    NSString *reason = @"";
    for (NSString *line in [log componentsSeparatedByString:@"\n"]) {
        // After the time.
        NSString *text = line.length > 13 ? [line substringFromIndex:13] : @"";
        if ([text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]].length) {
            reason = text;
        }
    }

    // How long a step took says nothing.
    if ([reason hasSuffix:@" ms"] && [reason rangeOfString:@" took "].location != NSNotFound) {
        reason = @"It gave no reason.";
    }

    NSString *message = [NSString stringWithFormat:@"%@\n\nMore is in log.txt and renpy-ios.log, in %@", reason, g_data];
    if (!SDL_ShowSimpleMessageBox(SDL_MESSAGEBOX_ERROR, "Ren'Py could not start", message.UTF8String, NULL)) {
        Log("no message box: %s", SDL_GetError());
    }
}

static int RenPyMain(int argc, char *argv[])
{
    (void)argc;
    (void)argv;

    FindDirectories();
    // The run before's, for what ended it.
    rename([g_data stringByAppendingPathComponent:@"renpy-ios.log"].fileSystemRepresentation,
           [g_data stringByAppendingPathComponent:@"renpy-ios.old.log"].fileSystemRepresentation);
    g_log = fopen([g_data stringByAppendingPathComponent:@"renpy-ios.log"].fileSystemRepresentation, "w");
    Log("Ren'Py for iOS %s, iOS %s, %s", g_version.UTF8String, [UIDevice currentDevice].systemVersion.UTF8String,
        [UIDevice currentDevice].model.UTF8String);
    Log("bundle %s", g_bundle.UTF8String);
    Log("data %s", g_data.UTF8String);

    WatchCrashes();
    SetEnvironment();
    SDL_SetLogOutputFunction(LogFromSDL, NULL);
    KeepOpenGLCacheOut();
    WatchLifecycle();

    PyPreConfig pre;
    PyPreConfig_InitIsolatedConfig(&pre);
    pre.utf8_mode = 1;
    if (!Check(Py_PreInitialize(&pre), "Py_PreInitialize")) {
        return 1;
    }

    PyImport_AppendInittab("_renpy_ios", PyInit__renpy_ios);
    renpy_ios_init_modules();

    PyConfig config;
    PyConfig_InitIsolatedConfig(&config);

    NSString *lib = [g_bundle stringByAppendingPathComponent:@"lib/python3.12"];
    wchar_t *home = Py_DecodeLocale(g_bundle.UTF8String, NULL);
    bool ok = Check(PyConfig_SetString(&config, &config.home, home), "home") &&
              Check(PyConfig_SetString(&config, &config.program_name, L"renpy"), "program_name");
    PyMem_RawFree(home);

    config.module_search_paths_set = 1;
    ok = ok && AppendPath(&config, lib) && AppendPath(&config, [lib stringByAppendingPathComponent:@"site-packages"]) &&
         AppendPath(&config, g_bundle);
    if (!ok) {
        PyConfig_Clear(&config);
        return 1;
    }

    // The bundle is read-only, and everything there is compiled already.
    config.write_bytecode = 0;
    config.buffered_stdio = 0;
    config.install_signal_handlers = 0;
    config.parse_argv = 0;
    // site is imported by ios_main, where a failure leaves a traceback.
    config.site_import = 0;
    wchar_t *py_argv[] = { (wchar_t *)L"renpy" };
    PyConfig_SetArgv(&config, 1, py_argv);

    double t0 = Now();
    if (!Check(Py_InitializeFromConfig(&config), "Py_InitializeFromConfig")) {
        PyConfig_Clear(&config);
        return 1;
    }
    PyConfig_Clear(&config);
    Log("Python %s up in %.0f ms", Py_GetVersion(), (Now() - t0) * 1000);

    g_heartbeat = 1;
    pthread_t heartbeat;
    pthread_create(&heartbeat, NULL, Heartbeat, NULL);

    int rv = RunIosMain();
    Log("Ren'Py returned %d", rv);
    if (rv != 0 && !g_background) {
        ShowFailure();
    }

    g_heartbeat = 0;
    pthread_join(heartbeat, NULL);

    if (Py_FinalizeEx() < 0) {
        Log("Python's finalization reported an error");
    }

    // An iOS app does not quit itself; this one has nothing left to show.
    exit(rv);
    return rv;
}

int main(int argc, char *argv[])
{
    return SDL_RunApp(argc, argv, RenPyMain, NULL);
}
