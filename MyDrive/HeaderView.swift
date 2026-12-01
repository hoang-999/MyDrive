import SwiftUI

struct HeaderView: View {
    let title: String
    let canGoBack: Bool
    @Binding var searchText: String
    let onBack: () -> Void
    let onSearchSubmit: () -> Void
    let onCreateFolder: () -> Void
    let onUploadFile: () -> Void
    let onUploadPhoto: () -> Void
    let onRefresh: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                if canGoBack {
                    Button(action: onBack) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 18, weight: .semibold))
                    }
                    .padding(.trailing, 4)
                }

                Text(title)
                    .font(.system(size: 22, weight: .medium))
                    .lineLimit(1)

                Spacer()

                Button(action: onRefresh) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 17))
                }
            }

            // Thanh tìm kiếm thực tế
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.gray)
                TextField("Tìm kiếm trên Drive", text: $searchText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit(onSearchSubmit)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                        onSearchSubmit()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.gray)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color(.systemGray5))
            .cornerRadius(10)

            // Nút Tạo mới / Tải lên
            HStack {
                Menu {
                    Button(action: onCreateFolder) {
                        Label("Thư mục mới", systemImage: "folder.badge.plus")
                    }
                    Button(action: onUploadFile) {
                        Label("Tải tệp lên", systemImage: "doc.badge.plus")
                    }
                    Button(action: onUploadPhoto) {
                        Label("Tải ảnh / video lên", systemImage: "photo.on.rectangle")
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 24))
                            .foregroundColor(.blue)
                        Text("Mới")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(.blue)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Color.blue.opacity(0.1))
                    .cornerRadius(20)
                }
                Spacer()
            }
        }
        .padding(.horizontal)
        .padding(.top, 8)
    }
}
