"""One explicit user action per process. No retries or fallback to another chat."""
import json
import os
import socket
import sys
from pathlib import Path
from uuid import UUID

import websocket
import plan_menu

from watch import ROOT, Session


class Rejected(Exception):
    pass


def dispatch(request, call):
    thread, turn = request["thread"], request["turn"]
    params = {"threadId": thread}
    status = call("thread/read", params)["thread"]["status"]["type"]
    if status != "active":
        raise Rejected("No active turn on this daemon. Open Codex.")
    latest = call("thread/turns/list", dict(params, limit=1, itemsView="notLoaded"))["data"]
    if not latest or latest[0]["id"] != turn or latest[0]["status"] != "inProgress":
        raise Rejected("Turn changed. Nothing sent.")
    action = request["action"]
    if action == "stop":
        call("turn/interrupt", dict(params, turnId=turn))
        return "Stop requested"
    text = request["text"].strip()
    if not text or len(text) > 8000 or action not in ("message", "answer"):
        raise Rejected("Enter a message of up to 8,000 characters.")
    if action == "answer":
        session = Session()
        path = next(ROOT.rglob(f"rollout-*-{UUID(thread)}.jsonl"), None)
        if path and not path.is_symlink():
            session.read(path)
        key = request["key"]
        q = session.questions.get(tuple(key)) if session.turn == turn and not session.end else None
        if not q or session.id != thread:
            raise Rejected("Question no longer pending. Nothing sent.")
        reply = [{"answer": text, "question": q["title"],
                  "questionItemId": json.dumps(["request_user_input_async", *key], separators=(",", ":"))}]
        body = json.dumps(reply, ensure_ascii=False, separators=(",", ":")).replace("<", r"\u003c")
        text = f"<send_user_message_question_reply>\n{body}\n</send_user_message_question_reply>"
    result = call("turn/steer", dict(params, expectedTurnId=turn,
                  input=[{"type": "text", "text": text, "text_elements": []}]))
    if result.get("turnId") != turn:
        raise Rejected("Check delivery in Codex before retrying.")
    return "Answer sent" if action == "answer" else "Message sent"


def send(request):
    if request.get("agent") == "claude":
        import claude_control
        try:
            return claude_control.send(request)
        except claude_control.Refused as exc:
            raise Rejected(str(exc)) from None
    if request["action"] == "plan":
        if not plan_menu.answer(request):
            raise Rejected("Plan menu changed. Check the terminal.")
        return "Plan choice sent"
    home = Path(os.getenv("CODEX_HOME") or Path.home()/".codex")
    with socket.socket(socket.AF_UNIX) as raw:
        raw.settimeout(4)
        raw.connect(str(home/"app-server-control/app-server-control.sock"))
        ws = websocket.create_connection("ws://localhost/", socket=raw, suppress_origin=True, timeout=4)
        seq = 0

        def call(method, params):
            nonlocal seq
            seq += 1
            ws.send(json.dumps(dict(id=seq, method=method, params=params)))
            while True:
                data = json.loads(ws.recv())
                if data.get("id") == seq and "method" not in data:
                    if "error" in data:
                        raise Rejected("Codex declined the request. Check the chat.")
                    return data["result"]

        try:
            call("initialize", {"clientInfo":{"name":"astra_island","version":"1.0"},
                                "capabilities":{"experimentalApi":True}})
            ws.send('{"method":"initialized"}')
            return dispatch(request, call)
        finally:
            ws.close(timeout=0.2)


if __name__ == "__main__":
    try:
        result = send(json.loads(sys.stdin.readline()))
    except Rejected as exc:
        print(json.dumps(dict(ok=False, message=str(exc))))
    except Exception:
        print(json.dumps(dict(ok=False, message="No confirmation. Check the chat before retrying.")))
    else:
        print(json.dumps(dict(ok=True, message=result)))
