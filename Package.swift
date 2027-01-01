// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "che-vpn",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "che-vpn", targets: ["CheVPN"]),
        .executable(name: "che-vpn-login", targets: ["CheVPNLogin"]),
        .executable(name: "che-vpn-tunnel", targets: ["CheVPNTunnel"]),
        .executable(name: "che-vpn-package", targets: ["CheVPNPackage"])
    ],
    dependencies: [
        .package(url: "https://github.com/PsychQuant/che-mcp-kit-swift.git", .upToNextMinor(from: "0.3.0"))
    ],
    targets: [
        .target(name: "Version"),
        // Puts the application into its place. Used by the program itself and by the packaging.
        .target(name: "Installing"),
        .target(name: "VPNCore", dependencies: ["Installing", "Version", .product(name: "CheMCPKit", package: "che-mcp-kit-swift")]),
        .executableTarget(name: "CheVPN", dependencies: ["VPNCore"]),
        .target(name: "LocalChannel"),
        .target(name: "NativePulse", dependencies: ["LocalChannel"]),
        .executableTarget(name: "CheVPNTunnel", dependencies: ["NativePulse", "LocalChannel", "Version"]),
        .testTarget(name: "NativePulseTests", dependencies: ["NativePulse", "LocalChannel"]),
        .executableTarget(name: "CheVPNLogin", dependencies: ["VPNCore", "LocalChannel", "NativePulse", "Version"]),
        .testTarget(name: "LoginTests", dependencies: ["CheVPNLogin", "VPNCore", "NativePulse", "LocalChannel", "Packaging"]),
        .testTarget(name: "VPNCoreTests", dependencies: ["VPNCore"]),
        // Builds and checks the layout, and makes the archive of a release. Not a part of what is installed.
        .target(name: "Packaging", dependencies: ["Installing"]),
        .executableTarget(name: "CheVPNPackage", dependencies: ["Packaging", "Installing"]),
        .testTarget(name: "PackagingTests", dependencies: ["Packaging", "Installing"])
    ]
)
