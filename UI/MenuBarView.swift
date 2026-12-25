import AppKit
import SwiftUI

struct MenuBarView: View {
    @ObservedObject var permissions: Permissions
    @ObservedObject var coordinator: EngineCoordinator
    @ObservedObject var launchAtLogin: LaunchAtLogin
    let openWindow: () -> Void
    private let signature = CodeSignatureInfo.current()
    private let buildStamp = CodeSignatureInfo.buildStamp()

    private let tick = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            Divider()
            engineSection
            if !coordinator.warnings.isEmpty {
                Divider()
                warningsSection
            }
            Divider()
            profileSection
            Divider()
            permissionRows
            if !permissions.allGranted {
                Divider()
                restartHint
            }
            if signature.isAdHoc {
                Divider()
                signatureRow
            }
            Divider()
            footer
        }
        .padding(16)
        .frame(width: Metrics.menuBarWidth)
        .onAppear {
            permissions.refresh()
            launchAtLogin.refresh()
        }
        .onReceive(tick) { _ in
            permissions.refresh()
            launchAtLogin.refresh()
        }
    }

    private var restartHint: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(String(localized: "Did you check the box in System Settings?"))
                .font(.caption.weight(.semibold))
            Text(permissions.inputMonitoring.isGranted
                 ? String(localized: "No restart needed. Within 2 seconds, the Accessibility row shows “Granted”, then press “Start”.")
                 : String(localized: "Input Monitoring requires a restart. System Settings offers to quit and reopen the app itself."))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !permissions.inputMonitoring.isGranted {
                Button(String(localized: "Restart App")) { permissions.restartApp() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Tartarus Control")
                    .font(.headline)
                Text(headerSubtitle)
                    .font(.caption)
                    .foregroundStyle(headerColor)
            }
            Spacer()
            Button(String(localized: "Open")) { openWindow() }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
        }
    }

    private var headerSubtitle: String {
        if !permissions.allGranted { return String(localized: "Engine blocked: permissions missing") }
        switch coordinator.state {
        case .running: return String(localized: "Remapping active")
        case .idle: return String(localized: "Permissions granted, engine ready to start")
        case .failed(let reason): return reason
        }
    }

    private var headerColor: Color {
        if !permissions.allGranted { return .orange }
        switch coordinator.state {
        case .running: return .green
        case .idle: return .secondary
        case .failed: return .orange
        }
    }

    private var profileSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(String(localized: "Profile"))
                .font(.caption.weight(.semibold))

            HStack(spacing: 6) {
                Text(coordinator.activeProfileName ?? String(localized: "No profile"))
                    .font(.caption)
                Spacer()
                if coordinator.isAutoSwitched {
                    Text(String(localized: "per app"))
                        .font(.caption2)
                        .foregroundStyle(Color.accentColor)
                }
            }

            if let error = coordinator.store.lastError {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var warningsSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(coordinator.warnings.messages, id: \.self) { message in
                Text(message)
                    .font(.caption2)
                    .foregroundStyle(Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var engineSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "Remapping"))
                        .font(.callout.weight(.medium))
                    HStack(spacing: 5) {
                        if let device = coordinator.deviceName {
                            Text(device)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Text(coordinator.deviceState.label)
                            .font(.caption2)
                            .foregroundStyle(coordinator.deviceState == .present
                                             ? Color.secondary : Color.orange)
                    }
                }
                Spacer()
                Button(coordinator.state.isRunning ? String(localized: "Stop") : String(localized: "Start")) {
                    coordinator.toggle()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(!permissions.allGranted)
            }

            if coordinator.state.isRunning {
                Text(String(localized: "Intercepted events: \(coordinator.suppressedCount)"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                if let action = coordinator.lastAction {
                    Text(action)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            if let warning = coordinator.wheelWarning {
                Text(warning)
                    .font(.caption2)
                    .foregroundStyle(Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            launchRow
        }
    }

    private var launchRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(String(localized: "Launch at Login"), isOn: Binding(
                get: { launchAtLogin.isEnabled },
                set: { launchAtLogin.setEnabled($0) }
            ))
            .toggleStyle(.switch)
            .controlSize(.mini)
            .font(.caption2)

            if let explanation = launchAtLogin.statusExplanation {
                Text(explanation)
                    .font(.caption2)
                    .foregroundStyle(Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let warning = launchAtLogin.pathWarning {
                Text(warning)
                    .font(.caption2)
                    .foregroundStyle(Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let error = launchAtLogin.lastError {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var permissionRows: some View {
        VStack(alignment: .leading, spacing: 10) {
            PermissionRow(
                title: "Accessibility",
                subtitle: String(localized: "Posting synthesized events"),
                state: permissions.accessibility,
                request: permissions.requestAccessibility,
                openSettings: { permissions.openSettings(for: .accessibility) }
            )
            PermissionRow(
                title: "Input Monitoring",
                subtitle: String(localized: "Reading raw HID reports"),
                state: permissions.inputMonitoring,
                request: permissions.requestInputMonitoring,
                openSettings: { permissions.openSettings(for: .inputMonitoring) }
            )
        }
    }

    private var signatureRow: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(String(localized: "Signature"))
                    .font(.caption.weight(.semibold))
                Spacer()
                Text(buildStamp)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(signature.identifier)
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(.secondary)
            Text(signature.authority)
                .font(.caption2)
                .foregroundStyle(signature.isAdHoc ? Color.orange : Color.secondary)
            if signature.isAdHoc {
                Text(String(localized: "The ad-hoc signature changes with every build, so permissions keep resetting. See “Signing” in the README."))
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var footer: some View {
        HStack {
            Button(String(localized: "Quit")) { NSApplication.shared.terminate(nil) }
                .buttonStyle(.bordered)
                .controlSize(.small)
            Spacer()
        }
    }
}

private struct PermissionRow: View {
    let title: String
    let subtitle: String
    let state: PermissionState
    let request: () -> Void
    let openSettings: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: state.isGranted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(state.isGranted ? Color.green : Color.orange)
                .font(.body)

            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.callout.weight(.medium))
                Text(subtitle).font(.caption2).foregroundStyle(.secondary)
                Text(state.label).font(.caption2).foregroundStyle(.secondary)
                if state == .denied {
                    Text(String(localized: "If the box is checked, it belongs to an old signature. Remove the entry with the minus button and add it again."))
                        .font(.caption2)
                        .foregroundStyle(Color.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer()

            if !state.isGranted {
                Button(state == .denied ? String(localized: "Open System Settings") : String(localized: "Request")) {
                    if state == .denied { openSettings() } else { request() }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
    }
}
