// front: bring the Retold game window to the front.
//
// macOS only lets the *active* app hand focus to another one. The launcher app is active
// right after the user opens it, but the game window only shows up 10-30 s later, started
// by Steam inside Wine, and would otherwise open behind everything (or on another Space).
// So the launcher stays alive as this helper, waits for the game's window, then yields
// its activation to the game and exits.
//
//   front --wait <seconds>   wait for the game to appear, then activate it
//   front --pid <pid>        activate an already running game
//   --root <folder>          the install folder (default ~/Games/Retold)
import AppKit
import Darwin

let args = CommandLine.arguments
var waitSecs = 240.0
var fixedPid: pid_t? = nil
if let i = args.firstIndex(of: "--wait"), i + 1 < args.count { waitSecs = Double(args[i + 1]) ?? 240 }
if let i = args.firstIndex(of: "--pid"), i + 1 < args.count { fixedPid = pid_t(args[i + 1]) }
var root = NSString(string: "~/Games/Retold").expandingTildeInPath
if let i = args.firstIndex(of: "--root"), i + 1 < args.count { root = args[i + 1] }
let lock = root + "/.launching"

func log(_ s: String) {
    let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm:ss"
    let line = "\(f.string(from: Date())) front: \(s)\n"
    if let h = FileHandle(forWritingAtPath: root + "/launcher.log") { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); h.closeFile() }
}

// pid of our engine's AoMRT_s.exe (never another Wine's copy)
func gamePid() -> pid_t? {
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/ps"); p.arguments = ["-axo", "pid=,comm="]
    let pipe = Pipe(); p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return nil }
    let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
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
    for w in l where (w[kCGWindowOwnerPID as String] as? Int).map({ pid_t($0) }) == pid && (w[kCGWindowLayer as String] as? Int) == 0 {
        if let b = w[kCGWindowBounds as String] as? [String: Any], let ww = b["Width"] as? Double, let hh = b["Height"] as? Double, ww >= 640, hh >= 400 { return true }
    }
    return false
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let start = Date()
var windowSeen: Date? = nil
var tries = 0
var sawLock = FileManager.default.fileExists(atPath: lock)

func finish(_ why: String) -> Never { log(why); exit(0) }

Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
    let elapsed = Date().timeIntervalSince(start)
    guard let pid = fixedPid ?? gamePid() else {
        if fixedPid == nil {
            // the watcher removes the lock when it gives up (Steam died, game never started)
            let l = FileManager.default.fileExists(atPath: lock)
            if l { sawLock = true } else if sawLock || elapsed > 20 { finish("launch ended without a game process after \(Int(elapsed)) s") }
        }
        if elapsed > waitSecs { finish("gave up waiting for the game after \(Int(elapsed)) s") }
        return
    }
    guard let game = NSRunningApplication(processIdentifier: pid), game.isFinishedLaunching, hasGameWindow(pid) else {
        if elapsed > waitSecs { finish("game pid \(pid) never showed a window") }
        return
    }
    if windowSeen == nil { windowSeen = Date(); log("game window is up (pid \(pid), \(Int(elapsed)) s); launcher active=\(NSRunningApplication.current.isActive)") }
    if game.isActive { finish("game is frontmost after \(tries) request(s)") }
    if Date().timeIntervalSince(windowSeen!) > 20 { finish("could not bring the game to the front (another app kept focus); click the wine icon in the Dock") }
    tries += 1
    if game.isHidden { game.unhide() }
    app.yieldActivation(to: game)
    game.activate(from: NSRunningApplication.current, options: [.activateAllWindows])
}
app.run()
