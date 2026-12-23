// Test helper, never part of GameSnack: a normal window that logs the keys and
// clicks it gets.
import QtQuick
import Quickshell

ShellRoot {
    id: root

    property string typed: ""

    FloatingWindow {
        title: "gamesnack-test-probe"
        implicitWidth: 300
        implicitHeight: 200
        color: "#203040"

        Item {
            anchors.fill: parent
            focus: true
            Keys.onPressed: event => {
                const names = {
                    [Qt.Key_Left]: "<Left>",
                    [Qt.Key_Right]: "<Right>",
                    [Qt.Key_Return]: "<Return>",
                    [Qt.Key_Escape]: "<Escape>"
                };
                root.typed += names[event.key] ?? event.text;
                console.info("probe: text " + root.typed + " .");
            }

            MouseArea {
                anchors.fill: parent
                onClicked: console.info("probe: click")
            }
        }
    }
}
