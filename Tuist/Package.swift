// swift-tools-version: 5.9
@preconcurrency import PackageDescription

#if TUIST
import ProjectDescription

let packageSettings = PackageSettings(
    productTypes: [
        "Alamofire": .framework,
        "DesignSystem": .framework,
        "DeviceAssociation": .framework,
        "InAppTwoFactorAuthentication": .framework,
        "InfomaniakBugTracker": .framework,
        "InfomaniakChunking": .framework,
        "InfomaniakConcurrency": .framework,
        "InfomaniakCoreCommonUI": .framework,
        "InfomaniakCoreUIKit": .framework,
        "InfomaniakCoreSwiftUI": .framework,
        "InfomaniakCoreUIResources": .framework,
        "InfomaniakCore": .framework,
        "InfomaniakCreateAccount": .framework,
        "InfomaniakDeviceCheck": .framework,
        "InfomaniakDI": .framework,
        "InfomaniakLogin": .framework,
        "InfomaniakNotifications": .framework,
        "InterAppLogin": .framework,
        "Lottie": .framework,
        "NukeUI": .framework,
        "Nuke": .framework,
        "MyKSuite": .framework,
        "OrderedCollections": .framework,
        "QRCode": .framework,
        "Sentry-Dynamic": .framework,
        "SwiftModalPresentation": .framework,
        "SwiftUIIntrospect": .framework,
        "SwissTransferCore": .framework,
        "VersionChecker": .framework,
        "_LottieStub": .framework
    ]
)
#endif

let package = Package(
    name: "SwissTransfer",
    dependencies: [
        .package(url: "https://github.com/airbnb/lottie-spm.git", .upToNextMajor(from: "4.5.2")),
        .package(url: "https://github.com/apple/swift-collections", .upToNextMajor(from: "1.1.4")),
        .package(url: "https://github.com/dagronf/QRCode", .upToNextMajor(from: "28.0.0")),
        .package(url: "https://github.com/getsentry/sentry-cocoa", .upToNextMajor(from: "9.8.0")),
        .package(url: "https://github.com/Infomaniak/ios-bug-tracker", .upToNextMajor(from: "23.0.0")),
        .package(url: "https://github.com/Infomaniak/ios-core", .upToNextMajor(from: "22.0.0")),
        .package(url: "https://github.com/Infomaniak/ios-core-ui", .upToNextMajor(from: "30.0.0")),
        .package(url: "https://github.com/Infomaniak/ios-core-uikit", .upToNextMajor(from: "6.0.0")),
        .package(url: "https://github.com/Infomaniak/ios-device-check", .upToNextMajor(from: "1.1.1")),
        .package(url: "https://github.com/Infomaniak/ios-features", .upToNextMajor(from: "14.0.0")),
        .package(url: "https://github.com/Infomaniak/ios-notifications", .upToNextMajor(from: "19.0.0")),
        .package(url: "https://github.com/Infomaniak/ios-onboarding", .upToNextMajor(from: "1.5.0")),
        .package(url: "https://github.com/Infomaniak/multiplatform-SwissTransfer", branch: "spm-ios-snapshot-12.0.2-202611110921-42993279902-1"),
        .package(url: "https://github.com/Infomaniak/ios-version-checker", .upToNextMajor(from: "22.0.0")),
        .package(url: "https://github.com/Infomaniak/ios-create-account", .upToNextMajor(from: "29.0.0")),
        .package(url: "https://github.com/Infomaniak/swift-concurrency", .upToNextMajor(from: "1.0.0")),
        .package(url: "https://github.com/Infomaniak/swift-foundation", .upToNextMajor(from: "1.0.0")),
        .package(url: "https://github.com/Infomaniak/swift-modal-presentation", .upToNextMajor(from: "1.0.0")),
        .package(url: "https://github.com/matomo-org/matomo-sdk-ios", .upToNextMajor(from: "7.7.0")),
        .package(url: "https://github.com/kean/Nuke", .upToNextMajor(from: "12.1.3")),
        .package(url: "https://github.com/siteline/SwiftUI-Introspect", .upToNextMajor(from: "27.0.0-beta"))
    ]
)
