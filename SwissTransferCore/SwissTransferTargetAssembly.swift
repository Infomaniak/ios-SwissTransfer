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

import DeviceAssociation
import Foundation
import InAppTwoFactorAuthentication
import InfomaniakBugTracker
import InfomaniakCore
import InfomaniakCoreCommonUI
import InfomaniakDI
import InfomaniakLogin
import InfomaniakNotifications
import InterAppLogin
import OSLog
import STCore

private let appGroupIdentifier = "group.\(Constants.bundleId)"

public extension UserDefaults {
    static let shared = UserDefaults(suiteName: appGroupIdentifier)!
}

extension InfomaniakCore.ApiEnvironment {
    var kmpEnvironment: STCore.ApiEnvironment {
        switch self {
        case .prod:
            return .Prod()
        case .preprod:
            return .Preprod()
        case .customHost(let string):
            Logger.general
                .warning(
                    "Using same custom host for both iOS and KMP, but KMP does not support custom ports, so port will be ignored if specified in the string"
                )
            return .Custom(url: string, urlV2: string)
        }
    }
}

/// Each target should subclass `TargetAssembly` and override `getTargetServices` to provide additional, target related, services.
@MainActor
open class SwissTransferTargetAssembly {
    static let logger = Logger(category: "TargetAssembly")

    #if DEBUG
    private static let apiEnvironment: InfomaniakCore.ApiEnvironment = {
        if ProcessInfo.processInfo.arguments.contains("UI-Testing") {
            return .prod
        }

        return .preprod
    }()
    #else
    private static let apiEnvironment = InfomaniakCore.ApiEnvironment.prod
    #endif
    public static let loginConfig = InfomaniakLogin.Config(
        clientId: "17EE3471-9843-4FB9-AD95-CB8C41BAD624",
        loginURL: URL(string: "https://login.\(apiEnvironment.host)/")!,
        accessType: nil
    )

    public init() {
        InfomaniakCore.ApiEnvironment.current = Self.apiEnvironment
        Self.setupDI()
    }

    open class func getCommonServices() -> [Factory] {
        return [
            Factory(type: AccountManager.self) { _, _ in
                AccountManager()
            },
            Factory(type: AppLaunchCounter.self) { _, _ in
                AppLaunchCounter()
            },
            Factory(type: ConnectedAccountManagerable.self) { _, _ in
                ConnectedAccountManager(currentAppKeychainIdentifier: AppIdentifierBuilder.swissTransferKeychainIdentifier)
            },
            Factory(type: InAppTwoFactorAuthenticationManagerable.self) { _, _ in
                InAppTwoFactorAuthenticationManager()
            },
            Factory(type: InfomaniakNotifications.self) { _, _ in
                InfomaniakNotifications(appGroup: Constants.appGroupIdentifier)
            },
            Factory(type: InfomaniakNetworkLoginable.self) { _, _ in
                InfomaniakNetworkLogin(config: loginConfig)
            },
            Factory(type: InfomaniakLoginable.self) { _, _ in
                InfomaniakLogin(config: loginConfig)
            },
            Factory(type: KeychainHelper.self) { _, _ in
                KeychainHelper(accessGroup: Constants.accessGroup)
            },
            Factory(type: TokenStore.self) { _, _ in
                TokenStore()
            },
            Factory(type: DeviceManagerable.self) { _, _ in
                let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as! String? ?? "x.x"
                return DeviceManager(appGroupIdentifier: Constants.sharedAppGroupName,
                                     appMarketingVersion: version,
                                     capabilities: [.twoFactorAuthenticationChallengeApproval])
            },
            Factory(type: DownloadManager.self) { _, _ in
                let isRunningInAppClip = Bundle.main.bundleIdentifier == "com.infomaniak.swisstransfer.Clip"
                return DownloadManager(sessionConfiguration: isRunningInAppClip ? .swissTransfer : .swissTransferBackground)
            },
            Factory(type: ThumbnailProvidable.self) { _, _ in
                ThumbnailProvider()
            },
            Factory(type: AppSettingsManager.self) { _, _ in
                return SwissTransferInjection().appSettingsManager
            },
            Factory(type: ReviewManageable.self) { _, _ in
                ReviewManager(userDefaults: UserDefaults.shared, actionBeforeFirstReview: 2)
            },
            Factory(type: AppGroupPathProvidable.self) { _, _ in
                guard let provider = AppGroupPathProvider(
                    realmRootPath: "database",
                    appGroupIdentifier: appGroupIdentifier
                ) else {
                    fatalError("could not safely init AppGroupPathProvider")
                }

                return provider
            },
            Factory(type: PlatformDetectable.self) { _, _ in
                PlatformDetector()
            },
            Factory(type: MatomoUtils.self) { _, _ in
                let matomo = MatomoUtils(siteId: MatomoUtils.siteID, baseURL: MatomoUtils.siteURL)
                #if DEBUG
                matomo.optOut(true)
                #endif
                return matomo
            },
            Factory(type: NotificationsHelper.self) { _, _ in
                NotificationsHelper()
            },
            Factory(type: NotificationCenterDelegate.self) { _, _ in
                NotificationCenterDelegate()
            },
            Factory(type: BugTracker.self) { _, _ in
                InfomaniakBugTracker.BugTracker(info: BugTrackerInfo(project: "app-mobile-swisstransfer"))
            }
        ]
    }

    open class func getTargetServices() -> [Factory] {
        logger.warning("targetServices is not implemented in subclass ? Did you forget to override ?")
        return []
    }

    public static func setupDI() {
        (getCommonServices() + getTargetServices()).registerFactoriesInDI()
    }
}
