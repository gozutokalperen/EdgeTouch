import SwiftUI
import AppKit

// MARK: - HUD View Model

@MainActor
final class SliderHUDViewModel: ObservableObject {
    @Published var state: HUDDisplayState = HUDDisplayState(
        zone: .right,
        value: 0.5,
        displayText: "50%",
        symbolName: "speaker.wave.2.fill"
    )
    @Published var hudPosition: HUDPosition = .matchingEdge
    @Published var isPresented: Bool = false

    var isVerticalLayout: Bool {
        hudPosition == .matchingEdge && state.zone.isVertical
    }

    var bubbleCornerRadius: CGFloat {
        isVerticalLayout ? 30 : 24
    }
}

// MARK: - Jitter-Free Numeric Readout

private struct HUDNumericReadout: View {
    let text: String
    let fontSize: CGFloat
    let alignment: Alignment
    let minWidth: CGFloat

    var body: some View {
        Group {
            if text.hasSuffix("%") {
                let digits = String(text.dropLast())
                HStack(spacing: 1) {
                    Text(digits)
                        .font(.system(size: fontSize, weight: .semibold, design: .rounded).monospacedDigit())
                        .contentTransition(.identity)
                    Text("%")
                        .font(.system(size: fontSize - 1, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .contentTransition(.identity)
                }
            } else {
                Text(text)
                    .font(.system(size: fontSize, weight: .semibold, design: .rounded).monospacedDigit())
                    .contentTransition(.identity)
            }
        }
        .foregroundStyle(.primary)
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
        .frame(minWidth: minWidth, alignment: alignment)
        .transaction { $0.animation = nil }
    }
}

// MARK: - Liquid Glass SwiftUI Bubble Content

struct SliderHUDView: View {
    @ObservedObject var viewModel: SliderHUDViewModel
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let cornerRadius = viewModel.bubbleCornerRadius
        let accent = viewModel.state.isUnavailable ? Color.secondary : viewModel.state.zone.accentColor

        Group {
            if viewModel.isVerticalLayout {
                verticalBubble
            } else {
                horizontalBubble
            }
        }
        .overlay(specularInnerRim(cornerRadius: cornerRadius, accent: accent))
        .scaleEffect(viewModel.isPresented ? 1.0 : 0.92)
        .opacity(viewModel.isPresented ? 1.0 : 0.0)
        // Animate ONLY bubble enter/exit — bar fill and numeric readouts track instantaneously at 120fps.
        .animation(.spring(response: 0.20, dampingFraction: 0.86), value: viewModel.isPresented)
    }

    private var verticalBubble: some View {
        let state = viewModel.state
        let accent = state.isUnavailable ? Color.secondary : state.zone.accentColor
        let trackFill = colorScheme == .dark ? Color.white.opacity(0.16) : Color.black.opacity(0.12)

        return VStack(spacing: 12) {
            HUDNumericReadout(
                text: state.isUnavailable ? "—" : state.displayText,
                fontSize: 12,
                alignment: .center,
                minWidth: 46
            )

            GeometryReader { geo in
                ZStack(alignment: .bottom) {
                    Capsule(style: .continuous)
                        .fill(trackFill)
                    Capsule(style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [accent.opacity(0.82), accent],
                                startPoint: .bottom,
                                endPoint: .top
                            )
                        )
                        .frame(height: max(10, geo.size.height * CGFloat(state.value)))
                        .shadow(color: accent.opacity(0.45), radius: 6, x: 0, y: 0)
                        .transaction { $0.animation = nil }
                }
            }
            .frame(width: 10, height: 122)

            Image(systemName: state.symbolName)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(accent)
                .frame(width: 26, height: 26)
                .contentTransition(.identity)
                .transaction { $0.animation = nil }
        }
        .padding(.vertical, 16)
        .padding(.horizontal, 12)
        .frame(width: 72, height: 220)
    }

    private var horizontalBubble: some View {
        let state = viewModel.state
        let accent = state.isUnavailable ? Color.secondary : state.zone.accentColor
        let trackFill = colorScheme == .dark ? Color.white.opacity(0.16) : Color.black.opacity(0.12)
        let badgeFill = accent.opacity(colorScheme == .dark ? 0.18 : 0.14)

        return HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(badgeFill)
                    .frame(width: 38, height: 38)
                    .overlay(
                        Circle()
                            .strokeBorder(accent.opacity(0.32), lineWidth: 0.75)
                    )
                Image(systemName: state.symbolName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(accent)
                    .contentTransition(.identity)
                    .transaction { $0.animation = nil }
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(state.zone.title)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    HUDNumericReadout(
                        text: state.displayText,
                        fontSize: 12.5,
                        alignment: .trailing,
                        minWidth: 46
                    )
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule(style: .continuous)
                            .fill(trackFill)
                        Capsule(style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [accent.opacity(0.80), accent],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(10, geo.size.width * CGFloat(state.value)))
                            .shadow(color: accent.opacity(0.42), radius: 5, x: 0, y: 0)
                            .transaction { $0.animation = nil }
                    }
                }
                .frame(height: 8)

                if let subtitle = state.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .contentTransition(.identity)
                        .transaction { $0.animation = nil }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(width: 288, height: state.subtitle == nil ? 66 : 78)
    }

    private func specularInnerRim(cornerRadius: CGFloat, accent: Color) -> some View {
        let topRim = colorScheme == .dark ? Color.white.opacity(0.40) : Color.white.opacity(0.78)
        let bottomRim = colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.10)
        return RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .strokeBorder(
                LinearGradient(
                    colors: [topRim, accent.opacity(0.28), bottomRim],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 1.0
            )
    }
}

// MARK: - Native Liquid Glass HUD Controller

@MainActor
public final class SliderHUDController {
    private struct PanelLayoutKey: Equatable {
        let zone: EdgeZone
        let hasSubtitle: Bool
        let position: HUDPosition
        let isUnavailable: Bool
    }

    private static let shadowMargin: CGFloat = 22

    private let viewModel = SliderHUDViewModel()
    private let settings: AppSettings
    private let panel: NSPanel
    private let rootContainer: NSView
    private let shadowWrapper: NSView
    private let hostingView: NSHostingView<SliderHUDView>
    private var glassEffectView: NSView
    private var hideWorkItem: DispatchWorkItem?
    private var watchdogWorkItem: DispatchWorkItem?
    private var lastLayoutKey: PanelLayoutKey?

    public init(settings: AppSettings) {
        self.settings = settings

        let hostingView = NSHostingView(rootView: SliderHUDView(viewModel: viewModel))
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        self.hostingView = hostingView

        let rootContainer = NSView()
        rootContainer.wantsLayer = true
        rootContainer.layer?.backgroundColor = NSColor.clear.cgColor
        self.rootContainer = rootContainer

        let shadowWrapper = NSView()
        shadowWrapper.wantsLayer = true
        shadowWrapper.layer?.backgroundColor = NSColor.clear.cgColor
        shadowWrapper.shadow = Self.makeDepthShadow()
        self.shadowWrapper = shadowWrapper

        let glassView = Self.makeNativeGlassView(
            contentView: hostingView,
            cornerRadius: 24,
            tintColor: Self.dynamicTintColor(for: .right)
        )
        self.glassEffectView = glassView

        shadowWrapper.addSubview(glassView)
        rootContainer.addSubview(shadowWrapper)

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 332, height: 122),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.contentView = rootContainer
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.alphaValue = 0.0
        self.panel = panel
    }

    public func show(state: HUDDisplayState) {
        hideWorkItem?.cancel()
        hideWorkItem = nil
        watchdogWorkItem?.cancel()
        watchdogWorkItem = nil

        let position = settings.hudPosition
        let layoutKey = PanelLayoutKey(
            zone: state.zone,
            hasSubtitle: state.subtitle != nil,
            position: position,
            isUnavailable: state.isUnavailable
        )

        // Update state immediately with zero SwiftUI value animation for instant real-time tracking.
        viewModel.hudPosition = position
        viewModel.state = state

        // Skip expensive AppKit window/glass relayout during continuous sliding on the same edge.
        if !panel.isVisible || lastLayoutKey != layoutKey {
            lastLayoutKey = layoutKey

            let bubbleSize = bubbleSize(for: state, position: position)
            let cornerRadius: CGFloat = viewModel.bubbleCornerRadius
            let tint = state.isUnavailable ? Self.neutralTintColor() : Self.dynamicTintColor(for: state.zone)
            updateGlassAppearance(cornerRadius: cornerRadius, tintColor: tint)

            let margin = Self.shadowMargin
            let panelSize = NSSize(width: bubbleSize.width + margin * 2, height: bubbleSize.height + margin * 2)
            let origin = panelOrigin(for: state.zone, bubbleSize: bubbleSize, position: position)

            panel.setFrame(NSRect(origin: origin, size: panelSize), display: true)
            shadowWrapper.frame = NSRect(x: margin, y: margin, width: bubbleSize.width, height: bubbleSize.height)
            glassEffectView.frame = shadowWrapper.bounds
            hostingView.frame = glassEffectView.bounds

            if !panel.isVisible {
                panel.orderFrontRegardless()
            }
        }

        if !viewModel.isPresented {
            viewModel.isPresented = true
        }
        if panel.alphaValue < 0.99 {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.08
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                self.panel.animator().alphaValue = 1.0
            }
        }

        // Safety watchdog: never allow the HUD bubble to remain stuck on screen.
        let watchdog = DispatchWorkItem { [weak self] in
            self?.scheduleHide()
        }
        watchdogWorkItem = watchdog
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: watchdog)
    }

    public func scheduleHide() {
        watchdogWorkItem?.cancel()
        watchdogWorkItem = nil
        hideWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.viewModel.isPresented = false
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.22
                ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                self.panel.animator().alphaValue = 0.0
            }, completionHandler: {
                Task { @MainActor in
                    if self.panel.alphaValue <= 0.01 {
                        self.panel.orderOut(nil)
                        self.lastLayoutKey = nil
                    }
                }
            })
        }
        hideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: item)
    }

    // MARK: - Native Glass Surface Builder

    private static func makeNativeGlassView(
        contentView: NSView,
        cornerRadius: CGFloat,
        tintColor: NSColor
    ) -> NSView {
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.style = .regular
            glass.cornerRadius = cornerRadius
            glass.tintColor = tintColor
            glass.contentView = contentView
            contentView.autoresizingMask = [.width, .height]
            return glass
        } else {
            let effect = NSVisualEffectView()
            effect.material = .hudWindow
            effect.blendingMode = .behindWindow
            effect.state = .active
            effect.isEmphasized = true
            effect.wantsLayer = true
            effect.layer?.cornerCurve = .continuous
            effect.layer?.cornerRadius = cornerRadius
            effect.layer?.masksToBounds = true
            contentView.autoresizingMask = [.width, .height]
            effect.addSubview(contentView)
            return effect
        }
    }

    private func updateGlassAppearance(cornerRadius: CGFloat, tintColor: NSColor) {
        if #available(macOS 26.0, *), let glass = glassEffectView as? NSGlassEffectView {
            glass.cornerRadius = cornerRadius
            glass.tintColor = tintColor
        } else if let effect = glassEffectView as? NSVisualEffectView {
            effect.layer?.cornerCurve = .continuous
            effect.layer?.cornerRadius = cornerRadius
        }
    }

    private static func makeDepthShadow() -> NSShadow {
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.30)
        shadow.shadowBlurRadius = 18
        shadow.shadowOffset = NSSize(width: 0, height: -6)
        return shadow
    }

    private static func dynamicTintColor(for zone: EdgeZone) -> NSColor {
        let baseNSColor: NSColor
        switch zone {
        case .right:
            baseNSColor = NSColor(srgbRed: 0.204, green: 0.780, blue: 0.349, alpha: 1.0)
        case .left:
            baseNSColor = NSColor(srgbRed: 0.039, green: 0.518, blue: 1.000, alpha: 1.0)
        case .top:
            baseNSColor = NSColor(srgbRed: 1.000, green: 0.722, blue: 0.000, alpha: 1.0)
        case .bottom:
            baseNSColor = NSColor(srgbRed: 0.749, green: 0.353, blue: 0.949, alpha: 1.0)
        }
        return NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .vibrantDark, .aqua, .vibrantLight]) == .darkAqua
                || appearance.bestMatch(from: [.darkAqua, .vibrantDark, .aqua, .vibrantLight]) == .vibrantDark
            return baseNSColor.withAlphaComponent(isDark ? 0.10 : 0.07)
        }
    }

    private static func neutralTintColor() -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .vibrantDark, .aqua, .vibrantLight]) == .darkAqua
                || appearance.bestMatch(from: [.darkAqua, .vibrantDark, .aqua, .vibrantLight]) == .vibrantDark
            return NSColor.white.withAlphaComponent(isDark ? 0.05 : 0.14)
        }
    }

    // MARK: - Screen Positioning

    private func activeScreen() -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) }) ?? NSScreen.main
    }

    private func bubbleSize(for state: HUDDisplayState, position: HUDPosition) -> NSSize {
        if position == .matchingEdge && state.zone.isVertical {
            return NSSize(width: 72, height: 220)
        }
        return NSSize(width: 288, height: state.subtitle == nil ? 66 : 78)
    }

    private func panelOrigin(for zone: EdgeZone, bubbleSize: NSSize, position: HUDPosition) -> NSPoint {
        let m = Self.shadowMargin
        guard let screen = activeScreen() else {
            return NSPoint(x: 400 - m, y: 120 - m)
        }
        let visible = screen.visibleFrame
        let edgeInset: CGFloat = 24

        let bubbleOrigin: NSPoint
        if position == .bottomCenter {
            bubbleOrigin = NSPoint(
                x: visible.midX - bubbleSize.width / 2,
                y: visible.minY + 44
            )
        } else {
            switch zone {
            case .left:
                bubbleOrigin = NSPoint(
                    x: visible.minX + edgeInset,
                    y: visible.midY - bubbleSize.height / 2
                )
            case .right:
                bubbleOrigin = NSPoint(
                    x: visible.maxX - bubbleSize.width - edgeInset,
                    y: visible.midY - bubbleSize.height / 2
                )
            case .top:
                bubbleOrigin = NSPoint(
                    x: visible.midX - bubbleSize.width / 2,
                    y: visible.maxY - bubbleSize.height - edgeInset
                )
            case .bottom:
                bubbleOrigin = NSPoint(
                    x: visible.midX - bubbleSize.width / 2,
                    y: visible.minY + 44
                )
            }
        }

        return NSPoint(x: bubbleOrigin.x - m, y: bubbleOrigin.y - m)
    }
}
