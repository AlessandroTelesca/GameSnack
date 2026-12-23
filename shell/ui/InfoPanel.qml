import QtQuick
import QtQuick.Effects
import "Format.js" as Format

// The logo or title of a game and one line of facts, standing on the bottom edge.
Item {
    id: panel

    property var game: null
    property bool favorite: false
    // The most room a logo may take.
    property real logoWidth
    property real logoHeight
    property int titleSize
    property int factSize

    readonly property bool usesLogo: logo.source != "" && logo.status !== Image.Error
    readonly property alias title: title.text
    readonly property alias facts: facts.text
    // As drawn, without the transparent padding of its file.
    readonly property size logoSize: Qt.size(logoBox.width, logoBox.height)
    // Height of what is drawn, up from the bottom edge.
    readonly property alias used: column.height

    // Where in the logo there is anything to see, as fractions of it, and the
    // file this was measured on.
    property rect crop: Qt.rect(0, 0, 1, 1)
    property string measured: ""
    readonly property bool trimmed: logo.status === Image.Ready && measured === String(logo.source)

    // The canvas needs its own copy of the file, read at the canvas's pace.
    function measure(): void {
        // Not "trimmed", which may not have caught up with the status yet.
        if (logo.status !== Image.Ready || measured === String(logo.source)) return;
        // What was still being read for another game is let go.
        if (probe.wanted !== "" && probe.wanted !== String(logo.source)) probe.unloadImage(probe.wanted);
        probe.wanted = String(logo.source);
        if (probe.isImageLoaded(probe.wanted)) probe.requestPaint();
        else probe.loadImage(probe.wanted);
        // Should none of that happen, the logo is shown as it is.
        giveUp.restart();
    }

    function found(rect: rect): void {
        giveUp.stop();
        crop = rect;
        measured = String(logo.source);
    }

    Timer {
        id: giveUp
        interval: 1000
        onTriggered: if (logo.status === Image.Ready) panel.found(Qt.rect(0, 0, 1, 1))
    }

    // Never seen: looks for the bounds of what is not transparent, once per logo
    // and on a small copy of it.
    Canvas {
        id: probe

        property string wanted: ""

        width: 256
        height: 256
        opacity: 0
        onImageLoaded: requestPaint()
        onPaint: {
            if (logo.status !== Image.Ready || panel.measured === wanted || String(logo.source) !== wanted
                    || !(isImageLoaded(wanted) || isImageError(wanted)))
                return;
            let bounds = Qt.rect(0, 0, 1, 1);
            try {
                const context = getContext("2d");
                context.reset();
                // Under a scaled output getImageData reads device pixels,
                // whatever size it reports: see how many go to one unit here.
                context.fillRect(0, 0, 64, 1);
                const line = context.getImageData(0, 0, width, 1).data;
                let filled = 0;
                while (filled < width && line[filled * 4 + 3] > 127) filled++;
                const ratio = Math.max(1, filled / 64);
                context.reset();
                const scale = Math.min(width / logo.implicitWidth, height / logo.implicitHeight) / ratio;
                context.drawImage(wanted, 0, 0, logo.implicitWidth * scale, logo.implicitHeight * scale);
                const image = context.getImageData(0, 0, width, height);
                // What the drawn logo measures in the pixels read.
                const across = logo.implicitWidth * scale * ratio;
                const down = logo.implicitHeight * scale * ratio;
                let left = image.width, top = image.height, right = -1, bottom = -1;
                for (let y = 0; y < Math.min(image.height, Math.ceil(down)); y++) {
                    for (let x = 0; x < Math.min(image.width, Math.ceil(across)); x++) {
                        if (image.data[(y * image.width + x) * 4 + 3] <= 8) continue;
                        left = Math.min(left, x);
                        right = Math.max(right, x);
                        top = Math.min(top, y);
                        bottom = y;
                    }
                }
                if (right >= 0)
                    bounds = Qt.rect(left / across, top / down, Math.min(1, (right + 1) / across) - left / across,
                                     Math.min(1, (bottom + 1) / down) - top / down);
            } catch (error) {
                console.warn("gamesnack: cannot trim the logo: " + error);
            }
            unloadImage(wanted);
            panel.found(bounds);
        }
    }

    // Appears rather than jumps when another game is shown.
    property string shownId: ""
    onGameChanged: {
        const id = game?.id ?? "";
        if (id === shownId) return;
        shownId = id;
        appear.restart();
    }

    NumberAnimation {
        id: appear
        target: column
        property: "opacity"
        from: 0
        to: 1
        duration: Theme.fade
    }

    Column {
        id: column
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        width: parent.width
        spacing: Math.round(panel.factSize * 1.3)

        layer.enabled: true
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: "black"
            shadowOpacity: 0.85
            shadowBlur: 0.6
            shadowVerticalOffset: 2
        }

        // The logo, cut down to its bounds. Wide and tall ones get about the
        // same area, and a small one is not blown up much.
        Item {
            id: logoBox

            readonly property real sourceWidth: panel.trimmed ? logo.implicitWidth * panel.crop.width : 0
            readonly property real sourceHeight: panel.trimmed ? logo.implicitHeight * panel.crop.height : 0
            readonly property real factor: sourceWidth > 0 && sourceHeight > 0
                ? Math.min(panel.logoWidth / sourceWidth, panel.logoHeight / sourceHeight,
                           Math.sqrt(panel.logoWidth * panel.logoHeight * 0.5 / (sourceWidth * sourceHeight)), 2)
                : 0

            visible: panel.usesLogo
            width: Math.round(sourceWidth * factor)
            height: Math.round(sourceHeight * factor)
            clip: true

            Image {
                id: logo
                x: Math.round(-panel.crop.x * width)
                y: Math.round(-panel.crop.y * height)
                width: implicitWidth * logoBox.factor
                height: implicitHeight * logoBox.factor
                source: panel.logoHeight > 0 ? Format.fileUrl(panel.game?.logo) : ""
                // Twice the room, for a picture that is mostly padding.
                sourceSize.width: Math.ceil(2 * panel.logoWidth * Screen.devicePixelRatio)
                asynchronous: true
                onStatusChanged: panel.measure()
                onSourceChanged: panel.measure()
            }
        }

        Text {
            id: title
            visible: panel.game !== null && !panel.usesLogo
            width: parent.width
            text: panel.game?.title ?? ""
            textFormat: Text.PlainText
            color: Theme.text
            font.family: Theme.font
            font.pixelSize: panel.titleSize
            font.weight: Font.Bold
            font.letterSpacing: -panel.titleSize * 0.015
            lineHeight: 0.95
            wrapMode: Text.Wrap
            maximumLineCount: 3
            elide: Text.ElideRight
        }

        Row {
            id: factRow
            visible: star.visible || facts.text !== ""
            width: parent.width
            spacing: Math.round(panel.factSize * 0.45)

            // The mark of a favorite.
            Icon {
                id: star
                anchors.verticalCenter: parent.verticalCenter
                visible: panel.favorite
                name: "star"
                color: Theme.accent
                size: Math.round(panel.factSize * 1.05)
            }

            Text {
                id: facts
                width: factRow.width - (star.visible ? star.width + factRow.spacing : 0)
                text: Format.facts(panel.game, new Date()) || (panel.favorite ? "Favorite" : "")
                textFormat: Text.PlainText
                color: Theme.text
                font.family: Theme.font
                font.pixelSize: panel.factSize
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
        }
    }
}
