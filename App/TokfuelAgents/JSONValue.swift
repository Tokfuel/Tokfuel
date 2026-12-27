import Foundation

enum JSONValue {
    static func count(_ value: Any?) -> Int {
        guard let number = value as? NSNumber, number.doubleValue.isFinite,
              number.doubleValue > 0, number.doubleValue < 1e15 else { return 0 }
        return number.intValue
    }

    static func amount(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, number.doubleValue.isFinite,
              number.doubleValue >= 0 else { return nil }
        return number.doubleValue
    }

    static func text(_ value: Any?) -> String? {
        (value as? String).flatMap { $0.isEmpty ? nil : $0 }
    }

    static func timestamp(_ value: Any?) -> Date? {
        guard let text = value as? String else { return nil }
        return (try? Date(text, strategy: .iso8601.year().month().day()
            .time(includingFractionalSeconds: true)))
            ?? (try? Date(text, strategy: .iso8601))
    }
}
