// Makes the launcher icon from the game's own icon, read out of your installed AoMRT_s.exe.
// Usage: swift make_icon.swift AoMRT_s.exe out.png
import AppKit

let args = CommandLine.arguments
func fail(_ s: String) -> Never { FileHandle.standardError.write("make_icon: \(s)\n".data(using: .utf8)!); exit(1) }
guard args.count == 3, let d = try? Data(contentsOf: URL(fileURLWithPath: args[1]), options: .alwaysMapped), d.count > 0x1000 else { fail("cannot read the game's exe") }

func u16(_ o: Int) -> Int { guard o >= 0, o + 2 <= d.count else { fail("unexpected exe layout") }; return Int(d[o]) | Int(d[o + 1]) << 8 }
func u32(_ o: Int) -> Int { u16(o) | u16(o + 2) << 16 }

// Windows exe: section table, then the resource directory (type -> id -> language -> data)
let pe = u32(0x3c), sections = u16(pe + 6), table = pe + 24 + u16(pe + 20)
func offset(_ rva: Int) -> Int {
    for i in 0..<sections {
        let s = table + 40 * i, va = u32(s + 12)
        if rva >= va, rva < va + max(u32(s + 8), u32(s + 16)) { return u32(s + 20) + rva - va }
    }
    fail("unexpected exe layout")
}
let base = offset(u32(pe + 24 + 112 + 16))
func entries(_ dir: Int) -> [(id: Int, to: Int)] {
    (0..<(u16(dir + 12) + u16(dir + 14))).map { (u32(dir + 16 + 8 * $0), u32(dir + 20 + 8 * $0)) }
}
let folder = 0x8000_0000
guard let icons = entries(base).first(where: { $0.id == 3 }) else { fail("the exe has no icon") }   // 3 = RT_ICON
var best: CGImage?
for e in entries(base + (icons.to & ~folder)) {
    var to = e.to
    while to & folder != 0 { guard let next = entries(base + (to & ~folder)).first else { fail("unexpected exe layout") }; to = next.to }
    let start = offset(u32(base + to)), size = u32(base + to + 4)
    guard start + size <= d.count, let img = NSBitmapImageRep(data: d.subdata(in: start..<(start + size)))?.cgImage else { continue }
    if img.width > (best?.width ?? 0) { best = img }
}
guard let full = best else { fail("the exe has no usable icon") }
// without the gold frame around it
let frame = CGFloat(full.width) * 0.05
guard let icon = full.cropping(to: CGRect(x: 0, y: 0, width: full.width, height: full.height).insetBy(dx: frame, dy: frame).integral) else { fail("could not crop the icon") }

// the picture on a rounded macOS icon tile
let S = 1024, inset: CGFloat = 100, tile = CGFloat(S) - 2 * inset
let ctx = CGContext(data: nil, width: S, height: S, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.interpolationQuality = .high
let rect = CGRect(x: inset, y: inset, width: tile, height: tile)
ctx.addPath(CGPath(roundedRect: rect, cornerWidth: tile * 0.225, cornerHeight: tile * 0.225, transform: nil)); ctx.clip()
ctx.draw(icon, in: rect)
try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
