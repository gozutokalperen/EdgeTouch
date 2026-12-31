#ifndef PRIVATE_FRAMEWORKS_H
#define PRIVATE_FRAMEWORKS_H

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// MARK: - MultitouchSupport.framework (arm64 layout, 96 bytes per MTTouch)

typedef struct {
    float x;
    float y;
} ETMTPoint;

typedef struct {
    ETMTPoint position;
    ETMTPoint velocity;
} ETMTVector;

typedef struct {
    int32_t frame;
    double timestamp;
    int32_t pathIndex;
    int32_t state;
    int32_t fingerID;
    int32_t handID;
    ETMTVector normalizedVector;
    float zTotal;
    int32_t field9;
    float angle;
    float majorAxis;
    float minorAxis;
    ETMTVector absoluteVector;
    int32_t field14;
    int32_t field15;
    float zDensity;
} ETMTTouch;

typedef void *ETMTDeviceRef;
typedef void (*ETMTContactCallbackFunction)(ETMTDeviceRef _Nonnull device,
                                            ETMTTouch * _Nullable data,
                                            int32_t nFingers,
                                            double timestamp,
                                            int32_t frame);

bool ETMultitouchLoad(void);
CFArrayRef _Nullable ETMTDeviceCreateList(void);
ETMTDeviceRef _Nullable ETMTDeviceCreateDefault(void);
bool ETMTDeviceIsBuiltIn(ETMTDeviceRef _Nonnull device);
void ETMTRegisterContactFrameCallback(ETMTDeviceRef _Nonnull device,
                                      ETMTContactCallbackFunction _Nonnull callback);
void ETMTUnregisterContactFrameCallback(ETMTDeviceRef _Nonnull device,
                                        ETMTContactCallbackFunction _Nonnull callback);
void ETMTDeviceStart(ETMTDeviceRef _Nonnull device, int32_t mode);
void ETMTDeviceStop(ETMTDeviceRef _Nonnull device);
void ETMTDeviceRetain(ETMTDeviceRef _Nonnull device);
void ETMTDeviceRelease(ETMTDeviceRef _Nonnull device);

// MARK: - DisplayServices.framework

bool ETDisplayServicesCanChangeBrightness(CGDirectDisplayID display);
bool ETDisplayServicesGetBrightness(CGDirectDisplayID display, float * _Nonnull outBrightness);
bool ETDisplayServicesSetBrightness(CGDirectDisplayID display, float brightness);

// MARK: - CoreBrightness.framework (KeyboardBrightnessClient)

bool ETKeyboardBacklightIsAvailable(void);
bool ETKeyboardBacklightGetBrightness(float * _Nonnull outBrightness);
bool ETKeyboardBacklightSetBrightness(float brightness);

// MARK: - MediaRemote.framework

typedef enum : uint32_t {
    ETMRCommandPlay = 0,
    ETMRCommandPause = 1,
    ETMRCommandTogglePlayPause = 2,
    ETMRCommandNextTrack = 4,
    ETMRCommandPreviousTrack = 5,
    ETMRCommandBeginFastForward = 8,
    ETMRCommandEndFastForward = 9,
    ETMRCommandBeginRewind = 10,
    ETMRCommandEndRewind = 11,
    ETMRCommandSkipForward = 17,
    ETMRCommandSkipBackward = 18,
    ETMRCommandChangePlaybackPosition = 24
} ETMRCommand;

bool ETMediaRemoteIsAvailable(void);
void ETMediaRemoteGetNowPlayingInfo(dispatch_queue_t _Nonnull queue,
                                    void (^ _Nonnull completion)(NSDictionary * _Nullable info));
void ETMediaRemoteGetNowPlayingPID(dispatch_queue_t _Nonnull queue,
                                   void (^ _Nonnull completion)(pid_t pid));
bool ETMediaRemoteSetElapsedTime(double elapsedSeconds);
bool ETMediaRemoteSeekToPlaybackPosition(double elapsedSeconds);
bool ETMediaRemoteSendSkipCommand(bool forward, double intervalSeconds);
bool ETMediaRemoteSendCommand(uint32_t command);

NSString * _Nonnull ETMediaRemoteKeyElapsedTime(void);
NSString * _Nonnull ETMediaRemoteKeyDuration(void);
NSString * _Nonnull ETMediaRemoteKeyTitle(void);
NSString * _Nonnull ETMediaRemoteKeyArtist(void);
NSString * _Nonnull ETMediaRemoteKeyPlaybackRate(void);
NSString * _Nonnull ETMediaRemoteKeyTimestamp(void);

#ifdef __cplusplus
}
#endif

#endif /* PRIVATE_FRAMEWORKS_H */
