//
//  MenuCatalogue+Commands.swift
//  MuseAmp
//
//  Created by @Lakr233 on 2026/12/17.
//

import Foundation

/// A key on the Mac menu bar and in the iPad shortcut list, declared on its
/// action (`MenuAction.key`). `MenuCommands` turns it into a `UIKeyCommand`.
nonisolated struct MenuKey: Hashable, Sendable {
    nonisolated enum Input: Hashable, Sendable {
        case character(String)
        case space
        case leftArrow
        case rightArrow
        /// ⌫
        case delete
    }

    var input: Input
    /// With ⌘.
    var command: Bool

    static let space = MenuKey(input: .space, command: false)
    static let delete = MenuKey(input: .delete, command: false)
    static let commandLeftArrow = MenuKey(input: .leftArrow, command: true)
    static let commandRightArrow = MenuKey(input: .rightArrow, command: true)

    static func command(_ character: String) -> MenuKey {
        MenuKey(input: .character(character), command: true)
    }

    /// Space, the arrows and ⌫ edit text. While a text field has focus
    /// (Search, a rename or New Playlist alert) they type there and the
    /// command stays off.
    var editsText: Bool {
        switch input {
        case .space, .leftArrow, .rightArrow, .delete:
            true
        case .character:
            false
        }
    }
}

extension MenuCatalogue {
    /// The actions only the menu bar and the keyboard offer today: the
    /// player's controls, the two imports and Select All. Phase 4 puts the
    /// imports and Select All in the pages' "…" too.
    static let commandActions: [MenuAction] = [
        MenuAction(
            id: .playPause,
            group: .play,
            title: { facts, _ in
                facts.player.isPlaying ? String(localized: "Pause") : String(localized: "Play")
            },
            symbol: { facts, _ in
                facts.player.isPlaying ? "pause.fill" : "play.fill"
            },
            key: .space,
            availability: { facts, request in
                MenuAction.player(request) && facts.player.song != nil ? .shown : .hidden
            },
            perform: { $0.performer.togglePlayPause() },
        ),
        MenuAction(
            id: .nextTrack,
            group: .play,
            title: MenuAction.fixed(String(localized: "Next")),
            symbol: MenuAction.fixed("forward.fill"),
            key: .commandRightArrow,
            availability: { facts, request in
                MenuAction.player(request) && facts.player.canGoNext ? .shown : .hidden
            },
            perform: { $0.performer.skipToNextSong() },
        ),
        MenuAction(
            id: .previousTrack,
            group: .play,
            title: MenuAction.fixed(String(localized: "Previous")),
            symbol: MenuAction.fixed("backward.fill"),
            key: .commandLeftArrow,
            availability: { facts, request in
                MenuAction.player(request) && facts.player.canGoPrevious ? .shown : .hidden
            },
            perform: { $0.performer.skipToPreviousSong() },
        ),
        MenuAction(
            id: .shuffleQueue,
            group: .play,
            // The queue's own Shuffle button: the songs after the current
            // one, once.
            title: MenuAction.fixed(String(localized: "Shuffle")),
            symbol: MenuAction.fixed("shuffle"),
            availability: { facts, request in
                MenuAction.player(request) && facts.player.canShuffle ? .shown : .hidden
            },
            perform: { await $0.performer.shuffleUpcomingSongs() },
        ),
        MenuAction(
            id: .importSongs,
            group: .library,
            title: MenuAction.fixed(String(localized: "Import Songs…")),
            symbol: MenuAction.fixed("plus"),
            key: .command("o"),
            availability: { _, request in
                // The library's pages, not an artist's songs.
                switch request.subject {
                case .page(.albums), .page(.artists), .page(.songs(artistKey: nil)):
                    .shown
                default:
                    .hidden
                }
            },
            perform: { $0.performer.importSongs() },
        ),
        MenuAction(
            id: .importPlaylist,
            group: .library,
            title: MenuAction.fixed(String(localized: "Import Playlist…")),
            symbol: MenuAction.fixed("square.and.arrow.down"),
            availability: { _, request in
                request.subject == .page(.playlists) ? .shown : .hidden
            },
            perform: { $0.performer.importPlaylist() },
        ),
        MenuAction(
            id: .selectAll,
            group: .library,
            title: MenuAction.fixed(String(localized: "Select All")),
            symbol: MenuAction.fixed("checkmark.circle"),
            key: .command("a"),
            availability: { _, request in
                request.place.isSelecting ? .shown : .hidden
            },
            perform: { $0.performer.selectAll() },
        ),
    ]
}

extension MenuAction {
    /// The player's controls act on the player: the Now Playing page.
    static func player(_ request: MenuRequest) -> Bool {
        request.subject == .page(.nowPlaying)
    }
}
