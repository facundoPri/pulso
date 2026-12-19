import XCTest
import Perfil

final class CatalogTests: XCTestCase {
    func testDesktopWithLowResolutionAliases() {
        let modes: [Mode] = [
            .desktop, .eco, .smooth, .play, Mode(960, 540, 2, 120),
            Mode(1280, 720, 2, 75), Mode(2560, 1440, 1, 60),
            Mode(2048, 1152, 2, 60), Mode(1600, 900, 2, 60)
        ]
        for options in [modes, Array(modes.reversed()), modes + modes] {
            let catalog = ProfileCatalog(modes: options, baseline: .desktop)
            XCTAssertEqual(catalog.target(.diario), .desktop)
            XCTAssertEqual(catalog.target(.trabajo), .desktop)
            XCTAssertEqual(catalog.choose(.trabajo, limited: false), .desktop)
            XCTAssertEqual(catalog.target(.ahorro), .eco)
            XCTAssertEqual(catalog.target(.fluido), .smooth)
            XCTAssertEqual(catalog.target(.juego), .play)
            for profile in Profile.allCases {
                XCTAssertEqual(catalog.choose(profile, limited: true), profile == .ahorro ? .eco : .desktop)
            }
        }
    }

    func testHighRefreshDesktopAndPowerFallback() {
        let baseline = Mode(1920, 1200, 2, 144)
        let daily = Mode(1920, 1200, 2, 60)
        let catalog = ProfileCatalog(modes: [baseline, daily, Mode(1920, 1200, 2, 50)],
                                     baseline: baseline)
        XCTAssertEqual(catalog.target(.diario), daily)
        XCTAssertEqual(catalog.target(.trabajo), baseline)
        XCTAssertEqual(catalog.target(.juego), baseline)
        XCTAssertNil(catalog.target(.fluido))
        XCTAssertNil(catalog.target(.ahorro))
        for profile in Profile.allCases {
            XCTAssertEqual(catalog.choose(profile, limited: true), daily)
        }
    }

    func testNoSafeDesktopMeansNoAutomaticSelection() {
        let baseline = Mode(1920, 1080, 2, 144)
        let wrongScale = Mode(1920, 1080, 1, 60)
        let wrongSize = Mode(1280, 720, 2, 60)
        let invalid = Mode(1920, 1080, 2, 0)
        for modes in [[], [baseline], [baseline, wrongScale, wrongSize, invalid]] {
            let catalog = ProfileCatalog(modes: modes, baseline: baseline)
            for profile in Profile.allCases {
                XCTAssertNil(catalog.target(profile))
                XCTAssertNil(catalog.choose(profile, limited: false))
                XCTAssertNil(catalog.choose(profile, limited: true))
            }
        }
    }

    func testWorkKeepsDesktopScaleAndPrioritizes100Then120() {
        let normal = Mode(3440, 1440, 1, 59)
        let rates = [144, 90, 120, 100]
        let options = rates.map { Mode(3440, 1440, 1, $0) }
        for index in options.indices {
            let modes = [normal, Mode(3440, 1440, 1, 165)] + options.prefix(index + 1)
            let catalog = ProfileCatalog(modes: modes, baseline: normal)
            XCTAssertEqual(catalog.target(.diario), normal)
            XCTAssertEqual(catalog.target(.trabajo), options[index])
        }
    }

    func testFluidoPreservesLogicalSizeAndPrefersSharpnessAtSameRate() {
        let fast = Mode(2560, 1440, 2, 90)
        let sharp = Mode(2560, 1440, 2, 75)
        let options = [Mode.desktop, Mode(1280, 720, 2, 75), fast]
        XCTAssertEqual(ProfileCatalog(modes: options, baseline: .desktop).target(.fluido), fast)
        XCTAssertEqual(ProfileCatalog(modes: options + [.smooth], baseline: .desktop).target(.fluido), .smooth)
        XCTAssertEqual(ProfileCatalog(modes: options + [.smooth, sharp], baseline: .desktop).target(.fluido), sharp)
    }

    func testSavingPreservesAspectAndScaleInPortrait() {
        let portrait = Mode(1440, 2560, 1, 60)
        let smaller = Mode(1080, 1920, 1, 60)
        let modes = [portrait, smaller, Mode(1080, 1920, 1, 50), Mode(1080, 1800, 1, 60),
                     Mode(720, 1280, 2, 60), Mode(1080, 1920, 1, 120)]
        let catalog = ProfileCatalog(modes: modes, baseline: portrait)
        XCTAssertEqual(catalog.target(.ahorro), smaller)
        XCTAssertEqual(catalog.choose(.ahorro, limited: true), smaller)
    }

    func testSavingRejectsTinyModesAndPrioritizesDesktopRefreshRate() {
        let tiny = [Mode.desktop, Mode(640, 360, 2, 60), Mode(960, 540, 2, 60)]
        XCTAssertNil(ProfileCatalog(modes: tiny, baseline: .desktop).target(.ahorro))
        let available = Mode(2048, 1152, 2, 60)
        let modes = tiny + [available, Mode(1920, 1080, 2, 24), Mode(1920, 1080, 2, 30)]
        XCTAssertEqual(ProfileCatalog(modes: modes, baseline: .desktop).target(.ahorro), available)
        XCTAssertEqual(ProfileCatalog(modes: modes + [.eco], baseline: .desktop).target(.ahorro), .eco)
    }

    func testGameRejectsUpscalingAndChoosesBestMatchingDefinition() {
        let daily = Mode(1920, 1080, 1, 60)
        let fast = Mode(1920, 1080, 1, 144)
        let invalid = [Mode(2560, 1440, 1, 120), Mode(1920, 1080, 2, 120),
                       Mode(1280, 800, 1, 120), Mode(1920, 1080, 1, 241),
                       Mode(1920, 1080, 1, 99), Mode(1920, 1080, 0, 120)]
        let catalog = ProfileCatalog(modes: invalid + [daily, fast], baseline: daily)
        XCTAssertEqual(catalog.target(.juego), fast)
        let native = Mode(1920, 1080, 1, 120)
        let options = [daily, fast, native, Mode(1280, 720, 1, 120)]
        XCTAssertEqual(ProfileCatalog(modes: options, baseline: daily).target(.juego), native)
    }

    func testGamePrefers120OrNearestSupportedRateWithinLimit() {
        let daily = Mode(3840, 2160, 1, 60)
        let candidates = [240, 165, 144, 100, 120].map { Mode(3840, 2160, 1, $0) }
        for index in candidates.indices {
            let modes = [daily] + candidates.prefix(index + 1)
            XCTAssertEqual(ProfileCatalog(modes: modes, baseline: daily).target(.juego), candidates[index])
        }
    }

    func testMalformedDimensionsFailClosed() {
        let invalid = [Mode(0, 0, 1, 60), Mode(-1, 1440, 2, 60), Mode(2560, 1440, 3, 60),
                       Mode(Int.max, Int.max, 2, 60)]
        for baseline in invalid {
            let catalog = ProfileCatalog(modes: invalid + [.desktop], baseline: baseline)
            XCTAssertNil(catalog.choose(.diario, limited: false))
        }
    }
}
