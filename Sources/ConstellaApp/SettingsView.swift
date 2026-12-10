import ConstellaCore
import ServiceManagement
import SwiftUI
import UserNotifications

struct SettingsView: View {
    @ObservedObject var controller: ShareController
    @ObservedObject var notifications: ConnectionNotifications
    @StateObject private var state = SettingsState()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                sidebar
                Divider()
                if let binding = Binding($state.draft) {
                    editor(binding)
                } else {
                    ContentUnavailableView("No Share Selected", systemImage: "externaldrive",
                                           description: Text("Add an NFS share to get started."))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            Divider()
            loginControls
        }
        .frame(width: 670, height: 480)
        .onAppear { state.loginStatus = SMAppService.mainApp.status }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)) { _ in
            state.loginStatus = SMAppService.mainApp.status
        }
        .sheet(item: $state.connectionTest) { share in
            ConnectionTestSheet(share: share, controller: controller)
        }
        .alert("Constella Settings", isPresented: Binding(
            get: { state.error != nil },
            set: { if !$0 { state.error = nil } }
        )) { Button("OK", role: .cancel) { state.error = nil } } message: {
            Text(state.error ?? "")
        }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            List(selection: $state.selection) {
                ForEach(controller.settings.shares) { share in
                    Label(share.name, systemImage: "externaldrive")
                        .tag(share.id)
                }
            }
            .listStyle(.sidebar)
            .onChange(of: state.selection) { _, id in
                if let id { state.draft = controller.settings.shares.first { $0.id == id } }
            }
            HStack {
                Button {
                    state.selection = nil
                    state.draft = Share()
                } label: {
                    Image(systemName: "plus")
                }
                .help("Add share")
                .accessibilityLabel("Add share")
                Button {
                    guard let selection = state.selection else { return }
                    do {
                        try controller.remove(selection)
                        state.selection = nil
                        state.draft = nil
                    } catch {
                        state.error = error.localizedDescription
                    }
                } label: {
                    Image(systemName: "minus")
                }
                .help("Remove selected share")
                .accessibilityLabel("Remove selected share")
                .disabled(state.selection == nil)
                Spacer()
            }
            .buttonStyle(.borderless)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .frame(width: 190)
    }

    private func editor(_ share: Binding<Share>) -> some View {
        Form {
            Section("Share") {
                TextField("Name", text: share.name, prompt: Text("Media"))
                TextField("Server", text: share.host, prompt: Text("nas.example.net"))
                TextField("Backup server", text: share.backupHost, prompt: Text("Optional"))
                TextField("Export path", text: share.exportPath, prompt: Text("/exports/media"))
            }
            Section("Connection") {
                Picker("Protocol", selection: share.version) {
                    ForEach(NFSVersion.allCases, id: \.self) { version in Text(version.title).tag(version) }
                }
                if share.version.wrappedValue == .v3 {
                    Toggle(isOn: Binding(
                        get: { share.wrappedValue.usesLocalLocks },
                        set: { share.wrappedValue.localLocks = $0 ? true : nil }
                    )) {
                        VStack(alignment: .leading) {
                            Text("Local file locking")
                            Text("File locks apply only on this Mac.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityLabel("Local file locking")
                    .accessibilityHint("File locks apply only on this Mac.")
                }
                Toggle(isOn: Binding(
                    get: { share.wrappedValue.usesNameNormalization },
                    set: { share.wrappedValue.normalizeNames = $0 ? true : nil }
                )) {
                    VStack(alignment: .leading) {
                        Text("Normalize file names (NFC)")
                        Text("Normalizes file and folder names sent to the NFS server.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityLabel("Normalize file names (NFC)")
                .accessibilityHint("Normalizes file and folder names sent to the NFS server.")
                Toggle("Read-only", isOn: share.readOnly)
                Toggle("Connect automatically", isOn: share.autoConnect)
            }
            if let error = controller.storageError {
                Text(error).foregroundStyle(.red)
            }
            if let error = controller.lastError(for: share.wrappedValue.id) {
                Text(error).foregroundStyle(.red)
            } else if case .unreachable? = controller.statuses[share.wrappedValue.id] {
                Label("Server not responding", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
            }
            HStack {
                Button("Test Connection") { state.connectionTest = share.wrappedValue }
                Spacer()
                if state.savedShare == share.wrappedValue {
                    Label {
                        Text("Share saved")
                    } icon: {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                }
                Button("Save Share") {
                    let proposed = share.wrappedValue
                    state.savedShare = nil
                    do {
                        try controller.save(proposed)
                        state.selection = proposed.id
                        let saved = controller.settings.shares.first { $0.id == proposed.id }
                        state.draft = saved
                        state.savedShare = saved
                    } catch {
                        state.error = error.localizedDescription
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .formStyle(.grouped)
    }

    private var loginControls: some View {
        HStack {
            Toggle("Launch at login", isOn: Binding(
                get: { state.loginStatus == .enabled || state.loginStatus == .requiresApproval },
                set: { setLaunchAtLogin($0) }
            ))
            if state.loginStatus == .requiresApproval {
                Button("Open Login Items Settings") { SMAppService.openSystemSettingsLoginItems() }
            }
            Spacer()
            Link(destination: URL(string: "https://github.com/goktugorgn/Constella")!) {
                HStack(spacing: 5) {
                    if let icon = Self.githubIcon {
                        Image(nsImage: icon)
                            .renderingMode(.template)
                            .resizable()
                            .frame(width: 14, height: 14)
                            .accessibilityHidden(true)
                    }
                    Text("goktugorgn/Constella")
                }
                .foregroundStyle(.blue)
            }
            .fixedSize()
            .help("Open the Constella repository on GitHub")
            if notifications.isAvailable { notificationControls }
        }
        .padding(12)
    }

    private static let githubIcon: NSImage? = {
        let packagedResources = Bundle.main.url(forResource: "Constella_ConstellaApp", withExtension: "bundle")
            .flatMap { Bundle(url: $0) }
        let resources = packagedResources ?? .module
        guard let url = resources.url(forResource: "mark-github-16", withExtension: "svg",
                                      subdirectory: "Resources") else { return nil }
        return NSImage(contentsOf: url)
    }()

    @ViewBuilder
    private var notificationControls: some View {
        switch notifications.authorizationStatus {
        case .authorized, .provisional:
            Label("Connection Notifications On", systemImage: "bell")
                .foregroundStyle(.secondary)
        case .denied:
            Text("Notifications Off in System Settings")
                .foregroundStyle(.secondary)
        case .notDetermined:
            Button("Enable Connection Notifications") {
                Task {
                    do {
                        try await notifications.requestAuthorization()
                    } catch let error as UNError where error.code == .notificationsNotAllowed {
                        await notifications.refreshAuthorization()
                        state.error = "Open Constella from the Applications folder and try again. If Constella appears in System Settings → Notifications, check that notifications are allowed."
                    } catch {
                        state.error = "Could not enable notifications. \(error.localizedDescription)"
                    }
                }
            }
            .disabled(notifications.isRequesting)
        default:
            EmptyView()
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            state.error = "Could not change Launch at Login. \(error.localizedDescription)"
        }
        state.loginStatus = SMAppService.mainApp.status
    }
}

@MainActor
private final class SettingsState: ObservableObject {
    @Published var selection: UUID?
    @Published var draft: Share?
    @Published var connectionTest: Share?
    @Published var savedShare: Share?
    @Published var error: String?
    @Published var loginStatus = SMAppService.mainApp.status
}

private struct ConnectionTestSheet: View {
    let share: Share
    let controller: ShareController
    @Environment(\.dismiss) private var dismiss
    @StateObject private var state = ConnectionTestState()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let result = state.result {
                switch result {
                case .success(let test):
                    status(error: test.error)
                    details(test)
                case .failure(let error):
                    status(error: error.localizedDescription)
                }
                HStack {
                    Spacer()
                    Button("Done") { dismiss() }
                        .keyboardShortcut(.defaultAction)
                }
            } else {
                HStack(spacing: 12) {
                    ProgressView().controlSize(.small)
                    Text("Testing NFS Connection…").font(.headline)
                }
            }
        }
        .padding(20)
        .frame(width: 420, alignment: .leading)
        .interactiveDismissDisabled(state.result == nil)
        .task {
            guard state.result == nil else { return }
            do {
                state.result = .success(try await controller.testConnection(share))
            } catch {
                state.result = .failure(error)
            }
        }
    }

    private func status(error: String?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(error == nil ? "Connection Successful" : "Connection Failed",
                  systemImage: error == nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(error == nil ? Color.green : Color.red)
                .accessibilityAddTraits(.isHeader)
            if let error {
                Text(error)
                    .textSelection(.enabled)
            }
        }
    }

    private func details(_ test: ShareConnectionTestResult) -> some View {
        let role = test.addressRole == .primary ? "Primary" : "Backup"
        return Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 7) {
            detail("Server", "\(test.endpoint.host) (\(role))")
            detail("Export path", test.endpoint.path)
            detail("Requested protocol", share.version.title)
            if test.error == nil || test.mountInfo != nil {
                detail("NFS version", test.mountInfo?.version ?? "Unavailable")
                if let transport = test.mountInfo?.transport { detail("Transport", transport) }
                detail("Test access", "Read-only")
            }
        }
    }

    private func detail(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary)
            Text(value).textSelection(.enabled)
        }
    }
}

@MainActor
private final class ConnectionTestState: ObservableObject {
    @Published var result: Result<ShareConnectionTestResult, Error>?
}
