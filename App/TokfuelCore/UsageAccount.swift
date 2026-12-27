import Foundation

/// 支払い方。定額プランの利用を API の単価で金額にしても、誰も払わない額になるので、従量課金の額と混ぜない。
public enum Billing: String, CaseIterable, Identifiable, Sendable, Codable {
    case subscription, metered

    public var id: String { rawValue }
    public var label: String { self == .subscription ? "定額" : "従量課金" }
}

/// 使用量を数える単位。同じエージェントでも、個人用と会社用で設定フォルダを分けていれば別に数える。
public struct UsageAccount: Identifiable, Hashable, Sendable {
    /// 表示の設定とキャップの対象に使うので変えない。既定のフォルダはエージェント名だけ（`claude`）。
    public let id: String
    public let agent: Agent
    public let defaultName: String

    public init(agent: Agent, suffix: String? = nil) {
        self.agent = agent
        if let suffix, !suffix.isEmpty {
            id = "\(agent.rawValue):\(suffix)"
            let name = suffix.split(whereSeparator: { "-_".contains($0) })
                .map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
            defaultName = "\(agent.shortName) \(name)"
        } else {
            id = agent.rawValue
            defaultName = agent.shortName
        }
    }
}
