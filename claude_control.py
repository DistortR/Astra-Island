"""Read and answer Claude Code prompts in the tmux pane that owns the chat.

Every action checks the process, pane, turn and visible screen first. Anything
unfamiliar is refused, and nothing is retried.
"""
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import time

import claude_feed

RULE = re.compile(r"^─{20,}")
ROW = re.compile(r"^\s*(❯)?\s*(\d+)\. (.+?)\s*$")
PLAN_TITLE = "Would you like to proceed?"
PLAN_OTHER = "Tell Claude what to change"
QUESTION_OTHER = "Type something else"


class Refused(Exception):
    pass


def process(pid):
    """Fields of /proc/PID/stat from the state onward."""
    return Path(f"/proc/{int(pid)}/stat").read_text().rsplit(")", 1)[1].split()


class Pane:
    def __init__(self, record):
        self.record = record
        self.pid = int(record["pid"])
        environment = Path(f"/proc/{self.pid}/environ").read_bytes().split(b"\0")
        value = next((v[5:] for v in environment if v.startswith(b"TMUX=")), b"")
        self.socket = os.fsdecode(value).split(",")[0]
        self.id = record.get("tmux", "").rpartition(".")[2]

    def tmux(self, *args, **kwargs):
        return subprocess.check_output(["/usr/bin/tmux", "-S", self.socket, *args],
                                       stderr=subprocess.DEVNULL, text=True, timeout=1, **kwargs)

    def ready(self):
        """Is this chat the foreground program of an ordinary pane?"""
        if not self.socket or not re.fullmatch(r"%\d+", self.id):
            return False
        try:
            tty, mode, synced = self.tmux("display-message", "-p", "-t", self.id,
                                          "#{pane_tty} #{pane_in_mode} #{synchronize-panes}").split()
            stat = process(self.pid)
            return (mode == synced == "0" and stat[19] == str(self.record["procStart"])
                    and os.stat(tty).st_rdev == int(stat[4]) and stat[2] == stat[5])
        except (OSError, subprocess.SubprocessError, ValueError, IndexError, KeyError):
            return False

    def screen(self):
        return self.tmux("capture-pane", "-p", "-t", self.id)

    def typed(self):
        return without_hints(self.tmux("capture-pane", "-e", "-p", "-t", self.id))

    def keys(self, *keys):
        self.tmux("send-keys", "-t", self.id, *keys)

    def paste(self, text):
        name = f"astra-{os.getpid()}"
        self.tmux("load-buffer", "-b", name, "-", input=text)
        self.tmux("paste-buffer", "-p", "-r", "-d", "-b", name, "-t", self.id)


def records():
    """Running interactive chats, by session ID."""
    found = {}
    for path in (claude_feed.HOME / "sessions").glob("*.json"):
        try:
            record = json.loads(path.read_text())
            if record.get("sessionId") and process(record["pid"])[19] == str(record["procStart"]):
                found[record["sessionId"]] = record
        except (OSError, ValueError, KeyError, IndexError, TypeError):
            continue
    return found


def without_hints(screen):
    """Plain text of a styled capture, with dim suggestions blanked out."""
    plain, dim = [], False
    for i, part in enumerate(re.split(r"\x1b\[([\d;:]*)m", screen)):
        if i % 2 == 0:
            plain.append(re.sub(r"[^\n]", " ", part) if dim else part)
            continue
        codes = re.sub(r"\b[34]8[;:](?:5[;:]\d+|2(?:[;:]\d+){3})", "", part)
        for code in re.split(r"[;:]", codes) if codes or not part else []:
            if code == "2":
                dim = True
            elif code in ("", "0", "22"):
                dim = part.startswith(("38", "48")) and code == "" and dim
    return "".join(plain)


def draft(screen):
    """Text in the message box, or None when the box is not on screen."""
    lines = screen.splitlines()
    rules = [i for i, line in enumerate(lines) if RULE.match(line)]
    if len(rules) < 2 or not lines[rules[-2]+1:rules[-1]]:
        return None
    # The box can share its rows with decorations on the right, so crop to the rule.
    width = len(RULE.match(lines[rules[-1]])[0])
    box = [line[:width] for line in lines[rules[-2]+1:rules[-1]]]
    if not box[0].startswith("❯"):
        return None
    text = "\n".join([box[0][1:], *box[1:]]).replace("\xa0", " ").strip()
    if text == "Press up to edit queued messages" or re.fullmatch(r'Try "[^"\n]+"', text):
        return ""
    return text


def menu(screen):
    """The numbered menu at the bottom: kind, title, options, selected row and raw text."""
    lines = screen.rstrip().splitlines()
    if not lines or "esc to cancel" not in lines[-1]:
        return None
    rules = [i for i, line in enumerate(lines) if RULE.match(line.strip())]
    if not rules:
        return None
    body = lines[rules[-1]+1:-1]
    rows = [(i, ROW.match(line)) for i, line in enumerate(body)]
    rows = [(i, m) for i, m in rows if m]
    if not rows or [int(m[2]) for _, m in rows] != list(range(1, len(rows)+1)):
        return None
    selected = [n for n, (_, m) in enumerate(rows) if m[1]]
    if len(selected) != 1:
        return None
    options = [m[3] for _, m in rows]
    head = [line.strip() for line in body[:rows[0][0]] if line.strip()]
    if head == [PLAN_TITLE]:
        kind, title = "plan", PLAN_TITLE
    elif head and re.match(r"Ask\b", head[0]):
        kind, title = "question", " ".join(head[1:])
        if options == ["Submit answers", "Cancel"]:
            kind = "review"
    else:
        return None
    return dict(kind=kind, title=title, options=options, selected=selected[0],
                token=hashlib.sha256("\n".join(lines[:rules[-1]+1] + head).encode()).hexdigest())


def same(shown, asked):
    # The terminal wraps long questions, which only changes the spacing.
    return re.sub(r"\s+", "", shown) == re.sub(r"\s+", "", asked)


def shown_question(view, questions):
    """The pending question on screen, as (key, question), if its options match too."""
    for key, q in questions.items():
        if (view["kind"] == "question" and not q.get("multi") and same(view["title"], q["title"])
                and view["options"][:-1] == q["options"]):
            return key, q
    return None


def overlay(cards, sessions):
    """Add what only the terminal knows: permission prompts, plan choices and the visible question."""
    live = records()
    pending = {s.id: s.questions for s in sessions
               if s.agent == "claude" and s.turn and not s.hidden}
    for card in cards:
        if card["agent"] != "claude" or card["end"]:
            continue
        record = live.get(card["id"])
        card["control"] = False
        if not record:
            continue
        try:
            pane = Pane(record)
            card["control"] = pane.ready()
        except OSError:
            continue
        if record.get("status") != "waiting":
            continue
        try:
            view = menu(pane.screen()) if card["control"] else None
        except (OSError, subprocess.SubprocessError):
            view = None
        questions = pending.get(card["id"]) or {}
        if view and view["kind"] == "plan" and view["options"][-1:] == [PLAN_OTHER]:
            card.update(state="ask", title="Plan ready", planMenu=True,
                        note="Review the plan in tmux pane " + pane.id + " before choosing.",
                        questions=[dict(key=[view["token"], view["selected"]], title="Choose how to continue",
                                        options=view["options"][:-1], other="Or tell Claude what to change…")])
        elif questions:
            found = shown_question(view, questions) if view else None
            card["note"] = "Pick a choice or type your own answer." if found else "Answer this one in the terminal."
            card["questions"] = ([dict(key=list(found[0]), title=found[1]["title"], options=found[1]["options"])]
                                 if found else [])
            card["title"] = f"Awaiting input · {len(questions)}"
        else:
            permission = record.get("waitingFor") == "permission prompt"
            card.update(state="ask", questions=[],
                        title="Permission needed" if permission else "Awaiting input",
                        note="Claude is waiting for your approval in the terminal." if permission
                        else "Claude is waiting for you in the terminal.")


def wait(check, seconds=2.0):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        if check():
            return True
        time.sleep(0.05)
    return False


def session(thread):
    path = next((p for p in claude_feed.ROOT.glob(f"*/{thread}.jsonl") if not p.is_symlink()), None)
    result = claude_feed.ClaudeSession()
    if path:
        result.read(path)
    return result


def choose(pane, view, target, text=None):
    """Move to a row, confirm the cursor got there, then type and press Enter."""
    def current():
        now = menu(pane.screen())
        return now if now and now["kind"] == view["kind"] and now["title"] == view["title"] else None

    steps = target - view["selected"]
    if steps:
        pane.keys(*(["Down" if steps > 0 else "Up"] * abs(steps)))
    if not wait(lambda: (now := current()) and now["selected"] == target, 1):
        raise Refused("Menu changed. Check the terminal.")
    if text is not None:
        pane.paste(text)
        if not wait(lambda: (now := current()) is None or now["options"][target] != view["options"][target], 1):
            raise Refused("Text not confirmed. Check the terminal.")
    pane.keys("Enter")


def send(request):
    if not re.fullmatch(r"[0-9a-f-]{36}", request["thread"]):
        raise Refused("Unknown chat. Nothing sent.")
    record = records().get(request["thread"])
    if not record:
        raise Refused("This chat is not running. Open Claude.")
    pane = Pane(record)
    if not pane.ready():
        raise Refused("Controls need Claude open in tmux.")
    chat = session(request["thread"])
    if chat.turn != request["turn"] or chat.end:
        raise Refused("Turn changed. Nothing sent.")
    action, text = request["action"], request.get("text", "").strip()
    screen = pane.screen()
    view, box = menu(screen), draft(pane.typed())

    if action == "stop":
        prompt = "esc to cancel" in (screen.rstrip().splitlines() or [""])[-1]
        if box is None and not (prompt and record.get("status") == "waiting"):
            raise Refused("Unfamiliar screen. Use the terminal.")
        if box:
            raise Refused("There is a draft in the terminal. Stop it there.")
        pane.keys("Escape")
        if not wait(lambda: session(request["thread"]).end, 3):
            raise Refused("Stop not confirmed. Check the terminal.")
        return "Turn stopped"

    if not text or len(text) > 8000:
        raise Refused("Enter a message of up to 8,000 characters.")
    if action == "message":
        if view or record.get("status") != "busy" or box is None:
            raise Refused("Claude is waiting in the terminal. Nothing sent.")
        if box:
            raise Refused("There is a draft in the terminal. Nothing sent.")
        if text[0] in "/!#":
            raise Refused("Run commands in the terminal.")
        pane.paste(text)
        if not wait(lambda: draft(pane.typed()), 1):
            raise Refused("Text not confirmed. Check the terminal.")
        pane.keys("Enter")
        if not wait(lambda: draft(pane.typed()) == ""):
            raise Refused("Delivery not confirmed. Check the terminal.")
        return "Message sent"

    if not view:
        raise Refused("Menu changed. Check the terminal.")
    key = request["key"]
    if action == "plan":
        options = view["options"]
        if view["kind"] != "plan" or options[-1] != PLAN_OTHER or key != [view["token"], view["selected"]]:
            raise Refused("Plan menu changed. Check the terminal.")
        if text in options[:-1]:
            choose(pane, view, options.index(text))
        else:
            choose(pane, view, len(options)-1, " ".join(text.split()))
        sent = "Plan choice sent"
    elif action == "answer":
        found = shown_question(view, chat.questions)
        if not found or list(found[0]) != key or view["options"][-1] != QUESTION_OTHER:
            raise Refused("Question no longer on screen. Nothing sent.")
        options = found[1]["options"]
        if text in options:
            choose(pane, view, options.index(text))
        else:
            choose(pane, view, len(options), " ".join(text.split()))
        sent = "Answer sent"
    else:
        raise Refused("Unknown action. Nothing sent.")
    if not wait(lambda: (now := menu(pane.screen())) is None or now["title"] != view["title"]):
        raise Refused("Delivery not confirmed. Check the terminal.")
    # With several questions, Claude shows a review page after the last answer.
    now = menu(pane.screen())
    if action == "answer" and now and now["kind"] == "review" and now["selected"] == 0:
        pane.keys("Enter")
    return sent
