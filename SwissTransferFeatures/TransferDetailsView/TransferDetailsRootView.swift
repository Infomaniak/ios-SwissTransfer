/*
 Infomaniak SwissTransfer - iOS App
 Copyright (C) 2025 Infomaniak Network SA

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

import InfomaniakDI
import Sentry
import STCore
import SwiftUI
import SwissTransferCore
import SwissTransferCoreUI

@MainActor
final class TransferDetailsViewModel: ObservableObject {
    @Published var transfer: TransferUi?
    @Published var status: TransferStatus

    private let transferManager: TransferManager

    private var flow: (any AsyncSequence)?

    init(data: TransferData, transferManager: TransferManager) {
        self.transferManager = transferManager
        switch data {
        case .transfer(let transfer):
            self.transfer = transfer
            status = transfer.transferStatus ?? .unknown
        case .status(let transferStatus):
            status = transferStatus
        }

        if let transfer {
            Task {
                do {
                    try await transferManager.fetchTransfer(transferUUID: transfer.uuid)
                } catch {
                    handleTransferLoadingError(error)
                }
            }
            Task {
                do {
                    try await observeTransfer(uuid: transfer.uuid)
                } catch {
                    handleTransferLoadingError(error)
                }
            }
        }
    }

    private func observeTransfer(uuid: String) async throws {
        flow = transferManager.getTransferFlow(transferUUID: uuid)
        guard let flow else {
            return
        }

        for try await flowResult in flow {
            guard let newTransfer = flowResult as? TransferUi else { continue }

            transfer = newTransfer
            if let transferStatus = newTransfer.transferStatus {
                status = transferStatus
            }
        }
    }

    private func handleTransferLoadingError(_ error: Error) {
        guard !error.isKnownFetchTransferFailure else { return }

        let kotlinException = (error as NSError).kotlinException
        guard !(kotlinException is STNNetworkException) else { return }

        SentrySDK.capture(error: error)
        status = .unknown
    }
}

public struct TransferDetailsRootView: View {
    @StateObject private var viewModel: TransferDetailsViewModel
    @StateObject private var router = FileListRouter()

    public init(data: TransferData, transferManager: TransferManager) {
        _viewModel = .init(wrappedValue: .init(data: data, transferManager: transferManager))
    }

    public var body: some View {
        NavigationStack(path: $router.path) {
            let transfer = viewModel.transfer
            switch viewModel.status {
            case .ready:
                TransferDetailsView(transfer: transfer)
            case .unknown:
                UnknownTransferErrorView()
            case .expiredDate:
                ExpiredTransferView(transfer: transfer, expirationType: .date(transfer?.expirationDate))
            case .expiredDownloadQuota:
                ExpiredTransferView(transfer: transfer, expirationType: .downloadQuota(transfer?.downloadLimit))
            case .waitVirusCheck:
                VirusCheckView()
            case .virusDetected:
                VirusDetectedView(transfer: transfer)
            case .notYetFetched, .pendingUpload:
                EmptyView()
            }
        }
        .environmentObject(router)
    }
}

private extension Error {
    var isKnownFetchTransferFailure: Bool {
        let kotlinException = (self as NSError).kotlinException
        return kotlinException is STNFetchTransferException.VirusCheckFetchTransferException
            || kotlinException is STNFetchTransferException.VirusDetectedFetchTransferException
            || kotlinException is STNFetchTransferException.ExpiredDateFetchTransferException
            || kotlinException is STNFetchTransferException.NotFoundFetchTransferException
            || kotlinException is STNDownloadQuotaExceededException
    }
}
