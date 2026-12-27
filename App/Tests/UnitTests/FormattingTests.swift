import Foundation
import Testing
@testable import TokfuelCore
@testable import TokfuelSettings
@testable import TokfuelCursor
@testable import TokfuelBudget
@testable import TokfuelAnalytics
@testable import TokfuelStore
@testable import TokfuelUI
@testable import Tokfuel

@Suite(.serialized)
struct MoneyFormattingTests {
    private func withJPY(rate: Double?, _ body: () -> Void) {
        let defaults = UserDefaults.standard
        defaults.set(DisplayCurrency.jpy.rawValue, forKey: Money.currencyKey)
        if let rate { defaults.set(rate, forKey: Money.rateKey(for: .jpy)) }
        defer {
            defaults.removeObject(forKey: Money.currencyKey)
            defaults.removeObject(forKey: Money.rateKey(for: .jpy))
        }
        body()
    }

    @Test func 百ドル未満はセント2桁() {
        #expect(Money.format(0) == "$0.00")
        #expect(Money.format(0.05) == "$0.05")
        #expect(Money.format(99.99) == "$99.99")
    }

    @Test func 百ドル以上は整数表示() {
        #expect(Money.format(100) == "$100")
        #expect(Money.format(1234.56) == "$1,235")
    }

    @Test func 日本円はレートで換算し整数円で桁区切り() {
        withJPY(rate: 150) {
            #expect(Money.format(2) == "¥300")
            #expect(Money.format(10) == "¥1,500")
        }
    }

    @Test func レート未取得の日本円はドルにフォールバック() {
        withJPY(rate: nil) {
            #expect(Money.format(2) == "$2.00")
        }
    }

    @Test func チャート軸の円は桁区切りなしで万以上は畳む() {
        #expect(Money.formatAxis(0, currency: .jpy, rate: 150) == "¥0")
        #expect(Money.formatAxis(1500, currency: .jpy, rate: 150) == "¥1500")
        #expect(Money.formatAxis(10_000, currency: .jpy, rate: 150) == "¥1万")
        #expect(Money.formatAxis(25_000, currency: .jpy, rate: 150) == "¥2.5万")
        #expect(Money.formatAxis(12, currency: .usd, rate: 0) == "$12")
    }

    @Test func 通貨ごとの記号と小数で書く() {
        #expect(Money.format(10, currency: .eur, rate: 0.9) == "€9.00")
        #expect(Money.format(200, currency: .gbp, rate: 0.8) == "£160")
        #expect(Money.format(10, currency: .cny, rate: 7) == "CN¥70.00")
        #expect(Money.format(10, currency: .eur, rate: 0) == "$10.00")
        #expect(Money.formatAxis(12, currency: .eur, rate: 0.9) == "€12")
    }

    @Test func 表の金額は桁がそろう() {
        #expect(Money.formatAligned(1638.2) == "$1,638.20")
        #expect(Money.formatAligned(62.94) == "$62.94")
    }

    // 金額を含む文は表示通貨に左右されるので、通貨を切り替えるこのスイートの中で確かめる。
    @Test func 小さな差は同じくらいと言う() {
        typealias Comparison = UsageStore.Comparison
        #expect(ComparisonText.text(Comparison(cost: 10.5, reference: 10, baseline: "先週")) == "先週と同じくらい")
        #expect(ComparisonText.text(Comparison(cost: 15, reference: 10, baseline: "先週")) == "先週より $5.00 多い")
        #expect(ComparisonText.text(Comparison(cost: 5, reference: 10, baseline: "先週")) == "先週より $5.00 少ない")
    }
}
