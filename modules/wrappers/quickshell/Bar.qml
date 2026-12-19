// One panel per screen. The items are the host's `desktop.bar.items`, in
// ShellData.bar as { name, position } sorted by order, each created from
// <name>.qml in this tree. They are created straight into the rows, not
// through a Loader, so that a hidden item takes no room.
import QtQuick
import QtQuick.Layouts
import Quickshell
import ShellData

Scope {
    component Items: RowLayout {
        id: row

        required property string position

        Component.onCompleted: {
            for (const item of ShellData.bar.filter(i => i.position === row.position)) {
                const c = Qt.createComponent(item.name + ".qml");
                if (c.status === Component.Ready)
                    c.createObject(row);
                else
                    console.error("bar item " + item.name + ": " + c.errorString());
            }
        }
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            required property var modelData

            screen: modelData
            anchors {
                top: true
                left: true
                right: true
            }
            implicitHeight: 32
            color: Qt.alpha(Theme.base00, Theme.opacityDesktop)

            Items {
                position: "left"
                anchors {
                    left: parent.left
                    leftMargin: 8
                    verticalCenter: parent.verticalCenter
                }
                spacing: 8
            }

            Items {
                position: "center"
                anchors.centerIn: parent
                spacing: 8
            }

            Items {
                position: "right"
                anchors {
                    right: parent.right
                    rightMargin: 8
                    verticalCenter: parent.verticalCenter
                }
                spacing: 14
            }
        }
    }
}
