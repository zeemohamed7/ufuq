import Foundation
import Observation
import UfuqModels

/// Works out how well each applicant's profile and CV text cover a listing, on this device.
/// The on-device model only reads the listing (once per listing version). Applicant CVs are
/// read with PDFKit and matched with plain text matching, so nothing about a CV leaves the device.
@MainActor
@Observable
final class ApplicantRankingViewModel {
    enum Status: Equatable {
        case idle
        case analysing(done: Int, total: Int)
        case done
        case modelUnavailable
    }

    private(set) var status: Status = .idle
    private(set) var assessments: [String: CVAssessment] = [:]

    // Keep extracted text scoped to this publisher's inbox.
    @ObservationIgnored private var cvLines: [String: [String]] = [:]
    @ObservationIgnored private var unreadable: Set<String> = []
    @ObservationIgnored private var failedThisRun: Set<String> = []
    @ObservationIgnored private var listingSkills: [String: [String]] = [:]
    private var requestID = UUID()
    private let uid: String
    private static let concurrentDownloads = 3

    init(uid: String) { self.uid = uid }

    /// True once the CV step is finished, so the "best match" order is stable and can be shown.
    var rankingReady: Bool { status == .done || status == .modelUnavailable }

    var isAnalysing: Bool {
        if case .analysing = status { return true }
        return false
    }

    func assessment(for application: Application) -> CVAssessment {
        if let known = assessments[application.id] { return known }
        guard application.snapshot?.cv != nil else { return .notAssessed(.noCV) }
        switch status {
        case .idle, .analysing: return .notAssessed(.pending)
        case .done, .modelUnavailable: return .notAssessed(.unavailable)
        }
    }

    func score(for application: Application, listings: [Opportunity]) -> ApplicantScore {
        let listing = listings.first { $0.id == application.opportunityID }
        return ApplicantMatcher.score(
            applicantSkills: application.snapshot?.skills ?? [],
            listingClusters: listing?.skillClusters ?? [],
            cv: assessment(for: application))
    }

    func ranking(applications: [Application], listings: [Opportunity]) -> ApplicantRanking {
        ApplicantMatcher.arrange(applications.map { application in
            RankedApplicant(
                id: application.id,
                score: score(for: application, listings: listings),
                submittedAt: application.submittedAt ?? application.createdAt)
        })
    }

    // MARK: - Analysis

    func canAssess(_ application: Application) -> Bool {
        application.studentID != uid && application.consentedAt != nil &&
            application.status != .draft && application.status != .withdrawn &&
            application.snapshot != nil
    }

    func analyse(applications: [Application], listings: [Opportunity]) async {
        let request = UUID()
        requestID = request
        assessments.removeAll()
        failedThisRun.removeAll()
        let listingsByID = Dictionary(listings.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let targets = applications.filter { canAssess($0) && listingsByID[$0.opportunityID]?.canManagePosting(self.uid) == true }

        guard SkillExtractor.isAvailable else {
            for application in targets {
                assessments[application.id] = application.snapshot?.cv == nil
                    ? .notAssessed(.noCV) : .notAssessed(.unavailable)
            }
            status = .modelUnavailable
            return
        }

        // Which CVs still need to be downloaded and read?
        var jobs: [CVJob] = []
        var queued = Set<String>()
        for application in targets {
            guard let document = application.snapshot?.cv else { continue }
            let key = Self.cvKey(document)
            if cvLines[key] == nil,
               !unreadable.contains(key), queued.insert(key).inserted {
                jobs.append(CVJob(key: key, document: document))
            }
        }
        let listingsNeeded = Set(targets.map(\.opportunityID)).compactMap { listingsByID[$0] }
            .filter { listingSkills[Self.listingKey($0)] == nil }

        if jobs.isEmpty && listingsNeeded.isEmpty {
            refresh(targets, listingsByID: listingsByID, failedListings: [])
            status = .done
            return
        }

        var done = 0
        status = .analysing(done: done, total: jobs.count)
        var cancelled = true
        defer { if cancelled && request == requestID { status = .idle } }

        // 1. Skills each listing asks for: one on-device model call per listing version.
        var failedListings = Set<String>()
        for listing in listingsNeeded {
            if Task.isCancelled || requestID != request { return }
            let text = [listing.title, listing.description,
                        listing.objectives, listing.deliverables, listing.eligibility]
                .compactMap { $0 }.joined(separator: "\n")
            if let found = try? await SkillExtractor.skills(fromListing: text) {
                guard !Task.isCancelled, requestID == request else { return }
                listingSkills[Self.listingKey(listing)] = found.filter {
                    $0.split(separator: " ").count <= 3
                }
            } else {
                failedListings.insert(listing.id)
            }
        }
        guard !Task.isCancelled, requestID == request else { return }
        // 2. Applicant CVs: a few downloads at a time. Failures are not cached, so they retry next time.
        let uid = self.uid
        var next = 0
        await withTaskGroup(of: CVJobResult.self) { group in
            while next < min(Self.concurrentDownloads, jobs.count) {
                let job = jobs[next]
                next += 1
                group.addTask { await Self.load(job, uid: uid) }
            }
            for await result in group {
                guard !Task.isCancelled, requestID == request else { group.cancelAll(); return }
                switch result.outcome {
                case .lines(let lines): cvLines[result.key] = lines
                case .unreadable: unreadable.insert(result.key)
                case .failed: failedThisRun.insert(result.key)
                }
                done += 1
                status = .analysing(done: done, total: jobs.count)
                if !Task.isCancelled, next < jobs.count {
                    let job = jobs[next]
                    next += 1
                    group.addTask { await Self.load(job, uid: uid) }
                }
            }
        }
        if Task.isCancelled || requestID != request { return }
        // Publish one consistent ranking instead of moving cards as each CV arrives.
        refresh(targets, listingsByID: listingsByID, failedListings: failedListings)
        cancelled = false
        failedThisRun.removeAll()
        status = .done
    }

    /// Recomputes the CV assessment of every application whose inputs are ready.
    private func refresh(_ applications: [Application], listingsByID: [String: Opportunity], failedListings: Set<String>) {
        for application in applications {
            guard let document = application.snapshot?.cv else {
                assessments[application.id] = .notAssessed(.noCV)
                continue
            }
            let key = Self.cvKey(document)
            if unreadable.contains(key) {
                assessments[application.id] = .notAssessed(.unreadable)
                continue
            }
            if failedThisRun.contains(key) {
                assessments[application.id] = .notAssessed(.downloadFailed)
                continue
            }
            guard let lines = cvLines[key],
                  let listing = listingsByID[application.opportunityID] else { continue }
            guard let requirements = listingSkills[Self.listingKey(listing)] else {
                if failedListings.contains(listing.id) { assessments[application.id] = .notAssessed(.unavailable) }
                continue
            }
            assessments[application.id] = .assessed(
                CVEvidenceMatcher.match(requirements: requirements, cvLines: lines))
        }
    }

    // MARK: - Helpers

    private struct CVJob: Sendable {
        let key: String
        let document: UfuqModels.DocumentReference
    }

    private struct CVJobResult: Sendable {
        enum Outcome: Sendable { case lines([String]), unreadable, failed }
        let key: String
        let outcome: Outcome
    }

    private static func cvKey(_ document: UfuqModels.DocumentReference) -> String {
        "\(document.uploadedBy)-\(document.id)-\(document.uploadedAt.timeIntervalSince1970)"
    }

    private static func listingKey(_ listing: Opportunity) -> String {
        "\(listing.id)-\(listing.updatedAt.timeIntervalSince1970)"
    }

    @MainActor
    private static func download(_ document: UfuqModels.DocumentReference, uid: String) async throws -> Data {
        try await FirebaseCVService().download(document, uid: uid).data
    }

    nonisolated private static func load(_ job: CVJob, uid: String) async -> CVJobResult {
        guard let data = try? await download(job.document, uid: uid) else {
            return CVJobResult(key: job.key, outcome: .failed)
        }
        guard let text = CVTextReader.text(from: data) else {
            return CVJobResult(key: job.key, outcome: .unreadable)
        }
        return CVJobResult(key: job.key, outcome: .lines(CVTextReader.lines(of: text)))
    }
}
