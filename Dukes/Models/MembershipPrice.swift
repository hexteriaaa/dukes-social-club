//
//  MembershipPrice.swift
//  Dukes
//
//  The membership price exactly as Stripe has it, returned by the
//  `membership-price` Edge Function. Every amount the app shows is formatted
//  from this, so the screen can never disagree with what Stripe charges.
//  Never hardcode an amount in a view.
//

import Foundation

struct MembershipPrice: Decodable, Hashable {
    let priceId: String
    /// In the currency's smallest unit, as Stripe stores it (cents for USD).
    let unitAmount: Int
    /// ISO 4217 code, lowercase as Stripe sends it ("usd").
    let currency: String
    /// "day", "week", "month" or "year".
    let interval: String
    /// Bills once every `intervalCount` intervals (3 + "month" = quarterly).
    let intervalCount: Int

    // The Edge Function sends camelCase keys, so these match the property names.
    enum CodingKeys: String, CodingKey {
        case priceId
        case unitAmount
        case currency
        case interval
        case intervalCount
    }
}

// MARK: - Tolerant decoding

extension MembershipPrice {
    // The amount, currency and interval are required (without them there's no
    // honest price to show, and the screen offers a retry instead); the count
    // defaults to 1 like Stripe's own default.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        priceId = try c.decodeIfPresent(String.self, forKey: .priceId) ?? ""
        unitAmount = try c.decode(Int.self, forKey: .unitAmount)
        currency = try c.decode(String.self, forKey: .currency)
        interval = try c.decode(String.self, forKey: .interval)
        intervalCount = max(1, try c.decodeIfPresent(Int.self, forKey: .intervalCount) ?? 1)
    }
}

// MARK: - Display

extension MembershipPrice {
    /// The amount alone: "$15", "$12.50". Whole amounts drop the ".00".
    var formattedAmount: String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currency.uppercased()
        // The currency's own minor-unit count (2 for USD, 0 for JPY) turns
        // Stripe's integer amount back into a decimal one.
        let minorDigits = formatter.maximumFractionDigits
        var unitsPerMajor = 1
        for _ in 0..<minorDigits { unitsPerMajor *= 10 }
        if unitAmount % unitsPerMajor == 0 {
            formatter.minimumFractionDigits = 0
            formatter.maximumFractionDigits = 0
        }
        let amount = NSDecimalNumber(
            mantissa: UInt64(abs(unitAmount)),
            exponent: Int16(-minorDigits),
            isNegative: unitAmount < 0
        )
        return formatter.string(from: amount) ?? "\(currency.uppercased()) \(amount)"
    }

    /// Long form for prose and price rows: "$15 / month", "$150 / year",
    /// "$40 every 3 months".
    var longText: String {
        intervalCount == 1
            ? "\(formattedAmount) / \(interval)"
            : "\(formattedAmount) every \(intervalCount) \(interval)s"
    }

    /// Short form for buttons and menus: "$15/month". A multi-interval price
    /// keeps the long form, since "$40/3 months" reads badly.
    var shortText: String {
        intervalCount == 1 ? "\(formattedAmount)/\(interval)" : longText
    }

    /// "Billed monthly", "Billed yearly", "Billed every 3 months".
    var billingCadence: String {
        guard intervalCount == 1 else { return "Billed every \(intervalCount) \(interval)s" }
        switch interval {
        case "day": return "Billed daily"
        case "week": return "Billed weekly"
        case "month": return "Billed monthly"
        case "year": return "Billed yearly"
        default: return "Billed every \(interval)"
        }
    }
}

#if DEBUG
extension MembershipPrice {
    static let preview = MembershipPrice(
        priceId: "price_preview",
        unitAmount: 1500,
        currency: "usd",
        interval: "month",
        intervalCount: 1
    )
}
#endif
