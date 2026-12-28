// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Tokfuel",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .executable(name: "Tokfuel", targets: ["Tokfuel"]),
        // iOS の Xcode プロジェクトが参照する。
        .library(name: "TokfuelSync", targets: ["TokfuelSync"]),
    ],
    dependencies: [
        // #22: オーナー承認の例外。Analytics + Crashlytics のみ。
        .package(url: "https://github.com/firebase/firebase-ios-sdk.git", from: "11.15.0"),
    ],
    targets: [
        .target(
            name: "TokfuelCore",
            path: "App/TokfuelCore"
        ),
        .target(
            name: "TokfuelSync",
            dependencies: ["TokfuelCore"],
            path: "App/TokfuelSync"
        ),
        .target(
            name: "TokfuelSettings",
            dependencies: ["TokfuelCore"],
            path: "App/TokfuelSettings"
        ),
        .target(
            name: "TokfuelAgents",
            dependencies: ["TokfuelCore"],
            path: "App/TokfuelAgents",
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        .target(
            name: "TokfuelCursor",
            dependencies: ["TokfuelCore"],
            path: "App/TokfuelCursor",
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        .target(
            name: "TokfuelBudget",
            dependencies: ["TokfuelCore", "TokfuelSettings", "TokfuelStore"],
            path: "App/TokfuelBudget"
        ),
        .target(
            name: "TokfuelAnalytics",
            dependencies: [
                "TokfuelCore",
                "TokfuelSettings",
                .product(name: "FirebaseAnalytics", package: "firebase-ios-sdk"),
                .product(name: "FirebaseCrashlytics", package: "firebase-ios-sdk"),
            ],
            path: "App/TokfuelAnalytics",
            resources: [
                .copy("Resources/GoogleService-Info.plist"),
            ]
        ),
        .target(
            name: "TokfuelStore",
            dependencies: ["TokfuelCore", "TokfuelSettings"],
            path: "App/TokfuelStore"
        ),
        .target(
            name: "TokfuelUI",
            dependencies: ["TokfuelCore", "TokfuelSettings", "TokfuelStore", "TokfuelBudget", "TokfuelSync"],
            path: "App/TokfuelUI"
        ),
        .executableTarget(
            name: "Tokfuel",
            dependencies: [
                "TokfuelCore",
                "TokfuelSettings",
                "TokfuelAgents",
                "TokfuelCursor",
                "TokfuelBudget",
                "TokfuelAnalytics",
                "TokfuelStore",
                "TokfuelUI",
                "TokfuelSync",
            ],
            path: "App/Tokfuel"
        ),
        .testTarget(
            name: "TokfuelTests",
            dependencies: [
                "Tokfuel",
                "TokfuelCore",
                "TokfuelSettings",
                "TokfuelAgents",
                "TokfuelCursor",
                "TokfuelBudget",
                "TokfuelAnalytics",
                "TokfuelStore",
                "TokfuelUI",
                "TokfuelSync",
            ],
            path: "App/Tests/UnitTests",
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
    ]
)
