// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "RemoteMacAgent",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "AgentCore"),
        .executableTarget(name: "RemoteMac", dependencies: ["AgentCore"], path: "Sources/App"),
        .executableTarget(name: "RemoteMacTerminal", path: "Sources/Terminal"),
        .executableTarget(name: "RemoteMacLid", path: "Sources/Lid"),
        .testTarget(name: "AgentCoreTests", dependencies: ["AgentCore", "RemoteMacTerminal", "RemoteMacLid"]),
    ]
)
