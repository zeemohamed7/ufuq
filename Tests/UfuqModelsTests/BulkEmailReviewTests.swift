import XCTest
@testable import UfuqModels

final class BulkEmailReviewTests: XCTestCase {
    func testSplitsSupportedSeparatorsAndNormalizesAddresses() {
        let review = BulkEmailReview(text: "  Alice@Uni.edu \r\nbob@uni.edu, Carol@Uni.edu; ")

        XCTAssertEqual(review.detectedCount, 3)
        XCTAssertEqual(review.emails, ["alice@uni.edu", "bob@uni.edu", "carol@uni.edu"])
        XCTAssertTrue(review.invalidEmails.isEmpty)
        XCTAssertTrue(review.duplicateEmails.isEmpty)
    }

    func testSeparatesInvalidAndDuplicateAddressesFromProvisionableEmails() {
        let review = BulkEmailReview(
            text: "Alice@uni.edu; alice@UNI.edu, not-an-email, @example.com; Carol@uni.edu"
        )

        XCTAssertEqual(review.detectedCount, 5)
        XCTAssertEqual(review.emails, ["alice@uni.edu", "carol@uni.edu"])
        XCTAssertEqual(review.duplicateEmails, ["alice@uni.edu"])
        XCTAssertEqual(review.invalidEmails, ["not-an-email", "@example.com"])
    }

    func testIgnoresEmptySeparatorRuns() {
        let review = BulkEmailReview(text: "\n, ;\r\n")

        XCTAssertEqual(review.detectedCount, 0)
        XCTAssertTrue(review.emails.isEmpty)
        XCTAssertTrue(review.invalidEmails.isEmpty)
        XCTAssertTrue(review.duplicateEmails.isEmpty)
    }
}
