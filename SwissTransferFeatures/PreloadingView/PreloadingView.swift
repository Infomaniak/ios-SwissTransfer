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

import DesignSystem
import InfomaniakCore
import InfomaniakCoreCommonUI
import InfomaniakCoreSwiftUI
import InfomaniakDI
import InfomaniakLogin
import STResources
import SwiftUI
import SwissTransferCore
import SwissTransferCoreUI

extension VerticalAlignment {
    enum SplashScreenIconAlignment: AlignmentID {
        static func defaultValue(in context: ViewDimensions) -> CGFloat {
            return context[VerticalAlignment.center]
        }
    }

    static let splashScreenIconAlignment = VerticalAlignment(SplashScreenIconAlignment.self)
}

public struct PreloadingView: View {
    @LazyInjectService private var accountManager: AccountManager
    @LazyInjectService private var appLaunchCounter: AppLaunchCounter
    @LazyInjectService private var tokenStore: TokenStore

    @EnvironmentObject private var rootViewState: RootViewState

    private let backgroundImage = Image("splashscreen-background", bundle: .main)
    private let logoImage = Image("splashscreen-swisstransfer", bundle: .main)
    private let infomaniakLogoImage = Image("splashscreen-infomaniak", bundle: .main)

    private let skipOnboarding: Bool

    public init(skipOnboarding: Bool = false) {
        self.skipOnboarding = skipOnboarding
    }

    public var body: some View {
        ZStack(alignment: Alignment(horizontal: .center, vertical: .splashScreenIconAlignment)) {
            backgroundImage
                .resizable()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()

            VStack(spacing: IKPadding.large) {
                logoImage
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 156)
                    .padding(.top, -56)
                    .alignmentGuide(.splashScreenIconAlignment) { d in d[VerticalAlignment.center] }

                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(STResourcesAsset.Colors.white.swiftUIColor)
            }
        }
        .ignoresSafeArea()
        .safeAreaInset(edge: .bottom) {
            infomaniakLogoImage
                .padding(.bottom, value: .medium)
        }
        .task {
            #if DEBUG
            if await skipLoginForUITests() { return }
            #endif
            guard !appLaunchCounter.isFirstLaunch else {
                tokenStore.removeAllTokens()
                appLaunchCounter.increase()
                rootViewState.state = .onboarding
                return
            }

            if let userSession = await accountManager.getCurrentUserSession() {
                rootViewState.state = .mainView(
                    MainViewState(
                        swissTransferManager: userSession.swissTransferManager,
                        uploadBackendRouter: UploadBackendRouter(
                            currentUser: userSession.userProfile,
                            swissTransferManager: userSession.swissTransferManager
                        )
                    ),
                    userSession
                )
            } else if let otherToken = tokenStore.getAllTokens().first,
                      let userSession = await accountManager.getUserSession(for: otherToken.key) {
                await accountManager.switchUser(newCurrentUserId: otherToken.key)

                rootViewState.state = .mainView(
                    MainViewState(
                        swissTransferManager: userSession.swissTransferManager,
                        uploadBackendRouter: UploadBackendRouter(
                            currentUser: userSession.userProfile,
                            swissTransferManager: userSession.swissTransferManager
                        )
                    ),
                    userSession
                )
            } else if skipOnboarding {
                await accountManager.createAndSetCurrentAccount()
                if let swissTransferManager = await accountManager.getCurrentUserSession()?.swissTransferManager {
                    rootViewState.state = .mainView(
                        MainViewState(swissTransferManager: swissTransferManager,
                                      uploadBackendRouter: UploadBackendRouter(
                                          currentUser: nil,
                                          swissTransferManager: swissTransferManager
                                      )),
                        nil
                    )
                } else {
                    // As a last resort we still go to onboarding
                    rootViewState.state = .onboarding
                }
            } else {
                rootViewState.state = .onboarding
            }
        }
    }

    #if DEBUG
    /// Maestro launches the app with `-skipLogin true -UITEST_TOKEN <token> -UITEST_USER_ID <id>`
    /// to start already logged in with the test account, skipping onboarding and the web login.
    private func skipLoginForUITests() async -> Bool {
        let arguments = ProcessInfo.processInfo.arguments

        func value(for key: String) -> String? {
            guard let index = arguments.firstIndex(of: "-\(key)"),
                  arguments.indices.contains(index + 1) else {
                return nil
            }
            return arguments[index + 1]
        }

        guard value(for: "skipLogin") == "true",
              let token = value(for: "UITEST_TOKEN"),
              let userIdString = value(for: "UITEST_USER_ID"),
              let userId = Int(userIdString) else {
            return false
        }

        tokenStore.removeAllTokens()
        let testToken = ApiToken(accessToken: token,
                                 expiresIn: Int.max,
                                 refreshToken: "",
                                 scope: "",
                                 tokenType: "",
                                 userId: userId,
                                 expirationDate: Date(timeIntervalSinceNow: TimeInterval(Int.max)))

        do {
            try await accountManager.createAccount(token: testToken)
        } catch {
            return false
        }

        if let userSession = await accountManager.getCurrentUserSession() {
            rootViewState.state = .mainView(
                MainViewState(
                    swissTransferManager: userSession.swissTransferManager,
                    uploadBackendRouter: UploadBackendRouter(
                        currentUser: userSession.userProfile,
                        swissTransferManager: userSession.swissTransferManager
                    )
                ),
                userSession
            )
        }
        return true
    }
    #endif
}

#Preview {
    PreloadingView()
        .environmentObject(RootViewState())
}
