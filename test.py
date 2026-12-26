import json
from pathlib import Path
from tempfile import TemporaryDirectory
from watch import Session, snapshots

s = Session()
s.event("session_meta", {"id":"a", "cwd":"/home/test/project"}, 1)
s.event("event_msg", {"type":"task_started","turn_id":"one"}, 2)
def item(**data):
    s.event("event_msg", {"type":"item_completed","item":data}, 3)

item(type="AgentMessage", phase="commentary", content=[{"text":"2/5 · Testing — Running checks. token=abcdef"}])
item(type="CommandExecution", command=["secret"], aggregated_output="private", status="completed")
card = s.snapshot(4)
assert card["pulse"] == [0,0,0,0,0,0,1]
assert s.snapshot(8)["pulse"] == [0,0,0,0,0,1,0]
assert sum(s.snapshot(38)["pulse"]) == 0
assert card["title"] == "Testing" and card["count"]/card["total"] == .4
assert not any(x in str(card) for x in ["secret", "abcdef", "private"])
item(type="AgentMessage", questions=[{},{}], id="call_a")
assert s.snapshot(4)["state"] == "ask"
for i in [0,1]:
    reply = json.dumps([{"questionItemId":json.dumps(["request_user_input_async","call_a",i])}])
    s.event("response_item", {"type":"message","role":"user","content":[
        {"text":"<send_user_message_question_reply>"+reply+"</send_user_message_question_reply>"}]}, 4)
    assert len(s.questions) == 1-i
sub = Session()
sub.event("session_meta", {"id":"b","source":{"subagent":{"thread_spawn":{"parent_thread_id":"a"}}}}, 1)
sub.event("event_msg", {"type":"task_started","turn_id":"two"}, 3)
assert len(snapshots([sub,s],5)) == 1 and snapshots([sub,s],5)[0]["agents"] == 1
sub.hidden = False
assert len(snapshots([sub,s],5)) == 2
s.event("event_msg", {"type":"task_complete","turn_id":"old"}, 5)
assert s.snapshot(6)["state"] == "active"
s.event("event_msg", {"type":"turn_aborted"}, 6)
assert s.snapshot(7)["state"] == "stopped" and s.snapshot(21) and not s.snapshot(22)
with TemporaryDirectory() as d:
    path = Path(d)/"log"
    path.write_text('bad\n{"timestamp":"2026-01-01T00:00:00Z","type":"event_msg","payload":{"type":"task_started","turn_id":"next"}}')
    s.read(path)
    assert s.turn == "one"
    with path.open("a") as stream:
        stream.write("\n")
    s.read(path)
    assert s.turn == "next" and not s.total
    s.event("event_msg", {"type":"task_complete"}, s.start+2)
    assert s.snapshot(s.start+3)["state"] == "done"
s.event("event_msg", {"type":"task_started","turn_id":"more"}, 100)
s.event("event_msg", {"type":"agent_message","phase":"commentary","message":"0/2 · Read project — Looking around"}, 101)
s.event("event_msg", {"type":"agent_message","phase":"commentary","message":"1/2 · Check results — Just testing"}, 102)
assert s.snapshot(103)["milestones"] == ["Read project"]
assert s.snapshot(103)["note"] == "Just testing"
assert s.snapshot(405) is None
print("Activity checks passed")

import control
from unittest.mock import patch

calls = []
def daemon(method, params):
    calls.append((method,params))
    if method == "thread/read":
        return {"thread":{"status":{"type":"active"}}}
    if method == "thread/turns/list":
        return {"data":[{"id":"current","status":"inProgress"}]}
    return {"turnId":"current"}

tid = "00000000-0000-0000-0000-000000000001"
req = dict(thread=tid, turn="current", action="message", text="Hello")
control.dispatch(req, daemon)
assert calls[-1][0] == "turn/steer" and calls[-1][1]["input"][0]["text"] == "Hello"
assert calls[-1][1]["expectedTurnId"] == "current"
with TemporaryDirectory() as folder, patch.object(control,"ROOT",Path(folder)):
    def event(kind, **p):
        return json.dumps(dict(type=kind, timestamp="2026-12-22T00:00:00Z", payload=p))+"\n"
    f=Path(folder)/f"rollout-test-{tid}.jsonl"
    f.write_text(event("session_meta",id=tid)+event("event_msg",type="task_started",turn_id="current")+
                 event("event_msg",type="item_completed",item=dict(type="AgentMessage",id="call_a",
                       questions=[dict(title="Theme?",options=["Mint","Blue"])])))
    answer = dict(req,action="answer",key=["call_a",0],text="Mint")
    control.dispatch(answer,daemon)
    message = calls[-1][1]["input"][0]["text"]
    assert json.loads(message.splitlines()[1])[0] == dict(question="Theme?",answer="Mint",
            questionItemId='["request_user_input_async","call_a",0]')
    with f.open("a") as stream:
        stream.write(event("response_item", type="message", role="user", content=[dict(text=message)]))
    for stale in [answer,dict(req,turn="old"),dict(req,action="stop",turn="old")]:
        try:
            control.dispatch(stale, daemon)
            raise AssertionError("expected rejection")
        except control.Rejected:
            assert calls[-1][0]=="thread/turns/list"
control.dispatch(dict(req,action="stop"),daemon)
assert calls[-1] == ("turn/interrupt",dict(threadId=tid,turnId="current"))
print("Control checks passed")

from watch import changes

with TemporaryDirectory() as d:
    root = Path(d)
    feed = changes(root)
    assert next(feed) == set()
    f = root/"2026/12/22/rollout-new.jsonl"
    f.parent.mkdir(parents=True)
    f.write_text("first")
    assert f in feed.send(True)
    with f.open("a") as stream:
        stream.write("second")
    assert f in feed.send(True)
    f.unlink()
    assert f in feed.send(True)
    feed.close()
print("Session notification checks passed")

import plan_menu
from unittest.mock import patch

menu = """  Implement this plan?

› 1. Yes, implement this plan          Switch to Default and start coding
  2. Yes, clear context and implement  Start a fresh thread (current context: 22%
                                       used)
  3. No, stay in Plan mode             Continue planning with the model

  enter select · esc back"""
assert plan_menu.parse(menu)[0] == 0
assert plan_menu.parse(menu.replace("› ", "  ").replace("  3.", "› 3."))[0] == 2
assert not plan_menu.parse(menu.replace("clear context", "other"))
assert not plan_menu.parse(menu + "\n$ ")
assert not plan_menu.parse(menu.replace("› ", "  "))
for index, text in enumerate(plan_menu.OPTIONS):
    choice = dict(action="plan", thread="plan:%1", turn="token", key=["%1", 0], text=text)
    with patch.object(plan_menu, "menus", side_effect=[[("%1","token",i)] for i in (0,index,index)]), \
            patch.object(plan_menu, "tmux") as keys:
        assert control.send(choice) == "Plan choice sent"
        assert keys.call_args.args == ("send-keys","-t","%1","Enter")
        if index:
            assert keys.call_args_list[0].args[3:] == ("Down",)*index
for stale in ([], [("%2","token",0)], [("%1","different",0)], [("%1","token",1)]):
    with patch.object(plan_menu, "menus", return_value=stale), patch.object(plan_menu,"tmux") as keys:
        assert not plan_menu.answer(choice)
        keys.assert_not_called()
print("Plan menu checks passed")

from watch import model_name
for raw, name in {"gpt-6.2-sol":"GPT 6.2 Sol", "claude-opus-5-6":"Opus 5.6", "claude-haiku-5-5-20260101":"Haiku 5.5",
                  "claude-opus-5-6[1m]":"Opus 5.6", "<synthetic>":"", None:""}.items():
    assert model_name(raw) == name
s = Session()
s.row({"type":"turn_context", "payload":{"model":"gpt-6.2-sol"}})
assert s.model == "GPT 6.2 Sol"
print("Model name checks passed")
