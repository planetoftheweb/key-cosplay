import ServiceManagement

struct LoginItemTests {
    func registration() {
        var state = SMAppService.Status.notRegistered
        var writes = [Bool]()
        var item = LoginItem()
        item.read = { state }
        item.register = { writes.append(true); state = .enabled }
        item.unregister = { writes.append(false); state = .notRegistered }
        item.refresh()
        expect(!item.enabled && writes.isEmpty)
        item.setEnabled(true)
        item.setEnabled(true)
        expect(item.enabled && writes == [true])
        item.setEnabled(false)
        expect(!item.enabled && writes == [true, false])
        state = .enabled
        item.refresh()
        expect(item.enabled && writes.count == 2)
    }

    func approvalAndErrors() {
        var state = SMAppService.Status.notRegistered
        var item = LoginItem()
        item.read = { state }
        item.register = { state = .requiresApproval }
        item.unregister = { throw CocoaError(.fileWriteNoPermission) }
        item.setEnabled(true)
        expect(!item.enabled && item.needsSettings)
        item.register = { expect(false) }
        item.setEnabled(true)
        state = .notFound
        item.setEnabled(true)
        expect(!item.enabled && item.needsSettings)
        state = .enabled
        item.setEnabled(false)
        expect(item.enabled && item.error != nil)
        state = .notRegistered
        item.refresh()
        expect(!item.enabled && !item.needsSettings)
        item.register = { throw CocoaError(.fileWriteNoPermission) }
        item.setEnabled(true)
        expect(!item.enabled && item.error != nil)
    }
}
