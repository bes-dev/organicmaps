#if OM_GARMIN || DEBUG
import UIKit

typealias GarminSettingsViewController = SettingsViewController<String, GarminSetting>

extension GarminSetting {
  var title: String { garminString("garmin_" + rawValue) }

  var choices: [String] {
    let keys: [String]
    switch self {
    case .mode: keys = ["companion", "hybrid", "solo", "expedition"]
    case .profile: keys = ["walk", "run", "bike", "car"]
    case .display: keys = ["minimal", "smart", "large"]
    case .source: keys = ["trace", "native", "detail"]
    case .power: keys = ["eco", "balanced", "frequent"]
    case .zoom: keys = ["wide", "normal", "close"]
    default: return []
    }
    return keys.map { garminString("garmin_" + $0) }
  }

  var pattern: Int32? {
    switch self {
    case .check: return 0
    case .test1: return 1
    case .test2: return 2
    case .test3: return 3
    case .test4: return 4
    case .test5: return 5
    default: return nil
    }
  }
}

struct GarminSettingsPresenter {
  let prefs: GarminPreferences
  let service: MWMGarminService?

  func detail(_ key: GarminSetting) -> String? {
    let value = prefs[key]
    if !key.choices.isEmpty { return key.choices[value] }
    switch key {
    case .early, .near, .radius: return "\(value) " + garminString("garmin_metres")
    case .lead, .finalTime: return "\(value) " + garminString("garmin_seconds")
    case .strength: return "\(value)%"
    case .check: return service?.diagnosticStatus
    case .alerts:
      if prefs[.buzz] == 0 { return garminString("garmin_disabled") }
      return [GarminSetting.early, .near].compactMap(detail).joined(separator: " · ")
    case .appearance: return [GarminSetting.display, .source].compactMap(detail).joined(separator: " · ")
    case .energy: return detail(.power)
    default: return nil
    }
  }

  private func item(_ key: GarminSetting) -> SettingsItemViewModel<GarminSetting> {
    if key == .device {
      let text = [service?.deviceName, service?.status ?? garminString("garmin_connect")].compactMap { $0 }.joined(separator: "\n")
      return .init(item: key, kind: .message(text: text))
    }
    if key.pattern != nil, service?.connected != true {
      return .init(item: key, kind: .message(text: key.title + " · " + garminString("garmin_offline")))
    }
    if key == .resend || key == .save, !MWMRouter.isRouteValid() {
      return .init(item: key, kind: .message(text: key.title + " · " + garminString("garmin_build")))
    }
    switch key {
    case .buzz, .prepare, .adaptive, .off, .finish, .names, .autoZoom, .heading, .fallback, .auto, .launch:
      return .init(item: key, title: key.title, kind: .switcher(isOn: prefs[key] != 0, isEnabled: true))
    default: return .init(item: key, title: key.title, detail: detail(key), kind: .link)
    }
  }

  func model(for panel: GarminSetting?) -> SettingsViewModel<String, GarminSetting> {
    typealias Section = SettingsSectionViewModel<String, GarminSetting>
    func group(_ name: String, _ keys: [GarminSetting], _ hint: String? = nil) -> Section {
      Section(section: name, header: name.isEmpty ? nil : garminString("garmin_" + name),
              footer: hint.map { garminString("garmin_" + $0) }, items: keys.map(item))
    }

    let sections: [Section]
    switch panel {
    case .alerts:
      var timing: [GarminSetting] = [.prepare, .early, .near, .adaptive]
      if prefs.adaptive { timing += [.lead, .finalTime] }
      sections = [group("alerts", [.buzz, .strength]), group("timing", timing, "timing_hint"),
                  group("events", [.off, .radius, .finish], "radius_hint"),
                  group("test", [.test1, .test2, .test3, .test4, .test5], "test_hint")]
    case .appearance:
      var map: [GarminSetting] = [.source, .autoZoom, .zoom]
      if prefs[.source] == 0 { map.append(.heading) }
      sections = [group("display", [.display, .names], "display_hint"), group("map", map, "source_hint")]
    case .energy:
      sections = [group("energy", [.power, .fallback], "energy_hint"), group("transfer", [.auto, .launch], "launch_hint")]
    default:
      let paired = service?.paired == true
      sections = [group("", [.device, paired ? .check : .choose], paired ? nil : "pair_hint"),
                  group("guidance", [.mode, .profile], "mode\(prefs.mode)"),
                  group("options", [.alerts, .appearance, .energy]),
                  paired ? group("transfer", [.resend, .save, .choose, .reset, .disconnect], "transfer_hint") : group("reset", [.reset])]
    }
    return .init(title: panel?.title ?? garminString("garmin_title"), sections: sections, animatingDifferences: false)
  }
}

final class GarminSettingsInteractor: NSObject, SettingsViewControllerInteractor {
  typealias Item = GarminSetting
  typealias Section = String
  private weak var view: GarminSettingsViewController?
  private let panel: Item?
  private let service: MWMGarminService?
  private var preferences = GarminPreferences()

  init(view: GarminSettingsViewController, panel: Item?, service: MWMGarminService?) {
    self.view = view
    self.panel = panel
    self.service = service
    super.init()
    if let service {
      NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: .MWMGarminStatusChanged, object: service)
    }
  }

  func handle(_ action: SettingsViewControllerAction<Item>) {
    switch action {
    case .didLoad: refresh()
    case .willAppear:
      preferences = GarminPreferences()
      refresh()
    case .didSelect(let item): select(item)
    case .didChangeSwitch(let item, let enabled): change(item, enabled ? 1 : 0)
    default: break
    }
  }

  @objc private func refresh() {
    let presenter = GarminSettingsPresenter(prefs: preferences, service: service)
    view?.display(presenter.model(for: panel))
    if panel == .appearance { view?.tableView.tableHeaderView = preview(presenter) }
  }

  private func change(_ key: Item, _ value: Int) {
    let previous = preferences.detailed
    preferences.set(key, to: value)
    service?.syncPreferences()
    if previous != preferences.detailed, service?.hasRoute == true { service?.prepareRoute() }
    refresh()
  }

  private func select(_ key: Item) {
    guard let view else { return }
    if [.appearance, .alerts, .energy].contains(key) {
      view.navigationController?.pushViewController(SettingsBuilder.buildGarmin(panel: key), animated: true)
    } else if key == .choose {
      service?.chooseDevice { [weak view] name, confirm in
        guard let view, view.viewIfLoaded?.window != nil else { return }
        let alert = UIAlertController(title: name, message: garminString("garmin_help"), preferredStyle: .alert)
        alert.addAction(.init(title: garminString("garmin_action_cancel"), style: .cancel))
        alert.addAction(.init(title: garminString("garmin_pair"), style: .default) { _ in confirm() })
        view.display(alert)
      }
    } else if let pattern = key.pattern {
      if service?.connected == true { service?.testPattern(pattern) }
    } else if key == .resend || key == .save {
      guard MWMRouter.isRouteValid() else { return }
      if key == .save {
        change(.mode, 3)
        if service?.transferring == true { return }
      }
      service?.prepareRoute()
    } else if let range = preferences.range(for: key) {
      editNumber(key, range: range)
    } else if !key.choices.isEmpty || key == .reset || key == .disconnect {
      let sheet = UIAlertController(title: key.title, message: nil, preferredStyle: .actionSheet)
      sheet.popoverPresentationController?.sourceView = view.view
      sheet.popoverPresentationController?.sourceRect = CGRect(x: view.view.bounds.midX, y: view.view.bounds.midY, width: 1, height: 1)
      for (index, label) in key.choices.enumerated() {
        let title = index == preferences[key] ? "✓  " + label : label
        sheet.addAction(.init(title: title, style: .default) { [weak self] _ in self?.change(key, index) })
      }
      if key.choices.isEmpty {
        sheet.addAction(.init(title: key.title, style: .destructive) { [weak self] _ in
          if key == .disconnect { self?.service?.disconnect() } else { self?.change(.reset, 0) }
        })
      }
      sheet.addAction(.init(title: garminString("garmin_action_cancel"), style: .cancel))
      view.display(sheet)
    }
  }

  private func editNumber(_ key: Item, range: ClosedRange<Int>) {
    let unit = key == .strength ? "%" : garminString([.lead, .finalTime].contains(key) ? "garmin_seconds" : "garmin_metres")
    let alert = UIAlertController(title: key.title, message: "\(range.lowerBound)–\(range.upperBound) \(unit)", preferredStyle: .alert)
    let save = UIAlertAction(title: garminString("garmin_action_save"), style: .default) { [weak self, weak alert] _ in
      if let value = Int(alert?.textFields?.first?.text ?? "") { self?.change(key, value) }
    }
    alert.addTextField { [preferences] field in
      field.keyboardType = .numberPad
      field.text = String(preferences[key])
      field.clearButtonMode = .always
      field.addAction(UIAction { [weak field] _ in
        save.isEnabled = Int(field?.text ?? "").map(range.contains) ?? false
      }, for: .editingChanged)
    }
    alert.addAction(.init(title: garminString("garmin_action_cancel"), style: .cancel))
    alert.addAction(save)
    view?.present(alert, animated: true) { [weak alert] in alert?.textFields?.first?.selectAll(nil) }
  }

  private func preview(_ presenter: GarminSettingsPresenter) -> UIView {
    let header = UIView(frame: CGRect(x: 0, y: 0, width: view?.tableView.bounds.width ?? 0, height: 176))
    let face = UIView()
    face.translatesAutoresizingMaskIntoConstraints = false
    face.backgroundColor = .black
    face.layer.cornerRadius = 78
    let large = preferences[.display] == 2
    let arrow = UIImageView(image: UIImage(named: "simple_right")?.withRenderingMode(.alwaysTemplate))
    arrow.contentMode = .scaleAspectFit
    arrow.widthAnchor.constraint(equalToConstant: large ? 76 : 56).isActive = true
    arrow.heightAnchor.constraint(equalTo: arrow.widthAnchor).isActive = true
    arrow.tintColor = UIColor(red: 0.35, green: 0.93, blue: 0.69, alpha: 1)
    let label = UILabel()
    label.font = .monospacedDigitSystemFont(ofSize: large ? 22 : 18, weight: .semibold)
    label.textColor = .white
    label.text = presenter.detail(.early)
    let stack = UIStackView(arrangedSubviews: [arrow, label])
    stack.translatesAutoresizingMaskIntoConstraints = false
    stack.axis = .vertical
    stack.spacing = 6
    stack.alignment = .center
    face.addSubview(stack)
    header.addSubview(face)
    NSLayoutConstraint.activate([
      face.widthAnchor.constraint(equalToConstant: 156), face.heightAnchor.constraint(equalToConstant: 156),
      face.centerXAnchor.constraint(equalTo: header.centerXAnchor), face.centerYAnchor.constraint(equalTo: header.centerYAnchor),
      stack.centerXAnchor.constraint(equalTo: face.centerXAnchor), stack.centerYAnchor.constraint(equalTo: face.centerYAnchor),
    ])
    return header
  }
}
#endif
