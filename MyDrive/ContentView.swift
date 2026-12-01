import SwiftUI

struct ContentView: View {
    @EnvironmentObject var auth: AuthService

    var body: some View {
        Group {
            if auth.isAuthenticated {
                BottomTabBar()
            } else {
                LoginView()
            }
        }
    }
}

struct LoginView: View {
    @EnvironmentObject var auth: AuthService
    @State private var showGuide = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Spacer()

                Image(systemName: "externaldrive.fill.badge.icloud")
                    .font(.system(size: 72))
                    .foregroundColor(Color(red: 0.26, green: 0.52, blue: 0.96))

                VStack(spacing: 8) {
                    Text("MyDrive")
                        .font(.largeTitle.bold())
                    Text("Kết nối Google Drive qua OAuth2")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Google iOS OAuth Client ID")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.secondary)

                    TextField("xxxx.apps.googleusercontent.com", text: $auth.clientID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(12)
                        .background(Color(.systemGray6))
                        .cornerRadius(10)

                    if let scheme = auth.redirectScheme {
                        Text("Redirect URI: \(scheme):/oauth2redirect")
                            .font(.caption2)
                            .foregroundColor(.green)
                    } else if !auth.clientID.isEmpty {
                        Text("Client ID phải kết thúc bằng .apps.googleusercontent.com")
                            .font(.caption2)
                            .foregroundColor(.orange)
                    }
                }
                .padding(.horizontal, 24)

                if let err = auth.authError {
                    Text(err)
                        .font(.footnote)
                        .foregroundColor(.red)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }

                Button {
                    Task { await auth.signIn() }
                } label: {
                    HStack {
                        if auth.isSigningIn {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Image(systemName: "person.badge.key.fill")
                        }
                        Text(auth.isSigningIn ? "Đang xác thực..." : "Đăng nhập bằng Google")
                            .fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(auth.redirectScheme == nil ? Color.gray : Color(red: 0.26, green: 0.52, blue: 0.96))
                    .foregroundColor(.white)
                    .cornerRadius(12)
                }
                .disabled(auth.redirectScheme == nil || auth.isSigningIn)
                .padding(.horizontal, 24)

                Button("Hướng dẫn lấy Client ID miễn phí") {
                    showGuide = true
                }
                .font(.footnote)

                Spacer()
            }
            .sheet(isPresented: $showGuide) {
                NavigationStack {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("Cách tạo Google OAuth Client ID cho iOS")
                                .font(.headline)
                            Text("1. Truy cập Google Cloud Console → APIs & Services → Library → Bật **Google Drive API**.")
                            Text("2. Vào **OAuth consent screen** → chọn External → thêm email của bạn vào **Test users**.")
                            Text("3. Vào **Credentials** → Create Credentials → **OAuth client ID** → Application type: **iOS**.")
                            Text("4. Nhập Bundle ID: `com.yourname.mydrive`.")
                            Text("5. Copy **Client ID** (dạng `123456-abc.apps.googleusercontent.com`) dán vào ô đăng nhập.")
                        }
                        .padding()
                    }
                    .navigationTitle("Hướng dẫn OAuth2")
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Đóng") { showGuide = false }
                        }
                    }
                }
            }
        }
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView()
            .environmentObject(AuthService.shared)
            .environmentObject(DriveService.shared)
    }
}
