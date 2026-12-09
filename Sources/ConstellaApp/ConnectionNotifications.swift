import Combine
import ConstellaCore
import Foundation
import OSLog
import UserNotifications

@MainActor
final class ConnectionNotifications: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    @Published private(set) var authorizationStatus: UNAuthorizationStatus?
    @Published private(set) var isRequesting = false

    private let center: UNUserNotificationCenter?
    private let logger = Logger(subsystem: "org.constella.nfs", category: "Notifications")
    private var delivery: Task<Void, Never>?

    override init() {
        let isAppBundle = Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
        center = isAppBundle ? .current() : nil
        super.init()
        center?.delegate = self
    }

    var isAvailable: Bool { center != nil }

    func refreshAuthorization() async {
        guard let center else { return }
        let status = await withCheckedContinuation { continuation in
            center.getNotificationSettings { @Sendable settings in
                continuation.resume(returning: settings.authorizationStatus)
            }
        }
        if authorizationStatus != status { authorizationStatus = status }
    }

    func requestAuthorization() async throws {
        guard let center, !isRequesting else { return }
        isRequesting = true
        defer { isRequesting = false }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            center.requestAuthorization(options: [.alert]) { @Sendable _, error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            }
        }
        await refreshAuthorization()
    }

    func post(_ event: ShareConnectionEvent) {
        let previous = delivery
        delivery = Task {
            await previous?.value
            await deliver(event)
        }
    }

    private func deliver(_ event: ShareConnectionEvent) async {
        guard let center else { return }
        await refreshAuthorization()
        guard authorizationStatus == .authorized || authorizationStatus == .provisional else { return }

        let content = UNMutableNotificationContent()
        content.threadIdentifier = event.shareID.uuidString
        switch event.kind {
        case .connected:
            content.title = "Share connected"
            content.body = "\(event.shareName) is connected."
        case .unreachable:
            content.title = "Server not responding"
            content.body = "The server for \(event.shareName) is not responding. The share is still mounted."
        case .disconnected:
            content.title = "Connection lost"
            content.body = "\(event.shareName) was unexpectedly disconnected."
        case .restored:
            content.title = "Connection restored"
            content.body = "\(event.shareName) is responding again."
        case .failed(let error):
            content.title = "Couldn’t connect to \(event.shareName)"
            content.body = error
        }
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        do {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                center.add(request) { @Sendable error in
                    if let error { continuation.resume(throwing: error) } else { continuation.resume() }
                }
            }
        } catch {
            logger.error("Could not post notification: \(error.localizedDescription, privacy: .private)")
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }
}
