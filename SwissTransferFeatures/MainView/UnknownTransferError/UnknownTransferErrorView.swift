/*
 Infomaniak SwissTransfer - iOS App
 Copyright (C) 2024 Infomaniak Network SA

 This program is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 This program is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See them
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with this program.  If not, see <http://www.gnu.org/licenses/>.
 */

import STResources
import SwiftUI
import SwissTransferCoreUI

struct UnknownTransferErrorView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            IllustrationAndTextView(
                image: STResourcesAsset.Images.ghostMagnifyingGlassQuestionMark.swiftUIImage,
                title: STResourcesStrings.Localizable.uploadErrorTitle,
                subtitle: STResourcesStrings.Localizable.validateMailUnknownError,
                style: .emptyState
            )
            .padding(value: .medium)
            .scrollableEmptyState()
            .appBackground()
            .stNavigationBarStyle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    ToolbarCloseButton(dismiss: dismiss)
                }
            }
        }
        .matomoView(view: .unknownTransferError)
    }
}

#Preview {
    UnknownTransferErrorView()
}
