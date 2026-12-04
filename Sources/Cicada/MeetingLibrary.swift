import Darwin
import Foundation

struct MeetingLibrary {
    let root: URL

    private func read(_ id: String) -> Session? {
        guard !id.isEmpty, !id.hasPrefix("."), !id.contains("/"), !id.contains("\\"), !id.utf8.contains(0) else { return nil }
        let directoryFlags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC
        let library = open(root.path, directoryFlags)
        guard library >= 0 else { return nil }
        defer { close(library) }
        let directory = openat(library, id, directoryFlags)
        guard directory >= 0 else { return nil }
        defer { close(directory) }
        let fd = openat(directory, "session.json", O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              let data = try? file.readToEnd() else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard var session = try? decoder.decode(Session.self, from: data), session.id == id else { return nil }
        session.sourceFile = session.sourceFile.map { ($0 as NSString).lastPathComponent }
        return session
    }

    private func encodedNotes(_ notes: MeetingNotes) throws -> Any {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try JSONSerialization.jsonObject(with: encoder.encode(notes))
    }

    private func containsText(_ value: Any, matching: (String) -> Bool) -> Bool {
        if let text = value as? String { return matching(text) }
        if let fields = value as? [String: Any] { return fields.values.contains { containsText($0, matching: matching) } }
        if let list = value as? [Any] { return list.contains { containsText($0, matching: matching) } }
        return false
    }

    func list(query: String, offset: Int, limit: Int) throws -> [String: Any] {
        let ids: [String]
        do {
            ids = try FileManager.default.contentsOfDirectory(atPath: root.path)
        } catch CocoaError.fileReadNoSuchFile {
            return ["meetings": []]
        }
        let dates = ISO8601DateFormatter()
        let entries = ids.compactMap { id -> (Date, String, [String: Any])? in
            guard let s = read(id) else { return nil }
            let title = s.displayTitle
            if !query.isEmpty {
                let matches = { (text: String) in text.localizedCaseInsensitiveContains(query) }
                let inNotes = s.notes.flatMap { try? encodedNotes($0) }.map { containsText($0, matching: matches) } ?? false
                guard s.matchesTitle(query) || matches(s.title) || inNotes ||
                        s.lines.contains(where: { matches($0.shown) || matches($0.dst ?? "") }) else { return nil }
            }
            return (s.startedAt, id, ["id": id, "title": title, "startedAt": dates.string(from: s.startedAt),
                                      "hasNotes": s.notes != nil, "lineCount": s.lines.count])
        }.sorted { lhs, rhs in lhs.0 == rhs.0 ? lhs.1 < rhs.1 : lhs.0 > rhs.0 }
        let range = page(entries.count, offset, limit)
        var result: [String: Any] = ["meetings": entries[range].map { $0.2 }]
        if range.upperBound < entries.count { result["nextOffset"] = range.upperBound }
        return result
    }

    func notes(id: String) throws -> [String: Any] {
        guard let s = read(id) else { throw MeetingMCP.ToolError("Meeting not found. Use list_meetings to find its id.") }
        var result: [String: Any] = ["id": id, "title": s.displayTitle, "notes": NSNull()]
        if let notes = s.notes {
            result["notes"] = try encodedNotes(notes)
        }
        return result
    }

    func transcript(id: String, offset: Int, limit: Int) throws -> [String: Any] {
        guard let s = read(id) else { throw MeetingMCP.ToolError("Meeting not found. Use list_meetings to find its id.") }
        let range = page(s.lines.count, offset, limit)
        let numbers = SpeakerLabels.numbers(s), names = SpeakerLabels.names(s)
        let lines: [[String: Any]] = s.lines[range].map { line in
            var row: [String: Any] = ["id": line.id, "t": line.t, "speaker": line.speaker, "src": line.shown,
                                      "srcLang": line.srcLang, "dstLang": line.dstLang]
            row["dst"] = line.dst
            row["speakerName"] = TranscriptExport.speakerName(line, numbers, names)
            return row
        }
        var result: [String: Any] = ["id": id, "title": s.displayTitle, "lines": lines]
        if range.upperBound < s.lines.count { result["nextOffset"] = range.upperBound }
        return result
    }

    private func page(_ count: Int, _ offset: Int, _ limit: Int) -> Range<Int> {
        let start = min(count, offset)
        return start..<(start + min(count - start, limit))
    }
}
