//
//  MenuCommands.swift
//  MuseAmp
//
//  Created by @Lakr233 on 2026/12/17.
//

import Combine
import UIKit

// The Mac menu bar and the iPad (and Duo) keyboard shortcut list, built
// from the catalogue: each command takes its title, symbol and key from the
// action's one declaration. Every command carries its action's raw value
// (`propertyList`) and goes up the responder chain to
// `performMenuCommand(_:)`, which `AppDelegate` answers through the
// window's `MenuCommandCenter`. Select All and Delete keep the system's
// edit selectors, so a text field still selects and deletes its own text.

/// The responder-chain entry point of every menu bar and keyboard command.
@objc
@MainActor
protocol MenuCommandResponder {
    func performMenuCommand(_ sender: UICommand)
}

/// How far the page on screen is into Select mode.
nonisolated struct MenuCommandSelection: Hashable, Sendable {
    var selectedCount: Int
    var rowCount: Int
}

/// A page with a Select mode. The Edit menu's Select All and Delete act on
/// the page on screen through this; a page gains them by conforming.
@MainActor
protocol MenuSelectionCommandTarget: AnyObject {
    /// Nil outside Select mode.
    var menuCommandSelection: MenuCommandSelection? { get }
    func selectAllForMenuCommand()
    /// The page's own Delete for its selection, with the same question
    /// its Select mode "…" asks.
    func deleteSelectionForMenuCommand()
}

/// What the window shows besides the facts.
nonisolated struct MenuCommandContext: Hashable, Sendable {
    /// A text field or an editable text view has focus.
    var isEditingText = false
    /// A sheet or an alert covers the window.
    var isCovered = false
    /// The page on screen, in Select mode; nil otherwise.
    var selection: MenuCommandSelection?
}

/// What a command shows now.
nonisolated struct MenuCommandState: Hashable, Sendable {
    var title: String
    var symbol: String
    var isEnabled: Bool
}

/// What a command carries: its action, and for a submenu pick the submenu
/// and the pick (a playlist, an artist).
nonisolated struct MenuCommandPayload: Hashable, Sendable {
    var action: MenuActionID
    /// The submenu's action, for a pick inside one.
    var parent: MenuActionID?
    /// The pick's argument, as `choiceID(for:)` names it.
    var choice: String?

    init(action: MenuActionID, parent: MenuActionID? = nil, choice: String? = nil) {
        self.action = action
        self.parent = parent
        self.choice = choice
    }

    /// The action's raw value; a dictionary for a submenu pick, so the
    /// pick's New Playlist… differs from File's.
    var propertyList: Any {
        guard parent != nil || choice != nil else {
            return action.rawValue
        }
        var list = ["action": action.rawValue]
        list["parent"] = parent?.rawValue
        list["choice"] = choice
        return list
    }

    init?(propertyList: Any?) {
        if let raw = propertyList as? String, let action = MenuActionID(rawValue: raw) {
            self.init(action: action)
            return
        }
        guard let list = propertyList as? [String: String],
              let raw = list["action"], let action = MenuActionID(rawValue: raw)
        else {
            return nil
        }
        self.init(
            action: action,
            parent: list["parent"].flatMap(MenuActionID.init(rawValue:)),
            choice: list["choice"],
        )
    }

    static func choiceID(for argument: MenuArgument) -> String? {
        switch argument {
        case .none: nil
        case let .playlist(id): "playlist:\(id.uuidString)"
        case let .artist(artist): "artist:\(artist.key)"
        case let .text(text): "text:\(text)"
        }
    }
}

@MainActor
enum MenuCommands {
    nonisolated enum Menu: CaseIterable, Hashable, Sendable {
        case file
        case song
        case controls
        case edit
    }

    /// What a command is about.
    nonisolated enum Target: Hashable, Sendable {
        /// Planned as on the page whose "…" offers it (File).
        case page(MenuPage, MenuPlace.Screen)
        /// The player (Controls).
        case player
        /// The playing song (Song).
        case playingSong
        /// The page on screen in Select mode (Edit).
        case selection
    }

    nonisolated struct Entry: Hashable, Sendable {
        var action: MenuActionID
        var target: Target
    }

    // MARK: - The menus, declared once

    static func sections(of menu: Menu) -> [[Entry]] {
        switch menu {
        case .file:
            [[
                Entry(action: .newPlaylist, target: .page(.playlists, .playlists)),
                Entry(action: .importSongs, target: .page(.songs(artistKey: nil), .songs(artistKey: nil))),
                Entry(action: .importPlaylist, target: .page(.playlists, .playlists)),
            ]]
        case .song:
            [[.like], [.addToPlaylist, .goToAlbum, .goToArtist]]
                .map { $0.map { Entry(action: $0, target: .playingSong) } }
        case .controls:
            [[.playPause, .nextTrack, .previousTrack], [.shuffleQueue]]
                .map { $0.map { Entry(action: $0, target: .player) } }
        case .edit:
            [[
                Entry(action: .selectAll, target: .selection),
                Entry(action: .deleteFromLibrary, target: .selection),
            ]]
        }
    }

    static var entries: [Entry] {
        Menu.allCases.flatMap { sections(of: $0).flatMap(\.self) }
    }

    static func entry(for action: MenuActionID) -> Entry? {
        entries.first { $0.action == action }
    }

    static func title(of menu: Menu) -> String {
        switch menu {
        case .file: String(localized: "File")
        case .song: String(localized: "Song")
        case .controls: String(localized: "Controls")
        case .edit: String(localized: "Edit")
        }
    }

    static func identifier(of menu: Menu) -> UIMenu.Identifier {
        switch menu {
        case .file: UIMenu.Identifier("museamp.menu.file")
        case .song: UIMenu.Identifier("museamp.menu.song")
        case .controls: UIMenu.Identifier("museamp.menu.controls")
        case .edit: UIMenu.Identifier("museamp.menu.edit")
        }
    }

    // MARK: - Requests and states

    /// The request a target's commands are planned with. The playing song
    /// is shown in Now Playing, so Go to Album and Go to Artist open from
    /// the player. Nil for Select mode (the page answers) and for the
    /// Song menu with nothing playing.
    static func request(for target: Target, playingSong: SongRef?) -> MenuRequest? {
        switch target {
        case let .page(page, screen):
            MenuRequest(subject: .page(page), place: MenuPlace(screen), surface: .menuBar)
        case .player:
            MenuRequest(subject: .page(.nowPlaying), place: MenuPlace(.nowPlaying), surface: .menuBar)
        case .playingSong:
            playingSong.map {
                MenuRequest(subject: .song($0), place: MenuPlace(.nowPlaying), surface: .menuBar)
            }
        case .selection:
            nil
        }
    }

    /// The command for `entry` as it should show: the planned item's
    /// title and symbol, off when the plan does not offer it.
    static func state(
        of entry: Entry,
        node: MenuPlanNode?,
        facts: MenuFacts,
        context: MenuCommandContext,
    ) -> MenuCommandState {
        let action = MenuCatalogue.action(entry.action)
        let subject = MenuSubject.page(.nowPlaying)
        var state = MenuCommandState(
            // Edit's Delete deletes whatever the page selected (songs,
            // albums, playlists), so it takes the swipe's short title.
            title: entry.target == .selection
                ? action.shortTitle ?? action.title(facts, subject)
                : action.title(facts, subject),
            symbol: action.symbol(facts, subject),
            isEnabled: false,
        )
        switch entry.target {
        case .selection:
            let selection = context.selection
            switch entry.action {
            case .selectAll:
                state.isEnabled = selection.map { $0.selectedCount < $0.rowCount } ?? false
            default:
                state.isEnabled = (selection?.selectedCount ?? 0) > 0
            }
        case .page, .player, .playingSong:
            switch node {
            case let .item(item)?:
                state.title = item.title
                state.symbol = item.symbol
                state.isEnabled = !item.isDisabled
            case let .submenu(submenu)?:
                state.title = submenu.title
                state.symbol = submenu.symbol
                state.isEnabled = true
            case let .pending(_, title)?:
                // Go to Artist before the credits are read.
                state.title = title
            case nil:
                break
            }
        }
        if context.isEditingText, entry.target == .selection || action.key?.editsText == true {
            state.isEnabled = false
        }
        if context.isCovered, !worksUnderSheet(entry) {
            state.isEnabled = false
        }
        return state
    }

    /// The player's controls and Like change nothing on screen, so they
    /// work while a sheet or an alert is up; the rest open something.
    static func worksUnderSheet(_ entry: Entry) -> Bool {
        entry.target == .player || entry.action == .like
    }

    /// The planned item a command performs: the item itself, or the pick
    /// inside its submenu.
    static func item(for payload: MenuCommandPayload, in node: MenuPlanNode?) -> MenuPlanItem? {
        switch node {
        case let .item(item)? where payload.parent == nil && item.action == payload.action:
            item
        case let .submenu(submenu)? where payload.parent == submenu.action:
            submenu.sections.flatMap(\.self).first { item in
                item.action == payload.action
                    && MenuCommandPayload.choiceID(for: item.argument) == payload.choice
            }
        default:
            nil
        }
    }

    // MARK: - Commands

    static let performSelector = #selector(MenuCommandResponder.performMenuCommand(_:))
    static let selectAllSelector = #selector(UIResponderStandardEditActions.selectAll(_:))
    static let deleteSelector = #selector(UIResponderStandardEditActions.delete(_:))

    /// What a command calls: Edit's two keep the system's selectors, so a
    /// text field with focus selects and deletes its own text.
    static func selector(for entry: Entry) -> Selector {
        guard entry.target == .selection else {
            return performSelector
        }
        return entry.action == .selectAll ? selectAllSelector : deleteSelector
    }

    /// The Edit command a system edit selector stands for.
    static func editAction(for selector: Selector) -> MenuActionID? {
        switch selector {
        case selectAllSelector: .selectAll
        case deleteSelector: .deleteFromLibrary
        default: nil
        }
    }

    static func command(for entry: Entry, state: MenuCommandState) -> UICommand {
        let action = MenuCatalogue.action(entry.action)
        let payload = MenuCommandPayload(action: entry.action)
        let image = UIImage(systemName: state.symbol)
        guard let key = action.key else {
            return UICommand(
                title: state.title,
                image: image,
                action: selector(for: entry),
                propertyList: payload.propertyList,
            )
        }
        let command = UIKeyCommand(
            title: state.title,
            image: image,
            action: selector(for: entry),
            input: key.keyInput,
            modifierFlags: key.modifierFlags,
            propertyList: payload.propertyList,
        )
        // The ⌘ shortcut list on iPad shows it.
        command.discoverabilityTitle = state.title
        if key.input == .space {
            // Space would otherwise scroll a list or press the focused row.
            // A text field still types it: the command is off then.
            command.wantsPriorityOverSystemBehavior = true
        }
        return command
    }

    /// A submenu's picks (Add to Playlist >, Go to Artist >): no keys, and
    /// each names its submenu, so New Playlist… there is not File's.
    static func menu(for submenu: MenuPlanSubmenu) -> UIMenu {
        UIMenu(
            title: submenu.title,
            image: UIImage(systemName: submenu.symbol),
            children: submenu.sections.map { section in
                UIMenu(options: .displayInline, children: section.map { item in
                    UICommand(
                        title: item.title,
                        image: UIImage(systemName: item.symbol),
                        action: performSelector,
                        propertyList: MenuCommandPayload(
                            action: item.action,
                            parent: submenu.action,
                            choice: MenuCommandPayload.choiceID(for: item.argument),
                        ).propertyList,
                        attributes: item.isDisabled ? .disabled : [],
                    )
                })
            },
        )
    }

    /// A menu's children: inline sections of commands, a submenu where the
    /// plan has one. `resolve` plans an entry now.
    static func children(
        of menu: Menu,
        resolve: (Entry) -> (node: MenuPlanNode?, state: MenuCommandState),
    ) -> [UIMenuElement] {
        sections(of: menu).map { section in
            UIMenu(options: .displayInline, children: section.map { entry -> UIMenuElement in
                let (node, state) = resolve(entry)
                if case let .submenu(submenu)? = node {
                    return Self.menu(for: submenu)
                }
                return command(for: entry, state: state)
            })
        }
    }

    // MARK: - Building

    /// Adds File's commands at its top, Song after Edit, Controls after
    /// View, and puts Select All and Delete in place of the system's own
    /// (same selectors). The other system menus stay as they are.
    static func build(
        _ builder: any UIMenuBuilder,
        resolve: (Entry) -> (node: MenuPlanNode?, state: MenuCommandState),
    ) {
        let file = UIMenu(
            options: .displayInline,
            children: children(of: .file, resolve: resolve),
        )
        let song = UIMenu(
            title: title(of: .song),
            identifier: identifier(of: .song),
            children: children(of: .song, resolve: resolve),
        )
        let controls = UIMenu(
            title: title(of: .controls),
            identifier: identifier(of: .controls),
            children: children(of: .controls, resolve: resolve),
        )
        let editCommands = sections(of: .edit).flatMap(\.self).map { entry in
            command(for: entry, state: resolve(entry).state)
        }

        if builder.menu(for: .file) != nil {
            builder.insertChild(file, atStartOfMenu: .file)
        } else if builder.menu(for: .edit) != nil {
            builder.insertSibling(
                UIMenu(title: title(of: .file), identifier: identifier(of: .file), children: [file]),
                beforeMenu: .edit,
            )
        }

        if builder.menu(for: .edit) != nil {
            builder.insertSibling(song, afterMenu: .edit)
        } else if builder.menu(for: identifier(of: .file)) != nil {
            builder.insertSibling(song, afterMenu: identifier(of: .file))
        } else if builder.menu(for: .file) != nil {
            builder.insertSibling(song, afterMenu: .file)
        }
        if builder.menu(for: .view) != nil {
            builder.insertSibling(controls, afterMenu: .view)
        } else if builder.menu(for: song.identifier) != nil {
            builder.insertSibling(controls, afterMenu: song.identifier)
        }

        if builder.menu(for: .standardEdit) != nil {
            builder.replaceChildren(ofMenu: .standardEdit) { children in
                editChildren(children, replacingWith: editCommands)
            }
        } else if builder.menu(for: .edit) != nil {
            builder.insertChild(
                UIMenu(identifier: identifier(of: .edit), options: .displayInline, children: editCommands),
                atEndOfMenu: .edit,
            )
        }
    }

    /// The system's Edit section with Select All and Delete swapped for
    /// ours, in place; added at the end when the system has none.
    static func editChildren(
        _ children: [UIMenuElement],
        replacingWith commands: [UICommand],
    ) -> [UIMenuElement] {
        var remaining = commands
        var result = children.map { element -> UIMenuElement in
            guard let system = element as? UICommand,
                  let index = remaining.firstIndex(where: { $0.action == system.action })
            else {
                return element
            }
            return remaining.remove(at: index)
        }
        result.append(contentsOf: remaining as [UIMenuElement])
        return result
    }

    // MARK: - Focus

    /// Whether a text field or an editable text view has focus.
    static func isEditingText() -> Bool {
        let probe = FirstResponderProbe()
        UIApplication.shared.sendAction(#selector(UIResponder.reportFirstResponder(_:)), to: nil, from: probe, for: nil)
        return isTextEntry(probe.responder)
    }

    static func isTextEntry(_ responder: UIResponder?) -> Bool {
        switch responder {
        case let textView as UITextView:
            textView.isEditable
        case is UIKeyInput:
            true
        default:
            false
        }
    }
}

/// Finds the first responder: the action goes to it first.
@MainActor
final class FirstResponderProbe: NSObject {
    weak var responder: UIResponder?
}

extension UIResponder {
    @objc func reportFirstResponder(_ sender: Any?) {
        (sender as? FirstResponderProbe)?.responder = self
    }
}

extension MenuKey {
    var keyInput: String {
        switch input {
        case let .character(character): character
        case .space: " "
        case .leftArrow: UIKeyCommand.inputLeftArrow
        case .rightArrow: UIKeyCommand.inputRightArrow
        case .delete: UIKeyCommand.inputDelete
        }
    }

    var modifierFlags: UIKeyModifierFlags {
        command ? .command : []
    }
}

// MARK: - The window's commands

/// Plans, checks and performs the window's commands. `AppDelegate` asks it
/// from the responder chain; the root owns it. Everything a command does
/// goes through the menu host, as a pick in a menu would, except Select
/// mode's two, which the page on screen carries out.
@MainActor
final class MenuCommandCenter {
    let host: MenuHost
    private let readContext: @MainActor () -> MenuCommandContext
    private let selectionPage: @MainActor () -> MenuSelectionCommandTarget?
    /// Builds the menu bar again: the playing song, its artists or the
    /// playlists changed.
    var onNeedsRebuild: @MainActor () -> Void = {
        UIMenuSystem.main.setNeedsRebuild()
    }

    /// The playing song's artists for Go to Artist, read once per song.
    private var credits: (trackID: String, artists: [ArtistReference])?
    private var creditsTask: Task<Void, Never>?
    private var cancellables: Set<AnyCancellable> = []
    private nonisolated(unsafe) var playlistsObserver: NSObjectProtocol?

    init(
        host: MenuHost,
        context: @escaping @MainActor () -> MenuCommandContext,
        selectionPage: @escaping @MainActor () -> MenuSelectionCommandTarget?,
    ) {
        self.host = host
        readContext = context
        self.selectionPage = selectionPage
    }

    deinit {
        if let playlistsObserver {
            NotificationCenter.default.removeObserver(playlistsObserver)
        }
    }

    /// Follows the playing song and the playlists, so the Song menu lists
    /// the right ones.
    func start() {
        guard cancellables.isEmpty else {
            return
        }
        host.playbackController.$snapshot
            .map { $0.currentTrack?.id }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.playingSongDidChange()
            }
            .store(in: &cancellables)
        playlistsObserver = NotificationCenter.default.addObserver(
            forName: .playlistsDidChange,
            object: host.environment.playlistStore,
            queue: .main,
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.onNeedsRebuild()
            }
        }
    }

    // MARK: Planning

    var playingSong: SongRef? {
        guard let request = MenuCommands.request(for: .player, playingSong: nil) else {
            return nil
        }
        return host.factsSource.quickFacts(for: request).player.song
    }

    /// The entry planned now: its request, facts and node.
    func plan(_ entry: MenuCommands.Entry) -> (request: MenuRequest, facts: MenuFacts, node: MenuPlanNode?)? {
        guard let request = MenuCommands.request(for: entry.target, playingSong: playingSong) else {
            return nil
        }
        var facts = host.factsSource.quickFacts(for: request)
        if case let .song(song) = request.subject, let credits, credits.trackID == song.trackID {
            facts.credits[song.trackID] = credits.artists
            facts.loaded.insert(.credits)
        }
        return (request, facts, MenuPlanner.node(for: entry.action, request: request, facts: facts))
    }

    func resolve(
        _ entry: MenuCommands.Entry,
        context: MenuCommandContext? = nil,
    ) -> (node: MenuPlanNode?, state: MenuCommandState) {
        let context = context ?? readContext()
        let planned = plan(entry)
        let facts = planned?.facts ?? MenuFacts()
        let state = MenuCommands.state(of: entry, node: planned?.node, facts: facts, context: context)
        return (planned?.node, state)
    }

    /// The state of the command carrying `payload`; nil when it is not
    /// one of the menu bar's.
    func state(for payload: MenuCommandPayload) -> MenuCommandState? {
        guard let entry = MenuCommands.entry(for: payload.parent ?? payload.action) else {
            return nil
        }
        let context = readContext()
        let (node, state) = resolve(entry, context: context)
        guard payload.parent != nil else {
            return state
        }
        // A pick inside Add to Playlist > or Go to Artist >.
        guard state.isEnabled, let item = MenuCommands.item(for: payload, in: node) else {
            return MenuCommandState(title: state.title, symbol: state.symbol, isEnabled: false)
        }
        return MenuCommandState(title: item.title, symbol: item.symbol, isEnabled: !item.isDisabled)
    }

    // MARK: Responder chain

    /// Whether a responder can take `action` now; nil when it is not a
    /// menu bar command. Off means the key goes on to whatever has focus,
    /// so Space types in a text field.
    func canPerform(_ action: Selector, sender: Any?) -> Bool? {
        if let command = sender as? UICommand, command.action == action,
           let payload = MenuCommandPayload(propertyList: command.propertyList)
        {
            return state(for: payload)?.isEnabled
        }
        if action == MenuCommands.performSelector {
            return false
        }
        guard let edit = MenuCommands.editAction(for: action) else {
            return nil
        }
        return state(for: MenuCommandPayload(action: edit))?.isEnabled
    }

    /// Titles a command as it shows now: Play or Pause, Like or Unlike.
    func validate(_ command: UICommand) {
        guard let payload = MenuCommandPayload(propertyList: command.propertyList),
              let state = state(for: payload)
        else {
            return
        }
        command.title = state.title
        command.image = UIImage(systemName: state.symbol)
        if let keyCommand = command as? UIKeyCommand {
            keyCommand.discoverabilityTitle = state.title
        }
        if state.isEnabled {
            command.attributes.remove(.disabled)
        } else {
            command.attributes.insert(.disabled)
        }
    }

    /// Carries out a command: as a pick from a menu through the host, or
    /// on the page for Select mode. Nothing happens when it is off now.
    func perform(_ payload: MenuCommandPayload) {
        guard let entry = MenuCommands.entry(for: payload.parent ?? payload.action),
              state(for: payload)?.isEnabled == true
        else {
            AppLog.info(self, "perform \(payload.action.rawValue) skipped: not offered now")
            return
        }
        if entry.target == .selection {
            guard let page = selectionPage() else {
                return
            }
            AppLog.info(self, "perform \(payload.action.rawValue) on the page in Select mode")
            if entry.action == .selectAll {
                page.selectAllForMenuCommand()
            } else {
                page.deleteSelectionForMenuCommand()
            }
            return
        }
        guard let planned = plan(entry),
              let item = MenuCommands.item(for: payload, in: planned.node)
        else {
            return
        }
        host.place = planned.request.place
        host.perform(item, request: planned.request, facts: planned.facts)
    }

    func perform(_ command: UICommand) {
        guard let payload = MenuCommandPayload(propertyList: command.propertyList) else {
            return
        }
        perform(payload)
    }

    /// Select All or Delete from the system's edit selectors.
    func performEdit(_ action: Selector) {
        guard let edit = MenuCommands.editAction(for: action) else {
            return
        }
        perform(MenuCommandPayload(action: edit))
    }

    // MARK: Building

    func build(_ builder: any UIMenuBuilder) {
        let context = readContext()
        MenuCommands.build(builder) { resolve($0, context: context) }
    }

    private func playingSongDidChange() {
        creditsTask?.cancel()
        credits = nil
        onNeedsRebuild()
        guard let song = playingSong,
              let request = MenuCommands.request(for: .playingSong, playingSong: song)
        else {
            return
        }
        creditsTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let loaded = await host.factsSource.facts([.credits], for: request)
            guard !Task.isCancelled, playingSong?.trackID == song.trackID else { return }
            credits = (song.trackID, loaded.credits[song.trackID] ?? [])
            onNeedsRebuild()
        }
    }
}
