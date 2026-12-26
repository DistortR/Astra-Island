import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as C
import Quickshell
import Quickshell.Io

Item {
    id: box
    required property var card
    required property color accent
    required property bool opened
    required property bool demo
    readonly property var question: card?.questions?.[0] ?? null
    readonly property string destination: JSON.stringify([card?.id, card?.turn, question?.key, demo])
    readonly property bool typing: field.activeFocus
    readonly property bool planMenu: !!card?.planMenu
    readonly property string agentName: card?.agent === "claude" ? "Claude" : "Codex"
    // Claude chats outside tmux, and prompts Astra does not answer, stay in the terminal.
    readonly property bool readOnly: card?.control === false
    readonly property bool terminalOnly: readOnly || (card?.agent === "claude" && card.state === "ask" && !question)
    readonly property bool answering: !!question && !chatMode
    signal dismiss()
    property bool chatMode: false
    property bool confirmStop: false
    property string feedback: ""
    property string pending: ""
    property string sentTo: ""
    property bool failed: false
    property string acknowledged: ""
    property string sending: ""
    readonly property bool busy: action.running || pending !== ""
    implicitHeight: (answering ? 158 : 0) + 82
    onDestinationChanged: {
        field.clear()
        acknowledged = ""
        chatMode = false
        confirmStop = false
        feedback = ""
        field.focus = false
        choices.contentY = 0
    }
    onOpenedChanged: if (!opened) {
        confirmStop = false
        field.focus = false
    }

    function submit(stop) {
        if (busy || !opened || !card || card.end) return
        if (acknowledged === "stop" || (!stop && answering && acknowledged === "answer")) return
        if (stop && !confirmStop) {
            confirmStop = true
            feedback = ""
            cancelStop.restart()
            return
        }
        confirmStop = false
        const text = field.text.trim()
        if (!stop && !text) return
        sentTo = destination
        const kind = planMenu ? "plan" : stop ? "stop" : answering ? "answer" : "message"
        if (demo) {
            finish(true, "Demo only · " + (stop ? "Stop" : answering ? "Answer" : "Message") + " simulated")
            return
        }
        if (!card.turn || readOnly || (terminalOnly && !stop)) return
        if (planMenu && (stop || (!question.other && !question.options.includes(text)))) return
        sending = kind
        pending = JSON.stringify({agent:card.agent, thread:card.id, turn:card.turn, action:kind,
                                  key:question?.key, text:stop ? "" : text})
        feedback = ""
        action.running = true
    }
    function finish(ok, message) {
        pending = ""
        if (sentTo !== destination) return
        failed = !ok
        feedback = message
        if (ok) {
            field.clear()
            if (!demo && sending !== "message") acknowledged = sending
        }
        clearNotice.restart()
    }
    Timer { id: cancelStop; interval: 3500; onTriggered: box.confirmStop = false }
    Timer { id: clearNotice; interval: 4300; onTriggered: box.feedback = "" }
    Process {
        id: action
        command: ["/usr/bin/python3", "-B", Quickshell.shellPath("control.py")]
        stdinEnabled: true
        onStarted: write(box.pending + "\n")
        stdout: SplitParser {
            onRead: line => {
                const response = JSON.parse(line)
                box.finish(response.ok, response.message)
            }
        }
        onExited: if (box.pending) box.finish(false, "No confirmation. Check " + box.agentName + " before retrying.")
    }

    component Chip: C.Button {
        id: chip
        property color ink: box.accent
        implicitHeight: 34
        implicitWidth: caption.implicitWidth + 22
        padding: 0
        hoverEnabled: true
        opacity: enabled ? 1 : 0.48
        contentItem: Text {
            id: caption
            text: chip.text; textFormat: Text.PlainText
            font.family: "Adwaita Sans"; font.pixelSize: 13; font.weight: Font.DemiBold
            color: chip.ink
            verticalAlignment: Text.AlignVCenter
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
        }
        background: Rectangle {
            radius: 11
            color: Qt.alpha(chip.ink, chip.down ? 0.4 : chip.hovered ? 0.27 : 0.13)
            border.color: Qt.alpha(chip.ink, chip.visualFocus ? 1 : 0.26)
        }
        HoverHandler { cursorShape: Qt.PointingHandCursor }
    }
    Flickable {
        id: choices
        width: parent.width
        height: box.answering ? 148 : 0
        visible: box.answering
        clip: true
        contentWidth: width
        contentHeight: options.height
        boundsBehavior: Flickable.StopAtBounds
        C.ScrollBar.vertical: C.ScrollBar { policy: C.ScrollBar.AsNeeded }
        Column {
            id: options
            spacing: 5
            width: choices.width - 10
            Text {
                width: parent.width; color: "#ffffff"
                font.family: "Adwaita Sans"; font.pixelSize: 14; font.weight: Font.DemiBold
                wrapMode: Text.Wrap; textFormat: Text.PlainText
                text: box.question?.title ?? ""
            }
            Repeater {
                model: box.question?.options ?? []
                delegate: Chip {
                    required property string modelData
                    width: options.width
                    height: Math.max(31, contentItem.implicitHeight + 12)
                    leftPadding: 8; rightPadding: 8
                    text: modelData
                    enabled: field.enabled
                    ink: field.text === text ? "#6effbe" : box.accent
                    onClicked: {
                        field.text = text
                        field.forceActiveFocus()
                        box.confirmStop = false
                    }
                }
            }
        }
    }
    RowLayout {
        y: parent.height - 82
        width: parent.width; height: 39; spacing: 7
        C.TextField {
            id: field
            Layout.fillWidth: true; Layout.minimumWidth: 0; Layout.preferredHeight: 37
            readOnly: box.planMenu && !box.question?.other
            enabled: !box.busy && !box.terminalOnly && box.acknowledged !== "stop" && !(box.answering && box.acknowledged)
            maximumLength: 8000
            font.family: "Adwaita Sans"; font.pixelSize: 14
            color: "#ffffff"; leftPadding: 12; rightPadding: 8
            placeholderText: box.readOnly ? "Open this chat in tmux to reply here" : box.terminalOnly ? "Answer in the terminal" :
                box.question?.other ? box.question.other : box.planMenu ? "Select an option above…" : box.answering ? "Choose or type an answer…" : "Message this chat…"
            placeholderTextColor: "#b5bfca"
            selectionColor: "#69569e"
            background: Rectangle {
                radius: 12; color: "#66000000"
                border.color: field.activeFocus ? box.accent : "#50ffffff"
            }
            onTextEdited: { box.confirmStop = false; box.feedback = "" }
            onAccepted: box.submit(false)
            Keys.onEscapePressed: box.dismiss()
        }
        Chip {
            text: box.answering ? "Answer" : "Send"
            enabled: field.enabled && !!field.text.trim()
            onClicked: box.submit(false)
        }
        Chip {
            visible: !box.planMenu
            text: box.confirmStop ? "Confirm stop" : "■  Stop"
            ink: "#ff91a3"
            enabled: !box.busy && !box.readOnly && box.acknowledged !== "stop"
            onClicked: box.submit(true)
        }
    }
    RowLayout {
        y: parent.height - 40
        width: parent.width; height: 27
        Text {
            Layout.fillWidth: true; Layout.minimumWidth: 0
            font.family: "Adwaita Sans"; font.pixelSize: 12
            color: box.confirmStop || (box.failed && box.feedback) ? "#ff95a6" : box.feedback ? "#83edbb" : "#ccd2dc"
            textFormat: Text.PlainText; elide: Text.ElideRight
            text: box.busy ? "Contacting " + box.agentName + "…" : box.confirmStop ? "Stop the current turn?" :
                  box.feedback || (box.acknowledged === "stop" ? "Stop requested" : box.answering && box.acknowledged === "answer" ? "Answer sent" : box.demo ? "Preview · actions are simulated" :
                  box.answering ? "Review your answer before sending" : box.terminalOnly ? "Esc to close" : "Enter to send  ·  Esc to close")
        }
        Chip {
            // Claude pauses on its question, so there is no running turn to message.
            visible: !!box.question && !box.planMenu && card?.agent !== "claude"
            enabled: !box.busy && !field.text
            text: box.answering ? "Message instead" : "Back to question"
            implicitHeight: 25
            onClicked: box.chatMode = !box.chatMode
        }
    }
}
