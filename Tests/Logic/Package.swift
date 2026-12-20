// swift-tools-version: 6.2
import PackageDescription

// 不用模擬器就能測試 App 的邏輯：Sources/patina 是指向 App 程式碼的連結，不是複本。
// 在專案根目錄執行：swift test --package-path Tests/Logic
let package = Package(
    name: "PatinaLogic",
    platforms: [.macOS("26.0")],
    targets: [
        .target(
            name: "patina",
            exclude: ["ASSETS.md", "Assets.xcassets", "Clips", "MyApp.swift", "UI/Trail/MapleFlame.metal"],
            // 和 App 的專案設定一致。
            swiftSettings: [
                .swiftLanguageMode(.v5),
                .defaultIsolation(MainActor.self),
                .enableUpcomingFeature("MemberImportVisibility"),
            ]),
        .testTarget(
            name: "PatinaTests",
            dependencies: ["patina"],
            swiftSettings: [.swiftLanguageMode(.v5), .defaultIsolation(MainActor.self)]),
    ])
