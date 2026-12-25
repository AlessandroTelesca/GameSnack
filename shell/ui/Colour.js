.pragma library

// Colours as the designs reckon with them: what can be read on what, and the
// accent which a picture gives. A colour here is anything with r, g and b from
// 0 to 1.

const white = { r: 1, g: 1, b: 1 };
const black = { r: 0, g: 0, b: 0 };

// As WCAG has them.
function luminance(colour) {
    const linear = c => c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
    return 0.2126 * linear(colour.r) + 0.7152 * linear(colour.g) + 0.0722 * linear(colour.b);
}

function contrast(one, other) {
    const a = luminance(one), b = luminance(other);
    return (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05);
}

// "over" with the opacity "alpha" on "under", as it is drawn.
function mix(over, under, alpha) {
    const part = c => over[c] * alpha + under[c] * (1 - alpha);
    return { r: part("r"), g: part("g"), b: part("b") };
}

// The least opacity with which "base" over whatever "behind" is keeps "ink"
// readable on it, 1 if none does.
function cover(base, behind, ink, ratio) {
    for (let step = 0; step < 100; step++)
        if (contrast(ink, mix(base, behind, step / 100)) >= ratio) return step / 100;
    return 1;
}

// Of the colours of a picture (QColors, each of about as much of it), the one
// which stands out most, made usable as an accent: of some strength, and light
// enough for dark ink on it and to be seen on a dark ground. {h, s, l}, or null
// for a picture which is grey or nearly so.
function accent(colours) {
    let best = null, most = 0.12;
    for (const colour of colours) {
        const s = colour.hslSaturation, l = colour.hslLightness;
        if (colour.hslHue < 0) continue;
        // How much colour there is in it, rather than near black or white.
        const score = s * (1 - Math.abs(2 * l - 1)) * (1 - 0.6 * Math.abs(l - 0.55));
        if (score <= most) continue;
        most = score;
        best = colour;
    }
    if (best === null) return null;
    const h = best.hslHue;
    const s = Math.max(0.6, Math.min(0.9, best.hslSaturation));
    let l = Math.max(0.6, Math.min(0.72, best.hslLightness));
    // Blue and violet are dark at any lightness.
    while (l < 0.9 && luminance(rgb(h, s, l)) < 0.34) l += 0.02;
    return { h: h, s: s, l: l };
}

// Of a hue, saturation and lightness.
function rgb(h, s, l) {
    const channel = n => {
        const k = (n + h * 12) % 12;
        return l - s * Math.min(l, 1 - l) * Math.max(-1, Math.min(k - 3, 9 - k, 1));
    };
    return { r: channel(0), g: channel(8), b: channel(4) };
}
