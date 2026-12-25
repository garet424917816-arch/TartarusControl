import AppKit

enum AppMenu {
    private static let editMenuTitle = String(localized: "Edit")

    static func install(appName: String = "Tartarus Control") {
        let main = NSMenu()
        main.addItem(applicationMenu(appName: appName))
        main.addItem(editMenu())
        main.addItem(windowMenu())
        NSApp.mainMenu = main
    }

    static func installIfNeeded() {
        guard NSApp.mainMenu?.item(withTitle: editMenuTitle) == nil else { return }
        install()
        DiagnosticLog.write("головне меню перевстановлено - його підмінили", to: .activation)
    }

    private static func applicationMenu(appName: String) -> NSMenuItem {
        let item = NSMenuItem()
        let menu = NSMenu()

        menu.addItem(withTitle: String(localized: "About \(appName)"),
                     action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
                     keyEquivalent: "")
        menu.addItem(.separator())

        menu.addItem(withTitle: String(localized: "Hide \(appName)"),
                     action: #selector(NSApplication.hide(_:)),
                     keyEquivalent: "h")

        let hideOthers = menu.addItem(withTitle: String(localized: "Hide Others"),
                                      action: #selector(NSApplication.hideOtherApplications(_:)),
                                      keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]

        menu.addItem(withTitle: String(localized: "Show All"),
                     action: #selector(NSApplication.unhideAllApplications(_:)),
                     keyEquivalent: "")
        menu.addItem(.separator())

        menu.addItem(withTitle: String(localized: "Quit \(appName)"),
                     action: #selector(NSApplication.terminate(_:)),
                     keyEquivalent: "q")

        item.submenu = menu
        return item
    }

    private static func editMenu() -> NSMenuItem {
        let item = NSMenuItem(title: editMenuTitle, action: nil, keyEquivalent: "")
        let menu = NSMenu(title: editMenuTitle)

        menu.addItem(withTitle: String(localized: "Undo"),
                     action: NSSelectorFromString("undo:"), keyEquivalent: "z")
        let redo = menu.addItem(withTitle: String(localized: "Redo"),
                                action: NSSelectorFromString("redo:"), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        menu.addItem(.separator())

        menu.addItem(withTitle: String(localized: "Cut"),
                     action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        menu.addItem(withTitle: String(localized: "Copy"),
                     action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        menu.addItem(withTitle: String(localized: "Paste"),
                     action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        menu.addItem(withTitle: String(localized: "Select All"),
                     action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        item.submenu = menu
        return item
    }

    private static func windowMenu() -> NSMenuItem {
        let item = NSMenuItem(title: String(localized: "Window"), action: nil, keyEquivalent: "")
        let menu = NSMenu(title: String(localized: "Window"))

        menu.addItem(withTitle: String(localized: "Minimize"),
                     action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        menu.addItem(withTitle: String(localized: "Close"),
                     action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")

        item.submenu = menu
        NSApp.windowsMenu = menu
        return item
    }
}
