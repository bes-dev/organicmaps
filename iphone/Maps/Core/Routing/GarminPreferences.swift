#if OM_GARMIN || DEBUG
import Foundation

enum GarminSetting: String {
  case mode, profile, early, near, source, display, power, zoom, lead, strength, radius
  case finalTime = "final"
  case launch, auto, buzz, prepare, off, finish, adaptive, fallback, names, heading
  case autoZoom = "auto_zoom"
  case device, check, choose, alerts, appearance, energy, resend, save, reset, disconnect
  case test1, test2, test3, test4, test5
}

@objc(MWMGarminPreferences)
final class GarminPreferences: NSObject {
  private static let key = "GarminCompanionSettings"
  private let defaults: UserDefaults
  private var values: [String: Int]

  @objc override convenience init() { self.init(defaults: .standard) }

  init(defaults: UserDefaults) {
    self.defaults = defaults
    values = defaults.dictionary(forKey: Self.key) as? [String: Int] ?? [:]
  }

  subscript(_ key: GarminSetting) -> Int {
    if let value = values[key.rawValue] { return value }
    switch key {
    case .early: return 30
    case .near: return 8
    case .lead: return 18
    case .finalTime: return 5
    case .strength: return 100
    case .radius: return 50
    case .mode, .source, .display, .power, .zoom, .buzz, .prepare, .off, .finish, .adaptive, .names, .autoZoom, .auto: return 1
    default: return 0
    }
  }

  @objc var mode: Int { self[.mode] }
  @objc var power: Int { self[.power] }
  @objc var detailed: Bool { self[.source] == 2 }
  @objc var launch: Bool { self[.launch] != 0 }
  @objc var automatic: Bool { self[.auto] != 0 }
  @objc var adaptive: Bool { self[.adaptive] != 0 }
  @objc var names: Bool { self[.names] != 0 }
  @objc var early: Int32 { Int32(self[.early]) }
  @objc var near: Int32 { Int32(self[.near]) }
  @objc var lead: Int32 { Int32(self[.lead]) }
  @objc var finalSeconds: Int32 { Int32(self[.finalTime]) }

  @objc func packet(at timestamp: Int32) -> [NSNumber] {
    let flags: [GarminSetting] = [.buzz, .prepare, .off, .finish, .adaptive, .fallback, .names, .autoZoom, .heading]
    let mask = flags.enumerated().reduce(0) { $0 | (self[$1.element] << $1.offset) }
    return [6, Int(timestamp), mode, self[.early], self[.near], mask, self[.display], self[.source],
            self[.zoom], self[.radius], power, self[.strength], self[.lead], self[.finalTime]].map { NSNumber(value: Int32($0)) }
  }

  func range(for key: GarminSetting) -> ClosedRange<Int>? {
    switch key {
    case .early: return (self[.near] + 1) ... 1500
    case .near: return 1 ... (self[.early] - 1)
    case .lead: return (self[.finalTime] + 1) ... 120
    case .finalTime: return 1 ... (self[.lead] - 1)
    case .strength: return 10 ... 100
    case .radius: return 10 ... 250
    default: return nil
    }
  }

  func set(_ key: GarminSetting, to value: Int) {
    if let range = range(for: key), !range.contains(value) { return }
    values[key.rawValue] = value
    switch key {
    case .mode:
      values[GarminSetting.source.rawValue] = [0, 1, 1, 2][value]
      values[GarminSetting.power.rawValue] = [0, 1, 1, 0][value]
    case .profile:
      values[GarminSetting.early.rawValue] = [30, 60, 150, 300][value]
      values[GarminSetting.near.rawValue] = [8, 15, 35, 70][value]
    case .reset:
      values.removeAll()
    default: break
    }
    defaults.set(values, forKey: Self.key)
  }
}
#endif
