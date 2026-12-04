import AppKit
import CryptoKit
import Darwin
import Foundation

struct Failure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

let files = FileManager.default
let arguments = Array(CommandLine.arguments.dropFirst())
func option(_ name: String) -> String? {
    guard let index = arguments.firstIndex(of: name), arguments.indices.contains(index + 1) else { return nil }
    return arguments[index + 1]
}
let package = URL(fileURLWithPath: option("--package") ?? URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent().path).standardizedFileURL.resolvingSymlinksInPath()
let home = URL(fileURLWithPath: option("--home") ?? files.homeDirectoryForCurrentUser.path).standardizedFileURL.resolvingSymlinksInPath()
let directory = home.appendingPathComponent(".local/share/askhuman-spirit-night")
let backup = directory.appendingPathComponent("backup")
let stateFile = directory.appendingPathComponent("install-state.json")
let binary = home.appendingPathComponent(".local/bin/AskHuman")
let application = home.appendingPathComponent("Applications/AskHuman.app")
let configFile = home.appendingPathComponent(".askhuman/config.json")

func exists(_ url: URL) -> Bool { (try? files.attributesOfItem(atPath: url.path)) != nil }
func mkdir(_ url: URL) throws { try files.createDirectory(at: url, withIntermediateDirectories: true) }
func hash(_ url: URL) throws -> String { SHA256.hash(data: try Data(contentsOf: url)).map { String(format: "%02x", $0) }.joined() }
func readJSON(_ url: URL) throws -> [String: Any] {
    guard let value = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any] else {
        throw Failure(message: "JSON 必须是对象：\(url.path)")
    }
    return value
}
func writeJSON(_ value: [String: Any], to url: URL) throws {
    try mkdir(url.deletingLastPathComponent())
    let permissions = (try? files.attributesOfItem(atPath: url.path)[.posixPermissions]) ?? 0o600
    var data = try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .fragmentsAllowed])
    data.append(0x0a)
    try data.write(to: url, options: .atomic)
    try files.setAttributes([.posixPermissions: permissions], ofItemAtPath: url.path)
}
func run(_ executable: String, _ parameters: [String]) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = parameters
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { throw Failure(message: "验证失败：\(executable) \(parameters.joined(separator: " "))") }
}
func regularFiles(_ root: URL) throws -> [URL] {
    guard let enumerator = files.enumerator(atPath: root.path) else {
        throw Failure(message: "无法读取目录：\(root.path)")
    }
    var result: [URL] = []
    for case let relative as String in enumerator {
        let url = root.appendingPathComponent(relative)
        if url.lastPathComponent == ".DS_Store" || url.lastPathComponent.hasPrefix("._") { continue }
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        if values.isSymbolicLink == true { throw Failure(message: "安装包不应含符号链接：\(url.path)") }
        if values.isRegularFile == true { result.append(url) }
    }
    return result.sorted { $0.path < $1.path }
}
func treeHash(_ root: URL) throws -> String {
    var content = Data()
    for url in try regularFiles(root) {
        content.append(Data((String(url.path.dropFirst(root.path.count + 1)) + "\0" + (try hash(url)) + "\n").utf8))
    }
    return SHA256.hash(data: content).map { String(format: "%02x", $0) }.joined()
}
func validate() throws {
    guard ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 13 else { throw Failure(message: "需要 macOS 13 或更新版本") }
    let checksums = try readJSON(package.appendingPathComponent("checksums.json"))
    let required = ["theme.json", "payload/AskHuman", "payload/AskHuman.app/Contents/MacOS/AskHumanLauncher", "payload/AskHuman.app/Contents/Info.plist"]
    for name in required where checksums[name] == nil { throw Failure(message: "安装包清单缺少 \(name)") }
    let actual = try regularFiles(package).filter { $0.lastPathComponent != "checksums.json" }.map { String($0.path.dropFirst(package.path.count + 1)) }
    guard Set(actual) == Set(checksums.keys) else { throw Failure(message: "安装包文件列表不匹配；请重新解压原始压缩包") }
    for (name, expected) in checksums {
        guard !name.hasPrefix("/"), !name.split(separator: "/").contains(".."), let expected = expected as? String else { throw Failure(message: "非法校验清单") }
        guard try hash(package.appendingPathComponent(name)) == expected else { throw Failure(message: "文件校验失败：\(name)") }
    }
    let theme = try readJSON(package.appendingPathComponent("theme.json"))
    guard theme["id"] as? String == "spirit-night", theme["schemaVersion"] as? Int == 1 else { throw Failure(message: "不支持的主题清单") }
    try run("/usr/bin/codesign", ["--verify", "--strict", package.appendingPathComponent("payload/AskHuman").path])
    try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", package.appendingPathComponent("payload/AskHuman.app").path])
}
func replace(_ source: URL, _ target: URL) throws {
    try mkdir(target.deletingLastPathComponent())
    let stage = target.deletingLastPathComponent().appendingPathComponent(".spirit-stage-" + UUID().uuidString)
    try files.copyItem(at: source, to: stage)
    defer { try? files.removeItem(at: stage) }
    var isDirectory: ObjCBool = false
    if files.fileExists(atPath: target.path, isDirectory: &isDirectory), isDirectory.boolValue { try files.removeItem(at: target) }
    guard Darwin.rename(stage.path, target.path) == 0 else { throw Failure(message: "无法替换 \(target.path)：\(String(cString: strerror(errno)))") }
}
func ensureLauncherClosed() throws {
    if NSWorkspace.shared.runningApplications.contains(where: { $0.bundleURL?.standardizedFileURL.resolvingSymlinksInPath() == application.resolvingSymlinksInPath() }) {
        throw Failure(message: "请先退出现有黑猫启动器，再安装或卸载；无需停止 AskHuman 后台服务。")
    }
}
func restore(_ state: [String: Any], checkChanges: Bool) throws {
    guard state["schemaVersion"] as? Int == 1,
          state["hadBinary"] is Bool, state["hadApplication"] is Bool,
          state["hadConfig"] is Bool, state["hadGeneral"] is Bool else { throw Failure(message: "安装记录损坏，未执行回退") }
    let restoredConfig = exists(configFile) ? try readJSON(configFile) : nil
    if let general = restoredConfig?["general"], !(general is [String: Any]) { throw Failure(message: "当前 general 配置格式异常，未执行回退") }
    for (name, key) in [("AskHuman", "hadBinary"), ("AskHuman.app", "hadApplication")] {
        if state[key] as? Bool == true && !exists(backup.appendingPathComponent(name)) { throw Failure(message: "备份缺失，未执行回退：\(name)") }
    }
    if checkChanges {
        if exists(binary), try hash(binary) != state["installedBinarySHA256"] as? String { throw Failure(message: "AskHuman 已被其他更新替换；为避免覆盖新版本，停止卸载。备份保留在 \(backup.path)") }
        if exists(application), try treeHash(application) != state["installedApplicationSHA256"] as? String { throw Failure(message: "启动器已被修改，停止卸载；请保留备份并手工处理。") }
    }
    for (target, name, key) in [(binary, "AskHuman", "hadBinary"), (application, "AskHuman.app", "hadApplication")] {
        if state[key] as? Bool == true { try replace(backup.appendingPathComponent(name), target) }
        else if exists(target) { try files.removeItem(at: target) }
    }
    if var config = restoredConfig {
        if var general = config["general"] as? [String: Any], general["popupTheme"] as? String == "spirit" {
            if let previous = state["previousPopupTheme"] { general["popupTheme"] = previous }
            else { general.removeValue(forKey: "popupTheme") }
            if general.isEmpty && state["hadGeneral"] as? Bool != true { config.removeValue(forKey: "general") }
            else { config["general"] = general }
            if config.isEmpty && state["hadConfig"] as? Bool != true { try files.removeItem(at: configFile) }
            else { try writeJSON(config, to: configFile) }
        }
    }
}
func install() throws {
    try validate()
    try ensureLauncherClosed()
    guard !exists(directory) else { throw Failure(message: "已有安装记录或备份：\(directory.path)。请先卸载；不覆盖原有备份。") }
    let config = exists(configFile) ? try readJSON(configFile) : [:]
    if config["general"] != nil && !(config["general"] is [String: Any]) { throw Failure(message: "general 配置格式不正确，未修改任何文件") }
    let general = config["general"] as? [String: Any] ?? [:]
    var state: [String: Any] = ["schemaVersion": 1, "hadBinary": exists(binary), "hadApplication": exists(application), "hadConfig": exists(configFile), "hadGeneral": config["general"] != nil, "installedBinarySHA256": try hash(package.appendingPathComponent("payload/AskHuman")), "installedApplicationSHA256": try treeHash(package.appendingPathComponent("payload/AskHuman.app"))]
    state["previousPopupTheme"] = general["popupTheme"]
    try mkdir(directory.deletingLastPathComponent())
    try files.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    try mkdir(backup)
    do {
        for (source, name) in [(binary, "AskHuman"), (application, "AskHuman.app"), (configFile, "config-before.json")] where exists(source) {
            try files.copyItem(at: source, to: backup.appendingPathComponent(name))
        }
    } catch {
        try? files.removeItem(at: directory)
        throw error
    }
    state["status"] = "prepared"
    try writeJSON(state, to: stateFile)
    do {
        try replace(package.appendingPathComponent("payload/AskHuman"), binary)
        try replace(package.appendingPathComponent("payload/AskHuman.app"), application)
        var latest = exists(configFile) ? try readJSON(configFile) : [:]
        if latest["general"] != nil && !(latest["general"] is [String: Any]) { throw Failure(message: "general 配置在安装期间改变，停止安装并回退") }
        var latestGeneral = latest["general"] as? [String: Any] ?? [:]
        latestGeneral["popupTheme"] = "spirit"
        latest["general"] = latestGeneral
        try writeJSON(latest, to: configFile)
        state["status"] = "installed"
        try writeJSON(state, to: stateFile)
    } catch {
        do {
            try restore(state, checkChanges: false)
            state["status"] = "rolledBack"
            try writeJSON(state, to: stateFile)
        } catch {
            fputs("自动回退未完成，原件保存在 \(backup.path)\n", stderr)
        }
        throw error
    }
    print("已安装灵能夜幕与五档黑猫启动器。\n程序：\(binary.path)\n启动器：\(application.path)\n备份：\(backup.path)\n请手动打开启动器；可自行将它固定到 Dock。安装器不修改登录项、Dock、PATH 或 Agent 配置。")
}

do {
    var index = 1
    while index < arguments.count {
        guard ["--home", "--package"].contains(arguments[index]), index + 1 < arguments.count,
              !arguments[index + 1].hasPrefix("--") else { throw Failure(message: "非法或缺少参数值；未修改任何文件") }
        index += 2
    }
    guard home.path != "/" else { throw Failure(message: "不允许将系统根目录作为用户目录") }
    switch arguments.first {
    case "seal":
        var checksums: [String: Any] = [:]
        for url in try regularFiles(package) where url.lastPathComponent != "checksums.json" {
            checksums[String(url.path.dropFirst(package.path.count + 1))] = try hash(url)
        }
        try writeJSON(checksums, to: package.appendingPathComponent("checksums.json"))
        print("sealed \(checksums.count) files")
    case "verify":
        try validate()
        print("package verified")
    case "install": try install()
    case "uninstall":
        try ensureLauncherClosed()
        let state = try readJSON(stateFile)
        guard state["status"] as? String == "installed" else { throw Failure(message: "不是可卸载的完整安装状态；备份仍保留，请按说明手工恢复") }
        try restore(state, checkChanges: true)
        var updated = state
        updated["status"] = "uninstalled"
        try writeJSON(updated, to: stateFile)
        print("已恢复原程序和启动器，仅还原主题字段，保留其他配置改动。备份保留在 \(backup.path)。再次安装前请先将整个安装记录目录移到别处保存。")
    default:
        print("ThemeInstaller install|uninstall|verify [--package <folder>] [--home <target-home>]\n默认只操作当前用户；--home 用于隔离测试或明确指定目标用户目录。")
    }
} catch {
    fputs("灵能夜幕：\(error.localizedDescription)\n", stderr)
    exit(1)
}
