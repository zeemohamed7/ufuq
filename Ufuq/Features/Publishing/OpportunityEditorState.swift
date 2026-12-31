import SwiftUI
import UfuqModels

/// Only installed while a posting editor has unsaved work.
@MainActor @Observable final class OpportunityExitGuard {
    var needsWarning = false
    var saving = false
    var pending: (() -> Void)?
    var discard: (() -> Void)?
    func request(_ action: @escaping () -> Void) {
        if needsWarning || saving { pending = action } else { action() }
    }
    func leave() {
        guard !saving else { return }
        let action = pending
        discard?()
        pending = nil
        action?()
    }
}

@MainActor @Observable final class OpportunityEditorState {
    var draft: OpportunityDraft
    var baseline: OpportunityDraft
    var record: Opportunity?
    let id: String
    var saving = false
    var error: String?
    var savedAt: Date?
    private var uncertainWrite: OpportunityDraft?
    private var autosave: Task<Void, Never>?
    var dirty: Bool {
        record == nil ? draft.hasInput(comparedTo: baseline) : draft != baseline
    }
    var editable: Bool { record == nil || record?.status == .draft }

    init(original: Opportunity?) {
        record = original
        id = original?.id ?? UUID().uuidString
        var initial = OpportunityDraft(opportunity: original)
        // A new form starts at the minimum; no fabricated listing is created on open.
        if initial.capacityText.isEmpty { initial.capacityText = "1" }
        draft = initial
        baseline = initial
        savedAt = original?.updatedAt
    }

    func prefillOrganization(_ name: String) {
        // Only this field is a default. Preserve any edits made during the lookup.
        baseline.organizationName = name
        draft.organizationName = name
    }

    func schedule(uid: String, onSaved: @escaping () -> Void) {
        autosave?.cancel()
        guard dirty, editable else { return }
        autosave = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(1.2)) } catch { return }
            guard let self, !Task.isCancelled, self.dirty else { return }
            if await self.save(uid: uid) { onSaved() }
            if self.dirty && self.error == nil { self.schedule(uid: uid, onSaved: onSaved) }
        }
    }

    func discard() {
        autosave?.cancel()
        draft = baseline
        error = nil
    }

    func save(uid: String) async -> Bool {
        guard !saving, editable else { return false }
        guard dirty || record == nil else { return true }
        guard draft.validationMessage == nil else { error = draft.validationMessage; return false }
        saving = true
        error = nil
        defer { saving = false }
        let service = OpportunityPostingService()
        do {
            // A write may succeed even when its response/readback is lost. Recover the
            // server version before retrying, never overwrite an unrelated edit.
            if let attempted = uncertainWrite,
               let recovered = try? await service.listing(id: id, uid: uid),
               OpportunityDraft(opportunity: recovered) == attempted {
                record = recovered
                baseline = attempted
                savedAt = recovered.updatedAt
                uncertainWrite = nil
            }
            if !dirty, record != nil { return true }
            let snapshot = draft
            uncertainWrite = snapshot
            let result = try await service.save(snapshot, original: record, uid: uid, newID: id)
            record = result
            baseline = snapshot
            savedAt = result.updatedAt
            uncertainWrite = nil
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }
}
