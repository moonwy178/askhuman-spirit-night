import AppKit
import Foundation

func iconName(for count: Int) -> String {
    switch count {
    case ...0: return "Todo0"
    case 1...3: return "AppIconSource"
    case 4: return "Todo4"
    case 5: return "Todo5"
    default: return "Todo6"
    }
}

func requestCount(in output: String, status: Int32) -> Int? {
    if output.contains("askhuman daemon: not running") { return 0 }
    guard status == 0,
          let range = output.range(of: #"requests\s+(\d+)\s+active"#, options: .regularExpression) else { return nil }
    return Int(output[range].split(whereSeparator: { !$0.isNumber }).first ?? "")
}

if CommandLine.arguments.contains("--self-test") {
    let expected = ["Todo0", "AppIconSource", "AppIconSource", "AppIconSource", "Todo4", "Todo5", "Todo6", "Todo6"]
    precondition((0...7).map(iconName(for:)) == expected)
    precondition(requestCount(in: "  requests   5 active", status: 0) == 5)
    precondition(requestCount(in: "  requests   12 active (draining)", status: 0) == 12)
    precondition(requestCount(in: "askhuman daemon: not running", status: 1) == 0)
    precondition(requestCount(in: "unavailable", status: 1) == nil)
    precondition(requestCount(in: "requests 5 active", status: 1) == nil)
    print("launcher: 8 bucket and 5 status cases passed")
    exit(0)
}

final class Launcher: NSObject, NSApplicationDelegate {
    let cli = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/AskHuman")
    var timer: Timer?
    var checking = false
    var children: [Process] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        let applicationItem = NSMenuItem()
        menu.addItem(applicationItem)
        let actions = NSMenu()
        for (title, selector, key) in [
            ("显示待回答窗口", #selector(openInbox), "1"),
            ("设置…", #selector(openSettings), ","),
            ("回答历史", #selector(openHistory), "2"),
            ("项目待办", #selector(openTodos), "3"),
            ("退出黑猫启动器", #selector(quit), "q")
        ] {
            let item = NSMenuItem(title: title, action: selector, keyEquivalent: key)
            item.target = self
            actions.addItem(item)
        }
        applicationItem.submenu = actions
        NSApp.mainMenu = menu
        applyCount(0)
        if !FileManager.default.isExecutableFile(atPath: cli.path) {
            let alert = NSAlert()
            alert.messageText = "请先安装灵能夜幕套装"
            alert.informativeText = "找不到 \(cli.path)。请运行套装中的安装.command。"
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        launch(["--gui-host"])
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.refresh() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openInbox()
        return false
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        NSApp.mainMenu?.items.first?.submenu?.copy() as? NSMenu
    }

    func launch(_ arguments: [String]) {
        let process = Process()
        process.executableURL = cli
        process.arguments = arguments
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        children.removeAll { !$0.isRunning }
        do {
            try process.run()
            children.append(process)
        } catch {
            let alert = NSAlert()
            alert.messageText = "无法打开 AskHuman"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    func refresh() {
        guard !checking else { return }
        checking = true
        let executable = cli
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let process = Process()
            let pipe = Pipe()
            process.executableURL = executable
            process.arguments = ["daemon", "status"]
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            let deadline = DispatchWorkItem { if process.isRunning { process.terminate() } }
            var count: Int?
            do {
                try process.run()
                DispatchQueue.global().asyncAfter(deadline: .now() + 8, execute: deadline)
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                deadline.cancel()
                let output = String(decoding: data, as: UTF8.self)
                count = requestCount(in: output, status: process.terminationStatus)
            } catch {
                deadline.cancel()
            }
            let result = count
            DispatchQueue.main.async {
                self?.checking = false
                if let result { self?.applyCount(result) }
                else { NSApp.dockTile.badgeLabel = "?" }
            }
        }
    }

    func applyCount(_ count: Int) {
        if let resource = Bundle.main.url(forResource: iconName(for: count), withExtension: "png"),
           let image = NSImage(contentsOf: resource) {
            NSApp.applicationIconImage = image
        }
        NSApp.dockTile.badgeLabel = count == 0 ? nil : String(count)
    }

    @objc func openInbox() { launch(["--gui-host"]) }
    @objc func openSettings() { launch(["--settings"]) }
    @objc func openHistory() { launch(["--history", "--all"]) }
    @objc func openTodos() { launch(["--todos"]) }
    @objc func quit() { NSApp.terminate(nil) }
}

let application = NSApplication.shared
application.setActivationPolicy(.regular)
let delegate = Launcher()
application.delegate = delegate
application.run()
