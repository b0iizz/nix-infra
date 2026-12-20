// A line of a status menu (Menu): text that can be clicked and wraps,
// highlighted under the mouse. Status lines set `clickable: false`.
import QtQuick

Text {
    id: row

    signal clicked

    // highlighted: the connected network, the open adapter, ...
    property bool active: false
    property bool clickable: true

    width: parent.width
    height: implicitHeight + 8
    leftPadding: 8
    rightPadding: 8
    verticalAlignment: Text.AlignVCenter
    wrapMode: Text.Wrap
    color: active ? Theme.base0D : Theme.base05
    font.family: Theme.fontMonospace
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
        enabled: row.clickable
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: row.clicked()
    }
}
