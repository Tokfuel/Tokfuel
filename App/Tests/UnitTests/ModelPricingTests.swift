import Foundation
import Testing
@testable import TokfuelCore

struct ModelPricingTests {
    private let million = 1_000_000

    private func cost(_ model: String, _ tokens: TokenUsage, isFast: Bool = false) -> Double? {
        ModelPricing.cost(model: model, tokens: tokens, isFast: isFast)
    }

    private func isClose(_ value: Double?, _ expected: Double) -> Bool {
        value.map { abs($0 - expected) < 1e-9 } ?? false
    }

    /// 公式の単価表の行をそのまま書き写したもの（入力、5 分書き込み、1 時間書き込み、読み取り、出力）。
    @Test(arguments: [
        ("claude-opus-5-6", 4.0, 5.0, 8.0, 0.20, 20.0),
        ("claude-sonnet-5-5", 2, 2.5, 4, 0.10, 10),
        ("claude-sonnet-5", 2, 2.5, 4, 0.20, 10),
        ("claude-fable-5-1", 10, 12.5, 20, 0.25, 50),
        ("claude-opus-4-1", 15, 18.75, 30, 1.5, 75),
        ("claude-haiku-4-5", 1, 1.25, 2, 0.1, 5)
    ])
    func 公式の単価と一致する(model: String, input: Double, write5m: Double, write1h: Double,
                    read: Double, output: Double) {
        #expect(isClose(cost(model, TokenUsage(input: million)), input))
        #expect(isClose(cost(model, TokenUsage(cacheWrite: million)), write5m))
        #expect(isClose(cost(model, TokenUsage(cacheWrite: million, longCacheWrite: million)), write1h))
        #expect(isClose(cost(model, TokenUsage(cacheRead: million)), read))
        #expect(isClose(cost(model, TokenUsage(output: million)), output))
    }

    @Test func 長いプロンプトは全トークンが割増になる() {
        #expect(isClose(cost("claude-haiku-5-5", TokenUsage(input: 100_000, output: 1_000)),
                        0.1 * 0.1 + 0.001 * 0.5))
        #expect(isClose(cost("claude-haiku-5-5", TokenUsage(input: 100_001, output: 1_000)),
                        0.100001 * 0.5 + 0.001 * 2.5))
        // キャッシュから読んだぶんもプロンプトの長さに数える。
        #expect(isClose(cost("gpt-5.6-terra", TokenUsage(input: 1_000, cacheRead: 272_000, output: 1_000)),
                        0.001 * 4 + 0.272 * 0.4 + 0.001 * 18))
    }

    @Test func 高速モードは割増率が分かるモデルだけ計算する() {
        #expect(isClose(cost("claude-opus-5-6", TokenUsage(output: million), isFast: true), 40))
        #expect(cost("claude-sonnet-5-6", TokenUsage(output: million), isFast: true) == nil)
    }

    @Test(arguments: ["claude-opus-5-6-20261101", "us.anthropic.claude-opus-5-6", "anthropic/claude-opus-5.6",
                      "claude-opus-5-6[1m]", "claude-opus-5-6-latest", "Claude-Opus-5-6"])
    func 書き方の揺れを同じモデルとして扱う(model: String) {
        #expect(isClose(cost(model, TokenUsage(input: million)), 4))
    }

    /// 前方一致で当てると、知らないモデルにもっともらしい誤った金額がつく。
    @Test(arguments: ["gpt-5.7", "claude-opus-5-9", "gpt-5.6-sol-mini", "codex-auto-review", ""])
    func 知らないモデルは金額を作らない(model: String) {
        #expect(cost(model, TokenUsage(input: million)) == nil)
    }
}
