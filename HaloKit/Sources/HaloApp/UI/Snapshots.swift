#if DEBUG
import SwiftUI
import AppKit
import HaloKit

/// Debug builds only: `Halo --snapshot <folder>` draws the menu and every Settings page into
/// PNG files and quits, so the layout can be checked without screen recording.
@MainActor
enum Snapshots {
    static var requestedFolder: URL? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count else { return nil }
        return URL(fileURLWithPath: args[i + 1], isDirectory: true)
    }

    static func run(into folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let model = AppModel.shared
        let original = model.settings
        defer { model.settings = original }
        model.refreshHookStatus()
        render(MenuView(), width: 360, height: nil, to: folder.appendingPathComponent("menu.png"))
        for mode in [BaseMode.music, .agents] {
            model.settings.mode = mode
            render(MenuView(), width: 360, height: nil, to: folder.appendingPathComponent("menu-\(mode.rawValue).png"))
        }
        model.settings.mode = .breathe
        for page in SettingsPage.allCases {
            model.settingsPage = page
            render(SettingsWindow(), width: 920, height: page == .patterns ? 760 : 1040,
                   to: folder.appendingPathComponent("settings-\(page.rawValue).png"))
        }
    }

    private static func render(_ view: some View, width: CGFloat, height: CGFloat?, to url: URL) {
        let host = NSHostingView(rootView: AnyView(view.environment(\.colorScheme, .dark)))
        host.appearance = NSAppearance(named: .darkAqua)
        let fitting = height ?? { host.frame = CGRect(x: 0, y: 0, width: width, height: 2000); return host.fittingSize.height }()
        host.frame = CGRect(x: 0, y: 0, width: width, height: fitting)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        window.contentView = nil
    }
}
#endif
