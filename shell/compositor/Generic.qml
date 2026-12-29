import QtQuick

// A compositor GameSnack has no adapter for. Nothing is known about it and
// nothing asked of it, so all of Adapter's defaults hold: no automatic mode and
// no gamepad. Drawing, the mouse, starting games and "gamesnack nav" work, the
// latter as far as the compositor gives a newly mapped surface on the bottom
// layer the keyboard. The mode ends when the keys are taken away.
Adapter {
    Component.onCompleted: console.info("gamesnack: no support for this compositor: no automatic "
        + "navigation and no gamepad")
}
