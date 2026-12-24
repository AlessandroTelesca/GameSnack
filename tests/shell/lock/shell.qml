// Test helper, never part of GameSnack: a real session lock (ext-session-lock),
// without any password. Run only inside a nested niri. It unlocks over IPC.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    WlSessionLock {
        id: lock
        locked: true
        onSecureChanged: if (secure) console.info("lock: locked")

        WlSessionLockSurface {
            color: "#101010"

            Item {
                anchors.fill: parent
                focus: true
                Keys.onPressed: event => console.info("lock: key " + event.key)
            }
        }
    }

    IpcHandler {
        target: "lock"

        function unlock(): void {
            lock.locked = false;
            console.info("lock: unlocked");
        }
    }
}
