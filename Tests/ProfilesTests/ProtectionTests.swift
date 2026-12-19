import XCTest
import Profiles

final class ProtectionTests: XCTestCase {
    func testMissingDesktopPreventsEvenAnExplicitlyAvailableProfile() {
        // A standard 60 Hz mode cannot restore a HiDPI desktop.
        let modes: [Mode] = [Mode(2560, 1440, 1, 60), .play, .smooth, .eco]
        let catalog = ProfileCatalog(modes: modes, baseline: .desktop)
        for profile in Profile.allCases {
            XCTAssertNil(catalog.choose(profile, limited: false))
        }
    }

    func testProfilesKeepSharperModesWhenAvailable() {
        let play = Mode(1920, 1080, 2, 120)
        let smooth = Mode(2560, 1440, 2, 75)
        let catalog = ProfileCatalog(modes: [.desktop, Mode(1920, 1080, 1, 60), play, smooth], baseline: .desktop)
        XCTAssertNil(catalog.target(.eco))
        XCTAssertEqual(catalog.choose(.eco, limited: false), .desktop)
        XCTAssertEqual(catalog.target(.gaming), play)
        XCTAssertEqual(catalog.target(.smooth), smooth)
        XCTAssertEqual(catalog.target(.work), smooth)
    }

    func testProtectionPreservesEcoScaleAndBlocksFastHiDPI() {
        let modes: [Mode] = [.desktop, .eco, .play, .smooth, Mode(2560, 1440, 2, 100)]
        let catalog = ProfileCatalog(modes: modes, baseline: .desktop)
        for (ac, low, thermal) in [(false, false, 0), (true, true, 0), (true, false, 2), (true, false, 3)] {
            var state = GuardState()
            let limited = state.limited(ac: ac, low: low, thermal: thermal, now: 0)
            for profile in Profile.allCases {
                XCTAssertEqual(catalog.choose(profile, limited: limited), profile == .eco ? .eco : .desktop)
            }
        }
    }

    func testEachInterruptionRestartsTheFullRecoveryWindow() {
        var state = GuardState()
        func limited(_ now: Double, ac: Bool = true, low: Bool = false, thermal: Int = 0) -> Bool {
            state.limited(ac: ac, low: low, thermal: thermal, now: now)
        }
        XCTAssertTrue(limited(0, low: true))
        XCTAssertTrue(limited(1))
        XCTAssertTrue(limited(30, thermal: 2))
        XCTAssertTrue(limited(31))
        XCTAssertTrue(limited(60, ac: false))
        XCTAssertTrue(limited(61))
        XCTAssertTrue(limited(90.99, thermal: 1))
        XCTAssertFalse(limited(91, thermal: 1))
        XCTAssertTrue(limited(92, thermal: 3))
        XCTAssertTrue(limited(150)) // The cooldown starts on the first favorable reading.
        XCTAssertFalse(limited(180))
    }
}
