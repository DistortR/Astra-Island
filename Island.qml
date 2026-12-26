import QtQuick
import QtQuick.Layouts

Rectangle {
    id: pill
    required property bool demo
    required property var card
    required property int position
    required property int sessions
    signal switchBy(int delta)
    property bool expanded: false
    readonly property bool composing: composer.typing || composer.busy
    // Keep the finished card mounted until the last frame of its fade.
    property bool pointerInside: false
    readonly property string turnKey: JSON.stringify([card?.id, card?.turn])
    onTurnKeyChanged: if (visible && opacity < 1) {
        fade.stop()
        appear.restart()
        if (!hover.hovered) { pointerInside = false; expanded = false }
    }
    readonly property bool planMenu: !!card?.planMenu
    readonly property bool claude: card?.agent === "claude"
    readonly property string agentName: claude ? "Claude" : "Codex"
    readonly property bool finished: !!card?.end
    readonly property string modelName: card?.model || agentName
    readonly property int rowHeight: 21
    readonly property int meterY: finished ? Math.ceil(summary.y + summary.implicitHeight) + 14 : 143
    readonly property real finishedHeight: meterY + 15 + steps.length * rowHeight + 43
    property int now: Date.now() / 1000
    readonly property string status: card?.state ?? "active"
    property color accent: status === "ask" ? "#ffcc70" : status === "stopped" ? "#ff879e" : status === "done" ? "#67efb3" : claude ? "#f3e9df" : "#70e6ff"
    property color secondary: status === "active" ? (claude ? "#d97757" : "#b292ff") : status === "done" ? "#46cced"
        : status === "ask" && claude ? "#ffe9a8" : "#ff9263"
    Behavior on accent { ColorAnimation { duration: 250 } }
    Behavior on secondary { ColorAnimation { duration: 250 } }
    readonly property bool measured: !!card?.total
    readonly property real progress: measured ? card.count / card.total : 0
    readonly property string percent: (progress === 1 ? 100 : Math.min(99, Math.round(progress * 100))) + "%"
    readonly property int elapsed: Math.max(0, Math.floor((card?.end || now) - (card?.start || now)))
    readonly property string clock: Math.floor(elapsed/60).toString().padStart(2,"0") + ":" + (elapsed%60).toString().padStart(2,"0")
    readonly property int firstStep: Math.max(0, Math.min((card?.plan?.length ?? 0)-3, (card?.count ?? 0)-1))
    readonly property var steps: {
        if (card?.plan?.length) return card.plan.slice(firstStep,firstStep+3)
        if (card?.milestones?.length) return card.milestones.concat(card.history.slice(-1))
        return card?.history ?? []
    }
    readonly property int revealStart: 72
    readonly property real reveal: Math.max(0, Math.min(1,(height - revealStart) / Math.min(170, details.height - revealStart)))
    width: expanded ? 462 : 348
    height: !expanded ? 42 : finished ? finishedHeight : details.height + composer.implicitHeight
    radius: expanded ? 26 : 21
    color: "#59090909"
    border.width: 1
    border.color: Qt.alpha(accent, 0.41)
    clip: true
    Behavior on width { NumberAnimation { duration: 340; easing.type: Easing.OutBack; easing.overshoot: 0.8 } }
    Behavior on height { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
    Behavior on radius { NumberAnimation { duration: 230 } }
    onVisibleChanged: {
        if (!visible) {
            open.stop(); close.stop(); fade.stop(); appear.stop()
            pointerInside = false
            expanded = false
            opacity = 0
        } else appear.restart()
    }
    opacity: 0
    NumberAnimation { id: appear; target: pill; property: "opacity"; to: 1; duration: 220 }
    NumberAnimation {
        id: fade
        target: pill; property: "opacity"; to: 0; duration: 220
        easing.type: Easing.InOutSine
        onFinished: {
            pill.pointerInside = false
            pill.expanded = false
        }
    }
    Timer { interval: 1000; running: pill.visible && !!pill.card && !pill.card.end; repeat: true; onTriggered: pill.now = Date.now()/1000 }
    HoverHandler {
        id: hover
        onHoveredChanged: {
            if (hovered) {
                close.stop()
                if (fade.running) { fade.stop(); appear.restart() }
                pill.pointerInside = true
                open.start()
            } else {
                open.stop()
                if (pill.visible && pill.finished) {
                    appear.stop()
                    fade.start()
                } else {
                    pill.pointerInside = false
                    close.start()
                }
            }
        }
    }
    Timer { id: open; interval: 155; onTriggered: pill.expanded = true }
    Timer { id: close; interval: 65; onTriggered: if (!composer.typing && !composer.busy) pill.expanded = false }
    Timer { id: scrollDelay; interval: 175 }
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        enabled: pill.sessions > 1 && !composer.typing && !composer.busy
        onWheel: e => {
            if (e.angleDelta.y && !scrollDelay.running) {
                pill.switchBy(e.angleDelta.y < 0 ? 1 : -1)
                scrollDelay.start()
            }
            e.accepted = true
        }
    }

    component Label: Text {
        color: "#f4f4f4"
        font.family: "Adwaita Sans"
        font.pixelSize: 14
        textFormat: Text.PlainText
        elide: Text.ElideRight
        verticalAlignment: Text.AlignVCenter
        style: Text.Raised
        styleColor: "#80000000"
    }
    component Mono: Label {
        font.family: "IBM Plex Mono"
        font.pixelSize: 12
        font.weight: Font.Medium
        color: "#ededed"
    }
    Rectangle {
        anchors.fill: parent
        anchors.margins: 1
        radius: pill.radius - 1
        gradient: Gradient {
            GradientStop { position: 0; color: "#60000000" }
            GradientStop { position: 1; color: "#78000000" }
        }
    }
    Rectangle {
        anchors.fill: parent
        anchors.margins: 1
        radius: pill.radius - 1
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: Qt.alpha(pill.secondary, 0.23) }
            GradientStop { position: 0.42; color: "transparent" }
            GradientStop { position: 1; color: Qt.alpha(pill.accent, 0.14) }
        }
    }
    component Pulse: Row {
        spacing: 2
        height: 18
        Repeater {
            model: 7
            delegate: Rectangle {
                required property int index
                readonly property int hits: pill.card?.pulse?.[index] ?? 0
                anchors.verticalCenter: parent.verticalCenter
                width: 3; radius: 1.5
                height: hits ? Math.min(18, 3 + hits*4) : 3
                color: index < 3 ? pill.secondary : pill.accent
                opacity: hits ? 1 : 0.4
                Behavior on height { NumberAnimation { duration: 290; easing.type: Easing.OutCubic } }
            }
        }
    }
    Spark {
        accent: pill.accent
        claude: pill.claude
        id: spark
        x: 13 + 6*pill.reveal
        y: 9 + 4*pill.reveal
        width: 24; height: 24
        status: pill.status
        operations: pill.card?.ops ?? 0
    }
    RowLayout {
        x: 46; y: 0; height: 42; width: parent.width - 62
        opacity: Math.max(0, 1 - (pill.width - 348) / 78)
        spacing: 9
        Label {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            font.weight: Font.DemiBold
            text: pill.card?.title ?? ""
            color: pill.status === "done" ? pill.accent : "#f4f4f4"
        }
        Pulse { visible: pill.status === "active" && pill.sessions === 1 }
        Mono { visible: pill.sessions > 1; text: (pill.position+1) + "/" + pill.sessions }
        Canvas {
            id: ring
            Layout.preferredWidth: 17; Layout.preferredHeight: 17
            property color ink: pill.accent
            onInkChanged: requestPaint()
            property real amount: pill.status === "done" ? 1 : pill.measured ? pill.progress : 0.26
            Behavior on amount { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
            onAmountChanged: requestPaint()
            visible: pill.measured || pill.status === "active" || pill.status === "done"
            RotationAnimation on rotation {
                running: pill.visible && !pill.measured && !pill.expanded && pill.status === "active"
                from: 0; to: 360; duration: 1600; loops: Animation.Infinite
                onStopped: ring.rotation = 0
            }
            onPaint: {
                const c = getContext("2d")
                c.reset()
                c.lineWidth = 2
                c.lineCap = "round"
                for (const part of [1,amount]) {
                    c.strokeStyle = part === 1 && amount !== 1 ? "#55ffffff" : ink.toString()
                    c.beginPath()
                    c.arc(8.5,8.5,7,-Math.PI/2,Math.PI*(2*part-0.5))
                    c.stroke()
                }
            }
        }
        Mono {
            visible: pill.status !== "done" && pill.measured
            text: pill.percent
            color: pill.accent
            font.pixelSize: 13
        }
        Mono {
            text: pill.planMenu && !pill.measured ? "PLAN" : pill.status === "done" && !pill.card?.start ? "—" : pill.clock
            color: pill.accent
            font.pixelSize: 13
        }
    }
    Item {
        anchors.horizontalCenter: parent.horizontalCenter
        id: details
        width: 418; height: pill.finished ? pill.finishedHeight : pill.planMenu ? 140 : 264
        opacity: Math.min(pill.reveal, Math.max(0, (pill.width - 418) / 44))
        visible: opacity > 0
        RowLayout {
            x: 31; y: 10; height: 30; width: parent.width - x; spacing: 10
            Mono { text: pill.modelName.toUpperCase(); font.letterSpacing: 1; font.bold: true; color: pill.accent }
            Mono { Layout.fillWidth: true; Layout.minimumWidth: 0; text: " / " + (pill.card?.project || pill.agentName) }
            Rectangle {
                implicitWidth: badge.implicitWidth + 16; implicitHeight: 21; radius: 10
                color: Qt.alpha(pill.accent, 0.15)
                Mono {
                    id: badge
                    anchors.centerIn: parent
                    color: pill.accent
                    font.pixelSize: 11
                    text: ({active:"LIVE",ask:"INPUT",done:"DONE",stopped:"STOPPED"})[pill.status]
                }
            }
            Mono { visible: !!pill.card?.start; text: pill.clock }
            Row {
                visible: pill.sessions > 1
                Repeater {
                    model: ["‹", (pill.position+1) + "/" + pill.sessions, "›"]
                    delegate: Rectangle {
                        required property string modelData
                        required property int index
                        width: index === 1 ? 42 : 28; height: 28; radius: 14
                        color: button.containsMouse ? "#26ffffff" : "transparent"
                        Mono { anchors.centerIn: parent; text: parent.modelData; font.pixelSize: parent.index === 1 ? 12 : 20 }
                        MouseArea {
                            id: button
                            anchors.fill: parent
                            enabled: parent.index !== 1 && !composer.busy
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: pill.switchBy(parent.index - 1)
                        }
                    }
                }
            }
        }
        Label {
            x: 0; y: 46; width: 350; height: 28
            text: pill.card?.title || ""
            font.pixelSize: 20; font.weight: Font.DemiBold
        }
        Mono { anchors.right: parent.right; y: 51; text: pill.measured ? pill.percent : ""; font.pixelSize: 16; color: pill.accent }
        Label {
            id: summary
            y: 80; width: parent.width
            maximumLineCount: pill.finished ? 7 : 3; wrapMode: Text.Wrap
            lineHeight: 1.1
            text: pill.card?.note || (pill.status === "ask" ? "Open " + pill.agentName + " to answer." : pill.status === "stopped" ? "Work stopped." : pill.status === "done" ? "Finished." : "Waiting for the first progress update…")
        }
        Rectangle {
            visible: !pill.planMenu
            y: pill.meterY; anchors.right: parent.right; width: parent.width * pill.reveal; height: 4; radius: 2; color: "#41ffffff"; clip: true
            Rectangle {
                id: meter
                height: 4; radius: 2
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: pill.secondary }
                    GradientStop { position: 1; color: pill.accent }
                }
                width: parent.width * (pill.measured ? pill.progress : 0.24)
                Behavior on width { NumberAnimation { duration: 410; easing.type: Easing.OutCubic } }
                NumberAnimation on x {
                    running: pill.visible && pill.expanded && !pill.measured && pill.status === "active"
                    from: -100; to: 420; duration: 1700; loops: Animation.Infinite
                    onStopped: meter.x = 0
                }
                visible: pill.measured || pill.status === "active"
            }
            Repeater {
                model: pill.measured && pill.card.total <= 20 ? pill.card.total - 1 : 0
                delegate: Rectangle {
                    required property int index
                    x: Math.round((index+1) * parent.width / pill.card.total) - 1
                    width: 2; height: 4; color: "#bb080810"
                }
            }
        }
        Column {
            visible: !pill.planMenu
            y: pill.meterY + 15; width: parent.width
            Repeater {
                model: pill.steps
                delegate: Row {
                    required property int index
                    required property string modelData
                    height: pill.rowHeight; width: 418
                    readonly property int offset: pill.firstStep + index - (pill.card?.count ?? 0)
                    readonly property bool complete: pill.card?.plan?.length ? offset < 0 : index < (pill.card?.milestones?.length ?? 0)
                    readonly property bool current: pill.card?.plan?.length ? offset === 0 : index === pill.steps.length-1
                    Label {
                        width: 24; height: 21
                        font.family: "Material Symbols Rounded"; font.pixelSize: 16
                        color: parent.complete ? "#67efb3" : parent.current ? pill.accent : pill.secondary
                        text: fontInfo.family !== font.family ? (parent.complete ? "✓" : parent.current ? "●" : "○")
                            : parent.complete ? "check_circle" : parent.current ? "adjust" : "circle"
                    }
                    Label { height: 21; width: 394; font.pixelSize: 13; text: parent.modelData }
                }
            }
        }
        Rectangle { visible: !pill.planMenu; y: parent.height - 37; width: parent.width; height: 1; color: "#36ffffff" }
        RowLayout {
            visible: !pill.planMenu
            y: parent.height - 33; width: parent.width; height: 27; spacing: 12
            Mono { Layout.fillWidth: true; text: pill.measured ? pill.card.count + " of " + pill.card.total + " steps" : pill.finished ? "FINISHED" : "LIVE ACTIVITY" }
            Mono { visible: !!pill.card?.agents; text: (pill.card?.agents ?? 0) + " agents" }
            Mono { visible: !!pill.card?.files; text: (pill.card?.files ?? 0) + " files" }
            Pulse {}
            Mono { color: pill.accent; text: (pill.card?.ops ?? 0) + " operations" }
        }
    }
    Composer {
        id: composer
        anchors.horizontalCenter: parent.horizontalCenter
        width: 418; y: details.height - 1
        card: pill.card
        accent: pill.accent
        demo: pill.demo
        opened: pill.expanded && pill.visible
        visible: !!card && !card.end && pill.height > details.height
        opacity: Math.min(1, (pill.height - details.height) / 56)
        onDismiss: pill.expanded = false
        onTypingChanged: if (!typing && !hover.hovered) close.restart()
        onBusyChanged: if (!busy && !hover.hovered) close.restart()
    }
}
