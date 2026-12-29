import Foundation
import Testing
@testable import AgentCore

struct KeychainTests {
    /// Usa um item só deste teste e o apaga no fim.
    @Test func savesUpdatesAndDeletes() throws {
        let store = KeychainStore(service: "app.remotemac.tests.\(UUID().uuidString)")
        defer { store.delete() }
        #expect(try store.load() == nil)
        try store.save(Data("um".utf8))
        try store.save(Data("dois".utf8))
        #expect(try store.load() == Data("dois".utf8))
        store.delete()
        #expect(try store.load() == nil)
    }
}
