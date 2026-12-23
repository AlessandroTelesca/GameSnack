// The logic of gamesnack-pad with a clock of its own. No SDL.

#include "../../native/padlogic.h"

#include <stdio.h>
#include <string.h>

static char got[4096];
static int fails;
static uint64_t now;
static struct pad_state pad;

static void sink(void *context, enum pad_action action, enum pad_key key)
{
    static const char mark[] = "+*-"; // press, repeat, release
    (void)context;
    const size_t length = strlen(got);
    snprintf(got + length, sizeof(got) - length, "%c%s ", mark[action], pad_key_name(key));
}

static void expect_at(int line, const char *expected)
{
    if (strcmp(got, expected) != 0) {
        printf("FAILED: line %d: expected '%s', got '%s'\n", line, expected, got);
        fails = 1;
    }
    got[0] = '\0';
}
#define expect(expected) expect_at(__LINE__, expected)

static void fresh(void)
{
    now = 1000;
    pad_init(&pad, now, sink, NULL);
    now += PAD_SETTLE;
    got[0] = '\0';
}

static void key(enum pad_key k, bool down)
{
    pad_button(&pad, k, down, now);
}

static void stick(double x, double y)
{
    pad_stick(&pad, (int)(x * 32767), (int)(y * 32767), now);
}

static void wait_until(uint64_t milliseconds)
{
    for (uint64_t i = 0; i < milliseconds; i++)
        pad_tick(&pad, ++now);
}

static void test_buttons(void)
{
    static const char *const names[PAD_KEYS] = {"up", "down", "left",  "right", "a",    "b",    "x",
                                                "y",  "lb",   "rb",    "start", "back", "guide"};
    fresh();
    for (int k = 0; k < PAD_KEYS; k++) {
        char expected[32];
        key(k, true);
        key(k, true); // no second press
        snprintf(expected, sizeof(expected), "+%s ", names[k]);
        expect(expected);
        key(k, false);
        key(k, false);
        snprintf(expected, sizeof(expected), "-%s ", names[k]);
        expect(expected);
    }
}

static void test_thresholds(void)
{
    static const struct {
        int x, y;
        const char *name;
    } directions[] = {{1, 0, "right"}, {-1, 0, "left"}, {0, 1, "down"}, {0, -1, "up"}};

    for (size_t i = 0; i < sizeof(directions) / sizeof(*directions); i++) {
        const int x = directions[i].x, y = directions[i].y;
        char press[32], release[32];
        snprintf(press, sizeof(press), "+%s ", directions[i].name);
        snprintf(release, sizeof(release), "-%s ", directions[i].name);
        fresh();
        pad_stick(&pad, x * (PAD_STICK_ON - 1), y * (PAD_STICK_ON - 1), now);
        expect("");
        pad_stick(&pad, x * PAD_STICK_ON, y * PAD_STICK_ON, now);
        expect(press);
        // Jitter between the two thresholds.
        for (int n = 0; n < 20; n++) {
            const int value = n % 2 ? PAD_STICK_OFF : PAD_STICK_ON + 100;
            pad_stick(&pad, x * value, y * value, now);
        }
        expect("");
        pad_stick(&pad, x * (PAD_STICK_OFF - 1), y * (PAD_STICK_OFF - 1), now);
        expect(release);
        for (int n = 0; n < 20; n++) {
            const int value = n % 2 ? PAD_STICK_OFF - 500 : PAD_STICK_ON - 1;
            pad_stick(&pad, x * value, y * value, now);
        }
        expect("");
    }
    fresh();
    pad_stick(&pad, -32768, 0, now);
    expect("+left ");
    pad_stick(&pad, 0, -32768, now);
    expect("-left +up ");
    pad_stick(&pad, 32767, 0, now);
    expect("-up +right ");
    pad_stick(&pad, -32768, 0, now);
    expect("-right +left ");
}

static void test_diagonals(void)
{
    fresh();
    stick(0.7, 0.7);
    expect("+right ");
    for (int n = 0; n < 50; n++) // around the diagonal
        stick(n % 2 ? 0.65 : 0.75, n % 2 ? 0.75 : 0.65);
    expect("");
    stick(0.5, 0.9); // clearly down now
    expect("-right +down ");
    for (int n = 0; n < 50; n++)
        stick(n % 2 ? 0.65 : 0.75, n % 2 ? 0.75 : 0.65);
    expect("");
    stick(0.0, 0.0);
    expect("-down ");
    stick(-0.6, -0.9);
    expect("+up ");
    // The held axis falls below OFF while the other is out: it takes over.
    stick(-0.8, -0.3);
    expect("-up +left ");
    // The other is short of ON: nothing is held.
    stick(-0.39, -0.54);
    expect("-left ");
}

static void test_repeat(void)
{
    fresh();
    key(PAD_LEFT, true);
    expect("+left ");
    wait_until(PAD_REPEAT_DELAY - 1);
    expect("");
    wait_until(1);
    expect("*left ");
    for (int n = 1; n < PAD_REPEAT_FAST_AFTER; n++) {
        wait_until(PAD_REPEAT_INTERVAL - 1);
        expect("");
        wait_until(1);
        expect("*left ");
    }
    for (int n = 0; n < 5; n++) {
        wait_until(PAD_REPEAT_FAST_INTERVAL - 1);
        expect("");
        wait_until(1);
        expect("*left ");
    }
    key(PAD_LEFT, false);
    wait_until(2000);
    expect("-left ");

    // Only one repeat after a stall.
    key(PAD_RIGHT, true);
    now += 10000;
    pad_tick(&pad, now);
    pad_tick(&pad, now);
    expect("+right *right ");
    key(PAD_RIGHT, false);
    expect("-right ");

    // No repeat for what is not a direction.
    for (int k = PAD_A; k < PAD_KEYS; k++)
        key(k, true);
    got[0] = '\0';
    wait_until(3000);
    expect("");
}

static void test_two_directions(void)
{
    fresh();
    key(PAD_LEFT, true);
    wait_until(200);
    key(PAD_UP, true);
    expect("+left +up ");
    wait_until(PAD_REPEAT_DELAY);
    expect("*up ");
    key(PAD_UP, false);
    wait_until(PAD_REPEAT_DELAY - 1);
    expect("-up ");
    wait_until(1);
    expect("*left ");

    // D-pad and stick are one control.
    fresh();
    key(PAD_DOWN, true);
    stick(0, 0.9);
    expect("+down ");
    key(PAD_DOWN, false);
    expect("");
    wait_until(PAD_REPEAT_DELAY);
    expect("*down ");
    stick(0, 0);
    expect("-down ");
}

static void test_held_at_start(void)
{
    now = 1000;
    pad_init(&pad, now, sink, NULL);
    got[0] = '\0';
    key(PAD_A, true);
    key(PAD_LEFT, true);
    stick(0.9, 0);
    now += PAD_SETTLE - 1;
    key(PAD_B, true); // the first report may come late
    now += 1;
    wait_until(3000);
    expect("");
    key(PAD_X, true);
    expect("+x ");
    // The stick is blocked until centred, also when it moves elsewhere.
    stick(0, 0.9);
    stick(-0.9, 0);
    stick(0.45, 0);
    expect("");
    key(PAD_A, false);
    key(PAD_LEFT, false);
    key(PAD_B, false);
    stick(0.1, -0.1);
    wait_until(1000);
    expect("");
    key(PAD_A, true);
    key(PAD_B, true);
    key(PAD_LEFT, true);
    expect("+a +b +left ");
    stick(0.9, 0);
    expect("+right ");

    // A stick that rests between the thresholds counts as held.
    pad_init(&pad, now, sink, NULL);
    stick(0.45, 0);
    now += PAD_SETTLE;
    stick(0.9, 0);
    expect("");
}

static void test_remove(void)
{
    fresh();
    key(PAD_LEFT, true);
    key(PAD_A, true);
    stick(0, 0.9);
    got[0] = '\0';
    pad_remove(&pad);
    expect("-down -left -a ");
    wait_until(3000);
    expect("");
}

int main(void)
{
    test_buttons();
    test_thresholds();
    test_diagonals();
    test_repeat();
    test_two_directions();
    test_held_at_start();
    test_remove();
    return fails;
}
