import Foundation
import AppKit
import CoreAudio
import AudioToolbox
import CoreGraphics
import CPrivateFrameworks

// MARK: - Keyboard Backlight EMA Filter & Write Gate

/// Smooths raw multitouch deltas via an Exponential Moving Average (EMA) filter and
/// throttles CoreBrightness writes to ~28 Hz (36 ms) with a minimum step threshold
/// to eliminate visible keyboard LED flickering during continuous edge slides.
public struct KeyboardBacklightFilter: Sendable {
    public static let defaultEMAAlpha: Float = 0.35
    public static let defaultMinWriteInterval: TimeInterval = 0.036 // ~27.8 Hz
    public static let defaultMinStepDelta: Float = 0.015
    public static let endpointSnapMargin: Float = 0.008

    public private(set) var smoothedValue: Float
    public private(set) var lastWrittenValue: Float
    public private(set) var lastWriteTime: TimeInterval

    private let alpha: Float
    private let minWriteInterval: TimeInterval
    private let minStepDelta: Float

    public init(
        initialValue: Float = 0.5,
        alpha: Float = KeyboardBacklightFilter.defaultEMAAlpha,
        minWriteInterval: TimeInterval = KeyboardBacklightFilter.defaultMinWriteInterval,
        minStepDelta: Float = KeyboardBacklightFilter.defaultMinStepDelta
    ) {
        let clamped = min(max(initialValue, 0.0), 1.0)
        self.smoothedValue = clamped
        self.lastWrittenValue = clamped
        self.lastWriteTime = 0
        self.alpha = min(max(alpha, 0.05), 1.0)
        self.minWriteInterval = max(minWriteInterval, 0.0)
        self.minStepDelta = max(minStepDelta, 0.0)
    }

    public mutating func reset(to initialValue: Float, now: TimeInterval = 0) {
        let clamped = min(max(initialValue, 0.0), 1.0)
        smoothedValue = clamped
        lastWrittenValue = clamped
        lastWriteTime = now
    }

    /// Updates EMA state with a new clamped raw target and returns the smoothed value.
    @discardableResult
    public mutating func update(rawTarget: Float) -> Float {
        let clamped = min(max(rawTarget, 0.0), 1.0)
        if clamped <= Self.endpointSnapMargin {
            smoothedValue = 0.0
        } else if clamped >= 1.0 - Self.endpointSnapMargin {
            smoothedValue = 1.0
        } else {
            smoothedValue = smoothedValue + alpha * (clamped - smoothedValue)
            if smoothedValue <= Self.endpointSnapMargin {
                smoothedValue = 0.0
            } else if smoothedValue >= 1.0 - Self.endpointSnapMargin {
                smoothedValue = 1.0
            }
        }
        return smoothedValue
    }

    /// Returns the value to write to hardware if timing & delta thresholds pass (or `force == true`), else `nil`.
    public mutating func consumeWriteIfNeeded(now: TimeInterval, force: Bool = false) -> Float? {
        let delta = abs(smoothedValue - lastWrittenValue)
        if force {
            guard delta >= 0.001 else { return nil }
            lastWrittenValue = smoothedValue
            lastWriteTime = now
            return smoothedValue
        }

        let elapsed = now - lastWriteTime
        guard elapsed >= minWriteInterval else { return nil }
        guard delta >= minStepDelta else { return nil }
        lastWrittenValue = smoothedValue
        lastWriteTime = now
        return smoothedValue
    }

    /// Remaining seconds before the next throttled hardware write window opens.
    public func remainingThrottleDelay(now: TimeInterval) -> TimeInterval {
        max(0.0, minWriteInterval - (now - lastWriteTime))
    }
}

// MARK: - System Controller

public final class SystemController {
    public typealias HUDUpdateHandler = @Sendable (HUDDisplayState) -> Void
    public typealias GestureEndHandler = @Sendable () -> Void

    private enum MediaBackend {
        case none
        case mediaRemote(appName: String?)
        case music
        case tv
        case spotify
        case quickTime
        case vlc
        case browserJS(bundleID: String, appName: String)
        case keyOrMediaFallback(appName: String?, hasMediaRemoteSession: Bool, frontmostIsMediaApp: Bool)

        var displayAppName: String? {
            switch self {
            case .none: return nil
            case .mediaRemote(let appName): return appName
            case .music: return "Music"
            case .tv: return "TV"
            case .spotify: return "Spotify"
            case .quickTime: return "QuickTime Player"
            case .vlc: return "VLC"
            case .browserJS(_, let appName): return appName
            case .keyOrMediaFallback(let appName, _, _): return appName
            }
        }
    }

    private struct BrowserDefinition {
        let bundleID: String
        let appName: String
        let isSafari: Bool
    }

    private static let supportedBrowsers: [BrowserDefinition] = [
        BrowserDefinition(bundleID: "com.apple.Safari", appName: "Safari", isSafari: true),
        BrowserDefinition(bundleID: "com.google.Chrome", appName: "Google Chrome", isSafari: false),
        BrowserDefinition(bundleID: "company.thebrowser.Browser", appName: "Arc", isSafari: false),
        BrowserDefinition(bundleID: "com.brave.Browser", appName: "Brave Browser", isSafari: false),
        BrowserDefinition(bundleID: "com.microsoft.edgemac", appName: "Microsoft Edge", isSafari: false),
        BrowserDefinition(bundleID: "com.vivaldi.Vivaldi", appName: "Vivaldi", isSafari: false),
        BrowserDefinition(bundleID: "com.operasoftware.Opera", appName: "Opera", isSafari: false),
        BrowserDefinition(bundleID: "org.mozilla.firefox", appName: "Firefox", isSafari: false)
    ]

    private static let mediaAppBundleIDs: Set<String> = [
        "com.apple.Music",
        "com.spotify.client",
        "com.apple.TV",
        "com.apple.QuickTimePlayerX",
        "org.videolan.vlc",
        "com.colliderli.iina",
        "io.mpv",
        "com.apple.Safari",
        "com.google.Chrome",
        "company.thebrowser.Browser",
        "com.brave.Browser",
        "com.microsoft.edgemac",
        "com.vivaldi.Vivaldi",
        "com.operasoftware.Opera",
        "org.mozilla.firefox"
    ]

    // NX_KEYTYPE_FAST (19) and NX_KEYTYPE_REWIND (20) from IOKit/hidsystem/ev_keymap.h
    private static let nxKeyTypeFast: Int32 = 19
    private static let nxKeyTypeRewind: Int32 = 20
    private static let mediaJitterThreshold: Float = 0.0025

    // Dedicated isolated serial queues per hardware subsystem so slow IPC never blocks other controls or UI.
    private let volumeQueue = DispatchQueue(label: "com.alperengozutok.EdgeTouch.volume", qos: .userInteractive)
    private let displayQueue = DispatchQueue(label: "com.alperengozutok.EdgeTouch.display", qos: .userInteractive)
    private let keyboardBacklightQueue = DispatchQueue(label: "com.alperengozutok.EdgeTouch.keyboardBacklight", qos: .userInteractive)
    private let mediaProbeQueue = DispatchQueue(label: "com.alperengozutok.EdgeTouch.media.probe", qos: .userInteractive, attributes: .concurrent)
    private let mediaSeekQueue = DispatchQueue(label: "com.alperengozutok.EdgeTouch.media.seek", qos: .userInteractive)
    private let stateLock = NSLock()

    // Coalesced async hardware writes for lag-free optimistic UI.
    private var volumeAccumulator: Float = 0.5
    private var volumeAvailable: Bool = true
    private var pendingVolumeWrite: Float?
    private var volumeWriteInFlight: Bool = false

    private var displayBrightnessAccumulator: Float = 0.5
    private var displayBrightnessAvailable: Bool = true
    private var pendingDisplayWrite: Float?
    private var displayWriteInFlight: Bool = false

    private var keyboardBrightnessAccumulator: Float = 0.5
    private var keyboardBrightnessAvailable: Bool = true
    private var keyboardFilter = KeyboardBacklightFilter()
    private var keyboardWriteWorkItem: DispatchWorkItem?
    private var keyboardWriteInFlight: Bool = false
    private var pendingKeyboardWrite: Float?

    // Media scrub state (accessed strictly under stateLock).
    private var isMediaGestureActive: Bool = false
    private var mediaSessionID: UInt64 = 0
    private var mediaBackend: MediaBackend = .none
    private var mediaElapsed: Double = 0
    private var mediaDuration: Double = 0
    private var mediaTitle: String?
    private var mediaDeltaAccumulator: Double = 0
    private var mediaLastDispatchTime: TimeInterval = 0
    private var mediaLastPulseTime: TimeInterval = 0
    private var mediaSeekInFlight: Bool = false
    private var mediaLatestSeekTarget: Double?
    private var mediaKeyStepAccumulator: Double = 0
    private var mediaScrubbingForward: Bool = true
    private var failedBrowserJSBundleIDs: Set<String> = []
    private var automationDeniedApps: Set<String> = []

    // One-time-per-session permission prompts so we never fail silently or spam alerts.
    private var didPromptAccessibility: Bool = false
    private var promptedAutomationApps: Set<String> = []

    private let onHUDUpdate: HUDUpdateHandler
    private let onGestureEnd: GestureEndHandler

    public init(onHUDUpdate: @escaping HUDUpdateHandler, onGestureEnd: @escaping GestureEndHandler) {
        self.onHUDUpdate = onHUDUpdate
        self.onGestureEnd = onGestureEnd
    }

    /// Adaptive scrub span (seconds per full 0.0 -> 1.0 trackpad drag) scaled naturally by duration.
    public static func mediaScrubSpanSeconds(forDuration duration: Double) -> Double {
        guard duration > 0 else {
            return 60.0
        }
        if duration <= 300.0 {
            return min(max(duration * 0.35, 25.0), 105.0)
        }
        if duration <= 1800.0 {
            return min(max(duration * 0.22, 105.0), 210.0)
        }
        return min(max(duration * 0.12, 210.0), 420.0)
    }

    public func handle(_ events: [EdgeGestureEvent]) {
        for event in events {
            switch event {
            case .began(let zone):
                beginGesture(zone: zone)
            case .changed(let zone, let delta):
                updateGesture(zone: zone, delta: delta)
            case .ended(let zone):
                endGesture(zone: zone)
            }
        }
    }

    // MARK: - Gesture Lifecycle

    private func beginGesture(zone: EdgeZone) {
        switch zone {
        case .right:
            let reading = readSystemVolume()
            stateLock.lock()
            volumeAccumulator = reading.value
            volumeAvailable = reading.available
            stateLock.unlock()
            onHUDUpdate(makeVolumeHUD(value: reading.value, available: reading.available))

        case .left:
            let reading = readDisplayBrightness()
            stateLock.lock()
            displayBrightnessAccumulator = reading.value
            displayBrightnessAvailable = reading.available
            stateLock.unlock()
            onHUDUpdate(makeDisplayHUD(value: reading.value, available: reading.available))

        case .top:
            let reading = readKeyboardBrightness()
            let now = ProcessInfo.processInfo.systemUptime
            stateLock.lock()
            keyboardWriteWorkItem?.cancel()
            keyboardWriteWorkItem = nil
            pendingKeyboardWrite = nil
            keyboardBrightnessAccumulator = reading.value
            keyboardBrightnessAvailable = reading.available
            keyboardFilter.reset(to: reading.value, now: now)
            stateLock.unlock()
            onHUDUpdate(makeKeyboardHUD(value: reading.value, available: reading.available))

        case .bottom:
            stateLock.lock()
            mediaSessionID &+= 1
            let sessionID = mediaSessionID
            isMediaGestureActive = true
            mediaBackend = .none
            mediaElapsed = 0
            mediaDuration = 0
            mediaTitle = nil
            mediaDeltaAccumulator = 0
            mediaLatestSeekTarget = nil
            mediaKeyStepAccumulator = 0
            mediaLastDispatchTime = 0
            mediaLastPulseTime = 0
            mediaScrubbingForward = true
            stateLock.unlock()

            onHUDUpdate(
                HUDDisplayState(
                    zone: .bottom,
                    value: 0.5,
                    displayText: L10n.string("hud.media.scrub_title"),
                    subtitle: L10n.string("hud.media.detecting"),
                    symbolName: "forward.fill",
                    isScrubbingForward: true,
                    isUnavailable: false
                )
            )
            probeActiveMediaSession(sessionID: sessionID)
        }
    }

    private func updateGesture(zone: EdgeZone, delta: Float) {
        switch zone {
        case .right:
            stateLock.lock()
            let available = volumeAvailable
            let next = min(max(volumeAccumulator + delta, 0.0), 1.0)
            volumeAccumulator = next
            stateLock.unlock()

            // Optimistic UI update FIRST — zero waiting on CoreAudio IPC.
            onHUDUpdate(makeVolumeHUD(value: next, available: available))
            if available {
                scheduleVolumeWrite(next)
            }

        case .left:
            stateLock.lock()
            let available = displayBrightnessAvailable
            let next = min(max(displayBrightnessAccumulator + delta, 0.0), 1.0)
            displayBrightnessAccumulator = next
            stateLock.unlock()

            // Optimistic UI update FIRST — zero waiting on DisplayServices IPC.
            onHUDUpdate(makeDisplayHUD(value: next, available: available))
            if available {
                scheduleDisplayWrite(next)
            }

        case .top:
            let now = ProcessInfo.processInfo.systemUptime
            stateLock.lock()
            let available = keyboardBrightnessAvailable
            let nextRaw = min(max(keyboardBrightnessAccumulator + delta, 0.0), 1.0)
            keyboardBrightnessAccumulator = nextRaw
            let smoothed = keyboardFilter.update(rawTarget: nextRaw)
            let immediateWrite = available ? keyboardFilter.consumeWriteIfNeeded(now: now, force: false) : nil
            let delay = keyboardFilter.remainingThrottleDelay(now: now)
            stateLock.unlock()

            // Optimistic UI update FIRST — zero waiting on CoreBrightness IPC.
            onHUDUpdate(makeKeyboardHUD(value: smoothed, available: available))
            if available {
                if let immediateWrite {
                    cancelScheduledKeyboardWrite()
                    enqueueKeyboardBacklightWrite(immediateWrite)
                } else {
                    scheduleDelayedKeyboardFlush(after: delay)
                }
            }

        case .bottom:
            // Filter out tiny jitter (roughly 2-3 px) while responding immediately on meaningful drags.
            guard abs(delta) >= Self.mediaJitterThreshold else { return }
            handleMediaScrubDelta(delta)
        }
    }

    private func endGesture(zone: EdgeZone) {
        if zone == .top {
            let now = ProcessInfo.processInfo.systemUptime
            stateLock.lock()
            keyboardWriteWorkItem?.cancel()
            keyboardWriteWorkItem = nil
            let available = keyboardBrightnessAvailable
            let finalWrite = available ? keyboardFilter.consumeWriteIfNeeded(now: now, force: true) : nil
            stateLock.unlock()
            if let finalWrite {
                enqueueKeyboardBacklightWrite(finalWrite)
            }
        } else if zone == .bottom {
            stateLock.lock()
            isMediaGestureActive = false
            let backend = mediaBackend
            let finalTarget = mediaLatestSeekTarget
            let sessionID = mediaSessionID
            mediaSessionID &+= 1
            stateLock.unlock()

            if let finalTarget {
                enqueueCoalescedSeek(backend: backend, targetSeconds: finalTarget, sessionID: sessionID)
            }
        }
        onGestureEnd()
    }

    // MARK: - Coalesced Async Hardware Writers (Zero UI/Touch Lag & Zero LED Flicker)

    private func scheduleVolumeWrite(_ value: Float) {
        stateLock.lock()
        pendingVolumeWrite = value
        if volumeWriteInFlight {
            stateLock.unlock()
            return
        }
        volumeWriteInFlight = true
        stateLock.unlock()

        volumeQueue.async { [weak self] in
            guard let self else { return }
            while true {
                self.stateLock.lock()
                guard let target = self.pendingVolumeWrite else {
                    self.volumeWriteInFlight = false
                    self.stateLock.unlock()
                    return
                }
                self.pendingVolumeWrite = nil
                self.stateLock.unlock()
                self.writeSystemVolume(target)
            }
        }
    }

    private func scheduleDisplayWrite(_ value: Float) {
        stateLock.lock()
        pendingDisplayWrite = value
        if displayWriteInFlight {
            stateLock.unlock()
            return
        }
        displayWriteInFlight = true
        stateLock.unlock()

        displayQueue.async { [weak self] in
            guard let self else { return }
            while true {
                self.stateLock.lock()
                guard let target = self.pendingDisplayWrite else {
                    self.displayWriteInFlight = false
                    self.stateLock.unlock()
                    return
                }
                self.pendingDisplayWrite = nil
                self.stateLock.unlock()
                self.writeDisplayBrightness(target)
            }
        }
    }

    private func cancelScheduledKeyboardWrite() {
        stateLock.lock()
        keyboardWriteWorkItem?.cancel()
        keyboardWriteWorkItem = nil
        stateLock.unlock()
    }

    private func scheduleDelayedKeyboardFlush(after delay: TimeInterval) {
        stateLock.lock()
        guard keyboardWriteWorkItem == nil else {
            stateLock.unlock()
            return
        }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let now = ProcessInfo.processInfo.systemUptime
            self.stateLock.lock()
            self.keyboardWriteWorkItem = nil
            let valueToWrite = self.keyboardBrightnessAvailable
                ? self.keyboardFilter.consumeWriteIfNeeded(now: now, force: false)
                : nil
            self.stateLock.unlock()
            if let valueToWrite {
                self.enqueueKeyboardBacklightWrite(valueToWrite)
            }
        }
        keyboardWriteWorkItem = work
        stateLock.unlock()

        keyboardBacklightQueue.asyncAfter(deadline: .now() + max(delay, 0.005), execute: work)
    }

    private func enqueueKeyboardBacklightWrite(_ value: Float) {
        stateLock.lock()
        pendingKeyboardWrite = value
        if keyboardWriteInFlight {
            stateLock.unlock()
            return
        }
        keyboardWriteInFlight = true
        stateLock.unlock()

        keyboardBacklightQueue.async { [weak self] in
            guard let self else { return }
            while true {
                self.stateLock.lock()
                guard let target = self.pendingKeyboardWrite else {
                    self.keyboardWriteInFlight = false
                    self.stateLock.unlock()
                    return
                }
                self.pendingKeyboardWrite = nil
                self.stateLock.unlock()
                self.writeKeyboardBrightness(target)
            }
        }
    }

    // MARK: - CoreAudio Volume

    private func defaultOutputDeviceID() -> AudioObjectID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var deviceID = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        )
        return (status == noErr && deviceID != kAudioObjectUnknown) ? deviceID : nil
    }

    private func readSystemVolume() -> (value: Float, available: Bool) {
        guard let deviceID = defaultOutputDeviceID() else {
            return (0.0, false)
        }

        var virtualAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &virtualAddress) {
            var settable: DarwinBoolean = false
            AudioObjectIsPropertySettable(deviceID, &virtualAddress, &settable)
            var volume: Float32 = 0
            var size = UInt32(MemoryLayout<Float32>.size)
            let status = AudioObjectGetPropertyData(deviceID, &virtualAddress, 0, nil, &size, &volume)
            if status == noErr {
                let effective = isOutputMuted(deviceID) ? 0.0 : volume
                return (min(max(effective, 0.0), 1.0), settable.boolValue)
            }
        }

        for channel: UInt32 in [1, 0] {
            var chAddress = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: channel
            )
            if AudioObjectHasProperty(deviceID, &chAddress) {
                var settable: DarwinBoolean = false
                AudioObjectIsPropertySettable(deviceID, &chAddress, &settable)
                var volume: Float32 = 0
                var size = UInt32(MemoryLayout<Float32>.size)
                if AudioObjectGetPropertyData(deviceID, &chAddress, 0, nil, &size, &volume) == noErr {
                    let effective = isOutputMuted(deviceID) ? 0.0 : volume
                    return (min(max(effective, 0.0), 1.0), settable.boolValue)
                }
            }
        }

        return (0.0, false)
    }

    private func writeSystemVolume(_ value: Float) {
        guard let deviceID = defaultOutputDeviceID() else { return }
        var clamped = Float32(min(max(value, 0.0), 1.0))
        let size = UInt32(MemoryLayout<Float32>.size)

        var wrote = false
        var virtualAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &virtualAddress) {
            var settable: DarwinBoolean = false
            AudioObjectIsPropertySettable(deviceID, &virtualAddress, &settable)
            if settable.boolValue {
                let status = AudioObjectSetPropertyData(deviceID, &virtualAddress, 0, nil, size, &clamped)
                wrote = (status == noErr)
            }
        }

        if !wrote {
            for channel: UInt32 in [1, 2, 0] {
                var chAddress = AudioObjectPropertyAddress(
                    mSelector: kAudioDevicePropertyVolumeScalar,
                    mScope: kAudioDevicePropertyScopeOutput,
                    mElement: channel
                )
                if AudioObjectHasProperty(deviceID, &chAddress) {
                    var settable: DarwinBoolean = false
                    AudioObjectIsPropertySettable(deviceID, &chAddress, &settable)
                    if settable.boolValue {
                        AudioObjectSetPropertyData(deviceID, &chAddress, 0, nil, size, &clamped)
                    }
                }
            }
        }

        setOutputMuted(deviceID, muted: clamped <= 0.004)
    }

    private func isOutputMuted(_ deviceID: AudioObjectID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &address) else { return false }
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &muted) == noErr else {
            return false
        }
        return muted != 0
    }

    private func setOutputMuted(_ deviceID: AudioObjectID, muted: Bool) {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &address) else { return }
        var settable: DarwinBoolean = false
        AudioObjectIsPropertySettable(deviceID, &address, &settable)
        guard settable.boolValue else { return }
        var flag: UInt32 = muted ? 1 : 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &flag)
    }

    private func makeVolumeHUD(value: Float, available: Bool) -> HUDDisplayState {
        let pct = Int(round(min(max(value, 0.0), 1.0) * 100))
        let symbol: String
        if !available || pct == 0 {
            symbol = "speaker.slash.fill"
        } else if pct < 34 {
            symbol = "speaker.wave.1.fill"
        } else if pct < 67 {
            symbol = "speaker.wave.2.fill"
        } else {
            symbol = "speaker.wave.3.fill"
        }
        return HUDDisplayState(
            zone: .right,
            value: value,
            displayText: available ? "\(pct)%" : L10n.string("hud.volume.fixed_output"),
            subtitle: available ? nil : L10n.string("hud.volume.locked_subtitle"),
            symbolName: symbol,
            isUnavailable: !available
        )
    }

    // MARK: - DisplayServices Brightness

    private func builtInDisplayID() -> CGDirectDisplayID {
        var displayCount: UInt32 = 0
        if CGGetOnlineDisplayList(0, nil, &displayCount) == .success, displayCount > 0 {
            var displays = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
            if CGGetOnlineDisplayList(displayCount, &displays, &displayCount) == .success {
                if let builtIn = displays.first(where: { CGDisplayIsBuiltin($0) != 0 }) {
                    return builtIn
                }
            }
        }
        return CGMainDisplayID()
    }

    private func readDisplayBrightness() -> (value: Float, available: Bool) {
        let displayID = builtInDisplayID()
        guard ETDisplayServicesCanChangeBrightness(displayID) else {
            return (0.0, false)
        }
        var value: Float = 0.5
        if ETDisplayServicesGetBrightness(displayID, &value) {
            return (min(max(value, 0.0), 1.0), true)
        }
        return (0.5, false)
    }

    private func writeDisplayBrightness(_ value: Float) {
        let displayID = builtInDisplayID()
        _ = ETDisplayServicesSetBrightness(displayID, min(max(value, 0.0), 1.0))
    }

    private func makeDisplayHUD(value: Float, available: Bool) -> HUDDisplayState {
        let pct = Int(round(min(max(value, 0.0), 1.0) * 100))
        let symbol = pct < 50 ? "sun.min.fill" : "sun.max.fill"
        return HUDDisplayState(
            zone: .left,
            value: value,
            displayText: available ? "\(pct)%" : L10n.string("hud.common.unavailable"),
            subtitle: available ? nil : L10n.string("hud.display.not_found"),
            symbolName: symbol,
            isUnavailable: !available
        )
    }

    // MARK: - CoreBrightness Keyboard Backlight

    private func readKeyboardBrightness() -> (value: Float, available: Bool) {
        guard ETKeyboardBacklightIsAvailable() else {
            return (0.0, false)
        }
        var value: Float = 0.5
        if ETKeyboardBacklightGetBrightness(&value) {
            return (min(max(value, 0.0), 1.0), true)
        }
        return (0.0, false)
    }

    private func writeKeyboardBrightness(_ value: Float) {
        _ = ETKeyboardBacklightSetBrightness(min(max(value, 0.0), 1.0))
    }

    private func makeKeyboardHUD(value: Float, available: Bool) -> HUDDisplayState {
        let pct = Int(round(min(max(value, 0.0), 1.0) * 100))
        let symbol = pct < 45 ? "light.min" : "light.max"
        return HUDDisplayState(
            zone: .top,
            value: value,
            displayText: available ? "\(pct)%" : L10n.string("hud.common.unavailable"),
            subtitle: available ? nil : L10n.string("hud.keyboard.unavailable"),
            symbolName: symbol,
            isUnavailable: !available
        )
    }

    // MARK: - Universal Media Scrubbing (MediaRemote -> AppleScript -> CGEvent / Media Keys)

    private struct ResolvedMediaSession {
        let backend: MediaBackend
        let elapsed: Double
        let duration: Double
        let title: String?
    }

    private func probeActiveMediaSession(sessionID: UInt64) {
        mediaProbeQueue.async { [weak self] in
            guard let self else { return }

            let resultLock = NSLock()
            var nowPlayingPID: pid_t = 0
            var mrInfo: (elapsed: Double, duration: Double, title: String?)?
            var hasMRSession = false

            if ETMediaRemoteIsAvailable() {
                let callbackQueue = DispatchQueue.global(qos: .userInteractive)
                let group = DispatchGroup()

                group.enter()
                ETMediaRemoteGetNowPlayingPID(callbackQueue) { pid in
                    resultLock.lock()
                    nowPlayingPID = pid
                    resultLock.unlock()
                    group.leave()
                }

                group.enter()
                ETMediaRemoteGetNowPlayingInfo(callbackQueue) { info in
                    if let info, !info.isEmpty {
                        let elapsedKey = ETMediaRemoteKeyElapsedTime()
                        let durationKey = ETMediaRemoteKeyDuration()
                        let titleKey = ETMediaRemoteKeyTitle()
                        let rateKey = ETMediaRemoteKeyPlaybackRate()
                        let tsKey = ETMediaRemoteKeyTimestamp()

                        var parsed: (Double, Double, String?)?
                        if let rawElapsed = (info[elapsedKey] as? NSNumber)?.doubleValue,
                           let rawDuration = (info[durationKey] as? NSNumber)?.doubleValue,
                           rawDuration > 0 {
                            var adjustedElapsed = rawElapsed
                            let rate = (info[rateKey] as? NSNumber)?.doubleValue ?? 0.0
                            if rate > 0, let ts = info[tsKey] as? Date {
                                adjustedElapsed += Date().timeIntervalSince(ts) * rate
                            }
                            adjustedElapsed = min(max(adjustedElapsed, 0.0), rawDuration)
                            let title = info[titleKey] as? String
                            parsed = (adjustedElapsed, rawDuration, title)
                        }
                        resultLock.lock()
                        hasMRSession = true
                        if let parsed {
                            mrInfo = parsed
                        }
                        resultLock.unlock()
                    }
                    group.leave()
                }

                _ = group.wait(timeout: .now() + 0.10)
            }

            resultLock.lock()
            let pidSnapshot = nowPlayingPID
            let infoSnapshot = mrInfo
            let mrSessionSnapshot = hasMRSession
            resultLock.unlock()

            guard self.isSessionStillActive(sessionID) else { return }

            let nowPlayingApp: NSRunningApplication? = pidSnapshot > 0
                ? NSRunningApplication(processIdentifier: pidSnapshot)
                : nil
            let frontApp = NSWorkspace.shared.frontmostApplication
            let frontBundleID = frontApp?.bundleIdentifier
            let frontIsMedia = frontBundleID.map { Self.mediaAppBundleIDs.contains($0) } ?? false
            let fallbackAppName = frontIsMedia
                ? (frontApp?.localizedName ?? nowPlayingApp?.localizedName)
                : (nowPlayingApp?.localizedName ?? frontApp?.localizedName)

            let resolved: ResolvedMediaSession
            if let infoSnapshot {
                resolved = ResolvedMediaSession(
                    backend: .mediaRemote(appName: nowPlayingApp?.localizedName),
                    elapsed: infoSnapshot.elapsed,
                    duration: infoSnapshot.duration,
                    title: infoSnapshot.title
                )
            } else if let bridged = self.probeAppleScriptPlayersFast(
                preferredBundleID: nowPlayingApp?.bundleIdentifier,
                frontmostBundleID: frontBundleID
            ) {
                resolved = bridged
            } else {
                resolved = ResolvedMediaSession(
                    backend: .keyOrMediaFallback(
                        appName: fallbackAppName,
                        hasMediaRemoteSession: mrSessionSnapshot || pidSnapshot > 0,
                        frontmostIsMediaApp: frontIsMedia
                    ),
                    elapsed: 0,
                    duration: 0,
                    title: nil
                )
            }

            var hudToEmit: HUDDisplayState?
            var immediateSeek: (MediaBackend, Double)?
            var immediateFallback: (steps: Int, hasMR: Bool, frontIsMedia: Bool)?

            self.stateLock.lock()
            guard self.isMediaGestureActive && self.mediaSessionID == sessionID else {
                self.stateLock.unlock()
                return
            }

            self.mediaBackend = resolved.backend
            self.mediaElapsed = resolved.elapsed
            self.mediaDuration = resolved.duration
            self.mediaTitle = resolved.title

            let initialAccum = self.mediaDeltaAccumulator
            let forward = self.mediaScrubbingForward
            if resolved.duration > 0 {
                let target = min(max(resolved.elapsed + initialAccum, 0.0), resolved.duration)
                self.mediaElapsed = target
                if abs(initialAccum) > 0.2 {
                    self.mediaLatestSeekTarget = target
                    immediateSeek = (resolved.backend, target)
                }
            } else if case .keyOrMediaFallback(_, let hasMR, let isFrontMedia) = resolved.backend {
                self.mediaKeyStepAccumulator += initialAccum
                let stepThreshold = 2.7 // Responsive immediate scrubbing on short bottom-edge drags.
                var steps = 0
                while self.mediaKeyStepAccumulator >= stepThreshold {
                    self.mediaKeyStepAccumulator -= stepThreshold
                    steps += 1
                }
                while self.mediaKeyStepAccumulator <= -stepThreshold {
                    self.mediaKeyStepAccumulator += stepThreshold
                    steps -= 1
                }
                if steps != 0 {
                    self.mediaLastPulseTime = ProcessInfo.processInfo.systemUptime
                    immediateFallback = (steps, hasMR, isFrontMedia)
                }
            }

            hudToEmit = self.makeMediaHUD(
                backend: resolved.backend,
                elapsed: self.mediaElapsed,
                duration: self.mediaDuration,
                deltaSeconds: initialAccum,
                title: self.mediaTitle,
                isForward: forward
            )
            self.stateLock.unlock()

            if let hudToEmit, self.isSessionStillActive(sessionID) {
                self.onHUDUpdate(hudToEmit)
            }
            if let immediateSeek {
                self.enqueueCoalescedSeek(backend: immediateSeek.0, targetSeconds: immediateSeek.1, sessionID: sessionID)
            }
            if let immediateFallback {
                self.dispatchFallbackPulses(
                    steps: immediateFallback.steps,
                    hasMediaRemoteSession: immediateFallback.hasMR,
                    frontmostIsMediaApp: immediateFallback.frontIsMedia
                )
            }
        }
    }

    private func isSessionStillActive(_ sessionID: UInt64) -> Bool {
        stateLock.lock()
        let active = isMediaGestureActive && mediaSessionID == sessionID
        stateLock.unlock()
        return active
    }

    private func handleMediaScrubDelta(_ delta: Float) {
        let now = ProcessInfo.processInfo.systemUptime

        stateLock.lock()
        guard isMediaGestureActive else {
            stateLock.unlock()
            return
        }

        let span = Self.mediaScrubSpanSeconds(forDuration: mediaDuration)
        let deltaSeconds = Double(delta) * span
        mediaDeltaAccumulator += deltaSeconds
        mediaScrubbingForward = delta >= 0

        if mediaDuration > 0 {
            mediaElapsed = min(max(mediaElapsed + deltaSeconds, 0.0), mediaDuration)
        } else {
            mediaElapsed = max(0.0, mediaElapsed + deltaSeconds)
        }

        let sessionID = mediaSessionID
        let backend = mediaBackend
        let elapsed = mediaElapsed
        let duration = mediaDuration
        let totalDelta = mediaDeltaAccumulator
        let title = mediaTitle
        let isForward = mediaScrubbingForward

        var shouldDispatchSeek = false
        var pulseStepsToEmit = 0
        var hasMRSession = false
        var frontIsMedia = false

        switch backend {
        case .none:
            break
        case .mediaRemote, .music, .tv, .spotify, .quickTime, .vlc, .browserJS:
            mediaLatestSeekTarget = elapsed
            if now - mediaLastDispatchTime >= 0.05 {
                mediaLastDispatchTime = now
                shouldDispatchSeek = true
            }
        case .keyOrMediaFallback(_, let mr, let isFrontMedia):
            hasMRSession = mr
            frontIsMedia = isFrontMedia
            mediaKeyStepAccumulator += deltaSeconds
            let stepThreshold = 2.7
            if now - mediaLastPulseTime >= 0.075 {
                while mediaKeyStepAccumulator >= stepThreshold {
                    mediaKeyStepAccumulator -= stepThreshold
                    pulseStepsToEmit += 1
                }
                while mediaKeyStepAccumulator <= -stepThreshold {
                    mediaKeyStepAccumulator += stepThreshold
                    pulseStepsToEmit -= 1
                }
                if pulseStepsToEmit != 0 {
                    mediaLastPulseTime = now
                }
            }
        }
        stateLock.unlock()

        onHUDUpdate(
            makeMediaHUD(
                backend: backend,
                elapsed: elapsed,
                duration: duration,
                deltaSeconds: totalDelta,
                title: title,
                isForward: isForward
            )
        )

        if shouldDispatchSeek {
            enqueueCoalescedSeek(backend: backend, targetSeconds: elapsed, sessionID: sessionID)
        } else if pulseStepsToEmit != 0 {
            dispatchFallbackPulses(
                steps: pulseStepsToEmit,
                hasMediaRemoteSession: hasMRSession,
                frontmostIsMediaApp: frontIsMedia
            )
        }
    }

    private func enqueueCoalescedSeek(backend: MediaBackend, targetSeconds: Double, sessionID: UInt64) {
        stateLock.lock()
        mediaLatestSeekTarget = max(0.0, targetSeconds)
        if mediaSeekInFlight {
            stateLock.unlock()
            return
        }
        mediaSeekInFlight = true
        stateLock.unlock()

        mediaSeekQueue.async { [weak self] in
            guard let self else { return }
            while true {
                self.stateLock.lock()
                guard let nextTarget = self.mediaLatestSeekTarget else {
                    self.mediaSeekInFlight = false
                    self.stateLock.unlock()
                    return
                }
                self.mediaLatestSeekTarget = nil
                self.stateLock.unlock()

                self.executeSeekNow(backend: backend, targetSeconds: max(0.0, nextTarget))
            }
        }
    }

    private func executeSeekNow(backend: MediaBackend, targetSeconds: Double) {
        switch backend {
        case .mediaRemote:
            if !ETMediaRemoteSetElapsedTime(targetSeconds) {
                if !ETMediaRemoteSeekToPlaybackPosition(targetSeconds) {
                    _ = ETMediaRemoteSendSkipCommand(mediaScrubbingForward, 5.0)
                }
            }
        case .music:
            let res = runAppleScriptWithError(String(format: "tell application \"Music\" to set player position to %.2f", targetSeconds))
            if res.errorNumber == -1743 { notifyAutomationDenied(appName: "Music") }
        case .tv:
            let res = runAppleScriptWithError(String(format: "tell application \"TV\" to set player position to %.2f", targetSeconds))
            if res.errorNumber == -1743 { notifyAutomationDenied(appName: "TV") }
        case .spotify:
            let res = runAppleScriptWithError(String(format: "tell application \"Spotify\" to set player position to %.2f", targetSeconds))
            if res.errorNumber == -1743 { notifyAutomationDenied(appName: "Spotify") }
        case .quickTime:
            let res = runAppleScriptWithError(String(format: "tell application \"QuickTime Player\" to set current time of front document to %.2f", targetSeconds))
            if res.errorNumber == -1743 { notifyAutomationDenied(appName: "QuickTime Player") }
        case .vlc:
            let res = runAppleScriptWithError(String(format: "tell application \"VLC\" to set current time to %.0f", round(targetSeconds)))
            if res.errorNumber == -1743 { notifyAutomationDenied(appName: "VLC") }
        case .browserJS(let bundleID, let appName):
            let js = Self.browserSeekJavaScript(targetSeconds: targetSeconds)
            let script = Self.browserAppleScript(bundleID: bundleID, appName: appName, javascript: js)
            _ = runAppleScriptWithError(script)
        case .none, .keyOrMediaFallback:
            break
        }
    }

    private func dispatchFallbackPulses(
        steps: Int,
        hasMediaRemoteSession: Bool,
        frontmostIsMediaApp: Bool
    ) {
        let forward = steps > 0
        let count = min(abs(steps), 3)
        let trusted = AXIsProcessTrusted()

        mediaSeekQueue.async { [weak self] in
            guard let self else { return }

            for _ in 0..<count {
                // Foreground media players & browsers (YouTube, Netflix, IINA, VLC, Safari, Chrome, etc.):
                // prefer crisp arrow keys when Accessibility is granted.
                if frontmostIsMediaApp && trusted {
                    if self.postArrowKey(forward: forward) {
                        continue
                    }
                }

                // Background or non-AX fallback: try MediaRemote skip command first.
                if hasMediaRemoteSession && ETMediaRemoteSendSkipCommand(forward, 5.0) {
                    continue
                }

                // Next try system-wide media keys (NX_KEYTYPE_FAST / NX_KEYTYPE_REWIND).
                if trusted {
                    if self.postMediaSeekKey(forward: forward) {
                        continue
                    }
                    _ = self.postArrowKey(forward: forward)
                } else {
                    // Best-effort MediaRemote skip + prompt user visibly for Accessibility permission.
                    _ = ETMediaRemoteSendSkipCommand(forward, 5.0)
                    self.notifyAccessibilityRequired()
                    break
                }
            }
        }
    }

    private func postArrowKey(forward: Bool) -> Bool {
        let keyCode: CGKeyCode = forward ? 124 : 123 // Right / Left arrow
        guard let source = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else {
            return false
        }
        down.flags = []
        up.flags = []
        down.post(tap: .cghidEventTap)
        usleep(10_000)
        up.post(tap: .cghidEventTap)
        return true
    }

    private func postMediaSeekKey(forward: Bool) -> Bool {
        let keyType = forward ? Self.nxKeyTypeFast : Self.nxKeyTypeRewind
        func post(keyDown: Bool) -> Bool {
            let stateFlags = keyDown ? 0x0A00 : 0x0B00
            let data1 = Int((keyType << 16) | Int32(stateFlags))
            guard let event = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(stateFlags)),
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 8,
                data1: data1,
                data2: -1
            )?.cgEvent else {
                return false
            }
            event.post(tap: .cghidEventTap)
            return true
        }
        let okDown = post(keyDown: true)
        usleep(10_000)
        let okUp = post(keyDown: false)
        return okDown && okUp
    }

    // MARK: - AppleScript Player Probing (with explicit -1743 Automation detection)

    private func probeAppleScriptPlayersFast(
        preferredBundleID: String?,
        frontmostBundleID: String?
    ) -> ResolvedMediaSession? {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let dedicatedPlayers = [
            "com.apple.Music",
            "com.spotify.client",
            "com.apple.TV",
            "com.apple.QuickTimePlayerX",
            "org.videolan.vlc"
        ]

        // IINA has no reliable AppleScript seek dictionary — route straight to fast arrow-key seek.
        if frontmostBundleID == "com.colliderli.iina" || frontmostBundleID == "io.mpv" {
            return nil
        }

        // 1. Check Now Playing PID or frontmost app if it is a dedicated player.
        for candidate in [preferredBundleID, frontmostBundleID].compactMap({ $0 }) where running.contains(candidate) {
            if let session = probeDedicatedPlayer(bundleID: candidate) {
                return session
            }
        }

        // 2. Check frontmost browser (Safari, Chrome, Arc, Brave, Edge, Vivaldi, Opera).
        if let frontID = frontmostBundleID,
           let browser = Self.supportedBrowsers.first(where: { $0.bundleID == frontID }),
           browser.bundleID != "org.mozilla.firefox" {
            stateLock.lock()
            let blocked = failedBrowserJSBundleIDs.contains(frontID)
            stateLock.unlock()

            if !blocked {
                if let session = probeBrowserPlayer(browser) {
                    return session
                }
                stateLock.lock()
                failedBrowserJSBundleIDs.insert(frontID)
                stateLock.unlock()
            }
            return nil
        }

        // 3. Probe running dedicated players in background.
        for bundleID in dedicatedPlayers where running.contains(bundleID) {
            if bundleID == preferredBundleID || bundleID == frontmostBundleID { continue }
            if let session = probeDedicatedPlayer(bundleID: bundleID) {
                return session
            }
        }

        return nil
    }

    private func probeDedicatedPlayer(bundleID: String) -> ResolvedMediaSession? {
        stateLock.lock()
        let denied = automationDeniedApps.contains(bundleID)
        stateLock.unlock()
        if denied { return nil }

        switch bundleID {
        case "com.apple.Music": return probeMusicPlayer()
        case "com.spotify.client": return probeSpotifyPlayer()
        case "com.apple.TV": return probeTVPlayer()
        case "com.apple.QuickTimePlayerX": return probeQuickTimePlayer()
        case "org.videolan.vlc": return probeVLCPlayer()
        default: return nil
        }
    }

    private func probeMusicPlayer() -> ResolvedMediaSession? {
        let script = """
        tell application "Music"
            if player state is playing or player state is paused then
                return (player position as string) & "|||" & ((duration of current track) as string) & "|||" & (name of current track)
            end if
        end tell
        """
        let res = runAppleScriptWithError(script)
        if res.errorNumber == -1743 {
            markAutomationDenied(bundleID: "com.apple.Music", appName: "Music")
            return nil
        }
        guard let parts = parsePipeResult(res.value), parts.count == 3,
              let elapsed = parseLocaleDouble(parts[0]),
              let duration = parseLocaleDouble(parts[1]),
              duration > 0 else { return nil }
        return ResolvedMediaSession(backend: .music, elapsed: min(max(elapsed, 0), duration), duration: duration, title: parts[2])
    }

    private func probeSpotifyPlayer() -> ResolvedMediaSession? {
        let script = """
        tell application "Spotify"
            if player state is playing or player state is paused then
                return (player position as string) & "|||" & ((duration of current track) as string) & "|||" & (name of current track)
            end if
        end tell
        """
        let res = runAppleScriptWithError(script)
        if res.errorNumber == -1743 {
            markAutomationDenied(bundleID: "com.spotify.client", appName: "Spotify")
            return nil
        }
        guard let parts = parsePipeResult(res.value), parts.count == 3,
              let elapsed = parseLocaleDouble(parts[0]),
              let rawDurationMs = parseLocaleDouble(parts[1]),
              rawDurationMs > 0 else { return nil }
        let duration = rawDurationMs / 1000.0
        return ResolvedMediaSession(backend: .spotify, elapsed: min(max(elapsed, 0), duration), duration: duration, title: parts[2])
    }

    private func probeTVPlayer() -> ResolvedMediaSession? {
        let script = """
        tell application "TV"
            if player state is playing or player state is paused then
                return (player position as string) & "|||" & ((duration of current track) as string) & "|||" & (name of current track)
            end if
        end tell
        """
        let res = runAppleScriptWithError(script)
        if res.errorNumber == -1743 {
            markAutomationDenied(bundleID: "com.apple.TV", appName: "TV")
            return nil
        }
        guard let parts = parsePipeResult(res.value), parts.count == 3,
              let elapsed = parseLocaleDouble(parts[0]),
              let duration = parseLocaleDouble(parts[1]),
              duration > 0 else { return nil }
        return ResolvedMediaSession(backend: .tv, elapsed: min(max(elapsed, 0), duration), duration: duration, title: parts[2])
    }

    private func probeQuickTimePlayer() -> ResolvedMediaSession? {
        let script = """
        tell application "QuickTime Player"
            if (count of documents) > 0 then
                set d to front document
                return ((current time of d) as string) & "|||" & ((duration of d) as string) & "|||" & (name of d)
            end if
        end tell
        """
        let res = runAppleScriptWithError(script)
        if res.errorNumber == -1743 {
            markAutomationDenied(bundleID: "com.apple.QuickTimePlayerX", appName: "QuickTime Player")
            return nil
        }
        guard let parts = parsePipeResult(res.value), parts.count == 3,
              let elapsed = parseLocaleDouble(parts[0]),
              let duration = parseLocaleDouble(parts[1]),
              duration > 0 else { return nil }
        return ResolvedMediaSession(backend: .quickTime, elapsed: min(max(elapsed, 0), duration), duration: duration, title: parts[2])
    }

    private func probeVLCPlayer() -> ResolvedMediaSession? {
        let script = """
        tell application "VLC"
            if (duration of current item) > 0 then
                return ((current time) as string) & "|||" & ((duration of current item) as string) & "|||" & (name of current item)
            end if
        end tell
        """
        let res = runAppleScriptWithError(script)
        if res.errorNumber == -1743 {
            markAutomationDenied(bundleID: "org.videolan.vlc", appName: "VLC")
            return nil
        }
        guard let parts = parsePipeResult(res.value), parts.count == 3,
              let elapsed = parseLocaleDouble(parts[0]),
              let duration = parseLocaleDouble(parts[1]),
              duration > 0 else { return nil }
        return ResolvedMediaSession(backend: .vlc, elapsed: min(max(elapsed, 0), duration), duration: duration, title: parts[2])
    }

    private func probeBrowserPlayer(_ browser: BrowserDefinition) -> ResolvedMediaSession? {
        let js = "(function(){var list=Array.from(document.querySelectorAll('video,audio')).filter(function(m){return isFinite(m.duration)&&m.duration>0;});if(!list.length)return '';var m=list.find(function(x){return !x.paused;})||list.sort(function(a,b){return (b.clientWidth*b.clientHeight||b.duration)-(a.clientWidth*a.clientHeight||a.duration);})[0];return m.currentTime+'|||'+m.duration+'|||'+(document.title||'');})()"
        let script = Self.browserAppleScript(bundleID: browser.bundleID, appName: browser.appName, javascript: js)
        let res = runAppleScriptWithError(script)
        guard let parts = parsePipeResult(res.value), parts.count >= 2,
              let elapsed = parseLocaleDouble(parts[0]),
              let duration = parseLocaleDouble(parts[1]),
              duration > 0 else { return nil }
        let title = parts.count >= 3 ? parts[2] : nil
        return ResolvedMediaSession(
            backend: .browserJS(bundleID: browser.bundleID, appName: browser.appName),
            elapsed: min(max(elapsed, 0), duration),
            duration: duration,
            title: title
        )
    }

    private static func browserSeekJavaScript(targetSeconds: Double) -> String {
        String(
            format: "(function(){var list=Array.from(document.querySelectorAll('video,audio')).filter(function(m){return isFinite(m.duration)&&m.duration>0;});if(!list.length)return false;var m=list.find(function(x){return !x.paused;})||list.sort(function(a,b){return (b.clientWidth*b.clientHeight||b.duration)-(a.clientWidth*a.clientHeight||a.duration);})[0];m.currentTime=%.2f;return true;})()",
            targetSeconds
        )
    }

    private static func browserAppleScript(bundleID: String, appName: String, javascript: String) -> String {
        let escaped = javascript
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        if bundleID == "com.apple.Safari" {
            return "tell application \"Safari\" to do JavaScript \"\(escaped)\" in front document"
        }
        return "tell application \"\(appName)\" to execute front window's active tab javascript \"\(escaped)\""
    }

    private func runAppleScriptWithError(_ source: String) -> (value: String?, errorNumber: Int?) {
        guard let script = NSAppleScript(source: source) else { return (nil, nil) }
        var errorDict: NSDictionary?
        let descriptor = script.executeAndReturnError(&errorDict)
        if let errorDict {
            let code = (errorDict[NSAppleScript.errorNumber] as? NSNumber)?.intValue
            return (nil, code)
        }
        return (descriptor.stringValue, nil)
    }

    // MARK: - Visible Permission Prompts (Never Fail Silently)

    private func markAutomationDenied(bundleID: String, appName: String) {
        stateLock.lock()
        automationDeniedApps.insert(bundleID)
        stateLock.unlock()
        notifyAutomationDenied(appName: appName)
    }

    private func notifyAccessibilityRequired() {
        stateLock.lock()
        let alreadyPrompted = didPromptAccessibility
        didPromptAccessibility = true
        stateLock.unlock()

        guard !alreadyPrompted else { return }

        Task { @MainActor in
            let alert = NSAlert()
            alert.alertStyle = .informational
            alert.messageText = L10n.string("alert.accessibility.title")
            alert.informativeText = L10n.string("alert.accessibility.message")
            alert.addButton(withTitle: L10n.string("alert.button.open_settings"))
            alert.addButton(withTitle: L10n.string("alert.button.later"))
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn,
               let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    private func notifyAutomationDenied(appName: String) {
        stateLock.lock()
        let alreadyPrompted = promptedAutomationApps.contains(appName)
        promptedAutomationApps.insert(appName)
        stateLock.unlock()

        guard !alreadyPrompted else { return }

        Task { @MainActor in
            let alert = NSAlert()
            alert.alertStyle = .informational
            alert.messageText = L10n.string("alert.automation.title")
            alert.informativeText = L10n.format("alert.automation.message_format", appName)
            alert.addButton(withTitle: L10n.string("alert.button.open_settings"))
            alert.addButton(withTitle: L10n.string("alert.button.later"))
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn,
               let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    // MARK: - Formatting Helpers

    private func parsePipeResult(_ raw: String?) -> [String]? {
        guard let raw, !raw.isEmpty else { return nil }
        return raw.components(separatedBy: "|||")
    }

    private func parseLocaleDouble(_ raw: String) -> Double? {
        let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        return Double(normalized)
    }

    private func makeMediaHUD(
        backend: MediaBackend,
        elapsed: Double,
        duration: Double,
        deltaSeconds: Double,
        title: String?,
        isForward: Bool
    ) -> HUDDisplayState {
        let roundedDelta = Int(round(deltaSeconds))
        let deltaPrefix = roundedDelta >= 0 ? "+\(roundedDelta)s" : "\(roundedDelta)s"
        let symbol = isForward ? "forward.fill" : "backward.fill"
        let appName = backend.displayAppName

        if duration > 0 {
            let progress = Float(min(max(elapsed / duration, 0.0), 1.0))
            let timeText = "\(formatTime(elapsed)) / \(formatTime(duration))"
            let label = (title?.isEmpty == false ? title : appName)
            let subtitle = label.map { "\(deltaPrefix)  •  \($0)" } ?? deltaPrefix
            return HUDDisplayState(
                zone: .bottom,
                value: progress,
                displayText: timeText,
                subtitle: subtitle,
                symbolName: symbol,
                isScrubbingForward: isForward,
                isUnavailable: false
            )
        } else {
            let valueNormalized = Float(min(max(0.5 + deltaSeconds / 60.0, 0.0), 1.0))
            let subtitle: String
            switch backend {
            case .none:
                subtitle = L10n.string("hud.media.detecting")
            case .keyOrMediaFallback(let name, let hasMR, _):
                if !AXIsProcessTrusted() && !hasMR {
                    subtitle = L10n.string("hud.permission.accessibility_required")
                } else if let name, !name.isEmpty {
                    subtitle = L10n.format(hasMR ? "hud.media.quick_skip_app_format" : "hud.media.key_seek_app_format", name)
                } else {
                    subtitle = L10n.string(hasMR ? "hud.media.quick_skip" : "hud.media.key_seek")
                }
            default:
                subtitle = appName.map { L10n.format("hud.media.relative_seek_app_format", $0) } ?? L10n.string("hud.media.relative_seek")
            }
            return HUDDisplayState(
                zone: .bottom,
                value: valueNormalized,
                displayText: deltaPrefix,
                subtitle: subtitle,
                symbolName: symbol,
                isScrubbingForward: isForward,
                isUnavailable: false
            )
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        let total = max(0, Int(round(seconds)))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%d:%02d", m, s)
    }
}
