import Foundation
import Security
import RefractCore

public struct PersistedBridgeConfig: Codable, Sendable {
    public var snapshot: BridgeConfigSnapshot
    public var customFFmpegPath: String?
    public var maxConcurrentVideoJobs: Int

    public init(
        snapshot: BridgeConfigSnapshot = BridgeConfigSnapshot(),
        customFFmpegPath: String? = nil,
        maxConcurrentVideoJobs: Int = 1
    ) {
        self.snapshot = snapshot
        self.customFFmpegPath = customFFmpegPath
        self.maxConcurrentVideoJobs = maxConcurrentVideoJobs
    }
}

/// Shared on-disk coordination between Refract.app and the background `refract-helper` LaunchAgent.
public enum SharedBridgeStore {
    public static var supportDirectory: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Refract", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static var tokenURL: URL { supportDirectory.appendingPathComponent("bridge-token.txt") }
    private static var configURL: URL { supportDirectory.appendingPathComponent("bridge-config.json") }
    private static var activityURL: URL { supportDirectory.appendingPathComponent("bridge-activity.json") }

    public static func loadOrCreateToken() -> String {
        if let raw = try? String(contentsOf: tokenURL, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines),
           raw.count >= 32 {
            return raw
        }
        // Migrate existing UserDefaults token seamlessly so already-paired Chrome stays connected
        if let legacy = UserDefaults.standard.string(forKey: "dev.refract.bridge.authToken"),
           legacy.count >= 32 {
            saveToken(legacy)
            return legacy
        }
        let fresh = generateRandomHexToken()
        saveToken(fresh)
        return fresh
    }

    public static func saveToken(_ token: String) {
        let dir = supportDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? token.write(to: tokenURL, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tokenURL.path)
        UserDefaults.standard.set(token, forKey: "dev.refract.bridge.authToken")
    }

    public static func regenerateToken() -> String {
        let fresh = generateRandomHexToken()
        saveToken(fresh)
        return fresh
    }

    public static func generateRandomHexToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    public static func saveConfig(_ config: PersistedBridgeConfig) {
        if let data = try? JSONEncoder().encode(config) {
            try? data.write(to: configURL, options: .atomic)
        }
    }

    public static func loadConfig() -> PersistedBridgeConfig {
        guard let data = try? Data(contentsOf: configURL),
              let decoded = try? JSONDecoder().decode(PersistedBridgeConfig.self, from: data) else {
            return PersistedBridgeConfig()
        }
        return decoded
    }

    public static func saveActivities(_ activities: [BridgeActivitySummary]) {
        if let data = try? JSONEncoder().encode(activities) {
            try? data.write(to: activityURL, options: .atomic)
        }
    }

    public static func loadActivities() -> [BridgeActivitySummary] {
        guard let data = try? Data(contentsOf: activityURL),
              let decoded = try? JSONDecoder().decode([BridgeActivitySummary].self, from: data) else {
            return []
        }
        return decoded
    }
}

/// Manages macOS LaunchAgent (`~/Library/LaunchAgents/dev.refract.helper.plist`) so the Chrome
/// local bridge stays running silently even after quitting Refract (`⌘Q`) or rebooting macOS.
public enum LaunchAgentManager {
    public static let label = "dev.refract.helper"

    public static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    public static var logURL: URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("dev.refract.app", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("refract-helper.log")
    }

    public static func helperExecutableURL() -> URL? {
        let fm = FileManager.default
        var candidates: [URL] = []
        if let execDir = Bundle.main.executableURL?.deletingLastPathComponent() {
            candidates.append(execDir.appendingPathComponent("refract-helper"))
        }
        candidates.append(URL(fileURLWithPath: "/Applications/Refract.app/Contents/MacOS/refract-helper"))
        for url in candidates where fm.isExecutableFile(atPath: url.path) {
            return url
        }
        return nil
    }

    public static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    public static func installAndStart() async -> Bool {
        guard let helperURL = helperExecutableURL() else { return false }

        let agentsDir = plistURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: agentsDir, withIntermediateDirectories: true)

        let plistContent = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Label</key>
            <string>\(label)</string>
            <key>ProgramArguments</key>
            <array>
                <string>\(helperURL.path)</string>
            </array>
            <key>RunAtLoad</key>
            <true/>
            <key>KeepAlive</key>
            <true/>
            <key>ProcessType</key>
            <string>Background</string>
            <key>StandardOutPath</key>
            <string>\(logURL.path)</string>
            <key>StandardErrorPath</key>
            <string>\(logURL.path)</string>
        </dict>
        </plist>
        """

        do {
            try plistContent.write(to: plistURL, atomically: true, encoding: .utf8)
        } catch {
            return false
        }

        let uid = getuid()
        let launchctl = URL(fileURLWithPath: "/bin/launchctl")
        _ = try? await ProcessRunner.runCapture(executable: launchctl, arguments: ["bootout", "gui/\(uid)/\(label)"])
        _ = try? await ProcessRunner.runCapture(executable: launchctl, arguments: ["bootout", "gui/\(uid)", plistURL.path])
        let boot = try? await ProcessRunner.runCapture(executable: launchctl, arguments: ["bootstrap", "gui/\(uid)", plistURL.path])
        if boot?.exitCode != 0 {
            _ = try? await ProcessRunner.runCapture(executable: launchctl, arguments: ["kickstart", "-k", "gui/\(uid)/\(label)"])
        }

        // Wait up to 2.5s for loopback listener to come online
        for _ in 0..<10 {
            if await checkLiveHealth() != nil {
                return true
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return await checkLiveHealth() != nil
    }

    public static func stopAndUninstall() async {
        let uid = getuid()
        let launchctl = URL(fileURLWithPath: "/bin/launchctl")
        _ = try? await ProcessRunner.runCapture(executable: launchctl, arguments: ["bootout", "gui/\(uid)/\(label)"])
        _ = try? await ProcessRunner.runCapture(executable: launchctl, arguments: ["bootout", "gui/\(uid)", plistURL.path])
        try? FileManager.default.removeItem(at: plistURL)
    }

    public static func checkLiveHealth(portRange: ClosedRange<UInt16> = BridgeServer.defaultPort...(BridgeServer.defaultPort + 9)) async -> BridgeHealthResponse? {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 0.5
        cfg.timeoutIntervalForResource = 0.7
        let session = URLSession(configuration: cfg)
        defer { session.invalidateAndCancel() }

        for port in portRange {
            guard let url = URL(string: "http://127.0.0.1:\(port)/v1/health") else { continue }
            if let (data, resp) = try? await session.data(from: url),
               (resp as? HTTPURLResponse)?.statusCode == 200,
               let health = try? JSONDecoder().decode(BridgeHealthResponse.self, from: data),
               health.app == "Refract" {
                return health
            }
        }
        return nil
    }
}
