import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland

ShellRoot {
    id: app
    property var live: []
    property int scene: -1
    property bool claudeDemo: false
    readonly property int lastScene: claudeDemo ? 6 : 4
    property bool hovering: false
    property var dismissed: []
    property var notice: null
    property bool composing: false

    function mergeNotice(reply, rows) {
        const row = rows.find(c => c.id === reply.id && c.start <= reply.receivedAt
                                 && (!reply.eventTurn || c.turn === reply.eventTurn))
        if (!row) return reply
        return Object.assign({}, reply, row, {
            eventTurn: row.turn, end: row.end || reply.end, state: "done",
            title: "Turn complete", note: row.end && row.note || reply.preview, questions: []
        })
    }

    function notifyReply(payload) {
        if (scene >= 0) return "offline"
        const data = JSON.parse(payload)
        const now = Date.now()/1000
        const reply = mergeNotice({
            agent: data.agent || "codex", id: data.id, turn: data.turn || ("reply-" + Date.now()), eventTurn: data.turn,
            receivedAt: now, start: 0, end: now, project: data.project, ops: 0, count: 0, total: 0,
            state: "done", title: "Turn complete", note: data.body, preview: data.body, questions: []
        }, live)
        if (dismissed.includes(reply.turn)) return "handled"
        notice = reply
        noticeTimeout.restart()
        return "handled"
    }
    Timer {
        id: noticeTimeout
        interval: 15000
        onTriggered: {
            if (app.hovering && app.current?.turn === app.notice?.turn) { restart(); return }
            app.notice = null
        }
    }
    function receive(rows) {
        dismissed = dismissed.filter(turn => rows.some(c => c.turn === turn))
        const next = rows.filter(c => !dismissed.includes(c.turn))
        if (scene < 0 && hovering && current?.end && !next.some(c => c.id === current.id))
            next.push(current)
        if (notice) {
            if (rows.some(c => c.id === notice.id && c.turn !== notice.eventTurn && c.start > notice.receivedAt))
                notice = null
            else
                notice = mergeNotice(notice, rows)
        }
        live = next
    }
    function hoverChanged(inside) {
        if (inside && current && scene < 0) selected = current.id
        hovering = inside
        if (scene >= 0) {
            if (scene === lastScene && !inside) { cycle.stop(); scene = -1 }
            return
        }
        if (!inside && current?.end) {
            const turn = current.turn
            if (notice?.turn === turn) notice = null
            dismissed = dismissed.concat(turn)
            live = live.filter(c => c.turn !== turn)
        }
    }
    readonly property var cards: {
        if (scene >= 0) return claudeDemo ? claudeExamples() : examples()
        if (!notice) return live
        const rows = live.filter(c => c.id !== notice.id)
        return rows.filter(c => c.planMenu).concat([notice], rows.filter(c => !c.planMenu))
    }
    function examples() {
        const n = app.scene
        const now = Date.now()/1000
        const sample = {agent:"codex", id:"demo", project:"Demo · Astra", state:"active", start:now-154, end:0,
            title:"Refining the hover animation", note:"The panel follows your focus across both displays. I’m tuning the spring so the text settles as the glass expands.",
            count:2, total:5, pulse:[1,0,3,1,2,4,1], ops:12, files:3, agents:0,
            plan:["Read desktop settings","Connect the live feed","Tune the animation","Check both displays","Verify startup"], history:[]}
        const other = Object.assign({},sample,{id:"other", project:"Demo · Atlas", title:"Checking the test suite",
            pulse:[0,2,1,0,2,1,3],count:0,total:0,plan:[],history:["Reading files","Running tests"],note:"The first checks passed. I’m waiting for the integration tests."})
        if (n === 0) return [other]
        if (n === 1) return [sample, other]
        if (n === 2) return [Object.assign({},sample,{state:"ask", questions:[{key:["demo",0],title:"Which accent should I try next?",options:["Violet glow", "Ocean blue", "Mint green"]}], title:"Awaiting input · 1", note:"There’s a question waiting for you in Codex."})]
        if (n === 3) return [Object.assign({},sample,{state:"stopped", title:"Turn interrupted",end:now, note:"Work stopped before verification."})]
        return [Object.assign({},sample,{state:"done", title:"Turn complete",count:5,end:now,note:"The island is ready. Both displays passed the layout check."})]
    }
    function claudeExamples() {
        const now = Date.now()/1000
        const sample = {agent:"claude", id:"demo", project:"Demo · Comet", state:"active", start:now-154, end:0,
            title:"Polishing the colors", note:"Warm white marks live work and terracotta stays with the icon. I’m checking both against your wallpaper.",
            count:3, total:5, pulse:[1,0,3,1,2,4,1], ops:14, files:4, agents:2,
            plan:["Read the transcripts","Connect the live feed","Draw the splat icon","Polish the colors","Verify every card"], history:[], questions:[]}
        const other = Object.assign({},sample,{id:"other", project:"Demo · Harbor", title:"Running tests",
            pulse:[0,2,1,0,2,1,3],count:0,total:0,agents:0,plan:[],history:["Reading files","Editing files","Running tests"],note:"The first checks passed. I’m waiting for the rest."})
        const ask = Object.assign({},sample,{state:"ask"})
        return [
            [sample],
            [other, sample],
            [Object.assign({},ask,{title:"Awaiting input · 1", note:"Pick a choice or type your own answer.",
                questions:[{key:["demo",0],title:"Which chime fits best?",options:["Soft bell", "Wood tap", "No sound"]}]})],
            [Object.assign({},ask,{title:"Plan ready", planMenu:true, note:"Review the plan in tmux pane %1 before choosing.",
                questions:[{key:["demo",1],title:"Choose how to continue",options:["Yes, and use auto mode", "Yes, manually approve edits"],other:"Or tell Claude what to change…"}]})],
            [Object.assign({},ask,{title:"Permission needed", note:"Claude is waiting for your approval in the terminal."})],
            [Object.assign({},sample,{state:"stopped", title:"Turn interrupted", end:now, note:"Work stopped before verification."})],
            [Object.assign({},sample,{state:"done", title:"Turn complete", count:5, end:now, note:"Every card is ready. All five steps passed."})]
        ][scene]
    }
    function play(claude) {
        cycle.stop()
        scene = -1
        claudeDemo = claude
        selected = ""
        scene = 0
        cycle.restart()
    }
    IpcHandler {
        target: "astra"
        function notify(payload: string): string { return app.notifyReply(payload) }
        function demo(): void { app.play(false) }
        function demoClaude(): void { app.play(true) }
        function preview(): void { cycle.stop(); app.claudeDemo = false; app.scene = 2 }
        function live(): void { cycle.stop(); app.scene = -1 }
    }
    Timer {
        id: cycle
        interval: 5500; repeat: true
        onTriggered: {
            if (app.scene === app.lastScene) { stop(); if (!app.hovering) app.scene = -1 }
            else app.scene++
        }
    }
    property string selected: ""
    readonly property int index: scene < 0 && notice && !hovering && !composing
        ? 0 : Math.max(0, cards.findIndex(c => c.id === selected))
    readonly property var current: cards[index] || null

    function advance(delta) {
        if (cards.length > 1) {
            selected = cards[(index + delta + cards.length) % cards.length].id
            if (notice && !hovering) notice = null
        }
    }
    onCardsChanged: {
        if (!cards.some(c => c.id === selected && (hovering || !c.end))) selected = ""
    }

    Process {
        id: watcher
        command: ["/usr/bin/python3", "-B", Quickshell.shellPath("watch.py")]
        running: true
        stdout: SplitParser {
            onRead: line => app.receive(JSON.parse(line))
        }
        onExited: {
            app.live = []
            retry.start()
        }
    }
    Timer { id: retry; interval: 3000; onTriggered: watcher.running = true }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "fullscreen") {
                Hyprland.refreshWorkspaces()
                Hyprland.refreshToplevels()
            }
        }
    }
    Variants {
        model: Quickshell.screens
        PanelWindow {
            id: win
            required property var modelData
            screen: modelData
            readonly property var monitor: Hyprland.monitorFor(modelData)
            readonly property bool covered: Hyprland.toplevels.values.some(t =>
                t.workspace && t.workspace.id === monitor?.activeWorkspace?.id
                && (t.lastIpcObject?.fullscreen ?? 0) >= 2)
            visible: !!app.current && !!monitor && monitor === Hyprland.focusedMonitor && !covered
            WlrLayershell.namespace: "astra-island"
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.keyboardFocus: pill.expanded && !app.current?.end ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Normal
            exclusiveZone: 0
            anchors.top: true
            margins.top: 8
            implicitWidth: 490
            implicitHeight: pill.expanded || pill.height > 42 ? 520 : 42
            color: "transparent"
            mask: Region { item: pill; radius: pill.radius }
            Island {
                id: pill
                anchors.horizontalCenter: parent.horizontalCenter
                visible: win.visible
                demo: app.scene >= 0
                card: app.current
                position: app.index
                sessions: app.cards.length
                onPointerInsideChanged: Qt.callLater(app.hoverChanged, pointerInside)
                onComposingChanged: if (win.visible) app.composing = composing
                onSwitchBy: delta => app.advance(delta)
            }
        }
    }
}
