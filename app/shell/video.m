/*
 * Movies by the device's H.264 hardware (renpy-ios).
 *
 * An iPad 2's two Cortex-A9 cores decode a 720p VP9 movie at 15 to 30
 * frames a second -- Umineko's opening stuttered however ffmpeg was tuned
 * -- while its video hardware decodes and encodes H.264 at no cost to them.
 * So a game's movies are made over once, on the device, into H.264 copies
 * (transcode_video: ffmpeg decodes, AVAssetWriter encodes), and a movie with
 * a copy is decoded from it by AVAssetReader (renpy_ios_video_*, which
 * ffmedia.c calls). Its sound still comes from the movie itself.
 *
 * The copies are in the directory set_video_cache names, one file a movie:
 * the name it is played by, "/" made "__", ".mp4" added.
 */

#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#import <Foundation/Foundation.h>

#include <Python.h>
#include <SDL3/SDL.h>

#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libavutil/mem.h>
#include <libswscale/swscale.h>

#include <malloc/malloc.h>
#include <unistd.h>

void RenPyIosLog(const char *format, ...);

static NSString *g_video_cache;

static NSString *CopyPath(NSString *cache, NSString *name)
{
    NSString *key = [name stringByReplacingOccurrencesOfString:@"/" withString:@"__"];
    return [cache stringByAppendingPathComponent:[key stringByAppendingString:@".mp4"]];
}

/* ---------------------------------------------------------------------------
 * Playing: the frames of a copy, by AVAssetReader.
 */

@interface RenPyVideoReader : NSObject
@property (nonatomic, strong) AVAssetReader *reader;
@property (nonatomic, strong) AVAssetReaderTrackOutput *output;
@end

@implementation RenPyVideoReader
@end

typedef struct RenpyIosVideo RenpyIosVideo;

RenpyIosVideo *renpy_ios_video_open(const char *name, double start)
{
    @autoreleasepool {
        NSString *cache = g_video_cache;
        if (!cache || !name) {
            RenPyIosLog("video: %s has no copy (no copies for this game)", name ? name : "a movie");
            return NULL;
        }

        NSString *path = CopyPath(cache, [NSString stringWithUTF8String:name]);
        // No copy, or one without a frame (an encoder's failure): the movie
        // itself, by ffmpeg.
        NSDictionary *attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:nil];
        if (!attributes || [attributes fileSize] < 1024) {
            RenPyIosLog("video: %s has no copy at %s", name, path.UTF8String);
            return NULL;
        }

        // The decoder's buffers come on top of the game's memory, often
        // right after it parsed something big: what malloc keeps of that
        // goes back to the system first.
        size_t released = malloc_zone_pressure_relief(NULL, 0);
        if (released >= (1 << 20)) {
            RenPyIosLog("video: %zu MB given back before the decoder starts", released >> 20);
        }

        AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:path] options:nil];
        NSArray *tracks = [asset tracksWithMediaType:AVMediaTypeVideo];
        if (!tracks.count) {
            RenPyIosLog("video: %s has no video track", path.UTF8String);
            return NULL;
        }

        NSError *error = nil;
        AVAssetReader *reader = [[AVAssetReader alloc] initWithAsset:asset error:&error];
        if (!reader) {
            RenPyIosLog("video: can't read %s: %s", path.UTF8String, error.localizedDescription.UTF8String);
            return NULL;
        }

        NSDictionary *settings = @{
            (id)kCVPixelBufferPixelFormatTypeKey : @(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange),
        };
        AVAssetReaderTrackOutput *output = [[AVAssetReaderTrackOutput alloc] initWithTrack:[tracks objectAtIndex:0]
                                                                            outputSettings:settings];
        if ([output respondsToSelector:@selector(setAlwaysCopiesSampleData:)]) {
            output.alwaysCopiesSampleData = NO;
        }
        [reader addOutput:output];

        if (start > 0.0) {
            reader.timeRange = CMTimeRangeMake(CMTimeMakeWithSeconds(start, 90000), kCMTimePositiveInfinity);
        }

        if (![reader startReading]) {
            RenPyIosLog("video: can't start reading %s: %s", path.UTF8String,
                        reader.error.localizedDescription.UTF8String);
            return NULL;
        }

        RenPyVideoReader *rv = [[RenPyVideoReader alloc] init];
        rv.reader = reader;
        rv.output = output;
        return (RenpyIosVideo *)CFBridgingRetain(rv);
    }
}

int renpy_ios_video_read(RenpyIosVideo *video, double *pts, int *width, int *height, uint8_t **y, uint8_t **uv)
{
    @autoreleasepool {
        RenPyVideoReader *rv = (__bridge RenPyVideoReader *)video;

        for (;;) {
            CMSampleBufferRef sample = [rv.output copyNextSampleBuffer];
            if (!sample) {
                if (rv.reader.status == AVAssetReaderStatusFailed) {
                    RenPyIosLog("video: reading failed: %s", rv.reader.error.localizedDescription.UTF8String);
                    return -1;
                }
                return 0;
            }

            CVImageBufferRef image = CMSampleBufferGetImageBuffer(sample);
            if (!image) {
                CFRelease(sample);
                continue;
            }

            *pts = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sample));

            CVPixelBufferLockBaseAddress(image, kCVPixelBufferLock_ReadOnly);

            int w = (int)CVPixelBufferGetWidth(image);
            int h = (int)CVPixelBufferGetHeight(image);
            int uv_row = ((w + 1) / 2) * 2;
            int uv_rows = (h + 1) / 2;

            uint8_t *py = av_malloc((size_t)w * h);
            uint8_t *puv = av_malloc((size_t)uv_row * uv_rows);

            if (py && puv) {
                const uint8_t *src = CVPixelBufferGetBaseAddressOfPlane(image, 0);
                size_t stride = CVPixelBufferGetBytesPerRowOfPlane(image, 0);
                for (int i = 0; i < h; i++) {
                    memcpy(py + (size_t)i * w, src + i * stride, w);
                }

                src = CVPixelBufferGetBaseAddressOfPlane(image, 1);
                stride = CVPixelBufferGetBytesPerRowOfPlane(image, 1);
                for (int i = 0; i < uv_rows; i++) {
                    memcpy(puv + (size_t)i * uv_row, src + i * stride, uv_row);
                }
            }

            CVPixelBufferUnlockBaseAddress(image, kCVPixelBufferLock_ReadOnly);
            CFRelease(sample);

            if (!py || !puv) {
                av_free(py);
                av_free(puv);
                return -1;
            }

            *width = w;
            *height = h;
            *y = py;
            *uv = puv;
            return 1;
        }
    }
}

void renpy_ios_video_close(RenpyIosVideo *video)
{
    @autoreleasepool {
        RenPyVideoReader *rv = CFBridgingRelease(video);
        [rv.reader cancelReading];
    }
}

/* ---------------------------------------------------------------------------
 * Making a copy: ffmpeg decodes the movie, AVAssetWriter encodes H.264.
 */

static volatile int g_tc_done;
static volatile int g_tc_total;
static volatile int g_tc_cancel;

static int Fail(char *error, size_t size, NSString *message)
{
    snprintf(error, size, "%s", message.UTF8String);
    return 0;
}

/* One decoded frame into the encoder, at `time`. 1 on success. */
static int EncodeFrame(AVAssetWriter *writer, AVAssetWriterInput *input, AVAssetWriterInputPixelBufferAdaptor *adaptor,
                       struct SwsContext **sws, AVFrame *frame, int width, int height, CMTime time, char *error,
                       size_t size)
{
    @autoreleasepool {
        // The encoder takes frames as fast as it encodes them.
        int waited = 0;
        while (!input.readyForMoreMediaData) {
            if (writer.status == AVAssetWriterStatusFailed || waited > 30000 || g_tc_cancel) {
                return Fail(error, size, writer.error ? writer.error.localizedDescription : @"the encoder stopped");
            }
            usleep(1000);
            waited++;
        }

        CVPixelBufferRef buffer = NULL;
        if (CVPixelBufferPoolCreatePixelBuffer(NULL, adaptor.pixelBufferPool, &buffer) != kCVReturnSuccess) {
            return Fail(error, size, @"no pixel buffer");
        }

        *sws = sws_getCachedContext(*sws, frame->width, frame->height, frame->format, width, height, AV_PIX_FMT_NV12,
                                    SWS_BILINEAR, NULL, NULL, NULL);
        if (!*sws) {
            CVPixelBufferRelease(buffer);
            return Fail(error, size, @"can't convert its frames");
        }

        CVPixelBufferLockBaseAddress(buffer, 0);
        uint8_t *planes[4] = {CVPixelBufferGetBaseAddressOfPlane(buffer, 0), CVPixelBufferGetBaseAddressOfPlane(buffer, 1),
                              NULL, NULL};
        int strides[4] = {(int)CVPixelBufferGetBytesPerRowOfPlane(buffer, 0),
                          (int)CVPixelBufferGetBytesPerRowOfPlane(buffer, 1), 0, 0};
        sws_scale(*sws, (const uint8_t *const *)frame->data, frame->linesize, 0, frame->height, planes, strides);
        CVPixelBufferUnlockBaseAddress(buffer, 0);

        BOOL appended = [adaptor appendPixelBuffer:buffer withPresentationTime:time];
        CVPixelBufferRelease(buffer);

        if (!appended) {
            return Fail(error, size, writer.error ? writer.error.localizedDescription : @"the encoder refused a frame");
        }
        return 1;
    }
}

/* The writer for a copy at `part`, of a `width` x `height` movie. */
static AVAssetWriter *MakeWriter(NSString *part, int width, int height, double fps, long long bitrate, BOOL full,
                                 AVAssetWriterInput **input_out, AVAssetWriterInputPixelBufferAdaptor **adaptor_out,
                                 char *error, size_t size)
{
    NSError *ns_error = nil;
    AVAssetWriter *writer = [[AVAssetWriter alloc] initWithURL:[NSURL fileURLWithPath:part]
                                                      fileType:AVFileTypeMPEG4
                                                         error:&ns_error];
    if (!writer) {
        Fail(error, size, ns_error.localizedDescription);
        return nil;
    }

    // The level by the frame's macroblocks: 3.1 takes 3600 (1280x720), 4.1
    // 8192 (1920x1088). Given too low a level, the encoder writes a movie
    // without a frame and says nothing (1920x544 at 3.1).
    int macroblocks = ((width + 15) / 16) * ((height + 15) / 16);
    NSString *profile = macroblocks <= 3600 ? @"H264_Main_3_1" : @"H264_Main_4_1";
    NSDictionary *settings = @{
        AVVideoCodecKey : AVVideoCodecH264,
        AVVideoWidthKey : @(width),
        AVVideoHeightKey : @(height),
        AVVideoCompressionPropertiesKey : @{
            AVVideoAverageBitRateKey : @(bitrate),
            AVVideoMaxKeyFrameIntervalKey : @((int)(fps + 0.5)),
            AVVideoProfileLevelKey : profile,
        },
    };
    AVAssetWriterInput *input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:settings];
    input.expectsMediaDataInRealTime = NO;

    OSType format = full ? kCVPixelFormatType_420YpCbCr8BiPlanarFullRange : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange;
    AVAssetWriterInputPixelBufferAdaptor *adaptor = [AVAssetWriterInputPixelBufferAdaptor
        assetWriterInputPixelBufferAdaptorWithAssetWriterInput:input
                                   sourcePixelBufferAttributes:@{
                                       (id)kCVPixelBufferPixelFormatTypeKey : @(format),
                                       (id)kCVPixelBufferWidthKey : @(width),
                                       (id)kCVPixelBufferHeightKey : @(height),
                                   }];

    if (![writer canAddInput:input]) {
        Fail(error, size, @"the encoder won't take it");
        return nil;
    }
    [writer addInput:input];
    if (![writer startWriting]) {
        Fail(error, size, writer.error.localizedDescription);
        return nil;
    }

    *input_out = input;
    *adaptor_out = adaptor;
    return writer;
}

static int Transcode(const char *src, NSString *dst, char *error, size_t size)
{
    NSString *part = [dst stringByAppendingString:@".part.mp4"];
    NSFileManager *fm = [[NSFileManager alloc] init];
    AVAssetWriter *writer = nil;
    AVAssetWriterInput *input = nil;
    AVAssetWriterInputPixelBufferAdaptor *adaptor = nil;
    NSError *ns_error = nil;

    AVFormatContext *fmt = NULL;
    AVCodecContext *dec = NULL;
    AVPacket *packet = NULL;
    AVFrame *frame = NULL;
    struct SwsContext *sws = NULL;
    AVDictionary *options = NULL;
    AVStream *stream = NULL;
    const AVCodec *codec = NULL;
    int ok = 0, vs, width, height, started = 0, draining = 0;
    double fps, duration, pixels;
    long long bitrate, most;

    [fm removeItemAtPath:part error:nil];

    if (avformat_open_input(&fmt, src, NULL, NULL) < 0) {
        Fail(error, size, @"can't open it");
        goto done;
    }
    avformat_find_stream_info(fmt, NULL);

    vs = av_find_best_stream(fmt, AVMEDIA_TYPE_VIDEO, -1, -1, NULL, 0);
    if (vs < 0) {
        Fail(error, size, @"no video in it");
        goto done;
    }
    stream = fmt->streams[vs];

    codec = avcodec_find_decoder(stream->codecpar->codec_id);
    if (!codec) {
        Fail(error, size, [NSString stringWithFormat:@"no decoder for %s", avcodec_get_name(stream->codecpar->codec_id)]);
        goto done;
    }
    dec = avcodec_alloc_context3(codec);
    avcodec_parameters_to_context(dec, stream->codecpar);
    dec->pkt_timebase = stream->time_base;
    av_dict_set(&options, "threads", "auto", 0);
    if (avcodec_open2(dec, codec, &options) < 0) {
        Fail(error, size, @"can't decode it");
        goto done;
    }

    width = stream->codecpar->width & ~1;
    height = stream->codecpar->height & ~1;
    if (width < 16 || height < 16) {
        Fail(error, size, @"too small");
        goto done;
    }

    fps = av_q2d(stream->avg_frame_rate);
    if (!(fps > 0)) {
        fps = av_q2d(stream->r_frame_rate);
    }
    if (!(fps > 0)) {
        fps = 30;
    }
    duration = fmt->duration > 0 ? (double)fmt->duration / AV_TIME_BASE : 0;
    g_tc_total = stream->nb_frames > 0 ? (int)stream->nb_frames : (int)(duration * fps);
    g_tc_done = 0;

    // As much quality as the movie had: H.264 needs about half again the
    // bits of VP9 for it. Within what the hardware takes.
    pixels = (double)width * height;
    bitrate = fmt->bit_rate > 0 ? fmt->bit_rate * 3 / 2 : (long long)(pixels * fps * 0.15);
    most = (long long)(pixels * fps * 0.35);
    if (bitrate > most) {
        bitrate = most;
    }
    if (bitrate < 500000) {
        bitrate = 500000;
    }

    writer = MakeWriter(part, width, height, fps, bitrate, stream->codecpar->color_range == AVCOL_RANGE_JPEG, &input,
                        &adaptor, error, size);
    if (!writer) {
        goto done;
    }

    packet = av_packet_alloc();
    frame = av_frame_alloc();

    while (1) {
        if (g_tc_cancel) {
            Fail(error, size, @"cancelled");
            goto done;
        }

        if (!draining) {
            if (av_read_frame(fmt, packet) < 0) {
                avcodec_send_packet(dec, NULL);
                draining = 1;
            } else {
                if (packet->stream_index == vs) {
                    avcodec_send_packet(dec, packet);
                }
                av_packet_unref(packet);
            }
        }

        while (1) {
            int r = avcodec_receive_frame(dec, frame);
            if (r == AVERROR(EAGAIN)) {
                break;
            }
            if (r < 0) {
                if (draining) {
                    goto finished;
                }
                break;
            }

            int64_t ts = frame->best_effort_timestamp;
            if (ts == AV_NOPTS_VALUE) {
                ts = frame->pts;
            }
            double seconds = ts == AV_NOPTS_VALUE ? g_tc_done / fps : ts * av_q2d(stream->time_base);
            CMTime time = CMTimeMakeWithSeconds(seconds, 90000);

            if (!started) {
                [writer startSessionAtSourceTime:time];
                started = 1;
            }

            if (!EncodeFrame(writer, input, adaptor, &sws, frame, width, height, time, error, size)) {
                goto done;
            }

            g_tc_done++;
        }
    }

finished:
    [input markAsFinished];
    if (@available(iOS 6.0, *)) {
        dispatch_semaphore_t finished = dispatch_semaphore_create(0);
        [writer finishWritingWithCompletionHandler:^{
          dispatch_semaphore_signal(finished);
        }];
        dispatch_semaphore_wait(finished, DISPATCH_TIME_FOREVER);
    } else {
        [writer finishWriting];
    }

    if (writer.status != AVAssetWriterStatusCompleted) {
        Fail(error, size, writer.error ? writer.error.localizedDescription : @"writing it failed");
        goto done;
    }

    if ([[fm attributesOfItemAtPath:part error:nil] fileSize] < 1024) {
        Fail(error, size, [NSString stringWithFormat:@"the encoder wrote no frames (%dx%d)", width, height]);
        goto done;
    }

    [fm removeItemAtPath:dst error:nil];
    if (![fm moveItemAtPath:part toPath:dst error:&ns_error]) {
        Fail(error, size, ns_error.localizedDescription);
        goto done;
    }
    ok = 1;

done:
    if (!ok) {
        if (writer && writer.status == AVAssetWriterStatusWriting) {
            [writer cancelWriting];
        }
        [fm removeItemAtPath:part error:nil];
    }
    av_dict_free(&options);
    sws_freeContext(sws);
    av_frame_free(&frame);
    av_packet_free(&packet);
    avcodec_free_context(&dec);
    avformat_close_input(&fmt);
    return ok;
}

/* ---------------------------------------------------------------------------
 * _renpy_ios
 */

PyObject *ios_set_video_cache(PyObject *self, PyObject *args)
{
    const char *path = NULL;
    if (!PyArg_ParseTuple(args, "z", &path)) {
        return NULL;
    }
    g_video_cache = path ? [NSString stringWithUTF8String:path] : nil;
    RenPyIosLog("video: copies in %s", path ? path : "(none)");
    Py_RETURN_NONE;
}

PyObject *ios_video_copy_path(PyObject *self, PyObject *args)
{
    const char *cache, *name;
    if (!PyArg_ParseTuple(args, "ss", &cache, &name)) {
        return NULL;
    }
    return PyUnicode_FromString(
        CopyPath([NSString stringWithUTF8String:cache], [NSString stringWithUTF8String:name]).fileSystemRepresentation);
}

PyObject *ios_transcode_video(PyObject *self, PyObject *args)
{
    const char *src, *dst;
    if (!PyArg_ParseTuple(args, "ss", &src, &dst)) {
        return NULL;
    }

    char error[512] = "";
    int ok;
    g_tc_cancel = 0;

    Py_BEGIN_ALLOW_THREADS
    @autoreleasepool {
        ok = Transcode(src, [NSString stringWithUTF8String:dst], error, sizeof(error));
    }
    Py_END_ALLOW_THREADS

    return Py_BuildValue("(is)", ok, error);
}

/* Testing: video_bench(name, frames) reads up to `frames` frames of a
 * copy, as a movie does; (frames read, seconds). */
PyObject *ios_video_bench(PyObject *self, PyObject *args)
{
    const char *name;
    int frames;
    if (!PyArg_ParseTuple(args, "si", &name, &frames)) {
        return NULL;
    }

    int read = 0;
    double seconds = 0;

    Py_BEGIN_ALLOW_THREADS
    double start = (double)SDL_GetTicksNS() / 1e9;
    RenpyIosVideo *video = renpy_ios_video_open(name, 0.0);
    if (video) {
        while (read < frames) {
            double pts;
            int w, h;
            uint8_t *y, *uv;
            if (renpy_ios_video_read(video, &pts, &w, &h, &y, &uv) <= 0) {
                break;
            }
            av_free(y);
            av_free(uv);
            read++;
            if (read % 60 == 0) {
                RenPyIosLog("video bench: %d frames, %.1f s, pts %.2f, %dx%d", read,
                            (double)SDL_GetTicksNS() / 1e9 - start, pts, w, h);
            }
        }
        renpy_ios_video_close(video);
    }
    seconds = (double)SDL_GetTicksNS() / 1e9 - start;
    Py_END_ALLOW_THREADS

    return Py_BuildValue("(id)", read, seconds);
}

PyObject *ios_transcode_progress(PyObject *self, PyObject *args)
{
    return Py_BuildValue("(ii)", g_tc_done, g_tc_total);
}

PyObject *ios_transcode_cancel(PyObject *self, PyObject *args)
{
    g_tc_cancel = 1;
    Py_RETURN_NONE;
}
