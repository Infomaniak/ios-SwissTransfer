/*
 Infomaniak SwissTransfer - iOS App
 Copyright (C) 2024 Infomaniak Network SA

 This program is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 This program is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with this program.  If not, see <http://www.gnu.org/licenses/>.
 */

import OSLog
@preconcurrency import STCore
import SwiftModalPresentation
import SwiftUI
import SwissTransferCore

public enum SavedNavigationDestination: Codable, Equatable {
    case transfer(id: String)
    case settings(SettingDetailUI)

    public init(from destination: NavigationDestination) {
        switch destination {
        case .transfer(let transferData):
            self = .transfer(id: transferData.id)
        case .settings(let setting):
            self = .settings(setting)
        }
    }
}

public struct SavedMainViewState: Codable, Equatable {
    public let selectedTab: STTab
    public let savedDestination: SavedNavigationDestination?

    @MainActor
    init(state: MainViewState) {
        selectedTab = state.selectedTab ?? .sentTransfers
        savedDestination = state.selectedDestination.flatMap { SavedNavigationDestination(from: $0) }
    }

    public init() {
        selectedTab = .sentTransfers
        savedDestination = nil
    }
}

extension MainViewState: StateRestorable {
    public static var restorationKey: String {
        "MainView.mainViewState"
    }

    public func restore(from savedState: SavedMainViewState) {
        selectedTab = savedState.selectedTab
        if let saved = savedState.savedDestination {
            switch saved {
            case .transfer(let id):
                Task {
                    await restoreTransfer(with: id)
                }
            case .settings(let setting):
                paths[.account(nil)] = [.settings(setting)]
            }
        }
    }

    public var savedState: SavedMainViewState {
        return SavedMainViewState(state: self)
    }

    func restoreTransfer(with id: String) async {
        do {
            if let transfer = try await transferManager.getTransferByUUID(transferUUID: id) {
                guard let selectedTab else { return }
                let destination = NavigationDestination.transfer(.transfer(transfer))

                if isSplitView {
                    paths[selectedTab] = [destination]
                } else {
                    selectedFullscreenTransfer = .transfer(transfer)
                }
            }
        } catch {
            Logger.general.error("Failed to restore transfer by UUID: \(error)")
        }
    }
}

@MainActor
public final class MainViewState: ObservableObject {
    @Published public var selectedTab: STTab? = .sentTransfers
    @Published public var paths = [STTab: [NavigationDestination]]()

    @Published public var newTransferContainer: NewTransferContainer?
    /// Only used by STTabView
    @ModalPublished public var selectedFullscreenTransfer: TransferData?

    @Published public private(set) var isSplitView = false

    @ModalPublished public var isShowingUpdateAvailable = false
    @ModalPublished public var isShowingProtectedDeepLink: IdentifiableURL?
    @ModalPublished public var isShowingUnknownTransferError = false
    @ModalPublished public var isShowingReviewAlert = false
    @ModalPublished public var isShowingDeleteTransferDeeplink: DeleteTransferLinkResult?
    @ModalPublished public var isShowingLoginView = false
    @ModalPublished public var isShowingSwitchAccountListView = false
    @ModalPublished public var isShowingSwitchOrgaListView = false
    @ModalPublished public var isShowingBugTracker = false

    public var selectedDestination: NavigationDestination? {
        get {
            guard let selectedTab else { return nil }
            if isSplitView {
                return paths[selectedTab]?.last
            } else if let selectedFullscreenTransfer {
                return .transfer(selectedFullscreenTransfer)
            }
            return nil
        }
        set {
            guard let selectedTab else { return }
            guard let newValue else {
                paths[selectedTab] = []
                selectedFullscreenTransfer = nil
                return
            }

            if isSplitView {
                paths[selectedTab] = [newValue]
            } else if case .transfer(let newTransfer) = newValue {
                selectedFullscreenTransfer = newTransfer
            }
        }
    }

    public var selectedTransfer: TransferData? {
        get {
            guard case .transfer(let transfer) = selectedDestination else { return nil }
            return transfer
        }
        set {
            guard let newValue else { return }
            if case .transfer(let transfer) = newValue {
                selectedTab = transfer.direction == .sent ? .sentTransfers : .receivedTransfers
            }
            selectedDestination = .transfer(newValue)
        }
    }

    public var transferManager: TransferManager {
        return swissTransferManager.transferManager
    }

    public let swissTransferManager: SwissTransferInjection
    public let uploadBackendRouter: UploadBackendRouter

    public init(swissTransferManager: SwissTransferInjection, uploadBackendRouter: UploadBackendRouter) {
        self.swissTransferManager = swissTransferManager
        self.uploadBackendRouter = uploadBackendRouter
    }

    public func updateLayout(isSplitView newValue: Bool) {
        guard newValue != isSplitView else { return }

        if newValue {
            let fullscreenTransfer = selectedFullscreenTransfer
            selectedFullscreenTransfer = nil
            isSplitView = true

            if let fullscreenTransfer {
                selectedDestination = .transfer(fullscreenTransfer)
            }
        } else {
            let destination = selectedDestination
            paths = paths.mapValues { path in
                path.filter {
                    if case .transfer = $0 { return false }
                    return true
                }
            }
            isSplitView = false

            if case .transfer(let transfer) = destination {
                selectedFullscreenTransfer = transfer
            }
        }
    }

    public func handleDeepLink(_ linkResult: UniversalLinkResult) {
        isShowingUnknownTransferError = false

        switch linkResult.result {
        case .success(let transfer):
            selectedTransfer = .transfer(transfer)
        case .failure(let error):
            switch DeepLinkFailure(error: error) {
            case .passwordNeeded:
                isShowingProtectedDeepLink = IdentifiableURL(url: linkResult.link)
            case .expiredOrNotFound:
                selectedTransfer = .status(.expiredDate)
            case .downloadQuotaExceeded:
                selectedTransfer = .status(.expiredDownloadQuota)
            case .virusCheck:
                selectedTransfer = .status(.waitVirusCheck)
            case .virusDetected:
                selectedTransfer = .status(.virusDetected)
            case .unknown:
                isShowingUnknownTransferError = true
            }
        }
    }
}

enum DeepLinkFailure: Equatable {
    case passwordNeeded
    case expiredOrNotFound
    case downloadQuotaExceeded
    case virusCheck
    case virusDetected
    case unknown

    init(error: Error) {
        let kotlinException = (error as NSError).kotlinException
        if kotlinException is STNFetchTransferException.PasswordNeededFetchTransferException {
            self = .passwordNeeded
        } else if kotlinException is STNFetchTransferException.ExpiredDateFetchTransferException
            || kotlinException is STNFetchTransferException.NotFoundFetchTransferException {
            self = .expiredOrNotFound
        } else if kotlinException is STNDownloadQuotaExceededException {
            self = .downloadQuotaExceeded
        } else if kotlinException is STNFetchTransferException.VirusCheckFetchTransferException {
            self = .virusCheck
        } else if kotlinException is STNFetchTransferException.VirusDetectedFetchTransferException {
            self = .virusDetected
        } else {
            self = .unknown
        }
    }
}
