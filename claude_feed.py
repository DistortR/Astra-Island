"""Turn Claude Code transcripts into the same activity cards as Codex sessions."""
import os
import re
from datetime import datetime
from pathlib import Path

from watch import Session, activity, clean, model_name

HOME = Path(os.getenv("CLAUDE_CONFIG_DIR") or Path.home() / ".claude")
ROOT = HOME / "projects"
INTERRUPTED = "[Request interrupted by user"
# Local commands and their output are recorded as user rows without starting a turn.
LOCAL = ("<command-", "<local-command-", "<bash-")
EDITS = {"Edit", "MultiEdit", "Write", "NotebookEdit"}
LABELS = {"Read": "Reading files", "Grep": "Searching the project", "Glob": "Exploring files",
          "WebSearch": "Researching", "WebFetch": "Researching", "Agent": "Working with an agent",
          "Task": "Working with an agent", "Skill": "Using a skill"}
REJECTED = "The user doesn't want to proceed with this tool use."
PLANNING = {"AskUserQuestion", "ExitPlanMode", "TodoWrite", "TaskCreate", "TaskUpdate", "TaskList", "TaskGet", "ToolSearch"}


def label(name, data):
    if name in EDITS:
        return "Editing files"
    if name == "Bash":
        return activity({"type": "CommandExecution", "command": [str(data.get("command", ""))]})
    return LABELS.get(name, "Using a tool")


class ClaudeSession(Session):
    agent = "claude"

    def __init__(self):
        super().__init__()
        self.prompt = None
        self.calls, self.tasks = {}, {}

    def begin(self, turn, now):
        super().begin(turn, now)
        self.calls, self.tasks = {}, {}

    def finish(self, state, now):
        self.end, self.state = now, state
        self.questions.clear()
        self.calls.clear()

    def row(self, row):
        kind = row.get("type")
        if kind not in ("user", "assistant", "system"):
            return
        now = datetime.fromisoformat(row["timestamp"]).timestamp()
        self.id = row.get("sessionId") or self.id
        if row.get("isSidechain"):
            self.hidden, self.parent, self.id = True, self.id, row.get("agentId") or "agent"
        if not self.project:
            self.project = clean(Path(row.get("cwd") or "").name)[:30]
        if kind == "system":
            if row.get("subtype") == "turn_duration" and self.turn and not self.end:
                self.finish("done", now)
            return
        content = row["message"]["content"]
        blocks = [{"type": "text", "text": content}] if isinstance(content, str) else content
        if kind == "user":
            self.user(row, blocks, now)
        else:
            self.assistant(row, blocks, now)

    def user(self, row, blocks, now):
        self.prompt = row.get("promptId") or self.prompt
        results = [b for b in blocks if b.get("type") == "tool_result"]
        text = next((b["text"] for b in blocks if b.get("type") == "text"), "").lstrip()
        if results:
            if self.turn and not self.end:
                self.updated = now
                for block in results:
                    self.result(block, row.get("toolUseResult"), now)
        elif text.startswith(INTERRUPTED):
            if self.turn and not self.end:
                self.updated = now
                self.finish("stopped", now)
        elif not (row.get("isMeta") or row.get("isCompactSummary") or text.startswith(LOCAL)):
            self.begin(self.prompt or row["uuid"], now)

    def result(self, block, detail, now):
        call = block.get("tool_use_id")
        for key in [key for key in self.questions if key[0] == call]:
            del self.questions[key]
        name, data = self.calls.pop(call, (None, {}))
        if not name:
            return
        failed = bool(block.get("is_error"))
        if name == "TaskCreate" and not failed and isinstance(detail, dict):
            task = detail.get("task") or {}
            if task.get("id"):
                self.tasks[str(task["id"])] = [clean(task.get("subject") or data.get("subject", "")), "pending"]
                self.steps(self.tasks.values())
        elif name == "TaskUpdate" and not failed and str(data.get("taskId")) in self.tasks:
            key = str(data["taskId"])
            if data.get("status") == "deleted":
                del self.tasks[key]
            else:
                task = self.tasks[key]
                task[:] = clean(data.get("subject") or task[0]), data.get("status") or task[1]
            self.steps(self.tasks.values())
        if name in PLANNING or failed and REJECTED in str(block.get("content")):
            return
        if name in EDITS and not failed:
            self.files.add(data.get("file_path") or data.get("notebook_path"))
        self.operation("Operation failed" if failed else label(name, data), now)

    def steps(self, steps):
        # The island lists completed steps first, so keep that order for tasks finished out of turn.
        steps = sorted(steps, key=lambda s: ("completed", "in_progress", "pending").index(s[1]))
        self.plan = [text for text, _ in steps]
        self.total = len(steps)
        self.count = sum(state == "completed" for _, state in steps)
        self.title = next((text for text, state in steps if state == "in_progress"), "")

    def assistant(self, row, blocks, now):
        final = row["message"].get("stop_reason") in ("end_turn", "stop_sequence", "max_tokens", "refusal")
        failed = bool(row.get("isApiErrorMessage"))
        prompt = self.prompt or row["uuid"]
        if not self.turn or (self.end and prompt != self.turn):
            self.begin(prompt, now)
        elif self.end:
            if self.state == "stopped":
                return
            if not final:  # A hook or background result resumed the same prompt.
                self.end, self.state = 0, "active"
        self.updated = now
        self.model = model_name(row["message"].get("model")) or self.model
        for block in blocks:
            if block.get("type") == "text" and block["text"].strip():
                text = block["text"].strip()
                self.commentary(re.split(r"\n\s*\n", text)[0] if final else text)
                if final or failed:
                    self.finish("stopped" if failed else "done", now)
            elif block.get("type") == "tool_use":
                self.call(block, now)

    def call(self, block, now):
        name, data = block["name"], block.get("input") or {}
        self.calls[block["id"]] = name, data
        if name == "AskUserQuestion":
            for i, q in enumerate(data.get("questions") or []):
                self.questions[(block["id"], i)] = dict(
                    title=q.get("question", ""), multi=bool(q.get("multiSelect")),
                    options=[o["label"] for o in q.get("options") or []])
        elif name == "TodoWrite":
            self.steps([(clean(t["content"]), t["status"]) for t in data["todos"]])
        elif name not in PLANNING:
            self.last = label(name, data)
