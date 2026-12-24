import Foundation
import Testing
import UfuqModels

@Test func coordinatorDescriptionsAreOptionalForExistingAccounts() throws {
    let legacy = Data(#"{"id":"c","email":"c@example.test","displayName":"Coordinator","roles":["coordinator"],"status":"active","createdAt":0,"updatedAt":0}"#.utf8)
    let decoded = try JSONDecoder().decode(UserAccount.self, from: legacy)
    #expect(decoded.introduction == nil)
    var updated = decoded
    updated.introduction = "Supporting students through their CLP."
    let restored = try JSONDecoder().decode(UserAccount.self, from: JSONEncoder().encode(updated))
    #expect(restored.introduction == updated.introduction)
    #expect(restored.roles == decoded.roles)
}
