/* A pointer for tests: moves, clicks and scrolls through
 * zwlr_virtual_pointer_v1, which niri supports.
 *
 *   vpointer WIDTH HEIGHT ACTION...
 *
 * WIDTH and HEIGHT are the logical size of the output; X and Y are within it.
 * Actions: "move X Y", "click", "press", "release" (left button), "scroll STEPS",
 * "wait MS" (the pointer stays plugged in meanwhile), "movepress X Y" (a move
 * and the press of the left button, sent in one go: a client reads the two
 * together).
 */
#include <linux/input-event-codes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <wayland-client.h>

#include "wlr-virtual-pointer-unstable-v1-client-protocol.h"

static struct zwlr_virtual_pointer_manager_v1 *manager;

static void global(void *data, struct wl_registry *registry, uint32_t name,
                   const char *interface, uint32_t version) {
    (void)data;
    (void)version;
    if (strcmp(interface, zwlr_virtual_pointer_manager_v1_interface.name) == 0)
        manager = wl_registry_bind(registry, name,
                                   &zwlr_virtual_pointer_manager_v1_interface, 1);
}

static void global_remove(void *data, struct wl_registry *registry, uint32_t name) {
    (void)data;
    (void)registry;
    (void)name;
}

static const struct wl_registry_listener listener = {global, global_remove};

static uint32_t now(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint32_t)(ts.tv_sec * 1000 + ts.tv_nsec / 1000000);
}

static int fail(const char *message) {
    fprintf(stderr, "vpointer: %s\n", message);
    return 1;
}

int main(int argc, char **argv) {
    if (argc < 4)
        return fail("usage: vpointer WIDTH HEIGHT ACTION...");
    uint32_t width = (uint32_t)atoi(argv[1]);
    uint32_t height = (uint32_t)atoi(argv[2]);

    struct wl_display *display = wl_display_connect(NULL);
    if (!display)
        return fail("cannot connect to the Wayland display");
    struct wl_registry *registry = wl_display_get_registry(display);
    wl_registry_add_listener(registry, &listener, NULL);
    wl_display_roundtrip(display);
    if (!manager)
        return fail("the compositor has no virtual pointer protocol");
    struct zwlr_virtual_pointer_v1 *pointer =
        zwlr_virtual_pointer_manager_v1_create_virtual_pointer(manager, NULL);

    for (int i = 3; i < argc; i++) {
        if (strcmp(argv[i], "move") == 0 && i + 2 < argc) {
            uint32_t x = (uint32_t)atoi(argv[++i]);
            uint32_t y = (uint32_t)atoi(argv[++i]);
            zwlr_virtual_pointer_v1_motion_absolute(pointer, now(), x, y, width, height);
            zwlr_virtual_pointer_v1_frame(pointer);
        } else if (strcmp(argv[i], "movepress") == 0 && i + 2 < argc) {
            uint32_t x = (uint32_t)atoi(argv[++i]);
            uint32_t y = (uint32_t)atoi(argv[++i]);
            zwlr_virtual_pointer_v1_motion_absolute(pointer, now(), x, y, width, height);
            zwlr_virtual_pointer_v1_frame(pointer);
            zwlr_virtual_pointer_v1_button(pointer, now(), BTN_LEFT,
                                           WL_POINTER_BUTTON_STATE_PRESSED);
            zwlr_virtual_pointer_v1_frame(pointer);
        } else if (strcmp(argv[i], "click") == 0) {
            zwlr_virtual_pointer_v1_button(pointer, now(), BTN_LEFT,
                                           WL_POINTER_BUTTON_STATE_PRESSED);
            zwlr_virtual_pointer_v1_frame(pointer);
            wl_display_roundtrip(display);
            zwlr_virtual_pointer_v1_button(pointer, now(), BTN_LEFT,
                                           WL_POINTER_BUTTON_STATE_RELEASED);
            zwlr_virtual_pointer_v1_frame(pointer);
        } else if (strcmp(argv[i], "press") == 0 || strcmp(argv[i], "release") == 0) {
            zwlr_virtual_pointer_v1_button(pointer, now(), BTN_LEFT, argv[i][0] == 112
                                           ? WL_POINTER_BUTTON_STATE_PRESSED
                                           : WL_POINTER_BUTTON_STATE_RELEASED);
            zwlr_virtual_pointer_v1_frame(pointer);
        } else if (strcmp(argv[i], "wait") == 0 && i + 1 < argc) {
            wl_display_roundtrip(display);
            usleep((useconds_t)atoi(argv[++i]) * 1000);
        } else if (strcmp(argv[i], "scroll") == 0 && i + 1 < argc) {
            int steps = atoi(argv[++i]);
            zwlr_virtual_pointer_v1_axis_source(pointer, WL_POINTER_AXIS_SOURCE_WHEEL);
            zwlr_virtual_pointer_v1_axis_discrete(pointer, now(),
                                                  WL_POINTER_AXIS_VERTICAL_SCROLL,
                                                  wl_fixed_from_int(steps * 15), steps);
            zwlr_virtual_pointer_v1_frame(pointer);
        } else {
            return fail("unknown or incomplete action");
        }
        if (wl_display_roundtrip(display) < 0)
            return fail("protocol error");
    }

    zwlr_virtual_pointer_v1_destroy(pointer);
    wl_display_roundtrip(display);
    wl_display_disconnect(display);
    return 0;
}
