#include "padlogic.h"

#include <stdlib.h>

static uint16_t bit(enum pad_key key)
{
    return (uint16_t)(1U << key);
}

const char *pad_key_name(enum pad_key key)
{
    static const char *const names[PAD_KEYS] = {
        "up", "down", "left", "right", "a", "b", "x", "y", "lb", "rb", "start", "back", "guide",
    };
    return names[key];
}

void pad_init(struct pad_state *pad, uint64_t now, pad_sink *sink, void *context)
{
    *pad = (struct pad_state){
        .sink = sink,
        .context = context,
        .settle_until = now + PAD_SETTLE,
        .repeat_key = PAD_NONE,
        .stick = PAD_NONE,
    };
}

static void repeat_start(struct pad_state *pad, enum pad_key key, uint64_t now)
{
    pad->repeat_key = key;
    pad->repeat_at = now + PAD_REPEAT_DELAY;
    pad->repeats = 0;
}

// Tells the sink what has changed. The D-pad and the stick are one control.
static void update(struct pad_state *pad, uint64_t now)
{
    uint16_t pressed = pad->held & (uint16_t)~pad->blocked;
    if (pad->stick != PAD_NONE)
        pressed |= bit(pad->stick);

    const uint16_t gone = pad->reported & (uint16_t)~pressed;
    const uint16_t come = pressed & (uint16_t)~pad->reported;
    pad->reported = pressed;

    for (int key = 0; key < PAD_KEYS; key++)
        if (gone & bit(key))
            pad->sink(pad->context, PAD_RELEASE, key);
    for (int key = 0; key < PAD_KEYS; key++) {
        if (!(come & bit(key)))
            continue;
        pad->sink(pad->context, PAD_PRESS, key);
        if (key <= PAD_RIGHT)
            repeat_start(pad, key, now);
    }

    // Only the direction pressed last repeats; when it is let go, one that is
    // still held takes over after the delay.
    if (pad->repeat_key != PAD_NONE && !(pressed & bit(pad->repeat_key))) {
        pad->repeat_key = PAD_NONE;
        for (int key = PAD_UP; key <= PAD_RIGHT; key++) {
            if (pressed & bit(key)) {
                repeat_start(pad, key, now);
                break;
            }
        }
    }
}

void pad_button(struct pad_state *pad, enum pad_key key, bool down, uint64_t now)
{
    if (down) {
        pad->held |= bit(key);
        if (now < pad->settle_until)
            pad->blocked |= bit(key);
    } else {
        pad->held &= (uint16_t)~bit(key);
        pad->blocked &= (uint16_t)~bit(key);
    }
    update(pad, now);
}

static enum pad_key stick_direction(enum pad_key current, int x, int y)
{
    if (current != PAD_NONE) {
        const bool horizontal = current == PAD_LEFT || current == PAD_RIGHT;
        const bool negative = current == PAD_LEFT || current == PAD_UP;
        const int along = (negative ? -1 : 1) * (horizontal ? x : y);
        const int across = abs(horizontal ? y : x);
        if (along >= PAD_STICK_OFF &&
            !(across >= PAD_STICK_ON && across > along + PAD_STICK_MARGIN))
            return current;
    }
    const int ax = abs(x);
    const int ay = abs(y);
    if (ax < PAD_STICK_ON && ay < PAD_STICK_ON)
        return PAD_NONE;
    if (ax >= ay)
        return x < 0 ? PAD_LEFT : PAD_RIGHT;
    return y < 0 ? PAD_UP : PAD_DOWN;
}

void pad_stick(struct pad_state *pad, int x, int y, uint64_t now)
{
    const bool centred = abs(x) < PAD_STICK_OFF && abs(y) < PAD_STICK_OFF;
    if (now < pad->settle_until && !centred) {
        pad->stick_blocked = true;
        pad->stick = PAD_NONE;
    } else if (centred) {
        pad->stick_blocked = false;
        pad->stick = PAD_NONE;
    } else if (!pad->stick_blocked) {
        pad->stick = stick_direction(pad->stick, x, y);
    }
    update(pad, now);
}

void pad_tick(struct pad_state *pad, uint64_t now)
{
    if (pad->repeat_key == PAD_NONE || now < pad->repeat_at)
        return;
    pad->sink(pad->context, PAD_REPEAT, pad->repeat_key);
    pad->repeats++;
    const uint64_t interval =
        pad->repeats < PAD_REPEAT_FAST_AFTER ? PAD_REPEAT_INTERVAL : PAD_REPEAT_FAST_INTERVAL;
    pad->repeat_at += interval;
    // After a stall, no burst of the missed ones.
    if (pad->repeat_at <= now)
        pad->repeat_at = now + interval;
}

void pad_remove(struct pad_state *pad)
{
    pad->held = 0;
    pad->blocked = 0;
    pad->stick = PAD_NONE;
    update(pad, 0);
}
