import AppKit
import TokfuelUI

@main
enum Main {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        #if DEBUG
        // README とプレビュー用の撮影。常駐せずに書き出して終了する。
        if ScreenshotRenderer.isRequested { ScreenshotRenderer.runAndExit() }
        #endif
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
