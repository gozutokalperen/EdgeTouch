import Foundation
import AppKit
import ApplicationServices
import CoreGraphics
import CPrivateFrameworks

// MARK: - Touch Sample & Gesture Events

public struct TouchSample: Sendable, Equatable {
    public let id: Int32
    public let x: Float
    public let y: Float
    public let state: Int32
    public let majorAxis: Float
    public let zTotal: Float

    public init(
        id: Int32,
        x: Float,
        y: Float,
        state: Int32 = 4,
        majorAxis: Float = 8.0,
        zTotal: Float = 1.0
    ) {
        self.id = id
        self.x = x
        self.y = y
        self.state = state
        self.majorAxis = majorAxis
        self.zTotal = zTotal
    }

    public var isActiveContact: Bool {
        // MultitouchSupport MTTouchState: 3 = makeTouch, 4 = touching
        state == 3 || state == 4
    }
}

public enum EdgeGestureEvent: Equatable, Sendable {
    case began(zone: EdgeZone)
    case changed(zone: EdgeZone, delta: Float)
    case ended(zone: EdgeZone)
}

// MARK: - Pure Gesture State Machine

public final class EdgeGestureStateMachine {
    public static let defaultDeadzone: Float = 0.032
    public static let defaultPalmMajorAxisLimit: Float = 22.0
    public static let defaultAxisRatioThreshold: Float = 1.15
    public static let minimumDeltaEpsilon: Float = 0.0005

    private enum Phase {
        case idle
        case pending(candidates: [EdgeZone], touchID: Int32, startX: Float, startY: Float)
        case active(zone: EdgeZone, touchID: Int32, lastAxisValue: Float)
        case ignored
    }

    private var phase: Phase = .idle
    private let deadzone: Float
    private let palmMajorAxisLimit: Float
    private let axisRatioThreshold: Float

    public init(
        deadzone: Float = EdgeGestureStateMachine.defaultDeadzone,
        palmMajorAxisLimit: Float = EdgeGestureStateMachine.defaultPalmMajorAxisLimit,
        axisRatioThreshold: Float = EdgeGestureStateMachine.defaultAxisRatioThreshold
    ) {
        self.deadzone = deadzone
        self.palmMajorAxisLimit = palmMajorAxisLimit
        self.axisRatioThreshold = axisRatioThreshold
    }

    public var activeZone: EdgeZone? {
        if case .active(let zone, _, _) = phase {
            return zone
        }
        return nil
    }

    public func reset() -> [EdgeGestureEvent] {
        defer { phase = .idle }
        if case .active(let zone, _, _) = phase {
            return [.ended(zone: zone)]
        }
        return []
    }

    public func process(samples: [TouchSample], configuration: GestureConfiguration) -> [EdgeGestureEvent] {
        guard configuration.isEnabled else {
            return reset()
        }

        let activeContacts = samples.filter(\.isActiveContact)

        // All fingers lifted.
        if activeContacts.isEmpty {
            if case .active(let zone, _, _) = phase {
                phase = .idle
                return [.ended(zone: zone)]
            }
            phase = .idle
            return []
        }

        // Ignore multi-finger gestures (2+ fingers) immediately.
        if activeContacts.count >= 2 {
            if case .active(let zone, _, _) = phase {
                phase = .ignored
                return [.ended(zone: zone)]
            }
            phase = .ignored
            return []
        }

        let touch = activeContacts[0]

        switch phase {
        case .ignored:
            return []

        case .idle:
            // Reject accidental palm/resting contacts.
            if touch.majorAxis > palmMajorAxisLimit {
                phase = .ignored
                return []
            }

            let candidates = candidateZones(
                x: touch.x,
                y: touch.y,
                thickness: configuration.edgeThickness,
                configuration: configuration
            )

            guard !candidates.isEmpty else {
                phase = .ignored
                return []
            }

            phase = .pending(
                candidates: candidates,
                touchID: touch.id,
                startX: touch.x,
                startY: touch.y
            )
            return []

        case .pending(let candidates, let touchID, let startX, let startY):
            guard touch.id == touchID else {
                phase = .ignored
                return []
            }

            if touch.majorAxis > palmMajorAxisLimit {
                phase = .ignored
                return []
            }

            let dx = touch.x - startX
            let dy = touch.y - startY
            let distance = hypotf(dx, dy)

            guard distance >= deadzone else {
                return []
            }

            let absDX = abs(dx)
            let absDY = abs(dy)

            let selectedZone: EdgeZone?
            if absDY >= absDX * axisRatioThreshold {
                // Vertical slide -> Right or Left edge.
                if candidates.contains(.right) && !candidates.contains(.left) {
                    selectedZone = .right
                } else if candidates.contains(.left) && !candidates.contains(.right) {
                    selectedZone = .left
                } else if candidates.contains(.right) && candidates.contains(.left) {
                    selectedZone = startX >= 0.5 ? .right : .left
                } else {
                    selectedZone = nil
                }
            } else if absDX >= absDY * axisRatioThreshold {
                // Horizontal slide -> Top or Bottom edge.
                if candidates.contains(.top) && !candidates.contains(.bottom) {
                    selectedZone = .top
                } else if candidates.contains(.bottom) && !candidates.contains(.top) {
                    selectedZone = .bottom
                } else if candidates.contains(.top) && candidates.contains(.bottom) {
                    selectedZone = startY >= 0.5 ? .top : .bottom
                } else {
                    selectedZone = nil
                }
            } else {
                // Diagonal / ambiguous motion — ignore so normal pointing works naturally.
                selectedZone = nil
            }

            guard let zone = selectedZone else {
                phase = .ignored
                return []
            }

            let currentAxis = zone.isVertical ? touch.y : touch.x
            let startAxis = zone.isVertical ? startY : startX
            let rawDelta = currentAxis - startAxis
            phase = .active(zone: zone, touchID: touch.id, lastAxisValue: currentAxis)

            var events: [EdgeGestureEvent] = [.began(zone: zone)]
            if abs(rawDelta) > Self.minimumDeltaEpsilon {
                let scaled = scaledDelta(rawDelta, configuration: configuration)
                events.append(.changed(zone: zone, delta: scaled))
            }
            return events

        case .active(let zone, let touchID, let lastAxisValue):
            guard touch.id == touchID else {
                phase = .ignored
                return [.ended(zone: zone)]
            }

            let currentAxis = zone.isVertical ? touch.y : touch.x
            let rawDelta = currentAxis - lastAxisValue
            phase = .active(zone: zone, touchID: touchID, lastAxisValue: currentAxis)

            guard abs(rawDelta) > Self.minimumDeltaEpsilon else {
                return []
            }
            let scaled = scaledDelta(rawDelta, configuration: configuration)
            return [.changed(zone: zone, delta: scaled)]
        }
    }

    private func candidateZones(
        x: Float,
        y: Float,
        thickness: Float,
        configuration: GestureConfiguration
    ) -> [EdgeZone] {
        var zones: [EdgeZone] = []
        let upper = 1.0 - thickness
        if configuration.rightEdgeEnabled && x >= upper {
            zones.append(.right)
        }
        if configuration.leftEdgeEnabled && x <= thickness {
            zones.append(.left)
        }
        if configuration.topEdgeEnabled && y >= upper {
            zones.append(.top)
        }
        if configuration.bottomEdgeEnabled && y <= thickness {
            zones.append(.bottom)
        }
        return zones
    }

    private func scaledDelta(_ rawDelta: Float, configuration: GestureConfiguration) -> Float {
        let direction: Float = configuration.invertDirection ? -1.0 : 1.0
        return rawDelta * direction * configuration.sensitivity
    }
}

// MARK: - Live Multitouch + CGEventTap Monitor

public final class TrackpadMonitor {
    public typealias EventHandler = ([EdgeGestureEvent]) -> Void

    private static let activeLock = NSLock()
    private static weak var activeInstance: TrackpadMonitor?

    private let lock = NSLock()
    private let stateMachine = EdgeGestureStateMachine()
    private var configuration: GestureConfiguration
    private var devices: [ETMTDeviceRef] = []
    private var isStarted = false
    private var isSuppressingCursor = false
    private var eventTap: CFMachPort?
    private var eventTapSource: CFRunLoopSource?
    private var wakeObserver: NSObjectProtocol?
    private let onEvents: EventHandler

    public static var isAccessibilityGranted: Bool {
        AXIsProcessTrusted()
    }

    public init(configuration: GestureConfiguration, onEvents: @escaping EventHandler) {
        self.configuration = configuration
        self.onEvents = onEvents
    }

    deinit {
        stop()
    }

    public func updateConfiguration(_ newConfiguration: GestureConfiguration) {
        let resetEvents: [EdgeGestureEvent]
        let shouldSuppressNow: Bool

        lock.lock()
        let wasEnabled = configuration.isEnabled
        configuration = newConfiguration
        if !newConfiguration.isEnabled && wasEnabled {
            resetEvents = stateMachine.reset()
        } else {
            resetEvents = []
        }
        shouldSuppressNow = (stateMachine.activeZone != nil) && newConfiguration.suppressCursor
        isSuppressingCursor = shouldSuppressNow
        lock.unlock()

        if !resetEvents.isEmpty {
            onEvents(resetEvents)
        }

        if newConfiguration.suppressCursor {
            refreshEventTapIfNeeded()
        } else {
            tearDownEventTap()
        }
    }

    public func start() {
        lock.lock()
        guard !isStarted else {
            lock.unlock()
            return
        }
        isStarted = true
        let needsTap = configuration.suppressCursor
        lock.unlock()

        Self.activeLock.lock()
        Self.activeInstance = self
        Self.activeLock.unlock()

        startMultitouchDevices()
        if needsTap {
            refreshEventTapIfNeeded()
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.restartMultitouchDevices()
            self.refreshEventTapIfNeeded()
        }
    }

    public func stop() {
        lock.lock()
        let wasStarted = isStarted
        isStarted = false
        let resetEvents = stateMachine.reset()
        isSuppressingCursor = false
        lock.unlock()

        guard wasStarted else { return }

        if let observer = wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            wakeObserver = nil
        }

        tearDownEventTap()
        stopMultitouchDevices()

        Self.activeLock.lock()
        if Self.activeInstance === self {
            Self.activeInstance = nil
        }
        Self.activeLock.unlock()

        if !resetEvents.isEmpty {
            onEvents(resetEvents)
        }
    }

    public func refreshEventTapIfNeeded() {
        lock.lock()
        let shouldHaveTap = isStarted && configuration.suppressCursor
        let alreadyInstalled = eventTap != nil
        lock.unlock()

        guard shouldHaveTap else {
            tearDownEventTap()
            return
        }

        guard Self.isAccessibilityGranted else {
            if alreadyInstalled {
                tearDownEventTap()
            }
            return
        }

        if let tap = eventTap {
            if !CGEvent.tapIsEnabled(tap: tap) {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return
        }

        installEventTap()
    }

    // MARK: - Multitouch Device Management

    private func startMultitouchDevices() {
        guard ETMultitouchLoad() else {
            return
        }

        var selected: [ETMTDeviceRef] = []
        if let cfList = ETMTDeviceCreateList()?.takeRetainedValue() {
            let count = CFArrayGetCount(cfList)
            var allDevices: [ETMTDeviceRef] = []
            for idx in 0..<count {
                if let raw = CFArrayGetValueAtIndex(cfList, idx) {
                    let ref = UnsafeMutableRawPointer(mutating: raw)
                    allDevices.append(ref)
                    if ETMTDeviceIsBuiltIn(ref) {
                        selected.append(ref)
                    }
                }
            }
            if selected.isEmpty {
                selected = allDevices
            }
            // Retain references from the list before cfList is released at scope exit.
            for dev in selected {
                _ = Unmanaged<AnyObject>.fromOpaque(dev).retain()
            }
        } else if let fallback = ETMTDeviceCreateDefault() {
            selected = [fallback]
        }

        for device in selected {
            ETMTRegisterContactFrameCallback(device, trackpadFrameCallback)
            ETMTDeviceStart(device, 0)
        }

        lock.lock()
        devices = selected
        lock.unlock()
    }

    private func stopMultitouchDevices() {
        lock.lock()
        let currentDevices = devices
        devices = []
        lock.unlock()

        for device in currentDevices {
            ETMTUnregisterContactFrameCallback(device, trackpadFrameCallback)
            ETMTDeviceStop(device)
            ETMTDeviceRelease(device)
        }
    }

    private func restartMultitouchDevices() {
        stopMultitouchDevices()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let stillStarted = self.isStarted
            self.lock.unlock()
            if stillStarted {
                self.startMultitouchDevices()
            }
        }
    }

    // MARK: - Touch Callback Processing

    fileprivate static func handleGlobalFrame(
        data: UnsafeMutablePointer<ETMTTouch>?,
        nFingers: Int32
    ) {
        activeLock.lock()
        let instance = activeInstance
        activeLock.unlock()

        guard let instance else { return }
        instance.handleFrame(data: data, nFingers: nFingers)
    }

    private func handleFrame(data: UnsafeMutablePointer<ETMTTouch>?, nFingers: Int32) {
        var samples: [TouchSample] = []
        if let data, nFingers > 0 {
            let count = Int(nFingers)
            samples.reserveCapacity(count)
            for idx in 0..<count {
                let touch = data[idx]
                samples.append(
                    TouchSample(
                        id: touch.fingerID,
                        x: touch.normalizedVector.position.x,
                        y: touch.normalizedVector.position.y,
                        state: touch.state,
                        majorAxis: touch.majorAxis,
                        zTotal: touch.zTotal
                    )
                )
            }
        }

        lock.lock()
        let events = stateMachine.process(samples: samples, configuration: configuration)
        isSuppressingCursor = (stateMachine.activeZone != nil) && configuration.suppressCursor
        lock.unlock()

        if !events.isEmpty {
            onEvents(events)
        }
    }

    // MARK: - CGEventTap Cursor Suppression

    private func installEventTap() {
        let mask: CGEventMask =
            (1 << CGEventType.mouseMoved.rawValue) |
            (1 << CGEventType.leftMouseDragged.rawValue) |
            (1 << CGEventType.rightMouseDragged.rawValue) |
            (1 << CGEventType.otherMouseDragged.rawValue)

        let userInfo = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: cursorSuppressionCallback,
            userInfo: userInfo
        ) else {
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        lock.lock()
        eventTap = tap
        eventTapSource = source
        lock.unlock()
    }

    private func tearDownEventTap() {
        lock.lock()
        let tap = eventTap
        let source = eventTapSource
        eventTap = nil
        eventTapSource = nil
        isSuppressingCursor = false
        lock.unlock()

        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
    }

    fileprivate func filterPointerEvent(
        type: CGEventType,
        event: CGEvent
    ) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            lock.lock()
            let tap = eventTap
            lock.unlock()
            if let tap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        lock.lock()
        let suppress = isSuppressingCursor
        lock.unlock()

        return suppress ? nil : Unmanaged.passUnretained(event)
    }
}

// MARK: - Static C Trampolines

private func trackpadFrameCallback(
    _ device: ETMTDeviceRef,
    _ data: UnsafeMutablePointer<ETMTTouch>?,
    _ nFingers: Int32,
    _ timestamp: Double,
    _ frame: Int32
) {
    TrackpadMonitor.handleGlobalFrame(data: data, nFingers: nFingers)
}

private func cursorSuppressionCallback(
    _ proxy: CGEventTapProxy,
    _ type: CGEventType,
    _ event: CGEvent,
    _ refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let refcon else {
        return Unmanaged.passUnretained(event)
    }
    let monitor = Unmanaged<TrackpadMonitor>.fromOpaque(refcon).takeUnretainedValue()
    return monitor.filterPointerEvent(type: type, event: event)
}
