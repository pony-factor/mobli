import Foundation

@main struct CalendarDayChecks {
    static func main() async throws {
        let newYork = TimeZone(identifier: "America/New_York")!
        let utc = TimeZone(secondsFromGMT: 0)!
        let instant = ISO8601DateFormatter().date(from: "2026-10-26T15:00:00Z")!
        let birthdays = Data(#"""
        {"birthdays":[{"name":"Hazel","month":10,"day":26,"year":1959},
                      {"name":"Unknown","month":2,"day":null},
                      {"name":"Not today","month":7,"day":30}]}
        """#.utf8)
        let events = Data(#"""
        {"events":[{"title":"Book club","date":"2026-10-26"},
                   {"id":"annual","name":"Anniversary","month":10,"day":26},
                   {"title":"Three-day conference","start_date":"2026-10-25","end_date":"2026-10-27"},
                   {"title":"Future date","date":"2026-10-27"}]}
        """#.utf8)
        let entries = try CalendarDayParsing.entries(
            documents: ["birthdays.json": birthdays, "events.json": events],
            on: instant, in: newYork
        )
        precondition(entries.count == 4)
        precondition(entries.contains { $0.title == "Hazel's birthday" })
        precondition(entries.contains { $0.title == "Book club" })
        precondition(entries.contains { $0.title == "Anniversary" })
        precondition(entries.contains { $0.title == "Three-day conference" })
        precondition(!entries.contains { $0.title.contains("Unknown") || $0.title == "Future date" })
        precondition(CalendarDayParsing.validDate("2026-02-30") == nil)
        precondition(CalendarDayParsing.validDate("2024-02-29") == "2024-02-29")

        let flights = Data(#"""
        {"trips":[{"name":"Holiday","booking_status":"not_confirmed",
                  "start_date":"2026-12-22","end_date":"2026-12-30",
                  "flights":[{"date":"2026-12-22","origin":{"airport_code":"FLL"},
                              "destination":{"airport_code":"CLT"},
                              "departure_local":"2026-12-22T09:57:00-05:00"},
                             {"date":"2026-12-30","origin":{"airport_code":"CLT"},
                              "destination":{"airport_code":"FLL"}}]}]}
        """#.utf8)
        let flightDay = ISO8601DateFormatter().date(from: "2026-12-22T12:00:00Z")!
        let flightEntries = try CalendarDayParsing.entries(
            documents: ["flights.json": flights], on: flightDay, in: newYork
        )
        precondition(flightEntries.count == 1)
        precondition(flightEntries[0].title == "Flight FLL → CLT")
        let interveningDay = ISO8601DateFormatter().date(from: "2026-12-25T12:00:00Z")!
        let interveningEntries = try CalendarDayParsing.entries(
            documents: ["flights.json": flights], on: interveningDay, in: newYork
        )
        precondition(interveningEntries.isEmpty)

        let deadlines = Data(#"""
        {"deadlines":[{"id":"incident","name":"Incident notification","date":"2026-12-13",
                      "due_at":"2026-12-13T18:05:00Z","featured":true,"notes":"Notify",
                      "source":"https://github.com/example/repo/issues/84","prompt":"Review checklist"},
                      {"name":"Tax deadline","date":"2027-04-15"}]}
        """#.utf8)
        let featured = try CalendarFeaturedDeadline.parse(["deadlines.json": deadlines])
        precondition(featured.count == 1 && featured[0].id == "incident")
        precondition(featured[0].dateLabel(in: newYork).contains("13:05"))
        precondition(featured[0].prompt == "Review checklist")
        precondition(CalendarFeaturedDeadline.githubRepository("owner/calendar") == "owner/calendar")
        precondition(CalendarFeaturedDeadline.githubRepository("~/calendar") == nil)
        precondition(CalendarFeaturedDeadline.githubRepository("-R/calendar") == nil)
        let incidentDay = ISO8601DateFormatter().date(from: "2026-12-13T12:00:00Z")!
        let incidentEntries = try CalendarDayParsing.entries(documents: ["deadlines.json": deadlines], on: incidentDay, in: newYork)
        precondition(incidentEntries.count == 1 && incidentEntries[0].detail.contains("13:05"))
        let japan = TimeZone(identifier: "Asia/Tokyo")!
        let followingDay = ISO8601DateFormatter().date(from: "2026-12-14T12:00:00Z")!
        let japanEntries = try CalendarDayParsing.entries(documents: ["deadlines.json": deadlines], on: followingDay, in: japan)
        precondition(japanEntries.count == 1)
        let taxDay = ISO8601DateFormatter().date(from: "2027-04-15T12:00:00Z")!
        let taxEntries = try CalendarDayParsing.entries(documents: ["deadlines.json": deadlines], on: taxDay, in: newYork)
        precondition(taxEntries.count == 1 && taxEntries[0].title == "Tax deadline")

        let late = ISO8601DateFormatter().date(from: "2026-10-27T03:45:00Z")!
        precondition(CalendarDayParsing.dayKey(late, in: utc) == "2026-10-27")
        precondition(CalendarDayParsing.dayKey(late, in: newYork) == "2026-10-26")
        let cutoff = CalendarReminderPolicy.nextReminder(after: late, in: newYork)
        precondition(abs(cutoff.timeIntervalSince(late) - 15 * 60) < 1)
        let morning = ISO8601DateFormatter().date(from: "2026-10-26T14:00:00Z")!
        precondition(abs(CalendarReminderPolicy.nextReminder(after: morning, in: newYork)
                         .timeIntervalSince(morning) - 3600) < 1)

        let key = "example/calendar|2026-10-26|birthday:10:26:Hazel"
        precondition(CalendarReminderPolicy.eligible(key: key, now: morning, done: [:], snoozed: [:]))
        precondition(!CalendarReminderPolicy.eligible(key: key, now: morning,
                                                       done: [key: morning.timeIntervalSince1970], snoozed: [:]))
        precondition(!CalendarReminderPolicy.eligible(key: key, now: morning,
                                                       done: [:], snoozed: [key: morning.timeIntervalSince1970 + 300]))
        precondition(CalendarReminderPolicy.eligible(key: key, now: morning,
                                                     done: [:], snoozed: [key: morning.timeIntervalSince1970 - 1]))
        // A completed occurrence must not hide next year's matching birthday.
        let nextYear = key.replacingOccurrences(of: "2026-10-26", with: "2027-10-26")
        precondition(CalendarReminderPolicy.eligible(key: nextYear, now: morning,
                                                     done: [key: morning.timeIntervalSince1970], snoozed: [:]))
        let rangeStart = ISO8601DateFormatter().date(from: "2027-03-13T22:00:00Z")!
        let sampleDocuments: [String: Data] = [
            "birthdays.json": Data(#"{"birthdays":[{"name":"Example person","month":3,"day":14}]}"#.utf8),
            "flights.json": Data(#"{"trips":[{"flights":[{"date":"2027-03-15","origin":{"airport_code":"SEA"},"destination":{"airport_code":"SFO"}}]}]}"#.utf8),
            "events.json": Data(#"""
            {"events":[{"title":"Example event","start_date":"2027-03-13","end_date":"2027-03-14"},
                       {"title":"Last day","date":"2027-04-11"},
                       {"title":"Out of range","date":"2027-04-12"}]}
            """#.utf8),
            "deadlines.json": Data(#"""
            {"deadlines":[{"name":"Regular deadline","date":"2027-03-14","due_at":"2027-03-14T01:00:00Z"},
                          {"id":"notice","featured":true,"name":"Example notice","date":"2027-03-16"}]}
            """#.utf8),
        ]
        let upcoming = try CalendarDayParsing.upcoming(documents: sampleDocuments, from: rangeStart, in: newYork)
        precondition(upcoming.map(\.id) == ["2027-03-13", "2027-03-14", "2027-03-15", "2027-03-16", "2027-04-11"])
        let sameDay = try CalendarDayParsing.entries(documents: sampleDocuments, on: rangeStart, in: newYork)
        precondition(upcoming[0].entries == sameDay)
        precondition(upcoming[0].entries.contains { $0.title == "Regular deadline" })
        precondition(upcoming[1].entries.count == 2)
        precondition(upcoming[2].entries.first?.title == "Flight SEA → SFO")
        let featuredNotices = try CalendarFeaturedDeadline.parse(sampleDocuments)
        precondition(featuredNotices.map(\.id) == ["notice"])

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let other = folder.appendingPathComponent("other")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let loader = CalendarDocumentLoader()
        let filename = "events.json"
        let first = Data(#"{"events":[{"title":"First","date":"2027-03-13"}]}"#.utf8)
        let replacement = Data(#"{"events":[{"title":"Replacement","date":"2027-03-13"}]}"#.utf8)
        try first.write(to: folder.appendingPathComponent(filename))
        try replacement.write(to: other.appendingPathComponent(filename))
        async let readOne = loader.load(source: folder.path)
        async let readTwo = loader.load(source: folder.path)
        let paired = try await (readOne, readTwo)
        precondition(paired.0[filename] == first && paired.1[filename] == first)
        try replacement.write(to: folder.appendingPathComponent(filename))
        let cached = try await loader.load(source: folder.path)
        precondition(cached[filename] == first)
        let refreshed = try await loader.load(source: folder.path, force: true)
        precondition(refreshed[filename] == replacement)
        let isolated = try await loader.load(source: other.path)
        precondition(isolated[filename] == replacement)
        do {
            _ = try await loader.load(source: folder.appendingPathComponent("missing").path)
            preconditionFailure("An unreadable source must not return another folder's data")
        } catch CalendarSourceError.noFiles {
            // A missing local source never falls back to GitHub or cached data.
        }

        print("Calendar day/Agenda parity, recurrence, local cache, and reminder-policy checks passed")
    }
}
