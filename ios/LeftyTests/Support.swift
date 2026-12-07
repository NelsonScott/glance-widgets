import Foundation
import XCTest

enum Fixtures {
    static var names: [String] {
        (Bundle(for: FixtureDecodingTests.self).urls(forResourcesWithExtension: "json", subdirectory: "Fixtures") ?? [])
            .map { $0.deletingPathExtension().lastPathComponent }
            .sorted()
    }

    static func data(_ name: String) -> Data {
        let url = Bundle(for: FixtureDecodingTests.self).url(forResource: name, withExtension: "json", subdirectory: "Fixtures")!
        return try! Data(contentsOf: url)
    }

    static func json(_ name: String) -> [String: Any] {
        try! JSONSerialization.jsonObject(with: data(name)) as! [String: Any]
    }

    /// The fixture as a fresh answer, and its own clock.
    static func snapshot(_ name: String) -> (Snapshot, Date) {
        let s = Snapshot.from(stateJSON: data(name), receivedAt: Date())!
        return (s, s.state.generatedAt!)
    }

    static func today(_ name: String, at now: Date? = nil) -> TodayModel {
        let (s, clock) = snapshot(name)
        return s.todayModel(now: now ?? clock)
    }
}

let newYork = TimeZone(identifier: "America/New_York")!

func at(_ iso: String) -> Date { HubDate.parse(iso)! }

func event(_ json: String) -> TodaySection.Event {
    try! JSONDecoder().decode(TodaySection.Event.self, from: Data(json.utf8))
}

struct HeroTime: Equatable {
    var label: String
    var time: String
    var ampm: String
    var chip: String?
}

extension TodayStory.Hero {
    var time: HeroTime? {
        if case .time(let l, let t, let a, let c, _, _) = self { return HeroTime(label: l, time: t, ampm: a, chip: c) }
        return nil
    }
}
