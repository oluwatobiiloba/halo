import SwiftUI
import AppKit
import HaloKit
import HaloShared

@main
struct HaloApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private var model: AppModel { .shared }

    init() {
        // Before anything reads the settings.
        LegacyDefaults.migrate()
    }

    var body: some Scene {
        MenuBarExtra {
            MenuView()
        } label: {
            Image(nsImage: model.settings.isOff ? MenuBarIcon.off : MenuBarIcon.on)
                .accessibilityLabel("Halo")
        }
        .menuBarExtraStyle(.window)

        Window("Halo Settings", id: SettingsWindow.id) {
            SettingsWindow()
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 920, height: 760)
        .defaultPosition(.center)
        .defaultLaunchBehavior(.suppressed)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var signalSources: [DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if let folder = MainActor.assumeIsolated({ Snapshots.requestedFolder }) {
            MainActor.assumeIsolated { Snapshots.run(into: folder) }
            exit(0)
        }
        #endif
        MainActor.assumeIsolated {
            AppModel.shared.start()
        }
        // `kill`, logout and `launchctl` send SIGTERM: put Apple's logo settings back first.
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler {
                MainActor.assumeIsolated { AppModel.shared.shutdown() }
                exit(0)
            }
            source.resume()
            signalSources.append(source)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { AppModel.shared.shutdown() }
    }

    /// `halo://flash?pattern=…`, `halo://level?value=40`, `halo://mode?name=breathe`, …
    func application(_ application: NSApplication, open urls: [URL]) {
        MainActor.assumeIsolated {
            for url in urls {
                if let request = HaloRequest(url: url) { AppModel.shared.handle(request) }
            }
        }
    }
}
