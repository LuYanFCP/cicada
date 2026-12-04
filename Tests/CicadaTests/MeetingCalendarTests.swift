import EventKit
import Foundation
import Testing
@testable import Cicada

@Suite struct MeetingCalendarTests {
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    func event(_ id: String, _ title: String, from: Int, to: Int) -> CalendarOccurrence {
        CalendarOccurrence(id: id, title: title, start: start.addingTimeInterval(Double(from)),
                           end: start.addingTimeInterval(Double(to)))
    }

    @Test func matchesOnlyTheMeetingInProgressAtRecordingStart() {
        let previous = event("previous", "Planning", from: -3600, to: 0)
        let current = event("current", "  Design review  ", from: 0, to: 3600)
        let later = event("later", "Demo", from: 3600, to: 5000)
        #expect(CalendarOccurrence.title(at: start, among: [previous, current, later]) == "Design review")
        #expect(CalendarOccurrence.title(at: start, among: [previous, later]) == nil)
    }

    @Test func overlappingInvitationsAreAmbiguousButCopiesOfOneOccurrenceAreNot() {
        let first = event("invite", "Sprint planning", from: -300, to: 1200)
        let sameName = event("different-invite", "Sprint planning", from: -300, to: 1200)
        let nextOccurrence = event("invite", "Sprint planning", from: 86_100, to: 87_600)
        #expect(CalendarOccurrence.title(at: start, among: [first, first, nextOccurrence]) == "Sprint planning")
        #expect(CalendarOccurrence.title(at: start, among: [first, sameName]) == nil)
    }

    @Test func allDayCancelledDeclinedAndUntitledEventsDoNotCompete() {
        let meeting = event("meeting", "Budget review", from: -10, to: 300)
        var allDay = event("day", "Holiday", from: -7200, to: 7200)
        allDay.allDay = true
        var cancelled = event("cancelled", "Cancelled review", from: -10, to: 300)
        cancelled.cancelled = true
        var declined = event("declined", "Declined review", from: -10, to: 300)
        declined.declined = true
        let blank = event("empty", "   ", from: -10, to: 300)
        let excluded = [allDay, cancelled, declined, blank]
        #expect(CalendarOccurrence.title(at: start, among: excluded) == nil)
        #expect(CalendarOccurrence.title(at: start, among: excluded + [meeting]) == "Budget review")
    }

    @Test func readsTimedAndAllDayEventsFromEventKitWithoutSavingThem() throws {
        let store = EKEventStore()
        let event = EKEvent(eventStore: store)
        event.title = "Weekly planning"
        event.startDate = start
        event.endDate = start.addingTimeInterval(3600)
        let timed = try #require(CalendarOccurrence(event: event))
        #expect(CalendarOccurrence.title(at: start, among: [timed]) == "Weekly planning")
        event.isAllDay = true
        let allDay = try #require(CalendarOccurrence(event: event))
        #expect(CalendarOccurrence.title(at: start, among: [allDay]) == nil)
    }

    @MainActor @Test func calendarNameSurvivesNotesRenamingAndReloading() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = SessionStore(root: root)
        let recording = store.begin()
        store.append(TranscriptLine(id: "line", t: 1, speaker: "them", src: "hello", srcLang: "en", dstLang: "zh"))
        store.setNotes(recording.id, MeetingNotes(title: "Budget update", summary: "Approved the plan"))
        store.end()
        store.linkCalendarTitle("Quarterly Outlook Review", to: recording)
        let linked = try #require(store.session(recording.id))
        #expect(linked.displayTitle == "Quarterly Outlook Review")
        #expect(!RecordList.untitled(linked))
        #expect(FolderExportFormat.name(linked) == linked.displayTitle)
        store.rename(linked.id, to: "My review")
        let reread = try #require(SessionStore(root: root).session(linked.id))
        #expect(reread.displayTitle == "My review")
        #expect(reread.matchesTitle("outlook"))
        #expect(FolderExportFormat.name(reread) == "My review")
        let library = MeetingLibrary(root: root)
        let hits = try #require(try library.list(query: "OUTLOOK", offset: 0, limit: 10)["meetings"] as? [[String: Any]])
        #expect(hits.first?["id"] as? String == reread.id)
        let result = try library.notes(id: reread.id)
        #expect((result["notes"] as? [String: Any])?["summary"] as? String == "Approved the plan")
    }

    @MainActor @Test func lateCalendarLookupCannotAttachToAnotherRecordingOrReviveADiscardedOne() {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = SessionStore(root: root)
        let recording = store.begin()
        var stale = recording
        stale.startedAt = recording.startedAt.addingTimeInterval(-1)
        store.linkCalendarTitle("Old appointment", to: stale)
        #expect(store.session(recording.id)?.calendarTitle == nil)
        store.linkCalendarTitle("Current appointment", to: recording)
        #expect(store.session(recording.id)?.displayTitle == "Current appointment")
        #expect(!FileManager.default.fileExists(atPath: store.folder(recording.id).appendingPathComponent("session.json").path))
        store.end()
        store.linkCalendarTitle("Old appointment", to: recording)
        #expect(!FileManager.default.fileExists(atPath: store.folder(recording.id).path))
    }
}
