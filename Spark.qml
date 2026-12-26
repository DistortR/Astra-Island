import QtQuick
import Quickshell.Io

Item {
    id: spark
    required property string status
    required property int operations
    required property color accent
    required property bool claude
    readonly property bool working: visible && status === "active"
    onOperationsChanged: if (working && operations > 0 && !tilt.running) tilt.start()

    // Claude's mark keeps its own color. The Codex mask is tinted once so the renderer only transforms a texture.
    FileView {
        id: asset
        printErrors: false
        path: "/usr/share/omarchy/shell/plugins/agents/assets/" + (spark.claude ? "claude" : "codex") + ".svg"
        onPathChanged: { logo.source = ""; burst.points = [] }
        onLoaded: {
            if (path.endsWith("/claude.svg")) {
                burst.load(text())
                return
            }
            const fill = '<defs><linearGradient id="ice" x1="0" y1="1" x2="1" y2="0">'
                + '<stop stop-color="#b292ff"/><stop offset=".68" stop-color="#70e6ff"/>'
                + '<stop offset="1" stop-color="white"/></linearGradient></defs>'
            const svg = text().replace('fill="#fff"', 'fill="url(#ice)"').replace('<path', fill+'<path')
            logo.source = "data:image/svg+xml," + encodeURIComponent(svg)
        }
    }
    Item {
        id: motion
        anchors.fill: parent
        opacity: spark.status === "active" ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 200 } }
        SequentialAnimation {
            id: tilt
            NumberAnimation { target: motion; property: "rotation"; to: -12; duration: 155; easing.type: Easing.OutCubic }
            NumberAnimation { target: motion; property: "rotation"; to: 0; duration: 395; easing.type: Easing.OutBack }
        }
        SequentialAnimation on scale {
            running: spark.working
            loops: Animation.Infinite
            NumberAnimation { from: 1; to: 0.89; duration: 1200; easing.type: Easing.InOutSine }
            NumberAnimation { from: 0.89; to: 1; duration: 1200; easing.type: Easing.InOutSine }
            PauseAnimation { duration: 2100 }
        }
        // Claude's rays pull into a blob, then splat outward unevenly and settle into the logo.
        Canvas {
            id: burst
            // Room for rays that overshoot the icon.
            anchors.fill: parent
            anchors.margins: -Math.ceil(parent.width / 6)
            visible: spark.claude && points.length > 0
            property var points: []
            property real size: 256
            property real phase: 1
            property int round: 0
            onPhaseChanged: requestPaint()
            onPointsChanged: requestPaint()
            onVisibleChanged: requestPaint()

            // Outline as absolute points. Curves are tiny here, so their end points are enough.
            function load(svg) {
                const path = /\sd="([^"]+)"/.exec(svg)
                const box = /viewBox="0 0 ([\d.]+)/.exec(svg)
                if (!path || !box) return
                const arity = {m:2, l:2, h:1, v:1, c:6, s:4, q:4, t:2, z:0}
                const found = []
                let x = 0, y = 0
                for (const part of path[1].match(/[a-z][^a-z]*/gi)) {
                    const lower = part[0].toLowerCase(), local = part[0] === lower
                    const n = (part.slice(1).match(/-?(?:\d*\.\d+|\d+)/g) || []).map(Number)
                    if (!(lower in arity)) return
                    for (let i = 0; arity[lower] && i + arity[lower] <= n.length; i += arity[lower]) {
                        const end = i + arity[lower]
                        if (lower !== "v") x = (local ? x : 0) + n[lower === "h" ? i : end - 2]
                        if (lower !== "h") y = (local ? y : 0) + n[end - 1]
                        found.push([x, y])
                    }
                }
                size = Number(box[1])
                points = found
            }
            function reach(angle) {
                if (phase >= 1) return 1
                const ray = Math.round((angle / Math.PI + 1) * 6) % 12
                const chance = Math.abs(Math.sin((ray + 1) * 12.99 + round * 7.23))
                if (phase < 0.3) {
                    const pull = phase / 0.3
                    return 1 - 0.66 * pull * pull * (3 - 2 * pull)
                }
                // Each ray starts at its own moment and overshoots by its own amount.
                const t = Math.max(0, Math.min(1, (phase - 0.3 - chance * 0.12) / 0.58))
                return 1 - 0.66 * Math.exp(-4.5 * t) * Math.cos(t * (9 + 5 * chance)) * (1 - t)
            }
            onPaint: {
                const c = getContext("2d")
                c.reset()
                if (!points.length) return
                const middle = size / 2, side = parent.width, scale = side / size * 0.94
                c.translate(width / 2, height / 2)
                c.fillStyle = "#d97757"
                c.beginPath()
                for (const [px, py] of points) {
                    const dx = px - middle, dy = py - middle
                    const far = Math.hypot(dx, dy), grow = reach(Math.atan2(dy, dx))
                    // The core swells while the rays are short, like a drop before it lands.
                    const r = far * scale * grow + Math.max(0, 1 - grow) * side * 0.14
                    const a = Math.atan2(dy, dx)
                    c.lineTo(Math.cos(a) * r, Math.sin(a) * r)
                }
                c.closePath()
                c.fill()
            }
            SequentialAnimation {
                running: spark.working && burst.visible
                loops: Animation.Infinite
                onStopped: burst.phase = 1
                PauseAnimation { duration: 1100 }
                ScriptAction { script: burst.round++ }
                NumberAnimation { target: burst; property: "phase"; from: 0; to: 1; duration: 1300 }
                PauseAnimation { duration: 900 }
            }
        }
        Image {
            id: logo
            anchors.fill: parent
            sourceSize: Qt.size(96, 96)
            mipmap: true
            Text {
                visible: logo.status !== Image.Ready && !burst.visible
                anchors.centerIn: parent
                text: spark.claude ? "✻" : ">_"
                font.family: "monospace"
                font.bold: true
                font.pixelSize: 17
                color: spark.claude ? "#d97757" : spark.accent
            }
            SequentialAnimation on rotation {
                running: spark.working
                loops: Animation.Infinite
                PauseAnimation { duration: 700 }
                NumberAnimation { from: 0; to: 360; duration: 1700; easing.type: Easing.InOutCubic }
                PauseAnimation { duration: 6600 }
            }
            onVisibleChanged: if (!visible) rotation = 0
        }
    }
    Text {
        anchors.centerIn: parent
        font.family: "Material Symbols Rounded"
        font.pixelSize: parent.width
        color: spark.accent
        text: fontInfo.family !== font.family ? (spark.status === "done" ? "✓" : spark.status === "ask" ? "?" : "Ⅱ")
            : spark.status === "done" ? "check_circle" : spark.status === "ask" ? "contact_support" : "pause_circle"
        opacity: 1 - motion.opacity
        scale: opacity
    }
}
