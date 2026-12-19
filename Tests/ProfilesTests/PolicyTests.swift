import XCTest
import Profiles

final class PolicyTests: XCTestCase {
    let modes: [Mode] = [.desktop, .eco, .smooth, .play]
    func pick(_ p: Profile, _ ac: Bool = true, _ low: Bool = false, _ limit: Bool = false, _ extra: [Mode] = []) -> Mode? {
        var state = GuardState()
        let restricted = state.limited(ac: ac, low: low, thermal: limit ? 2 : 0, now: 0)
        return ProfileCatalog(modes: modes + extra, baseline: .desktop).choose(p, limited: restricted)
    }
    func testActual() {
        XCTAssertEqual(pick(.daily), .desktop)
        XCTAssertEqual(pick(.work), .desktop)
        XCTAssertEqual(pick(.smooth), .smooth)
        XCTAssertEqual(pick(.gaming), .play)
        XCTAssertEqual(pick(.eco), .eco)
    }
    func testReopenFromEveryKnownPreset() {
        for start in modes {
            let catalog = ProfileCatalog(modes: modes, baseline: start, knownPanel: true)
            XCTAssertEqual(catalog.target(.daily), .desktop)
            XCTAssertEqual(catalog.target(.eco), .eco)
            XCTAssertEqual(catalog.target(.smooth), .smooth)
            XCTAssertEqual(catalog.target(.gaming), .play)
        }
        XCTAssertEqual(ProfileCatalog(modes: modes, baseline: .eco).target(.daily), .eco)
    }
    func testBetterLink() {
        let optimum = Mode(2560,1440,2,100)
        let fast = Mode(2560,1440,2,120)
        XCTAssertEqual(pick(.work,true,false,false,[fast,optimum]),optimum)
        XCTAssertEqual(pick(.work,true,false,false,[fast]),fast)
        XCTAssertEqual(pick(.work,true,false,false,[Mode(2560,1440,1,100)]),.desktop)
    }
    func testBatteryAndHeat() {
        for p in Profile.allCases {
            XCTAssertEqual(pick(p,false)?.hz,60)
            XCTAssertEqual(pick(p,true,true)?.hz,60)
            XCTAssertEqual(pick(p,true,false,true)?.hz,60)
        }
    }
    func testDisconnect() {
        XCTAssertNil(ProfileCatalog(modes: [], baseline: .desktop).choose(.gaming, limited: false))
        XCTAssertNil(ProfileCatalog(modes: [.smooth], baseline: .desktop).choose(.work, limited: false))
    }
    func testHysteresis() {
        var g=GuardState()
        XCTAssertFalse(g.limited(ac:true,low:false,thermal:1,now:0))
        XCTAssertTrue(g.limited(ac:false,low:false,thermal:0,now:2))
        XCTAssertTrue(g.limited(ac:true,low:false,thermal:0,now:4))
        XCTAssertTrue(g.limited(ac:true,low:false,thermal:0,now:31))
        XCTAssertFalse(g.limited(ac:true,low:false,thermal:1,now:35))
        XCTAssertTrue(g.limited(ac:true,low:false,thermal:2,now:36))
        XCTAssertTrue(g.limited(ac:true,low:false,thermal:3,now:37))
    }
}
