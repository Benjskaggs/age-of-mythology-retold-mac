// notch: keep the game out from under the MacBook camera notch.
//
// On a MacBook with a notch, macOS offers two shapes of every screen size: a tall one that runs up
// both sides of the camera, and a slightly shorter one that starts below it. In the short one the
// strip next to the camera stays black and nothing can end up behind it. This helper switches the
// built-in screen to the short shape while the game runs. Wine and the game simply see a normal
// screen, so mouse clicks stay right and nothing has to be loaded into the game.
//
// The switch belongs to this process: macOS puts the old screen mode back as soon as it exits,
// even if it crashes or is killed.
//
//   notch --watch <pid>   switch, and stay until process <pid> (the launcher) is gone
//   notch --list          only say what it would do
import AppKit
import Darwin

setvbuf(stdout, nil, _IONBF, 0)
func say(_ s: String) {
    let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm:ss"
    print("\(f.string(from: Date())) notch: \(s)")
}
func text(_ m: CGDisplayMode) -> String { "\(m.width)x\(m.height) at \(Int(m.refreshRate.rounded())) Hz" }

let args = CommandLine.arguments
let display = CGMainDisplayID()
guard CGDisplayIsBuiltin(display) != 0,
      let screen = NSScreen.screens.first(where: { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) == display }),
      screen.safeAreaInsets.top > 0,
      let now = CGDisplayCopyDisplayMode(display) else {
    say("the main screen has no notch in use, nothing to do"); exit(0)
}

// Shapes that fit below the camera (but not much flatter), as close as possible to the current size,
// with the same sharpness and refresh rate.
let minShape = Double(now.width) / (Double(now.height) - Double(screen.safeAreaInsets.top))
let sharp = Double(now.pixelWidth) / Double(now.width)
let all = CGDisplayCopyAllDisplayModes(display, [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary) as? [CGDisplayMode] ?? []
let fitting = all.filter {
    let shape = Double($0.width) / Double($0.height)
    return $0.isUsableForDesktopGUI() && shape >= minShape && shape <= 1.62
        && abs($0.refreshRate - now.refreshRate) < 0.5
        && abs(Double($0.pixelWidth) / Double($0.width) - sharp) < 0.01
}
guard let best = fitting.min(by: { abs($0.width - now.width) < abs($1.width - now.width) }) else {
    say("found no screen mode that fits below the camera; leaving \(text(now))"); exit(0)
}
if args.contains("--list") { say("would switch \(text(now)) to \(text(best))"); exit(0) }
guard let i = args.firstIndex(of: "--watch"), i + 1 < args.count, let watched = pid_t(args[i + 1]) else {
    say("usage: notch --watch <pid> | --list"); exit(2)
}

var config: CGDisplayConfigRef?
guard CGBeginDisplayConfiguration(&config) == .success else { say("could not start the screen change"); exit(1) }
let set = CGConfigureDisplayWithDisplayMode(config, display, best, nil)
let done = set == .success ? CGCompleteDisplayConfiguration(config, .forAppOnly) : set
if set != .success { CGCancelDisplayConfiguration(config) }
guard done == .success else { say("macOS refused the screen change (error \(done.rawValue))"); exit(1) }
say("switched \(text(now)) to \(text(best)) while the game runs")

while kill(watched, 0) == 0 { sleep(1) }
say("launcher is gone, putting the screen back")
