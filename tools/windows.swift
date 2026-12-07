import CoreGraphics
import Foundation

// Lists the windows an app has on screen: "usage: swift tools/windows.swift <owner name>"
let owner = CommandLine.arguments[1]
let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
for window in list where (window[kCGWindowOwnerName as String] as? String) == owner {
    let number = window[kCGWindowNumber as String] as? Int ?? 0
    let layer = window[kCGWindowLayer as String] as? Int ?? 0
    let bounds = window[kCGWindowBounds as String] as? [String: Any] ?? [:]
    let onScreen = window[kCGWindowIsOnscreen as String] as? Bool ?? false
    print("\(number) layer \(layer) onscreen \(onScreen) bounds \(bounds)")
}
