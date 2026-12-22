import Foundation
import UIKit
import AlertUI
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import TelegramUIPreferences
import ItemListUI
import AccountContext
import AccountUtils
import PresentationDataUtils

private enum IsogramSettingToggle: Int32 {
    case lowercase
    case seconds
    case milliseconds
    case ghost
    case readReceipts
    case typing
    case deletedMessages
    case editedMessages
    case stickerSafety
    case aiActions
    case emergencyWipe
}

private enum IsogramSettingsAction: Int32, Equatable {
    case openHistory
    case clearHistory
    case setAIKey
    case setEmergencyCode
    case wipeNow
}

private final class IsogramSettingsControllerArguments {
    let update: (IsogramSettingToggle, Bool) -> Void
    let openHistory: () -> Void
    let clearHistory: () -> Void
    let setAIKey: () -> Void
    let setEmergencyCode: () -> Void
    let wipeNow: () -> Void

    init(
        update: @escaping (IsogramSettingToggle, Bool) -> Void,
        openHistory: @escaping () -> Void,
        clearHistory: @escaping () -> Void,
        setAIKey: @escaping () -> Void,
        setEmergencyCode: @escaping () -> Void,
        wipeNow: @escaping () -> Void
    ) {
        self.update = update
        self.openHistory = openHistory
        self.clearHistory = clearHistory
        self.setAIKey = setAIKey
        self.setEmergencyCode = setEmergencyCode
        self.wipeNow = wipeNow
    }
}

private enum IsogramSettingsSection: Int32 {
    case text
    case timestamp
    case privacy
    case history
    case security
}

private enum IsogramSettingsEntry: ItemListNodeEntry {
    case header(section: IsogramSettingsSection, text: String)
    case toggle(section: IsogramSettingsSection, id: IsogramSettingToggle, title: String, value: Bool)
    case action(section: IsogramSettingsSection, id: IsogramSettingsAction, title: String)
    case footer(section: IsogramSettingsSection, text: String)

    var section: ItemListSectionId {
        switch self {
        case let .header(section, _), let .toggle(section, _, _, _), let .action(section, _, _), let .footer(section, _):
            return section.rawValue
        }
    }

    var sortIndex: Int {
        switch self {
        case .header:
            return 0
        case let .toggle(_, id, _, _):
            return Int(id.rawValue) + 1
        case let .action(_, id, _):
            return 50 + Int(id.rawValue)
        case .footer:
            return 10
        }
    }

    var stableId: Int32 {
        switch self {
        case let .header(section, _):
            return section.rawValue * 100
        case let .toggle(section, id, _, _):
            return section.rawValue * 100 + id.rawValue + 1
        case let .action(section, id, _):
            return section.rawValue * 100 + 50 + id.rawValue
        case let .footer(section, _):
            return section.rawValue * 100 + 99
        }
    }

    static func < (lhs: IsogramSettingsEntry, rhs: IsogramSettingsEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! IsogramSettingsControllerArguments
        switch self {
        case let .header(_, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .toggle(_, id, title, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.update(id, value)
            })
        case let .action(_, id, title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: (id == .clearHistory || id == .wipeNow) ? .destructive : .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                switch id {
                case .openHistory:
                    arguments.openHistory()
                case .clearHistory:
                    arguments.clearHistory()
                case .setAIKey:
                    arguments.setAIKey()
                case .setEmergencyCode:
                    arguments.setEmergencyCode()
                case .wipeNow:
                    arguments.wipeNow()
                }
            })
        case let .footer(_, text):
            return ItemListTextItem(presentationData: presentationData, text: .markdown(text), sectionId: self.section)
        }
    }
}

private func isogramSettingsEntries(settings: IsogramSettings) -> [IsogramSettingsEntry] {
    return [
        .header(section: .text, text: "text & lowercase"),
        .toggle(section: .text, id: .lowercase, title: "lowercase all displayed text", value: settings.lowercaseEnabled),
        .footer(section: .text, text: "applies to localized strings, formatted text, and message bodies. stored content is not changed."),
        .header(section: .timestamp, text: "message timestamp"),
        .toggle(section: .timestamp, id: .seconds, title: "show seconds", value: settings.showSeconds),
        .toggle(section: .timestamp, id: .milliseconds, title: "show milliseconds", value: settings.showMilliseconds),
        .footer(section: .timestamp, text: "telegram timestamps have one-second precision. .000 indicates milliseconds are unavailable."),
        .header(section: .privacy, text: "ghost mode & privacy"),
        .toggle(section: .privacy, id: .ghost, title: "enable ghost mode", value: settings.ghostModeEnabled),
        .toggle(section: .privacy, id: .readReceipts, title: "suppress read receipts", value: settings.hideReadReceipts),
        .toggle(section: .privacy, id: .typing, title: "suppress typing and upload activity", value: settings.hideTypingActivity),
        .footer(section: .privacy, text: "read and typing requests are blocked locally. telegram may still show online activity from other requests. local chat hiding is available through IsogramMessageVault.setLocallyHidden(peerId:hidden:)."),
        .header(section: .history, text: "message history"),
        .action(section: .history, id: .openHistory, title: "view deleted and edited messages"),
        .action(section: .history, id: .clearHistory, title: "clear local message history"),
        .toggle(section: .history, id: .deletedMessages, title: "save deleted messages locally", value: settings.saveDeletedMessages),
        .toggle(section: .history, id: .editedMessages, title: "save previous edited versions", value: settings.saveEditedMessages),
        .footer(section: .history, text: "snapshots are captured before Postbox mutations, stored locally, and capped at 5,000 messages. server history is unchanged."),
        .header(section: .security, text: "novagram tweaks & security"),
        .toggle(section: .security, id: .stickerSafety, title: "protect animated media", value: settings.protectAnimatedMedia),
        .toggle(section: .security, id: .aiActions, title: "enable explicit AI actions", value: settings.aiActionsEnabled),
        .action(section: .security, id: .setAIKey, title: "set ai api key"),
        .toggle(section: .security, id: .emergencyWipe, title: "enable emergency wipe", value: settings.emergencyWipeEnabled),
        .action(section: .security, id: .setEmergencyCode, title: "set emergency code"),
        .action(section: .security, id: .wipeNow, title: "emergency wipe and sign out"),
        .footer(section: .security, text: "animated files over 15 mb or dimensions over 4096 px are not decoded. AI text is sent only when an action is explicitly requested. configure emergency credentials through IsogramEmergencyWipe.")
    ]
}

public func isogramSettingsController(context: AccountContext) -> ViewController {
    let settingsPromise = Promise<IsogramSettings>()
    let store = IsogramSettingsStore.shared
    settingsPromise.set(.single(store.settings))

    var pushHistoryImpl: (() -> Void)?
    var clearHistoryImpl: (() -> Void)?
    var setAIKeyImpl: (() -> Void)?
    var setEmergencyCodeImpl: (() -> Void)?
    var wipeNowImpl: (() -> Void)?
    let arguments = IsogramSettingsControllerArguments(update: { toggle, value in
        store.update { settings in
            switch toggle {
            case .lowercase:
                settings.lowercaseEnabled = value
            case .seconds:
                settings.showSeconds = value
                if !value {
                    settings.showMilliseconds = false
                }
            case .milliseconds:
                settings.showMilliseconds = value
                if value {
                    settings.showSeconds = true
                }
            case .ghost:
                settings.ghostModeEnabled = value
            case .readReceipts:
                settings.hideReadReceipts = value
            case .typing:
                settings.hideTypingActivity = value
            case .deletedMessages:
                settings.saveDeletedMessages = value
            case .editedMessages:
                settings.saveEditedMessages = value
            case .stickerSafety:
                settings.protectAnimatedMedia = value
            case .aiActions:
                settings.aiActionsEnabled = value
            case .emergencyWipe:
                settings.emergencyWipeEnabled = value
            }
        }
        settingsPromise.set(.single(store.settings))
    }, openHistory: {
        pushHistoryImpl?()
    }, clearHistory: {
        clearHistoryImpl?()
    }, setAIKey: {
        setAIKeyImpl?()
    }, setEmergencyCode: {
        setEmergencyCodeImpl?()
    }, wipeNow: {
        wipeNowImpl?()
    })

    let signal = combineLatest(context.sharedContext.presentationData, settingsPromise.get())
    |> deliverOnMainQueue
    |> map { presentationData, settings -> (ItemListControllerState, (ItemListNodeState, Any)) in
        var presentationData = presentationData
        presentationData = presentationData.withUpdated(theme: presentationData.theme.withModalBlocksBackground())

        let controllerState = ItemListControllerState(
            presentationData: ItemListPresentationData(presentationData),
            title: .text("isogram"),
            leftNavigationButton: nil,
            rightNavigationButton: nil,
            backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back)
        )
        let listState = ItemListNodeState(
            presentationData: ItemListPresentationData(presentationData),
            entries: isogramSettingsEntries(settings: settings),
            style: .blocks,
            animateChanges: true
        )
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    pushHistoryImpl = { [weak controller] in
        guard let navigationController = controller?.navigationController as? NavigationController else {
            return
        }
        navigationController.pushViewController(isogramMessageVaultController(context: context), animated: true)
    }
    clearHistoryImpl = { [weak controller] in
        let alert = textAlertController(context: context, title: "clear local history?", text: "saved deleted and edited messages will be removed from this device.", actions: [
            TextAlertAction(type: .genericAction, title: "cancel", action: {}),
            TextAlertAction(type: .destructiveAction, title: "clear", action: {
                do {
                    try IsogramFeatureGuards.clearLocalMessageVault()
                } catch {
                    NSLog("Isogram settings: failed to clear local message history: %@", String(describing: error))
                }
            })
        ])
        controller?.present(alert, in: .window(.root), with: ViewControllerPresentationArguments(presentationAnimation: .modalSheet))
    }
    setAIKeyImpl = { [weak controller] in
        let alert = UIAlertController(title: "set ai api key", message: "the key is stored in this app's keychain.", preferredStyle: .alert)
        alert.addTextField { field in
            field.isSecureTextEntry = true
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: "cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "save", style: .default, handler: { _ in
            guard let key = alert.textFields?.first?.text else {
                return
            }
            do {
                try IsogramAIActions.setAPIKey(key)
            } catch {
                NSLog("Isogram settings: failed to store AI API key: %@", String(describing: error))
            }
        }))
        controller?.present(alert, animated: true)
    }
    setEmergencyCodeImpl = { [weak controller] in
        let alert = UIAlertController(title: "set emergency code", message: "use at least 6 characters. store it somewhere safe.", preferredStyle: .alert)
        alert.addTextField { field in
            field.isSecureTextEntry = true
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: "cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "save", style: .default, handler: { _ in
            guard let code = alert.textFields?.first?.text else {
                return
            }
            do {
                try IsogramEmergencyWipe.setCode(code)
            } catch {
                NSLog("Isogram settings: failed to store emergency code: %@", String(describing: error))
            }
        }))
        controller?.present(alert, animated: true)
    }
    wipeNowImpl = { [weak controller] in
        let alert = UIAlertController(title: "emergency wipe", message: "enter the emergency code to clear ISOGRAM data and sign out.", preferredStyle: .alert)
        alert.addTextField { field in
            field.isSecureTextEntry = true
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: "cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "wipe and sign out", style: .destructive, handler: { _ in
            guard let code = alert.textFields?.first?.text else {
                return
            }
            Task {
                do {
                    try await IsogramEmergencyWipe.wipeLocalData(enteredCode: code, invalidateSession: {
                        let disposable = MetaDisposable()
                        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                            disposable.set(logoutFromAccount(
                                id: context.account.id,
                                accountManager: context.sharedContext.accountManager,
                                alreadyLoggedOutRemotely: false
                            ).start(completed: {
                                continuation.resume()
                            }))
                        }
                    })
                } catch {
                    NSLog("Isogram emergency wipe failed: %@", String(describing: error))
                    await MainActor.run {
                        let errorAlert = UIAlertController(title: "emergency wipe failed", message: String(describing: error), preferredStyle: .alert)
                        errorAlert.addAction(UIAlertAction(title: "ok", style: .default))
                        controller?.present(errorAlert, animated: true)
                    }
                }
            }
        }))
        controller?.present(alert, animated: true)
    }
    return controller
}

private enum IsogramVaultEntry: ItemListNodeEntry {
    case record(Int32, String)
    case empty(String)

    var section: ItemListSectionId {
        return 0
    }

    var sortIndex: Int {
        switch self {
        case let .record(id, _):
            return Int(id)
        case .empty:
            return 0
        }
    }

    var stableId: Int32 {
        switch self {
        case let .record(id, _):
            return id
        case .empty:
            return 0
        }
    }

    static func < (lhs: IsogramVaultEntry, rhs: IsogramVaultEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        switch self {
        case let .record(_, text), let .empty(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

private func isogramMessageVaultController(context: AccountContext) -> ViewController {
    let historyPromise = Promise<[IsogramMessageHistoryItem]>()
    DispatchQueue.global(qos: .userInitiated).async {
        historyPromise.set(.single(IsogramFeatureGuards.messageHistory()))
    }
    let signal = combineLatest(context.sharedContext.presentationData, historyPromise.get())
    |> deliverOnMainQueue
    |> map { presentationData, records -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let entries: [IsogramVaultEntry]
        if records.isEmpty {
            entries = [.empty("no deleted or edited messages have been saved")]
        } else {
            entries = records.enumerated().map { index, record in
                var lines: [String] = []
                if record.isDeleted {
                    let deletionDate = record.deletedAt.map {
                        DateFormatter.localizedString(from: $0, dateStyle: .short, timeStyle: .short)
                    } ?? "unknown"
                    lines.append("deleted · \(deletionDate)")
                } else if record.isEdited {
                    lines.append("edited")
                }
                lines.append("peer \(record.peerId) · message \(record.id)")
                lines.append(record.text)
                if !record.editHistory.isEmpty {
                    lines.append("previous versions:")
                    lines.append(contentsOf: record.editHistory.map { version in
                        let capturedAt = DateFormatter.localizedString(from: version.capturedAt, dateStyle: .short, timeStyle: .short)
                        return "\(capturedAt) · \(version.text)"
                    })
                }
                let text = IsogramTextNormalizer.normalize(lines.joined(separator: "\n"))
                return .record(Int32(index + 1), text)
            }
        }
        let controllerState = ItemListControllerState(
            presentationData: ItemListPresentationData(presentationData),
            title: .text("message history"),
            leftNavigationButton: nil,
            rightNavigationButton: nil,
            backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back)
        )
        let listState = ItemListNodeState(
            presentationData: ItemListPresentationData(presentationData),
            entries: entries,
            style: .blocks,
            animateChanges: false
        )
        return (controllerState, (listState, ()))
    }
    return ItemListController(context: context, state: signal)
}
