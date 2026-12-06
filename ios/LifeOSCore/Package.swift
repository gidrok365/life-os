// swift-tools-version:6.0
import PackageDescription

// Ядро LIFE OS: доменная логика, хранилище, резервные копии.
// Без UIKit/SwiftUI — собирается и тестируется и на iOS, и на Linux.
var dependencies: [Package.Dependency] = [
    .package(url: "https://github.com/groue/GRDB.swift", from: "7.0.0"),
]
var coreDependencies: [Target.Dependency] = [
    .product(name: "GRDB", package: "GRDB.swift"),
]
var targets: [Target] = []

#if os(Linux)
// Только для локальных тестов на Linux: CryptoKit → swift-crypto,
// и заглушки sqlite3_snapshot_* (системный SQLite Ubuntu собран без SNAPSHOT).
dependencies.append(.package(url: "https://github.com/apple/swift-crypto", from: "3.0.0"))
coreDependencies.append(.product(name: "Crypto", package: "swift-crypto"))
coreDependencies.append("SQLiteSnapshotStub")
targets.append(.target(name: "SQLiteSnapshotStub", path: "Linux/SQLiteSnapshotStub"))
#endif

targets += [
    .target(name: "LifeOSCore", dependencies: coreDependencies),
    .testTarget(name: "LifeOSCoreTests", dependencies: ["LifeOSCore", .product(name: "GRDB", package: "GRDB.swift")], resources: [.copy("Fixtures")]),
]

let package = Package(
    name: "LifeOSCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "LifeOSCore", targets: ["LifeOSCore"])],
    dependencies: dependencies,
    targets: targets
)
