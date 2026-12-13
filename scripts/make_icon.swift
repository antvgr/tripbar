import AppKit

// Génère un PNG 1024×1024 pour l'icône de l'app : squircle bleu nuit portant une « barre de
// trajet » (départ, position, arrivée), écho de la pastille de la barre de menus.
// Volontairement sans couleur de compagnie : l'app couvre plusieurs réseaux.
// Sortie : chemin passé en argument.

let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"

func color(_ hex: Int) -> NSColor {
    NSColor(red: CGFloat((hex >> 16) & 255) / 255,
            green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255,
            alpha: 1)
}

func pill(from x0: CGFloat, to x1: CGFloat, y: CGFloat, height: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: NSRect(x: x0, y: y - height / 2, width: x1 - x0, height: height),
                 xRadius: height / 2, yRadius: height / 2)
}

func disc(x: CGFloat, y: CGFloat, diameter: CGFloat) -> NSBezierPath {
    NSBezierPath(ovalIn: NSRect(x: x - diameter / 2, y: y - diameter / 2, width: diameter, height: diameter))
}

let nightTop = color(0x1E3A5F)
let nightBottom = color(0x0B1B33)
let accent = color(0x38D6A6)

let size: CGFloat = 1024
let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()

// Squircle légèrement encastré (comme les icônes macOS Big Sur+).
let inset = size * 0.085
let rect = NSRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
let radius = rect.width * 0.2237
let squircle = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
NSGradient(colors: [nightTop, nightBottom])?.draw(in: squircle, angle: -90)

let startX = rect.minX + rect.width * 0.2
let endX = rect.maxX - rect.width * 0.2
let y = rect.midY
let thickness = rect.height * 0.085
let currentX = startX + (endX - startX) * 0.52

NSColor.white.withAlphaComponent(0.28).set()
pill(from: startX, to: endX, y: y, height: thickness).fill()
accent.set()
pill(from: startX, to: currentX, y: y, height: thickness).fill()

// Départ plein, arrivée en anneau : le trajet n'est pas terminé.
NSColor.white.set()
disc(x: startX, y: y, diameter: thickness * 1.6).fill()
let arrival = disc(x: endX, y: y, diameter: thickness * 1.6)
nightBottom.set()
arrival.fill()
NSColor.white.set()
arrival.lineWidth = thickness * 0.5
arrival.stroke()

disc(x: currentX, y: y, diameter: thickness * 2.2).fill()
accent.set()
disc(x: currentX, y: y, diameter: thickness * 1.1).fill()

image.unlockFocus()

guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write("Échec de la génération PNG\n".data(using: .utf8)!)
    exit(1)
}
do {
    try png.write(to: URL(fileURLWithPath: outPath))
    print("Icône écrite : \(outPath)")
} catch {
    FileHandle.standardError.write("Échec d'écriture : \(error)\n".data(using: .utf8)!)
    exit(1)
}
