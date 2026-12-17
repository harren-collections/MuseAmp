//
//  MenuHost+Commands.swift
//  MuseAmp
//
//  Created by @Lakr233 on 2026/12/17.
//

import UIKit

// The verbs of the menu bar and keyboard commands. The player's go to the
// player, the one place playback is handled; the imports open the pickers
// the root keeps; Select All asks the page in Select mode.

extension MenuHost {
    func togglePlayPause() {
        playbackController.togglePlayPause()
    }

    func skipToNextSong() {
        playbackController.next()
    }

    func skipToPreviousSong() {
        playbackController.previous()
    }

    func shuffleUpcomingSongs() async {
        await playbackController.shuffleUpcomingQueue()
    }

    func importSongs() {
        guard let main = mainController else {
            AppLog.warning(self, "importSongs skipped: no main controller")
            return
        }
        main.presentSongImport()
    }

    func importPlaylist() {
        guard let main = mainController else {
            AppLog.warning(self, "importPlaylist skipped: no main controller")
            return
        }
        main.presentPlaylistImport()
    }

    func selectAll() {
        guard let page = viewController as? MenuSelectionCommandTarget else {
            AppLog.warning(self, "selectAll skipped: the page has no Select mode")
            return
        }
        page.selectAllForMenuCommand()
    }

    /// The root, which keeps the import pickers alive while they are open.
    private var mainController: MainController? {
        if let main = viewController as? MainController {
            return main
        }
        return viewController?.view.window?.rootViewController as? MainController
    }
}
