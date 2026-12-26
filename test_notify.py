"""Exercise the hook without sending a chat, sound or desktop popup."""
import io
import json
import os
from pathlib import Path
import runpy
import subprocess
import sys
from unittest.mock import patch

hook = Path(__file__).resolve().with_name("codex-notify")
sample = {"type":"agent-turn-complete","thread-id":"test-session","turn-id":"test-turn",
          "cwd":"/tmp/Example","last-assistant-message":"**Done**. Checked the display settings. token=exampleSecret"}
real = subprocess.run


def exercise(dnd="off", online=True, focused=False, event=sample, omarchy=True, terminal=None, pane="%1"):
    calls = []
    def stub(cmd, **kwargs):
        name = Path(cmd[0]).name
        calls.append(name)
        if name == "qs":
            data = json.loads(cmd[-1])
            assert data["id"] == sample["thread-id"] and data["turn"] == sample["turn-id"]
            assert data["agent"] == event.get("agent", "codex")
            assert "exampleSecret" not in data["body"] and data["project"] == "Example"
            if "--live" in args:
                return real(cmd, **kwargs)
            return subprocess.CompletedProcess(cmd, 0 if online else 1, "handled\n" if online else "")
        if name == "pw-play":
            assert "0.35" in cmd
            assert Path(cmd[-1]).name == ("claude-done.wav" if event.get("agent") == "claude" else "codex-notification.wav")
        return subprocess.CompletedProcess(cmd, 0, dnd)
    with patch.object(sys,"argv",[str(hook),json.dumps(event)]), patch("os.getppid",return_value=1), \
         patch("subprocess.check_output",side_effect=[b"[]",json.dumps(terminal[0] if terminal else {"class":"ChatGPT" if focused else "example"}),
                                                  terminal[1] if terminal else ""]), \
         patch.dict(os.environ, {"TMUX_PANE": pane}), \
         patch("os.access", return_value=omarchy), patch("subprocess.run",side_effect=stub):
        runpy.run_path(str(hook),run_name="__main__")
    return calls

args = sys.argv[1:]
assert exercise() == ["omarchy-shell","qs","pw-play"]
if "--live" not in args:
    title = sample | {"last-assistant-message": '{"title":"Respond to greeting"}'}
    assert exercise(event=title) == []
    assert exercise(event=title, online=False) == []
    for message in ('{"title":"Report","body":"Ready"}', '{"title":42}', 'Title: Reply ready', '{bad json'):
        assert exercise(event=sample | {"last-assistant-message": message}) == ["omarchy-shell","qs","pw-play"]
    assert exercise(online=False) == ["omarchy-shell","qs","notify-send","pw-play"]
    assert exercise(omarchy=False) == ["qs"]
    assert exercise(dnd="on") == ["omarchy-shell"]
    assert exercise(focused=True) == []
    # This test's grandparent stands in for the terminal, with a shell between it and tmux.
    claude, alert = sample | {"agent": "claude"}, ["omarchy-shell","qs","pw-play"]
    grandparent = int(Path("/proc", str(os.getppid()), "stat").read_text().rsplit(")", 1)[1].split()[1])
    foot = {"class":"foot", "pid":grandparent}
    client = f"{os.getpid()} %1 "
    assert exercise(event=claude, terminal=(foot, client + "claude")) == []
    assert exercise(terminal=(foot, client + "codex")) == exercise(terminal=(foot, client + "codex"), pane="%9") == []
    assert exercise(event=claude, terminal=(foot, client + "claude"), pane="%2") == alert
    assert exercise(event=claude, terminal=(foot, client + "nvim")) == alert
    assert exercise(event=claude, terminal=({"class":"foot", "pid":-1}, client + "claude")) == alert
    assert exercise(event=claude, terminal=({"class":"firefox", "pid":grandparent}, client + "claude")) == alert
    assert exercise(event=sample | {"agent": "claude"}) == ["omarchy-shell","qs","pw-play"]
    with patch("sys.stdin", io.StringIO(json.dumps({"hook_event_name":"Stop", "session_id":"s", "prompt_id":"p",
            "cwd":"/tmp/Example", "last_assistant_message":"x"*200000}))), patch("subprocess.run") as handed:
        runpy.run_path(str(hook.with_name("claude-notify")), run_name="__main__")
    passed = json.loads(handed.call_args.args[0][2])
    assert passed["agent"] == "claude" and (passed["thread-id"], passed["turn-id"]) == ("s", "p")
    assert len(passed["last-assistant-message"]) == 4000
print("Notification checks passed")
