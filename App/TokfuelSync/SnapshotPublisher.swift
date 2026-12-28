import CloudKit
import Foundation

@MainActor
public final class SnapshotPublisher: ObservableObject {
    public static let minimumInterval: TimeInterval = 300
    /// 値が変わらない間も送り直し、iPhone に「何時間も前」と出ないようにする。
    private static let resendInterval: TimeInterval = 3_600
    private static let macIDKey = "snapshotMacID"
    /// レコードを置いたかを覚えておき、消し損ねたら次の起動でもやり直す。
    private static let publishedKey = "snapshotPublished"

    @Published public private(set) var problem: String?
    private let cloud: any SnapshotCloud
    private let defaults: UserDefaults
    private let now: () -> Date
    private var lastSaved: MacSnapshot?
    private var lastSavedAt: Date?
    private var failedAt: Date?
    private var isBusy = false

    public init(cloud: any SnapshotCloud, defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init) {
        self.cloud = cloud
        self.defaults = defaults
        self.now = now
    }

    public var macID: String {
        if let id = defaults.string(forKey: Self.macIDKey) { return id }
        let id = UUID().uuidString
        defaults.set(id, forKey: Self.macIDKey)
        return id
    }

    public func update(_ snapshot: MacSnapshot, isEnabled: Bool) async {
        // 更新が重なったぶんは捨てる。次の集計でまた呼ばれる。
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            if isEnabled {
                // 未サインインや圏外の間、集計のたびに送り直さない。
                if let failedAt, now().timeIntervalSince(failedAt) < Self.minimumInterval { return }
                guard isDue(snapshot) else { return }
                defaults.set(true, forKey: Self.publishedKey)
                try await cloud.save(snapshot)
                lastSaved = snapshot
                lastSavedAt = now()
            } else if defaults.bool(forKey: Self.publishedKey) {
                try await cloud.delete(macID: macID)
                defaults.set(false, forKey: Self.publishedKey)
                lastSaved = nil
                lastSavedAt = nil
            }
            problem = nil
            failedAt = nil
        } catch let error as CKError where error.code == .notAuthenticated {
            failedAt = now()
            problem = "iCloud にサインインしてください"
        } catch {
            failedAt = now()
            problem = "iCloud に送れませんでした"
        }
    }

    private func isDue(_ snapshot: MacSnapshot) -> Bool {
        guard let lastSaved, let lastSavedAt else { return true }
        let elapsed = now().timeIntervalSince(lastSavedAt)
        if elapsed >= Self.resendInterval { return true }
        return elapsed >= Self.minimumInterval && !snapshot.hasSameContent(as: lastSaved)
    }
}
