import Foundation

/// User-facing validation mirrored by the authoritative Firestore submission rules.
public enum ApplicationSubmissionValidation {
    public static func message(motivation: String, experience: String, consent: Bool,
                               eligibility: Bool, hasCV: Bool, status: OpportunityStatus,
                               deadline: Date?, now: Date = Date()) -> String? {
        let text = motivation.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return "Tell the opportunity team why you would like to apply." }
        if text.split(whereSeparator: { $0.isWhitespace }).count > 250 || text.count > 10_000 {
            return "Keep your motivation within 250 words and 10,000 characters."
        }
        if experience.count > 10_000 { return "Keep relevant experience within 10,000 characters." }
        if !hasCV { return "Upload and save your CV before submitting." }
        if !eligibility { return "Confirm the eligibility requirements before submitting." }
        if !consent { return "Agree to share your profile and CV with the opportunity team." }
        if status != .published || deadline.map({ $0 <= now }) == true {
            return "This opportunity is no longer accepting applications."
        }
        return nil
    }
}
