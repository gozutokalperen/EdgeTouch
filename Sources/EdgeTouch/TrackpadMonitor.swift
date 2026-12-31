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
        // MultitouchSupport MTTouchState:
        // 0 = notTracking, 1 = startInRange, 2 = hoverInRange,
        // 3 = makeTouch, 4 = touching, 5 = breakTouch, 6 = lingerInRange, 7 = outOfRange
        state == 3 || state == 4
    }

    public var isEndedOrCancelled: Bool {
        state == 0 || state >= 5
    }
}

public enum EdgeGestureEvent: Equatable, Sendable {
    case began(zone: EdgeZone)
    case changed(zone: EdgeZone, delta: Float)
    case ended(zone: EdgeZone)
}

// MARK: - Deterministic Gesture State Machine

public final class EdgeGestureStateMachine {
    /// Authentic MacBook Force Touch trackpad physical width/height ratio (~16:10).
    public static let trackpadAspectRatio: Float = 1.58
    /// ~2.5% travel along the edge axis before engaging to reject accidental brushes.
    public static let defaultDeadzone: Float = 0.025
    public static let defaultPalmMajorAxisLimit: Float = 22.0
    public static let defaultAxisRatioThreshold: Float = 1.15
    /// Sub-pixel micro-jitter floor applied after tracking begins.
    public static let minimumDeltaEpsilon: Float = 0.0012
    /// Calibrated baseline gain so a comfortable ~74% vertical sweep spans 0%–100% at 1.0x.
    public static let verticalBaselineGain: Float = 1.35
    /// Aspect-ratio normalized baseline gain for horizontal edges (~70–75% usable span at 1.0x).
    public static let horizontalBaselineGain: Float = 1.72

    private enum Phase {
        case idle
        case pendingEdge(candidates: [EdgeZone], touchID: Int32, startX: Float, startY: Float)
        case active(edge: EdgeZone, touchID: Int32, lastAxisValue: Float)
        case ignored(touchIDs: Set<Int32>)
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
        if case .active(let edge, _, _) = phase {
            return edge
        }
        return nil
    }

    public var hasActiveOrPendingTouch: Bool {
        switch phase {
        case .pendingEdge, .active:
            return true
        case .idle, .ignored:
            return false
        }
    }

    public func reset() -> [EdgeGestureEvent] {
        defer { phase = .idle }
        if case .active(let edge, _, _) = phase {
            return [.ended(zone: edge)]
        }
        return []
    }

    public func process(samples: [TouchSample], configuration: GestureConfiguration) -> [EdgeGestureEvent] {
        guard configuration.isEnabled else {
            return reset()
        }

        // If the currently tracked touch explicitly reported ended/cancelled, terminate immediately.
        if case .active(let edge, let trackedID, _) = phase,
           let trackedSample = samples.first(where: { $0.id == trackedID }),
           trackedSample.isEndedOrCancelled {
            phase = .idle
            return [.ended(zone: edge)]
        }

        let activeContacts = samples.filter(\.isActiveContact)

        // All fingers lifted — always guarantee a clean reset to .idle.
        if activeContacts.isEmpty {
            if case .active(let edge, _, _) = phase {
                phase = .idle
                return [.ended(zone: edge)]
            }
            phase = .idle
            return []
        }

        // Multi-finger gesture (2+ active contacts) — cancel active edge gesture immediately.
        if activeContacts.count >= 2 {
            let ids = Set(activeContacts.map(\.id))
            if case .active(let edge, _, _) = phase {
                phase = .ignored(touchIDs: ids)
                return [.ended(zone: edge)]
            }
            phase = .ignored(touchIDs: ids)
            return []
        }

        let touch = activeContacts[0]

        // If previously ignored, allow immediate recovery when a brand-new finger ID touches down
        // (avoids stuck states during rapid edge switching with no 0-finger frame between touches).
        if case .ignored(let ignoredIDs) = phase {
            if ignoredIDs.contains(touch.id) {
                return []
            }
            phase = .idle
        }

        switch phase {
        case .ignored:
            return []

        case .idle:
            if touch.majorAxis > palmMajorAxisLimit {
                phase = .ignored(touchIDs: [touch.id])
                return []
            }

            let candidates = candidateZones(
                x: touch.x,
                y: touch.y,
                thickness: configuration.edgeThickness,
                configuration: configuration
            )

            guard !candidates.isEmpty else {
                phase = .ignored(touchIDs: [touch.id])
                return []
            }

            phase = .pendingEdge(
                candidates: candidates,
                touchID: touch.id,
                startX: touch.x,
                startY: touch.y
            )
            return []

        case .pendingEdge(let candidates, let touchID, let startX, let startY):
            guard touch.id == touchID else {
                // Touch ID switched while pending — restart cleanly from the new contact.
                phase = .idle
                return process(samples: samples, configuration: configuration)
            }

            if touch.majorAxis > palmMajorAxisLimit {
                phase = .ignored(touchIDs: [touch.id])
                return []
            }

            let dx = touch.x - startX
            let dy = touch.y - startY

            // Compare movement in physical aspect-ratio space so vertical & horizontal axes match.
            let physicalAbsDX = abs(dx) * Self.trackpadAspectRatio
            let physicalAbsDY = abs(dy)
            let physicalDistance = hypotf(physicalAbsDX, physicalAbsDY)

            // Wait for at least ~2.5% travel before evaluating direction/lock.
            guard max(abs(dx), abs(dy)) >= deadzone || physicalDistance >= deadzone * 1.25 else {
                return []
            }

            let selectedEdge: EdgeZone?
            if physicalAbsDY >= physicalAbsDX * axisRatioThreshold {
                guard abs(dy) >= deadzone else { return [] }
                if candidates.contains(.right) && !candidates.contains(.left) {
                    selectedEdge = .right
                } else if candidates.contains(.left) && !candidates.contains(.right) {
                    selectedEdge = .left
                } else if candidates.contains(.right) && candidates.contains(.left) {
                    selectedEdge = startX >= 0.5 ? .right : .left
                } else {
                    selectedEdge = nil
                }
            } else if physicalAbsDX >= physicalAbsDY * axisRatioThreshold {
                guard abs(dx) >= deadzone else { return [] }
                if candidates.contains(.top) && !candidates.contains(.bottom) {
                    selectedEdge = .top
                } else if candidates.contains(.bottom) && !candidates.contains(.top) {
                    selectedEdge = .bottom
                } else if candidates.contains(.top) && candidates.contains(.bottom) {
                    selectedEdge = startY >= 0.5 ? .top : .bottom
                } else {
                    selectedEdge = nil
                }
            } else {
                // Ambiguous diagonal motion — ignore so normal pointing works naturally.
                selectedEdge = nil
            }

            guard let edge = selectedEdge else {
                phase = .ignored(touchIDs: [touch.id])
                return []
            }

            let currentAxis = edge.isVertical ? touch.y : touch.x
            let startAxis = edge.isVertical ? startY : startX
            let rawDelta = currentAxis - startAxis
            phase = .active(edge: edge, touchID: touch.id, lastAxisValue: currentAxis)

            var events: [EdgeGestureEvent] = [.began(zone: edge)]
            if abs(rawDelta) > Self.minimumDeltaEpsilon {
                let scaled = scaledDelta(rawDelta, for: edge, configuration: configuration)
                events.append(.changed(zone: edge, delta: scaled))
            }
            return events

        case .active(let edge, let touchID, let lastAxisValue):
            guard touch.id == touchID else {
                // Active finger was swapped directly — cleanly end previous gesture and re-evaluate.
                phase = .idle
                var events: [EdgeGestureEvent] = [.ended(zone: edge)]
                events.append(contentsOf: process(samples: samples, configuration: configuration))
                return events
            }

            let currentAxis = edge.isVertical ? touch.y : touch.x
            let rawDelta = currentAxis - lastAxisValue
            guard abs(rawDelta) > Self.minimumDeltaEpsilon else {
                return []
            }

            phase = .active(edge: edge, touchID: touchID, lastAxisValue: currentAxis)
            let scaled = scaledDelta(rawDelta, for: edge, configuration: configuration)
            return [.changed(zone: edge, delta: scaled)]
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

    private func scaledDelta(_ rawDelta: Float, for edge: EdgeZone, configuration: GestureConfiguration) -> Float {
        let direction: Float = configuration.invertDirection ? -1.0 : 1.0
        let baseline = edge.isVertical ? Self.verticalBaselineGain : Self.horizontalBaselineGain
        return rawDelta * baseline * direction * configuration.sensitivity
    }
}

// MARK: - Live Multi-Device Multitouch + Auto-Recovering CGEventTap Monitor

public final class TrackpadMonitor {
    public typealias EventHandler = ([EdgeGestureEvent]) -> Void

    private static let activeLock = NSLock()
    private static weak var activeInstance: TrackpadMonitor?

    private let lock = NSLock()
    private let stateMachine = EdgeGestureStateMachine()
    private var configuration: GestureConfiguration
    private var devices: [ETMTDeviceRef] = []
    private var activeDeviceKey: UInt?
    private var isStarted = false
    private var isSuppressingCursor = false
    private var eventTap: CFMachPort?
    private var eventTapSource: CFRunLoopSource?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var wakeRecoveryWorkItem: DispatchWorkItem?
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

        lock.lock()
        let wasEnabled = configuration.isEnabled
        configuration = newConfiguration
        if !newConfiguration.isEnabled && wasEnabled {
            resetEvents = stateMachine.reset()
            activeDeviceKey = nil
        } else {
            resetEvents = []
        }
        isSuppressingCursor = (stateMachine.activeZone != nil) && newConfiguration.suppressCursor
        lock.unlock()

        if !resetEvents.isEmpty {
            onEvents(resetEvents)
        }

        if newConfiguration.suppressCursor {
            refreshEventTapIfNeeded()
        } else {
            scheduleTearDownEventTapOnMain()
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

        installWorkspaceObservers()
    }

    public func stop() {
        lock.lock()
        let wasStarted = isStarted
        isStarted = false
        let resetEvents = stateMachine.reset()
        activeDeviceKey = nil
        isSuppressingCursor = false
        let observers = workspaceObservers
        workspaceObservers = []
        let pendingWake = wakeRecoveryWorkItem
        wakeRecoveryWorkItem = nil
        lock.unlock()

        guard wasStarted || !observers.isEmpty else { return }

        pendingWake?.cancel()
        for observer in observers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }

        scheduleTearDownEventTapOnMain()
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
        let work = { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let shouldHaveTap = self.isStarted && self.configuration.suppressCursor
            let existingTap = self.eventTap
            self.lock.unlock()

            guard shouldHaveTap else {
                self.tearDownEventTapOnMain()
                return
            }

            guard Self.isAccessibilityGranted else {
                if existingTap != nil {
                    self.tearDownEventTapOnMain()
                }
                return
            }

            if let tap = existingTap {
                if CFMachPortIsValid(tap) {
                    if !CGEvent.tapIsEnabled(tap: tap) {
                        CGEvent.tapEnable(tap: tap, enable: true)
                    }
                    return
                }
                self.tearDownEventTapOnMain()
            }

            self.installEventTapOnMain()
        }

        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    // MARK: - Sleep / Wake Lifecycle

    private func installWorkspaceObservers() {
        let nc = NSWorkspace.shared.notificationCenter
        let willSleep = nc.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleWillSleep()
        }
        let didWake = nc.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.scheduleWakeRecovery()
        }
        let screensDidWake = nc.addObserver(
            forName: NSWorkspace.screensDidWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.scheduleWakeRecovery()
        }

        lock.lock()
        workspaceObservers = [willSleep, didWake, screensDidWake]
        lock.unlock()
    }

    private func handleWillSleep() {
        lock.lock()
        wakeRecoveryWorkItem?.cancel()
        wakeRecoveryWorkItem = nil
        let resetEvents = stateMachine.reset()
        activeDeviceKey = nil
        isSuppressingCursor = false
        lock.unlock()

        stopMultitouchDevices()
        if !resetEvents.isEmpty {
            onEvents(resetEvents)
        }
    }

    private func scheduleWakeRecovery() {
        lock.lock()
        wakeRecoveryWorkItem?.cancel()
        let resetEvents = stateMachine.reset()
        activeDeviceKey = nil
        isSuppressingCursor = false

        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let stillStarted = self.isStarted
            self.wakeRecoveryWorkItem = nil
            self.lock.unlock()
            guard stillStarted else { return }

            self.stopMultitouchDevices()
            self.startMultitouchDevices()
            self.tearDownEventTapOnMain()
            self.refreshEventTapIfNeeded()
        }
        wakeRecoveryWorkItem = item
        lock.unlock()

        if !resetEvents.isEmpty {
            onEvents(resetEvents)
        }
        // Coalesce didWake + screensDidWake bursts into a single clean hardware rebind.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: item)
    }

    // MARK: - Multi-Device Multitouch Binding

    private func startMultitouchDevices() {
        guard ETMultitouchLoad() else {
            return
        }

        var uniqueKeys = Set<UInt>()
        var boundDevices: [ETMTDeviceRef] = []

        if let cfList = ETMTDeviceCreateList()?.takeRetainedValue() {
            let count = CFArrayGetCount(cfList)
            for idx in 0..<count {
                if let raw = CFArrayGetValueAtIndex(cfList, idx) {
                    let ref = UnsafeMutableRawPointer(mutating: raw)
                    let key = UInt(bitPattern: ref)
                    if uniqueKeys.insert(key).inserted {
                        ETMTDeviceRetain(ref)
                        boundDevices.append(ref)
                    }
                }
            }
        }

        if boundDevices.isEmpty, let fallback = ETMTDeviceCreateDefault() {
            boundDevices.append(fallback)
        }

        for device in boundDevices {
            ETMTRegisterContactFrameCallback(device, trackpadFrameCallback)
            ETMTDeviceStart(device, 0)
        }

        lock.lock()
        devices = boundDevices
        lock.unlock()
    }

    private func stopMultitouchDevices() {
        lock.lock()
        let currentDevices = devices
        devices = []
        activeDeviceKey = nil
        lock.unlock()

        for device in currentDevices {
            ETMTUnregisterContactFrameCallback(device, trackpadFrameCallback)
            ETMTDeviceStop(device)
            ETMTDeviceRelease(device)
        }
    }

    // MARK: - Minimal Thread-Safe Touch Callback

    fileprivate static func handleGlobalFrame(
        device: ETMTDeviceRef,
        data: UnsafeMutablePointer<ETMTTouch>?,
        nFingers: Int32
    ) {
        activeLock.lock()
        let instance = activeInstance
        activeLock.unlock()

        guard let instance else { return }
        instance.handleFrame(deviceKey: UInt(bitPattern: device), data: data, nFingers: nFingers)
    }

    private func handleFrame(
        deviceKey: UInt,
        data: UnsafeMutablePointer<ETMTTouch>?,
        nFingers: Int32
    ) {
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

        let hasAnyActive = samples.contains(where: \.isActiveContact)

        lock.lock()
        // Multi-device arbitration: ignore idle 0-finger frames from non-owning trackpads.
        if let ownerKey = activeDeviceKey, ownerKey != deviceKey {
            if !hasAnyActive {
                lock.unlock()
                return
            }
        } else if activeDeviceKey == nil && !hasAnyActive {
            lock.unlock()
            return
        }

        let events = stateMachine.process(samples: samples, configuration: configuration)
        if stateMachine.hasActiveOrPendingTouch {
            activeDeviceKey = deviceKey
        } else if !hasAnyActive || stateMachine.activeZone == nil {
            activeDeviceKey = nil
        }
        isSuppressingCursor = (stateMachine.activeZone != nil) && configuration.suppressCursor
        lock.unlock()

        if !events.isEmpty {
            onEvents(events)
        }
    }

    // MARK: - Safe Auto-Recovering CGEventTap (Main RunLoop Only)

    private func installEventTapOnMain() {
        let mask: CGEventMask =
            (1 << CGEventType.mouseMoved.rawValue) |
            (1 << CGEventType.leftMouseDragged.rawValue) |
            (1 << CGEventType.rightMouseDragged.rawValue) |
            (1 << CGEventType.otherMouseDragged.rawValue)

        // Never pass an unretained `self` pointer to C userInfo — callback resolves via weak activeInstance.
        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: cursorSuppressionCallback,
            userInfo: nil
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

    private func scheduleTearDownEventTapOnMain() {
        if Thread.isMainThread {
            tearDownEventTapOnMain()
        } else {
            // Capture current port/source under lock so teardown works cleanly even during deinit.
            lock.lock()
            let tap = eventTap
            let source = eventTapSource
            eventTap = nil
            eventTapSource = nil
            isSuppressingCursor = false
            lock.unlock()

            guard tap != nil || source != nil else { return }
            DispatchQueue.main.async {
                if let tap {
                    CGEvent.tapEnable(tap: tap, enable: false)
                    CFMachPortInvalidate(tap)
                }
                if let source {
                    CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
                }
            }
        }
    }

    private func tearDownEventTapOnMain() {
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

    fileprivate static func handleGlobalPointerEvent(
        type: CGEventType,
        event: CGEvent
    ) -> Unmanaged<CGEvent>? {
        activeLock.lock()
        let instance = activeInstance
        activeLock.unlock()

        guard let instance else {
            return Unmanaged.passUnretained(event)
        }
        return instance.filterPointerEvent(type: type, event: event)
    }

    private func filterPointerEvent(
        type: CGEventType,
        event: CGEvent
    ) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            lock.lock()
            let tap = eventTap
            lock.unlock()
            if let tap, CFMachPortIsValid(tap) {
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
    TrackpadMonitor.handleGlobalFrame(device: device, data: data, nFingers: nFingers)
}

private func cursorSuppressionCallback(
    _ proxy: CGEventTapProxy,
    _ type: CGEventType,
    _ event: CGEvent,
    _ refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    TrackpadMonitor.handleGlobalPointerEvent(type: type, event: event)
}
