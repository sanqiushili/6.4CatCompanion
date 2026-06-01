import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var windowController: FloatingCatWindowController?
    private var settingsWindowController: SettingsWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.debugPrint("applicationDidFinishLaunching")
        installMenu()

        let controller = FloatingCatWindowController()
        controller.showWindow(nil)
        windowController = controller

        DoubaoVoiceConfiguration.writeTemplateIfNeeded()
        if !DoubaoVoiceConfiguration.loadOrDefault().isReady {
            showSettings(nil)
        }

        Self.debugPrint("windowController installed")
    }

    func applicationWillTerminate(_ notification: Notification) {
        windowController?.persistWindowPosition()
    }

    private static func debugPrint(_ message: String) {
        let line = "CatCompanion: \(message)\n"
        FileHandle.standardError.write(Data(line.utf8))
    }

    private func installMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()

        appMenu.addItem(NSMenuItem(title: "语音设置...", action: #selector(showSettings(_:)), keyEquivalent: ","))
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "退出 CatCompanion", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))

        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)
        NSApp.mainMenu = mainMenu
    }

    @objc private func showSettings(_ sender: Any?) {
        if settingsWindowController == nil {
            settingsWindowController = SettingsWindowController()
        }
        settingsWindowController?.showWindow(sender)
    }
}
