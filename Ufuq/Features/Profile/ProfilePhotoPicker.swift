import PhotosUI
import SwiftUI

struct ProfilePhotoPicker: View {
    @Environment(AuthenticatedSession.self) private var authentication
    @State private var selection: PhotosPickerItem?
    @State private var uploading = false
    @State private var errorMessage: String?
    @State private var confirmingRemoval = false
    @State private var showingPhotoPicker = false

    var body: some View {
        VStack(alignment: .leading, spacing: UfuqTheme.contentSpacing) {
            if let account = authentication.account {
                ProfileIdentityHeader(account: account, details: [])
                    .overlay(alignment: .leading) {
                        Menu {
                            Button(account.avatar == nil ? "Add photo" : "Replace photo", systemImage: "photo") {
                                showingPhotoPicker = true
                            }
                            if account.avatar != nil {
                                Button("Delete photo", systemImage: "trash", role: .destructive) {
                                    confirmingRemoval = true
                                }
                            }
                        } label: {
                            Image(systemName: uploading ? "arrow.up" : "camera.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .frame(width: 26, height: 26)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(UfuqTheme.action)
                        .background(UfuqTheme.surface, in: Circle())
                        .overlay(Circle().strokeBorder(UfuqTheme.action.opacity(0.35)))
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                        .offset(x: 46, y: 28)
                        .disabled(uploading)
                        .accessibilityLabel(uploading ? "Uploading profile photo" : "Profile photo options")
                        .accessibilityHint("Opens photo replacement and deletion options")
                    }
            }
            if let errorMessage {
                Text(errorMessage).font(.footnote).foregroundStyle(UfuqTheme.destructive)
            }
        }
        .photosPicker(isPresented: $showingPhotoPicker, selection: $selection, matching: .images)
        .alert("Delete profile photo?", isPresented: $confirmingRemoval) {
            Button("Delete photo", role: .destructive) {
                uploading = true
                errorMessage = nil
                Task {
                    defer { uploading = false }
                    do { try await authentication.removeProfilePhoto() }
                    catch { errorMessage = error.localizedDescription }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your initials will appear instead.")
        }
        .onChange(of: selection) { _, item in
            guard let item, !uploading else { return }
            uploading = true
            errorMessage = nil
            Task {
                defer { uploading = false; selection = nil }
                do {
                    guard let data = try await item.loadTransferable(type: Data.self) else {
                        throw NSError(domain: "ProfilePhoto", code: 1,
                                      userInfo: [NSLocalizedDescriptionKey: "The selected photo could not be loaded."])
                    }
                    try await authentication.updateProfilePhoto(data)
                } catch { errorMessage = error.localizedDescription }
            }
        }
    }
}
