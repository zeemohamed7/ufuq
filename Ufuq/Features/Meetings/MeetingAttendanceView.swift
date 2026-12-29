import SwiftUI
import UfuqModels

struct MeetingAttendanceView: View {
    let meeting: AttendanceMeeting
    let project: Project
    let names: [String: String]
    @Environment(AuthenticatedSession.self) private var session

    var body: some View {
        if let uid = session.account?.id, let role = session.role {
            let canRecord = meeting.canRecord(uid: uid, role: role, project: project, at: .now)
            let students = meeting.students(in: project, at: .now).filter { canRecord || $0 == uid }
            if !students.isEmpty {
                CheckpointProgressSection(title: "Attendance") {
                    ForEach(students, id: \.self) { student in
                        if student != students.first { Divider() }
                        AttendanceRow(meeting: meeting, project: project, student: student,
                                      name: student == uid ? "You" : names[student] ?? "Student name unavailable",
                                      uid: uid, role: role, canRecord: canRecord)
                            .id("\(meeting.id)/\(uid)/\(student)")
                    }
                }
            }
        }
    }
}

private struct AttendanceRow: View {
    let meeting: AttendanceMeeting
    let project: Project
    let student: String
    let name: String
    let uid: String
    let role: UserRole
    let canRecord: Bool
    @State private var record: MeetingAttendance?
    @State private var status: MeetingAttendance.Status?
    @State private var skills: Set<SkillCluster>?
    @State private var loading = true
    @State private var saving = false
    @State private var editing = false
    @State private var failed = false
    @State private var saveFailed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(name).font(.subheadline.bold())
                Spacer()
                if !loading && !failed {
                    Text(record?.status.rawValue.capitalized ?? "Unconfirmed")
                        .font(.caption.bold()).foregroundStyle(.secondary)
                }
            }
            if loading {
                ProgressView()
            } else if failed {
                Button("Couldn’t load attendance. Retry") { Task { await load() } }
            } else if editing {
                Picker("Attendance for \(name)", selection: $status) {
                    Text("Unconfirmed").tag(MeetingAttendance.Status?.none)
                    Text("Attended").tag(Optional(MeetingAttendance.Status.attended))
                    Text("Absent").tag(Optional(MeetingAttendance.Status.absent))
                }
                .pickerStyle(.segmented)
                .onChange(of: status) { _, newStatus in
                    if newStatus != .attended { skills = nil }
                }
                if status == .attended && role == .supervisor {
                    SupervisorSkillSelection(
                        selection: $skills,
                        guidance: "Select the skills to verify in Horizon when you save attendance."
                    )
                }
                if saveFailed {
                    Text("Couldn’t save attendance. Refresh and try again.").foregroundStyle(UfuqTheme.destructive)
                }
                Button(saving ? "Saving…" : "Save attendance") { Task { await save() } }
                    .buttonStyle(UfuqPrimaryButtonStyle()).disabled(status == nil)
                Button("Cancel") { editing = false }.frame(minHeight: 44)
            } else {
                if let record, !record.verifiedSkills.isEmpty {
                    Label(record.verifiedSkills.map(\.horizonTitle).joined(separator: ", "), systemImage: "checkmark.seal")
                        .font(.subheadline).foregroundStyle(UfuqTheme.action)
                }
                if canRecord && (record == nil || record?.recordedBy == uid) {
                    Button(record == nil ? "Record attendance" : "Edit attendance") {
                        status = record?.status
                        let verified = Set(record?.verifiedSkills ?? [])
                        skills = verified.isEmpty ? nil : verified
                        saveFailed = false
                        editing = true
                    }.buttonStyle(DirectoryGlassButtonStyle())
                }
            }
        }
        .disabled(saving)
        .task { await load() }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            record = try await MeetingAttendanceService.record(meeting, studentID: student)
            failed = false
        } catch { failed = true }
    }

    private func save() async {
        guard let status, !saving else { return }
        saving = true
        defer { saving = false }
        do {
            try await MeetingAttendanceService.save(meeting, studentID: student, uid: uid, role: role,
                                                    project: project, status: status, selected: skills ?? [])
            editing = false
            await load()
        } catch { saveFailed = true }
    }
}
