"""Read-only local Codex and Claude Code activity feed. Only UI snapshots cross stdout."""
import json
import plan_menu
import os
import re
import time
from datetime import datetime
from pathlib import Path

ROOT = Path(os.getenv("CODEX_HOME") or Path.home() / ".codex") / "sessions"
MARK = re.compile(r"^(\d{1,4})/(\d{1,4})\s*·\s*([^\n]+)")
PRIVATE = re.compile(r"(?is)\x60.*?(?:\x60|$)|\b(?:bearer|password|passwd|secret|auth(?:orization)?|token|api[_ -]?key)\s*[:= ]\s*\S+|(?:sk-|ghp_|github_pat_|xox[baprs]-)\S+|[A-Za-z0-9_-]{36,}|https?://\S+|(?:~?/)[\w.-]+/\S*")
LABELS = {"read": "Reading files", "search": "Searching the project", "list_files": "Exploring files",
          "FileChange": "Editing files", "ImageView": "Reviewing visuals", "WebSearch": "Researching",
          "Plan": "Preparing a plan", "McpToolCall": "Using a tool", "CommandExecution": "Running checks"}


def clean(text):
    return " ".join(PRIVATE.sub("…", text).replace("**", "").split())[:300]


def activity(item):
    if item.get("status") == "failed":
        return "Operation failed"
    if item["type"] == "CommandExecution":
        cmd = " ".join(item.get("command", []))
        for pattern, label in [
            (r"\b(grim|hypruse|screenshot)\b", "Checking the desktop"),
            (r"\b(pytest|test\.py|cargo test|bun test|npm test)\b", "Running tests"),
            (r"\b(systemctl|journalctl)\b", "Checking services"),
            (r"\bhyprctl\b", "Inspecting Hyprland"),
            (r"\bgit (diff|status|log)\b", "Reviewing changes"),
            (r"\b(rg|grep|find)\b", "Searching the project"),
            (r"\b(cat|head|tail|ls)\b", "Reading files"),
        ]:
            if re.search(pattern, cmd):
                return label
    parsed = (item.get("parsed_cmd") or [{}])[0]
    return LABELS.get(parsed.get("type"), LABELS[item["type"]])


class Session:
    agent = "codex"
    model = ""

    def __init__(self):
        self.offset = self.updated = 0
        self.id = self.parent = self.project = ""
        self.hidden = False
        self.turn = None

    def read(self, path):
        with path.open("rb") as stream:
            if self.offset > path.stat().st_size:
                self.__init__()
            stream.seek(self.offset)
            for raw in stream:
                if not raw.endswith(b"\n"):
                    break
                self.offset += len(raw)
                try:
                    row = json.loads(raw)
                    self.row(row)
                except (ValueError, TypeError, KeyError, AttributeError, IndexError, OverflowError):
                    continue

    def row(self, row):
        if row.get("type") == "turn_context":
            self.model = model_name(row["payload"].get("model")) or self.model
            return
        if row.get("type") in ("session_meta", "event_msg", "response_item"):
            self.event(row["type"], row["payload"], datetime.fromisoformat(row["timestamp"]).timestamp())

    def begin(self, turn, now):
        self.turn = turn
        self.start = now
        self.end = 0
        self.state = "active"
        self.note = self.title = self.last = ""
        self.count = self.total = self.ops = 0
        self.milestones = []
        self.recent = []
        self.plan, self.history, self.questions, self.files = [], [], {}, set()
        self.updated = now

    def commentary(self, text):
        match = MARK.match(text)
        if match and 0 <= int(match[1]) <= int(match[2]) and int(match[2]):
            if self.title and int(match[1]) > self.count:
                self.milestones = (self.milestones + [self.title])[-2:]
            self.count, self.total = int(match[1]), int(match[2])
            self.title = clean(re.split(r" — |[.!?] ", match[3])[0])[:80]
            text = text.split(" — ", 1)[-1] if " — " in text else text[match.end(2)+2:].strip()
        self.note = clean(text)
        self.last = ""

    def operation(self, label, now):
        self.last = label
        self.ops += 1
        self.recent = [t for t in self.recent if now - t < 35] + [now]
        if not self.history or self.history[-1] != label:
            self.history = (self.history + [label])[-3:]

    def event(self, kind, p, now):
        if kind == "session_meta":
            self.id = p.get("id", "")
            self.project = clean(Path(p.get("cwd", "")).name)[:30]
            source = p.get("source")
            if isinstance(source, dict) and "subagent" in source:
                self.hidden = True
                sub = source["subagent"].get("thread_spawn", {})
                if sub:
                    self.parent = p.get("parent_thread_id") or sub.get("parent_thread_id")
            return
        typ = p.get("type")
        if kind == "event_msg" and typ in ("task_started", "turn_started"):
            self.begin(p.get("turn_id"), now)
            return
        if not self.turn or self.end or p.get("turn_id", self.turn) != self.turn:
            return
        self.updated = now
        if typ == "agent_message" and p.get("phase") == "commentary":
            typ = "item_completed"
            p = {"item":{"type":"AgentMessage","phase":"commentary","content":[{"text":p["message"]}]}}
        if kind == "response_item":
            if typ == "message" and p.get("role") == "user":
                for part in p.get("content", []):
                    text = part.get("text", "")
                    if text.startswith("<send_user_message_question_reply>"):
                        replies = json.loads(text.split(">", 1)[1].split("</")[0])
                        for reply in replies:
                            self.questions.pop(tuple(json.loads(reply["questionItemId"])[-2:]), None)
            elif typ == "function_call" and p.get("name") == "update_plan":
                steps = json.loads(p["arguments"])["plan"]
                self.plan = [clean(s["step"]) for s in steps]
                self.total = len(steps)
                self.count = sum(s["status"] == "completed" for s in steps)
                self.title = next((clean(s["step"]) for s in steps if s["status"] == "in_progress"), "")
            return
        if typ in ("task_complete", "turn_completed", "turn_aborted", "task_failed"):
            self.end = now
            self.state = "done" if typ in ("task_complete", "turn_completed") else "stopped"
            self.questions.clear()
            if self.state == "done" and p.get("last_agent_message"):
                self.note = clean(p["last_agent_message"].split("\n\n")[0])
        elif typ == "item_completed":
            item = p["item"]
            name = item["type"]
            if name == "Plan":
                steps = re.findall(r"(?m)^\s*[-*] \[[xX ]\]\s+(.+)", item.get("text", ""))
                if steps:
                    self.plan = [clean(step) for step in steps]
            if name == "AgentMessage":
                for i, q in enumerate(item.get("questions") or []):
                    self.questions[(item["id"], i)] = q
                if item.get("phase") == "commentary":
                    text = " ".join(c.get("text", "") for c in item["content"]).strip()
                    self.commentary(text)
            elif name in LABELS:
                self.last = activity(item)
                if name == "FileChange" and item.get("status") != "failed":
                    self.files.update(c["path"] for c in item.get("changes", []))
                self.operation(self.last, now)

    def snapshot(self, now):
        if not self.turn or self.hidden or not self.id or now - self.updated > 7200:
            return
        if self.end and now - self.end > 15:
            return
        state = self.state
        if self.questions:
            state = "ask"
        elif not self.end and now - self.updated > 300:
            return
        title = {"done": "Turn complete", "stopped": "Turn interrupted",
                 "ask": f"Awaiting input · {len(self.questions)}"}.get(state)
        pulse = [0] * 7
        for stamp in self.recent:
            age = (self.end or now) - stamp
            if 0 <= age < 35:
                pulse[6 - int(age // 5)] += 1
        questions = [dict(key=list(key), title=q.get("title", ""), options=q.get("options") or [])
                     for key, q in self.questions.items()]
        return dict(agent=self.agent, model=self.model, turn=self.turn, questions=questions, pulse=pulse, id=self.id, project=self.project, state=state, start=self.start, end=self.end,
                    title=title or self.title or self.last or "Working", note=self.note,
                    count=self.count, total=self.total, ops=self.ops, files=len(self.files),
                    history=self.history, milestones=self.milestones, plan=self.plan, agents=0)


def snapshots(sessions, now):
    cards = {s.id: card for s in sessions if (card := s.snapshot(now))}
    for s in sessions:
        if s.parent in cards and s.turn and not s.end and now - s.updated < 300:
            cards[s.parent]["agents"] += 1
            cards[s.parent]["ops"] += s.ops
    return sorted(cards.values(), key=lambda c: (bool(c["end"]), -c["start"]))


def model_name(model):
    """claude-opus-5-6 -> Opus 5.6, gpt-6.2-sol -> GPT 6.2 Sol. Empty when there is no real model."""
    if not isinstance(model, str) or model.startswith("<"):
        return ""
    name = re.sub(r"^claude-|\[.*\]$", "", model)
    name = re.sub(r"-\d{8}$", "", name)
    name = re.sub(r"(?<=\d)-(?=\d)", ".", name).replace("-", " ")
    return clean(" ".join("GPT" if w == "gpt" else w[:1].upper() + w[1:] for w in name.split()))[:24]


def codex_log(name):
    return name.startswith("rollout-") and name.endswith(".jsonl")


def changes(*roots, wanted=codex_log):
    """Yield paths on writes, with timed wakeups for UI expiry and a rescan on gaps."""
    import ctypes
    import select
    import struct

    libc = ctypes.CDLL(None)
    header = struct.Struct("iIII")
    # Linux inotify.h: modify, moved_from, moved_to, create, delete, delete_self, move_self.
    mask = 0x002 | 0x040 | 0x080 | 0x100 | 0x200 | 0x400 | 0x800
    while True:
        fd = libc.inotify_init1(os.O_CLOEXEC)
        dirs = {}
        try:
            paths = set()
            for directory, _, names in (entry for root in roots for entry in os.walk(root)):
                wd = libc.inotify_add_watch(fd, os.fsencode(directory), mask)
                if wd < 0:
                    dirs.clear()
                    break
                dirs[wd] = Path(directory)
                paths.update(dirs[wd]/name for name in names
                             if wanted(name))
            if not dirs:
                yield {path for root in roots for path in root.rglob("*.jsonl") if wanted(path.name)}
                time.sleep(1)
                continue
            rescan = time.monotonic() + 60
            while True:
                active = yield paths
                paths = set()
                timeout = min(0.7 if active else 60, max(0, rescan - time.monotonic()))
                ready, _, _ = select.select([fd], [], [], timeout)
                if time.monotonic() >= rescan:
                    break
                if not ready:
                    continue
                time.sleep(0.06)  # Coalesce bursts of events from one tool operation.
                data = os.read(fd, 65536)
                pos = 0
                while pos < len(data):
                    wd, flags, _, size = header.unpack_from(data, pos)
                    pos += header.size
                    if wd not in dirs or not size or flags & 0x40000000:
                        break  # Overflow, invalidated watch or a new day directory.
                    name = os.fsdecode(data[pos:pos+size].rstrip(b"\0"))
                    pos += size
                    if wanted(name):
                        paths.add(dirs[wd]/name)
                else:
                    continue
                break
        finally:
            if fd >= 0:
                os.close(fd)


def main():
    import claude_control
    import claude_feed

    sessions, previous = {}, None
    plans, next_check = [], 0
    feed = changes(ROOT, claude_feed.ROOT, wanted=lambda name: name.endswith(".jsonl"))
    paths = next(feed)
    while True:
        now = time.time()
        for path in paths:
            claude = path.is_relative_to(claude_feed.ROOT)
            if not claude and not codex_log(path.name):
                continue
            try:
                info = path.stat()
                if now - info.st_mtime > 7200 or path.is_symlink():
                    sessions.pop(path, None)
                elif path not in sessions or sessions[path].offset != info.st_size:
                    sessions.setdefault(path, claude_feed.ClaudeSession() if claude else Session()).read(path)
            except OSError:
                sessions.pop(path, None)
        if time.monotonic() >= next_check:
            plans = list(plan_menu.cards())
            next_check = time.monotonic() + 1.5
        cards = plans + snapshots(sessions.values(), now)
        claude_control.overlay(cards, sessions.values())
        if cards != previous:
            print(json.dumps(cards), flush=True)
            previous = cards
        paths = feed.send(bool(cards))


if __name__ == "__main__":
    main()
