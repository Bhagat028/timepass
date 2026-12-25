import Foundation

/// What the model has cost today, and whether there is any budget left.
public struct DailySpend: Equatable {
    /// Dollars. Resets at midnight.
    public static let limit = 3.0
    /// Charged when a reply does not say what it cost, so that silence can
    /// never make the limit unreachable. About fifty times the usual price.
    static let unknownCost = 0.001

    public private(set) var day: String
    public private(set) var dollars: Double

    public init(day: String, dollars: Double) {
        self.day = day
        self.dollars = dollars.isFinite ? max(0, dollars) : Self.limit
    }

    public func spent(on today: String) -> Double { day == today ? dollars : 0 }

    public func allows(on today: String) -> Bool { spent(on: today) < Self.limit }

    public mutating func add(reply: Data, on today: String) {
        struct Reply: Decodable {
            struct Usage: Decodable { let cost: Double? }
            let usage: Usage?
        }
        let cost = (try? JSONDecoder().decode(Reply.self, from: reply))?.usage?.cost ?? Self.unknownCost
        dollars = spent(on: today) + max(0, cost)
        day = today
    }
}
