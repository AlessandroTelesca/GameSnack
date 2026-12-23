// gamesnack-pad with SDL's virtual joysticks; real devices are left alone
// (PAD_VIRTUAL_ONLY), and nothing is created that other programs would see.
//
// usage: harness scenarios       checks, with an injected clock
//        harness run MODE        the program itself, with the pads of MODE:
//                                none, plain, held, script, jitter

#define PAD_NO_MAIN
#define PAD_VIRTUAL_ONLY
#include "../../native/gamesnack-pad.c"

#include <stdlib.h>
#include <string.h>

enum { XBOX = 0x045e, XBOX_ONE = 0x02ea };

struct vpad {
    SDL_JoystickID id;
    SDL_Joystick *joystick;
};

static void die(const char *what)
{
    fprintf(stderr, "harness: %s: %s\n", what, SDL_GetError());
    exit(2);
}

static struct vpad attach_desc(SDL_VirtualJoystickDesc *desc)
{
    struct vpad pad;
    pad.id = SDL_AttachVirtualJoystick(desc);
    if (!pad.id)
        die("cannot attach");
    pad.joystick = SDL_OpenJoystick(pad.id);
    if (!pad.joystick)
        die("cannot open");
    return pad;
}

static SDL_VirtualJoystickDesc describe(SDL_JoystickType type, Uint16 vendor, Uint16 product)
{
    SDL_VirtualJoystickDesc desc;
    SDL_INIT_INTERFACE(&desc);
    desc.type = (Uint16)type;
    desc.vendor_id = vendor;
    desc.product_id = product;
    // Button i of the virtual joystick is then SDL_GamepadButton i.
    desc.naxes = SDL_GAMEPAD_AXIS_COUNT;
    desc.nbuttons = SDL_GAMEPAD_BUTTON_COUNT;
    desc.button_mask = (1U << SDL_GAMEPAD_BUTTON_COUNT) - 1;
    desc.axis_mask = (1U << SDL_GAMEPAD_AXIS_COUNT) - 1;
    desc.name = "Test \x1b[31m pad \xc3\xa9\n"; // never to be printed
    return desc;
}

static struct vpad attach(SDL_JoystickType type, Uint16 vendor, Uint16 product)
{
    SDL_VirtualJoystickDesc desc = describe(type, vendor, product);
    return attach_desc(&desc);
}

static struct vpad attach_gamepad(void)
{
    return attach(SDL_JOYSTICK_TYPE_GAMEPAD, XBOX, XBOX_ONE);
}

static void button(const struct vpad *pad, SDL_GamepadButton which, bool down)
{
    if (!SDL_SetJoystickVirtualButton(pad->joystick, which, down))
        die("cannot set a button");
}

static void stick(const struct vpad *pad, double x, double y)
{
    if (!SDL_SetJoystickVirtualAxis(pad->joystick, SDL_GAMEPAD_AXIS_LEFTX, (Sint16)(x * 32767)) ||
        !SDL_SetJoystickVirtualAxis(pad->joystick, SDL_GAMEPAD_AXIS_LEFTY, (Sint16)(y * 32767)))
        die("cannot set the stick");
}

// The scenarios.

static uint64_t clock_ms = 1000;
static char *text;
static size_t text_size;
static size_t seen;
static int fails;
static const char *scenario;

static void advance(int milliseconds)
{
    for (int t = 0; t < milliseconds; t += 10) {
        clock_ms += 10;
        step(clock_ms);
    }
}

// What was printed since the last call, after a step at the present time.
static void expect_at(int line, const char *expected)
{
    step(clock_ms);
    fflush(out);
    const char *got = text + seen;
    if (strcmp(got, expected) != 0) {
        printf("FAILED: %s, line %d: expected '%s', got '%s'\n", scenario, line, expected, got);
        fails = 1;
    }
    seen = text_size;
}
#define expect(expected) expect_at(__LINE__, expected)

static void detach(struct vpad *pad)
{
    SDL_CloseJoystick(pad->joystick);
    if (!SDL_DetachVirtualJoystick(pad->id))
        die("cannot detach");
}

static void settled(struct vpad *pad)
{
    *pad = attach_gamepad();
    expect("connected 1\n");
    advance(PAD_SETTLE + 100);
    expect("");
}

static void unplug(struct vpad *pad)
{
    detach(pad);
    expect("disconnected 0\n");
}

static void test_buttons(void)
{
    static const struct {
        SDL_GamepadButton button;
        const char *name;
    } buttons[] = {
        {SDL_GAMEPAD_BUTTON_DPAD_UP, "up"},      {SDL_GAMEPAD_BUTTON_DPAD_DOWN, "down"},
        {SDL_GAMEPAD_BUTTON_DPAD_LEFT, "left"},  {SDL_GAMEPAD_BUTTON_DPAD_RIGHT, "right"},
        {SDL_GAMEPAD_BUTTON_SOUTH, "a"},         {SDL_GAMEPAD_BUTTON_EAST, "b"},
        {SDL_GAMEPAD_BUTTON_WEST, "x"},          {SDL_GAMEPAD_BUTTON_NORTH, "y"},
        {SDL_GAMEPAD_BUTTON_LEFT_SHOULDER, "lb"}, {SDL_GAMEPAD_BUTTON_RIGHT_SHOULDER, "rb"},
        {SDL_GAMEPAD_BUTTON_START, "start"},     {SDL_GAMEPAD_BUTTON_BACK, "back"},
        {SDL_GAMEPAD_BUTTON_GUIDE, "guide"},
    };
    scenario = "every button";
    struct vpad pad;
    settled(&pad);
    bool reported[SDL_GAMEPAD_BUTTON_COUNT] = {false};
    for (size_t i = 0; i < SDL_arraysize(buttons); i++) {
        char expected[32];
        reported[buttons[i].button] = true;
        button(&pad, buttons[i].button, true);
        snprintf(expected, sizeof(expected), "press %s\n", buttons[i].name);
        expect(expected);
        // SDL holds back the release of a short press of guide for 250 ms of
        // its own clock.
        if (buttons[i].button == SDL_GAMEPAD_BUTTON_GUIDE)
            SDL_Delay(300);
        button(&pad, buttons[i].button, false);
        snprintf(expected, sizeof(expected), "release %s\n", buttons[i].name);
        expect(expected);
    }
    for (int i = 0; i < SDL_GAMEPAD_BUTTON_COUNT; i++) {
        if (reported[i])
            continue;
        button(&pad, (SDL_GamepadButton)i, true);
        expect("");
        button(&pad, (SDL_GamepadButton)i, false);
        expect("");
    }
    // The right stick and the triggers do nothing.
    SDL_SetJoystickVirtualAxis(pad.joystick, SDL_GAMEPAD_AXIS_RIGHTX, 32767);
    SDL_SetJoystickVirtualAxis(pad.joystick, SDL_GAMEPAD_AXIS_RIGHT_TRIGGER, 32767);
    expect("");
    unplug(&pad);
}

static void test_labels(const char *name, Uint16 vendor, Uint16 product, const char *south,
                        const char *east, const char *west, const char *north)
{
    const char *const names[4] = {south, east, west, north};
    static const SDL_GamepadButton face[4] = {
        SDL_GAMEPAD_BUTTON_SOUTH,
        SDL_GAMEPAD_BUTTON_EAST,
        SDL_GAMEPAD_BUTTON_WEST,
        SDL_GAMEPAD_BUTTON_NORTH,
    };
    scenario = name;
    struct vpad pad = attach(SDL_JOYSTICK_TYPE_GAMEPAD, vendor, product);
    expect("connected 1\n");
    advance(200);
    for (int i = 0; i < 4; i++) {
        char expected[32];
        button(&pad, face[i], true);
        snprintf(expected, sizeof(expected), "press %s\n", names[i]);
        expect(expected);
        button(&pad, face[i], false);
        snprintf(expected, sizeof(expected), "release %s\n", names[i]);
        expect(expected);
    }
    unplug(&pad);
}

static void test_stick(void)
{
    scenario = "stick";
    struct vpad pad;
    settled(&pad);
    stick(&pad, 0.54, 0);
    expect("");
    stick(&pad, 0.56, 0);
    expect("press right\n");
    for (int n = 0; n < 6; n++) {
        stick(&pad, n % 2 ? 0.56 : 0.41, 0);
        expect("");
    }
    stick(&pad, 0.39, 0);
    expect("release right\n");
    stick(&pad, -0.8, 0);
    expect("press left\n");
    stick(&pad, 0, -0.8);
    expect("release left\npress up\n");
    stick(&pad, 0, 0.8);
    expect("release up\npress down\n");
    stick(&pad, 0.7, 0.75);
    expect(""); // no flicker on a diagonal
    stick(&pad, 0.75, 0.7);
    expect("");
    stick(&pad, 0.9, 0.5);
    expect("release down\npress right\n");
    stick(&pad, 0, 0);
    expect("release right\n");
    unplug(&pad);
}

static void test_repeat(void)
{
    scenario = "repeat";
    struct vpad pad;
    settled(&pad);
    button(&pad, SDL_GAMEPAD_BUTTON_DPAD_LEFT, true);
    expect("press left\n");
    advance(390);
    expect("");
    advance(10);
    expect("repeat left\n");
    for (int n = 0; n < 9; n++) {
        advance(110);
        expect("");
        advance(10);
        expect("repeat left\n");
    }
    for (int n = 0; n < 3; n++) {
        advance(70);
        expect("");
        advance(10);
        expect("repeat left\n");
    }
    // The stick in the same direction is the same key.
    stick(&pad, -0.9, 0);
    expect("");
    button(&pad, SDL_GAMEPAD_BUTTON_DPAD_LEFT, false);
    expect("");
    stick(&pad, 0, 0);
    expect("release left\n");
    advance(2000);
    expect("");

    button(&pad, SDL_GAMEPAD_BUTTON_SOUTH, true);
    advance(3000);
    expect("press a\n");
    button(&pad, SDL_GAMEPAD_BUTTON_SOUTH, false);
    expect("release a\n");
    unplug(&pad);
}

static void test_held_at_connect(void)
{
    scenario = "held at connect";
    struct vpad pad = attach_gamepad();
    button(&pad, SDL_GAMEPAD_BUTTON_SOUTH, true);
    button(&pad, SDL_GAMEPAD_BUTTON_DPAD_RIGHT, true);
    stick(&pad, -0.9, 0);
    expect("connected 1\n");
    advance(2000);
    stick(&pad, 0, -0.9);
    expect("");
    button(&pad, SDL_GAMEPAD_BUTTON_SOUTH, false);
    button(&pad, SDL_GAMEPAD_BUTTON_DPAD_RIGHT, false);
    stick(&pad, 0, 0);
    expect("");
    button(&pad, SDL_GAMEPAD_BUTTON_SOUTH, true);
    expect("press a\n");
    button(&pad, SDL_GAMEPAD_BUTTON_SOUTH, false);
    expect("release a\n");
    button(&pad, SDL_GAMEPAD_BUTTON_DPAD_RIGHT, true);
    expect("press right\n");
    button(&pad, SDL_GAMEPAD_BUTTON_DPAD_RIGHT, false);
    expect("release right\n");
    stick(&pad, -0.9, 0);
    expect("press left\n");
    stick(&pad, 0, 0);
    expect("release left\n");
    unplug(&pad);

    scenario = "first report after connect";
    pad = attach_gamepad();
    expect("connected 1\n");
    advance(50);
    button(&pad, SDL_GAMEPAD_BUTTON_SOUTH, true);
    advance(1000);
    button(&pad, SDL_GAMEPAD_BUTTON_SOUTH, false);
    expect("");
    unplug(&pad);
}

static void test_two_pads(void)
{
    scenario = "two pads";
    struct vpad first, second;
    settled(&first);
    second = attach_gamepad();
    expect("connected 2\n");
    advance(200);
    button(&first, SDL_GAMEPAD_BUTTON_DPAD_LEFT, true);
    expect("press left\n");
    button(&second, SDL_GAMEPAD_BUTTON_SOUTH, true);
    expect("press a\n");
    button(&second, SDL_GAMEPAD_BUTTON_SOUTH, false);
    expect("release a\n");
    advance(400);
    expect("repeat left\n");

    scenario = "disconnect while held";
    detach(&first);
    expect("release left\ndisconnected 1\n");
    advance(2000);
    expect("");
    button(&second, SDL_GAMEPAD_BUTTON_DPAD_UP, true);
    expect("press up\n");
    button(&second, SDL_GAMEPAD_BUTTON_DPAD_UP, false);
    expect("release up\n");
    unplug(&second);

    scenario = "disconnect with the stick out";
    settled(&first);
    stick(&first, 0, 0.9);
    expect("press down\n");
    detach(&first);
    expect("release down\ndisconnected 0\n");
    advance(2000);
    expect("");
}

static void test_ignored(const char *name, SDL_JoystickType type, Uint16 vendor, Uint16 product)
{
    scenario = name;
    struct vpad pad = attach(type, vendor, product);
    // SDL makes a mapping only for a virtual gamepad.
    if (type != SDL_JOYSTICK_TYPE_GAMEPAD && type != SDL_JOYSTICK_TYPE_UNKNOWN) {
        char guid[33], mapping[256];
        SDL_GUIDToString(SDL_GetJoystickGUIDForID(pad.id), guid, sizeof(guid));
        snprintf(mapping, sizeof(mapping), "%s,Mapped,a:b0,dpleft:b13,leftx:a0,lefty:a1,", guid);
        if (SDL_AddGamepadMapping(mapping) < 0)
            die("cannot add a mapping");
    }
    if (type != SDL_JOYSTICK_TYPE_UNKNOWN && !SDL_IsGamepad(pad.id)) {
        printf("FAILED: %s: SDL does not call it a gamepad, so this tests nothing\n", name);
        fails = 1;
    }
    expect("");
    advance(200);
    button(&pad, SDL_GAMEPAD_BUTTON_SOUTH, true);
    button(&pad, SDL_GAMEPAD_BUTTON_DPAD_LEFT, true);
    stick(&pad, 0.9, 0);
    advance(1000);
    expect("");
    detach(&pad);
    expect("");
}

static int scenarios(void)
{
    out = open_memstream(&text, &text_size);
    if (!out)
        return 2;
    step(clock_ms);
    scenario = "start";
    expect("");

    test_buttons();
    test_labels("Xbox labels", XBOX, XBOX_ONE, "a", "b", "x", "y");
    test_labels("Nintendo labels", 0x057e, 0x2009, "b", "a", "y", "x");
    test_labels("PlayStation, by position", 0x054c, 0x0ce6, "a", "b", "x", "y");
    test_stick();
    test_repeat();
    test_held_at_connect();
    test_two_pads();
    test_ignored("plain joystick", SDL_JOYSTICK_TYPE_UNKNOWN, 0x1234, 0x0001);
    test_ignored("wheel with a mapping", SDL_JOYSTICK_TYPE_WHEEL, 0x1234, 0x0002);
    test_ignored("flight stick with a mapping", SDL_JOYSTICK_TYPE_FLIGHT_STICK, 0x1234, 0x0003);
    test_ignored("throttle with a mapping", SDL_JOYSTICK_TYPE_THROTTLE, 0x1234, 0x0004);
    test_ignored("G29 that claims to be a gamepad", SDL_JOYSTICK_TYPE_GAMEPAD, 0x046d, 0xc24f);
    test_ignored("Steam's virtual gamepad", SDL_JOYSTICK_TYPE_GAMEPAD, 0x28de, 0x11ff);

    scenario = "all output";
    if (strstr(text, "Test") || strchr(text, '\x1b')) {
        printf("FAILED: a device name was printed\n");
        fails = 1;
    }
    SDL_Quit();
    fclose(out);
    free(text);
    return fails;
}

// The program itself, with pads that act in real time.

struct actor {
    const char *mode;
    SDL_Joystick *joystick;
    uint64_t start;
    unsigned updates;
};

// SDL calls this whenever it updates the joystick.
static void SDLCALL act(void *userdata)
{
    struct actor *actor = userdata;
    if (!actor->joystick)
        return;
    const uint64_t now = SDL_GetTicks();
    if (!actor->start)
        actor->start = now;
    const uint64_t t = now - actor->start;
    const struct vpad pad = {0, actor->joystick};
    if (strcmp(actor->mode, "script") == 0) {
        button(&pad, SDL_GAMEPAD_BUTTON_SOUTH, t >= 300 && t < 600);
        button(&pad, SDL_GAMEPAD_BUTTON_DPAD_LEFT, t >= 700 && t < 1500);
    } else if (strcmp(actor->mode, "held") == 0) {
        // A and the stick are held from the start, then used again.
        button(&pad, SDL_GAMEPAD_BUTTON_SOUTH, t < 600 || (t >= 900 && t < 1200));
        stick(&pad, t < 600 || (t >= 900 && t < 1200) ? 0.9 : 0, 0);
    } else if (strcmp(actor->mode, "jitter") == 0) {
        const unsigned n = actor->updates++;
        stick(&pad, ((n * 7) % 11) / 100.0 - 0.05, ((n * 3) % 13) / 100.0 - 0.06);
        SDL_SetJoystickVirtualAxis(actor->joystick, SDL_GAMEPAD_AXIS_RIGHTX,
                                   (Sint16)((n % 17) * 100));
    }
}

int main(int argc, char **argv)
{
    const pid_t parent = getppid();
    if (argc == 2 && strcmp(argv[1], "scenarios") == 0) {
        if (!setup())
            return 2;
        return scenarios();
    }
    if (argc != 3 || strcmp(argv[1], "run") != 0)
        return 64;

    if (!watch_for_end(parent))
        return 0;
    if (!setup())
        return 1;
    static struct actor actor;
    actor.mode = argv[2];
    if (strcmp(actor.mode, "none") != 0) {
        SDL_VirtualJoystickDesc desc = describe(SDL_JOYSTICK_TYPE_GAMEPAD, XBOX, XBOX_ONE);
        desc.userdata = &actor;
        desc.Update = act;
        const struct vpad pad = attach_desc(&desc);
        actor.joystick = pad.joystick;
        // In place before the program opens the pad.
        if (strcmp(actor.mode, "held") == 0) {
            button(&pad, SDL_GAMEPAD_BUTTON_SOUTH, true);
            stick(&pad, 0.9, 0);
        }
    }
    run();
    SDL_Quit();
    return 0;
}
