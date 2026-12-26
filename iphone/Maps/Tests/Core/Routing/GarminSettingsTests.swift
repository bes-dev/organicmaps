@testable import Organic_Maps__Debug_
import XCTest

final class GarminSettingsTests: XCTestCase {
  func testCompanionUsesEnglishTable() {
    XCTAssertEqual(GarminSetting.choose.title, "Choose watch")
    XCTAssertEqual(GarminSetting.mode.choices.first, "Companion")
    XCTAssertEqual(garminString("garmin_cleared"), "Route cleared on watch")
  }

  func testScreenUsesOrganicMapsNavigation() {
    let navigation = MWMNavigationController()
    navigation.loadViewIfNeeded()
    navigation.isNavigationBarHidden = true
    let screen = SettingsBuilder.buildGarmin()
    screen.loadViewIfNeeded()
    navigation.delegate?.navigationController?(navigation, willShow: screen, animated: false)
    XCTAssertFalse(navigation.isNavigationBarHidden)
    XCTAssertEqual(screen.tableView.numberOfSections, 4)
    XCTAssertEqual(screen.tableView.numberOfRows(inSection: 0), 2)
  }

  func testPreferencesAndPanels() throws {
    let suite = UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let prefs = GarminPreferences(defaults: defaults)
    XCTAssertEqual(prefs.packet(at: 123).map(\.intValue), [6, 123, 1, 30, 8, 223, 1, 1, 1, 50, 1, 100, 18, 5])
    prefs.set(.profile, to: 2)
    XCTAssertEqual(prefs.early, 150)
    XCTAssertEqual(prefs.near, 35)
    prefs.set(.near, to: 180)
    XCTAssertEqual(prefs.near, 35)
    prefs.set(.mode, to: 3)
    XCTAssertTrue(GarminPreferences(defaults: defaults).detailed)
    let presenter = GarminSettingsPresenter(prefs: prefs, service: nil)
    for panel in [GarminSetting.alerts, .appearance, .energy] {
      let items = presenter.model(for: panel).sections.flatMap(\.items)
      XCTAssertEqual(Set(items.map(\.item)).count, items.count)
      for item in items { XCTAssertFalse(item.item.title.hasPrefix("garmin_")) }
    }
    prefs.set(.reset, to: 0)
    XCTAssertEqual(prefs.mode, 1)
  }
}
