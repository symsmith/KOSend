import AppKit
import SwiftUI

@main
struct KindleSendApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var isImporting = false

    var body: some Scene {
        Window("KindleSend", id: "main") {
            ContentView(model: delegate.model, isImporting: $isImporting)
                .frame(minWidth: 420, minHeight: 360)
        }
        .defaultSize(width: 460, height: 520)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Ajouter des livres…") { isImporting = true }
                    .keyboardShortcut("o")
            }
        }

        Settings {
            SettingsView(model: delegate.model)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        model.start()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        model.add(urls: urls)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Task {
            await model.shutdown()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
