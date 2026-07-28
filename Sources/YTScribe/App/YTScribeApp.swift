import AppKit
import SwiftUI
import UserNotifications

@main
struct YTScribeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var settings: AppSettings
    @StateObject private var store: TranscriptStore

    init() {
        let settings = AppSettings()
        _settings = StateObject(wrappedValue: settings)
        _store = StateObject(wrappedValue: TranscriptStore(settings: settings))
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarPanel()
                .environmentObject(settings)
                .environmentObject(store)
        } label: {
            Image(systemName: store.isBusy ? "arrow.triangle.2.circlepath" : "text.bubble")
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Menu bar only: no Dock icon, no main window.
        NSApp.setActivationPolicy(.accessory)

        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }
}
