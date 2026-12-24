# openfpga-truxton

Port of **Truxton / Tatsujin** (Toaplan V1 hardware) to the Analogue
Pocket, based on Erin Olafson's (va7deo) MiSTer core
[zerowing](https://github.com/va7deo/zerowing) (GPLv3 — this project
inherits the same license; the OPL2 implementation is LGPLv3+, T80 is
BSD-like, see the source headers).

Status: **Jalon 2** — mechanical extraction of the game logic into a
self-contained `toaplan_v1` module, proven by a cycle-level parity bench
against the unmodified MiSTer core in simulation (Jalon 1), plus an APF
skeleton (`hdl/truxton_top.v`, 70 MHz PLL, Quartus project in `syn/`)
whose fit on the Pocket Cyclone V is proven by CI
(`.github/workflows/compile.yml`): 5,858 / 18,480 ALMs (32%),
179 / 308 RAM blocks (58%), synthesis 43 s, full flow ~8.5 min
(run 51595169294, 2026-12-24). Getting there meant moving the
program/tile cache tags into synchronous block RAM: the original
asynchronously-read tag arrays mapped to registers behind 1024:1
muxes and alone exceeded the part. Timing closure is not done yet
(worst setup slack -14.3 ns on the 70 MHz domain as constrained;
the clock-enable domains need their multicycle constraints).
Functional loading, video, audio and inputs are later jalons.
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
