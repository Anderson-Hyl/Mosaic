import SwiftUI

#if canImport(AppKit)
  import AppKit
#endif
#if canImport(UIKit)
  import UIKit
#endif

/// Linear sRGB token shared by SwiftUI surfaces and the paper WKWebView.
struct ThemeColor: Hashable, Sendable, Codable {
  var red: Double
  var green: Double
  var blue: Double
  var opacity: Double

  init(red: Double, green: Double, blue: Double, opacity: Double = 1) {
    self.red = red
    self.green = green
    self.blue = blue
    self.opacity = opacity
  }

  init(hex: UInt32, opacity: Double = 1) {
    red = Double((hex >> 16) & 0xFF) / 255
    green = Double((hex >> 8) & 0xFF) / 255
    blue = Double(hex & 0xFF) / 255
    self.opacity = opacity
  }

  var color: Color {
    Color(red: red, green: green, blue: blue, opacity: opacity)
  }

  /// `#rrggbb` or `#rrggbbaa` for CSS / CodeMirror.
  var cssHex: String {
    let r = Int((red * 255).rounded())
    let g = Int((green * 255).rounded())
    let b = Int((blue * 255).rounded())
    if opacity >= 0.999 {
      return String(format: "#%02x%02x%02x", r, g, b)
    }
    let a = Int((opacity * 255).rounded())
    return String(format: "#%02x%02x%02x%02x", r, g, b, a)
  }

  func opacity(_ value: Double) -> ThemeColor {
    ThemeColor(red: red, green: green, blue: blue, opacity: value)
  }

  #if canImport(AppKit)
    var nsColor: NSColor {
      NSColor(srgbRed: red, green: green, blue: blue, alpha: opacity)
    }
  #endif

  #if canImport(UIKit)
    var uiColor: UIColor {
      UIColor(red: red, green: green, blue: blue, alpha: opacity)
    }
  #endif
}
