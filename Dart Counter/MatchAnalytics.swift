import Foundation

struct CheckoutSample: Codable, Equatable, Sendable {
    var opportunities = 0
    var finishes = 0

    mutating func record(finished: Bool) {
        opportunities += 1
        if finished { finishes += 1 }
    }
}

// Bounded summaries keep snapshots and synchronized history independent of match length.
struct MatchAnalytics: Codable, Equatable {
    var visits = 0
    var points = 0
    var squaredVisitPoints = 0
    var visits60 = 0
    var firstNinePoints = 0
    var firstNineDarts = 0
    var currentLegDarts = 0
    var wonLegs = 0
    var wonLegDarts = 0
    var bestLeg: Int?
    var hits: [Int: Int] = [:]
    var checkoutVisits: [Int: CheckoutSample] = [:]
    var doubleOpportunities: [Int: CheckoutSample] = [:]

    static func hitKey(segment: Int, multiplier: Int) -> Int { segment * 4 + multiplier }

    mutating func recordVisit(points scored: Int, used: Int, startingAt: Int, doubleOut: Bool, darts: [DartThrow]) {
        visits += 1
        points += scored
        squaredVisitPoints += scored * scored
        if scored >= 60 { visits60 += 1 }

        let openingDarts = max(0, min(used, 9 - currentLegDarts))
        if openingDarts == used || (openingDarts > 0 && darts.count == used) {
            firstNineDarts += openingDarts
            firstNinePoints += openingDarts == used ? scored :
                (scored == 0 ? 0 : darts.prefix(openingDarts).reduce(0) { $0 + $1.value })
        }
        currentLegDarts += used

        let finished = scored == startingAt
        if doubleOut && CheckoutTable.suggestion(for: startingAt, doubleOut: true) != nil {
            checkoutVisits[startingAt, default: CheckoutSample()].record(finished: finished)
        }

        var remaining = startingAt
        for dart in darts {
            hits[Self.hitKey(segment: dart.segment, multiplier: dart.multiplier.rawValue), default: 0] += 1
            if doubleOut && (remaining == 50 || ((2...40).contains(remaining) && remaining.isMultiple(of: 2))) {
                doubleOpportunities[remaining, default: CheckoutSample()]
                    .record(finished: remaining == dart.value && dart.multiplier == .double)
            }
            remaining -= dart.value
        }
    }

    mutating func finishLeg() {
        wonLegs += 1
        wonLegDarts += currentLegDarts
        bestLeg = min(bestLeg ?? currentLegDarts, currentLegDarts)
    }
}
