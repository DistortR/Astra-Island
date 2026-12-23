import QtQuick
import Quickshell.Io

Item {
    id: spark
    required property string status
    required property int operations
    required property color accent
    readonly property bool working: visible && status === "active"
    onOperationsChanged: if (working && operations > 0 && !tilt.running) tilt.start()

    // Tint the installed Codex mask once so the renderer only transforms a texture.
    FileView {
        id: asset
        printErrors: false
        Component.onCompleted: path = "/usr/share/omarchy/shell/plugins/agents/assets/codex.svg"
        onLoaded: {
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
        Image {
            id: logo
            anchors.fill: parent
            sourceSize: Qt.size(96, 96)
            mipmap: true
            Text {
                visible: logo.status !== Image.Ready
                anchors.centerIn: parent
                text: ">_"
                font.family: "monospace"
                font.bold: true
                font.pixelSize: 17
                color: spark.accent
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
