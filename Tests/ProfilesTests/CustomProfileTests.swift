import XCTest
import Profiles

final class CustomProfileTests: XCTestCase {
    private let display = "screen-a"
    private let daily = Mode(1920, 1080, 1, 60)
    private let uhd = Mode(3840, 2160, 1, 120)

    func testLegacyRulesReadAndWriteEnglishKeys() throws {
        let old = ["diario", "trabajo", "ahorro", "fluido", "juego"]
        let english = ["daily", "work", "eco", "smooth", "gaming"]
        XCTAssertEqual(Profile.allCases.map(\.rawValue), english)
        XCTAssertEqual(Profile.allCases.map(\.label), ["Daily", "Work", "Eco", "Smooth", "Gaming"])
        for (legacy, key) in zip(old, english) {
            let input = Data(#"{"id":"editor","name":"Editor","profile":"\#(legacy)"}"#.utf8)
            let rule = try JSONDecoder().decode(AppRule.self, from: input)
            XCTAssertEqual(rule.profile, Profile(rawValue: key))
            let output = try JSONEncoder().encode(rule)
            let fields = try JSONDecoder().decode([String: String].self, from: output)
            XCTAssertEqual(fields["profile"], key)
        }
    }

    func testCustomProfilePersistsAndRulesSurviveRename() throws {
        let preset = CustomProfile(name: "4K", screenKey: display, mode: uhd)
        let encoded = try JSONEncoder().encode([preset])
        let loaded = try JSONDecoder().decode([CustomProfile].self, from: encoded)
        XCTAssertEqual(loaded, [preset])
        let key = Profile.custom(preset.id)
        XCTAssertEqual(key.rawValue, "custom:\(preset.id.uuidString)")
        XCTAssertEqual(Profile(rawValue: key.rawValue), key)
        XCTAssertFalse(Profile.allCases.contains(key))
        let rule = AppRule(id: "editor", name: "Editor", profile: key)
        let saved = try JSONEncoder().encode([rule])
        let rules = try JSONDecoder().decode([AppRule].self, from: saved)
        let edited = CustomProfile(id: preset.id, name: "Editing", screenKey: display, mode: daily)
        let catalog = ProfileCatalog(modes: [daily, uhd], baseline: daily, custom: [edited], screenKey: display)
        let active = Automatic.resolve(front: "editor", running: ["editor"], rules: rules, fallback: .work)
        XCTAssertEqual(active, key)
        XCTAssertEqual(catalog.target(active), edited.mode)
        XCTAssertEqual(Automatic.resolve(front: nil, running: [], rules: [], fallback: key), key)
    }

    func testCustomNamesAreTrimmedUniqueAndBounded() {
        let existing = CustomProfile(name: "Studio", screenKey: display, mode: daily)
        for invalid in ["", " ", "  StuDio", "foo\nbar", "\tHello", String(repeating: "x", count: 33)]
            + Profile.allCases.map({ $0.label.uppercased() }) {
            XCTAssertNil(CustomProfile.validName(invalid, existing: [existing]))
        }
        XCTAssertEqual(CustomProfile.validName("  Studio  ", existing: [existing], excluding: existing.id), "Studio")
        let maxName = String(repeating: "x", count: 32)
        XCTAssertEqual(CustomProfile.validName(maxName, existing: []), maxName)
    }

    func testInvalidCustomKeysDoNotBecomeBuiltins() {
        for invalid in ["custom", "custom:", "custom:work", "custom:1234", UUID().uuidString] {
            XCTAssertNil(Profile(rawValue: invalid))
        }
    }

    func testCustomModeCanExceedCurrentDesktopAndObeysThermalProtection() {
        let preset = CustomProfile(name: "4K", screenKey: display, mode: uhd)
        let key = Profile.custom(preset.id)
        let catalog = ProfileCatalog(modes: [daily, uhd], baseline: daily, custom: [preset], screenKey: display)
        XCTAssertEqual(catalog.target(key), uhd)
        var state = GuardState()
        func active(_ time: Double, thermal: Int) -> Mode? {
            let limited = state.limited(ac: true, low: false, thermal: thermal, now: time)
            return catalog.choose(key, limited: limited)
        }
        XCTAssertEqual(active(0, thermal: 0), uhd)
        XCTAssertEqual(active(1, thermal: 2), daily)
        XCTAssertEqual(active(2, thermal: 0), daily)
        XCTAssertEqual(active(31.9, thermal: 0), daily)
        XCTAssertEqual(active(32, thermal: 0), uhd)
    }

    func testCustomModeRequiresSameScreenAndExactAdvertisedCombination() {
        let preset = CustomProfile(name: "4K", screenKey: display, mode: uhd)
        let key = Profile.custom(preset.id)
        for otherScreen in [nil, "", "screen-b"] {
            let catalog = ProfileCatalog(modes: [daily, uhd], baseline: daily, custom: [preset], screenKey: otherScreen)
            XCTAssertNil(catalog.target(key))
            XCTAssertEqual(catalog.choose(key, limited: false), daily)
        }
        let alternatives = [daily, Mode(3840, 2160, 1, 60), Mode(1920, 1080, 1, 120), Mode(3840, 2160, 2, 120)]
        let catalog = ProfileCatalog(modes: alternatives, baseline: daily, custom: [preset], screenKey: display)
        XCTAssertNil(catalog.target(key))
        XCTAssertEqual(catalog.choose(key, limited: false), daily)
        let removed = ProfileCatalog(modes: [daily, uhd], baseline: daily, custom: [], screenKey: display)
        XCTAssertNil(removed.target(key))
    }

    func testCustomLowRateRetainsResolutionAndScaleWhenLimited() {
        for hz in [30, 60] {
            let low = Mode(1920, 1080, 2, hz)
            let preset = CustomProfile(name: "Low", screenKey: display, mode: low)
            let catalog = ProfileCatalog(modes: [daily, low], baseline: daily, custom: [preset], screenKey: display)
            XCTAssertEqual(catalog.choose(.custom(preset.id), limited: true), low)
        }
    }

    func testCustomModeRequiresSafeDesktopAndValidData() {
        let preset = CustomProfile(name: "4K", screenKey: display, mode: uhd)
        let unsafe = ProfileCatalog(modes: [uhd], baseline: uhd, custom: [preset], screenKey: display)
        XCTAssertNil(unsafe.target(.custom(preset.id)))
        let invalid = CustomProfile(name: "Bad", screenKey: display, mode: Mode(0, 0, 0, 0))
        let catalog = ProfileCatalog(modes: [daily, invalid.mode], baseline: daily, custom: [invalid], screenKey: display)
        XCTAssertNil(catalog.target(.custom(invalid.id)))
    }
}
