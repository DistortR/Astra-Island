"""Check Claude transcripts, terminal menus and actions without a real chat."""
import json
from unittest.mock import patch

import claude_control as control
from claude_feed import ClaudeSession

clock = 0


def row(session, kind, content=None, prompt="one", **extra):
    global clock
    clock += 1
    message = dict(content=content, stop_reason=extra.pop("stop", "tool_use"))
    session.row(dict(type=kind, sessionId="chat", promptId=prompt, uuid="u", cwd="/home/test/project",
                     timestamp=f"2026-01-01T00:{clock//60:02}:{clock%60:02}+00:00", message=message, **extra))


def use(id, name, **data):
    return [dict(type="tool_use", id=id, name=name, input=data)]


def result(id, **extra):
    return [dict(type="tool_result", tool_use_id=id, content="private output", **extra)]


s = ClaudeSession()
def card():
    return s.snapshot(s.updated + 1)

row(s, "user", "<command-name>/model</command-name>")
assert not s.turn
row(s, "user", "Please test. secret=abc")
row(s, "assistant", [dict(type="text", text="1/3 · Testing — Running checks. token=abcdef")])
assert card()["agent"] == "claude" and card()["title"] == "Testing" and card()["count"] == 1
row(s, "assistant", use("a", "Bash", command="pytest hidden"))
assert s.last == "Running tests" and card()["ops"] == 0
row(s, "user", result("a"))
row(s, "assistant", use("b", "Edit", file_path="/x/y.py"))
row(s, "user", result("b"))
row(s, "assistant", use("c", "Write", file_path="/x/z.py"))
row(s, "user", result("c", is_error=True))
assert card()["ops"] == 3 and card()["files"] == 1
assert card()["history"] == ["Running tests", "Editing files", "Operation failed"]
assert not any(x in str(card()) for x in ("abcdef", "private", "hidden", "/x/"))

row(s, "assistant", use("t", "TodoWrite", todos=[
    dict(content="Read", status="completed"), dict(content="Fix", status="in_progress"), dict(content="Ship", status="pending")]))
assert card()["plan"] == ["Read", "Fix", "Ship"] and (card()["count"], card()["total"]) == (1, 3)

ask = dict(questions=[dict(question="Which color?", multiSelect=False, options=[dict(label="Mint"), dict(label="Blue")]),
                      dict(question="Which sizes?", multiSelect=True, options=[dict(label="S"), dict(label="L")])])
row(s, "assistant", use("q", "AskUserQuestion", **ask))
assert card()["state"] == "ask" and card()["questions"][0]["options"] == ["Mint", "Blue"]
pending = dict(s.questions)
row(s, "user", result("q"))
assert card()["state"] == "active" and card()["ops"] == 3
row(s, "assistant", [dict(type="thinking", thinking="")], stop="end_turn")
assert not s.end
row(s, "assistant", [dict(type="text", text="All **done**.\n\nDetails.")], stop="end_turn")
assert card()["state"] == "done" and card()["note"] == "All done."
row(s, "assistant", use("d", "Read"))  # A hook asked the same prompt to continue.
assert card()["state"] == "active"
row(s, "user", [dict(type="text", text="[Request interrupted by user for tool use]")])
assert card()["state"] == "stopped"
row(s, "assistant", [dict(type="text", text="late")])
assert card()["state"] == "stopped"
row(s, "user", "Next", prompt="two")
assert s.turn == "two" and card()["state"] == "active" and not card()["total"]

sub = ClaudeSession()
row(sub, "user", "Look around", isSidechain=True, agentId="helper")
assert sub.hidden and sub.parent == "chat" and sub.id == "helper"
print("Claude activity checks passed")

RULE = "─" * 60
QUESTION = f"""❯ Pick one
{RULE}
  Ask · Color

  Which color?
  ❯ 1. Mint
       Cool
    2. Blue
       Clear
    3. Type something else

  ↑/↓ to navigate · enter to select · esc to cancel
"""
PLAN = f"""  1. Plan step
  {RULE}
   Would you like to proceed?

   ❯ 1. Yes, and use auto mode
     2. Yes, manually approve edits
     3. Tell Claude what to change
        shift+tab to approve with this feedback

   ctrl+g to edit in Editor · plan.md · esc to cancel
"""
PERMISSION = f"""{RULE}
 Bash command
 touch made.txt
 Do you want to proceed?
 ❯ 1. Yes
   2. No

 tab to amend · esc to cancel
"""
BOX = f"""● Working
{RULE}  ( ✻.✻ )
❯ TEXT{" " * 54}  `(")´
{RULE}   (_)(_)
  manual mode on · esc to interrupt
"""

view = control.menu(QUESTION)
assert view["kind"] == "question" and view["selected"] == 0
assert control.shown_question(view, pending)[0] == ("q", 0)
assert not control.shown_question(view, {("q", 1): pending[("q", 1)]})
assert not control.shown_question(control.menu(QUESTION.replace("2. Blue", "2. Red")), pending)
plan = control.menu(PLAN)
assert plan["kind"] == "plan" and plan["options"][-1] == control.PLAN_OTHER
assert plan["token"] != control.menu(PLAN.replace("Plan step", "Another step"))["token"]
assert plan["token"] == control.menu(PLAN.replace("❯ 1.", "  1.").replace("  2.", "❯ 2."))["token"]
for unfamiliar in (PERMISSION, BOX, "", QUESTION.replace("❯ 1.", "  1."), QUESTION.replace("3. Type", "4. Type")):
    assert control.menu(unfamiliar) is None
assert control.draft(BOX.replace("TEXT", "    ")) == ""
assert control.draft(BOX.replace("TEXT", "mine")) == "mine"
hint = BOX.replace("TEXT", "\x1b[38;5;2m\x1b[2mrun tests\x1b[0m\x1b[38;5;139m")
assert control.draft(control.without_hints(hint)) == ""
assert control.draft(control.without_hints(hint.replace("[2mrun", "[1mrun"))) == "run tests"
assert control.draft(QUESTION) is None and control.draft(PLAN) is None
print("Claude menu checks passed")


class FakePane:
    """A terminal whose screen reacts to keys."""
    id = "%1"

    def __init__(self, screen):
        self.now, self.sent, self.usable = screen, [], True

    def ready(self):
        return self.usable

    def screen(self):
        return self.now

    typed = screen

    def keys(self, *keys):
        self.sent += keys
        for key in keys:
            if key == "Down":
                at = control.menu(self.now)["selected"] + 1
                self.now = self.now.replace(f"❯ {at}.", f"  {at}.").replace(f"  {at+1}.", f"❯ {at+1}.")
            else:
                self.now = BOX.replace("TEXT", "    ")

    def paste(self, text):
        self.sent.append("paste:" + text)
        for other in (control.QUESTION_OTHER, control.PLAN_OTHER, "TEXT", "❯    "):
            if other in self.now:
                self.now = self.now.replace(other, "❯ " + text if other.startswith("❯") else text)
                break


tid = "00000000-0000-0000-0000-000000000001"
def act(screen, action, text="", status="waiting", questions=None, usable=True, **changed):
    pane = FakePane(screen)
    pane.usable = usable
    chat = ClaudeSession()
    row(chat, "user", "Go")
    chat.questions = questions or {}
    request = dict(agent="claude", thread=tid, turn="one", action=action, text=text) | changed
    def ended(_):
        if "Escape" in pane.sent:
            chat.end = 1
        return chat
    with patch.object(control, "records", return_value={tid: dict(status=status)}), \
            patch.object(control, "Pane", return_value=pane), patch.object(control, "session", side_effect=ended):
        try:
            control.send(request)
            return pane.sent
        except control.Refused:
            assert not {"Enter", "Escape"} & set(pane.sent)
            return None


empty = BOX.replace("TEXT", "    ")
assert act(empty, "message", "Hello", "busy") == ["paste:Hello", "Enter"]
assert act(empty, "stop", status="busy") == ["Escape"] == act(PERMISSION, "stop")
assert act(QUESTION, "answer", "Blue", questions=pending, key=["q", 0]) == ["Down", "Enter"]
assert act(QUESTION, "answer", "Teal", questions=pending, key=["q", 0]) == ["Down", "Down", "paste:Teal", "Enter"]
key = [plan["token"], 0]
assert act(PLAN, "plan", "Yes, and use auto mode", key=key) == ["Enter"]
assert act(PLAN, "plan", "Use\nfewer steps", key=key) == ["Down", "Down", "paste:Use fewer steps", "Enter"]
draft = BOX.replace("TEXT", "mine")
for refused in (act(draft, "message", "Hi", "busy"), act(draft, "stop", status="busy"), act(empty, "message", "/clear", "busy"),
                act(empty, "message", "Hi", "busy", turn="old"), act(empty, "message", "Hi", "busy", usable=False),
                act(QUESTION, "message", "Hi"), act(PERMISSION, "answer", "Yes", key=["q", 0]), act("other", "stop"),
                act(QUESTION, "answer", "Blue", key=["q", 0]), act(PLAN, "plan", "Yes, and use auto mode", key=["stale", 0])):
    assert refused is None
print("Claude control checks passed")
