// Bar item registered by the niri wrapper: the workspaces niri has right now
// (they come and go) as dots, the focused one a wide pill, click to switch. niri has
// no Quickshell module, so this follows `niri msg event-stream` and reads
// `niri msg workspaces` whenever a workspace event arrives. Only shown inside
// niri (NIRI_SOCKET is set by niri itself).
import QtQuick
import Quickshell
import Quickshell.Io

Row {
    id: root

    readonly property bool active: !!Quickshell.env("NIRI_SOCKET")
    property var workspaces: []

    visible: active
    spacing: 6

    Process {
        running: root.active
        command: ["niri", "msg", "--json", "event-stream"]
        stdout: SplitParser {
            onRead: line => {
                if (line.startsWith('{"Workspace'))
                    list.running = true;
            }
        }
    }

    Process {
        id: list

        command: ["niri", "msg", "--json", "workspaces"]
        stdout: StdioCollector {
            onStreamFinished: root.workspaces = JSON.parse(text).sort((a, b) => a.output === b.output ? a.idx - b.idx : a.output < b.output ? -1 : 1)
        }
    }

    // the stream may start with the state before anyone listens
    Component.onCompleted: if (active)
        list.running = true

    Repeater {
        model: root.workspaces

        // a dot per workspace, the focused one a wide pill; a named one shows its name
        Rectangle {
            id: pill

            required property var modelData

            anchors.verticalCenter: parent.verticalCenter
            width: label.visible ? label.implicitWidth + 12 : modelData.is_focused ? 24 : 8
            height: label.visible ? label.implicitHeight + 2 : 8
            radius: height / 2
            // urgent, focused, shown on another monitor, other
            color: modelData.is_urgent ? Theme.base08 : modelData.is_focused ? Theme.base0D : modelData.is_active ? Theme.base05 : Theme.base03

            Behavior on width {
                NumberAnimation {
                    duration: 150
                    easing.type: Easing.OutCubic
                }
            }
            Behavior on color {
                ColorAnimation {
                    duration: 150
                }
            }

            Text {
                id: label

                anchors.centerIn: parent
                visible: !!pill.modelData.name
                text: pill.modelData.name ?? ""
                color: Theme.base00
                font.family: Theme.fontMonospace
                font.pointSize: Theme.sizeDesktop - 1
            }

            MouseArea {
                anchors.fill: parent
                // a dot is small: the click area reaches a bit around it
                anchors.margins: -4
                cursorShape: Qt.PointingHandCursor
                onClicked: Quickshell.execDetached(["niri", "msg", "action", "focus-workspace", String(pill.modelData.idx)])
            }
        }
    }
}
