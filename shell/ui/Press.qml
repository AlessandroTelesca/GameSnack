import QtQuick

// The pointer of a control. While GameSnack holds the keyboard it acts on the
// press: that takes the keyboard away, and Qt then cancels the click.
MouseArea {
    id: area

    property bool activateOnPress: false
    // Whether this press has activated already.
    property bool spent: false

    // Every press, before what it does.
    signal touched
    signal activated

    hoverEnabled: true
    onPressed: {
        spent = activateOnPress;
        touched();
        if (spent) activated();
    }
    onClicked: if (!spent) activated()
}
