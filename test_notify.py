"""Exercise the hook without sending a chat, sound or desktop popup."""
import json
from pathlib import Path
import runpy
import subprocess
import sys
from unittest.mock import patch

hook = Path(__file__).resolve().with_name("codex-notify")
sample = {"type":"agent-turn-complete","thread-id":"test-session","turn-id":"test-turn",
          "cwd":"/tmp/Example","last-assistant-message":"**Done**. Checked the display settings. token=exampleSecret"}
real = subprocess.run


def exercise(dnd="off", online=True, focused=False, event=sample, omarchy=True):
    calls = []
    def stub(cmd, **kwargs):
        name = Path(cmd[0]).name
        calls.append(name)
        if name == "qs":
            data = json.loads(cmd[-1])
            assert data["id"] == sample["thread-id"] and data["turn"] == sample["turn-id"]
            assert "exampleSecret" not in data["body"] and data["project"] == "Example"
            if "--live" in args:
                return real(cmd, **kwargs)
            return subprocess.CompletedProcess(cmd, 0 if online else 1, "handled\n" if online else "")
        if name == "pw-play":
            assert "0.35" in cmd
        return subprocess.CompletedProcess(cmd, 0, dnd)
    with patch.object(sys,"argv",[str(hook),json.dumps(event)]), patch("os.getppid",return_value=1), \
         patch("subprocess.check_output",side_effect=[b"[]",json.dumps({"class":"ChatGPT" if focused else "example"})]), \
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
print("Notification checks passed")
