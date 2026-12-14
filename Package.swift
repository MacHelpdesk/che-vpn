// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "che-vpn",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "che-vpn", targets: ["CheVPN"]),
        .executable(name: "che-vpn-login", targets: ["CheVPNLogin"]),
        .executable(name: "che-vpn-tunnel", targets: ["CheVPNTunnel"])
    ],
    dependencies: [
        .package(url: "https://github.com/modelcontextprotocol/swift-sdk.git", exact: "0.12.1")
    ],
    targets: [
        .target(name: "VPNCore", dependencies: [.product(name: "MCP", package: "swift-sdk")]),
        .executableTarget(name: "CheVPN", dependencies: ["VPNCore"]),
        .target(name: "LocalChannel"),
        .target(name: "NativePulse", dependencies: ["LocalChannel"]),
        .executableTarget(name: "CheVPNTunnel", dependencies: ["NativePulse", "LocalChannel"]),
        .testTarget(name: "NativePulseTests", dependencies: ["NativePulse", "LocalChannel"]),
        .executableTarget(name: "CheVPNLogin", dependencies: ["VPNCore", "LocalChannel", "NativePulse"]),
        .testTarget(name: "LoginTests", dependencies: ["CheVPNLogin", "VPNCore", "NativePulse"]),
        .testTarget(name: "VPNCoreTests", dependencies: ["VPNCore"])
    ]
)
