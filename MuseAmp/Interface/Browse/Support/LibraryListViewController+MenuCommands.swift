//
//  LibraryListViewController+MenuCommands.swift
//  MuseAmp
//
//  Created by @Lakr233 on 2026/12/17.
//

import UIKit

// Edit › Select All (⌘A) and Delete (⌫) on the menu bar and the keyboard,
// for a list in Select mode. Outside Select mode both are off.

extension LibraryListViewController: MenuSelectionCommandTarget {
    var menuCommandSelection: MenuCommandSelection? {
        guard isEditing, let dataSource else {
            return nil
        }
        return MenuCommandSelection(
            selectedCount: tableView.indexPathsForSelectedRows?.count ?? 0,
            rowCount: dataSource.snapshot().numberOfItems,
        )
    }

    func selectAllForMenuCommand() {
        guard isEditing, let dataSource else {
            return
        }
        for item in dataSource.snapshot().itemIdentifiers {
            guard let indexPath = dataSource.indexPath(for: item) else {
                continue
            }
            tableView.selectRow(at: indexPath, animated: false, scrollPosition: .none)
        }
        updateNavigationItems()
    }

    /// A list with a Select mode overrides this with the Delete its
    /// Select mode "…" offers, question included.
    @objc func deleteSelectionForMenuCommand() {
        AppLog.warning(self, "deleteSelectionForMenuCommand skipped: this list has no Delete")
    }
}
