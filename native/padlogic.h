// What gamesnack-pad makes of the buttons and the left stick of one gamepad:
// presses, releases and repeats. No SDL, and the time is passed in, so that the
// tests need not wait. All times are in milliseconds.
#ifndef GAMESNACK_PADLOGIC_H
#define GAMESNACK_PADLOGIC_H

#include <stdbool.h>
#include <stdint.h>

// The directions are first.
enum pad_key {
    PAD_UP,
    PAD_DOWN,
    PAD_LEFT,
    PAD_RIGHT,
    PAD_A,
    PAD_B,
    PAD_X,
    PAD_Y,
    PAD_LB,
    PAD_RB,
    PAD_START,
    PAD_BACK,
    PAD_GUIDE,
    PAD_KEYS,
    PAD_NONE = -1,
};

enum pad_action { PAD_PRESS, PAD_REPEAT, PAD_RELEASE };

// Stick deflection, of 32767: a direction starts at ON (0.55), ends below OFF
// (0.40), and gives way to the other axis only when that one leads by MARGIN
// (0.15), so that a stick held diagonally does not flicker.
enum { PAD_STICK_ON = 18022, PAD_STICK_OFF = 13107, PAD_STICK_MARGIN = 4915 };

enum {
    PAD_REPEAT_DELAY = 400,
    PAD_REPEAT_INTERVAL = 120,
    PAD_REPEAT_FAST_AFTER = 10, // repeats
    PAD_REPEAT_FAST_INTERVAL = 80,
    // A driver may deliver what is held only with its first report, shortly
    // after the pad was opened.
    PAD_SETTLE = 100,
};

typedef void pad_sink(void *context, enum pad_action action, enum pad_key key);

struct pad_state {
    pad_sink *sink;
    void *context;
    uint64_t settle_until;
    uint64_t repeat_at;
    unsigned repeats;
    enum pad_key repeat_key;
    enum pad_key stick;
    bool stick_blocked;
    uint16_t held;     // buttons that are down on the device
    uint16_t blocked;  // of those, held since the pad was opened
    uint16_t reported; // pressed and not yet released, towards the sink
};

// For a pad just opened. What is reported as held or deflected within
// PAD_SETTLE is ignored until it has been let go.
void pad_init(struct pad_state *pad, uint64_t now, pad_sink *sink, void *context);
void pad_button(struct pad_state *pad, enum pad_key key, bool down, uint64_t now);
// The left stick, -32768 to 32767, right and down positive.
void pad_stick(struct pad_state *pad, int x, int y, uint64_t now);
void pad_tick(struct pad_state *pad, uint64_t now);
// Releases what is pressed.
void pad_remove(struct pad_state *pad);
const char *pad_key_name(enum pad_key key);

#endif
