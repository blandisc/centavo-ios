import CoreData
import Foundation

/// Whether iCloud is still bringing the expenses down. A restore made before it ends replaces only
/// what already arrived: the rest comes down later, next to the restored ones, and every expense
/// shows twice (2026-12-23). Without iCloud (a free account, signed out) there is nothing to wait for.
enum CloudImport {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var observer: (any NSObjectProtocol)?
    nonisolated(unsafe) private static var syncs = false
    nonisolated(unsafe) private static var imported = false
    /// Imports started and not yet ended: a first download can come in several.
    nonisolated(unsafe) private static var running: Set<UUID> = []

    /// Before the store opens, so its first events are heard (`Store.open`).
    static func watch() {
        lock.lock()
        defer { lock.unlock() }
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: nil
        ) { note in
            let key = NSPersistentCloudKitContainer.eventNotificationUserInfoKey
            guard let event = note.userInfo?[key] as? NSPersistentCloudKitContainer.Event else { return }
            let isImport = event.type == .import
            // A signed-out phone fails the setup: nothing syncs, so there is nothing to wait for.
            guard isImport || event.succeeded else { return }
            record(event.identifier, isImport: isImport, ended: event.endDate != nil, succeeded: event.succeeded)
        }
    }

    private static func record(_ id: UUID, isImport: Bool, ended: Bool, succeeded: Bool) {
        lock.lock()
        defer { lock.unlock() }
        syncs = true
        guard isImport else { return }
        if !ended {
            running.insert(id)
        } else {
            running.remove(id)
            if succeeded { imported = true }
        }
    }

    /// iCloud syncs in this launch and has not finished bringing things down.
    static var isPending: Bool {
        lock.lock()
        defer { lock.unlock() }
        return syncs && (!imported || !running.isEmpty)
    }
}
