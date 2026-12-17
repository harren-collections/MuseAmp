//
//  MainController+MenuCommands.swift
//  MuseAmp
//
//  Created by @Lakr233 on 2026/12/17.
//

import LNPopupController
import UIKit

// The window's side of the menu bar and keyboard commands: what has focus,
// which page is on screen, and the two import pickers File opens.

extension MainController {
    func makeMenuCommandCenter() -> MenuCommandCenter {
        MenuCommandCenter(
            host: MenuHost(environment: environment, viewController: self, place: MenuPlace(.nowPlaying)),
            context: { [weak self] in
                self?.menuCommandContext ?? MenuCommandContext(isCovered: true)
            },
            selectionPage: { [weak self] in
                self?.menuSelectionPage
            },
        )
    }

    var menuCommandContext: MenuCommandContext {
        MenuCommandContext(
            isEditingText: MenuCommands.isEditingText(),
            isCovered: presentedViewController != nil,
            selection: menuSelectionPage?.menuCommandSelection,
        )
    }

    /// The page on top of the stack on screen, when it has a Select mode
    /// and nothing covers it (a sheet, an alert, Now Playing).
    var menuSelectionPage: MenuSelectionCommandTarget? {
        guard presentedViewController == nil else {
            return nil
        }
        let navigationController: UINavigationController?
        switch currentLayoutMode {
        case .compact:
            guard compactTabBarControllerIfLoaded?.popupPresentationState != .open else {
                return nil
            }
            navigationController = compactTabBarControllerIfLoaded?.selectedViewController as? UINavigationController
        case .relaxed, .catalyst:
            guard popupContainerController.popupPresentationState != .open else {
                return nil
            }
            navigationController = activeContentNavigationController
        case nil:
            return nil
        }
        return navigationController?.topViewController as? MenuSelectionCommandTarget
    }

    /// File › Import Songs…: the picker the "+" of Albums and Songs opens.
    func presentSongImport() {
        audioImportPresenter.presentPicker()
    }

    /// File › Import Playlist…: shows the playlist once it is in.
    func presentPlaylistImport() {
        playlistTransferCoordinator.presentImportPicker()
    }
}
