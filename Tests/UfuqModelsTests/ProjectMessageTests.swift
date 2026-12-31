import Foundation
import Testing
import UfuqModels

@Test func membershipActivityBreaksBubbleGroupingOnBothSides() {
    let date = Date(timeIntervalSince1970: 123456)
    let before = ProjectMessage(id: "a", senderID: "admin", text: "Hello", createdAt: date)
    var event = ProjectMessage(id: "membership_1", senderID: "admin", text: "Member added", createdAt: date)
    event.membershipEvent = .init(kind: .added, subjectID: "peer")
    let after = ProjectMessage(id: "b", senderID: "admin", text: "Welcome", createdAt: date)
    #expect(!event.continues(before))
    #expect(!after.continues(event))
    #expect(after.continues(before))
}

@Test func membershipActivityDecodesWithoutBreakingLegacyMessages() throws {
    let old = ProjectMessage(id: "old", senderID: "admin", text: "Hello", createdAt: nil)
    let decoder = JSONDecoder()
    let encoder = JSONEncoder()
    #expect(try decoder.decode(ProjectMessage.self, from: encoder.encode(old)).membershipEvent == nil)
    var event = old
    event.membershipEvent = .init(kind: .removed, subjectID: "peer")
    #expect(try decoder.decode(ProjectMessage.self, from: encoder.encode(event)).membershipEvent == event.membershipEvent)
}

@Test func projectMessageTextValidationPreservesMultilineContent() {
    #expect(ProjectMessage.validatedText("  First line\nSecond line  ") == "First line\nSecond line")
    #expect(ProjectMessage.validatedText(String(repeating: "m", count: ProjectMessage.maximumLength))?.count == 2_000)
}

@Test func projectMessageTextValidationRejectsEmptyWhitespaceAndOverlongContent() {
    #expect(ProjectMessage.validatedText("") == nil)
    #expect(ProjectMessage.validatedText(" \n\t ") == nil)
    #expect(ProjectMessage.validatedText(String(repeating: "m", count: ProjectMessage.maximumLength + 1)) == nil)
}

@Test func chatGroupsOnlyAdjacentSameDayMessagesFromTheSameSender() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    let midnight = Date(timeIntervalSince1970: 86400)
    let previous = ProjectMessage(id: "1", senderID: "a", text: "Hello", createdAt: midnight.addingTimeInterval(-2))
    var next = ProjectMessage(id: "2", senderID: "a", text: "Hi", createdAt: midnight.addingTimeInterval(-1))
    #expect(next.continues(previous, calendar: calendar))
    #expect(!next.continues(nil, calendar: calendar))
    next.senderID = "b"
    #expect(!next.continues(previous, calendar: calendar))
    next.senderID = "a"
    next.createdAt = midnight
    #expect(!next.continues(previous, calendar: calendar))
}

@Test func chatReadBoundaryExcludesOwnAndAlreadySeenMessages() {
    let date = Date(timeIntervalSince1970: 123456)
    let incoming = ProjectMessage(id: "a", senderID: "peer", text: "Hi", createdAt: date)
    #expect(incoming.isUnread(by: "me", since: nil))
    #expect(incoming.isUnread(by: "me", since: date.addingTimeInterval(-1)))
    #expect(!incoming.isUnread(by: "me", since: date))
    #expect(!incoming.isUnread(by: "peer", since: nil))
}

@Test func syncedReadPositionHandlesHistoryAndEqualTimestamps() {
    let date = Date(timeIntervalSince1970: 123456)
    let marker = MessageReadPosition(createdAt: date, messageID: "b")
    let earlier = ProjectMessage(id: "a", senderID: "peer", text: "Earlier", createdAt: date)
    let later = ProjectMessage(id: "c", senderID: "peer", text: "Later", createdAt: date)
    let own = ProjectMessage(id: "d", senderID: "me", text: "Mine", createdAt: date)
    let pending = ProjectMessage(id: "e", senderID: "peer", text: "Pending", createdAt: nil)

    #expect(earlier.isUnread(by: "me", after: nil))
    #expect(!earlier.isUnread(by: "me", after: marker))
    #expect(later.isUnread(by: "me", after: marker))
    #expect(!own.isUnread(by: "me", after: marker))
    #expect(!pending.isUnread(by: "me", after: nil))
}

@Test func readReceiptsRespectTieBreaksAndDeletionClearsUnread() {
    let time = Date(timeIntervalSince1970: 123456)
    var message = ProjectMessage(id: "b", senderID: "peer", text: "Hey", createdAt: time)
    #expect(!message.wasRead(through: .init(createdAt: time, messageID: "a")))
    #expect(message.wasRead(through: .init(createdAt: time, messageID: "b")))
    message.deletedAt = time
    #expect(!message.isUnread(by: "me", after: nil))
    #expect(!message.isUnread(by: "me", since: nil))
}

@Test func deletingAChatHidesEarlierMessagesUntilANewMessageArrives() {
    let cutoff = Date(timeIntervalSince1970: 123456)
    var message = ProjectMessage(id: "a", senderID: "peer", text: "Hello", createdAt: cutoff)
    #expect(message.isNewer(thanDeletion: nil))
    #expect(!message.isNewer(thanDeletion: cutoff))
    message.editedAt = cutoff.addingTimeInterval(60)
    #expect(!message.isNewer(thanDeletion: cutoff))
    message.createdAt = nil
    #expect(!message.isNewer(thanDeletion: cutoff))
    message.createdAt = cutoff.addingTimeInterval(1)
    #expect(message.isNewer(thanDeletion: cutoff))
}

@Test func confirmedMessageStaysReadDespiteTimestampRounding() {
    let date = Date(timeIntervalSince1970: 1_800_000_000.053)
    let receipt = MessageReadPosition(createdAt: date.addingTimeInterval(-0.0000003), messageID: "map")
    let message = ProjectMessage(id: "map", senderID: "peer", text: "Map", createdAt: date)
    let next = ProjectMessage(id: "next", senderID: "peer", text: "Next", createdAt: date)
    #expect(message.wasRead(through: receipt))
    #expect(!message.isUnread(by: "me", after: receipt))
    #expect(next.isUnread(by: "me", after: receipt))
}
