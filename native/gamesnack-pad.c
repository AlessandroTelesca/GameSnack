// gamesnack-pad: prints what the connected gamepads do, for the UI of GameSnack,
// which runs it while the desktop has focus.
//
// usage: gamesnack-pad
//
// Output: ASCII lines, flushed one by one.
//   connected N     a gamepad was opened; N are open now
//   ready           listening. The gamepads present at the start are counted in
//                   the "connected" lines before it; without one there is none
//   disconnected N  a gamepad is gone; N are left
//   press KEY       KEY went down
//   repeat KEY      a direction is still held: after 400 ms, then every 120 ms,
//                   after ten of those every 80 ms. Of several held directions
//                   the one pressed last repeats
//   release KEY     KEY went up, or its gamepad is gone
// KEY is up, down, left, right (D-pad and left stick), a, b, x, y, lb, rb,
// start, back or guide. a, b, x and y are the buttons with these labels; on a
// pad with other labels (PlayStation) they are south, east, west and north.
//
// Each gamepad reports for itself, so two that hold the same key give two
// "press" and two "release" lines. What is held when the program starts or a
// gamepad connects gives no line until it has been let go.
//
// It only reads: no grab, no rumble, no LED. It ends with status 0 on SIGTERM
// and SIGINT, when its stdout is closed and when its parent dies (SIGTERM).
//
// Exit status: 0; 1 SDL cannot be initialised or there is no stdout; 64 usage.

#define _GNU_SOURCE

#include "padlogic.h"

#include <SDL3/SDL.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdarg.h>
#include <stdio.h>
#include <sys/prctl.h>
#include <unistd.h>

enum {
    MAX_PADS = 16,
    // The wait between two looks at the gamepads, and without one for a new one.
    // SDL_WaitEvent is not used: without a window it polls every millisecond.
    ACTIVE_WAIT_MS = 10,
    IDLE_WAIT_MS = 250,
    VENDOR_VALVE = 0x28de,
    PRODUCT_STEAM_VIRTUAL_GAMEPAD = 0x11ff,
};

struct pad {
    SDL_Gamepad *gamepad; // NULL: the slot is free
    SDL_JoystickID id;
    enum pad_key keys[SDL_GAMEPAD_BUTTON_COUNT];
    struct pad_state state;
};

static struct pad pads[MAX_PADS];
static int pad_count;
static FILE *out;
static bool out_failed;

__attribute__((format(printf, 1, 2))) static void print_line(const char *format, ...)
{
    va_list args;
    va_start(args, format);
    vfprintf(out, format, args);
    va_end(args);
    fputc('\n', out);
    if (fflush(out) != 0 || ferror(out))
        out_failed = true;
}

static void print_key(void *context, enum pad_action action, enum pad_key key)
{
    static const char *const actions[] = {"press", "repeat", "release"};
    (void)context;
    print_line("%s %s", actions[action], pad_key_name(key));
}

static bool wanted(SDL_JoystickID id)
{
#ifdef PAD_VIRTUAL_ONLY // for the tests, whatever is plugged in
    if (!SDL_IsJoystickVirtual(id))
        return false;
#endif
    if (!SDL_IsGamepad(id))
        return false;
    // SDL has gamepad mappings for some of these, and their axes rest anywhere.
    switch (SDL_GetJoystickTypeForID(id)) {
    case SDL_JOYSTICK_TYPE_WHEEL:
    case SDL_JOYSTICK_TYPE_FLIGHT_STICK:
    case SDL_JOYSTICK_TYPE_THROTTLE:
    case SDL_JOYSTICK_TYPE_DANCE_PAD:
    case SDL_JOYSTICK_TYPE_GUITAR:
    case SDL_JOYSTICK_TYPE_DRUM_KIT:
        return false;
    default:
        break;
    }
    // Steam's virtual gamepad repeats what a physical one reports. SDL leaves it
    // out itself, unless the environment says otherwise.
    return SDL_GetJoystickVendorForID(id) != VENDOR_VALVE ||
           SDL_GetJoystickProductForID(id) != PRODUCT_STEAM_VIRTUAL_GAMEPAD;
}

// SDL names buttons by position. A Nintendo pad has A where an Xbox pad has B,
// and the user goes by what is printed on the button.
static void map_keys(SDL_Gamepad *gamepad, enum pad_key keys[SDL_GAMEPAD_BUTTON_COUNT])
{
    static const struct {
        SDL_GamepadButton button;
        enum pad_key key;
    } fixed[] = {
        {SDL_GAMEPAD_BUTTON_DPAD_UP, PAD_UP},
        {SDL_GAMEPAD_BUTTON_DPAD_DOWN, PAD_DOWN},
        {SDL_GAMEPAD_BUTTON_DPAD_LEFT, PAD_LEFT},
        {SDL_GAMEPAD_BUTTON_DPAD_RIGHT, PAD_RIGHT},
        {SDL_GAMEPAD_BUTTON_LEFT_SHOULDER, PAD_LB},
        {SDL_GAMEPAD_BUTTON_RIGHT_SHOULDER, PAD_RB},
        {SDL_GAMEPAD_BUTTON_START, PAD_START},
        {SDL_GAMEPAD_BUTTON_BACK, PAD_BACK},
        {SDL_GAMEPAD_BUTTON_GUIDE, PAD_GUIDE},
    };
    static const SDL_GamepadButton face[4] = {
        SDL_GAMEPAD_BUTTON_SOUTH,
        SDL_GAMEPAD_BUTTON_EAST,
        SDL_GAMEPAD_BUTTON_WEST,
        SDL_GAMEPAD_BUTTON_NORTH,
    };

    for (int i = 0; i < SDL_GAMEPAD_BUTTON_COUNT; i++)
        keys[i] = PAD_NONE;
    for (size_t i = 0; i < SDL_arraysize(fixed); i++)
        keys[fixed[i].button] = fixed[i].key;

    enum pad_key labelled[4];
    unsigned seen = 0;
    for (int i = 0; i < 4; i++) {
        switch (SDL_GetGamepadButtonLabel(gamepad, face[i])) {
        case SDL_GAMEPAD_BUTTON_LABEL_A: labelled[i] = PAD_A; break;
        case SDL_GAMEPAD_BUTTON_LABEL_B: labelled[i] = PAD_B; break;
        case SDL_GAMEPAD_BUTTON_LABEL_X: labelled[i] = PAD_X; break;
        case SDL_GAMEPAD_BUTTON_LABEL_Y: labelled[i] = PAD_Y; break;
        default: labelled[i] = PAD_NONE; break;
        }
        if (labelled[i] != PAD_NONE)
            seen |= 1U << (labelled[i] - PAD_A);
    }
    for (int i = 0; i < 4; i++)
        keys[face[i]] = seen == 0xF ? labelled[i] : (enum pad_key)(PAD_A + i);
}

static struct pad *find_pad(SDL_JoystickID id)
{
    for (int i = 0; i < MAX_PADS; i++)
        if (pads[i].gamepad && pads[i].id == id)
            return &pads[i];
    return NULL;
}

static void read_stick(struct pad *pad, uint64_t now)
{
    pad_stick(&pad->state, SDL_GetGamepadAxis(pad->gamepad, SDL_GAMEPAD_AXIS_LEFTX),
              SDL_GetGamepadAxis(pad->gamepad, SDL_GAMEPAD_AXIS_LEFTY), now);
}

static void add_pad(SDL_JoystickID id, uint64_t now)
{
    if (find_pad(id) || !wanted(id))
        return;
    struct pad *pad = NULL;
    for (int i = 0; i < MAX_PADS && !pad; i++)
        if (!pads[i].gamepad)
            pad = &pads[i];
    if (!pad)
        return;
    pad->gamepad = SDL_OpenGamepad(id);
    if (!pad->gamepad) {
        fprintf(stderr, "gamesnack-pad: cannot open a gamepad: %s\n", SDL_GetError());
        return;
    }
    pad->id = id;
    map_keys(pad->gamepad, pad->keys);
    pad_init(&pad->state, now, print_key, NULL);
    print_line("connected %d", ++pad_count);

    // What is held now, which pad_init has ignored.
    SDL_UpdateJoysticks();
    for (int i = 0; i < SDL_GAMEPAD_BUTTON_COUNT; i++)
        if (pad->keys[i] != PAD_NONE && SDL_GetGamepadButton(pad->gamepad, (SDL_GamepadButton)i))
            pad_button(&pad->state, pad->keys[i], true, now);
    read_stick(pad, now);
}

static void remove_pad(SDL_JoystickID id)
{
    struct pad *pad = find_pad(id);
    if (!pad)
        return;
    pad_remove(&pad->state);
    SDL_CloseGamepad(pad->gamepad);
    pad->gamepad = NULL;
    print_line("disconnected %d", --pad_count);
}

// Everything that happened since the last call.
static void step(uint64_t now)
{
    SDL_Event event;
    while (SDL_PollEvent(&event)) {
        switch (event.type) {
        case SDL_EVENT_GAMEPAD_ADDED:
            add_pad(event.gdevice.which, now);
            break;
        case SDL_EVENT_GAMEPAD_REMOVED:
            remove_pad(event.gdevice.which);
            break;
        case SDL_EVENT_GAMEPAD_BUTTON_DOWN:
        case SDL_EVENT_GAMEPAD_BUTTON_UP: {
            struct pad *pad = find_pad(event.gbutton.which);
            if (pad && event.gbutton.button < SDL_GAMEPAD_BUTTON_COUNT &&
                pad->keys[event.gbutton.button] != PAD_NONE)
                pad_button(&pad->state, pad->keys[event.gbutton.button], event.gbutton.down, now);
            break;
        }
        default:
            break;
        }
    }
    // The stick is read once both axes are in, or a diagonal would start with
    // whichever axis came first.
    for (int i = 0; i < MAX_PADS; i++) {
        if (!pads[i].gamepad)
            continue;
        read_stick(&pads[i], now);
        pad_tick(&pads[i].state, now);
    }
}

static void quit_on_signal(int signal_number)
{
    (void)signal_number;
    // Nothing is buffered and nothing on a device to restore.
    _exit(0);
}

// The ends of the process: signals, the parent's death, a closed stdout.
// False: the parent is already gone.
static bool watch_for_end(pid_t parent)
{
    struct sigaction action = {.sa_handler = quit_on_signal};
    sigaction(SIGTERM, &action, NULL);
    sigaction(SIGINT, &action, NULL);
    signal(SIGPIPE, SIG_IGN);
    sigset_t set;
    sigemptyset(&set);
    sigaddset(&set, SIGTERM);
    sigaddset(&set, SIGINT);
    sigprocmask(SIG_UNBLOCK, &set, NULL);
    prctl(PR_SET_PDEATHSIG, SIGTERM);
    return getppid() == parent;
}

static bool setup(void)
{
    SDL_SetHint(SDL_HINT_NO_SIGNAL_HANDLERS, "1");
    SDL_SetHint(SDL_HINT_JOYSTICK_ALLOW_BACKGROUND_EVENTS, "1");
    // SDL's own HIDAPI drivers send commands to PlayStation, Switch and other
    // pads when opening them (report mode, LEDs), while a game or Steam may be
    // using the pad. With them off, only the kernel's event devices are read.
    SDL_SetHintWithPriority(SDL_HINT_JOYSTICK_HIDAPI, "0", SDL_HINT_OVERRIDE);
    SDL_SetHint(SDL_HINT_HIDAPI_LIBUSB, "0");
    out = stdout;
    if (!SDL_Init(SDL_INIT_GAMEPAD)) {
        fprintf(stderr, "gamesnack-pad: %s\n", SDL_GetError());
        return false;
    }
    return true;
}

static void run(void)
{
    step(SDL_GetTicks());
    print_line("ready");
    while (!out_failed) {
        // Also the sleep: a closed pipe shows up here without anything to write.
        struct pollfd output = {.fd = STDOUT_FILENO};
        if (poll(&output, 1, pad_count ? ACTIVE_WAIT_MS : IDLE_WAIT_MS) > 0 &&
            output.revents & (POLLERR | POLLHUP | POLLNVAL))
            break;
        step(SDL_GetTicks());
    }
}

#ifndef PAD_NO_MAIN
int main(int argc, char **argv)
{
    const pid_t parent = getppid();
    (void)argv;
    if (argc > 1) {
        fprintf(stderr, "usage: gamesnack-pad\n");
        return 64;
    }
    // Without one, a device opened by SDL would get its number.
    if (fcntl(STDOUT_FILENO, F_GETFD) < 0)
        return 1;
    if (!watch_for_end(parent))
        return 0;
    if (!setup())
        return 1;
    run();
    SDL_Quit();
    return 0;
}
#endif
