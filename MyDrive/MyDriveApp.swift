import SwiftUI

@main
struct MyDriveApp: App {
    @StateObject private var auth = AuthService.shared
    @StateObject private var drive = DriveService.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(auth)
                .environmentObject(drive)
        }
    }
}
