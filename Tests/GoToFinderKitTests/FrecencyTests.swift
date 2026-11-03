import Foundation
import GoToFinderKit

enum FrecencyTests {
    private static let now = Date(timeIntervalSince1970: 1_700_000_000)

    static func register(_ suite: TestSuite) {
        suite.test("zero visits / nil date scores zero") {
            try expectEqual(Frecency.score(visitCount: 0, lastVisited: now, now: now,
                                           maxCount: 5, isFavorite: false, isSameApp: false), 0)
            try expectEqual(Frecency.score(visitCount: 1, lastVisited: nil, now: now,
                                           maxCount: 5, isFavorite: false, isSameApp: false), 0)
        }

        suite.test("recent beats old") {
            let recent = Frecency.score(visitCount: 1, lastVisited: now, now: now,
                                        maxCount: 1, isFavorite: false, isSameApp: false)
            let old = Frecency.score(visitCount: 1, lastVisited: now.addingTimeInterval(-30 * 86_400),
                                     now: now, maxCount: 1, isFavorite: false, isSameApp: false)
            try expectGreaterThan(recent, old, "recent score")
        }

        suite.test("favorite boost is 2x") {
            let plain = Frecency.score(visitCount: 1, lastVisited: now, now: now,
                                       maxCount: 1, isFavorite: false, isSameApp: false)
            let favorite = Frecency.score(visitCount: 1, lastVisited: now, now: now,
                                          maxCount: 1, isFavorite: true, isSameApp: false)
            try expectEqual(favorite / plain, 2.0, accuracy: 0.0001, "favorite boost")
        }

        suite.test("same app boost is 1.35x") {
            let otherApp = Frecency.score(visitCount: 3, lastVisited: now, now: now,
                                          maxCount: 3, isFavorite: false, isSameApp: false)
            let sameApp = Frecency.score(visitCount: 3, lastVisited: now, now: now,
                                         maxCount: 3, isFavorite: false, isSameApp: true)
            try expectEqual(sameApp / otherApp, 1.35, accuracy: 0.0001, "app boost")
        }

        suite.test("frequency increases score") {
            let once = Frecency.score(visitCount: 1, lastVisited: now, now: now,
                                      maxCount: 10, isFavorite: false, isSameApp: false)
            let many = Frecency.score(visitCount: 10, lastVisited: now, now: now,
                                      maxCount: 10, isFavorite: false, isSameApp: false)
            try expectGreaterThan(many, once, "frequency")
        }
    }
}
