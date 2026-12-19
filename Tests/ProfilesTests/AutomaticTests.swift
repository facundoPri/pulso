import XCTest
import Profiles

final class AutomaticTests: XCTestCase {
    private let editor = AppRule(id: "org.example.editor", name: "Editor", profile: .work)
    private let game = AppRule(id: "exe:uno.exe", name: "Uno.exe", profile: .gaming)

    func testGameKeepsPriorityUntilExit() {
        let rules = [editor, game]
        let running: Set<String> = [editor.id, game.id]
        for front in [game.id, editor.id, "org.example.other", nil] {
            XCTAssertEqual(Automatic.resolve(front: front, running: running,
                                             rules: rules, fallback: .daily), .gaming)
        }
        XCTAssertEqual(Automatic.resolve(front: editor.id, running: [editor.id],
                                         rules: rules, fallback: .daily), .work)
        XCTAssertEqual(Automatic.resolve(front: nil, running: [editor.id],
                                         rules: rules, fallback: .eco), .eco)
    }

    func testFrontmostNeedsExactRuleAndNoImplicitMappings() {
        XCTAssertEqual(Automatic.resolve(front: editor.id + ".helper", running: [editor.id],
                                         rules: [editor], fallback: .smooth), .smooth)
        XCTAssertEqual(Automatic.resolve(front: game.id, running: [game.id],
                                         rules: [], fallback: .daily), .daily)
        XCTAssertEqual(Automatic.resolve(front: game.id, running: [],
                                         rules: [game], fallback: .daily), .gaming)
    }

    func testWineGamesShareWrapperButNotKey() {
        let wrapper = "org.winehq.wine"
        let first = Automatic.key(bundleID: wrapper, executable: "wine64-preloader", name: "Uno.EXE")
        let second = Automatic.key(bundleID: wrapper, executable: #"C:\Juegos\Dos.exe"#, name: "Dos")
        XCTAssertEqual(first, game.id)
        XCTAssertEqual(second, "exe:dos.exe")
        XCTAssertEqual(Automatic.key(bundleID: nil, executable: "/games/UNO.exe", name: "Uno"), first)
        XCTAssertEqual(Automatic.resolve(front: second, running: [second],
                                         rules: [game], fallback: .eco), .eco)
    }

    func testStableNativeKeysAndMissingMetadata() {
        XCTAssertEqual(Automatic.key(bundleID: " Org.Example.Editor ", executable: "Editor",
                                     name: "Éditeur"), editor.id)
        XCTAssertEqual(Automatic.key(bundleID: " ", executable: "/bin/Foo", name: "Bar"), "executable:foo")
        XCTAssertEqual(Automatic.key(bundleID: nil, executable: nil, name: " Bar "), "name:bar")
        let empty = Automatic.key(bundleID: nil, executable: nil, name: " ")
        XCTAssertEqual(empty, "")
        let invalid = AppRule(id: empty, name: "", profile: .gaming)
        XCTAssertEqual(Automatic.resolve(front: empty, running: [empty],
                                         rules: [invalid], fallback: .daily), .daily)
    }

    func testRuleCoding() throws {
        var rules = [editor, game]
        rules[0].profile = .smooth
        let encoded = try JSONEncoder().encode(rules)
        XCTAssertEqual(try JSONDecoder().decode([AppRule].self, from: encoded), rules)
        let invalid = Data(#"{"id":"app","name":"App","profile":"otro"}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(AppRule.self, from: invalid))
    }
}

extension AutomaticTests {
    func testWineAlternativeUntilExitAndGamePriority() {
        let wine = AppRule(id: "exe:dos.exe", name: "Dos", profile: .smooth)
        let rules = [editor, wine, game]
        XCTAssertEqual(Automatic.match(front: editor.id, running: [wine.id, editor.id], rules: rules), wine)
        XCTAssertEqual(Automatic.match(front: nil, running: [wine.id, game.id], rules: rules), game)
        XCTAssertEqual(Automatic.match(front: editor.id, running: [editor.id], rules: rules), editor)
    }
}
