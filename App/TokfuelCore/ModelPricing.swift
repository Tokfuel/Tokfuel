import Foundation
import os

/// 100 万トークンあたりの米ドル。
public struct ModelRate: Sendable, Equatable {
    public let input: Double
    public let cacheRead: Double
    public let cacheWrite: Double
    public let longCacheWrite: Double
    public let output: Double

    public init(input: Double, cacheRead: Double, cacheWrite: Double, longCacheWrite: Double, output: Double) {
        self.input = input
        self.cacheRead = cacheRead
        self.cacheWrite = cacheWrite
        self.longCacheWrite = longCacheWrite
        self.output = output
    }

    /// Anthropic の書き込みは 5 分が入力の 1.25 倍、1 時間が 2 倍。GPT-5.6 以降の 30 分 / 12 時間も同じ比率。
    init(_ input: Double, _ output: Double, cached: Double, chargesWrites: Bool = true) {
        self.init(input: input, cacheRead: cached, cacheWrite: chargesWrites ? input * 1.25 : input,
                  longCacheWrite: chargesWrites ? input * 2 : input, output: output)
    }
}

/// 2026-12-27 に次の公式ページで確認した。
/// https://platform.claude.com/docs/en/about-claude/pricing
/// https://developers.openai.com/api/docs/pricing
public enum ModelPricing {
    struct Price {
        let standard: ModelRate
        /// プロンプトがしきい値を超えたリクエストは、全トークンがこちらの単価になる。
        var long: (threshold: Int, rate: ModelRate)?
        var fastMultiplier: Double?
    }

    public static func cost(model: String, tokens: TokenUsage, isFast: Bool = false,
                            extraRates: [String: ModelRate] = [:]) -> Double? {
        let name = canonicalName(model)
        guard let price = table[name] ?? extraRates[name].map({ Price(standard: $0) }) else { return nil }
        // 割増率が分からないまま標準単価で出すと、実際より安い金額を断言してしまう。
        guard let multiplier = isFast ? price.fastMultiplier : 1 else { return nil }
        var rate = price.standard
        if let long = price.long, tokens.prompt > long.threshold { rate = long.rate }
        let short = tokens.cacheWrite - tokens.longCacheWrite
        return (Double(tokens.input) * rate.input
            + Double(tokens.cacheRead) * rate.cacheRead
            + Double(short) * rate.cacheWrite
            + Double(tokens.longCacheWrite) * rate.longCacheWrite
            + Double(tokens.output) * rate.output) * multiplier / 1_000_000
    }

    /// 前方一致では探さない。未知の `gpt-5.7` を `gpt-5` の単価で計算するような、もっともらしい誤りを防ぐため。
    public static func canonicalName(_ model: String) -> String {
        if let known = names.withLock({ $0[model] }) { return known }
        let name = normalize(model)
        names.withLock { $0[model] = name }
        return name
    }

    /// 履歴 1 件ごとに呼ばれるのにモデルは十数種類しかない。毎回正規表現を組み立てると、10 万件で 6 秒かかる。
    private static let names = OSAllocatedUnfairLock(initialState: [String: String]())

    private static func normalize(_ model: String) -> String {
        var name = model.lowercased()
        if let slash = name.lastIndex(of: "/") { name = String(name[name.index(after: slash)...]) }
        if let range = name.range(of: "anthropic.") { name = String(name[range.upperBound...]) }
        name = name.replacing(/\[1m\]$/, with: "")
        name = name.replacing(/([-@]\d{8}|-\d{4}-\d{2}-\d{2}|-latest)$/, with: "")
        if name.hasPrefix("claude-") { name = name.replacingOccurrences(of: ".", with: "-") }
        return name
    }

    private static func claude(_ input: Double, _ output: Double, cached: Double = 0.1,
                               fast: Double? = nil) -> Price {
        Price(standard: ModelRate(input, output, cached: input * cached), fastMultiplier: fast)
    }

    private static func gpt(_ input: Double, _ output: Double, cached: Double = 0.1,
                            hasLongRate: Bool = false, chargesWrites: Bool = false) -> Price {
        let standard = ModelRate(input, output, cached: input * cached, chargesWrites: chargesWrites)
        guard hasLongRate else { return Price(standard: standard) }
        return Price(standard: standard, long: (272_000, ModelRate(
            input * 2, output * 1.5, cached: input * cached * 2, chargesWrites: chargesWrites)))
    }

    private static let table: [String: Price] = [
        "claude-fable-5-2": claude(8, 40, cached: 0.025, fast: 2),
        "claude-mythos-5-2": claude(8, 40, cached: 0.025, fast: 2),
        "claude-fable-5-1": claude(10, 50, cached: 0.025),
        "claude-mythos-5-1": claude(10, 50, cached: 0.025),
        "claude-fable-5": claude(10, 50),
        "claude-mythos-5": claude(10, 50),
        "claude-opus-5-6": claude(4, 20, cached: 0.05, fast: 2),
        "claude-opus-5-5": claude(4, 20, cached: 0.05, fast: 2),
        "claude-opus-5": claude(5, 25, fast: 2),
        "claude-opus-4-8": claude(5, 25),
        "claude-opus-4-7": claude(5, 25),
        "claude-opus-4-6": claude(5, 25),
        "claude-opus-4-5": claude(5, 25),
        "claude-opus-4-1": claude(15, 75),
        "claude-opus-4": claude(15, 75),
        "claude-sonnet-5-6": claude(2, 10, cached: 0.05),
        "claude-sonnet-5-5": claude(2, 10, cached: 0.05),
        "claude-sonnet-5": claude(2, 10),
        "claude-sonnet-4-6": claude(3, 15),
        "claude-sonnet-4-5": claude(3, 15),
        "claude-sonnet-4": claude(3, 15),
        "claude-haiku-5-5": Price(
            standard: ModelRate(0.1, 0.5, cached: 0.01),
            long: (100_000, ModelRate(0.5, 2.5, cached: 0.05))),
        "claude-haiku-4-5": claude(1, 5),

        "gpt-6.3-astra": gpt(8, 40, cached: 0.05, hasLongRate: true, chargesWrites: true),
        "gpt-6.2-astra": gpt(8, 40, cached: 0.05, hasLongRate: true, chargesWrites: true),
        "gpt-6-astra": gpt(10, 50, hasLongRate: true, chargesWrites: true),
        "gpt-6.2-sol": gpt(2, 10, cached: 0.05, hasLongRate: true, chargesWrites: true),
        "gpt-6.1-sol": gpt(2, 10, cached: 0.05, hasLongRate: true, chargesWrites: true),
        "gpt-6-sol": gpt(2, 10, hasLongRate: true, chargesWrites: true),
        "gpt-6.1-terra": gpt(1, 5, cached: 0.05, hasLongRate: true, chargesWrites: true),
        "gpt-6-luna": gpt(0.1, 0.5, hasLongRate: true, chargesWrites: true),
        "gpt-5.6-sol": gpt(5, 30, hasLongRate: true, chargesWrites: true),
        "gpt-5.6-terra": gpt(2, 12, hasLongRate: true, chargesWrites: true),
        "gpt-5.6-luna": gpt(0.2, 1.2, hasLongRate: true, chargesWrites: true),
        "gpt-5.5": gpt(5, 30, hasLongRate: true),
        "gpt-5.4": gpt(2.5, 15, hasLongRate: true),
        "gpt-5.4-mini": gpt(0.75, 4.5),
        "gpt-5.4-nano": gpt(0.2, 1.25),
        "gpt-5.3-codex": gpt(1.75, 14),
        "gpt-5.2": gpt(1.75, 14),
        "gpt-5.1": gpt(1.25, 10),
        // 現行ページからは消えた旧モデル。提供中だった 2026-07 時点の公式単価で、過去の履歴の計算に使う。
        "gpt-5.1-codex-max": gpt(1.25, 10),
        "gpt-5": gpt(1.25, 10),
        "gpt-5-mini": gpt(0.25, 2),
        "gpt-5-nano": gpt(0.05, 0.4),
    ]
}
