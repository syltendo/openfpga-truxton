# Toaplan V1 (openfpga-truxton)

Port of the **Toaplan V1** arcade hardware to the Analogue Pocket
(Truxton / Tatsujin hardware-tested, Out Zone, Hellfire, Fire
Shark, Zero Wing, Demon's World, Vimana and Rally Bike
added 2026-12-24/25;
one core,
`syltendo.Toaplan V1`, platform `toaplan1`,
game selected per instance), based on Erin Olafson's (va7deo)
MiSTer core [zerowing](https://github.com/va7deo/zerowing) (GPLv3 — this project
inherits the same license; the OPL2 implementation is LGPLv3+, T80 is
BSD-like, the TMS32010 DSP is IKA32010 (BSD-2-Clause), see the
source headers).

Status: **prototype, hardware tested working 2026-12-24** (loading,
attract, orientation, coin/start, gameplay) — mechanical extraction
of the game logic into a self-contained `toaplan_v1` module, proven
by a cycle-level parity bench against the unmodified MiSTer core in
simulation (Jalon 1), plus an APF top (`hdl/truxton_top.v`, 70 MHz
PLL, Quartus project in `syn/`). Fit and timing on the Pocket
Cyclone V are proven by CI (`.github/workflows/compile.yml`, run
51662960159, 2026-12-24): 7,402 / 18,480 ALMs (40%), 178 / 308 RAM
blocks (58%), worst setup slack +0.781 ns and worst hold slack
+0.277 ns (slow 85 °C model; every corner positive). Getting there
meant moving the program/tile cache tags into synchronous block RAM
(the original asynchronously read tag arrays mapped to registers
behind 1024:1 muxes and alone exceeded the part), constraining the
SDRAM read-data capture and the Pocket bridge CDC paths for this
top's hierarchy, pipelining the single-channel audio gain stage,
and advancing the SDRAM clock from -90° to -120°.
`pocket/package.py` assembles a prototype package (core, instance,
MRA, presets; no ROMs). The game pauses while the Pocket menu is
open, with the frozen image dimmed to 25% brightness behind the
menu (prototype 2026-12-25, hardware test pending), and a
persistent **Turbo Shot**
setting (Off by default, after Difficulty) pulses a held Shot one
frame in five (~11.5 Hz); the second button (Bomb, or Shot
Direction in Hellfire, Shield in Zero Wing) is never pulsed.
Demon's World has no Turbo Shot setting: its PCB already has a
native Rapid Shot button.
On Fire Shark and Truxton the setting is **Turbo Shot
(smart)**: the pulse train suspends itself while Fire Shark's
red flamethrower (it needs Shot held steady to reach full
length) or Truxton's blue homing weapon (releasing Shot
destroys it) is equipped, and resumes for the other weapons,
simulation-proven 2026-12-25, hardware test pending.
Truxton also has non-persistent **Start Stage** (1 Blue,
Yellow, and Red; 2 Orchid and Purple; 3 Poison Asteroid;
4 Galaxy Pool; 5 Magman Asteroid) and
**Start Loop** (1–3) settings after Turbo Shot, simulation-proven
2026-12-25 (Stage 3 / Loop 2); changing Stage or Loop reboots
the game like a DIP change (stretched reset, truxton_reset) and
then goes straight into the chosen stage, skipping the boot
warning and title screen (truxton_autostart; first version
still showed both on hardware, reworked 2026-12-25 with a
longer warning-skip hold and a sequence that waits for the
menu to close and survives a menu-exit reset; that build
still showed both, so the trigger was made robust against
transient Service/DIP gating on menu exit -- change latched
regardless, cancellation only after a sustained 60 frames),
hardware retest pending. Truxton also has a persistent
**Invincibility** setting (Off by default, after Allow Continue),
like the other games: it has no dedicated DIP switch (that bit
is DIP Display), so it forces the Test Mode switch in a real
game only, the game's no-death debug, never at boot and never
in the attract demo, where that switch would enter the service
menu; toggling it does not reboot.
Service Mode and DIP Display share one **Service / DIP Display**
list entry (Off / Service Mode / DIP Display / Both) so the menu
stays within the 16-setting limit; they remain separate
switches, and the MRA keeps them as separate DIP entries.
Hellfire and Zero Wing are horizontal: Shot on B, Shot Direction
(Hellfire) or Shield (Zero Wing) on A, no Rotate screen setting.
Zero Wing also has a (1P) alternative (alternating players,
checkpoints, Cabinet and Allow Continue settings, Region
Japan/USA/Europe), next to the four Fire Shark alternatives (Same! Same!
Same! 2P and 1P, Fire Shark Korea easier and harder).
Both Zero Wing sets have a persistent **Disable Red Flash**
setting after Turbo Shot (Off by default): the arcade game
flashes the screen solid red for one frame on every kill, and
turning the setting on removes that flash without rebooting.
Demon's World is horizontal too: Shot on B, Jump on A, Rapid
Shot on X, no Rotate screen setting; its TMS32010 protection
DSP runs the unpatched program (DSP ROM appended to the .rom),
simulation-proven 2026-12-25, hardware test pending. Set 1 is
the main instance, Sets 2-5 are alternatives.
Rally Bike / Dash Yarou is vertical: Accelerator on B,
Brake on A, Rotate screen ON by default, no Turbo Shot; its
sprite attributes are a directly mapped RAM, unlike the other
games. It launched rotated 90 degrees on hardware
2026-12-25 because it was declared horizontal; fixed, with
the Region label uniform like the other games (Region /
Region Notice everywhere, no Territory), hardware retest
pending.
Vimana is vertical like Fire Shark: Shot on B, Bomb on A,
Rapid Shot on X, Region Japan/USA/Europe/
Hong Kong/Korea/Taiwan (Europe default on the World set);
the Japan set is an alternative. There is no Turbo Shot
setting: Shot B is tap for the twin shot or hold to charge,
so rapid fire is the separate X button instead (Syl,
2026-12-25). Vimana works on hardware; Rapid Shot retest
pending.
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
