# openfpga-truxton

Port of **Truxton / Tatsujin** (Toaplan V1 hardware) to the Analogue
Pocket, based on Erin Olafson's (va7deo) MiSTer core
[zerowing](https://github.com/va7deo/zerowing) (GPLv3 — this project
inherits the same license; the OPL2 implementation is LGPLv3+, T80 is
BSD-like, see the source headers).

Status: **prototype package ready, not yet hardware tested** —
mechanical extraction of the game logic into a self-contained
`toaplan_v1` module, proven by a cycle-level parity bench against the
unmodified MiSTer core in simulation (Jalon 1), plus an APF top
(`hdl/truxton_top.v`, 70 MHz PLL, Quartus project in `syn/`). Fit and
timing on the Pocket Cyclone V are proven by CI
(`.github/workflows/compile.yml`, run 51612256212, 2026-12-24):
7,419 / 18,480 ALMs (40%), 178 / 308 RAM blocks (58%), worst setup
slack +0.492 ns and worst hold slack +0.351 ns (slow 85 °C model;
every corner positive). Getting there meant moving the program/tile
cache tags into synchronous block RAM (the original asynchronously
read tag arrays mapped to registers behind 1024:1 muxes and alone
exceeded the part), constraining the SDRAM read-data capture and the
Pocket bridge CDC paths for this top's hierarchy, pipelining the
single-channel audio gain stage, and advancing the SDRAM clock from
-90° to -120°. `pocket/package.py` assembles a prototype package
(core, instance, MRA, presets; no ROMs). Functional loading, video
rotation, audio and inputs still need hardware validation.
No ROMs are included and there is no release yet.

Layout:

- `src/orig/` — working copy of zerowing.sv + the OPL2 package as shipped
  (CDC enabled), used as the parity reference. The frozen upstream is
  kept outside this repo and never modified.
- `src/shared/` — sources shared verbatim by both DUTs (video_timing,
  chip_select, rom_controller, caches, fx68k, T80/OPL2 sources, mixer).
- `src/extract/` — the extracted `toaplan_v1` and its OPL2 package
  variant (sample DAC CDC disabled).
- `sim/` — the parity bench (Verilator): testbench, IOCTL pump, hps_io /
  PLL / arcade_video / screen_rotate bench substitutions, behavioral
  dual-port RAM and SDRAM chip models, build/run Makefile, trace
  comparator.

See **SIM.md** for the bench architecture, every documented substitution
and adaptation, and the exact build/run commands.
