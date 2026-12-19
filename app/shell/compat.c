/*
 * What the iOS 5 runtime lacks and the compiled code expects.
 *
 * __isOSVersionAtLeast: clang turns @available(iOS 9.0, *) into a call to
 * it. It lives in compiler-rt's builtins, which the theos toolchain has no
 * iOS copy of, so it is here, the way compiler-rt does it: the system's
 * version from /System/Library/CoreServices/SystemVersion.plist, read once.
 */

#include <CoreFoundation/CoreFoundation.h>
#include <dispatch/dispatch.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static int32_t g_major, g_minor, g_subminor;

static void read_system_version(void *unused)
{
    (void)unused;

    CFURLRef url = CFURLCreateWithFileSystemPath(
        NULL, CFSTR("/System/Library/CoreServices/SystemVersion.plist"), kCFURLPOSIXPathStyle, false);
    if (!url) {
        return;
    }

    CFReadStreamRef stream = CFReadStreamCreateWithFile(NULL, url);
    CFRelease(url);
    if (!stream) {
        return;
    }

    if (CFReadStreamOpen(stream)) {
        CFPropertyListRef plist = CFPropertyListCreateWithStream(NULL, stream, 0, kCFPropertyListImmutable, NULL, NULL);
        if (plist && CFGetTypeID(plist) == CFDictionaryGetTypeID()) {
            CFTypeRef version = CFDictionaryGetValue((CFDictionaryRef)plist, CFSTR("ProductVersion"));
            char text[32];
            if (version && CFGetTypeID(version) == CFStringGetTypeID() &&
                CFStringGetCString((CFStringRef)version, text, sizeof(text), kCFStringEncodingUTF8)) {
                sscanf(text, "%d.%d.%d", &g_major, &g_minor, &g_subminor);
            }
        }
        if (plist) {
            CFRelease(plist);
        }
        CFReadStreamClose(stream);
    }
    CFRelease(stream);
}

int32_t __isOSVersionAtLeast(int32_t major, int32_t minor, int32_t subminor)
{
    static dispatch_once_t once;
    dispatch_once_f(&once, NULL, read_system_version);

    if (g_major != major) {
        return g_major > major;
    }
    if (g_minor != minor) {
        return g_minor > minor;
    }
    return g_subminor >= subminor;
}
