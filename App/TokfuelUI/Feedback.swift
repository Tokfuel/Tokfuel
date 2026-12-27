import AppKit

/// 送るのは利用者自身で、アプリは GitHub の投稿画面をブラウザで開くだけにする。使用量やアカウント名を
/// 自動で添えると、公開の場に出てしまう。
public enum Feedback {
    static func url(version: String, system: OperatingSystemVersion) -> URL? {
        var components = URLComponents(string: "https://github.com/Tokfuel/Tokfuel/issues/new")
        components?.queryItems = [
            URLQueryItem(name: "template", value: "feedback.yml"),
            URLQueryItem(name: "environment", value:
                "Tokfuel \(version) / macOS \(system.majorVersion).\(system.minorVersion).\(system.patchVersion)")
        ]
        return components?.url
    }

    @MainActor
    public static func open() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "開発版"
        url(version: version, system: ProcessInfo.processInfo.operatingSystemVersion)
            .map { _ = NSWorkspace.shared.open($0) }
    }
}
