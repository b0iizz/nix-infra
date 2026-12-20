// One floating, rounded panel per screen. The items are the host's `desktop.bar.items`, in
// ShellData.bar as { name, position } sorted by order, each created from
// <name>.qml in this tree. They are created straight into the rows, not
// through a Loader, so that a hidden item takes no room.
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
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

        // floats one gap off the screen's edges, as windows do (theme.geometry)
        PanelWindow {
            required property var modelData

            screen: modelData
            anchors {
                top: true
                left: true
                right: true
            }
            margins {
                top: Theme.gap // qmllint disable missing-property
                left: Theme.gap // qmllint disable missing-property
                right: Theme.gap // qmllint disable missing-property
            }
            // niri's layer rule gives this namespace its shadow (modules/desktop/niri)
            WlrLayershell.namespace: "quickshell-bar"
            implicitHeight: Theme.barHeight
            color: "transparent"

            Rectangle {
                anchors.fill: parent
                radius: Theme.radius
                color: Qt.alpha(Theme.base00, Theme.opacityDesktop)
                border.color: Theme.base02
                border.width: 1

                Items {
                    position: "left"
                    anchors {
                        left: parent.left
                        leftMargin: Theme.pad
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
                        rightMargin: Theme.pad
                        verticalCenter: parent.verticalCenter
                    }
                    spacing: 14
                }
            }
        }
    }
}
