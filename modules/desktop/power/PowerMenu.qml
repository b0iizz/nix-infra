// Shutdown menu: `quickshell ipc call powermenu toggle` opens it, click an
// action, or press Escape or click next to it. An action that needs `confirm`
// takes a second click.
import QtQuick
import Quickshell
import ShellData

Menu {
    id: root

    readonly property var actions: ShellData.powerActions

    target: "powermenu"
    menuWidth: 240

    Column {
        spacing: 4

        Repeater {
            model: root.actions

            Text {
                id: action

                required property var modelData

                property bool armed: false

                width: parent.width
                height: 32
                leftPadding: 8
                text: armed ? modelData.name + ": click again" : modelData.name
                verticalAlignment: Text.AlignVCenter
                color: armed ? Theme.base08 : Theme.base05
                font.family: Theme.fontSansSerif
                font.pointSize: Theme.sizePopups

                Rectangle {
                    anchors.fill: parent
                    z: -1
                    radius: Theme.radius / 2
                    color: Theme.base02
                    opacity: mouse.containsMouse ? 1 : 0

                    Behavior on opacity {
                        NumberAnimation {
                            duration: 100
                        }
                    }
                }

                MouseArea {
                    id: mouse

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onExited: action.armed = false
                    onClicked: {
                        if (action.modelData.confirm && !action.armed) {
                            action.armed = true;
                            return;
                        }
                        Quickshell.execDetached(action.modelData.exec);
                        root.shown = false;
                    }
                }
            }
        }
    }
}
