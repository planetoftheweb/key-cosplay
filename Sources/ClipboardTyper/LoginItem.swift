import ServiceManagement
import CoreServices

// Some locally signed apps return .notFound for the main service. Only in
// that case use the user’s Open at Login list. Never override an approval state.
private struct SessionLoginList {
    let list: LSSharedFileList
    let item: LSSharedFileListItem?

    init?() {
        guard let list = LSSharedFileListCreate(nil, kLSSharedFileListSessionLoginItems.takeUnretainedValue(), nil)?.takeRetainedValue(),
              let items = LSSharedFileListCopySnapshot(list, nil)?.takeRetainedValue() as? [LSSharedFileListItem] else { return nil }
        self.list = list
        let flags = UInt32(kLSSharedFileListNoUserInteraction | kLSSharedFileListDoNotMountVolumes)
        let path = Bundle.main.bundleURL.standardizedFileURL.path
        item = items.first {
            guard let url = LSSharedFileListItemCopyResolvedURL($0, flags, nil)?.takeRetainedValue() as URL? else { return false }
            return url.standardizedFileURL.path == path
        }
    }

    static func status() -> SMAppService.Status {
        let status = SMAppService.mainApp.status
        guard status == .notFound, let session = SessionLoginList() else { return status }
        return session.item == nil ? .notRegistered : .enabled
    }

    static func set(_ enable: Bool) throws {
        let service = SMAppService.mainApp
        if service.status != .notFound {
            if enable { try service.register() } else { try service.unregister() }
            return
        }
        guard let session = SessionLoginList() else { throw CocoaError(.fileReadNoPermission) }
        if enable {
            guard session.item == nil else { return }
            guard KCAppendLoginItem(session.list, Bundle.main.bundleURL as CFURL) else {
                throw CocoaError(.fileWriteNoPermission)
            }
        } else if let item = session.item {
            let result = LSSharedFileListItemRemove(session.list, item)
            guard result == noErr else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(result)) }
        }
    }
}


/// Keep macOS as the source of truth, including changes made in System Settings.
struct LoginItem {
    var read: () -> SMAppService.Status = { SessionLoginList.status() }
    var register: () throws -> Void = { try SessionLoginList.set(true) }
    var unregister: () throws -> Void = { try SessionLoginList.set(false) }
    private(set) var status: SMAppService.Status = .notRegistered
    private(set) var error: String?

    var enabled: Bool { status == .enabled }
    var needsSettings: Bool { status == .requiresApproval || status == .notFound || error != nil }

    mutating func refresh() {
        let current = read()
        if status != current { error = nil }
        status = current
    }

    mutating func setEnabled(_ enable: Bool) {
        refresh()
        error = nil
        guard enable != enabled, status == .enabled || status == .notRegistered else { return }
        do {
            if enable { try register() } else { try unregister() }
            refresh()
            if enabled != enable && !needsSettings { error = "macOS did not apply the change." }
        } catch {
            refresh()
            if enabled != enable { self.error = error.localizedDescription }
        }
    }
}
