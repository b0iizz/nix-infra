// Frame of the launcher and the menus (network, wifi, bluetooth, drives, power,
// wallpaper): a rounded box in the middle of the dimmed screen, opened with
// `quickshell ipc call <target> toggle` (the bar item's click) and closed
// with Escape, a click next to it or `shown = false`. It fades in and out.
// The child is its content and exists only while the menu is open.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

Scope {
    id: root

    required property string target
    default property Component body
    property bool shown: false
    property int menuWidth: 420
    // the window outlives `shown` by the fade-out
    property bool open: false

    onShownChanged: {
        if (shown)
            open = true;
        else
            closer.restart();
    }

    Timer {
        id: closer

        interval: 160
        onTriggered: root.open = root.shown
    }

    IpcHandler {
        target: root.target

        function toggle(): void {
            root.shown = !root.shown;
        }
    }

    component Fade: NumberAnimation {
        duration: 140
        easing.type: Easing.OutCubic
    }

    LazyLoader {
        active: root.open

        // the whole screen, so that the click next to the menu reaches it
        PanelWindow {
            id: window

            // false for the first frame, so that opening fades in too
            property bool ready: false
            readonly property bool faded: root.shown && ready

            Component.onCompleted: ready = true

            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            // while it fades out, the keyboard is the windows' again
            WlrLayershell.keyboardFocus: root.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            color: "transparent"

            Rectangle {
                anchors.fill: parent
                color: Qt.alpha(Theme.base00, 0.35)
                opacity: window.faded ? 1 : 0

                Behavior on opacity {
                    Fade {}
                }

                MouseArea {
                    anchors.fill: parent
                    enabled: root.shown
                    acceptedButtons: Qt.AllButtons
                    onClicked: root.shown = false
                }
            }

            Rectangle {
                anchors.centerIn: parent
                width: root.menuWidth
                height: content.implicitHeight + 2 * Theme.gap
                radius: Theme.radius
                color: Qt.alpha(Theme.base00, Theme.opacityPopups)
                border.color: Theme.base02
                border.width: 1
                opacity: window.faded ? 1 : 0
                scale: window.faded ? 1 : 0.96

                Behavior on opacity {
                    Fade {}
                }
                Behavior on scale {
                    Fade {}
                }

                // a click on the menu itself does not close it
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.AllButtons
                }

                FocusScope {
                    anchors.fill: parent
                    focus: true
                    Keys.onEscapePressed: root.shown = false

                    Loader {
                        id: content

                        anchors.fill: parent
                        anchors.margins: Theme.gap
                        // a child with `focus: true` (the launcher's input) gets the keys
                        focus: true
                        sourceComponent: root.body
                    }
                }
            }
        }
    }
}
