import ConstellaCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject var controller: ShareController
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
                }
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
                set: setLaunchAtLogin
            ))
            if state.loginStatus == .requiresApproval {
                Button("Open Login Items Settings") { SMAppService.openSystemSettingsLoginItems() }
            }
            Spacer()
        }
        .padding(12)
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
    @Published var savedShare: Share?
    @Published var error: String?
    @Published var loginStatus = SMAppService.mainApp.status
}
