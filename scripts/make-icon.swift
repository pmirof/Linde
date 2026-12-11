import AppKit
import ImageIO
import UniformTypeIdentifiers

let source = URL(fileURLWithPath: CommandLine.arguments[1])
let destination = URL(fileURLWithPath: CommandLine.arguments[2])
let original = try Data(contentsOf: source)
guard let imageSource = CGImageSourceCreateWithData(original as CFData, nil),
      CGImageSourceGetType(imageSource) == UTType.png.identifier as CFString,
      let icon = CGImageSourceCreateImageAtIndex(imageSource, 0, nil),
      icon.width == icon.height else {
    fatalError("El icono de Linde debe ser un PNG cuadrado.")
}

func render(size: Int) -> Data? {
    if size == icon.width {
        return original
    }
    guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(
            data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
          ) else { return nil }
    context.interpolationQuality = .high
    context.draw(icon, in: CGRect(x: 0, y: 0, width: size, height: size))
    guard let resized = context.makeImage() else { return nil }
    return NSBitmapImageRep(cgImage: resized).representation(using: .png, properties: [:])
}

func segment(_ type: String, data: Data) -> Data {
    var segment = Data(type.utf8)
    var length = UInt32(data.count + 8).bigEndian
    withUnsafeBytes(of: &length) { segment.append(contentsOf: $0) }
    segment.append(data)
    return segment
}

let sizes = [
    ("icp4", 16), ("icp5", 32), ("ic07", 128), ("ic08", 256), ("ic09", 512),
    ("ic11", 32), ("ic12", 64), ("ic13", 256), ("ic14", 512), ("ic10", 1024)
]
var icons = Data()
for (type, size) in sizes {
    guard let png = render(size: size) else {
        fatalError("No se pudo dibujar el icono de \(size) píxeles.")
    }
    icons.append(segment(type, data: png))
}
try segment("icns", data: icons).write(to: destination)
