import Foundation
import SwiftUI

struct FileItem: Identifiable, Hashable {
    let id: String
    let name: String
    let mimeType: String
    let type: FileType
    let modifiedDate: String
    let size: String
    let rawSize: Int64?
    let starred: Bool
    let webViewLink: String?
    let ownerName: String?

    var isFolder: Bool {
        type == .folder
    }

    var isGoogleWorkspaceDoc: Bool {
        mimeType.hasPrefix("application/vnd.google-apps.") && mimeType != "application/vnd.google-apps.folder"
    }
}

enum FileType: Hashable {
    case folder
    case filePDF
    case fileDoc
    case fileSheet
    case fileSlide
    case fileImage
    case fileVideo
    case fileAudio
    case fileArchive
    case fileOther

    static func from(mimeType: String, name: String = "") -> FileType {
        if mimeType == "application/vnd.google-apps.folder" {
            return .folder
        }
        if mimeType == "application/pdf" || name.lowercased().hasSuffix(".pdf") {
            return .filePDF
        }
        if mimeType == "application/vnd.google-apps.document" ||
            mimeType.contains("wordprocessingml") ||
            mimeType == "application/msword" ||
            name.lowercased().hasSuffix(".doc") ||
            name.lowercased().hasSuffix(".docx") {
            return .fileDoc
        }
        if mimeType == "application/vnd.google-apps.spreadsheet" ||
            mimeType.contains("spreadsheetml") ||
            mimeType == "application/vnd.ms-excel" ||
            name.lowercased().hasSuffix(".xls") ||
            name.lowercased().hasSuffix(".xlsx") {
            return .fileSheet
        }
        if mimeType == "application/vnd.google-apps.presentation" ||
            mimeType.contains("presentationml") ||
            mimeType == "application/vnd.ms-powerpoint" ||
            name.lowercased().hasSuffix(".ppt") ||
            name.lowercased().hasSuffix(".pptx") {
            return .fileSlide
        }
        if mimeType.hasPrefix("image/") {
            return .fileImage
        }
        if mimeType.hasPrefix("video/") {
            return .fileVideo
        }
        if mimeType.hasPrefix("audio/") {
            return .fileAudio
        }
        if mimeType.contains("zip") || mimeType.contains("rar") || mimeType.contains("tar") || mimeType.contains("7z") {
            return .fileArchive
        }
        return .fileOther
    }

    var iconName: String {
        switch self {
        case .folder: return "folder.fill"
        case .filePDF: return "doc.text.fill"
        case .fileDoc: return "doc.richtext.fill"
        case .fileSheet: return "tablecells.fill"
        case .fileSlide: return "play.rectangle.fill"
        case .fileImage: return "photo.fill"
        case .fileVideo: return "video.fill"
        case .fileAudio: return "music.note"
        case .fileArchive: return "archivebox.fill"
        case .fileOther: return "doc.fill"
        }
    }

    var iconColor: Color {
        switch self {
        case .folder: return .yellow
        case .filePDF: return .red
        case .fileDoc: return .blue
        case .fileSheet: return .green
        case .fileSlide: return .orange
        case .fileImage: return .teal
        case .fileVideo: return .purple
        case .fileAudio: return .pink
        case .fileArchive: return .brown
        case .fileOther: return .gray
        }
    }
}

struct DriveUserInfo {
    let displayName: String
    let emailAddress: String
}

struct DriveStorageQuota {
    let limitBytes: Int64
    let usageBytes: Int64
    let usageInDriveBytes: Int64
    let usageInTrashBytes: Int64

    var usageFormatted: String {
        ByteCountFormatter.string(fromByteCount: usageBytes, countStyle: .file)
    }

    var limitFormatted: String {
        limitBytes > 0
            ? ByteCountFormatter.string(fromByteCount: limitBytes, countStyle: .file)
            : "Không giới hạn"
    }

    var progress: Double {
        guard limitBytes > 0 else { return 0 }
        return min(1.0, Double(usageBytes) / Double(limitBytes))
    }
}

struct DrivePermission: Identifiable {
    let id: String
    let type: String
    let role: String
    let emailAddress: String?
    let displayName: String?
}
