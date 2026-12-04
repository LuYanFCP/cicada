import EventKit
import Foundation

struct CalendarOccurrence: Hashable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    var allDay = false
    var cancelled = false
    var declined = false

    static func title(at date: Date, among events: [Self]) -> String? {
        let matches = Set(events.filter {
            !$0.allDay && !$0.cancelled && !$0.declined && $0.start <= date && date < $0.end &&
                !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        })
        guard matches.count == 1 else { return nil }
        return matches.first?.title.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension CalendarOccurrence {
    init?(event: EKEvent) {
        guard let title = event.title, let start = event.startDate, let end = event.endDate else { return nil }
        self.init(id: event.calendarItemExternalIdentifier ?? event.calendarItemIdentifier, title: title,
                  start: start, end: end, allDay: event.isAllDay, cancelled: event.status == .canceled,
                  declined: event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } == true)
    }
}

actor MeetingCalendar {
    private lazy var store = EKEventStore()

    nonisolated static var access: EKAuthorizationStatus { EKEventStore.authorizationStatus(for: .event) }

    func requestAccess() async {
        _ = try? await store.requestFullAccessToEvents()
    }

    func title(at date: Date) -> String? {
        guard Self.access == .fullAccess else { return nil }
        let predicate = store.predicateForEvents(withStart: date, end: date.addingTimeInterval(1), calendars: nil)
        let events = store.events(matching: predicate).compactMap(CalendarOccurrence.init(event:))
        return CalendarOccurrence.title(at: date, among: events)
    }
}
