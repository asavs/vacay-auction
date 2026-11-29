import AppKit
import SwiftUI
import VacayUI

/// Minimal macOS host for the shared SwiftUI views. Run with `swift run VacayMac`.
@main
struct VacayMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup("Vacation Bidding") {
            RootView()
                .frame(minWidth: 720, minHeight: 640)
        }
    }
}

/// `swift run` launches a bare executable (no .app bundle / Info.plist), so make it a
/// regular foreground app with a Dock icon and focused window.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
