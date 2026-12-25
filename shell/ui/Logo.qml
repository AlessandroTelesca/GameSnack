import QtQuick
import QtQuick.Effects

// The logo of a game, cut down to what there is to see of it. A logo made for a
// light background has its black parts made light here, and where the design is
// light, one made for a dark background its near-white parts dark.
Item {
    id: root

    property alias source: picture.source
    // The most room it may take.
    property real maxWidth
    property real maxHeight

    readonly property bool usable: picture.source != "" && picture.status !== Image.Error

    // Where in the file there is anything to see, as fractions of it, whether
    // parts of it are to be given the colour of the text, and what this was
    // measured on: the file, and for which ground.
    property rect crop: Qt.rect(0, 0, 1, 1)
    property bool lift: false
    property string measured: ""
    readonly property bool pale: Theme.style.light
    readonly property bool trimmed: picture.status === Image.Ready && measured === key(String(picture.source))
    onPaleChanged: measure()

    // Wide and tall ones get about the same area, and a small one is not blown
    // up much.
    readonly property real sourceWidth: trimmed ? picture.implicitWidth * crop.width : 0
    readonly property real sourceHeight: trimmed ? picture.implicitHeight * crop.height : 0
    readonly property real factor: sourceWidth > 0 && sourceHeight > 0
        ? Math.min(maxWidth / sourceWidth, maxHeight / sourceHeight,
                   Math.sqrt(maxWidth * maxHeight * 0.5 / (sourceWidth * sourceHeight)), 2)
        : 0

    width: Math.round(sourceWidth * factor)
    height: Math.round(sourceHeight * factor)

    function key(url: string): string {
        return pale ? url + " on light" : url;
    }

    // The canvas needs its own copy of the file, read at the canvas's pace.
    function measure(): void {
        // Not "trimmed", which may not have caught up with the status yet.
        if (picture.status !== Image.Ready || measured === key(String(picture.source))) return;
        // What was still being read for another game is let go.
        if (probe.wanted !== "" && probe.wanted !== String(picture.source)) probe.unloadImage(probe.wanted);
        probe.wanted = String(picture.source);
        if (!probe.isImageLoaded(probe.wanted)) probe.loadImage(probe.wanted);
        // One which was read before may be there at once, and say nothing.
        if (probe.isImageLoaded(probe.wanted)) probe.requestPaint();
        // Should none of that happen, the logo is shown as it is.
        giveUp.restart();
    }

    function found(rect: rect, dark: bool): void {
        giveUp.stop();
        crop = rect;
        lift = dark;
        measured = key(String(picture.source));
    }

    Timer {
        id: giveUp
        interval: 1000
        onTriggered: if (picture.status === Image.Ready) root.found(Qt.rect(0, 0, 1, 1), false)
    }

    // Never seen: looks for the bounds of what is not transparent, and for parts
    // too dark to be seen, once per logo and on a small copy of it. Of such parts
    // it is left holding the shape.
    Canvas {
        id: probe

        property string wanted: ""

        width: 256
        height: 256
        opacity: 0
        onImageLoaded: requestPaint()
        onPaint: {
            if (picture.status !== Image.Ready || root.measured === root.key(wanted) || String(picture.source) !== wanted
                    || !(isImageLoaded(wanted) || isImageError(wanted)))
                return;
            let bounds = Qt.rect(0, 0, 1, 1);
            let dark = false;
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
                const scale = Math.min(width / picture.implicitWidth, height / picture.implicitHeight) / ratio;
                context.drawImage(wanted, 0, 0, picture.implicitWidth * scale, picture.implicitHeight * scale);
                const image = context.getImageData(0, 0, width, height);
                // What the drawn logo measures in the pixels read.
                const across = picture.implicitWidth * scale * ratio;
                const down = picture.implicitHeight * scale * ratio;
                const columns = Math.min(image.width, Math.ceil(across));
                const rows = Math.min(image.height, Math.ceil(down));
                let left = image.width, top = image.height, right = -1, bottom = -1;
                for (let y = 0; y < rows; y++) {
                    for (let x = 0; x < columns; x++) {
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
                const lost = darkParts(image, columns, rows);
                context.reset();
                if (lost) {
                    dark = true;
                    // Stretched over the whole canvas, as the mask is over the logo.
                    context.scale(width / across, height / down);
                    context.fillStyle = "black";
                    for (let y = 0; y < rows; y++) {
                        for (let x = 0, from = -1; x <= columns; x++) {
                            const inside = x < columns && lost[y * columns + x] === 1;
                            if (inside && from < 0) from = x;
                            if (inside || from < 0) continue;
                            context.fillRect(from, y, x - from, 1);
                            from = -1;
                        }
                    }
                }
            } catch (error) {
                console.warn("gamesnack: cannot look at the logo: " + error);
            }
            unloadImage(wanted);
            root.found(bounds, dark);
        }

        // The parts of the logo which the background swallows, with a margin
        // for their soft edges: 1 for each of their pixels, or null if there is
        // next to nothing of them. A part is what hangs together. On a dark
        // ground it is lost when next to all of it is nearly black or a dark
        // grey or navy, on a light one when it is white, cream or a pale grey.
        // Outlines and shadows hang together with something which shows the
        // shape, and colours are left as they are.
        function darkParts(image: var, columns: int, rows: int): var {
            const data = image.data;
            const linear = [];
            for (let i = 0; i < 256; i++)
                linear.push(i <= 10 ? i / 3294.6 : Math.pow((i + 14.025) / 269.025, 2.4));
            // 0: nothing there, 1: to be seen, 2: like the ground.
            const pale = root.pale;
            const kind = new Uint8Array(columns * rows);
            let there = 0, dim = 0;
            for (let y = 0; y < rows; y++) {
                for (let x = 0; x < columns; x++) {
                    const at = (y * image.width + x) * 4;
                    if (data[at + 3] < 128) continue;
                    const r = data[at], g = data[at + 1], b = data[at + 2];
                    // Under 2:1 against the background, and of little colour.
                    const light = 0.2126 * linear[r] + 0.7152 * linear[g] + 0.0722 * linear[b];
                    kind[y * columns + x] = (pale ? light > 0.45 : light < 0.07)
                        && Math.max(r, g, b) - Math.min(r, g, b) < 100 ? 2 : 1;
                    there++;
                    if (kind[y * columns + x] === 2) dim++;
                }
            }
            // The common case: not enough that is dark, whatever it hangs on.
            if (dim === 0 || dim < 0.02 * there) return null;
            const seen = new Uint8Array(columns * rows);
            const lost = new Uint8Array(columns * rows);
            const part = new Int32Array(columns * rows);
            let gone = 0;
            for (let start = 0; start < kind.length; start++) {
                if (kind[start] === 0 || seen[start]) continue;
                seen[start] = 1;
                part[0] = start;
                let size = 1, dark = 0;
                for (let next = 0; next < size; next++) {
                    const x = part[next] % columns, y = (part[next] - x) / columns;
                    if (kind[part[next]] === 2) dark++;
                    for (let j = Math.max(0, y - 1); j <= Math.min(rows - 1, y + 1); j++) {
                        for (let i = Math.max(0, x - 1); i <= Math.min(columns - 1, x + 1); i++) {
                            const to = j * columns + i;
                            if (kind[to] === 0 || seen[to]) continue;
                            seen[to] = 1;
                            part[size++] = to;
                        }
                    }
                }
                if (dark < 0.85 * size) continue;
                gone += size;
                for (let i = 0; i < size; i++) lost[part[i]] = 1;
            }
            // A speck or two is not worth changing a logo for.
            if (gone === 0 || gone < 0.02 * there) return null;
            for (let grown = 0; grown < 2; grown++) {
                const before = lost.slice();
                for (let y = 0; y < rows; y++) {
                    for (let x = 0; x < columns; x++) {
                        const at = y * columns + x;
                        if (kind[at] !== 0 || before[at]) continue;
                        if ((x > 0 && before[at - 1]) || (x + 1 < columns && before[at + 1])
                                || (y > 0 && before[at - columns]) || (y + 1 < rows && before[at + columns]))
                            lost[at] = 1;
                    }
                }
            }
            return lost;
        }
    }

    Item {
        anchors.fill: parent
        clip: true

        Image {
            id: picture
            x: Math.round(-root.crop.x * width)
            y: Math.round(-root.crop.y * height)
            width: implicitWidth * root.factor
            height: implicitHeight * root.factor
            // Twice the room, for a picture that is mostly padding.
            sourceSize.width: Math.ceil(2 * root.maxWidth * Screen.devicePixelRatio)
            asynchronous: true
            onStatusChanged: root.measure()
            onSourceChanged: root.measure()
        }

        // The lost parts once more, in the colour of the text.
        MultiEffect {
            x: picture.x
            y: picture.y
            width: picture.width
            height: picture.height
            visible: root.trimmed && root.lift
            source: picture
            autoPaddingEnabled: false
            // Dark parts are made white first; the near-white ones of a light
            // ground are not, as that is added after the colour and would
            // leave them white.
            brightness: root.pale ? 0 : 1
            colorization: 1
            colorizationColor: Theme.text
            maskEnabled: true
            maskSource: probe
            maskThresholdMin: 0.5
        }
    }
}
