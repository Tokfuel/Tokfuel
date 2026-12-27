import Foundation

/// `input` はキャッシュを含まない。4 つは重ならず、足すと処理トークンの総数になる。
public struct TokenUsage: Sendable, Equatable, Codable {
    public var input: Int
    public var cacheRead: Int
    public var cacheWrite: Int
    /// `cacheWrite` のうち長期（1 時間以上）で書いたぶん。単価が違うので分けて持つ。
    public var longCacheWrite: Int
    public var output: Int

    public init(input: Int = 0, cacheRead: Int = 0, cacheWrite: Int = 0,
                longCacheWrite: Int = 0, output: Int = 0) {
        self.input = input
        self.cacheRead = cacheRead
        self.cacheWrite = cacheWrite
        self.longCacheWrite = min(longCacheWrite, cacheWrite)
        self.output = output
    }

    public var prompt: Int { input + cacheRead + cacheWrite }
    public var total: Int { prompt + output }

    public static func + (lhs: TokenUsage, rhs: TokenUsage) -> TokenUsage {
        TokenUsage(input: lhs.input + rhs.input, cacheRead: lhs.cacheRead + rhs.cacheRead,
                   cacheWrite: lhs.cacheWrite + rhs.cacheWrite,
                   longCacheWrite: lhs.longCacheWrite + rhs.longCacheWrite, output: lhs.output + rhs.output)
    }

    public static func += (lhs: inout TokenUsage, rhs: TokenUsage) { lhs = lhs + rhs }

    public static func format(_ count: Int) -> String {
        let value = Double(count)
        // 999,950 以上を K で丸めると「1000.0K」になるので、単位の境目は丸めた後の値で決める。
        switch value {
        case ..<1_000: return "\(count)"
        case ..<999_950: return String(format: "%.1fK", value / 1_000)
        case ..<999_950_000: return String(format: "%.1fM", value / 1_000_000)
        default: return String(format: "%.1fB", value / 1_000_000_000)
        }
    }
}
