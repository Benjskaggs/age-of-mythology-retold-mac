// The "Age of Mythology Retold" app: starts the game and stays in the Dock for it.
//
// The game runs inside Wine, which is a different program to macOS, so it used to get a second Dock
// icon. fix/one_icon.m keeps the game out of the Dock, and this app stands in for it: it starts the
// launcher script, hands focus to the game window, brings the game forward when its icon is clicked,
// passes Quit on to the game, and closes when the game does.
import AppKit
import Darwin

let root = (Bundle.main.object(forInfoDictionaryKey: "RetoldRoot") as? String) ?? NSString(string: "~/Games/Retold").expandingTildeInPath
let lock = root + "/.launching"

func log(_ s: String) {
    let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm:ss"
    let line = "\(f.string(from: Date())) app: \(s)\n"
    if let h = FileHandle(forWritingAtPath: root + "/launcher.log") { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); h.closeFile() }
}

@discardableResult func script(_ args: [String]) -> Process? {
    let p = Process(); p.executableURL = URL(fileURLWithPath: root + "/launch-retold.sh"); p.arguments = args
    var env = ProcessInfo.processInfo.environment
    env["RETOLD_NOFRONT"] = "1"      // this app does what fix/front does
    env["RETOLD_ONE_ICON"] = "1"     // tells the launcher to load fix/one_icon.dylib
    p.environment = env
    p.standardInput = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
    do { try p.run(); return p } catch { log("could not run the launcher: \(error.localizedDescription)"); return nil }
}

// pid of this install's AoMRT_s.exe
func gamePid() -> pid_t? {
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/ps"); p.arguments = ["-axo", "pid=,comm="]
    let pipe = Pipe(); p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return nil }
    let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    p.waitUntilExit()
    for l in out.split(separator: "\n") where l.hasSuffix("AoMRT_s.exe") {
        guard let pid = pid_t(l.trimmingCharacters(in: .whitespaces).split(separator: " ").first ?? "") else { continue }
        var buf = [CChar](repeating: 0, count: 4096)
        if proc_pidpath(pid, &buf, UInt32(buf.count)) > 0, String(cString: buf).contains(root + "/engine/") { return pid }
    }
    return nil
}

func hasGameWindow(_ pid: pid_t) -> Bool {
    guard let l = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else { return false }
    return l.contains { w in
        guard (w[kCGWindowOwnerPID as String] as? Int) == Int(pid), let b = w[kCGWindowBounds as String] as? [String: Any],
              let width = b["Width"] as? Double, let height = b["Height"] as? Double else { return false }
        return width >= 640 && height >= 400
    }
}

final class App: NSObject, NSApplicationDelegate {
    let start = Date()
    var pid: pid_t = 0
    var sawLock = false, windowUp = false, quitting: Date?
    var focusUntil = Date.distantPast      // keep asking for focus until then

    func applicationDidFinishLaunching(_ n: Notification) {
        guard script([]) != nil else {
            let a = NSAlert(); a.messageText = "Age of Mythology Retold"; a.informativeText = "The launcher is missing: \(root)/launch-retold.sh"; a.runModal()
            NSApp.terminate(nil); return
        }
        let t = Timer(timeInterval: 0.5, repeats: true) { [unowned self] _ in tick() }
        RunLoop.main.add(t, forMode: .common); RunLoop.main.add(t, forMode: .modalPanel)
    }

    func tick() {
        if pid == 0 {
            if let p = gamePid() { pid = p; return }
            // the launcher's watcher removes the lock when it gives up; it shows its own message
            let waited = Date().timeIntervalSince(start)
            if FileManager.default.fileExists(atPath: lock) { sawLock = true }
            else if sawLock || waited > 20 { end("no game process after \(Int(waited)) s") }
            if waited > 240 { end("gave up waiting for the game") }
            return
        }
        guard kill(pid, 0) == 0 || errno == EPERM else { end("game closed"); return }
        if let q = quitting, Date().timeIntervalSince(q) > 20 { quitting = nil; NSApp.reply(toApplicationShouldTerminate: false) }
        if !windowUp, hasGameWindow(pid) {
            windowUp = true; focusUntil = Date().addingTimeInterval(20); log("game window is up (pid \(pid))")
        }
        if windowUp, Date() < focusUntil { showGame() }
    }

    func showGame() {
        guard let game = NSRunningApplication(processIdentifier: pid) else { return }
        if game.isActive { focusUntil = .distantPast; return }
        if game.isHidden { game.unhide() }
        NSApp.yieldActivation(to: game)
        game.activate(from: .current, options: [.activateAllWindows])
    }

    func end(_ why: String) {
        log(why)
        if quitting != nil { NSApp.reply(toApplicationShouldTerminate: true) } else { exit(0) }
    }

    // clicking the Dock icon, or choosing the app with Command-Tab, goes to the game
    func toGame() { if windowUp, quitting == nil { focusUntil = Date().addingTimeInterval(3); showGame() } }
    func applicationDidBecomeActive(_ n: Notification) { toGame() }
    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows v: Bool) -> Bool { toGame(); return false }

    // Quit: ask the game to quit and leave when it has; while still starting, stop everything
    func applicationShouldTerminate(_ a: NSApplication) -> NSApplication.TerminateReply {
        if quitting != nil { return .terminateLater }
        if pid != 0, let game = NSRunningApplication(processIdentifier: pid), !game.isTerminated {
            quitting = Date(); log("asked the game to quit"); game.terminate(); return .terminateLater
        }
        if sawLock { log("cancelled while starting"); script(["stop"])?.waitUntilExit() }
        return .terminateNow
    }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
let menu = NSMenu(), item = NSMenuItem(), sub = NSMenu()
sub.addItem(withTitle: "Quit Age of Mythology Retold", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
item.submenu = sub; menu.addItem(item); app.mainMenu = menu
app.run()
