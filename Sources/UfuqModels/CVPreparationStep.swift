public enum CVPreparationStep: String, CaseIterable, Sendable {
    case length, contactDetails, relevantExperience, proofreading, privacy

    public var title: String {
        switch self {
        case .length: "Keep it to one or two pages"
        case .contactDetails: "Put your name and contact email at the top"
        case .relevantExperience: "List projects and skills that match the opportunities you want"
        case .proofreading: "Check spelling and dates"
        case .privacy: "Leave out private details such as your home address or ID numbers"
        }
    }

    public static func isComplete(_ checked: Set<CVPreparationStep>, hasCV: Bool) -> Bool {
        hasCV && checked == Set(allCases)
    }
}
