import SwiftUI
import UfuqModels

struct CohortsView: View {
    @State private var catalogue: AcademicAccessCatalogue?
    @State private var error: String?
    @State private var loading = true
    @State private var showingCreate = false
    @State private var selectedFilter = CohortFilter.all

    private let service = FirebaseAcademicAccessService()

    private var cohorts: [Cohort] {
        guard let catalogue else { return [] }
        return catalogue.cohorts.sorted {
            if $0.programmeID == $1.programmeID {
                return $0.academicYear == $1.academicYear
                    ? $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
                    : $0.academicYear > $1.academicYear
            }
            return programmeName($0.programmeID, in: catalogue)
                .localizedCaseInsensitiveCompare(programmeName($1.programmeID, in: catalogue)) == .orderedAscending
        }
    }

    private var visibleCohorts: [Cohort] {
        switch selectedFilter {
        case .all: cohorts
        case .active: cohorts.filter(\.isActive)
        case .inactive: cohorts.filter { !$0.isActive }
        }
    }

    var body: some View {
        WorkspacePage(title: "") {
            VStack(alignment: .leading, spacing: UfuqTheme.compactSpacing) {
                Text("Cohorts")
                    .font(.largeTitle.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                Text("Create and manage your academic cohorts")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if loading {
                ProgressView("Loading cohorts…")
            } else if let error {
                ContentUnavailableView("Unable to Load Cohorts",
                                       systemImage: "exclamationmark.triangle",
                                       description: Text(error))
                Button("Try Again") { Task { await load() } }
                    .buttonStyle(WorkspaceActionStyle())
            } else if let catalogue {
                Button {
                    showingCreate = true
                } label: {
                    Label("Create Cohort", systemImage: "plus")
                }
                .buttonStyle(WorkspaceActionStyle(primary: true, pill: true))
                .disabled(catalogue.programmes.filter(\.isActive).isEmpty)

                Picker("Cohort Status", selection: $selectedFilter) {
                    Text("All (\(cohorts.count))").tag(CohortFilter.all)
                    Text("Active (\(cohorts.filter(\.isActive).count))").tag(CohortFilter.active)
                    Text("Inactive (\(cohorts.filter { !$0.isActive }.count))").tag(CohortFilter.inactive)
                }
                .pickerStyle(.segmented)
                .accessibilityLabel("Filter cohorts by status")

                if visibleCohorts.isEmpty {
                    ContentUnavailableView(
                        emptyTitle,
                        systemImage: "person.3",
                        description: Text(emptyDescription)
                    )
                } else {
                    cohortList(catalogue)
                }
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $showingCreate) {
            if let catalogue {
                NavigationStack {
                    CohortEditorView(
                        programmes: catalogue.programmes.filter(\.isActive),
                        cohort: nil,
                        onSaved: {
                            await load()
                            showingCreate = false
                        }
                    )
                }
            }
        }
    }

    private var emptyTitle: String {
        cohorts.isEmpty ? "No Cohorts Yet" : "No \(selectedFilter.title) Cohorts"
    }

    private var emptyDescription: String {
        cohorts.isEmpty
            ? "Create a cohort for a programme you are authorized to manage."
            : "There are no cohorts in this status."
    }

    private func cohortList(_ catalogue: AcademicAccessCatalogue) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(visibleCohorts.enumerated()), id: \.element.id) { index, cohort in
                NavigationLink {
                    CohortDetailView(
                        cohort: cohort,
                        programmeName: programmeName(cohort.programmeID, in: catalogue),
                        programmes: catalogue.programmes.filter(\.isActive),
                        onChanged: { await load() }
                    )
                } label: {
                    CohortManagementRow(
                        cohort: cohort,
                        programmeName: programmeName(cohort.programmeID, in: catalogue)
                    )
                }
                .buttonStyle(.plain)

                if index < visibleCohorts.count - 1 {
                    Divider().overlay(UfuqTheme.border)
                        .padding(.leading, 48)
                }
            }
        }
        .padding(.horizontal, UfuqTheme.contentSpacing)
        .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: UfuqTheme.radius))
        .overlay {
            RoundedRectangle(cornerRadius: UfuqTheme.radius)
                .strokeBorder(UfuqTheme.border, lineWidth: 1)
        }
    }

    private func programmeName(_ id: String, in catalogue: AcademicAccessCatalogue) -> String {
        catalogue.programmes.first { $0.id == id }?.name ?? id
    }

    @MainActor
    private func load() async {
        loading = true
        error = nil
        do {
            catalogue = try await service.catalogue(includeInactiveCohorts: true)
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }
}

private enum CohortFilter: String, CaseIterable, Identifiable {
    case all
    case active
    case inactive

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

private struct CohortManagementRow: View {
    let cohort: Cohort
    let programmeName: String

    var body: some View {
        HStack(spacing: UfuqTheme.contentSpacing) {
            Image(systemName: "person.3")
                .font(.headline)
                .foregroundStyle(UfuqTheme.action)
                .frame(width: 38, height: 38)
                .background(UfuqTheme.action.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 5) {
                Text(cohort.name)
                    .font(.headline)
                    .foregroundStyle(UfuqTheme.ink)
                Text("\(programmeName) · \(cohort.academicYear)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    Circle()
                        .fill(cohort.isActive ? Color.green : Color.secondary)
                        .frame(width: 7, height: 7)
                        .accessibilityHidden(true)
                    Text(cohort.isActive ? "Active" : "Inactive")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(cohort.isActive ? Color.green : Color.secondary)
                }
            }

            Spacer(minLength: UfuqTheme.compactSpacing)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .padding(.vertical, UfuqTheme.contentSpacing)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct CohortDetailView: View {
    @State private var cohort: Cohort
    let programmeName: String
    let programmes: [Programme]
    let onChanged: () async -> Void

    @State private var showingEditor = false
    @State private var showingStatusConfirmation = false
    @State private var error: String?
    @State private var savingStatus = false

    init(cohort: Cohort, programmeName: String, programmes: [Programme],
         onChanged: @escaping () async -> Void) {
        _cohort = State(initialValue: cohort)
        self.programmeName = programmeName
        self.programmes = programmes
        self.onChanged = onChanged
    }

    var body: some View {
        WorkspacePage(title: "Cohort Details") {
            WorkspaceSection(title: cohort.name) {
                UfuqCard {
                    detail("Programme", value: programmeName)
                    detail("Academic Year", value: cohort.academicYear)
                    detail("Status", value: cohort.isActive ? "Active" : "Inactive")
                }
            }

            if let error {
                Text(error).font(.subheadline).foregroundStyle(UfuqTheme.destructive)
            }

            Button("Edit Cohort") { showingEditor = true }
                .buttonStyle(WorkspaceActionStyle())
            if cohort.isActive {
                Button {
                    showingStatusConfirmation = true
                } label: {
                    Text(savingStatus ? "Updating…" : "Deactivate Cohort")
                }
                .buttonStyle(UfuqDestructiveButtonStyle())
                .disabled(savingStatus)
            } else {
                Button {
                    showingStatusConfirmation = true
                } label: {
                    Text(savingStatus ? "Updating…" : "Activate Cohort")
                }
                .buttonStyle(WorkspaceActionStyle())
                .disabled(savingStatus)
            }

            Text("Inactive cohorts remain visible here but are unavailable for academic onboarding.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .alert(cohort.isActive ? "Deactivate cohort?" : "Activate cohort?",
               isPresented: $showingStatusConfirmation) {
            Button("Cancel", role: .cancel) {}
            Button(cohort.isActive ? "Deactivate" : "Activate",
                   role: cohort.isActive ? .destructive : nil) {
                Task { await updateStatus() }
            }
        } message: {
            Text(cohort.isActive
                 ? "This cohort will stay visible in Cohort Management but will no longer be available for onboarding."
                 : "This cohort will become available in academic onboarding.")
        }
        .sheet(isPresented: $showingEditor) {
            NavigationStack {
                CohortEditorView(
                    programmes: programmes,
                    cohort: cohort,
                    onSaved: {
                        showingEditor = false
                        await onChanged()
                    }
                )
            }
        }
    }

    private func detail(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.body)
        }
    }

    @MainActor
    private func updateStatus() async {
        savingStatus = true
        error = nil
        do {
            try await FirebaseAcademicAccessService().updateCohort(
                cohort,
                name: cohort.name,
                academicYear: cohort.academicYear,
                isActive: !cohort.isActive
            )
            cohort.isActive.toggle()
            await onChanged()
        } catch {
            self.error = error.localizedDescription
        }
        savingStatus = false
    }
}

private struct CohortEditorView: View {
    @Environment(\.dismiss) private var dismiss

    let programmes: [Programme]
    let cohort: Cohort?
    let onSaved: () async -> Void

    @State private var programmeID: String
    @State private var name: String
    @State private var academicYear: String
    @State private var isActive: Bool
    @State private var isSaving = false
    @State private var error: String?

    init(programmes: [Programme], cohort: Cohort?, onSaved: @escaping () async -> Void) {
        self.programmes = programmes
        self.cohort = cohort
        self.onSaved = onSaved
        _programmeID = State(initialValue: cohort?.programmeID ?? programmes.first?.id ?? "")
        _name = State(initialValue: cohort?.name ?? "")
        _academicYear = State(initialValue: cohort?.academicYear ?? "")
        _isActive = State(initialValue: cohort?.isActive ?? true)
    }

    var body: some View {
        WorkspacePage(title: cohort == nil ? "Create Cohort" : "Edit Cohort") {
            WorkspaceSection(title: "Cohort Information") {
                Picker("Programme", selection: $programmeID) {
                    ForEach(programmes) { programme in
                        Text(programme.name).tag(programme.id)
                    }
                }
                .disabled(cohort != nil)

                TextField("Cohort Name", text: $name)
                    .textInputAutocapitalization(.words)
                    .padding(14)
                    .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
                    .overlay { RoundedRectangle(cornerRadius: UfuqTheme.controlRadius).stroke(UfuqTheme.border) }

                TextField("Academic Year", text: $academicYear)
                    .textInputAutocapitalization(.never)
                    .padding(14)
                    .background(UfuqTheme.surface, in: RoundedRectangle(cornerRadius: UfuqTheme.controlRadius))
                    .overlay { RoundedRectangle(cornerRadius: UfuqTheme.controlRadius).stroke(UfuqTheme.border) }

                Picker("Status", selection: $isActive) {
                    Text("Active").tag(true)
                    Text("Inactive").tag(false)
                }
                .pickerStyle(.segmented)
            }

            if let error {
                Text(error).font(.subheadline).foregroundStyle(UfuqTheme.destructive)
            }

            Button(isSaving ? "Saving…" : (cohort == nil ? "Create Cohort" : "Save Changes")) {
                Task { await save() }
            }
            .buttonStyle(WorkspaceActionStyle(primary: true))
            .disabled(isSaving || programmeID.isEmpty || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                      academicYear.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }.disabled(isSaving)
            }
        }
    }

    @MainActor
    private func save() async {
        isSaving = true
        error = nil
        do {
            let service = FirebaseAcademicAccessService()
            if let cohort {
                try await service.updateCohort(
                    cohort,
                    name: name,
                    academicYear: academicYear,
                    isActive: isActive
                )
            } else {
                _ = try await service.createCohort(
                    programmeID: programmeID,
                    name: name,
                    academicYear: academicYear,
                    isActive: isActive
                )
            }
            await onSaved()
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
        isSaving = false
    }
}
