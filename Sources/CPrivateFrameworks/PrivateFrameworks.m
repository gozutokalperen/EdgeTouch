#import "PrivateFrameworks.h"
#import <dlfcn.h>
#import <objc/runtime.h>

// Verify exact 96-byte arm64 MTTouch struct layout at compile time.
_Static_assert(sizeof(ETMTTouch) == 96, "ETMTTouch must be 96 bytes on arm64 macOS");

// MARK: - MultitouchSupport.framework

typedef CFArrayRef (*MTDeviceCreateListFn)(void);
typedef ETMTDeviceRef (*MTDeviceCreateDefaultFn)(void);
typedef bool (*MTDeviceIsBuiltInFn)(ETMTDeviceRef);
typedef void (*MTRegisterContactFrameCallbackFn)(ETMTDeviceRef, ETMTContactCallbackFunction);
typedef void (*MTUnregisterContactFrameCallbackFn)(ETMTDeviceRef, ETMTContactCallbackFunction);
typedef void (*MTDeviceStartFn)(ETMTDeviceRef, int32_t);
typedef void (*MTDeviceStopFn)(ETMTDeviceRef);
typedef void (*MTDeviceReleaseFn)(ETMTDeviceRef);

static void *sMTHandle = NULL;
static MTDeviceCreateListFn sMTDeviceCreateList = NULL;
static MTDeviceCreateDefaultFn sMTDeviceCreateDefault = NULL;
static MTDeviceIsBuiltInFn sMTDeviceIsBuiltIn = NULL;
static MTRegisterContactFrameCallbackFn sMTRegisterContactFrameCallback = NULL;
static MTUnregisterContactFrameCallbackFn sMTUnregisterContactFrameCallback = NULL;
static MTDeviceStartFn sMTDeviceStart = NULL;
static MTDeviceStopFn sMTDeviceStop = NULL;
static MTDeviceReleaseFn sMTDeviceRelease = NULL;

bool ETMultitouchLoad(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sMTHandle = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LAZY);
        if (!sMTHandle) {
            return;
        }
        sMTDeviceCreateList = (MTDeviceCreateListFn)dlsym(sMTHandle, "MTDeviceCreateList");
        sMTDeviceCreateDefault = (MTDeviceCreateDefaultFn)dlsym(sMTHandle, "MTDeviceCreateDefault");
        sMTDeviceIsBuiltIn = (MTDeviceIsBuiltInFn)dlsym(sMTHandle, "MTDeviceIsBuiltIn");
        sMTRegisterContactFrameCallback = (MTRegisterContactFrameCallbackFn)dlsym(sMTHandle, "MTRegisterContactFrameCallback");
        sMTUnregisterContactFrameCallback = (MTUnregisterContactFrameCallbackFn)dlsym(sMTHandle, "MTUnregisterContactFrameCallback");
        sMTDeviceStart = (MTDeviceStartFn)dlsym(sMTHandle, "MTDeviceStart");
        sMTDeviceStop = (MTDeviceStopFn)dlsym(sMTHandle, "MTDeviceStop");
        sMTDeviceRelease = (MTDeviceReleaseFn)dlsym(sMTHandle, "MTDeviceRelease");
    });
    return sMTHandle != NULL &&
           sMTRegisterContactFrameCallback != NULL &&
           sMTDeviceStart != NULL &&
           sMTDeviceStop != NULL;
}

CFArrayRef _Nullable ETMTDeviceCreateList(void) {
    if (!ETMultitouchLoad() || !sMTDeviceCreateList) {
        return NULL;
    }
    return sMTDeviceCreateList();
}

ETMTDeviceRef _Nullable ETMTDeviceCreateDefault(void) {
    if (!ETMultitouchLoad() || !sMTDeviceCreateDefault) {
        return NULL;
    }
    return sMTDeviceCreateDefault();
}

bool ETMTDeviceIsBuiltIn(ETMTDeviceRef _Nonnull device) {
    if (!ETMultitouchLoad() || !sMTDeviceIsBuiltIn) {
        return false;
    }
    return sMTDeviceIsBuiltIn(device);
}

void ETMTRegisterContactFrameCallback(ETMTDeviceRef _Nonnull device,
                                      ETMTContactCallbackFunction _Nonnull callback) {
    if (!ETMultitouchLoad() || !sMTRegisterContactFrameCallback) {
        return;
    }
    sMTRegisterContactFrameCallback(device, callback);
}

void ETMTUnregisterContactFrameCallback(ETMTDeviceRef _Nonnull device,
                                        ETMTContactCallbackFunction _Nonnull callback) {
    if (!ETMultitouchLoad() || !sMTUnregisterContactFrameCallback) {
        return;
    }
    sMTUnregisterContactFrameCallback(device, callback);
}

void ETMTDeviceStart(ETMTDeviceRef _Nonnull device, int32_t mode) {
    if (!ETMultitouchLoad() || !sMTDeviceStart) {
        return;
    }
    sMTDeviceStart(device, mode);
}

void ETMTDeviceStop(ETMTDeviceRef _Nonnull device) {
    if (!ETMultitouchLoad() || !sMTDeviceStop) {
        return;
    }
    sMTDeviceStop(device);
}

void ETMTDeviceRetain(ETMTDeviceRef _Nonnull device) {
    if (!device) {
        return;
    }
    CFRetain((CFTypeRef)device);
}

void ETMTDeviceRelease(ETMTDeviceRef _Nonnull device) {
    if (!ETMultitouchLoad() || !sMTDeviceRelease) {
        return;
    }
    sMTDeviceRelease(device);
}

// MARK: - DisplayServices.framework

typedef bool (*DSCanChangeBrightnessFn)(CGDirectDisplayID);
typedef int (*DSGetBrightnessFn)(CGDirectDisplayID, float *);
typedef int (*DSSetBrightnessFn)(CGDirectDisplayID, float);

static void *sDSHandle = NULL;
static DSCanChangeBrightnessFn sDSCanChangeBrightness = NULL;
static DSGetBrightnessFn sDSGetBrightness = NULL;
static DSSetBrightnessFn sDSSetBrightness = NULL;

static void ETDisplayServicesLoad(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sDSHandle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY);
        if (!sDSHandle) {
            return;
        }
        sDSCanChangeBrightness = (DSCanChangeBrightnessFn)dlsym(sDSHandle, "DisplayServicesCanChangeBrightness");
        sDSGetBrightness = (DSGetBrightnessFn)dlsym(sDSHandle, "DisplayServicesGetBrightness");
        sDSSetBrightness = (DSSetBrightnessFn)dlsym(sDSHandle, "DisplayServicesSetBrightness");
    });
}

bool ETDisplayServicesCanChangeBrightness(CGDirectDisplayID display) {
    ETDisplayServicesLoad();
    if (!sDSCanChangeBrightness) {
        return sDSGetBrightness != NULL && sDSSetBrightness != NULL;
    }
    return sDSCanChangeBrightness(display);
}

bool ETDisplayServicesGetBrightness(CGDirectDisplayID display, float * _Nonnull outBrightness) {
    ETDisplayServicesLoad();
    if (!sDSGetBrightness || !outBrightness) {
        return false;
    }
    return sDSGetBrightness(display, outBrightness) == 0;
}

bool ETDisplayServicesSetBrightness(CGDirectDisplayID display, float brightness) {
    ETDisplayServicesLoad();
    if (!sDSSetBrightness) {
        return false;
    }
    float clamped = brightness < 0.0f ? 0.0f : (brightness > 1.0f ? 1.0f : brightness);
    return sDSSetBrightness(display, clamped) == 0;
}

// MARK: - CoreBrightness.framework (KeyboardBrightnessClient)

@protocol ETKeyboardBrightnessClientProto <NSObject>
- (nullable NSArray<NSNumber *> *)copyKeyboardBacklightIDs;
- (float)brightnessForKeyboard:(uint64_t)keyboardID;
- (BOOL)setBrightness:(float)brightness forKeyboard:(uint64_t)keyboardID;
- (BOOL)setBrightness:(float)brightness fadeSpeed:(int32_t)fadeSpeed commit:(BOOL)commit forKeyboard:(uint64_t)keyboardID;
@end

static void *sCBHandle = NULL;
static id<ETKeyboardBrightnessClientProto> sKeyboardClient = nil;
static uint64_t sKeyboardID = 1;

static void ETKeyboardBacklightLoad(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sCBHandle = dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY);
        if (!sCBHandle) {
            return;
        }
        Class cls = objc_getClass("KeyboardBrightnessClient");
        if (!cls) {
            return;
        }
        id instance = [[cls alloc] init];
        if (!instance) {
            return;
        }
        sKeyboardClient = (id<ETKeyboardBrightnessClientProto>)instance;
        if ([sKeyboardClient respondsToSelector:@selector(copyKeyboardBacklightIDs)]) {
            NSArray<NSNumber *> *ids = [sKeyboardClient copyKeyboardBacklightIDs];
            if ([ids isKindOfClass:[NSArray class]] && ids.count > 0) {
                NSNumber *first = ids.firstObject;
                if ([first isKindOfClass:[NSNumber class]]) {
                    sKeyboardID = first.unsignedLongLongValue;
                }
            }
        }
    });
}

bool ETKeyboardBacklightIsAvailable(void) {
    ETKeyboardBacklightLoad();
    return sKeyboardClient != nil &&
           [sKeyboardClient respondsToSelector:@selector(brightnessForKeyboard:)] &&
           ([sKeyboardClient respondsToSelector:@selector(setBrightness:forKeyboard:)] ||
            [sKeyboardClient respondsToSelector:@selector(setBrightness:fadeSpeed:commit:forKeyboard:)]);
}

bool ETKeyboardBacklightGetBrightness(float * _Nonnull outBrightness) {
    if (!ETKeyboardBacklightIsAvailable() || !outBrightness) {
        return false;
    }
    float value = [sKeyboardClient brightnessForKeyboard:sKeyboardID];
    if (value < 0.0f) {
        value = 0.0f;
    } else if (value > 1.0f) {
        value = 1.0f;
    }
    *outBrightness = value;
    return true;
}

bool ETKeyboardBacklightSetBrightness(float brightness) {
    if (!ETKeyboardBacklightIsAvailable()) {
        return false;
    }
    float clamped = brightness < 0.0f ? 0.0f : (brightness > 1.0f ? 1.0f : brightness);
    if ([sKeyboardClient respondsToSelector:@selector(setBrightness:fadeSpeed:commit:forKeyboard:)]) {
        return [sKeyboardClient setBrightness:clamped fadeSpeed:0 commit:YES forKeyboard:sKeyboardID] ? true : false;
    }
    return [sKeyboardClient setBrightness:clamped forKeyboard:sKeyboardID] ? true : false;
}

// MARK: - MediaRemote.framework

typedef void (*MRGetNowPlayingInfoFn)(dispatch_queue_t, void (^)(CFDictionaryRef));
typedef void (*MRGetNowPlayingPIDFn)(dispatch_queue_t, void (^)(pid_t));
typedef bool (*MRSetElapsedTimeFn)(double);
typedef bool (*MRSendCommandFn)(uint32_t, CFDictionaryRef _Nullable);

static void *sMRHandle = NULL;
static MRGetNowPlayingInfoFn sMRGetNowPlayingInfo = NULL;
static MRGetNowPlayingPIDFn sMRGetNowPlayingPID = NULL;
static MRSetElapsedTimeFn sMRSetElapsedTime = NULL;
static MRSendCommandFn sMRSendCommand = NULL;

static NSString *sKeyElapsedTime = nil;
static NSString *sKeyDuration = nil;
static NSString *sKeyTitle = nil;
static NSString *sKeyArtist = nil;
static NSString *sKeyPlaybackRate = nil;
static NSString *sKeyTimestamp = nil;
static NSString *sOptionPlaybackPosition = nil;
static NSString *sOptionSkipInterval = nil;

static NSString *ETResolveStringSymbol(void *handle, const char *sym, NSString *fallback) {
    if (handle) {
        CFStringRef *ptr = (CFStringRef *)dlsym(handle, sym);
        if (ptr && *ptr) {
            return (__bridge NSString *)(*ptr);
        }
    }
    return fallback;
}

static void ETMediaRemoteLoad(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sMRHandle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
        if (sMRHandle) {
            sMRGetNowPlayingInfo = (MRGetNowPlayingInfoFn)dlsym(sMRHandle, "MRMediaRemoteGetNowPlayingInfo");
            sMRGetNowPlayingPID = (MRGetNowPlayingPIDFn)dlsym(sMRHandle, "MRMediaRemoteGetNowPlayingApplicationPID");
            sMRSetElapsedTime = (MRSetElapsedTimeFn)dlsym(sMRHandle, "MRMediaRemoteSetElapsedTime");
            sMRSendCommand = (MRSendCommandFn)dlsym(sMRHandle, "MRMediaRemoteSendCommand");
        }
        sKeyElapsedTime = ETResolveStringSymbol(sMRHandle, "kMRMediaRemoteNowPlayingInfoElapsedTime", @"kMRMediaRemoteNowPlayingInfoElapsedTime");
        sKeyDuration = ETResolveStringSymbol(sMRHandle, "kMRMediaRemoteNowPlayingInfoDuration", @"kMRMediaRemoteNowPlayingInfoDuration");
        sKeyTitle = ETResolveStringSymbol(sMRHandle, "kMRMediaRemoteNowPlayingInfoTitle", @"kMRMediaRemoteNowPlayingInfoTitle");
        sKeyArtist = ETResolveStringSymbol(sMRHandle, "kMRMediaRemoteNowPlayingInfoArtist", @"kMRMediaRemoteNowPlayingInfoArtist");
        sKeyPlaybackRate = ETResolveStringSymbol(sMRHandle, "kMRMediaRemoteNowPlayingInfoPlaybackRate", @"kMRMediaRemoteNowPlayingInfoPlaybackRate");
        sKeyTimestamp = ETResolveStringSymbol(sMRHandle, "kMRMediaRemoteNowPlayingInfoTimestamp", @"kMRMediaRemoteNowPlayingInfoTimestamp");
        sOptionPlaybackPosition = ETResolveStringSymbol(sMRHandle, "kMRMediaRemoteOptionPlaybackPosition", @"kMRMediaRemoteOptionPlaybackPosition");
        sOptionSkipInterval = ETResolveStringSymbol(sMRHandle, "kMRMediaRemoteOptionSkipInterval", @"kMRMediaRemoteOptionSkipInterval");
    });
}

bool ETMediaRemoteIsAvailable(void) {
    ETMediaRemoteLoad();
    return sMRHandle != NULL &&
           sMRGetNowPlayingInfo != NULL &&
           (sMRSetElapsedTime != NULL || sMRSendCommand != NULL);
}

void ETMediaRemoteGetNowPlayingInfo(dispatch_queue_t _Nonnull queue,
                                    void (^ _Nonnull completion)(NSDictionary * _Nullable info)) {
    ETMediaRemoteLoad();
    if (!sMRGetNowPlayingInfo) {
        dispatch_async(queue, ^{
            completion(nil);
        });
        return;
    }
    sMRGetNowPlayingInfo(queue, ^(CFDictionaryRef info) {
        NSDictionary *bridged = info ? (__bridge NSDictionary *)info : nil;
        completion(bridged);
    });
}

void ETMediaRemoteGetNowPlayingPID(dispatch_queue_t _Nonnull queue,
                                   void (^ _Nonnull completion)(pid_t pid)) {
    ETMediaRemoteLoad();
    if (!sMRGetNowPlayingPID) {
        dispatch_async(queue, ^{
            completion(0);
        });
        return;
    }
    sMRGetNowPlayingPID(queue, ^(pid_t pid) {
        completion(pid);
    });
}

bool ETMediaRemoteSetElapsedTime(double elapsedSeconds) {
    ETMediaRemoteLoad();
    if (!sMRSetElapsedTime) {
        return false;
    }
    double clamped = elapsedSeconds < 0.0 ? 0.0 : elapsedSeconds;
    return sMRSetElapsedTime(clamped);
}

bool ETMediaRemoteSeekToPlaybackPosition(double elapsedSeconds) {
    ETMediaRemoteLoad();
    if (!sMRSendCommand || !sOptionPlaybackPosition) {
        return false;
    }
    double clamped = elapsedSeconds < 0.0 ? 0.0 : elapsedSeconds;
    NSDictionary *options = @{ sOptionPlaybackPosition : @(clamped) };
    return sMRSendCommand(ETMRCommandChangePlaybackPosition, (__bridge CFDictionaryRef)options);
}

bool ETMediaRemoteSendSkipCommand(bool forward, double intervalSeconds) {
    ETMediaRemoteLoad();
    if (!sMRSendCommand) {
        return false;
    }
    double interval = intervalSeconds > 0.0 ? intervalSeconds : 5.0;
    uint32_t command = forward ? ETMRCommandSkipForward : ETMRCommandSkipBackward;
    NSDictionary *options = sOptionSkipInterval ? @{ sOptionSkipInterval : @(interval) } : nil;
    return sMRSendCommand(command, (__bridge CFDictionaryRef)options);
}

bool ETMediaRemoteSendCommand(uint32_t command) {
    ETMediaRemoteLoad();
    if (!sMRSendCommand) {
        return false;
    }
    return sMRSendCommand(command, NULL);
}

NSString * _Nonnull ETMediaRemoteKeyElapsedTime(void) {
    ETMediaRemoteLoad();
    return sKeyElapsedTime;
}

NSString * _Nonnull ETMediaRemoteKeyDuration(void) {
    ETMediaRemoteLoad();
    return sKeyDuration;
}

NSString * _Nonnull ETMediaRemoteKeyTitle(void) {
    ETMediaRemoteLoad();
    return sKeyTitle;
}

NSString * _Nonnull ETMediaRemoteKeyArtist(void) {
    ETMediaRemoteLoad();
    return sKeyArtist;
}

NSString * _Nonnull ETMediaRemoteKeyPlaybackRate(void) {
    ETMediaRemoteLoad();
    return sKeyPlaybackRate;
}

NSString * _Nonnull ETMediaRemoteKeyTimestamp(void) {
    ETMediaRemoteLoad();
    return sKeyTimestamp;
}
