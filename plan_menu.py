"""Bridge the English Codex CLI plan picker on the default tmux server."""
import hashlib
import os
from pathlib import Path
import re
import subprocess
import time

TITLE = "Implement this plan?"
OPTIONS = ["Yes, implement this plan", "Yes, clear context and implement", "No, stay in Plan mode"]
FORMAT = "#{pane_id} #{pane_pid} #{pane_current_command} #{pane_in_mode} #{synchronize-panes} #{pane_title}"


def tmux(*args):
    return subprocess.check_output(["/usr/bin/tmux", "-L", "default", *args],
                                   stderr=subprocess.DEVNULL, text=True, timeout=0.6)


def parse(screen):
    before, title, menu = screen.rpartition(TITLE)
    lines = [line.strip() for line in menu.splitlines() if line.strip()]
    if not title or not lines or lines[-1] != "enter select · esc back":
        return
    rows = [line for line in lines if re.match(r"^(?:› )?\d+\. ", line)]
    if len(rows) != 3 or sum(row.startswith("› ") for row in rows) != 1:
        return
    for i, (row, label) in enumerate(zip(rows, OPTIONS), 1):
        if not row.removeprefix("› ").startswith(f"{i}. {label}  "):
            return
    return next(i for i, row in enumerate(rows) if row.startswith("› ")), before


def menus():
    if not Path(f"/tmp/tmux-{os.getuid()}/default").is_socket():
        return
    try:
        panes = tmux("list-panes", "-a", "-f", "#{C:Implement this plan?}", "-F", FORMAT)
    except (OSError, subprocess.SubprocessError):
        return
    for line in panes.splitlines():
        fields = line.split(" ", 5)
        if len(fields) != 6 or fields[2:5] != ["codex", "0", "0"]:
            continue
        pane, pid, *_, title = fields
        if not re.fullmatch(r"%\d+", pane) or not pid.isdecimal():
            continue
        try:
            stat = Path(f"/proc/{pid}/stat").read_text().rsplit(")", 1)[1].split()
            foreground = Path("/proc") / stat[5]
            if (foreground / "comm").read_text().strip() != "codex":
                continue
            result = parse(tmux("capture-pane", "-p", "-t", pane))
        except (OSError, subprocess.SubprocessError, IndexError):
            continue
        if result:
            selected, before = result
            # Keep terminal contents out of the overlay and bind the choice to this prompt.
            token = hashlib.sha256(f"{pane}:{pid}:{foreground}:{title}:{before}".encode()).hexdigest()
            yield pane, token, selected


def cards():
    for pane, token, selected in menus():
        yield dict(agent="codex", id="plan:"+pane, turn=token, project="tmux "+pane, state="ask",
                   start=0, end=0, title=TITLE, planMenu=True,
                   note="Review the plan in tmux pane "+pane+" before choosing. Clearing context starts a fresh thread.",
                   questions=[dict(key=[pane, selected], title="Choose how to continue", options=OPTIONS)])


def answer(request):
    pane, original = request["key"]
    if request["thread"] != "plan:"+pane or request["text"] not in OPTIONS:
        return False
    target = OPTIONS.index(request["text"])
    def current():
        return next((i for p, token, i in menus() if p == pane and token == request["turn"]), None)

    if current() != original:
        return False
    if target != original:
        tmux("send-keys", "-t", pane, *(["Down" if target > original else "Up"] * abs(target-original)))
        for _ in range(10):
            time.sleep(0.04)
            if current() == target:
                break
        else:
            return False
    if current() != target:
        return False
    tmux("send-keys", "-t", pane, "Enter")
    return True
