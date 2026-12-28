# iPhone アプリとウィジェット 実装計画

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** iPhone のウィジェットとアプリで、Mac が集計した上限の残りと今日の使用量を見られるようにする。

**Architecture:** Mac が利用者自身の CloudKit プライベート DB に Mac 1 台 1 レコードを書き、iPhone が読む。型と読み書きと表示の判定は新しい SPM target `TokfuelSync` に置き、Mac と iOS で共有する。iOS のアプリとウィジェットは Xcode プロジェクトから組む。

**Tech Stack:** Swift 6、SwiftUI、WidgetKit、AppIntents、CloudKit、Swift Testing。

**Spec:** `Docs/superpowers/specs/2026-12-28-iphone-widget-design.md`

## Global Constraints

- 新しいパッケージ依存は足さない。macOS 14+、iOS 17+。
- Bundle ID `com.akidon0000.tokfuel`、ウィジェット `com.akidon0000.tokfuel.widget`、コンテナ `iCloud.com.akidon0000.tokfuel`、App Group `group.com.akidon0000.tokfuel`、Team `XSC9AJPSP3`。
- ゾーン `Usage`、レコード型 `MacSnapshot`、中身は `encryptedValues["payload"]`。
- 送るのは設計の「送るデータ」の表だけ。プロンプト、会話、プロジェクト名、ファイルの場所、キャップ、サインイン情報は送らない。
- 設定「iPhone に残量を表示する」は初期状態オフ。書き込みは 5 分以上の間隔をあける。
- 取得できていないものを 0 と出さない。`App/` のコメントは理由だけを書く。
- 各タスクの終わりに `swift test` が通る。テストは実際の iCloud とユーザーの状態に触れない。
- 画面を足すときは `ScreenshotRenderer.screens` と `ui-preview.yml` の `ORDER` も直す。

## Review Focus

1. オフラインのまま Mac でオフにする → レコードが消えるまで、次の起動でも削除をやり直す（Task 3）。
2. iCloud が未サインイン → 落ちず、理由を出す（Task 3）。
3. 回復時刻や日付をまたいだ古い値 → 回復後の値にし、昨日の「今日」は出さない（Task 1）。
4. Mac のほうが新しい形式で書いた → 落ちず「アプリを更新してください」と出す（Task 1）。
5. 単価が無い、取得に失敗している → 「—」にする。0 にしない（Task 2）。

---

### Task 1: 共有する型と表示の判定

**Files:**
- Modify: `Package.swift`（platforms に `.iOS(.v17)`、target `TokfuelSync`（依存は `TokfuelCore`）、テストの依存）
- Create: `App/TokfuelSync/MacSnapshot.swift`, `App/TokfuelSync/SnapshotReading.swift`
- Test: `App/Tests/UnitTests/MacSnapshotTests.swift`

**Produces:**
```swift
public struct MacSnapshot: Codable, Sendable, Equatable {
    public static let currentVersion = 1
    public struct Today: Codable, Sendable, Equatable { public let day: String /* yyyy-MM-dd */; public let tokens: Int?; public let costUSD: Double? }
    public struct Account: Codable, Sendable, Equatable, Identifiable {
        public let id: String; public let name: String; public let agent: Agent; public let colorHex: String
        public let plan: String?; public let billing: Billing; public let limits: LimitStatus?; public let today: Today
    }
    public let version: Int; public let macID: String; public let macName: String
    public let writtenAt: Date; public let accounts: [Account]
    public func encoded() throws -> Data
    public static func decoded(_ data: Data) throws -> MacSnapshot  // version > currentVersion は SnapshotError.newerVersion
    public func hasSameContent(as other: MacSnapshot) -> Bool      // writtenAt と limits.checkedAt を除いて比べる
}
public enum SnapshotError: Error, Equatable { case newerVersion }
public enum SnapshotReading {
    public static func today(_ account: MacSnapshot.Account, now: Date, calendar: Calendar) -> MacSnapshot.Today?  // 日付が違えば nil
    public static func tightest(_ account: MacSnapshot.Account, now: Date) -> LimitStatus.Window?  // LimitStatus.tightest を使う
    public static func ageText(since: Date, now: Date) -> String  // 「たった今」「5分前」「3時間前」「2日前」
}
```

- [ ] テストを書く：`roundTrips`、`newerVersionThrows`（`version: 2` の JSON → `.newerVersion`）、`yesterdayIsNotToday`（`day` が前日 → `nil`）、`resetWindowReadsAsRecovered`（`usedPercent 90`、`resetsAt` が過去 → `remaining == 100`）、`sameContentIgnoresTimestamps`、`ageText`（30 秒「たった今」、300 秒「5分前」、10800 秒「3時間前」、172800 秒「2日前」）
- [ ] `swift test --filter MacSnapshot` が失敗することを確かめ、実装して通す
- [ ] `xcodebuild -scheme Tokfuel-Package -destination 'generic/platform=iOS' build` は Mac 専用 target で落ちるので、`xcodebuild -scheme TokfuelSync -destination 'generic/platform=iOS' build` が成功することを確かめる
- [ ] commit `feat(sync): iPhone に渡すスナップショットの型を足す`

### Task 2: Mac の集計からスナップショットを作る

**Files:**
- Create: `App/TokfuelUI/SnapshotBuilder.swift`
- Modify: `App/TokfuelUI/AccountAppearance.swift`（`func colorHex(of id: String) -> String` を切り出す）、`Package.swift`（`TokfuelUI` が `TokfuelSync` に依存）
- Test: `App/Tests/UnitTests/SnapshotBuilderTests.swift`（`UsageStoreTests` の `StubSource` の形を使う）

**Produces:** `extension UsageStore { public func snapshot(macID: String, macName: String) -> MacSnapshot }`
対象は `accounts` から `isIdle` を除いたもの。名前は `settings.name(of:)`。

- [ ] テスト：`excludedAndIdleAccountsAreLeftOut`、`unpricedCostIsNil`（`today(of:).isCostUnknown` → `costUSD == nil`、`tokens` は値あり）、`unknownAccountHasNilAmounts`（`isUnknown` → 両方 `nil`）、`subscriptionHasNoCost`（定額 → `costUSD == nil`）、`payloadHasNoPaths`（エントリのプロジェクトに `/Users/x/secret-project` を入れ、`encoded()` の文字列に `secret-project` が無い）
- [ ] 失敗を確かめ、実装して通す
- [ ] commit `feat(sync): 集計から iPhone 向けの内容を作る`

### Task 3: CloudKit への書き込みと Mac の設定

**Files:**
- Create: `App/TokfuelSync/SnapshotCloud.swift`（CloudKit の読み書き）、`App/TokfuelSync/SnapshotPublisher.swift`（間隔と削除の判定）
- Modify: `App/TokfuelSettings/AppSettings.swift`、`App/TokfuelUI/SettingsWindow.swift`（`privacy`）、`App/Tokfuel/AppDelegate.swift`（`observeChanges` の sink から呼ぶ）
- Test: `App/Tests/UnitTests/SnapshotPublisherTests.swift`

**Produces:**
```swift
public protocol SnapshotCloud: Sendable {
    func save(_ snapshot: MacSnapshot) async throws
    func delete(macID: String) async throws          // レコードが無いのは成功
    func fetchAll() async throws -> [Data]
}
public struct CloudKitSnapshotCloud: SnapshotCloud { public init(containerID: String = "iCloud.com.akidon0000.tokfuel"); public static var isEntitled: Bool }
@MainActor public final class SnapshotPublisher: ObservableObject {
    public static let minimumInterval: TimeInterval = 300
    @Published public private(set) var problem: String?
    public init(cloud: any SnapshotCloud, defaults: UserDefaults, now: @escaping () -> Date)
    public var macID: String   // 初回に UUID を作って defaults に保存
    public func update(_ snapshot: MacSnapshot, isEnabled: Bool) async
}
// AppSettings
@Published public var showsOnIPhone: Bool   // キー "showsOnIPhone"、初期値 false
```
`isEntitled` は `SecTaskCopyValueForEntitlement` で `com.apple.developer.icloud-services` を読む（macOS のみ。iOS は常に true）。権限が無いビルドで `CKContainer` を作ると落ちるので、`false` なら作らない。

- [ ] テスト（偽の `SnapshotCloud` を使う）：`disabledNeverSaves`、`unchangedContentIsNotSaved`、`changeWithinFiveMinutesWaits`（299 秒後は保存 1 回、301 秒後は 2 回）、`turningOffDeletes`、`failedDeleteIsRetriedAfterRelaunch`（削除が throw → 同じ `defaults` で作り直した publisher が `isEnabled: false` で再び `delete` を呼ぶ）、`signedOutSetsProblem`（`CKError.notAuthenticated` → `problem == "iCloud にサインインしてください"`）、その他の失敗は `"iCloud に送れませんでした"`
- [ ] 失敗を確かめ、実装して通す
- [ ] 設定の「プライバシー」に `LabeledContent("iPhone:")` を足す。`isEntitled` のときだけ出す。Toggle「iPhone に残量を表示する」、注記「アカウント名、上限の残り、今日のコストとトークン数を、あなたの iCloud に保存します。プロンプトやファイルの場所は送りません。」、`problem` があればその下に出す
- [ ] `ScreenshotRenderer` の `settings-privacy` は権限ありの状態で描く。`swift test` と `bash Scripts/ui-preview.sh` で見た目を確かめる
- [ ] commit `feat(sync): Mac から iCloud に残量を書き込む`

### Task 4: iPhone アプリ

**Files:**
- Create: `App/TokfuelMobile/project.yml` と生成した `TokfuelMobile.xcodeproj`（CI に XcodeGen を要らなくするため両方 commit）
- Create: `App/TokfuelMobile/App/TokfuelMobileApp.swift`, `App/TokfuelMobile/App/UsageListView.swift`, `App/TokfuelMobile/Shared/SnapshotCache.swift`, entitlements
- Create: `App/TokfuelSync/SnapshotRepository.swift`
- Test: `App/Tests/UnitTests/SnapshotRepositoryTests.swift`

**Consumes:** `SnapshotCloud.fetchAll`、`MacSnapshot.decoded`、`SnapshotReading`
**Produces:**
```swift
public struct SnapshotRepository: Sendable {
    public struct Result: Sendable { public let macs: [MacSnapshot]; public let needsUpdate: Bool; public let failed: Bool }
    public init(cloud: any SnapshotCloud, cacheURL: URL)
    public func cached() -> [MacSnapshot]
    public func refresh() async -> Result   // 失敗時は macs = cached()
}
```

- [ ] テスト：`failureFallsBackToCache`、`newerRecordSetsNeedsUpdate`（読めるレコードは残す）、`emptyCloudClearsCache`（Mac でオフにしたら端末にも残さない）
- [ ] 失敗を確かめ、実装して通す
- [ ] `project.yml`：アプリ target、ローカルパッケージ `../..` の `TokfuelSync`、iCloud（CloudKit）と App Group の entitlements。`xcodegen generate`
- [ ] 画面：`List` を Mac ごとの Section（1 台なら見出しなし）、アカウントごとに名前、枠ごとの残り % と回復までの時間、今日の使用量、フッターに「○分前の値」。`refreshable`。空のときは「Mac の Tokfuel で、設定 → プライバシー → 「iPhone に残量を表示する」をオンにしてください」。残り 20% 以下はオレンジと三角、5% 以下は赤
- [ ] `xcodebuild -project App/TokfuelMobile/TokfuelMobile.xcodeproj -scheme TokfuelMobile -destination 'platform=iOS Simulator,name=<xcrun simctl list devices で出る iPhone>' build` が成功し、シミュレータで空の状態を確かめる
- [ ] commit `feat(ios): 残量の一覧を出す iPhone アプリを足す`

### Task 5: ウィジェット

**Files:**
- Create: `App/TokfuelMobile/Widget/TokfuelWidget.swift`, `Widget/AccountIntent.swift`, `Widget/WidgetViews.swift`
- Create: `App/TokfuelSync/WidgetTimeline.swift`
- Modify: `App/TokfuelMobile/project.yml`
- Test: `App/Tests/UnitTests/WidgetTimelineTests.swift`

**Produces:** `public enum WidgetTimeline { public static func dates(for macs: [MacSnapshot], now: Date, calendar: Calendar) -> [Date] }`
`now`、次の 1 時間の 15 分刻み、その間の回復時刻と日付の変わり目を昇順で重複なく返す。

- [ ] テスト：`includesResetTime`、`includesMidnight`、`startsWithNowAndIsSorted`
- [ ] 失敗を確かめ、実装して通す
- [ ] ウィジェット：`systemSmall`、`systemMedium`（最大 4 件）、`accessoryCircular`、`accessoryRectangular`。`AppIntentConfiguration` でアカウントを選ぶ（未選択は残りが一番少ないもの）。`getTimeline` は `SnapshotRepository.refresh()` を呼び、各エントリに「○分前」を持たせ、`.after(now + 15 分)`
- [ ] シミュレータでプレビュー（残り 47%、16%、データなし、古い値）を確かめる
- [ ] commit `feat(ios): 残量のウィジェットを足す`

### Task 6: 署名、配布、記録

**Files:**
- Modify: `Tokfuel.entitlements`、`Scripts/testflight.sh`、`Scripts/setup-testflight-signing.sh`、`.github/workflows/testflight.yml`、`CLAUDE.md`、`Docs/handbook/testflight.md`、`Docs/legal/`、`README.md`、`README.ja.md`
- Create: `Scripts/testflight-ios.sh`、`Docs/adr/0005-icloud-iphone-widget/`（`write-adr` スキル）

- [ ] Developer ポータルで、コンテナ、App Group、両 App ID の iCloud と App Group を有効にする（`asc` でできない分はオーナーに画面の操作を頼む）
- [ ] Mac の entitlements に iCloud（CloudKit、コンテナ、`icloud-container-environment = Production`）を足す。`build.sh` の ad-hoc 署名と `testflight.sh build` には入れない（起動できなくなる）。`upload` のときだけ `signing.entitlements` に足す
- [ ] プロファイルを作り直す（Mac 用と iOS 用 2 つ）。スクリプトに iOS 分を足す
- [ ] `testflight-ios.sh`：`xcodebuild archive` と `-exportArchive` で App Store Connect へ送る。ワークフローに iOS の job を足し、`paths` にスクリプトを足す
- [ ] CloudKit のスキーマを開発環境で一度作り、本番へ反映する
- [ ] 記録：`CLAUDE.md` のグラウンドルール 1 に 7 番目の例外、ADR-0005、プライバシーポリシー、README 日英、`testflight.md`
- [ ] 実機確認：TestFlight 版 Mac でオン → iPhone アプリとウィジェットに出る → Mac でオフ → 消える
- [ ] commit し、PR を作る
