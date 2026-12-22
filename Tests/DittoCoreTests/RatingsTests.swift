import Foundation
import Testing
@testable import DittoCore

@Suite struct RatingsTests {
    @Test func asksAfterAFewRequestsAndOnceADay() {
        let now = Date()
        #expect(!Ratings.isDue(after: 4, last: nil, now: now))
        #expect(Ratings.isDue(after: 5, last: nil, now: now))
        #expect(!Ratings.isDue(after: 50, last: now.addingTimeInterval(-3600), now: now))
        #expect(Ratings.isDue(after: 5, last: now.addingTimeInterval(-24 * 3600), now: now))
    }

    @Test func addsThemUpByModel() {
        let ratings = Ratings(file: temporary("ratings").appending(path: "new/ratings.jsonl"))
        #expect(ratings.summary == nil)
        for (rating, model) in [(Ratings.Rating.bad, "sonnet"), (.good, "haiku"), (.good, "haiku"), (.bad, "haiku")] { ratings.add(.init(rating: rating, model: model)) }
        #expect(ratings.summary == "haiku 2 good, 1 bad; sonnet 1 bad")
        #expect(ratings.all().count == 4)
    }

    @Test func theSwitchIsRememberedAndRemoved() {
        let name = "dev.ditto.test.ratings", settings = Settings(name)
        defer { settings.removeAll(); UserDefaults.standard.removePersistentDomain(forName: name) }
        #expect(settings.asksToRate && settings.askedToRate == nil)
        (settings.asksToRate, settings.askedToRate) = (false, Date())
        #expect(!Settings(name).asksToRate)
        settings.removeAll()
        #expect(settings.asksToRate && settings.askedToRate == nil)
    }
}
