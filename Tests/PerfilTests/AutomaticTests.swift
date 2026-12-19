import XCTest
import Perfil

final class AutomaticTests: XCTestCase {
    private let editor = AppRule(id: "org.example.editor", name: "Editor", profile: .trabajo)
    private let game = AppRule(id: "exe:uno.exe", name: "Uno.exe", profile: .juego)

    func testGameKeepsPriorityUntilExit() {
        let rules = [editor, game]
        let running: Set<String> = [editor.id, game.id]
        for front in [game.id, editor.id, "org.example.other", nil] {
            XCTAssertEqual(Automatic.resolve(front: front, running: running,
                                             rules: rules, fallback: .diario), .juego)
        }
        XCTAssertEqual(Automatic.resolve(front: editor.id, running: [editor.id],
                                         rules: rules, fallback: .diario), .trabajo)
        XCTAssertEqual(Automatic.resolve(front: nil, running: [editor.id],
                                         rules: rules, fallback: .ahorro), .ahorro)
    }

    func testFrontmostNeedsExactRuleAndNoImplicitMappings() {
        XCTAssertEqual(Automatic.resolve(front: editor.id + ".helper", running: [editor.id],
                                         rules: [editor], fallback: .fluido), .fluido)
        XCTAssertEqual(Automatic.resolve(front: game.id, running: [game.id],
                                         rules: [], fallback: .diario), .diario)
        XCTAssertEqual(Automatic.resolve(front: game.id, running: [],
                                         rules: [game], fallback: .diario), .juego)
    }

    func testWineGamesShareWrapperButNotKey() {
        let wrapper = "org.winehq.wine"
        let first = Automatic.key(bundleID: wrapper, executable: "wine64-preloader", name: "Uno.EXE")
        let second = Automatic.key(bundleID: wrapper, executable: #"C:\Juegos\Dos.exe"#, name: "Dos")
        XCTAssertEqual(first, game.id)
        XCTAssertEqual(second, "exe:dos.exe")
        XCTAssertEqual(Automatic.key(bundleID: nil, executable: "/games/UNO.exe", name: "Uno"), first)
        XCTAssertEqual(Automatic.resolve(front: second, running: [second],
                                         rules: [game], fallback: .ahorro), .ahorro)
    }

    func testStableNativeKeysAndMissingMetadata() {
        XCTAssertEqual(Automatic.key(bundleID: " Org.Example.Editor ", executable: "Editor",
                                     name: "Éditeur"), editor.id)
        XCTAssertEqual(Automatic.key(bundleID: " ", executable: "/bin/Foo", name: "Bar"), "executable:foo")
        XCTAssertEqual(Automatic.key(bundleID: nil, executable: nil, name: " Bar "), "name:bar")
        let empty = Automatic.key(bundleID: nil, executable: nil, name: " ")
        XCTAssertEqual(empty, "")
        let invalid = AppRule(id: empty, name: "", profile: .juego)
        XCTAssertEqual(Automatic.resolve(front: empty, running: [empty],
                                         rules: [invalid], fallback: .diario), .diario)
    }

    func testRuleCoding() throws {
        var rules = [editor, game]
        rules[0].profile = .fluido
        let encoded = try JSONEncoder().encode(rules)
        XCTAssertEqual(try JSONDecoder().decode([AppRule].self, from: encoded), rules)
        let invalid = Data(#"{"id":"app","name":"App","profile":"otro"}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(AppRule.self, from: invalid))
    }
}

extension AutomaticTests {
    func testWineAlternativeUntilExitAndGamePriority() {
        let wine = AppRule(id: "exe:dos.exe", name: "Dos", profile: .fluido)
        let rules = [editor, wine, game]
        XCTAssertEqual(Automatic.match(front: editor.id, running: [wine.id, editor.id], rules: rules), wine)
        XCTAssertEqual(Automatic.match(front: nil, running: [wine.id, game.id], rules: rules), game)
        XCTAssertEqual(Automatic.match(front: editor.id, running: [editor.id], rules: rules), editor)
    }
}
