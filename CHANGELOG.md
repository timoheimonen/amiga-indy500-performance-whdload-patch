# Changelog

## V1.2 19-12-2026

- 50 fps interpolation for the attract demo and instant replay (including
  half-speed, reverse, 4x and aerial views).
- Key-toggleable 3rd-person chase camera (`V`) during driving and pause,
  with smoothly following yaw, turn-entry sparks under the player car, and
  the cockpit replaced by a digital telemetry bar (RPM bar and value,
  speed, gear, fuel, temperature, boost and status/warning badges; demo and
  instant replay unchanged).
- Extended asphalt texture draw distance (~2x farther on straights and
  turns).
- Static per-face shading for 3D cars, Yard of Bricks start/finish texture,
  4-tone shaded clouds and tuned daylight crowd palette.

## V1.1 21-11-2026

- Rows of seats on the grandstands the game leaves without a crowd (all in
  practice, some in qualifying), switched with the grandstands option.
- 64-bit AGA bitplane fetches for the 3D view and a 4-plane view when all
  options that use the extra colours are switched off.
- Faster textured span set-up and paired chunky-to-planar stores, reducing
  divisions, multiplications and chip bus waits.

## V1.0 15-11-2026

First release.

- WHDLoad install of the original disk (IPF image), written by `patch.py`.
- 3D view at up to 50 frames per second: frames between the game's 15
  simulation steps per second.
- 256 colour view: textured road, grass, walls with fences, grandstands with
  a crowd, trees and buildings, and a graded sky.
- 3D cars in team colours, sparks under them and the track behind the car in
  the mirrors.
- Every group of graphics can be switched back to the original in WHDLoad's
  start window, with `CUSTOM2` or with a key while driving.
- `CUSTOM1` detail option; GRAPHICS DETAIL starts as HIGH.
- Car settings and the instant replay are saved to files in the install
  directory.
