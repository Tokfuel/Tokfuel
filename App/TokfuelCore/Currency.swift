import Foundation

public enum DisplayCurrency: String, CaseIterable, Identifiable, Sendable {
    case usd, jpy, eur, gbp, cny

    public var id: String { rawValue }
    public var code: String { rawValue.uppercased() }

    public var label: String {
        switch self {
        case .usd: return "米ドル ($)"
        case .jpy: return "日本円 (¥)"
        case .eur: return "ユーロ (€)"
        case .gbp: return "英ポンド (£)"
        case .cny: return "人民元 (CN¥)"
        }
    }

    /// 円と元はどちらも「¥」と書くので、並べて見る人が取り違えないよう元だけ国名を付ける。
    public var symbol: String {
        switch self {
        case .usd: return "$"
        case .jpy: return "¥"
        case .eur: return "€"
        case .gbp: return "£"
        case .cny: return "CN¥"
        }
    }

    var fractionDigits: Int { self == .jpy ? 0 : 2 }
}

/// 通貨設定とレートは UserDefaults から直接読むため、どの actor からでも呼べる。
/// `rate` は 1 米ドルあたりの額。0 以下は未取得で、そのあいだは米ドルのまま表示する。
public enum Money {
    public static let currencyKey = "displayCurrency"
    public static let rateDateKey = "exchangeRateDate"

    public nonisolated static func rateKey(for currency: DisplayCurrency) -> String {
        currency == .jpy ? "usdJpyRate" : "usdRate-\(currency.code)"
    }

    public nonisolated static func currentCurrency(in defaults: UserDefaults = .standard) -> DisplayCurrency {
        DisplayCurrency(rawValue: defaults.string(forKey: currencyKey) ?? "") ?? .usd
    }

    public nonisolated static func rate(
        for currency: DisplayCurrency, in defaults: UserDefaults = .standard
    ) -> Double {
        currency == .usd ? 1 : defaults.double(forKey: rateKey(for: currency))
    }

    public nonisolated static func currentRate(in defaults: UserDefaults = .standard) -> Double {
        rate(for: currentCurrency(in: defaults), in: defaults)
    }

    public nonisolated static func format(_ usd: Double) -> String {
        format(usd, currency: currentCurrency(), rate: currentRate())
    }

    public nonisolated static func format(_ usd: Double, currency: DisplayCurrency, rate: Double) -> String {
        let (shown, amount) = displayed(usd, currency: currency, rate: rate)
        return shown.symbol + grouped(amount, digits: amount >= 100 ? 0 : shown.fractionDigits)
    }

    /// 縦に並べて比べる表用。金額によって小数の有無が変わると、桁がそろわず大小を読み違える。
    public nonisolated static func formatAligned(_ usd: Double) -> String {
        let (shown, amount) = displayed(usd, currency: currentCurrency(), rate: currentRate())
        return shown.symbol + grouped(amount, digits: shown.fractionDigits)
    }

    private nonisolated static func displayed(
        _ usd: Double, currency: DisplayCurrency, rate: Double
    ) -> (currency: DisplayCurrency, amount: Double) {
        rate > 0 ? (currency, usd * rate) : (.usd, usd)
    }

    private nonisolated static func grouped(_ value: Double, digits: Int) -> String {
        value.formatted(.number.precision(.fractionLength(digits))
            .rounded(rule: .toNearestOrAwayFromZero).locale(Locale(identifier: "en_US")))
    }

    public nonisolated static func displayAmount(
        forUSD usd: Double, currency: DisplayCurrency, rate: Double
    ) -> Double {
        displayed(usd, currency: currency, rate: rate).amount
    }

    /// レートがそろっていなければ nil。元の額をそのまま返すと、30 ドルの上限が 30 円に化ける。
    public nonisolated static func convert(
        _ amount: Double, from: DisplayCurrency, to: DisplayCurrency, in defaults: UserDefaults
    ) -> Double? {
        guard from != to else { return amount }
        let (source, target) = (rate(for: from, in: defaults), rate(for: to, in: defaults))
        guard source > 0, target > 0 else { return nil }
        let scale = to == .jpy ? 1.0 : 100
        return (amount / source * target * scale).rounded() / scale
    }

    public nonisolated static func formatAxis(
        _ displayAmount: Double, currency: DisplayCurrency, rate: Double
    ) -> String {
        let shown = rate > 0 ? currency : .usd
        let rounded = displayAmount.rounded()
        // 円は桁が多く、そのまま書くと目盛りがグラフを圧迫する。
        if shown == .jpy, abs(rounded) >= 10_000 {
            let man = rounded / 10_000
            return man == man.rounded() ? "¥\(Int(man))万" : String(format: "¥%.1f万", man)
        }
        return shown.symbol + String(format: "%.0f", rounded)
    }
}

public enum ExchangeRateService {
    /// 送るのは通貨の名前だけ。切り替えるたびに問い合わせずに済むよう、対応する通貨をまとめて取る。
    static var url: URL? {
        let symbols = DisplayCurrency.allCases.filter { $0 != .usd }.map(\.code).joined(separator: ",")
        return URL(string: "https://api.frankfurter.dev/v1/latest?base=USD&symbols=\(symbols)")
    }

    @discardableResult
    public static func refreshIfNeeded(
        now: Date = Date(), defaults: UserDefaults = .standard, perform: HTTPClient.Performer? = nil
    ) async -> Bool {
        let currency = Money.currentCurrency(in: defaults)
        guard currency != .usd else { return false }
        let today = LocalDay.string(from: now)
        if defaults.string(forKey: Money.rateDateKey) == today,
           Money.rate(for: currency, in: defaults) > 0 { return false }

        struct Response: Decodable { let rates: [String: Double] }
        guard let url, let data = try? await HTTPClient.data(from: url, perform: perform),
              let rates = try? JSONDecoder().decode(Response.self, from: data).rates,
              rates[currency.code] ?? 0 > 0 else { return false }
        for currency in DisplayCurrency.allCases {
            if let rate = rates[currency.code], rate > 0 {
                defaults.set(rate, forKey: Money.rateKey(for: currency))
            }
        }
        defaults.set(today, forKey: Money.rateDateKey)
        return true
    }
}
