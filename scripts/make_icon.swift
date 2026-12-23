// Builds the Retold launcher icon from Steam's cached library art: a macOS-style rounded
// tile with a crop of the hero art and the game logo on top. Usage: swift make_icon.swift hero.jpg logo.png out.png
import AppKit

let args = CommandLine.arguments
let hero = NSImage(contentsOfFile: args[1])!.cgImage(forProposedRect: nil, context: nil, hints: nil)!
let logo = NSImage(contentsOfFile: args[2])!.cgImage(forProposedRect: nil, context: nil, hints: nil)!
let S = 1024, inset: CGFloat = 100, tile = CGFloat(S) - 2 * inset
let ctx = CGContext(data: nil, width: S, height: S, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.interpolationQuality = .high
let rect = CGRect(x: inset, y: inset, width: tile, height: tile)
let path = CGPath(roundedRect: rect, cornerWidth: tile * 0.225, cornerHeight: tile * 0.225, transform: nil)

// soft drop shadow under the tile
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 28, color: NSColor.black.withAlphaComponent(0.45).cgColor)
ctx.addPath(path); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(path); ctx.clip()
// background: square crop of the hero art around the right-hand pillars and meteors
let h = CGFloat(hero.height)
let crop = hero.cropping(to: CGRect(x: CGFloat(hero.width) - h - 80, y: 0, width: h, height: h))!
ctx.draw(crop, in: rect)
// darken the lower half so the logo reads
let grad = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                      colors: [NSColor.black.withAlphaComponent(0.75).cgColor, NSColor.black.withAlphaComponent(0.0).cgColor] as CFArray,
                      locations: [0, 1])!
ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: inset), end: CGPoint(x: 0, y: inset + tile * 0.75), options: [])
// logo, trimmed of its transparent margins, across the lower middle
let lw = tile * 0.92, lh = lw * CGFloat(logo.height) / CGFloat(logo.width)
ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 14, color: NSColor.black.withAlphaComponent(0.8).cgColor)
ctx.draw(logo, in: CGRect(x: inset + (tile - lw) / 2, y: inset + tile * 0.06, width: lw, height: lh))
ctx.restoreGState()

// thin inner highlight on the rim
ctx.addPath(path); ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.18).cgColor); ctx.setLineWidth(3); ctx.strokePath()

let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[3]))
