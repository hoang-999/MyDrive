import SwiftUI
import QuickLook
import UIKit

struct QuickLookPreview: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UINavigationController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        let nav = UINavigationController(rootViewController: controller)
        return nav
    }

    func updateUIViewController(_ uiViewController: UINavigationController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(url: url)
    }

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        let url: URL

        init(url: URL) {
            self.url = url
        }

        func numberOfPreviewItems(in controller: QLPreviewController) -> Int {
            1
        }

        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            url as QLPreviewItem
        }
    }
}

struct SharePermissionSheet: View {
    let item: FileItem
    @EnvironmentObject var drive: DriveService
    @Environment(\.dismiss) private var dismiss

    @State private var inviteEmail = ""
    @State private var selectedRole = "reader"
    @State private var permissions: [DrivePermission] = []
    @State private var shareLink: String = ""
    @State private var statusMessage: String?
    @State private var isBusy = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Tệp") {
                    Text(item.name)
                        .font(.headline)
                }

                Section("Mời qua Email") {
                    TextField("email@gmail.com", text: $inviteEmail)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.emailAddress)
                        .autocorrectionDisabled()

                    Picker("Quyền", selection: $selectedRole) {
                        Text("Người xem (Reader)").tag("reader")
                        Text("Người nhận xét (Commenter)").tag("commenter")
                        Text("Người chỉnh sửa (Writer)").tag("writer")
                    }

                    Button("Gửi lời mời") {
                        Task { await inviteUser() }
                    }
                    .disabled(inviteEmail.trimmingCharacters(in: .whitespaces).isEmpty || isBusy)
                }

                Section("Liên kết chia sẻ") {
                    Button("Bật chia sẻ cho bất kỳ ai có liên kết") {
                        Task { await enableAnyoneLink() }
                    }
                    .disabled(isBusy)

                    if !shareLink.isEmpty {
                        Text(shareLink)
                            .font(.caption)
                            .foregroundColor(.blue)
                            .textSelection(.enabled)

                        Button("Sao chép liên kết") {
                            UIPasteboard.general.string = shareLink
                            statusMessage = "Đã sao chép liên kết."
                        }
                    }
                }

                Section("Ai có quyền truy cập") {
                    if permissions.isEmpty {
                        Text("Đang tải danh sách quyền...")
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(permissions) { perm in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(perm.displayName ?? perm.emailAddress ?? perm.type)
                                    .font(.subheadline.weight(.medium))
                                Text("\(perm.type) • \(perm.role)")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }

                if let statusMessage {
                    Section {
                        Text(statusMessage)
                            .font(.footnote)
                            .foregroundColor(.green)
                    }
                }
            }
            .navigationTitle("Chia sẻ")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Xong") { dismiss() }
                }
            }
            .task {
                shareLink = item.webViewLink ?? ""
                await loadPermissions()
            }
        }
    }

    private func loadPermissions() async {
        do {
            permissions = try await drive.fetchPermissions(id: item.id)
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    private func inviteUser() async {
        isBusy = true
        defer { isBusy = false }
        do {
            try await drive.shareWithEmail(
                id: item.id,
                email: inviteEmail.trimmingCharacters(in: .whitespacesAndNewlines),
                role: selectedRole
            )
            inviteEmail = ""
            statusMessage = "Đã chia sẻ thành công!"
            await loadPermissions()
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    private func enableAnyoneLink() async {
        isBusy = true
        defer { isBusy = false }
        do {
            let link = try await drive.shareAnyoneWithLink(id: item.id, role: selectedRole)
            shareLink = link
            UIPasteboard.general.string = link
            statusMessage = "Đã bật liên kết công khai và sao chép."
            await loadPermissions()
        } catch {
            statusMessage = error.localizedDescription
        }
    }
}
