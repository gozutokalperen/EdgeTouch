import SwiftUI
import AppKit

// MARK: - Sleep Mode HUD View Model

@MainActor
final class SleepModeHUDViewModel: ObservableObject {
    @Published var isSleeping: Bool = false
    @Published var isPresented: Bool = false
    @Published var triggerCount: Int = 0
}

// MARK: - Liquid Glass Sleep Mode Notification View

struct SleepModeHUDView: View {
    @ObservedObject var viewModel: SleepModeHUDViewModel
    @Environment(\.colorScheme) private var colorScheme

    private let cornerRadius: CGFloat = 28

    var body: some View {
        let sleeping = viewModel.isSleeping
        let accent = sleeping
            ? Color(red: 0.50, green: 0.58, blue: 1.00)  // cool indigo / blue-white
            : Color(red: 0.25, green: 0.88, blue: 0.58)  // crisp emerald / white
        let badgeFill = accent.opacity(colorScheme == .dark ? 0.22 : 0.16)

        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(badgeFill)
                    .frame(width: 40, height: 40)
                    .overlay(
                        Circle()
                            .strokeBorder(accent.opacity(0.40), lineWidth: 0.75)
                    )
                    .shadow(color: accent.opacity(0.55), radius: 8, x: 0, y: 0)

                symbolIcon(sleeping: sleeping, accent: accent)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.string(sleeping ? "sleep.hud.sleeping.title" : "sleep.hud.awake.title"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .contentTransition(.identity)

                Text(L10n.string(sleeping ? "sleep.hud.sleeping.subtitle" : "sleep.hud.awake.subtitle"))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .contentTransition(.identity)
            }
            .transaction { $0.animation = nil }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(width: 268, height: 64)
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.25), lineWidth: 0.5)
        )
        .scaleEffect(viewModel.isPresented ? 1.0 : 0.90)
        .opacity(viewModel.isPresented ? 1.0 : 0.0)
        .animation(.spring(response: 0.22, dampingFraction: 0.84), value: viewModel.isPresented)
    }

    @ViewBuilder
    private func symbolIcon(sleeping: Bool, accent: Color) -> some View {
        let symbolName = sleeping ? "moon.zzz.fill" : "bolt.fill"
        if #available(macOS 14.0, *) {
            Image(systemName: symbolName)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(accent)
                .symbolEffect(.bounce, value: viewModel.triggerCount)
        } else {
            Image(systemName: symbolName)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(accent)
        }
    }
}

// MARK: - Non-Activating Sleep Mode HUD Controller

@MainActor
public final class SleepModeHUDController {
    private static let bubbleSize = NSSize(width: 268, height: 64)
    private static let shadowMargin: CGFloat = 22
    private static let cornerRadius: CGFloat = 28

    private let viewModel = SleepModeHUDViewModel()
    private let panel: NSPanel
    private let shadowWrapper: NSView
    private let glassEffectView: NSView
    private let hostingView: NSHostingView<SleepModeHUDView>
    private var dismissWorkItem: DispatchWorkItem?
    private var orderOutWorkItem: DispatchWorkItem?

    public init() {
        let hostingView = NSHostingView(rootView: SleepModeHUDView(viewModel: viewModel))
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        self.hostingView = hostingView

        let rootContainer = NSView()
        rootContainer.wantsLayer = true
        rootContainer.layer?.backgroundColor = NSColor.clear.cgColor

        let shadowWrapper = NSView()
        shadowWrapper.wantsLayer = true
        shadowWrapper.layer?.backgroundColor = NSColor.clear.cgColor
        shadowWrapper.shadow = Self.makeDepthShadow()
        self.shadowWrapper = shadowWrapper

        let glassView = Self.makeNativeGlassView(
            contentView: hostingView,
            cornerRadius: Self.cornerRadius,
            tintColor: Self.tintColor(isSleeping: false)
        )
        self.glassEffectView = glassView

        let margin = Self.shadowMargin
        let panelSize = NSSize(
            width: Self.bubbleSize.width + margin * 2,
            height: Self.bubbleSize.height + margin * 2
        )
        shadowWrapper.frame = NSRect(origin: NSPoint(x: margin, y: margin), size: Self.bubbleSize)
        glassView.frame = shadowWrapper.bounds
        hostingView.frame = glassView.bounds

        shadowWrapper.addSubview(glassView)
        rootContainer.addSubview(shadowWrapper)

        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: panelSize),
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

    public func show(isSleeping: Bool) {
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
        orderOutWorkItem?.cancel()
        orderOutWorkItem = nil

        viewModel.isSleeping = isSleeping
        viewModel.triggerCount &+= 1
        updateGlassTint(isSleeping: isSleeping)

        let origin = centeredPanelOrigin()
        panel.setFrameOrigin(origin)

        if !panel.isVisible {
            panel.orderFrontRegardless()
        }

        viewModel.isPresented = true
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.22
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            self.panel.animator().alphaValue = 1.0
        }

        let dismiss = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.viewModel.isPresented = false
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.30
                ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                self.panel.animator().alphaValue = 0.0
            }
            let orderOut = DispatchWorkItem { [weak self] in
                guard let self, !self.viewModel.isPresented else { return }
                self.panel.orderOut(nil)
            }
            self.orderOutWorkItem = orderOut
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.32, execute: orderOut)
        }
        dismissWorkItem = dismiss
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: dismiss)
    }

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

    private func updateGlassTint(isSleeping: Bool) {
        if #available(macOS 26.0, *), let glass = glassEffectView as? NSGlassEffectView {
            glass.tintColor = Self.tintColor(isSleeping: isSleeping)
        }
    }

    private static func tintColor(isSleeping: Bool) -> NSColor {
        let base = isSleeping
            ? NSColor(srgbRed: 0.45, green: 0.55, blue: 1.00, alpha: 1.0)
            : NSColor(srgbRed: 0.22, green: 0.85, blue: 0.56, alpha: 1.0)
        return NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.darkAqua, .vibrantDark, .aqua, .vibrantLight])
            let isDark = (match == .darkAqua || match == .vibrantDark)
            return base.withAlphaComponent(isDark ? 0.12 : 0.08)
        }
    }

    private static func makeDepthShadow() -> NSShadow {
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.32)
        shadow.shadowBlurRadius = 20
        shadow.shadowOffset = NSSize(width: 0, height: -8)
        return shadow
    }

    private func centeredPanelOrigin() -> NSPoint {
        let mouseLocation = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) }) ?? NSScreen.main
        let margin = Self.shadowMargin
        guard let screen else {
            return NSPoint(x: 400 - margin, y: 120 - margin)
        }
        let visible = screen.visibleFrame
        return NSPoint(
            x: visible.midX - Self.bubbleSize.width / 2 - margin,
            y: visible.minY + 86 - margin
        )
    }
}
