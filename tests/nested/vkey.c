/* A keyboard for tests which sends the codes of real keys, through
 * zwp_virtual_keyboard_v1. wtype makes up codes of its own, which a nested
 * niri reads by its own keymap as other keys: this is for the headless sway
 * around it, whose keys reach niri as those of a keyboard, binds included.
 *
 *   vkey CODE[+CODE...]...
 *   vkey wait
 *
 * CODE is a number of linux/input-event-codes.h, such as 125 for Super. The
 * codes joined by "+" are pressed in that order and released in the reverse.
 * "wait" stays plugged in until killed: without it the seat would gain and lose
 * its keyboard around every press, and the first key could be lost.
 *
 * VKEY_MODIFIERS=1 says after each key which modifiers are held, as a
 * compositor which is told keys directly needs, such as Mango: it does not work
 * them out itself for a virtual keyboard.
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
#include <wayland-client.h>
#include <xkbcommon/xkbcommon.h>

#include "virtual-keyboard-unstable-v1-client-protocol.h"

static struct zwp_virtual_keyboard_manager_v1 *manager;
static struct wl_seat *seat;

static void global(void *data, struct wl_registry *registry, uint32_t name,
                   const char *interface, uint32_t version) {
    (void)data;
    (void)version;
    if (strcmp(interface, zwp_virtual_keyboard_manager_v1_interface.name) == 0)
        manager = wl_registry_bind(registry, name, &zwp_virtual_keyboard_manager_v1_interface, 1);
    else if (strcmp(interface, wl_seat_interface.name) == 0)
        seat = wl_registry_bind(registry, name, &wl_seat_interface, 1);
}

static void global_remove(void *data, struct wl_registry *registry, uint32_t name) {
    (void)data;
    (void)registry;
    (void)name;
}

static const struct wl_registry_listener listener = {global, global_remove};

/* The modifiers after that key, unless state is NULL. */
static void say_modifiers(struct zwp_virtual_keyboard_v1 *keyboard, struct xkb_state *state, uint32_t code,
                          enum xkb_key_direction direction) {
    if (!state)
        return;
    xkb_state_update_key(state, code + 8, direction);
    zwp_virtual_keyboard_v1_modifiers(keyboard, xkb_state_serialize_mods(state, XKB_STATE_MODS_DEPRESSED),
                                      xkb_state_serialize_mods(state, XKB_STATE_MODS_LATCHED),
                                      xkb_state_serialize_mods(state, XKB_STATE_MODS_LOCKED),
                                      xkb_state_serialize_layout(state, XKB_STATE_LAYOUT_EFFECTIVE));
}

static int fail(const char *message) {
    fprintf(stderr, "vkey: %s\n", message);
    return 1;
}

int main(int argc, char **argv) {
    if (argc < 2)
        return fail("usage: vkey CODE[+CODE...]...");
    struct wl_display *display = wl_display_connect(NULL);
    if (!display)
        return fail("no Wayland display");
    struct wl_registry *registry = wl_display_get_registry(display);
    wl_registry_add_listener(registry, &listener, NULL);
    wl_display_roundtrip(display);
    if (!manager || !seat)
        return fail("no virtual keyboard here");

    struct xkb_context *context = xkb_context_new(XKB_CONTEXT_NO_FLAGS);
    struct xkb_keymap *map = context ? xkb_keymap_new_from_names(context, NULL, XKB_KEYMAP_COMPILE_NO_FLAGS) : NULL;
    char *text = map ? xkb_keymap_get_as_string(map, XKB_KEYMAP_FORMAT_TEXT_V1) : NULL;
    if (!text)
        return fail("no keymap");
    size_t size = strlen(text) + 1;
    int fd = memfd_create("vkey", MFD_CLOEXEC);
    if (fd < 0 || write(fd, text, size) != (ssize_t)size)
        return fail("cannot pass the keymap");

    struct zwp_virtual_keyboard_v1 *keyboard =
        zwp_virtual_keyboard_manager_v1_create_virtual_keyboard(manager, seat);
    zwp_virtual_keyboard_v1_keymap(keyboard, WL_KEYBOARD_KEYMAP_FORMAT_XKB_V1, fd, (uint32_t)size);
    wl_display_roundtrip(display);
    if (strcmp(argv[1], "wait") == 0) {
        while (wl_display_dispatch(display) >= 0) {
        }
        return 0;
    }

    const char *wanted = getenv("VKEY_MODIFIERS");
    struct xkb_state *state = wanted && strcmp(wanted, "1") == 0 ? xkb_state_new(map) : NULL;

    uint32_t time = 0;
    for (int i = 1; i < argc; i++) {
        uint32_t codes[8];
        int count = 0;
        for (char *part = strtok(argv[i], "+"); part && count < 8; part = strtok(NULL, "+"))
            codes[count++] = (uint32_t)atoi(part);
        for (int j = 0; j < count; j++) {
            zwp_virtual_keyboard_v1_key(keyboard, ++time, codes[j], 1);
            say_modifiers(keyboard, state, codes[j], XKB_KEY_DOWN);
            wl_display_roundtrip(display);
            usleep(20000);
        }
        for (int j = count - 1; j >= 0; j--) {
            zwp_virtual_keyboard_v1_key(keyboard, ++time, codes[j], 0);
            say_modifiers(keyboard, state, codes[j], XKB_KEY_UP);
            wl_display_roundtrip(display);
            usleep(20000);
        }
    }
    zwp_virtual_keyboard_v1_destroy(keyboard);
    wl_display_roundtrip(display);
    wl_display_disconnect(display);
    return 0;
}
