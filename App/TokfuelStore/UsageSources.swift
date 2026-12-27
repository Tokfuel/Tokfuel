import Foundation
import TokfuelCore
import TokfuelSettings

extension UsageStore {
    public func applyDriverSnapshots(_ snapshots: [String: CostSnapshot]) {
        driverDailyByID = snapshots.mapValues(\.daily)
        driverModelByID = snapshots.mapValues(\.byModel)
        driverTokensByID = snapshots.mapValues(\.tokensByModel)
        driverHealthByID = snapshots.mapValues(\.health)
    }

    public func applyDriverSessions(_ sessions: [String: [CostSnapshot.Session]]) {
        driverSessionsByID = sessions
    }

    public var displayedDrivers: [any CostDriver] {
        costDrivers.filter { settings.isEnabled($0.provider) }
    }

    /// この Mac に履歴が見つかったプロバイダ。存在を見るだけで、中身は読まない。
    public var detectedProviders: Set<UsageProvider> {
        var found = Set(costDrivers.filter(\.isAvailable).map(\.provider))
        let projects = settings.claudeDirectoryURL.appendingPathComponent("projects")
        if FileManager.default.fileExists(atPath: projects.path) { found.insert(.claude) }
        return found
    }

    /// 1 つに絞って使っていた人の選択は残し、それ以外は見つかったものを勧める。
    public var suggestedProviders: Set<UsageProvider> {
        let enabled = settings.enabledProviders
        if settings.providerRegistration != .pending, enabled != UsageProvider.legacyDefaults {
            return enabled
        }
        return detectedProviders
    }

    func fetchDriverSnapshots(from: String, to: String) async -> [String: CostSnapshot] {
        await fetchFromDrivers { await $0.snapshot(from: from, to: to) }
    }

    func fetchDriverSessions(from: String, to: String) async -> [String: [CostSnapshot.Session]] {
        await fetchFromDrivers { await $0.sessions(from: from, to: to) }.filter { !$0.value.isEmpty }
    }

    /// 遅いソース（Cursor の API など）が他のソースの表示を待たせないよう並行して取る。
    private func fetchFromDrivers<Value: Sendable>(
        _ fetch: @escaping @Sendable (any CostDriver) async -> Value
    ) async -> [String: Value] {
        let drivers = displayedDrivers.filter(\.isAvailable)
        return await withTaskGroup(of: (String, Value).self) { group in
            for driver in drivers {
                group.addTask { (driver.id, await fetch(driver)) }
            }
            var byID: [String: Value] = [:]
            for await (id, value) in group { byID[id] = value }
            return byID
        }
    }

    /// 劣化した二次ソース 1 件ぶんの注意書き。金額の 0 を「使っていない」と誤読させないため、
    /// UI はこれをそのまま金額の近くに出す。
    public struct SourceWarning: Identifiable, Equatable {
        public let id: String
        public let name: String
        public let message: String
        public let signInBundleID: String?
    }

    func isDegraded(_ id: String) -> Bool {
        if case .degraded = driverHealthByID[id] { return true }
        return false
    }

    /// 集計対象が全滅していると 0 円は情報ではなく誤情報なので、金額の代わりに「—」を出すために使う。
    /// Claude を含むときは扱わない——retok の失敗はエラー行が伝えるため。
    public var todayCostUnavailable: Bool {
        guard !settings.isEnabled(.claude) else { return false }
        let displayed = displayedDrivers
        guard !displayed.isEmpty else { return false }
        return displayed.allSatisfy { isDegraded($0.id) }
    }

    public var degradedSourceWarnings: [SourceWarning] {
        displayedDrivers.compactMap { driver in
            guard case .degraded(let reason) = driverHealthByID[driver.id] else { return nil }
            return SourceWarning(
                id: driver.id,
                name: driver.displayName,
                message: reason.message,
                signInBundleID: reason.isRecoverableBySignIn ? driver.signInBundleID : nil)
        }
    }

    public var menuBarSources: [MenuBarSource] {
        UsageProvider.allCases.filter(settings.isEnabled).map {
            MenuBarSource(name: $0.displayName, today: todayCost(forSource: $0.id),
                          month: budgetSpend(forSource: $0.id), isUnavailable: isDegraded($0.id))
        }
    }
}
