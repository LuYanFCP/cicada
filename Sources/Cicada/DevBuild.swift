import Foundation

enum DevBuild {
    static let label: String? = {
        if let stamp = Bundle.main.object(forInfoDictionaryKey: "ThothDev") as? String { return stamp }
        return Bundle.main.bundleIdentifier == nil ? "swift run" : nil
    }()

    static var isDev: Bool { label != nil }

    static var supportFolder: String { isDev ? "Thoth Dev" : "Thoth" }

    static let channel = ProcessInfo.processInfo.environment["THOTH_DEBUG_CHANNEL"].flatMap { $0.isEmpty ? nil : $0 }
    static var debugChannel: String { "work.0xnullpath.thoth.debug" + (channel.map { "." + $0 } ?? "") }

    static var logPath: String {
        let base = isDev ? "/tmp/thoth-dev-debug" : "/tmp/thoth-debug"
        return base + (channel.map { "-" + $0 } ?? "") + ".log"
    }
}
