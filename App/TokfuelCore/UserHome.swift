import Foundation

/// 利用者の本当のホーム。TestFlight 版は sandbox の中で動き、`NSHomeDirectory()` や
/// `homeDirectoryForCurrentUser` はコンテナを指すので、エージェントの履歴を探すのには使えない。
public enum UserHome {
    public static let path: String = {
        guard let entry = getpwuid(getuid()), let directory = entry.pointee.pw_dir else { return NSHomeDirectory() }
        return String(cString: directory)
    }()

    public static var url: URL { URL(fileURLWithPath: path, isDirectory: true) }

    /// `abbreviatingWithTildeInPath` もコンテナを基準にするので、自前で縮める。
    public static func abbreviate(_ path: String) -> String {
        if path == self.path { return "~" }
        return path.hasPrefix(self.path + "/") ? "~" + path.dropFirst(self.path.count) : path
    }
}

public enum AppSandbox {
    public static let isActive = ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil
}
