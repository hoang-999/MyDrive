import Foundation
import UniformTypeIdentifiers

enum DriveError: LocalizedError {
    case invalidURL
    case apiError(Int, String)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "URL API không hợp lệ."
        case .apiError(let code, let message):
            return "Google Drive API (\(code)): \(message)"
        case .invalidResponse:
            return "Phản hồi từ Google Drive không hợp lệ."
        }
    }
}

@MainActor
final class DriveService: ObservableObject {
    static let shared = DriveService()

    @Published var files: [FileItem] = []
    @Published var starredFiles: [FileItem] = []
    @Published var sharedFiles: [FileItem] = []
    @Published var userInfo: DriveUserInfo?
    @Published var storageQuota: DriveStorageQuota?
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?

    private let baseURL = "https://www.googleapis.com/drive/v3"
    private let uploadBaseURL = "https://www.googleapis.com/upload/drive/v3"
    private let fileFields = "files(id,name,mimeType,modifiedTime,size,starred,webViewLink,owners(displayName))"

    private init() {}

    // MARK: - List & Search

    func fetchHomeFiles(folderId: String = "root", searchQuery: String = "") async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            var qParts = ["trashed = false"]
            let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                qParts.append("'\(escapeQuery(folderId))' in parents")
            } else {
                qParts.append("name contains '\(escapeQuery(trimmed))'")
            }

            let items = try await listFiles(query: qParts.joined(separator: " and "))
            self.files = items
        } catch {
            self.errorMessage = error.localizedDescription
        }
    }

    func fetchStarredFiles() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let items = try await listFiles(query: "starred = true and trashed = false")
            self.starredFiles = items
        } catch {
            self.errorMessage = error.localizedDescription
        }
    }

    func fetchSharedFiles() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let items = try await listFiles(query: "sharedWithMe = true and trashed = false")
            self.sharedFiles = items
        } catch {
            self.errorMessage = error.localizedDescription
        }
    }

    func fetchAbout() async {
        do {
            let token = try await AuthService.shared.validAccessToken()
            var components = URLComponents(string: "\(baseURL)/about")!
            components.queryItems = [
                URLQueryItem(name: "fields", value: "user(displayName,emailAddress),storageQuota(limit,usage,usageInDrive,usageInDriveTrash)")
            ]
            var request = URLRequest(url: components.url!)
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

            let (data, response) = try await URLSession.shared.data(for: request)
            try validateHTTPResponse(response, data: data)

            let decoded = try JSONDecoder().decode(AboutResponse.self, from: data)
            if let user = decoded.user {
                self.userInfo = DriveUserInfo(
                    displayName: user.displayName ?? "Người dùng Google",
                    emailAddress: user.emailAddress ?? ""
                )
            }
            if let quota = decoded.storageQuota {
                self.storageQuota = DriveStorageQuota(
                    limitBytes: Int64(quota.limit ?? "0") ?? 0,
                    usageBytes: Int64(quota.usage ?? "0") ?? 0,
                    usageInDriveBytes: Int64(quota.usageInDrive ?? "0") ?? 0,
                    usageInTrashBytes: Int64(quota.usageInDriveTrash ?? "0") ?? 0
                )
            }
        } catch {
            self.errorMessage = error.localizedDescription
        }
    }

    private func listFiles(query: String) async throws -> [FileItem] {
        let token = try await AuthService.shared.validAccessToken()
        var components = URLComponents(string: "\(baseURL)/files")!
        components.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "fields", value: fileFields),
            URLQueryItem(name: "orderBy", value: "folder,modifiedTime desc"),
            URLQueryItem(name: "pageSize", value: "100"),
            URLQueryItem(name: "supportsAllDrives", value: "true"),
            URLQueryItem(name: "includeItemsFromAllDrives", value: "true")
        ]

        var request = URLRequest(url: components.url!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.data(for: request)
        try validateHTTPResponse(response, data: data)

        let decoded = try JSONDecoder().decode(DriveFileListResponse.self, from: data)
        return decoded.files.map { mapToFileItem($0) }
    }

    // MARK: - Create Folder & Upload

    func createFolder(name: String, parentId: String = "root") async throws {
        let token = try await AuthService.shared.validAccessToken()
        var request = URLRequest(url: URL(string: "\(baseURL)/files")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: Any] = [
            "name": name,
            "mimeType": "application/vnd.google-apps.folder",
            "parents": [parentId]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        try validateHTTPResponse(response, data: data)
    }

    func uploadFile(data fileData: Data, fileName: String, mimeType: String, parentId: String = "root") async throws {
        let token = try await AuthService.shared.validAccessToken()
        let boundary = "MyDriveBoundary-\(UUID().uuidString)"

        var request = URLRequest(url: URL(string: "\(uploadBaseURL)/files?uploadType=multipart&fields=id,name")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("multipart/related; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        let metadata: [String: Any] = [
            "name": fileName,
            "parents": [parentId]
        ]
        let metadataJSON = try JSONSerialization.data(withJSONObject: metadata)

        var body = Data()
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Type: application/json; charset=UTF-8\r\n\r\n".data(using: .utf8)!)
        body.append(metadataJSON)
        body.append("\r\n--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Type: \(mimeType)\r\n\r\n".data(using: .utf8)!)
        body.append(fileData)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)

        request.httpBody = body

        let (data, response) = try await URLSession.shared.data(for: request)
        try validateHTTPResponse(response, data: data)
    }

    // MARK: - Download / Export

    func downloadFile(_ item: FileItem) async throws -> URL {
        let token = try await AuthService.shared.validAccessToken()
        let url: URL
        let targetFileName: String

        if item.isGoogleWorkspaceDoc {
            var components = URLComponents(string: "\(baseURL)/files/\(item.id)/export")!
            components.queryItems = [URLQueryItem(name: "mimeType", value: "application/pdf")]
            url = components.url!
            targetFileName = item.name.hasSuffix(".pdf") ? item.name : "\(item.name).pdf"
        } else {
            url = URL(string: "\(baseURL)/files/\(item.id)?alt=media")!
            targetFileName = item.name
        }

        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.data(for: request)
        try validateHTTPResponse(response, data: data)

        let sanitized = targetFileName.replacingOccurrences(of: "/", with: "_")
        let destURL = FileManager.default.temporaryDirectory.appendingPathComponent(sanitized)
        try data.write(to: destURL, options: .atomic)
        return destURL
    }

    // MARK: - Manage (Rename, Star, Trash, Delete)

    func renameFile(id: String, newName: String) async throws {
        let token = try await AuthService.shared.validAccessToken()
        var request = URLRequest(url: URL(string: "\(baseURL)/files/\(id)")!)
        request.httpMethod = "PATCH"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["name": newName])

        let (data, response) = try await URLSession.shared.data(for: request)
        try validateHTTPResponse(response, data: data)
    }

    func setStarred(id: String, starred: Bool) async throws {
        let token = try await AuthService.shared.validAccessToken()
        var request = URLRequest(url: URL(string: "\(baseURL)/files/\(id)")!)
        request.httpMethod = "PATCH"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["starred": starred])

        let (data, response) = try await URLSession.shared.data(for: request)
        try validateHTTPResponse(response, data: data)
    }

    func trashFile(id: String) async throws {
        let token = try await AuthService.shared.validAccessToken()
        var request = URLRequest(url: URL(string: "\(baseURL)/files/\(id)")!)
        request.httpMethod = "PATCH"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["trashed": true])

        let (data, response) = try await URLSession.shared.data(for: request)
        try validateHTTPResponse(response, data: data)
    }

    func deleteFilePermanently(id: String) async throws {
        let token = try await AuthService.shared.validAccessToken()
        var request = URLRequest(url: URL(string: "\(baseURL)/files/\(id)")!)
        request.httpMethod = "DELETE"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.data(for: request)
        try validateHTTPResponse(response, data: data)
    }

    // MARK: - Sharing & Permissions

    func shareAnyoneWithLink(id: String, role: String = "reader") async throws -> String {
        let token = try await AuthService.shared.validAccessToken()
        var request = URLRequest(url: URL(string: "\(baseURL)/files/\(id)/permissions")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "role": role,
            "type": "anyone"
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        try validateHTTPResponse(response, data: data)

        return try await fetchWebViewLink(id: id)
    }

    func shareWithEmail(id: String, email: String, role: String = "reader") async throws {
        let token = try await AuthService.shared.validAccessToken()
        var request = URLRequest(url: URL(string: "\(baseURL)/files/\(id)/permissions?sendNotificationEmail=true")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "role": role,
            "type": "user",
            "emailAddress": email
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        try validateHTTPResponse(response, data: data)
    }

    func fetchPermissions(id: String) async throws -> [DrivePermission] {
        let token = try await AuthService.shared.validAccessToken()
        var components = URLComponents(string: "\(baseURL)/files/\(id)/permissions")!
        components.queryItems = [
            URLQueryItem(name: "fields", value: "permissions(id,type,role,emailAddress,displayName)")
        ]
        var request = URLRequest(url: components.url!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.data(for: request)
        try validateHTTPResponse(response, data: data)

        let decoded = try JSONDecoder().decode(PermissionsResponse.self, from: data)
        return decoded.permissions.map {
            DrivePermission(
                id: $0.id,
                type: $0.type,
                role: $0.role,
                emailAddress: $0.emailAddress,
                displayName: $0.displayName
            )
        }
    }

    private func fetchWebViewLink(id: String) async throws -> String {
        let token = try await AuthService.shared.validAccessToken()
        let url = URL(string: "\(baseURL)/files/\(id)?fields=webViewLink")!
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        try validateHTTPResponse(response, data: data)
        let decoded = try JSONDecoder().decode(WebViewLinkResponse.self, from: data)
        return decoded.webViewLink ?? "https://drive.google.com/file/d/\(id)/view"
    }

    // MARK: - Helpers

    private func mapToFileItem(_ raw: DriveFileDTO) -> FileItem {
        let fileType = FileType.from(mimeType: raw.mimeType, name: raw.name)
        let rawSize = Int64(raw.size ?? "")
        let formattedSize: String
        if fileType == .folder {
            formattedSize = "--"
        } else if let rawSize = rawSize {
            formattedSize = ByteCountFormatter.string(fromByteCount: rawSize, countStyle: .file)
        } else {
            formattedSize = "Google Doc"
        }

        return FileItem(
            id: raw.id,
            name: raw.name,
            mimeType: raw.mimeType,
            type: fileType,
            modifiedDate: formatDate(raw.modifiedTime),
            size: formattedSize,
            rawSize: rawSize,
            starred: raw.starred ?? false,
            webViewLink: raw.webViewLink,
            ownerName: raw.owners?.first?.displayName
        )
    }

    private func formatDate(_ isoString: String?) -> String {
        guard let isoString = isoString else { return "--" }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = iso.date(from: isoString) ?? ISO8601DateFormatter().date(from: isoString)
        guard let date = date else { return isoString }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    private func escapeQuery(_ input: String) -> String {
        input.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
    }

    private func validateHTTPResponse(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else {
            throw DriveError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            if let apiErr = try? JSONDecoder().decode(GoogleAPIErrorWrapper.self, from: data) {
                throw DriveError.apiError(http.statusCode, apiErr.error.message)
            }
            let raw = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw DriveError.apiError(http.statusCode, raw)
        }
    }
}

// MARK: - DTOs

private struct DriveFileListResponse: Decodable {
    let files: [DriveFileDTO]
}

private struct DriveFileDTO: Decodable {
    struct OwnerDTO: Decodable {
        let displayName: String?
    }
    let id: String
    let name: String
    let mimeType: String
    let modifiedTime: String?
    let size: String?
    let starred: Bool?
    let webViewLink: String?
    let owners: [OwnerDTO]?
}

private struct AboutResponse: Decodable {
    struct UserDTO: Decodable {
        let displayName: String?
        let emailAddress: String?
    }
    struct QuotaDTO: Decodable {
        let limit: String?
        let usage: String?
        let usageInDrive: String?
        let usageInDriveTrash: String?
    }
    let user: UserDTO?
    let storageQuota: QuotaDTO?
}

private struct PermissionsResponse: Decodable {
    struct PermissionDTO: Decodable {
        let id: String
        let type: String
        let role: String
        let emailAddress: String?
        let displayName: String?
    }
    let permissions: [PermissionDTO]
}

private struct WebViewLinkResponse: Decodable {
    let webViewLink: String?
}

private struct GoogleAPIErrorWrapper: Decodable {
    struct GoogleAPIError: Decodable {
        let message: String
    }
    let error: GoogleAPIError
}
