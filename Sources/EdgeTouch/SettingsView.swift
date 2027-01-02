import SwiftUI
import AppKit
import ServiceManagement

@MainActor
final class SettingsStatusModel: ObservableObject {
    @Published var isAccessibilityGranted: Bool = TrackpadMonitor.isAccessibilityGranted
    @Published var launchAtLoginEnabled: Bool = (SMAppService.mainApp.status == .enabled)
    @Published var launchAtLoginStatusNote: String?
    var refreshTimer: Timer?
}

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var statusModel: SettingsStatusModel
    @ObservedObject var updateManager: UpdateManager
    let onRefreshEventTap: () -> Void
    let onMenuStateChange: () -> Void

    private var appIconImage: NSImage? {
        if let icon = NSImage(named: NSImage.applicationIconName) {
            return icon
        }
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let image = NSImage(contentsOf: url) {
            return image
        }
        return nil
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                headerSection
                sleepModeSection
                trackpadPreviewSection
                edgeTogglesSection
                behaviorSection
                systemSection
                updatesSection
                aboutFooter
            }
            .padding(20)
        }
        .frame(width: 468, height: 790)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            refreshStatuses()
            startVisibilityScopedTimer()
        }
        .onDisappear {
            statusModel.refreshTimer?.invalidate()
            statusModel.refreshTimer = nil
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshStatuses()
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(spacing: 14) {
            if let icon = appIconImage {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 52, height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .shadow(color: Color.black.opacity(0.22), radius: 6, x: 0, y: 2)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color(white: 0.14))
                        .frame(width: 52, height: 52)
                    Image(systemName: "hand.draw.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(.white)
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("EdgeTouch")
                    .font(.system(size: 19, weight: .semibold))
                Text(headerSubtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(headerSubtitleColor)
            }

            Spacer()

            Toggle("", isOn: Binding(
                get: { settings.isEnabled },
                set: { newValue in
                    settings.isEnabled = newValue
                    onMenuStateChange()
                }
            ))
            .toggleStyle(.switch)
            .labelsHidden()
        }
    }

    private var headerSubtitle: String {
        if settings.isSleepMode {
            return L10n.string("sleep.hud.sleeping.subtitle")
        }
        return L10n.string(settings.isEnabled ? "settings.header.active" : "settings.header.paused")
    }

    private var headerSubtitleColor: Color {
        if settings.isSleepMode {
            return Color(red: 0.45, green: 0.55, blue: 1.00)
        }
        return settings.isEnabled ? Color.secondary : Color.orange
    }

    // MARK: - Sleep Mode Control

    private var sleepModeSection: some View {
        let sleeping = settings.isSleepMode
        let accent = sleeping
            ? Color(red: 0.45, green: 0.55, blue: 1.00)
            : Color(red: 0.22, green: 0.85, blue: 0.56)

        return HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(accent.opacity(sleeping ? 0.22 : 0.14))
                    .frame(width: 36, height: 36)
                    .overlay(
                        Circle()
                            .strokeBorder(accent.opacity(0.35), lineWidth: 0.75)
                    )
                Image(systemName: sleeping ? "moon.zzz.fill" : "bolt.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(accent)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.string("sleep.card.title"))
                    .font(.system(size: 13, weight: .semibold))
                Text(L10n.string(sleeping ? "sleep.card.sleeping_subtitle" : "sleep.card.active_subtitle"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 8)

            Button {
                settings.isSleepMode.toggle()
                onMenuStateChange()
            } label: {
                Text(L10n.string(sleeping ? "sleep.card.button_wake" : "sleep.card.button_sleep"))
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .controlSize(.small)
            .buttonStyle(.borderedProminent)
            .tint(sleeping ? Color(red: 0.42, green: 0.50, blue: 0.96) : nil)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(sleeping ? accent.opacity(0.10) : Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(sleeping ? accent.opacity(0.42) : Color.primary.opacity(0.08), lineWidth: 0.75)
        )
    }

    // MARK: - Live MacBook Force Touch Trackpad Preview

    private var trackpadPreviewSection: some View {
        let trackpadWidth: CGFloat = 296
        let trackpadHeight: CGFloat = 186 // Authentic ~1.59:1 MacBook Force Touch trackpad aspect ratio
        let thickness = CGFloat(settings.edgeThickness)
        let effectiveActive = settings.isEnabled && !settings.isSleepMode
        let activeTop = effectiveActive && settings.topEdgeEnabled
        let activeBottom = effectiveActive && settings.bottomEdgeEnabled
        let activeLeft = effectiveActive && settings.leftEdgeEnabled
        let activeRight = effectiveActive && settings.rightEdgeEnabled
        let bandW = trackpadWidth * thickness
        let bandH = trackpadHeight * thickness

        return VStack(spacing: 8) {
            ZStack {
                // Subtle metallic chamfered MacBook palm-rest recess
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(white: 0.24), Color(white: 0.14)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: trackpadWidth + 8, height: trackpadHeight + 8)
                    .shadow(color: Color.black.opacity(0.28), radius: 10, x: 0, y: 4)

                // Trackpad glass surface
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(white: 0.135), Color(white: 0.085)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )

                    // Top edge zone band (Keyboard Backlight - Amber)
                    VStack(spacing: 0) {
                        ZStack {
                            Rectangle()
                                .fill(EdgeZone.top.accentColor.opacity(activeTop ? 0.16 : 0.04))
                            Capsule(style: .continuous)
                                .fill(EdgeZone.top.accentColor.opacity(zoneOpacity(.top)))
                                .frame(width: trackpadWidth * 0.48, height: 5)
                                .shadow(color: EdgeZone.top.accentColor.opacity(activeTop ? 0.6 : 0), radius: 5)
                        }
                        .frame(height: bandH)
                        Spacer(minLength: 0)
                    }

                    // Bottom edge zone band (Media Scrub - Purple)
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        ZStack {
                            Rectangle()
                                .fill(EdgeZone.bottom.accentColor.opacity(activeBottom ? 0.16 : 0.04))
                            Capsule(style: .continuous)
                                .fill(EdgeZone.bottom.accentColor.opacity(zoneOpacity(.bottom)))
                                .frame(width: trackpadWidth * 0.48, height: 5)
                                .shadow(color: EdgeZone.bottom.accentColor.opacity(activeBottom ? 0.6 : 0), radius: 5)
                        }
                        .frame(height: bandH)
                    }

                    // Left edge zone band (Display Brightness - Blue)
                    HStack(spacing: 0) {
                        ZStack {
                            Rectangle()
                                .fill(EdgeZone.left.accentColor.opacity(activeLeft ? 0.16 : 0.04))
                            Capsule(style: .continuous)
                                .fill(EdgeZone.left.accentColor.opacity(zoneOpacity(.left)))
                                .frame(width: 5, height: trackpadHeight * 0.48)
                                .shadow(color: EdgeZone.left.accentColor.opacity(activeLeft ? 0.6 : 0), radius: 5)
                        }
                        .frame(width: bandW)
                        Spacer(minLength: 0)
                    }

                    // Right edge zone band (Volume - Green)
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        ZStack {
                            Rectangle()
                                .fill(EdgeZone.right.accentColor.opacity(activeRight ? 0.16 : 0.04))
                            Capsule(style: .continuous)
                                .fill(EdgeZone.right.accentColor.opacity(zoneOpacity(.right)))
                                .frame(width: 5, height: trackpadHeight * 0.48)
                                .shadow(color: EdgeZone.right.accentColor.opacity(activeRight ? 0.6 : 0), radius: 5)
                        }
                        .frame(width: bandW)
                    }

                    // Inner crisp glass border
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.28), Color.white.opacity(0.08)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1.0
                        )

                    // Center readout
                    VStack(spacing: 4) {
                        if settings.isSleepMode {
                            Image(systemName: "moon.zzz.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Color(red: 0.55, green: 0.65, blue: 1.00))
                        }
                        Text(settings.isSleepMode
                             ? L10n.string("sleep.hud.sleeping.title")
                             : L10n.format("settings.preview.edge_width_format", Int(round(settings.edgeThickness * 100))))
                            .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.88))
                            .lineLimit(1)
                            .contentTransition(.identity)
                            .transaction { $0.animation = nil }
                        Text(settings.isSleepMode
                             ? L10n.string("sleep.hud.sleeping.subtitle")
                             : L10n.string("settings.preview.trackpad_label"))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white.opacity(0.42))
                    }
                }
                .frame(width: trackpadWidth, height: trackpadHeight)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
    }

    private func zoneOpacity(_ zone: EdgeZone) -> Double {
        guard settings.isEnabled && !settings.isSleepMode && settings.isZoneEnabled(zone) else {
            return 0.14
        }
        return 0.92
    }

    // MARK: - Edge Toggles

    private var edgeTogglesSection: some View {
        SettingsCard(title: L10n.string("settings.section.edge_sliders")) {
            edgeToggleRow(
                zone: .right,
                detail: L10n.string("edge.detail.vertical"),
                binding: Binding(
                    get: { settings.rightEdgeEnabled },
                    set: { settings.rightEdgeEnabled = $0; onMenuStateChange() }
                )
            )
            Divider()
            edgeToggleRow(
                zone: .left,
                detail: L10n.string("edge.detail.vertical"),
                binding: Binding(
                    get: { settings.leftEdgeEnabled },
                    set: { settings.leftEdgeEnabled = $0; onMenuStateChange() }
                )
            )
            Divider()
            edgeToggleRow(
                zone: .top,
                detail: L10n.string("edge.detail.horizontal"),
                binding: Binding(
                    get: { settings.topEdgeEnabled },
                    set: { settings.topEdgeEnabled = $0; onMenuStateChange() }
                )
            )
            Divider()
            edgeToggleRow(
                zone: .bottom,
                detail: L10n.string("edge.detail.media"),
                binding: Binding(
                    get: { settings.bottomEdgeEnabled },
                    set: { settings.bottomEdgeEnabled = $0; onMenuStateChange() }
                )
            )
        }
    }

    private func edgeToggleRow(zone: EdgeZone, detail: String, binding: Binding<Bool>) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(zone.accentColor)
                .frame(width: 8, height: 8)
            Image(systemName: zone.defaultSymbolName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(zone.accentColor)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(L10n.format("edge.settings_row_format", zone.shortEdgeLabel, zone.title))
                    .font(.system(size: 12.5, weight: .medium))
                Text(detail)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("", isOn: binding)
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
        }
        .padding(.vertical, 3)
    }

    // MARK: - Behavior & Feel

    private var behaviorSection: some View {
        SettingsCard(title: L10n.string("settings.section.behavior")) {
            VStack(alignment: .leading, spacing: 10) {
                VStack(spacing: 4) {
                    HStack {
                        Text(L10n.string("settings.behavior.edge_width"))
                            .font(.system(size: 12.5, weight: .medium))
                        Spacer()
                        HStack(spacing: 1) {
                            Text("\(Int(round(settings.edgeThickness * 100)))")
                                .font(.system(size: 12, weight: .medium, design: .rounded).monospacedDigit())
                                .contentTransition(.identity)
                            Text("%")
                                .font(.system(size: 11, weight: .regular, design: .rounded))
                                .foregroundStyle(.secondary)
                                .contentTransition(.identity)
                        }
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(minWidth: 44, alignment: .trailing)
                        .transaction { $0.animation = nil }
                    }
                    Slider(value: $settings.edgeThickness, in: 0.08...0.18, step: 0.01)
                }

                Divider()

                VStack(spacing: 4) {
                    HStack {
                        Text(L10n.string("settings.behavior.sensitivity"))
                            .font(.system(size: 12.5, weight: .medium))
                        Spacer()
                        Text(String(format: "%.1fx", settings.sensitivity))
                            .font(.system(size: 12, weight: .medium, design: .rounded).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .frame(minWidth: 44, alignment: .trailing)
                            .contentTransition(.identity)
                            .transaction { $0.animation = nil }
                    }
                    Slider(value: $settings.sensitivity, in: 0.5...2.5, step: 0.1)
                }

                Divider()

                Toggle(L10n.string("settings.behavior.invert_direction"), isOn: $settings.invertDirection)
                    .font(.system(size: 12.5, weight: .medium))
                    .toggleStyle(.switch)
                    .controlSize(.small)

                Divider()

                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(L10n.string("settings.behavior.suppress_cursor"))
                            .font(.system(size: 12.5, weight: .medium))
                        Text(L10n.string("settings.behavior.suppress_cursor_note"))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: $settings.suppressCursor)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .labelsHidden()
                }

                Divider()

                HStack {
                    Text(L10n.string("settings.behavior.hud_position"))
                        .font(.system(size: 12.5, weight: .medium))
                    Spacer()
                    Picker("", selection: $settings.hudPosition) {
                        ForEach(HUDPosition.allCases) { pos in
                            Text(pos.title).tag(pos)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 210)
                    .labelsHidden()
                }
            }
        }
    }

    // MARK: - System & Permissions

    private var systemSection: some View {
        SettingsCard(title: L10n.string("settings.section.system")) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(L10n.string("settings.system.launch_at_login"))
                            .font(.system(size: 12.5, weight: .medium))
                        if let note = statusModel.launchAtLoginStatusNote {
                            Text(note)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { statusModel.launchAtLoginEnabled },
                        set: { setLaunchAtLogin($0) }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
                }

                Divider()

                HStack(spacing: 10) {
                    Image(systemName: statusModel.isAccessibilityGranted ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(statusModel.isAccessibilityGranted ? Color.green : Color.orange)
                        .font(.system(size: 15))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(L10n.string("settings.accessibility.title"))
                            .font(.system(size: 12.5, weight: .medium))
                        Text(L10n.string(statusModel.isAccessibilityGranted ? "settings.accessibility.granted" : "settings.accessibility.not_granted"))
                            .font(.system(size: 10.5))
                            .foregroundStyle(statusModel.isAccessibilityGranted ? Color.green : Color.orange)
                    }
                    Spacer()
                    Button(L10n.string("settings.accessibility.open_settings")) {
                        openAccessibilitySettings()
                    }
                    .controlSize(.small)
                }
            }
        }
    }

    // MARK: - Software Updates

    private var updatesSection: some View {
        SettingsCard(title: L10n.string("settings.section.updates")) {
            VStack(alignment: .leading, spacing: 10) {
                Toggle(L10n.string("settings.updates.auto_check"), isOn: $settings.autoCheckForUpdates)
                    .font(.system(size: 12.5, weight: .medium))
                    .toggleStyle(.switch)
                    .controlSize(.small)

                Divider()

                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(L10n.string("settings.updates.auto_install"))
                            .font(.system(size: 12.5, weight: .medium))
                        Text(L10n.string("settings.updates.auto_install_note"))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: $settings.autoInstallUpdates)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .labelsHidden()
                        .disabled(!settings.autoCheckForUpdates)
                }

                Divider()

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(L10n.string("settings.updates.feed_url"))
                            .font(.system(size: 12, weight: .medium))
                        Spacer()
                        if settings.updateFeedURL != AppSettings.defaultUpdateFeedURL {
                            Button(L10n.string("settings.updates.reset_default")) {
                                settings.resetUpdateFeedURLToDefault()
                            }
                            .buttonStyle(.link)
                            .font(.system(size: 10.5))
                        }
                    }
                    TextField(
                        L10n.string("settings.updates.feed_url_placeholder"),
                        text: $settings.updateFeedURL
                    )
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11.5))
                    Text(L10n.string("settings.updates.feed_url_hint"))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }

                Divider()

                updateStatusView

                HStack {
                    Spacer()
                    Button(L10n.string("settings.updates.check_now")) {
                        updateManager.checkForUpdates(userInitiated: true)
                    }
                    .controlSize(.small)
                    .disabled(updateManager.state.isBusy)
                }
            }
        }
    }

    @ViewBuilder
    private var updateStatusView: some View {
        switch updateManager.state {
        case .idle:
            HStack(spacing: 8) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .foregroundStyle(.secondary)
                Text(L10n.string("settings.updates.status.idle"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

        case .checking:
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text(L10n.string("settings.updates.status.checking"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

        case .upToDate:
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color.green)
                Text(L10n.string("settings.updates.status.up_to_date"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.green)
            }

        case .available(let manifest):
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.down.circle.fill")
                        .foregroundStyle(Color.accentColor)
                    Text(L10n.format("settings.updates.status.available_format", manifest.version))
                        .font(.system(size: 11.5, weight: .semibold))
                    Spacer()
                    Button(L10n.string("settings.updates.install_now")) {
                        updateManager.downloadAndInstall(manifest: manifest)
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                }
                if let notes = manifest.releaseNotes, !notes.isEmpty {
                    Text(notes)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
            }

        case .downloading(let manifest, let progress):
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(L10n.format("settings.updates.status.downloading_format", manifest.version, Int(round(progress * 100))))
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                    Spacer()
                }
                ProgressView(value: progress, total: 1.0)
                    .progressViewStyle(.linear)
            }

        case .verifying:
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text(L10n.string("settings.updates.status.verifying"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

        case .installing:
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text(L10n.string("settings.updates.status.installing"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.accentColor)
            }

        case .failed(let message):
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(Color.orange)
                Text(message)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - About Footer

    private var aboutFooter: some View {
        VStack(spacing: 6) {
            Divider()
                .padding(.top, 2)
            HStack(spacing: 6) {
                Text("EdgeTouch")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Text("•")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                Text("GOZUTOK INSTRUMENTS & SOLUTIONS CO.")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String {
                Text(L10n.format("settings.about.version_format", version))
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.top, 2)
    }

    // MARK: - Helpers

    private func startVisibilityScopedTimer() {
        statusModel.refreshTimer?.invalidate()
        statusModel.refreshTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { _ in
            Task { @MainActor in
                refreshStatuses()
            }
        }
    }

    private func refreshStatuses() {
        let trusted = TrackpadMonitor.isAccessibilityGranted
        if trusted != statusModel.isAccessibilityGranted {
            statusModel.isAccessibilityGranted = trusted
            onRefreshEventTap()
        } else {
            statusModel.isAccessibilityGranted = trusted
        }

        let status = SMAppService.mainApp.status
        statusModel.launchAtLoginEnabled = (status == .enabled)
        switch status {
        case .requiresApproval:
            statusModel.launchAtLoginStatusNote = L10n.string("settings.system.login_requires_approval")
        case .notFound:
            statusModel.launchAtLoginStatusNote = L10n.string("settings.system.login_not_found")
        default:
            statusModel.launchAtLoginStatusNote = nil
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        LaunchAtLoginManager.markUserConfigured()
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            statusModel.launchAtLoginEnabled = (SMAppService.mainApp.status == .enabled)
            statusModel.launchAtLoginStatusNote = SMAppService.mainApp.status == .requiresApproval
                ? L10n.string("settings.system.login_requires_approval")
                : nil
        } catch {
            statusModel.launchAtLoginEnabled = (SMAppService.mainApp.status == .enabled)
            statusModel.launchAtLoginStatusNote = L10n.string("settings.system.login_bundle_required")
        }
    }

    private func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}

// MARK: - Reusable Card

private struct SettingsCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            VStack(alignment: .leading, spacing: 6) {
                content
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
            )
        }
    }
}
