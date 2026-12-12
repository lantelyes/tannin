import CoreGraphics
import Foundation

/// Limit the automatic Vulkan profile to the fullscreen height in an existing RDR2 file.
public enum RDR2VideoSetting: String, Codable, Sendable {
  case screenHeight
}

struct RDR2Video {
  private static let path =
    "users/steamuser/Documents/Rockstar Games/Red Dead Redemption 2/Settings/system.xml"

  private let file: URL
  private let text: String
  private let video: XMLElement

  init?(drive: URL) throws {
    guard let file = try? ProfileRuntime.contained(Self.path, in: drive),
      FileManager.default.fileExists(atPath: file.path)
    else { return nil }
    let data = try Data(contentsOf: file)
    // RDR2 writes plain UTF-8. Leave incomplete and nonstandard files alone.
    guard let text = String(data: data, encoding: .utf8), !text.contains("<!"),
      let xml = try? XMLDocument(data: data, options: .nodeLoadExternalEntitiesNever),
      let root = xml.rootElement(), root.name == "rage__fwuiSystemSettingsCollection",
      root.elements(forName: "video").count == 1,
      let video = root.elements(forName: "video").first
    else { return nil }
    self.file = file
    self.text = text
    self.video = video
  }

  private func number(_ name: String) -> Int? {
    let elements = video.elements(forName: name)
    guard elements.count == 1, let raw = elements.first?.attribute(forName: "value")?.stringValue
    else { return nil }
    return Int(raw)
  }

  /// Requested by the saved game settings. This file cannot confirm macOS window coverage.
  var requestedDisplay: String? {
    guard let mode = number("windowed"), (0...2).contains(mode),
      let width = number("screenWidth"), width > 0,
      let height = number("screenHeight"), height > 0
    else { return nil }
    let description = mode == 0 ? "Fullscreen" : "Windowed or borderless"
    return "\(description) · \(width) × \(height)"
  }

  /// Wine uses points unless the bridge enables Retina before starting the prefix.
  /// On a notched display, the 16:10 mode can leave the Dock above the game.
  func fullscreenHeight(panel: CGSize?) -> Int? {
    guard let panel, number("windowed") == 0, number("outputIndex") == 0,
      let width = number("screenWidth"), width == Int(panel.width),
      let height = number("screenHeight"), height > 0, height <= Int(panel.height),
      height == Int(panel.height) || height * 16 == width * 10
    else { return nil }
    return Int(panel.height)
  }

  static var builtInRetinaPanel: CGSize? {
    let display = CGMainDisplayID()
    guard CGDisplayIsBuiltin(display) != 0, let mode = CGDisplayCopyDisplayMode(display),
      mode.pixelWidth == 2 * mode.width, mode.pixelHeight == 2 * mode.height
    else { return nil }
    return CGSize(width: mode.pixelWidth, height: mode.pixelHeight)
  }

  // Keep the ledger scoped to a single value, so unrelated game edits survive rollback.
  private func field(_ setting: RDR2VideoSetting) -> Range<String.Index>? {
    let name = setting.rawValue
    guard let value = number(name), value >= 0,
      text.components(separatedBy: "<" + name + " ").count == 2,
      let tag = text.range(of: "<\(name) value=\"\(value)\" />")
    else { return nil }
    return text.range(of: String(value), range: tag)
  }

  func current(_ setting: RDR2VideoSetting) -> Data? {
    guard let range = field(setting) else { return nil }
    return Data(text[range].utf8)
  }

  func replace(_ setting: RDR2VideoSetting, with data: Data) throws {
    let replacement = String(decoding: data, as: UTF8.self)
    guard let range = field(setting), UInt32(replacement) != nil,
      try Data(contentsOf: file) == Data(text.utf8)
    else { throw ProfileError("RDR2 video settings changed during launch.") }
    let result = text.replacingCharacters(in: range, with: replacement)
    try ProfileAuthoring.write(Data(result.utf8), to: file)
  }
}
