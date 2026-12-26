# Toaplan V1 for Analogue Pocket

This is my Analogue Pocket core for Toaplan's V1 arcade hardware. This core plays the eight games made for that board, each as its own entry in the Pocket library:

- **Truxton / Tatsujin**
- **Out Zone**
- **Hellfire**
- **Fire Shark**, with Same! Same! Same! (2P and 1P) and the two Korean versions in Alternatives
- **Zero Wing**, with the 1P version in Alternatives
- **Demon's World**, with Sets 2 to 5 in Alternatives
- **Vimana**, with the Japanese version in Alternatives
- **Rally Bike / Dash Yarou**

## Installing

Unzip the release at the root of your Pocket SD card. No ROMs are included. Your `.rom` files go in `Assets/toaplan1/common/`; the MRA files are next to the game entries in `Assets/toaplan1/syltendo.Toaplan V1/` (and its `_alternatives/` folder) if you need to build a ROM from your own MAME set. A README in `Assets/toaplan1/common/` lists the expected file names and sizes.

The platform image is by **dyreschlock**, used with his permission and credited to him. Thank you!

## Controls

Coin is on Select and Start is on Start in every game.

| Game | B | A | X |
| --- | --- | --- | --- |
| Truxton / Tatsujin | Shot | Bomb | |
| Out Zone | Shot | Bomb | |
| Hellfire | Shot | Shot Direction | |
| Fire Shark and alternatives | Shot | Bomb | |
| Zero Wing and Zero Wing (1P) | Shot | Shield | |
| Demon's World and sets | Shot | Jump | Rapid Shot |
| Vimana and Vimana (Japan) | Shot | Bomb | Rapid Shot |
| Rally Bike / Dash Yarou | Accelerator | Brake | |

## Settings

Each game has its own settings menu with the arcade DIP switches, named in plain words: coinage, Difficulty (Easy / Normal (default) / Hard / Very Hard), lives, bonus life, Region, cabinet, demo sounds, flip screen and service mode where the board has them. The vertical games (Out Zone, Fire Shark, Vimana and Rally Bike) also have **Rotate screen**, on by default so the picture is upright on the Pocket screen. Turn it off if you play docked on a physically rotated screen (TATE), and use Flip Screen to pick the rotation direction. Truxton combines the two into one **Orientation** list instead: Upright (the default), Upright flipped, TATE and TATE flipped. There is no separate handheld/docked profile, so remember to turn Rotate screen (or Orientation back to Upright) on afterwards.

A few additions of mine, all off by default:

- **Turbo Shot** (Out Zone, Hellfire, Zero Wing): holding Shot pulses it about 11.5 times a second. The second button is never pulsed.
- **Turbo Shot (smart)** (Truxton, Fire Shark and alternatives): same idea, but the pulsing suspends itself while a weapon needs Shot held steady — Truxton's blue homing weapon and Fire Shark's red flamethrower — and resumes with the other weapons.
- **Start Stage** and **Start Loop** (Truxton, Hellfire, Out Zone, Zero Wing and Zero Wing (1P), Fire Shark and its Same! Same! Same! and Korea alternatives, Vimana and Vimana (Japan); Demon's World and its sets have Start Stage only, since the game has no loop counter): start at any stage — Truxton's five (1 Blue, Yellow, and Red; 2 Orchid and Purple; 3 Poison Asteroid; 4 Galaxy Pool; 5 Magman Asteroid), Hellfire's six (1 Hoggr; 2 Qat; 3 Syrinx; 4 Lodur; 5 Urd; 6 Pholus), Out Zone's seven (plain numbers; the game has no stage names), Zero Wing's eight (1 Natols; 2 Legrous; 3 Pleades; 4 Aquese; 5 Submarine Tunnel; 6 Barricade Zone; 7 Bellon; 8 Gerbarra), Fire Shark's ten (1 Operation A through 10 Operation J), Vimana's six (plain numbers) or Demon's World's ten (plain numbers) — and loops 1 to 3 where the game loops, at the difficulty a played-through game would have reached. These settings are not saved: every launch starts at Stage 1, Loop 1 unless you change them again. Changing them reboots the game straight into the chosen stage.
- **Weapon** (Truxton): Original (the default, nothing changes), Red - Power Shot, Green - Truxton Beam or Blue - Thunder Laser. Choosing a colour switches your weapon immediately in game, exactly like picking up a capsule, so your power level is kept; every new life then starts with that weapon at level 1, which combines well with Start Stage for practice. Capsules still work normally during a life. This setting is not saved: every launch starts on Original unless you change it again.
- **Invincibility** (every game): the board's no-death debug switch, under one clear name.
- **Disable Red Flash** (Zero Wing and Zero Wing (1P)): removes the one-frame solid red flash the arcade game shows on every kill.

Demon's World and Vimana have no Turbo Shot setting: Demon's World already had a native Rapid Shot button on the PCB, and in Vimana Shot is tap for the twin shot or hold to charge, so rapid fire is the separate X button in both games. Rally Bike has no Turbo Shot either: Accelerator and Brake are held buttons.

Pressing **R** pauses any game: the picture freezes, slightly dimmed, and the sound stops; pressing R again resumes. Either player's R works when docked. The game also pauses while the Pocket menu is open, on a plain black background, and resumes when you close it.

## Known limits

I tested the games on my own Pocket, but not every alternative, region and setting through a full playthrough, and I can't guarantee everything works perfectly through every game.

## Credits and licence

The core itself is not mine: it's a Pocket port of Erin Olafson's (va7deo) MiSTer Toaplan V1 core, [zerowing](https://github.com/va7deo/zerowing), built on Jotego's jtframe framework for the Pocket side. The platform image is by dyreschlock, used with his permission and credited to him. I'm not a developer. AI tools took charge of the technical side, and I did the hardware testing and the choices.

This project is free software under the GNU General Public License, version 3 or later; see [LICENSE](LICENSE) and [NOTICE](NOTICE) for the third-party components and their licences. The platform image is not covered by that licence. No game ROMs are included.

## Source layout

- `src/orig/` — working copy of the upstream MiSTer core used as the parity reference.
- `src/shared/` — sources shared by the reference and Pocket builds.
- `src/extract/` — the extracted Toaplan V1 game logic used by the Pocket core.
- `hdl/` — the Analogue Pocket top level and the additions described above.
- `pocket/` — jtframe Pocket framework sources and `package.py`, which assembles the release zip without ROMs.
- `sim/` — simulation benches. See [SIM.md](SIM.md) for the bench architecture and commands.
