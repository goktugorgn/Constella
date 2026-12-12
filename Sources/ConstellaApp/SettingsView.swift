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
                                           description: Text("Add an NFS or SMB share to get started."))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .disabled(state.isBrowsingSMB)
            Divider()
            loginControls
        }
        .frame(width: 710, height: 490)
        .onAppear { state.loginStatus = SMAppService.mainApp.status }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)) { _ in
            state.loginStatus = SMAppService.mainApp.status
        }
        .sheet(item: $state.connectionTest) { request in
            ConnectionTestSheet(request: request, controller: controller)
        }
        .confirmationDialog("Use a Mounted Share", isPresented: $state.chooseBrowsedShare, titleVisibility: .visible) {
            ForEach(state.browsedShares, id: \.self) { endpoint in
                Button(endpoint.path) { useBrowsedShare(endpoint) }
            }
        } message: {
            Text("Choose which share to put in this form. Volumes selected in the macOS window stay mounted.")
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
                ForEach(ShareProtocol.allCases, id: \.self) { fileProtocol in
                    let shares = controller.settings.shares(for: fileProtocol)
                    if !shares.isEmpty {
                        Section(fileProtocol.title) {
                            ForEach(shares) { share in
                                HStack(spacing: 8) {
                                    Label(share.name, systemImage: "externaldrive")
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    Text(controller.protocolLabel(for: share))
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .fixedSize()
                                }
                                .accessibilityElement(children: .combine)
                                .tag(share.id)
                            }
                        }
                    }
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
        .frame(width: 226)
    }

    private func editor(_ share: Binding<Share>) -> some View {
        let draft = share.wrappedValue
        let fileProtocol = draft.connectionProtocol
        let isSavedSMBShare = controller.settings.shares.contains {
            $0.id == draft.id && $0.connectionProtocol == .smb
        }
        return Form {
            Section("Share") {
                TextField("Name", text: share.name, prompt: Text("Media"))
                Picker("Protocol", selection: Binding(
                    get: { share.wrappedValue.connectionProtocol },
                    set: { share.wrappedValue.fileProtocol = $0 }
                )) {
                    ForEach(ShareProtocol.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                TextField("Server", text: share.host, prompt: Text("nas.example.net"))
                TextField("Backup server", text: share.backupHost, prompt: Text("Optional"))
                if fileProtocol == .nfs {
                    TextField("Export path", text: share.exportPath, prompt: Text("/exports/media"))
                } else {
                    LabeledContent("Share name") {
                        HStack(spacing: 8) {
                            TextField("Share name", text: share.exportPath, prompt: Text("Media"))
                                .labelsHidden()
                                .multilineTextAlignment(.trailing)
                            Button("Browse & Mount…") { browseSMBShares(share.wrappedValue) }
                                .fixedSize(horizontal: true, vertical: false)
                                .disabled(share.host.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                .help("Choose and mount an SMB share using the macOS volume picker.")
                        }
                    }
                    TextField("Preferred account", text: Binding(
                        get: { share.wrappedValue.smbUser ?? "" },
                        set: { share.wrappedValue.smbUser = $0 }
                    ), prompt: Text("Automatic"))
                    .help("Leave blank to let macOS choose a saved account, or enter the account to prefer.")
                    LabeledContent("Authentication") {
                        HStack(spacing: 8) {
                            Label("macOS Keychain", systemImage: "key")
                                .foregroundStyle(.secondary)
                            Button(isSavedSMBShare ? "Sign In Again…" : "Sign In…") {
                                state.connectionTest = ConnectionTestRequest(share: share.wrappedValue,
                                                                             forceSMBSignIn: true)
                            }
                            .fixedSize(horizontal: true, vertical: false)
                            .disabled(share.host.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                                      share.exportPath.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .help("Open the macOS sign-in window. You can save the password in Keychain there.")
                        }
                    }
                    if state.isBrowsingSMB {
                        ProgressView("Waiting for the macOS volume picker…")
                            .controlSize(.small)
                    }
                }
            }
            Section("Connection") {
                if fileProtocol == .nfs { nfsOptions(share) }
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
                Button("Test Connection") { state.connectionTest = ConnectionTestRequest(share: share.wrappedValue) }
                Spacer()
                if state.savedShare == share.wrappedValue {
                    Label {
                        Text("Share saved")
                    } icon: {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                } else if state.mountedDraft == share.wrappedValue {
                    Label("Share mounted", systemImage: "checkmark.circle")
                        .foregroundStyle(.secondary)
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

    private func browseSMBShares(_ draft: Share) {
        state.isBrowsingSMB = true
        Task {
            defer { state.isBrowsingSMB = false }
            do {
                let endpoints = try await controller.browseSMBShares(draft)
                guard state.draft?.id == draft.id else { return }
                if endpoints.count == 1, let endpoint = endpoints.first {
                    useBrowsedShare(endpoint)
                } else if !endpoints.isEmpty {
                    state.browsedShares = endpoints
                    state.chooseBrowsedShare = true
                }
            } catch {
                state.error = error.localizedDescription
            }
        }
    }

    private func useBrowsedShare(_ endpoint: Endpoint) {
        guard var draft = state.draft else { return }
        draft.host = endpoint.host
        draft.exportPath = endpoint.path
        if draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { draft.name = endpoint.path }
        state.draft = draft
        state.savedShare = nil
        state.mountedDraft = draft
    }

    @ViewBuilder
    private func nfsOptions(_ share: Binding<Share>) -> some View {
        Picker("NFS version", selection: share.version) {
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
        let url = Bundle.main.url(forResource: "mark-github-16", withExtension: "svg", subdirectory: "GitHub") ??
            Bundle.module.url(forResource: "mark-github-16", withExtension: "svg", subdirectory: "Resources")
        guard let url else { return nil }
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
    @Published var connectionTest: ConnectionTestRequest?
    @Published var savedShare: Share?
    @Published var mountedDraft: Share?
    @Published var error: String?
    @Published var loginStatus = SMAppService.mainApp.status
    @Published var isBrowsingSMB = false
    @Published var chooseBrowsedShare = false
    var browsedShares: [Endpoint] = []
}

private struct ConnectionTestRequest: Identifiable {
    let share: Share
    var forceSMBSignIn = false
    var id: UUID { share.id }
}

private struct ConnectionTestSheet: View {
    let request: ConnectionTestRequest
    let controller: ShareController
    @Environment(\.dismiss) private var dismiss
    @StateObject private var state = ConnectionTestState()
    private var share: Share { request.share }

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
                    VStack(alignment: .leading, spacing: 4) {
                        if request.forceSMBSignIn {
                            Text("Waiting for macOS Sign-In…").font(.headline)
                            Text("To reuse the account later, choose to save the password in Keychain in the macOS dialog.")
                                .foregroundStyle(.secondary)
                        } else {
                            Text("Testing \(share.connectionProtocol.title) Connection…").font(.headline)
                        }
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 420, alignment: .leading)
        .interactiveDismissDisabled(state.result == nil)
        .task {
            guard state.result == nil else { return }
            do {
                state.result = .success(try await controller.testConnection(share, forceSMBSignIn: request.forceSMBSignIn))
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
            detail(share.connectionProtocol == .nfs ? "Export path" : "Share name", test.endpoint.path)
            detail("Requested protocol", share.protocolLabel)
            if test.error == nil || test.mountInfo != nil {
                detail("\(share.connectionProtocol.title) version", test.mountInfo?.version ?? "Unavailable")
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
