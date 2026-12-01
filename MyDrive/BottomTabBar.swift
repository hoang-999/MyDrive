import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct FolderNode: Identifiable, Equatable {
    let id: String
    let name: String
}

struct BottomTabBar: View {
    @EnvironmentObject var drive: DriveService

    var body: some View {
        TabView {
            HomeView()
                .tabItem {
                    Image(systemName: "house")
                    Text("Trang chủ")
                }
            StarredView()
                .tabItem {
                    Image(systemName: "star")
                    Text("Đánh dấu")
                }
            SharedView()
                .tabItem {
                    Image(systemName: "person.2")
                    Text("Đã chia sẻ")
                }
            StorageView()
                .tabItem {
                    Image(systemName: "chart.pie")
                    Text("Bộ nhớ")
                }
        }
        .tint(Color(red: 0.26, green: 0.52, blue: 0.96))
        .task {
            await drive.fetchAbout()
        }
    }
}

struct HomeView: View {
    @EnvironmentObject var drive: DriveService

    @State private var folderStack: [FolderNode] = [FolderNode(id: "root", name: "Bộ nhớ của tôi")]
    @State private var searchText = ""

    @State private var showCreateFolderAlert = false
    @State private var newFolderName = ""

    @State private var showFileImporter = false
    @State private var showPhotoPicker = false
    @State private var selectedPhotoItem: PhotosPickerItem?

    @State private var renameTarget: FileItem?
    @State private var renameText = ""
    @State private var shareTarget: FileItem?
    @State private var previewURL: URL?
    @State private var isTransferring = false
    @State private var actionError: String?

    private var currentFolder: FolderNode {
        folderStack.last ?? FolderNode(id: "root", name: "Bộ nhớ của tôi")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HeaderView(
                title: currentFolder.name,
                canGoBack: folderStack.count > 1,
                searchText: $searchText,
                onBack: {
                    guard folderStack.count > 1 else { return }
                    folderStack.removeLast()
                    Task { await reload() }
                },
                onSearchSubmit: {
                    Task { await reload() }
                },
                onCreateFolder: {
                    newFolderName = ""
                    showCreateFolderAlert = true
                },
                onUploadFile: {
                    showFileImporter = true
                },
                onUploadPhoto: {
                    showPhotoPicker = true
                },
                onRefresh: {
                    Task { await reload() }
                }
            )

            if drive.isLoading || isTransferring {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }

            if let err = drive.errorMessage ?? actionError {
                Text(err)
                    .font(.caption)
                    .foregroundColor(.red)
                    .padding(.horizontal)
                    .padding(.vertical, 4)
            }

            FileListView(
                sectionTitle: searchText.isEmpty ? "Tệp & Thư mục" : "Kết quả tìm kiếm",
                items: drive.files,
                onTapItem: { item in
                    if item.isFolder {
                        folderStack.append(FolderNode(id: item.id, name: item.name))
                        Task { await reload() }
                    } else {
                        Task { await downloadAndPreview(item) }
                    }
                },
                onDownload: { item in
                    Task { await downloadAndPreview(item) }
                },
                onShare: { item in
                    shareTarget = item
                },
                onRename: { item in
                    renameTarget = item
                    renameText = item.name
                },
                onToggleStar: { item in
                    Task { await toggleStar(item) }
                },
                onTrash: { item in
                    Task { await trash(item) }
                }
            )
            .refreshable {
                await reload()
            }
        }
        .task {
            await reload()
        }
        .alert("Thư mục mới", isPresented: $showCreateFolderAlert) {
            TextField("Tên thư mục", text: $newFolderName)
            Button("Hủy", role: .cancel) {}
            Button("Tạo") {
                let name = newFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return }
                Task { await createFolder(name: name) }
            }
        }
        .alert("Đổi tên", isPresented: Binding(
            get: { renameTarget != nil },
            set: { if !$0 { renameTarget = nil } }
        )) {
            TextField("Tên mới", text: $renameText)
            Button("Hủy", role: .cancel) { renameTarget = nil }
            Button("Lưu") {
                guard let target = renameTarget else { return }
                let newName = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !newName.isEmpty else { return }
                Task { await rename(target, to: newName) }
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                Task { await uploadLocalFile(url: url) }
            case .failure(let error):
                actionError = error.localizedDescription
            }
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $selectedPhotoItem, matching: .any(of: [.images, .videos]))
        .onChange(of: selectedPhotoItem) { newItem in
            guard let newItem else { return }
            Task { await uploadPhotoPickerItem(newItem) }
        }
        .sheet(item: $shareTarget) { item in
            SharePermissionSheet(item: item)
        }
        .sheet(isPresented: Binding(
            get: { previewURL != nil },
            set: { if !$0 { previewURL = nil } }
        )) {
            if let url = previewURL {
                QuickLookPreview(url: url)
            }
        }
    }

    private func reload() async {
        actionError = nil
        await drive.fetchHomeFiles(folderId: currentFolder.id, searchQuery: searchText)
    }

    private func createFolder(name: String) async {
        isTransferring = true
        defer { isTransferring = false }
        do {
            try await drive.createFolder(name: name, parentId: currentFolder.id)
            await reload()
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func uploadLocalFile(url: URL) async {
        isTransferring = true
        defer { isTransferring = false }
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
        }
        do {
            let data = try Data(contentsOf: url)
            let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            try await drive.uploadFile(data: data, fileName: url.lastPathComponent, mimeType: mime, parentId: currentFolder.id)
            await reload()
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func uploadPhotoPickerItem(_ item: PhotosPickerItem) async {
        isTransferring = true
        defer {
            isTransferring = false
            selectedPhotoItem = nil
        }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else { return }
            let ext = item.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg"
            let mime = item.supportedContentTypes.first?.preferredMIMEType ?? "image/jpeg"
            let fileName = "IMG_\(Int(Date().timeIntervalSince1970)).\(ext)"
            try await drive.uploadFile(data: data, fileName: fileName, mimeType: mime, parentId: currentFolder.id)
            await reload()
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func downloadAndPreview(_ item: FileItem) async {
        isTransferring = true
        defer { isTransferring = false }
        do {
            previewURL = try await drive.downloadFile(item)
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func rename(_ item: FileItem, to newName: String) async {
        isTransferring = true
        defer { isTransferring = false }
        do {
            try await drive.renameFile(id: item.id, newName: newName)
            await reload()
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func toggleStar(_ item: FileItem) async {
        do {
            try await drive.setStarred(id: item.id, starred: !item.starred)
            await reload()
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func trash(_ item: FileItem) async {
        do {
            try await drive.trashFile(id: item.id)
            await reload()
        } catch {
            actionError = error.localizedDescription
        }
    }
}

struct StarredView: View {
    @EnvironmentObject var drive: DriveService
    @State private var previewURL: URL?
    @State private var shareTarget: FileItem?
    @State private var renameTarget: FileItem?
    @State private var renameText = ""

    var body: some View {
        NavigationStack {
            FileListView(
                sectionTitle: "Tệp có gắn sao",
                items: drive.starredFiles,
                onTapItem: { item in
                    guard !item.isFolder else { return }
                    Task { previewURL = try? await drive.downloadFile(item) }
                },
                onDownload: { item in
                    Task { previewURL = try? await drive.downloadFile(item) }
                },
                onShare: { shareTarget = $0 },
                onRename: { item in
                    renameTarget = item
                    renameText = item.name
                },
                onToggleStar: { item in
                    Task {
                        try? await drive.setStarred(id: item.id, starred: !item.starred)
                        await drive.fetchStarredFiles()
                    }
                },
                onTrash: { item in
                    Task {
                        try? await drive.trashFile(id: item.id)
                        await drive.fetchStarredFiles()
                    }
                }
            )
            .navigationTitle("Đánh dấu")
            .refreshable {
                await drive.fetchStarredFiles()
            }
            .task {
                await drive.fetchStarredFiles()
            }
            .sheet(item: $shareTarget) { SharePermissionSheet(item: $0) }
            .sheet(isPresented: Binding(get: { previewURL != nil }, set: { if !$0 { previewURL = nil } })) {
                if let url = previewURL { QuickLookPreview(url: url) }
            }
            .alert("Đổi tên", isPresented: Binding(get: { renameTarget != nil }, set: { if !$0 { renameTarget = nil } })) {
                TextField("Tên mới", text: $renameText)
                Button("Hủy", role: .cancel) { renameTarget = nil }
                Button("Lưu") {
                    guard let target = renameTarget else { return }
                    Task {
                        try? await drive.renameFile(id: target.id, newName: renameText)
                        await drive.fetchStarredFiles()
                    }
                }
            }
        }
    }
}

struct SharedView: View {
    @EnvironmentObject var drive: DriveService
    @State private var previewURL: URL?
    @State private var shareTarget: FileItem?

    var body: some View {
        NavigationStack {
            FileListView(
                sectionTitle: "Được chia sẻ với bạn",
                items: drive.sharedFiles,
                onTapItem: { item in
                    guard !item.isFolder else { return }
                    Task { previewURL = try? await drive.downloadFile(item) }
                },
                onDownload: { item in
                    Task { previewURL = try? await drive.downloadFile(item) }
                },
                onShare: { shareTarget = $0 },
                onRename: { _ in },
                onToggleStar: { item in
                    Task {
                        try? await drive.setStarred(id: item.id, starred: !item.starred)
                        await drive.fetchSharedFiles()
                    }
                },
                onTrash: { item in
                    Task {
                        try? await drive.trashFile(id: item.id)
                        await drive.fetchSharedFiles()
                    }
                }
            )
            .navigationTitle("Đã chia sẻ")
            .refreshable {
                await drive.fetchSharedFiles()
            }
            .task {
                await drive.fetchSharedFiles()
            }
            .sheet(item: $shareTarget) { SharePermissionSheet(item: $0) }
            .sheet(isPresented: Binding(get: { previewURL != nil }, set: { if !$0 { previewURL = nil } })) {
                if let url = previewURL { QuickLookPreview(url: url) }
            }
        }
    }
}

struct StorageView: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var drive: DriveService

    var body: some View {
        NavigationStack {
            List {
                if let user = drive.userInfo {
                    Section("Tài khoản Google") {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(user.displayName)
                                .font(.headline)
                            Text(user.emailAddress)
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section("Dung lượng bộ nhớ") {
                    if let quota = drive.storageQuota {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("\(quota.usageFormatted) / \(quota.limitFormatted)")
                                .font(.title3.weight(.semibold))
                            ProgressView(value: quota.progress)
                            Text("Trong Drive: \(ByteCountFormatter.string(fromByteCount: quota.usageInDriveBytes, countStyle: .file)) • Thùng rác: \(ByteCountFormatter.string(fromByteCount: quota.usageInTrashBytes, countStyle: .file))")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .padding(.vertical, 6)
                    } else {
                        Text("Đang tải thông tin bộ nhớ...")
                            .foregroundColor(.secondary)
                    }
                }

                Section {
                    Button(role: .destructive) {
                        auth.signOut()
                    } label: {
                        Label("Đăng xuất Google Drive", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                }
            }
            .navigationTitle("Bộ nhớ")
            .refreshable {
                await drive.fetchAbout()
            }
            .task {
                await drive.fetchAbout()
            }
        }
    }
}
