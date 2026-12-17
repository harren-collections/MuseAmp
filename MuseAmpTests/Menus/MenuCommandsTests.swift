import Foundation
@testable import MuseAmp
import Testing
import UIKit

/// The Mac menu bar and the iPad keyboard shortcuts (`MenuCommands`).
@Suite(.serialized)
@MainActor
struct MenuCommandsTests {
    // MARK: Declared once

    @Test
    func `the menus list catalogue actions, each once`() {
        func actions(_ menu: MenuCommands.Menu) -> [[MenuActionID]] {
            MenuCommands.sections(of: menu).map { $0.map(\.action) }
        }
        #expect(actions(.file) == [[.newPlaylist, .importSongs, .importPlaylist]])
        #expect(actions(.song) == [[.like], [.addToPlaylist, .goToAlbum, .goToArtist]])
        #expect(actions(.controls) == [[.playPause, .nextTrack, .previousTrack], [.shuffleQueue]])
        #expect(actions(.edit) == [[.selectAll, .deleteFromLibrary]])

        let all = MenuCommands.entries.map(\.action)
        #expect(all.count == Set(all).count)
        for action in all {
            #expect(MenuCommands.entry(for: action)?.action == action)
        }
        // The Song menu is the playing song's own menu, in its order.
        let playingSong = MenuLayout.playingSong.flatMap(\.self)
        let song = actions(.song).flatMap(\.self)
        #expect(song == playingSong.filter(song.contains))
    }

    @Test
    func `keys are declared on their actions`() {
        let keys = Dictionary(uniqueKeysWithValues: MenuCatalogue.all.compactMap { action in
            action.key.map { (action.id, $0) }
        })
        #expect(keys == [
            .playPause: .space,
            .nextTrack: .commandRightArrow,
            .previousTrack: .commandLeftArrow,
            .newPlaylist: .command("n"),
            .importSongs: .command("o"),
            .selectAll: .command("a"),
            .deleteFromLibrary: .delete,
        ])
        // Every key is on a menu, so the shortcut list shows it.
        #expect(Set(keys.keys).isSubset(of: Set(MenuCommands.entries.map(\.action))))
    }

    @Test
    func `a key command takes its key, title and selector from the entry`() throws {
        let harness = CommandHarness(facts: Self.playing())
        func command(_ action: MenuActionID) throws -> UIKeyCommand {
            let entry = try #require(MenuCommands.entry(for: action))
            let state = harness.center.resolve(entry).state
            return try #require(MenuCommands.command(for: entry, state: state) as? UIKeyCommand)
        }

        let pause = try command(.playPause)
        #expect(pause.input == " ")
        #expect(pause.modifierFlags.isEmpty)
        #expect(pause.title == String(localized: "Pause"))
        #expect(pause.discoverabilityTitle == String(localized: "Pause"))
        #expect(pause.wantsPriorityOverSystemBehavior)
        #expect(pause.action == MenuCommands.performSelector)
        #expect(pause.propertyList as? String == "playPause")

        let next = try command(.nextTrack)
        #expect(next.input == UIKeyCommand.inputRightArrow)
        #expect(next.modifierFlags == .command)
        #expect(!next.wantsPriorityOverSystemBehavior)

        #expect(try command(.previousTrack).input == UIKeyCommand.inputLeftArrow)
        #expect(try command(.newPlaylist).input == "n")
        #expect(try command(.importSongs).input == "o")

        // Edit's two keep the system's selectors.
        let selectAll = try command(.selectAll)
        #expect(selectAll.input == "a")
        #expect(selectAll.action == MenuCommands.selectAllSelector)
        let delete = try command(.deleteFromLibrary)
        #expect(delete.input == UIKeyCommand.inputDelete)
        #expect(delete.modifierFlags.isEmpty)
        #expect(delete.action == MenuCommands.deleteSelector)
        #expect(delete.title == String(localized: "Delete"))

        // Shuffle has no key: a plain command.
        let shuffle = try #require(MenuCommands.entry(for: .shuffleQueue))
        let shuffleCommand = MenuCommands.command(for: shuffle, state: harness.center.resolve(shuffle).state)
        #expect(!(shuffleCommand is UIKeyCommand))
        #expect(shuffleCommand.action == MenuCommands.performSelector)
    }

    // MARK: What is on

    @Test
    func `with nothing playing only File is on`() {
        let harness = CommandHarness(facts: MenuFixtures.facts())
        #expect(harness.enabled == [.newPlaylist, .importSongs, .importPlaylist])
        #expect(harness.state(.playPause)?.title == String(localized: "Play"))
        #expect(harness.state(.playPause)?.symbol == "play.fill")
        #expect(harness.state(.like)?.title == String(localized: "Like"))
    }

    @Test
    func `a playing song turns Controls and its Song menu on, titled as they are now`() {
        let harness = CommandHarness(facts: Self.playing())
        // Go to Artist waits for the song's credits.
        #expect(harness.enabled == [
            .newPlaylist, .importSongs, .importPlaylist,
            .like, .addToPlaylist, .goToAlbum,
            .playPause, .nextTrack, .previousTrack, .shuffleQueue,
        ])
        #expect(harness.state(.playPause)?.title == String(localized: "Pause"))
        #expect(harness.state(.playPause)?.symbol == "pause.fill")
        #expect(harness.state(.goToArtist)?.title == String(localized: "Go to Artist"))

        harness.source.quick = Self.playing(isPlaying: false, liked: true)
        #expect(harness.state(.playPause)?.title == String(localized: "Play"))
        #expect(harness.state(.like)?.title == String(localized: "Unlike"))
        #expect(harness.state(.like)?.symbol == "heart.slash")
    }

    @Test
    func `Next, Previous and Shuffle follow the player`() {
        var facts = Self.playing()
        facts.player.canGoNext = false
        facts.player.canGoPrevious = false
        facts.player.canShuffle = false
        let harness = CommandHarness(facts: facts)
        #expect(harness.state(.playPause)?.isEnabled == true)
        #expect(harness.state(.nextTrack)?.isEnabled == false)
        #expect(harness.state(.previousTrack)?.isEnabled == false)
        #expect(harness.state(.shuffleQueue)?.isEnabled == false)
    }

    @Test
    func `Go to Artist opens once the playing song's credits are read`() async throws {
        let harness = CommandHarness(
            facts: Self.playing(),
            loadedLater: MenuFixtures.facts(credits: [MenuFixtures.adele, MenuFixtures.ed]),
        )
        harness.center.start()
        await waitUntil("the credits are read") {
            harness.source.asyncLoads == [[.credits]] && harness.state(.goToArtist)?.isEnabled == true
        }
        #expect(harness.rebuilds >= 2)

        // Two artists: a submenu of picks, each naming its submenu.
        let entry = try #require(MenuCommands.entry(for: .goToArtist))
        let resolved = harness.center.resolve(entry)
        guard case let .submenu(submenu)? = resolved.node else {
            Issue.record("Go to Artist is not a submenu")
            return
        }
        let menu = MenuCommands.menu(for: submenu)
        let picks = menu.children.flatMap { ($0 as? UIMenu)?.children ?? [] }.compactMap { $0 as? UICommand }
        #expect(picks.map(\.title) == ["Adele", "Ed Sheeran"])
        let ed = try #require(MenuCommandPayload(propertyList: picks.last?.propertyList))
        #expect(ed == MenuCommandPayload(action: .goToArtist, parent: .goToArtist, choice: "artist:\(MenuFixtures.ed.key)"))
        #expect(harness.center.state(for: ed)?.isEnabled == true)

        harness.center.perform(ed)
        await waitUntil("the artist opens") { harness.performer.calls == ["goToArtist Ed Sheeran"] }

        // The playlists changed: the Song menu's Add to Playlist is built
        // again.
        let before = harness.rebuilds
        NotificationCenter.default.post(name: .playlistsDidChange, object: harness.host.environment.playlistStore)
        await waitUntil("the menu bar is built again") { harness.rebuilds == before + 1 }
    }

    @Test
    func `Select mode turns Edit on`() {
        let harness = CommandHarness(facts: MenuFixtures.facts())
        func edit() -> [Bool?] {
            [harness.state(.selectAll)?.isEnabled, harness.state(.deleteFromLibrary)?.isEnabled]
        }
        #expect(edit() == [false, false])
        harness.page.menuCommandSelection = MenuCommandSelection(selectedCount: 0, rowCount: 5)
        #expect(edit() == [true, false])
        harness.page.menuCommandSelection = MenuCommandSelection(selectedCount: 2, rowCount: 5)
        #expect(edit() == [true, true])
        harness.page.menuCommandSelection = MenuCommandSelection(selectedCount: 5, rowCount: 5)
        #expect(edit() == [false, true])
        #expect(harness.state(.selectAll)?.title == String(localized: "Select All"))
        #expect(harness.state(.deleteFromLibrary)?.title == String(localized: "Delete"))
    }

    @Test
    func `a text field with focus keeps the keys that edit text`() {
        let harness = CommandHarness(facts: Self.playing())
        harness.page.menuCommandSelection = MenuCommandSelection(selectedCount: 2, rowCount: 5)
        harness.isEditingText = true
        // Space, ⌘← and ⌘→ type and move in the field; ⌘A and ⌫ go to it
        // through the system's own Select All and Delete.
        #expect(harness.enabled == [
            .newPlaylist, .importSongs, .importPlaylist,
            .like, .addToPlaylist, .goToAlbum,
            .shuffleQueue,
        ])
        #expect(harness.center.canPerform(MenuCommands.selectAllSelector, sender: nil) == false)
        #expect(harness.center.canPerform(MenuCommands.deleteSelector, sender: nil) == false)
    }

    @Test
    func `under a sheet only the player and Like work`() {
        let harness = CommandHarness(facts: Self.playing())
        harness.page.menuCommandSelection = MenuCommandSelection(selectedCount: 2, rowCount: 5)
        harness.isCovered = true
        #expect(harness.enabled == [.like, .playPause, .nextTrack, .previousTrack, .shuffleQueue])
    }

    // MARK: Responder chain

    @Test
    func `the responder chain asks the center, and validation retitles`() throws {
        let harness = CommandHarness(facts: Self.playing())
        let entry = try #require(MenuCommands.entry(for: .playPause))
        let command = MenuCommands.command(
            for: entry,
            state: MenuCommandState(title: "Play", symbol: "play.fill", isEnabled: false),
        )
        command.attributes = .disabled
        #expect(harness.center.canPerform(MenuCommands.performSelector, sender: command) == true)

        harness.center.validate(command)
        #expect(command.title == String(localized: "Pause"))
        #expect((command as? UIKeyCommand)?.discoverabilityTitle == String(localized: "Pause"))
        #expect(!command.attributes.contains(.disabled))

        harness.source.quick = MenuFixtures.facts()
        #expect(harness.center.canPerform(MenuCommands.performSelector, sender: command) == false)
        harness.center.validate(command)
        #expect(command.title == String(localized: "Play"))
        #expect(command.attributes.contains(.disabled))

        // Not one of ours: the chain goes on.
        #expect(harness.center.canPerform(#selector(UIResponderStandardEditActions.copy(_:)), sender: nil) == nil)
        // Ours without a payload does nothing.
        #expect(harness.center.canPerform(MenuCommands.performSelector, sender: nil) == false)
    }

    // MARK: Performing

    @Test
    func `a command performs its action once, through the host`() async {
        let harness = CommandHarness(facts: Self.playing())
        let steps: [(MenuCommandPayload, String)] = [
            (MenuCommandPayload(action: .playPause), "togglePlayPause"),
            (MenuCommandPayload(action: .nextTrack), "skipToNextSong"),
            (MenuCommandPayload(action: .previousTrack), "skipToPreviousSong"),
            (MenuCommandPayload(action: .shuffleQueue), "shuffleUpcomingSongs"),
            (MenuCommandPayload(action: .like), "toggleLike t1"),
            (MenuCommandPayload(action: .goToAlbum), "goToAlbum al1"),
            (MenuCommandPayload(action: .importSongs), "importSongs"),
            (MenuCommandPayload(action: .importPlaylist), "importPlaylist"),
            // File's New Playlist… makes an empty one; the one in Add to
            // Playlist > takes the playing song.
            (MenuCommandPayload(action: .newPlaylist), "addToNewPlaylist  named "),
            (MenuCommandPayload(action: .newPlaylist, parent: .addToPlaylist), "addToNewPlaylist t1 named "),
            (
                MenuCommandPayload(
                    action: .addToPlaylist,
                    parent: .addToPlaylist,
                    choice: "playlist:\(MenuFixtures.mixID.uuidString)",
                ),
                "addToPlaylist t1 \(MenuFixtures.mixID.uuidString)",
            ),
        ]
        var expected: [String] = []
        for (payload, call) in steps {
            harness.center.perform(payload)
            expected.append(call)
            await waitUntil("\(payload.action.rawValue) ran") { harness.performer.calls == expected }
        }
        #expect(harness.page.calls.isEmpty)
    }

    @Test
    func `a command that is off performs nothing`() async {
        let harness = CommandHarness(facts: MenuFixtures.facts())
        harness.center.perform(MenuCommandPayload(action: .playPause))
        harness.center.perform(MenuCommandPayload(action: .like))
        harness.center.perform(MenuCommandPayload(action: .selectAll))
        harness.center.perform(MenuCommandPayload(action: .deleteFromLibrary))
        // A pick that is not in the plan.
        harness.source.quick = Self.playing()
        harness.center.perform(MenuCommandPayload(action: .goToArtist, parent: .goToArtist, choice: "artist:nobody"))
        await Task.yield()
        await Task.yield()
        #expect(harness.performer.calls.isEmpty)
        #expect(harness.page.calls.isEmpty)
    }

    @Test
    func `Select All and Delete go to the page in Select mode`() {
        let harness = CommandHarness(facts: MenuFixtures.facts())
        harness.page.menuCommandSelection = MenuCommandSelection(selectedCount: 2, rowCount: 5)
        #expect(harness.center.canPerform(MenuCommands.selectAllSelector, sender: nil) == true)
        harness.center.performEdit(MenuCommands.selectAllSelector)
        harness.center.performEdit(MenuCommands.deleteSelector)
        #expect(harness.page.calls == ["selectAll", "delete"])
        // The page asks its own question; the host is not involved.
        #expect(harness.performer.calls.isEmpty)
    }

    @Test
    func `the player's verbs reach the player`() async throws {
        let player = try await PlaybackHarness.playing(trackCount: 3)
        let controller = player.controller
        let host = MenuHost(
            environment: TestLibrarySandbox().makeEnvironment(),
            viewController: UIViewController(),
            place: MenuPlace(.nowPlaying),
            playbackController: controller,
        )
        let fact = MenuPlayerFact(controller.latestSnapshot)
        #expect(fact.song?.trackID == "track-0")
        #expect(fact.isPlaying)
        #expect(fact.canGoNext)
        #expect(fact.canShuffle)

        host.skipToNextSong()
        try await waitUntil(controller.latestSnapshot.currentTrack?.id == "track-1")
        host.skipToPreviousSong()
        try await waitUntil(controller.latestSnapshot.currentTrack?.id == "track-0")
        host.togglePlayPause()
        try await waitUntil(!MenuPlayerFact(controller.latestSnapshot).isPlaying)
        host.togglePlayPause()
        try await waitUntil(MenuPlayerFact(controller.latestSnapshot).isPlaying)

        let upcoming = Set(controller.latestSnapshot.upcoming.map(\.id))
        await host.shuffleUpcomingSongs()
        #expect(Set(controller.latestSnapshot.upcoming.map(\.id)) == upcoming)
        #expect(controller.latestSnapshot.currentTrack?.id == "track-0")
    }

    // MARK: Building

    @Test
    func `Controls and Song are built from the plan`() throws {
        let harness = CommandHarness(facts: Self.playing())
        let resolve: (MenuCommands.Entry) -> (node: MenuPlanNode?, state: MenuCommandState) = {
            harness.center.resolve($0)
        }

        let controls = MenuCommands.children(of: .controls, resolve: resolve).compactMap { $0 as? UIMenu }
        #expect(controls.map { $0.children.compactMap { ($0 as? UICommand)?.title } } == [
            [String(localized: "Pause"), String(localized: "Next"), String(localized: "Previous")],
            [String(localized: "Shuffle")],
        ])

        let song = MenuCommands.children(of: .song, resolve: resolve).compactMap { $0 as? UIMenu }
        #expect(song.count == 2)
        let addToPlaylist = try #require(song.last?.children.first as? UIMenu)
        #expect(addToPlaylist.title == String(localized: "Add to Playlist"))
        let picks = commandTitles(in: addToPlaylist)
        #expect(picks.contains("Mix"))
        #expect(picks.contains(String(localized: "New Playlist…")))
    }

    @Test
    func `Select All and Delete take the system's places in Edit`() {
        let cut = UICommand(title: "Cut", action: #selector(UIResponderStandardEditActions.cut(_:)))
        let systemSelectAll = UIKeyCommand(
            title: "Select All",
            action: MenuCommands.selectAllSelector,
            input: "a",
            modifierFlags: .command,
        )
        let ours = [
            UIKeyCommand(title: "Select All", action: MenuCommands.selectAllSelector, input: "a", modifierFlags: .command),
            UIKeyCommand(title: "Delete", action: MenuCommands.deleteSelector, input: UIKeyCommand.inputDelete, modifierFlags: []),
        ]
        let children = MenuCommands.editChildren([cut, systemSelectAll], replacingWith: ours)
        #expect(children.count == 3)
        #expect(children[0] === cut)
        #expect(children[1] === ours[0])
        // The system had no Delete: ours goes last.
        #expect(children[2] === ours[1])
    }

    @Test
    func `a payload names its action, and a pick its submenu and choice`() {
        let plain = MenuCommandPayload(action: .playPause)
        #expect(plain.propertyList as? String == "playPause")
        #expect(MenuCommandPayload(propertyList: plain.propertyList) == plain)

        let pick = MenuCommandPayload(action: .addToPlaylist, parent: .addToPlaylist, choice: "playlist:x")
        #expect(pick.propertyList as? [String: String] == ["action": "addToPlaylist", "parent": "addToPlaylist", "choice": "playlist:x"])
        #expect(MenuCommandPayload(propertyList: pick.propertyList) == pick)

        #expect(MenuCommandPayload(propertyList: "notAnAction") == nil)
        #expect(MenuCommandPayload(propertyList: nil) == nil)
        #expect(MenuCommandPayload.choiceID(for: .artist(MenuFixtures.adele)) == "artist:\(MenuFixtures.adele.key)")
        #expect(MenuCommandPayload.choiceID(for: .none) == nil)
    }

    @Test
    func `text fields and editable text views count as typing`() {
        #expect(MenuCommands.isTextEntry(UITextField()))
        #expect(MenuCommands.isTextEntry(UISearchTextField()))
        let readOnly = UITextView()
        readOnly.isEditable = false
        #expect(!MenuCommands.isTextEntry(readOnly))
        #expect(MenuCommands.isTextEntry(UITextView()))
        #expect(!MenuCommands.isTextEntry(UITableView()))
        #expect(!MenuCommands.isTextEntry(nil))
    }

    /// The titles are the catalogue's keys, so this runs in English.
    @Test(.enabled(if: Bundle.main.preferredLocalizations.first == "en"))
    func `every menu and command title is translated`() throws {
        let path = try #require(Bundle.main.path(forResource: "zh-Hans", ofType: "lproj"))
        let chinese = try #require(Bundle(path: path))
        let missing = "\u{1}missing"
        var titles = Set(MenuCommands.Menu.allCases.map(MenuCommands.title(of:)))
        for facts in [MenuFixtures.facts(), Self.playing(), Self.playing(isPlaying: false, liked: true)] {
            let harness = CommandHarness(facts: facts)
            for entry in MenuCommands.entries {
                if let state = harness.center.state(for: MenuCommandPayload(action: entry.action)) {
                    titles.insert(state.title)
                }
            }
        }
        for title in titles {
            let translated = chinese.localizedString(forKey: title, value: missing, table: nil)
            #expect(translated != missing && translated != title, "\(title) has no Chinese title")
        }
    }

    // MARK: Fixtures

    /// `hello` playing (or paused), with a song before it and two after.
    static func playing(isPlaying: Bool = true, liked: Bool = false) -> MenuFacts {
        var facts = MenuFixtures.facts(liked: liked)
        facts.player = MenuPlayerFact(
            song: MenuFixtures.hello,
            isPlaying: isPlaying,
            canGoNext: true,
            canGoPrevious: true,
            canShuffle: true,
        )
        return facts
    }

    private func commandTitles(in menu: UIMenu) -> [String] {
        menu.children.flatMap { element -> [String] in
            if let section = element as? UIMenu {
                return commandTitles(in: section)
            }
            return (element as? UICommand).map { [$0.title] } ?? []
        }
    }
}

/// A list in Select mode, as the Edit menu sees it.
@MainActor
private final class FakeSelectionPage: MenuSelectionCommandTarget {
    var menuCommandSelection: MenuCommandSelection?
    private(set) var calls: [String] = []

    func selectAllForMenuCommand() {
        calls.append("selectAll")
    }

    func deleteSelectionForMenuCommand() {
        calls.append("delete")
    }
}

/// A window's command center on fixed facts, a recording performer and a
/// page that may be in Select mode.
@MainActor
private final class CommandHarness {
    let sandbox = TestLibrarySandbox()
    let performer = RecordingMenuPerformer()
    let source: FakeMenuFactsSource
    let page = FakeSelectionPage()
    let host: MenuHost
    var isEditingText = false
    var isCovered = false
    private(set) var rebuilds = 0

    lazy var center: MenuCommandCenter = {
        let center = MenuCommandCenter(
            host: host,
            context: { [unowned self] in
                MenuCommandContext(
                    isEditingText: isEditingText,
                    isCovered: isCovered,
                    selection: page.menuCommandSelection,
                )
            },
            selectionPage: { [unowned self] in page },
        )
        center.onNeedsRebuild = { [unowned self] in rebuilds += 1 }
        return center
    }()

    init(facts: MenuFacts, loadedLater: MenuFacts = MenuFacts(loaded: [])) {
        source = FakeMenuFactsSource(quick: facts, loadedLater: loadedLater)
        host = MenuHost(
            environment: sandbox.makeEnvironment(),
            viewController: UIViewController(),
            place: MenuPlace(.nowPlaying),
            factsSource: source,
            performer: performer,
        )
    }

    func state(_ action: MenuActionID) -> MenuCommandState? {
        center.state(for: MenuCommandPayload(action: action))
    }

    /// The menu bar's commands that are on now, in menu order.
    var enabled: [MenuActionID] {
        MenuCommands.entries.map(\.action).filter { state($0)?.isEnabled == true }
    }
}
