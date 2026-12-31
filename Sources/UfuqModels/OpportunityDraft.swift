import Foundation

/// Editable listing fields only. Ownership/status/timestamps are never supplied by the form.
public struct OpportunityDraft: Sendable, Equatable {
    public var title = ""
    public var organizationName = ""
    public var description = ""
    public var objectives = ""
    public var deliverables = ""
    public var location = ""
    public var arrangement: WorkingArrangement = .onsite
    public var startDate: Date?
    public var endDate: Date?
    public var applicationDeadline: Date?
    public var capacityText = ""
    public var eligibility = ""
    public var cvRequired = true
    public var coverImage: CloudinaryImage?
    public var skillClusters: [SkillCluster] = []

    public init(opportunity: Opportunity? = nil) {
        guard let opportunity else { return }
        title = opportunity.title
        organizationName = opportunity.organizationName
        description = opportunity.description
        objectives = opportunity.objectives ?? ""
        deliverables = opportunity.deliverables ?? ""
        location = opportunity.location
        arrangement = opportunity.arrangement
        startDate = opportunity.startDate
        endDate = opportunity.endDate
        applicationDeadline = opportunity.applicationDeadline
        capacityText = opportunity.capacity.map(String.init) ?? ""
        eligibility = opportunity.eligibility
        cvRequired = opportunity.cvRequired
        skillClusters = opportunity.skillClusters
        coverImage = opportunity.coverImage
    }

    /// A new listing needs an actual entry or selection before its first autosave.
    public func hasInput(comparedTo defaults: OpportunityDraft) -> Bool {
        var input = self
        for field in [\Self.title, \.organizationName, \.description, \.objectives,
                      \.deliverables, \.location, \.eligibility, \.capacityText] {
            let value = input[keyPath: field].trimmingCharacters(in: .whitespacesAndNewlines)
            input[keyPath: field] = value.isEmpty ? defaults[keyPath: field] : value
        }
        return input != defaults
    }

    public var endDateError: String? {
        guard let startDate, let endDate, endDate <= startDate else { return nil }
        return "End date must be after the start date."
    }

    public var deadlineError: String? {
        guard let startDate, let applicationDeadline, applicationDeadline >= startDate else { return nil }
        return "Deadline must be before the start date."
    }

    public func durationWeeks(calendar: Calendar = .current) -> Double? {
        guard let startDate, let endDate, endDate > startDate else { return nil }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: startDate),
                                           to: calendar.startOfDay(for: endDate)).day ?? 0
        return Double(days) / 7
    }

    public func sectionCompletion(now: Date = Date()) -> [Bool] {
        func valid(_ value: String, _ limit: Int) -> Bool {
            !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && value.unicodeScalars.count <= limit
        }
        return [valid(title, 200) && valid(organizationName, 200) && valid(description, 20000),
                valid(location, 500) && startDate != nil && endDate != nil && applicationDeadline != nil &&
                endDateError == nil && deadlineError == nil && (applicationDeadline.map { $0 > now } ?? false) &&
                (Int(capacityText).map { $0 > 0 } ?? false),
                valid(eligibility, 5000)]
    }

    public var validationMessage: String? {
        for (label, value, limit) in [("Title", title, 200), ("Organization", organizationName, 200),
                                       ("Objectives", objectives, 5000), ("Deliverables", deliverables, 5000),
                                       ("Description", description, 20000), ("Location", location, 500),
                                       ("Eligibility", eligibility, 5000)] {
            if value.unicodeScalars.count > limit { return "\(label) must be at most \(limit) characters." }
        }
        let capacity = capacityText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !capacity.isEmpty, Int(capacity).map({ $0 > 0 }) != true { return "Capacity must be a positive whole number." }
        if let coverImage, !OpportunityCoverPolicy.isValid(coverImage) { return "Choose a valid opportunity cover image." }
        if skillClusters.count > 8 { return "Select at most eight skill clusters." }
        return nil
    }
}
