import SwiftUI

struct FileListView: View {
    let sectionTitle: String
    let items: [FileItem]
    let onTapItem: (FileItem) -> Void
    let onDownload: (FileItem) -> Void
    let onShare: (FileItem) -> Void
    let onRename: (FileItem) -> Void
    let onToggleStar: (FileItem) -> Void
    let onTrash: (FileItem) -> Void

    var body: some View {
        List {
            Section(header: Text(sectionTitle)) {
                if items.isEmpty {
                    Text("Không có tệp nào")
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 24)
                } else {
                    ForEach(items) { item in
                        FileRowView(
                            item: item,
                            onTap: { onTapItem(item) },
                            onDownload: { onDownload(item) },
                            onShare: { onShare(item) },
                            onRename: { onRename(item) },
                            onToggleStar: { onToggleStar(item) },
                            onTrash: { onTrash(item) }
                        )
                    }
                }
            }
        }
        .listStyle(.plain)
    }
}

struct FileRowView: View {
    let item: FileItem
    let onTap: () -> Void
    let onDownload: () -> Void
    let onShare: () -> Void
    let onRename: () -> Void
    let onToggleStar: () -> Void
    let onTrash: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(item.type.iconColor)
                    .frame(width: 40, height: 40)
                Image(systemName: item.type.iconName)
                    .foregroundColor(.white)
                    .font(.system(size: 18))
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(item.name)
                        .font(.system(size: 15, weight: .medium))
                        .lineLimit(1)
                    if item.starred {
                        Image(systemName: "star.fill")
                            .font(.system(size: 11))
                            .foregroundColor(.yellow)
                    }
                }
                Text("\(item.modifiedDate) — \(item.size)")
                    .font(.system(size: 12))
                    .foregroundColor(.gray)
            }

            Spacer()

            Menu {
                if !item.isFolder {
                    Button(action: onDownload) {
                        Label("Tải xuống & Xem", systemImage: "arrow.down.circle")
                    }
                }
                Button(action: onShare) {
                    Label("Chia sẻ & Phân quyền", systemImage: "person.badge.plus")
                }
                Button(action: onRename) {
                    Label("Đổi tên", systemImage: "pencil")
                }
                Button(action: onToggleStar) {
                    Label(
                        item.starred ? "Bỏ gắn sao" : "Thêm vào có gắn sao",
                        systemImage: item.starred ? "star.slash" : "star"
                    )
                }
                Divider()
                Button(role: .destructive, action: onTrash) {
                    Label("Chuyển vào thùng rác", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundColor(.gray)
                    .frame(width: 32, height: 32)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .padding(.vertical, 4)
    }
}
