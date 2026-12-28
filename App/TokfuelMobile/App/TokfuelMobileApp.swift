import SwiftUI
import WidgetKit
import TokfuelSync

@main
struct TokfuelMobileApp: App {
    var body: some Scene {
        WindowGroup { UsageListView() }
    }
}

@MainActor
final class UsageModel: ObservableObject {
    @Published var macs = Sync.repository.cached()
    @Published var needsUpdate = false
    @Published var failed = false
    @Published var hasLoaded = false

    func refresh() async {
        let result = await Sync.repository.refresh()
        macs = result.macs
        needsUpdate = result.needsUpdate
        failed = result.failed
        hasLoaded = true
        WidgetCenter.shared.reloadAllTimelines()
    }
}
