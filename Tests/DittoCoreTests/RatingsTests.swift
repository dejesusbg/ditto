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

    @Test func whatItLearnedCanBeSeenAndForgotten() {
        let recipes = Recipes(file: temporary("learned").appending(path: "new/worked.jsonl"))
        #expect(recipes.learned().isEmpty && !recipes.forget(["x"]))
        for (request, command, say) in [("open my last PDF", "open a", nil), ("Volume to 30.", "volume 30", "Set"), ("what's on today", "agenda", nil), ("volume to 40", "volume 40", "Set"), ("show the newest PDF", "open a", nil),
                                        ("what have you learned", "ditto-cli learned", "x")] as [(String, String, String?)] { recipes.add(.init(request: request, command: command, say: say)) }
        #expect(recipes.learned().map(\.request) == ["show the newest PDF", "volume to 40", "what's on today", "open my last PDF"])
        #expect(recipes.learned().map(\.atOnce) == [false, true, false, false])
        // Said a little differently, and only that one: the other PDF request is another row.
        #expect(recipes.forget(["Open my last pdf"]) && !recipes.forget(["open my last PDF"]))
        #expect(recipes.learned().map(\.request) == ["show the newest PDF", "volume to 40", "what's on today"])
        #expect(recipes.forget(["volume to 80"]) && recipes.proven(for: "volume to 30") == nil)
        recipes.forgetAll()
        #expect(recipes.all().isEmpty)
    }

    /// The wrong way isn't what the next one starts from, in whatever words it was asked for. The rest stays.
    @Test func aBadDayIsForgotten() {
        let recipes = Recipes(file: temporary("bad").appending(path: "worked.jsonl"))
        for (request, command) in [("open my last PDF", "open wrong"), ("show the newest PDF", "open wrong"), ("what's on today", "agenda")] { recipes.add(.init(request: request, command: command)) }
        #expect(!recipes.forget([], wrong: true) && !recipes.forget(["something it only answered"], wrong: true))
        #expect(recipes.forget(["show the newest PDF", "something it only answered"], wrong: true))
        #expect(recipes.all().map(\.request) == ["what's on today"] && recipes.similar(to: "open my last PDF").isEmpty)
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
