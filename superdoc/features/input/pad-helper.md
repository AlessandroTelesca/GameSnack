# Pad helper - `gamesnack-pad` and its line protocol

A small C program on SDL3 that prints what the connected gamepads do. The [shell side](gamepad.md) decides whether it may run and what a line does.

## How it works

- Sources: `native/gamesnack-pad.c` (SDL, process), `native/padlogic.c` and `padlogic.h` (no SDL, time passed in, so it is testable). Built by `native/meson.build` only if SDL3 is found.
- The protocol is the head comment of `native/gamesnack-pad.c`; keep it in step with `shell/Controller.qml:read`, which matches lines by regex.

| Line | Meaning |
| --- | --- |
| `connected N` / `disconnected N` | N pads open now |
| `ready` | listening; pads present at start were counted before it |
| `press KEY` / `release KEY` | key down / up, or its pad is gone |
| `repeat KEY` | held direction: after 400 ms, then every 120 ms, after ten every 80 ms; the one pressed last repeats |

- `KEY`: `up down left right a b x y lb rb start back guide`. Face buttons go by their printed labels if all four are known, else by position (`native/gamesnack-pad.c:map_keys`). Two pads give two sets of lines.
- D-pad and left stick are one control. Stick: on at 0.55, off below 0.40, changes axis only if the other leads by 0.15 (`native/padlogic.h:PAD_STICK_ON`). *Why:* a diagonal stick would flicker. Both axes are read together (`native/gamesnack-pad.c:step`).
- What is held at start or connect is ignored until let go (`PAD_SETTLE`, 100 ms, as a driver may report it late).
- Do not use `SDL_WaitEvent`, because without a window it polls every millisecond. The loop polls stdout instead: 10 ms with a pad, 250 ms without, and a closed pipe ends it (`native/gamesnack-pad.c:run`).
- HIDAPI is switched off (`native/gamesnack-pad.c:setup`). *Why:* SDL's drivers send commands to some pads on opening, while a game or Steam may be using them.
- Wheels, flight sticks and the like, and Steam's virtual gamepad (which repeats a physical one), are skipped (`native/gamesnack-pad.c:wanted`). It only reads: no grab, rumble or LED.
- Ends with status 0 on SIGTERM, SIGINT, closed stdout or parent death; 1 if SDL cannot start; 64 on arguments.

Tests: `tests/pad/logic.test.sh` (no SDL), `tests/pad/device.test.sh` (virtual joysticks, `PAD_VIRTUAL_ONLY`), `tests/pad/process.test.sh`, `tests/pad/build.test.sh`.

## Related links

- [Gamepad in the shell](gamepad.md)
- [Gamepads](../../../docs/layer.md#gamepads)
