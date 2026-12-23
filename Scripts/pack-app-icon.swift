import Foundation

// Build a multi-resolution .icns from the same PNG slots used by AppIcon.xcassets.
let slots = [
    ("icp4", "icon_16x16.png"),
    ("ic11", "icon_16x16@2x.png"),
    ("icp5", "icon_32x32.png"),
    ("ic12", "icon_32x32@2x.png"),
    ("ic07", "icon_128x128.png"),
    ("ic13", "icon_128x128@2x.png"),
    ("ic08", "icon_256x256.png"),
    ("ic14", "icon_256x256@2x.png"),
    ("ic09", "icon_512x512.png"),
    ("ic10", "icon_512x512@2x.png")
]

func header(_ type: String, payloadLength: Int) -> Data {
    var size = UInt32(payloadLength + 8).bigEndian
    var data = Data(type.utf8)
    withUnsafeBytes(of: &size) { data.append(contentsOf: $0) }
    return data
}

let iconSet = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let output = URL(fileURLWithPath: CommandLine.arguments[2])
var icons = Data()
for (type, filename) in slots {
    let image = try Data(contentsOf: iconSet.appending(path: filename))
    icons.append(header(type, payloadLength: image.count))
    icons.append(image)
}
var icon = header("icns", payloadLength: icons.count)
icon.append(icons)
try icon.write(to: output, options: .atomic)
