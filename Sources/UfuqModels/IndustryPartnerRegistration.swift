import Foundation

public enum PartnerRegistrationStatus: String, Codable, Sendable {
    case pending, approved, rejected
}

public struct PartnerRegistrationDraft: Sendable, Equatable {
    public var contactName = ""
    public var email = ""
    public var organizationName = ""
    public var jobTitle = ""
    public var phone = ""
    public var website = ""
    public var organizationDescription = ""
    public init() {}

    public init(registration: IndustryPartnerRegistration) {
        contactName = registration.contactName
        email = registration.email
        organizationName = registration.organizationName
        jobTitle = registration.jobTitle
        phone = registration.phone
        website = registration.website
        organizationDescription = registration.organizationDescription
    }

    public var validationMessage: String? {
        let required = [(contactName, 120, "Enter your name."), (email, 254, "Enter your work email."),
                        (organizationName, 200, "Enter your organisation name."),
                        (jobTitle, 120, "Enter your job title."),
                        (organizationDescription, 2000, "Describe your organisation.")]
        for (text, limit, message) in required {
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return message }
            if text.count > limit { return "Keep each field within its character limit (name/job title 120, organisation 200, description 2,000)." }
        }
        guard EmailRecipient.isValidAccountAddress(email) else { return "Enter a valid work email address." }
        if phone.count > 40 { return "Keep the phone number within 40 characters." }
        let address = website.trimmingCharacters(in: .whitespacesAndNewlines)
        if !address.isEmpty {
            guard address.count <= 500, let url = URL(string: address), url.scheme == "https",
                  let host = url.host, !host.isEmpty, url.user == nil, url.password == nil else {
                return "Use a valid HTTPS website address."
            }
        }
        return nil
    }
}

/// A registration request does not grant a role or create an active Ufuq account.
public struct IndustryPartnerRegistration: Codable, Identifiable, Sendable {
    public var id: String
    public var contactName: String
    public var email: String
    public var organizationName: String
    public var jobTitle: String
    public var phone: String
    public var website: String
    public var organizationDescription: String
    public var status: PartnerRegistrationStatus
    public var createdAt: Date
    public var updatedAt: Date
    public var emailVerifiedAt: Date?
    public var isReadyForReview: Bool { status == .pending && emailVerifiedAt != nil }
    public var reviewedBy: String?
    public var reviewedAt: Date?
    public var rejectionReason: String?
}
