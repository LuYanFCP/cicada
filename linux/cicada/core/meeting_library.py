from __future__ import annotations

from contextlib import contextmanager
import errno
import json
import os
import stat

from . import jsonfmt, speakers
from .models import Session, iso_read, iso_write
from .session_store import display_title


class MeetingError(ValueError):
    pass


@contextmanager
def _directory(name, parent=None):
    fd = os.open(name, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=parent)
    try:
        yield fd
    finally:
        os.close(fd)


def _read(root, sid):
    if not sid or sid.startswith(".") or "/" in sid or "\\" in sid or "\0" in sid:
        return None
    try:
        with _directory(sid, root) as folder:
            def open_record(name, flags):
                return os.open(name, flags | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=folder)

            with open("session.json", encoding="utf-8", opener=open_record) as stream:
                if not stat.S_ISREG(os.fstat(stream.fileno()).st_mode):
                    return None
                record = json.load(stream)
        if not isinstance(record, dict) or record.get("id") != sid:
            return None
        if not isinstance(record.get("title"), str) or not isinstance(record.get("lines"), list):
            return None
        if not isinstance(record.get("startedAt"), str) or iso_read(record["startedAt"]) is None:
            return None
        session = Session.from_json(record)
        if session.sourceFile:
            session.sourceFile = os.path.basename(session.sourceFile)
        return session
    except (OSError, ValueError, OverflowError, RecursionError):
        return None


def _notes_contain(value, query):
    if isinstance(value, str):
        return query in value.casefold()
    if isinstance(value, dict):
        value = value.values()
    elif not isinstance(value, list):
        return False
    return any(_notes_contain(child, query) for child in value)


def _matches(s, title, query):
    return (query in title.casefold() or query in s.title.casefold() or query in (s.calendarTitle or "").casefold()
            or (s.notes is not None and _notes_contain(s.notes.to_json(), query))
            or any(query in line.shown.casefold() or query in (line.dst or "").casefold() for line in s.lines))


def _page(items, key, offset, limit):
    end = offset + limit
    result = {key: items[offset:end]}
    if end < len(items):
        result["nextOffset"] = end
    return result


class MeetingLibrary:
    def __init__(self, root):
        self.root = root

    def list_meetings(self, offset, limit, query=""):
        entries = []
        query = query.strip().casefold()
        try:
            with _directory(self.root) as root:
                for sid in os.listdir(root):
                    s = _read(root, sid)
                    if s is None:
                        continue
                    title = display_title(s)
                    if query and not _matches(s, title, query):
                        continue
                    entries.append((s.startedAt.timestamp(), {"id": sid, "title": title, "startedAt": iso_write(s.startedAt),
                                    "hasNotes": s.notes is not None, "lineCount": len(s.lines)}))
        except OSError as e:
            if e.errno not in (errno.ENOENT, errno.ENOTDIR, errno.ELOOP):
                raise
        entries.sort(key=lambda entry: (-entry[0], entry[1]["id"]))
        return _page([row for _, row in entries], "meetings", offset, limit)

    def _get(self, sid):
        try:
            with _directory(self.root) as root:
                s = _read(root, sid)
        except OSError:
            s = None
        if s is None:
            raise MeetingError("Meeting not found. Use list_meetings to find its id.")
        return s

    def get_meeting_notes(self, meeting_id):
        s = self._get(meeting_id)
        notes = json.loads(jsonfmt.write(s.notes.to_json(), pretty=False)) if s.notes is not None else None
        return {"id": s.id, "title": display_title(s), "notes": notes}

    def get_meeting_transcript(self, meeting_id, offset, limit):
        s = self._get(meeting_id)
        page = _page(s.lines, "lines", offset, limit)
        nums, names = speakers.numbers(s.lines), speakers.names(s)
        rows = []
        for line in page["lines"]:
            row = {"id": line.id, "t": line.t, "speaker": line.speaker, "src": line.shown, "srcLang": line.srcLang,
                   "dstLang": line.dstLang, "speakerName": speakers.speaker_name(line, nums, names)}
            if line.dst is not None:
                row["dst"] = line.dst
            rows.append(row)
        return {**page, "id": s.id, "title": display_title(s), "lines": rows}
