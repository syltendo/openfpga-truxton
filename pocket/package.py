#!/usr/bin/env python3
"""Assemble the Toaplan V1 Pocket release package (no ROMs).

Usage:
    package.py --rbf pocket.rbf --icon icon.bin \
        --platform-image toaplan1.bin --out toaplan1-pocket-v0.1.0.zip

The bitstream comes from CI (syn/output_files/pocket.rbf). APF wants
an RBF_R: the same bitstream with the bits of every byte reversed --
a plain rename of the Quartus .rbf gives "Error in framework - RS:
BRIDGE not responding" on hardware (2026-12-24). The icon is
Syl's signature icon.bin, shared by his other cores. One core,
several games (Syl, 2026-12-24: core renamed Toaplan V1, platform
toaplan1, folder syltendo.Toaplan V1): each instance JSON carries
its game id in MOD bits 7:4 (see truxton_adapter.v; Demon's
World is id 8, MOD 0x8080). Assembled ROMs (truxton.rom
2,113,536 bytes, outzone.rom, outzoneh.rom, hellfire.rom,
hellfire1.rom, zerowing.rom and zerowing1.rom 2,129,920
bytes each, fireshrk.rom and its
alternatives 2,654,208 bytes each, demonwld*.rom 2,134,016
bytes each including the TMS32010 DSP ROM, built from the
user's own zips with the bundled MRAs) belong in
Assets/toaplan1/common/ on the card;
never shipped in this zip.
"""
import argparse
import json
import sys
import xml.etree.ElementTree as ET
import zipfile

PLATFORM = "toaplan1"
CORE = "syltendo.Toaplan V1"
VERSION = "0.2.0"
DATE = "2026-12-26"


def dumps(obj):
    return json.dumps(obj, separators=(",", ":"))


def dip(name, var_id, mask, options, default):
    return {
        "name": name, "id": var_id, "type": "list", "enabled": True,
        "persist": True, "address": "0xfa000000",
        "mask": hex((~mask) & 0xFFFFFFFF),
        "defaultval": default, "value": options[default][1],
        "options": [{"name": n, "value": hex(v)} for n, v in options],
    }


def check(name, var_id, bit, value_on, default_on):
    return {
        "name": name, "id": var_id, "type": "check", "enabled": True,
        "persist": True, "address": "0xfa000000",
        "mask": hex((~(1 << bit)) & 0xFFFFFFFF),
        "defaultval": 1 if default_on else 0,
        "value": value_on, "value_off": 0 if value_on else (1 << bit),
    }


def status_list(name, var_id, shift, options, hi_bit=None):
    """Non-persistent list on free status-word bits (0xfb000000).

    Free status bits never reset via PocketOS, so the HDL
    watches this field and reboots the game itself on a change
    (truxton_reset, Syl 2026-12-25: changing Stage alone must
    not appear to do nothing). Like Salamander's Start
    Stage/Loop it resets to the first option at every launch
    (persist False). Fire Shark's ten stages overflow the
    shared 3-bit stage field (bits 16:14), so hi_bit puts
    stage bit 3 on free status bit 24 (Syl, 2026-12-26);
    the HDL gates that bit with pcb == 5 everywhere it is
    read, so the leaked 1 on games whose presets do not
    cover bit 24 cannot trigger a reset or auto-start there.
    """
    mask = ((1 << 3) - 1) << shift if len(options) > 4 else \
        ((1 << 2) - 1) << shift
    if hi_bit is not None:
        mask |= 1 << hi_bit
    def value(i):
        v = (i & 7) << shift if hi_bit is not None else i << shift
        if hi_bit is not None and i >= 8:
            v |= 1 << hi_bit
        return hex(v)
    return {
        "name": name, "id": var_id, "type": "list", "enabled": True,
        "persist": False, "address": "0xfb000000",
        "mask": hex((~mask) & 0xFFFFFFFF),
        "defaultval": 0, "value": 0,
        "options": [{"name": n, "value": value(i)}
                    for i, n in enumerate(options)],
    }


def validate_interact_preset(preset, expected_order, composed,
                             rotate_default=4, turbo=True,
                             merged_orientation=False):
    """Guard Syl's standing settings rules before packaging.

    No grey/disabled "Default" entry at the bottom of the settings
    (2026-12-24, every core he develops). Removing it is only safe
    because every DIP bit the core consumes (0-23: DSWA, DSWB,
    TJUMP) is covered by a real variable below -- PocketOS composes
    the DIP word starting from all ones, so an uncovered used bit
    would leak 1 (the DIP Display boot screen, 2026-12-24). The
    unused upper byte (bits 24-31) is ignored by the core. Also pin
    the orientation defaults Syl verified on hardware: Rotate
    screen ON (vertical game rotated upright), Flip Screen OFF by
    default; Flip ON is also upright because the scaler rotation
    sense compensates the game's flipped rendering, so a saved
    Flip ON from earlier testing is not a fault. A horizontal game
    (rotate_default=None, Hellfire) gets no Rotate screen entry at
    all: the status bit only gates the scaler rotation when MOD
    bit 0 marks the game vertical (jtframe_pocket_base video_sel),
    so the toggle would do nothing there.
    """
    variables = preset["interact"]["variables"]
    for var in variables:
        if not var.get("enabled", True) or var["name"] == "Default":
            sys.exit(f"grey/disabled settings entry not allowed: "
                     f"{var['name']}")
        if var["type"] == "list":
            names = [opt["name"] for opt in var["options"]]
            if len(names) != len(set(names)):
                sys.exit(f"duplicate option names in {var['name']}: "
                         f"{names}")
    # Difficulty options easiest to hardest top to bottom,
    # base difficulty labelled "(default)" (Syl, 2026-12-25).
    diff = [v for v in variables if v["name"] == "Difficulty"]
    if diff:
        names = [o["name"] for o in diff[0]["options"]]
        marked = [n for n in names if n.endswith(" (default)")]
        if len(marked) != 1 or \
                names[diff[0]["defaultval"]] != marked[0]:
            sys.exit(f"Difficulty must label its default option: "
                     f"{names}")
        # Uniform labels, no rank letters (Syl, 2026-12-25).
        if names != ["Easy", "Normal (default)", "Hard",
                     "Very Hard"]:
            sys.exit(f"Difficulty labels must be uniform: {names}")
        ranks = []
        for n in names:
            low = n.lower()
            ranks.append(0 if "easy" in low else
                         1 if ("normal" in low or "medium" in low)
                         else 3 if ("very hard" in low or
                                    "more difficult" in low or
                                    "hardest" in low) else 2)
        if ranks != sorted(ranks):
            sys.exit(f"Difficulty options must run easiest to "
                     f"hardest: {names}")
    # Uniform Invincibility label (Syl, 2026-12-25): the DSWB
    # bit 14 debug switch is No Hit / No Death Mode /
    # No Death/Stop Mode / Invulnerability depending on the
    # source, same function everywhere.
    for var in variables:
        if "Territory" in var["name"]:
            sys.exit(f"Region label must be uniform: {var['name']}")
        for opt in var.get("options", []):
            if opt["name"] in ("USA-0", "USA-1"):
                sys.exit(f"Region option must be descriptive: "
                         f"{opt['name']}")
        if var["name"] in ("No Hit", "No Death Mode",
                           "No Death/Stop Mode", "Invulnerability"):
            sys.exit(f"Invincibility label must be uniform: "
                     f"{var['name']}")
    for var in variables:
        if var["type"] == "check" and "value_off" not in var:
            sys.exit(f"check {var['name']} missing value_off key")
    by_name = {var["name"]: var for var in variables}
    # Menu order Syl approved 2026-12-24: gameplay first, Region
    # right after Demo Sounds, display group lower, service
    # entries last. Variable ids are unchanged per game so saved
    # settings survive reorders and the Toaplan V1 rename.
    actual_order = [var["name"] for var in variables]
    if actual_order != expected_order:
        sys.exit(f"settings menu order must be {expected_order}, "
                 f"got {actual_order}")
    if merged_orientation:
        # Truxton (Syl, 2026-12-26): Flip Screen + Rotate
        # screen merged into one Orientation list on the
        # status word (bit 2 rotate, bit 23 flip, fed back
        # into DSWA bit 1 by the top level) to free a menu
        # slot for Weapon at the APF maximum. The four
        # choices must reproduce the four old Flip/Rotate
        # combinations, Upright (Rotate ON, Flip OFF) by
        # default, and the DIP Flip bit must stay covered
        # (Cabinet mask widened) so it cannot leak 1.
        if "Flip Screen" in by_name or \
                "Rotate screen" in by_name:
            sys.exit("merged Orientation replaces Flip Screen "
                     "and Rotate screen")
        orient = by_name["Orientation"]
        names = [o["name"] for o in orient["options"]]
        values = [int(o["value"], 16)
                  for o in orient["options"]]
        if names != ["Upright", "Upright flipped", "TATE",
                     "TATE flipped"] or \
                values != [4, (1 << 23) | 4, 0, 1 << 23] or \
                orient["address"] != "0xfb000000" or \
                orient["defaultval"] != 0 or \
                orient["value"] != 4 or \
                not orient["persist"] or \
                int(orient["mask"], 16) != \
                (~((1 << 23) | 4)) & 0xFFFFFFFF:
            sys.exit("Orientation must be the persistent "
                     "status bits 23+2 list, Upright default")
        cabinet = by_name["Cabinet"]
        if int(cabinet["mask"], 16) & 0b10:
            sys.exit("Cabinet mask must cover the DIP Flip "
                     "bit on Truxton")
    elif rotate_default is None:
        if "Rotate screen" in by_name:
            sys.exit("horizontal game must not carry a dead "
                     "Rotate screen entry")
        flip = by_name["Flip Screen"]
        if flip["defaultval"] != 0:
            sys.exit("Flip Screen must default OFF")
    else:
        rotate = by_name["Rotate screen"]
        if rotate["defaultval"] != rotate_default \
                or rotate["value"] != 4:
            sys.exit("Rotate screen must default ON (value 4)")
        flip = by_name["Flip Screen"]
        if flip["defaultval"] != 0:
            sys.exit("Flip Screen must default OFF")
    # Fire Shark and Truxton carry the smart variant (suspended
    # while the red flamethrower / blue homing weapon is
    # equipped, Syl 2026-12-25); same id, address and
    # persistence either way.
    # Demon's World carries no Turbo Shot (Syl, 2026-12-25):
    # the PCB has a native Rapid Shot button, so the setting
    # was redundant. Its preset simply omits the variable and
    # the HDL gates status bit 13 off on pcb 8, since the bit
    # leaks 1 from PocketOS composition when uncovered.
    turbo = by_name.get("Turbo Shot") or by_name.get(
        "Turbo Shot (smart)")
    if turbo is not None and (
            turbo["address"] != "0xfb000000"
            or turbo["defaultval"] != 0
            or turbo["value"] != (1 << 13)
            or turbo["value_off"] != 0
            or not turbo["persist"]):
        sys.exit("Turbo Shot must be a persistent status-bit-13 "
                 "check, Off by default")
    # Zero Wing Disable Red Flash (Syl, 2026-12-25): persistent
    # status-bit-19 check, Off by default (original red kill
    # flash). Only the two Zero Wing presets carry it; on the
    # other games the bit leaks 1 from PocketOS composition and
    # is inert (the HDL filter gates on pcb 0).
    if "Disable Red Flash" in by_name:
        flash = by_name["Disable Red Flash"]
        if (flash["address"] != "0xfb000000"
                or flash["defaultval"] != 0
                or flash["value"] != (1 << 19)
                or flash["value_off"] != 0
                or not flash["persist"]):
            sys.exit("Disable Red Flash must be a persistent "
                     "status-bit-19 check, Off by default")
    # Start Stage / Start Loop (Truxton Syl 2026-12-25, Zero
    # Wing, Hellfire, Out Zone, Fire Shark, Vimana and
    # Demon's World 2026-12-26): status bits 16:14 / 18:17
    # (Fire Shark and Demon's World stage bit 3 on bit 24,
    # ten stages; Demon's World has no Start Loop -- no loop
    # word or rank progression in its program),
    # non-persistent, Stage 1 / Loop 1 by default. Stage
    # names are exact and within the 23-character APF
    # list-option limit.
    if "Start Stage" in by_name:
        stage = by_name["Start Stage"]
        loop = by_name.get("Start Loop")
        stage_names = [o["name"] for o in stage["options"]]
        if stage_names not in (
                ["1 Blue, Yellow, and Red", "2 Orchid and Purple",
                 "3 Poison Asteroid", "4 Galaxy Pool",
                 "5 Magman Asteroid"],
                ["1 Natols", "2 Legrous", "3 Pleades",
                 "4 Aquese", "5 Submarine Tunnel",
                 "6 Barricade Zone", "7 Bellon",
                 "8 Gerbarra"],
                ["1 Hoggr", "2 Qat", "3 Syrinx", "4 Lodur",
                 "5 Urd", "6 Pholus"],
                # Out Zone: seven stages, no established
                # stage names (Shmups Wiki lists Stage 1-7
                # only), so plain numbers.
                ["1", "2", "3", "4", "5", "6", "7"],
                # Fire Shark: ten stages, Operation A-J
                # (Toaplan Wiki stage list).
                ["1 Operation A", "2 Operation B",
                 "3 Operation C", "4 Operation D",
                 "5 Operation E", "6 Operation F",
                 "7 Operation G", "8 Operation H",
                 "9 Operation I", "10 Operation J"],
                # Vimana: six stages, no established stage
                # names, plain numbers.
                ["1", "2", "3", "4", "5", "6"],
                # Demon's World: ten stages, no established
                # stage names, plain numbers.
                ["1", "2", "3", "4", "5", "6", "7", "8",
                 "9", "10"]):
            sys.exit(f"Start Stage names must be exact: "
                     f"{stage_names}")
        # Fire Shark (10 stages) encodes stage bit 3 on free
        # status bit 24; every sibling stays in bits 16:14.
        if len(stage_names) == 10:
            exp_values = [((i & 7) << 14) | ((i >> 3) << 24)
                          for i in range(10)]
            exp_mask = hex((~((7 << 14) | (1 << 24))) & 0xFFFFFFFF)
        else:
            exp_values = [i << 14 for i in range(len(stage_names))]
            exp_mask = hex((~(7 << 14)) & 0xFFFFFFFF)
        if (stage["address"] != "0xfb000000" or stage["persist"]
                or stage["defaultval"] != 0
                or stage["mask"] != exp_mask
                or any(len(n) > 23 for n in stage_names)
                or [int(o["value"], 16) for o in stage["options"]] !=
                exp_values):
            sys.exit("Start Stage must be a non-persistent status "
                     "bits 16:14 list (Fire Shark bit 3 on bit "
                     "24), default Stage 1")
        if loop is not None and \
                (loop["address"] != "0xfb000000" or loop["persist"]
                or loop["defaultval"] != 0
                or [o["name"] for o in loop["options"]] !=
                ["1", "2", "3"]
                or [int(o["value"], 16) for o in loop["options"]] !=
                [i << 17 for i in range(3)]):
            sys.exit("Start Loop must be a non-persistent status "
                     "bits 18:17 list 1-3, default 1")
    if len(variables) > 16:
        sys.exit("APF interact limit is 16 settings")
    # Truxton Invincibility (Syl, 2026-12-25): no dedicated DIP
    # (DSWB bit 6 is DIP Display), so it rides free status bit
    # 20, persistent, Off by default, forcing Test Mode in a
    # real game only, never in the demo (truxton_invincible).
    # The other games' Invincibility
    # is the DSWB bit 14 DIP check at 0xfa000000.
    inv = by_name.get("Invincibility")
    if inv is not None and inv["address"] == "0xfb000000":
        if (inv["defaultval"] != 0 or inv["value"] != (1 << 20)
                or inv["value_off"] != 0 or not inv["persist"]):
            sys.exit("Truxton Invincibility must be a persistent "
                     "status-bit-20 check, Off by default")
    # Truxton Weapon (Syl, 2026-12-26): non-persistent status
    # bits 22:21 list, Original by default (core touches
    # nothing), then the three weapons by colour and name --
    # green is the Truxton Beam, blue the Thunder Laser.
    if "Weapon" in by_name:
        weapon = by_name["Weapon"]
        names = [o["name"] for o in weapon["options"]]
        if names != ["Original", "Red - Power Shot",
                     "Green - Truxton Beam",
                     "Blue - Thunder Laser"] or \
                any(len(n) > 23 for n in names) or \
                weapon["address"] != "0xfb000000" or \
                weapon["persist"] or \
                weapon["defaultval"] != 0 or \
                [int(o["value"], 16)
                 for o in weapon["options"]] != \
                [i << 21 for i in range(4)]:
            sys.exit("Weapon must be the non-persistent status "
                     "bits 22:21 list, Original default")
    if not turbo and ("Turbo Shot" in by_name
                      or "Turbo Shot (smart)" in by_name):
        sys.exit("this game must not carry a Turbo Shot entry")
    covered = 0
    word = 0xFFFFFFFF  # PocketOS composition starts from all ones
    for var in variables:
        if var["address"] != "0xfa000000":
            continue
        mask = int(var["mask"], 16)
        covered |= ~mask & 0xFFFFFFFF
        if var["type"] == "list":
            selected = int(var["options"][var["defaultval"]]["value"], 16)
        else:  # check: defaultval is the on/off state
            selected = var["value"] if var["defaultval"] else var["value_off"]
        word = (word & mask) | selected
    if covered & 0xFFFFFF != 0xFFFFFF:
        sys.exit(f"DIP bits 0-23 not fully covered: {covered:#010x}")
    if word & 0xFFFFFF != composed:
        sys.exit(f"composed DIP defaults must be {composed:#08x}, "
                 f"got {word & 0xFFFFFF:#08x}")


def truxton_preset():
    # DIP layout: DSWA bits 0-7, DSWB bits 8-15, TJUMP bits 16-23.
    # Values and defaults follow MAME's truxton definitions, with the
    # upstream MRA defaults (DSWA=01, DSWB=00, TJUMP=00 = Japan).
    # Orientation is one merged list (Syl, 2026-12-26): status
    # bit 2 rotate + status bit 23 flip, the flip fed back
    # into the game's DSWA bit 1 by the top level. Upright
    # (rotate on, flip off) is the default.
    # Menu order approved by Syl 2026-12-24 (ids unchanged so
    # saved settings survive): gameplay, Region right after Demo
    # Sounds, display group lower, service entries last.
    variables = [
        dip("Coin A", 1, 0x30, [("1 Coin/1 Credit", 0x00),
                                ("1 Coin/2 Credits", 0x10),
                                ("2 Coins/1 Credit", 0x20),
                                ("2 Coins/3 Credits", 0x30)], 0),
        dip("Coin B", 2, 0xC0, [("1 Coin/1 Credit", 0x00),
                                ("1 Coin/2 Credits", 0x40),
                                ("2 Coins/1 Credit", 0x80),
                                ("2 Coins/3 Credits", 0xC0)], 0),
        dip("Difficulty", 3, 0x300, [("Easy", 0x100), ("Normal (default)", 0x000), ("Hard", 0x200), ("Very Hard", 0x300)], 1),
        # Turbo Shot (smart) (Syl, 2026-12-24/25): status word
        # bit 13, like Rotate screen on bit 2, so toggling it
        # does not reset the core the way a DIP-word change
        # would. Persistent, Off by default, right after
        # Difficulty (same convention as Salamander). While On,
        # a held Shot pulses one frame in five (~11.5 Hz); Bomb
        # is never pulsed. Smart: the pulse train suspends
        # itself while the blue homing weapon is equipped
        # (releasing Shot destroys it, like Fire Shark's red
        # flamethrower needs Shot held steady) and resumes
        # for the other weapons.
        {"name": "Turbo Shot (smart)", "id": 13, "type": "check",
         "enabled": True, "persist": True, "address": "0xfb000000",
         "mask": hex((~(1 << 13)) & 0xFFFFFFFF), "defaultval": 0,
         "value": 1 << 13, "value_off": 0},
        # Start Stage / Start Loop (Syl, 2026-12-25): free status
        # bits, non-persistent like Salamander's, right after Turbo
        # Shot. Stage 2-5 start at their stage-music area with the
        # stage music seeded; Loop 2+ also restores the capped
        # rank. Changing Stage/Loop reboots and auto-starts into
        # the chosen stage, skipping warning and title
        # (truxton_autostart). Attract and continue are untouched
        # (see toaplan_v1.sv substitution block).
        # Stage names given by Syl 2026-12-25, numbered like
        # Salamander's; "1 Blue, Yellow, and Red" is exactly the
        # 23-character APF list-option limit.
        status_list("Start Stage", 14, 14,
                    ["1 Blue, Yellow, and Red", "2 Orchid and Purple",
                     "3 Poison Asteroid", "4 Galaxy Pool",
                     "5 Magman Asteroid"]),
        status_list("Start Loop", 15, 17, ["1", "2", "3"]),
        # Weapon (Syl, 2026-12-26): free status bits 22:21,
        # non-persistent like Start Stage/Loop, right after
        # them so the practice combination reads together.
        # Original (default) touches nothing; a colour
        # switches the weapon live in game exactly like a
        # capsule pickup (power level preserved) and
        # reapplies at every respawn at level 1. Changing it
        # does not reboot. Green is the Truxton Beam, blue
        # the Thunder Laser (official names; the feasibility
        # report has the sources).
        status_list("Weapon", 21, 21,
                    ["Original", "Red - Power Shot",
                     "Green - Truxton Beam",
                     "Blue - Thunder Laser"]),
        dip("Lives", 5, 0x3000, [("3", 0x0000), ("5", 0x1000),
                                 ("4", 0x2000), ("2", 0x3000)], 0),
        dip("Bonus Life", 4, 0xC00,
            [("70k 270k 200k+", 0x000), ("50k 200k 150k+", 0x400),
             ("100k Only", 0x800), ("None", 0xC00)], 0),
        check("Allow Continue", 6, 15, 0, True),
        # Invincibility (Syl, 2026-12-25): Truxton has no
        # dedicated invulnerability DIP (DSWB bit 6 is DIP
        # Display, unlike the other games), so this persistent
        # status-bit-20 check forces the Test Mode switch
        # (DSWA bit 2) in a real game only -- the game's
        # no-death debug -- never at boot and never in the
        # attract demo, where it would enter the service menu
        # (truxton_invincible). Toggling it does not reboot.
        # Same menu slot as the other games' Invincibility,
        # after Bonus Life / Allow Continue.
        {"name": "Invincibility", "id": 20, "type": "check",
         "enabled": True, "persist": True, "address": "0xfb000000",
         "mask": hex((~(1 << 20)) & 0xFFFFFFFF), "defaultval": 0,
         "value": 1 << 20, "value_off": 0},
        check("Demo Sounds", 7, 3, 0, True),
        # Region mask covers the whole TJUMP byte so the unused
        # jumper bits 19-23 are forced to 0 instead of leaking 1.
        # The 3-bit region jumper has eight combinations but only
        # four distinct regions (MAME: Japan 0, USA Romstar 1,
        # Europe 2/3/6/7, USA 4/5); the Pocket list offers each
        # region once, at its canonical jumper value, instead of
        # showing Europe four times and USA twice (Syl, 2026-12-24).
        # The MRA below keeps all eight jumper combinations, as the
        # MRA format cannot express a sparse option list.
        dip("Region", 11, 0xFF0000,
            [("Japan", 0x00000), ("USA (Romstar)", 0x10000),
             ("Europe", 0x20000), ("USA", 0x40000)], 0),
        # Cabinet mask also covers DSWA bit 1 (Flip Screen):
        # Flip moved into the Orientation list below (status
        # bit 23, fed back into the DIP by the top level), so
        # the DIP bit itself is forced to 0 here and cannot
        # leak 1 from PocketOS all-ones composition.
        dip("Cabinet", 8, 0x3, [("Cocktail", 0), ("Upright", 1)], 1),
        # Orientation (Syl, 2026-12-26): Flip Screen and
        # Rotate screen merged into one list to free the
        # menu slot Weapon needed at the APF maximum of 16.
        # Status bit 2 = rotate (the old Rotate screen, id 0
        # kept so a saved Rotate value still lands on
        # Upright/TATE), status bit 23 = flip (the old Flip
        # Screen DIP, id 9 retired; a saved Flip ON does not
        # migrate, re-choose Upright flipped once). Upright
        # is the old Rotate ON + Flip OFF default; TATE is
        # Rotate OFF for a physically rotated docked screen,
        # flipped picks the rotation direction.
        {"name": "Orientation", "id": 0, "type": "list",
         "enabled": True, "persist": True,
         "address": "0xfb000000",
         "mask": hex((~((1 << 23) | 4)) & 0xFFFFFFFF),
         "defaultval": 0, "value": 4,
         "options": [{"name": "Upright", "value": hex(4)},
                     {"name": "Upright flipped",
                      "value": hex((1 << 23) | 4)},
                     {"name": "TATE", "value": hex(0)},
                     {"name": "TATE flipped",
                      "value": hex(1 << 23)}]},
        # Service Mode (DSWA bit 2, "NORMAL GAME" on the game's own
        # DIP screen) and DIP Display (DSWB bit 6, overall bit 14)
        # are two different switches, not the same thing: Service
        # Mode is the game's test/service switch, DIP Display only
        # forces the frozen DIP-switch settings screen at boot
        # (in-game pause). Both stay, default off, and DIP Display
        # must be covered by a real variable or PocketOS
        # composition from all ones leaks it ON (hardware,
        # 2026-12-24). They share one list entry since Invincibility
        # took the menu to the APF maximum of 16 settings
        # (2026-12-25): the two switches stay separate choices,
        # including both at once. The MRA keeps them as separate
        # DIP entries.
        dip("Service / DIP Display", 10, 0x4004,
            [("Off", 0), ("Service Mode", 4),
             ("DIP Display", 1 << 14),
             ("Both", 4 | (1 << 14))], 0),
        # No grey "Default" seed entry (Syl's standing rule): every
        # used DIP bit is covered above, proven by
        # validate_interact_preset() on every package build.
    ]
    preset = {"interact": {"magic": "APF_VER_1", "variables": variables,
                           "messages": None}}
    validate_interact_preset(
        preset,
        ["Coin A", "Coin B", "Difficulty", "Turbo Shot (smart)",
         "Start Stage", "Start Loop", "Weapon", "Lives",
         "Bonus Life", "Allow Continue", "Invincibility",
         "Demo Sounds", "Region", "Cabinet", "Orientation",
         "Service / DIP Display"],
        0x000001,  # DSWA=01 DSWB=00 TJUMP=00 (Japan)
        merged_orientation=True)
    return preset


def outzone_preset():
    # DIP layout same bytes as Truxton (DSWA/DSWB/TJUMP), values
    # and defaults from MAME's outzone definitions and the upstream
    # MRA (defaults 00,00,00 = Japan). Differences: no Cabinet
    # (DSWA bit 0 unused), no Allow Continue / DIP Display (DSWB
    # bit 14 is Invincibility, bit 15 unused), Region is a 4-bit
    # jumper with nine distinct regions (Japan repeats at 9-15,
    # offered once). The unused bits 0 and 15 are covered by the
    # Service Mode variable's mask so they cannot leak 1 from
    # PocketOS all-ones composition; no grey Default entry.
    # Menu order mirrors Truxton's approved order.
    variables = [
        dip("Coin A", 1, 0x30, [("1 Coin/1 Credit", 0x00),
                                ("1 Coin/2 Credits", 0x10),
                                ("2 Coins/1 Credit", 0x20),
                                ("2 Coins/3 Credits", 0x30)], 0),
        dip("Coin B", 2, 0xC0, [("1 Coin/1 Credit", 0x00),
                                ("1 Coin/2 Credits", 0x40),
                                ("2 Coins/1 Credit", 0x80),
                                ("2 Coins/3 Credits", 0xC0)], 0),
        dip("Difficulty", 3, 0x300, [("Easy", 0x100), ("Normal (default)", 0x000), ("Hard", 0x200), ("Very Hard", 0x300)], 1),
        {"name": "Turbo Shot", "id": 13, "type": "check",
         "enabled": True, "persist": True, "address": "0xfb000000",
         "mask": hex((~(1 << 13)) & 0xFFFFFFFF), "defaultval": 0,
         "value": 1 << 13, "value_off": 0},
        # Start Stage / Start Loop (Syl, 2026-12-26): free
        # status bits 16:14 / 18:17, non-persistent like
        # Truxton's, right after Turbo Shot. Seven stages
        # with a separate loop word in the program; rank
        # derives from the seeded checkpoint/stage/loop, so
        # Loop 2/3 start at the played-through difficulty.
        # Changing Stage/Loop reboots and auto-starts into
        # the chosen stage (truxton_autostart); attract,
        # continue and join are untouched (outzone_stage).
        # No established stage names exist (Shmups Wiki
        # lists Stage 1-7 only), so plain numbers.
        status_list("Start Stage", 14, 14,
                    ["1", "2", "3", "4", "5", "6", "7"]),
        status_list("Start Loop", 15, 17, ["1", "2", "3"]),
        dip("Lives", 5, 0x3000, [("3", 0x0000), ("5", 0x1000),
                                 ("2", 0x2000), ("1", 0x3000)], 0),
        dip("Bonus Life", 4, 0xC00,
            [("Every 300k", 0x000), ("200k and 500k", 0x400),
             ("300k Only", 0x800), ("None", 0xC00)], 0),
        check("Invincibility", 6, 14, 1 << 14, False),
        check("Demo Sounds", 7, 3, 0, True),
        # Region mask covers the whole TJUMP byte (unused jumper
        # bits forced 0); nine distinct regions, Japan once.
        dip("Region", 11, 0xFF0000,
            [("Japan", 0x00000), ("USA", 0x10000),
             ("Europe", 0x20000), ("Hong Kong", 0x30000),
             ("Korea", 0x40000), ("Taiwan", 0x50000),
             ("Taiwan (Spacy)", 0x60000), ("USA (Romstar)", 0x70000),
             ("Hong Kong & China", 0x80000)], 0),
        check("Flip Screen", 9, 1, 2, False),
        {"name": "Rotate screen", "id": 0, "type": "check",
         "enabled": True, "persist": True, "address": "0xfb000000",
         "mask": hex((~4) & 0xFFFFFFFF), "defaultval": 4, "value": 4,
         "value_off": 0},
        # Service Mode (DSWA bit 2); mask also covers the unused
        # DSWA bit 0 and DSWB bit 15, forced 0 in both states.
        {"name": "Service Mode", "id": 10, "type": "check",
         "enabled": True, "persist": True, "address": "0xfa000000",
         "mask": hex((~(0x8005)) & 0xFFFFFFFF), "defaultval": 0,
         "value": 4, "value_off": 0},
    ]
    preset = {"interact": {"magic": "APF_VER_1", "variables": variables,
                           "messages": None}}
    validate_interact_preset(
        preset,
        ["Coin A", "Coin B", "Difficulty", "Turbo Shot",
         "Start Stage", "Start Loop", "Lives", "Bonus Life",
         "Invincibility", "Demo Sounds", "Region",
         "Flip Screen", "Rotate screen", "Service Mode"],
        0x000000)  # DSWA=00 DSWB=00 TJUMP=00 (Japan)
    return preset


def hellfire_preset(variant="main"):
    # Hellfire (2P set, pcb 3) is horizontal: MOD carries no
    # vertical bit and no dipflip xor (0x8030), Flip Screen is the
    # game's own DIP (DSWA bit 1, cocktail flip, default OFF) and
    # there is no Rotate screen entry -- the status bit only gates
    # the scaler rotation for vertical games, so it would be a
    # dead toggle here. DIP values follow the upstream MRA and
    # the Hellfire DIP sheet, cross-checked against MAME; defaults
    # are the MRA's (00,00,00 = Japan). Menu order mirrors the
    # other games: gameplay first, Turbo Shot after Difficulty,
    # Region right after Demo Sounds, service entry last. The
    # unused DSWA bit 0 and DSWB bit 15 are covered by the Service
    # Mode variable's mask so they cannot leak 1; no grey Default.
    # Alternative (Syl, 2026-12-26): the 1P set (hellfire1),
    # alternating players. Same board/layout; DSWA bit 0 becomes
    # Cabinet (Upright default) and DSWB bit 15 Allow Continue
    # (Yes default), mirroring Zero Wing (1P); Region keeps the
    # fixed TJUMP bits 16,17 wiring with Japan default. Start
    # Stage/Loop ride the same status bits, substituted at the
    # 1P set's own RAM addresses (hellfire_stage, MOD 0x8038).
    variables = [
        # Coinage is region-conditional in MAME (the upstream MRA
        # ids flatten both tables: 7 ids for Coin A, 8 for Coin
        # B). The labels below are the Japan table, matching the
        # default Region and the DIP sheet (Coin B factory setting
        # 1 Coin/2 Credits); USA/Europe swap in the world table
        # (Coin A 1/1, 1/2, 2/1, 2/3; Coin B 1/1, 1/2, 2/1, 2/3),
        # which the Pocket list cannot express per region.
        dip("Coin A", 1, 0x30, [("1 Coin/1 Credit", 0x00),
                                ("2 Coins/1 Credit", 0x10),
                                ("3 Coins/1 Credit", 0x20),
                                ("4 Coins/1 Credit", 0x30)], 0),
        dip("Coin B", 2, 0xC0, [("1 Coin/2 Credits", 0x00),
                                ("1 Coin/3 Credits", 0x40),
                                ("1 Coin/4 Credits", 0x80),
                                ("1 Coin/6 Credits", 0xC0)], 0),
        # Uniform difficulty labels (Syl, 2026-12-25): plain
        # words only, no DIP-sheet rank letters.
        dip("Difficulty", 3, 0x300, [("Easy", 0x100), ("Normal (default)", 0x000), ("Hard", 0x200), ("Very Hard", 0x300)], 1),
        {"name": "Turbo Shot", "id": 13, "type": "check",
         "enabled": True, "persist": True, "address": "0xfb000000",
         "mask": hex((~(1 << 13)) & 0xFFFFFFFF), "defaultval": 0,
         "value": 1 << 13, "value_off": 0},
        # Start Stage / Start Loop (Syl, 2026-12-26): free
        # status bits 16:14 / 18:17, non-persistent like
        # Truxton's, right after Turbo Shot. Six stages with
        # a separate loop word in the program; rank and music
        # derive from the substituted words, so Loop 2/3 start
        # at the played-through difficulty. Changing
        # Stage/Loop reboots and auto-starts into the chosen
        # stage (truxton_autostart); attract, continue and
        # join are untouched (hellfire_stage). Stage names
        # are the six planets' established names (Toaplan
        # Wiki stage list; the arcade program shows only the
        # stage number), numbered like Truxton's.
        status_list("Start Stage", 14, 14,
                    ["1 Hoggr", "2 Qat", "3 Syrinx", "4 Lodur",
                     "5 Urd", "6 Pholus"]),
        status_list("Start Loop", 15, 17, ["1", "2", "3"]),
        # Lives follow the upstream MRA / DIP sheet ("Player"
        # 3,1,2,5); MAME lists 3,5,4,2 for the same bits. The
        # default is 3 under both, so only the non-default labels
        # are in question -- flagged for Syl's hardware check.
        dip("Lives", 5, 0x3000, [("3", 0x0000), ("1", 0x1000),
                                 ("2", 0x2000), ("5", 0x3000)], 0),
        # "Extend" in the upstream MRA; Bonus Life for menu
        # consistency with the other games. The second schedule
        # is 100k, then 350k, then every 250k (MRA: 100k/250k).
        dip("Bonus Life", 4, 0xC00,
            [("70k 270k 200k+", 0x000), ("100k 350k 250k+", 0x400),
             ("100k Only", 0x800), ("200k Only", 0xC00)], 0),
        # 1P set only: Allow Continue (DSWB bit 15, Yes default).
        *([check("Allow Continue", 12, 15, 0, True)]
          if variant == "1p" else []),
        # "No Hit" on the DIP sheet / upstream MRA, Invulnerability
        # in MAME: same DSWB bit 14 debug switch as every other
        # game, uniform label Invincibility (Syl, 2026-12-25).
        check("Invincibility", 6, 14, 1 << 14, False),
        check("Demo Sounds", 7, 3, 0, True),
        # Region is TJUMP jumper bits 16 and 17 (values 0 Japan,
        # 1 USA, 2/3 Europe, per MAME); the mask covers the
        # whole TJUMP byte so the unused jumper bits are forced
        # to 0, and Europe is offered once, at value 2, instead
        # of twice. The MRA below keeps both Europe combinations.
        dip("Region", 11, 0xFF0000,
            [("Japan", 0x00000), ("USA", 0x10000),
             ("Europe", 0x20000)], 0),
        # 1P set only: Cabinet (DSWA bit 0, Upright default),
        # in the display group before Flip Screen.
        *([dip("Cabinet", 8, 0x1,
               [("Cocktail", 0), ("Upright", 1)], 1)]
          if variant == "1p" else []),
        check("Flip Screen", 9, 1, 2, False),
        # Service Mode (DSWA bit 2, "Test Mode" in the upstream
        # MRA); on the main set the mask also covers the unused
        # DSWA bit 0 and DSWB bit 15, forced 0 in both states.
        # On the 1P set those bits are Cabinet / Allow Continue.
        {"name": "Service Mode", "id": 10, "type": "check",
         "enabled": True, "persist": True, "address": "0xfa000000",
         "mask": hex((~(0x0004 if variant == "1p"
                        else 0x8005)) & 0xFFFFFFFF),
         "defaultval": 0, "value": 4, "value_off": 0},
    ]
    preset = {"interact": {"magic": "APF_VER_1", "variables": variables,
                           "messages": None}}
    if variant == "1p":
        validate_interact_preset(
            preset,
            ["Coin A", "Coin B", "Difficulty", "Turbo Shot",
             "Start Stage", "Start Loop", "Lives", "Bonus Life",
             "Allow Continue", "Invincibility", "Demo Sounds",
             "Region", "Cabinet", "Flip Screen", "Service Mode"],
            0x000001,  # DSWA=01 DSWB=00 TJUMP=00 (Japan, Upright)
            rotate_default=None)
    else:
        validate_interact_preset(
            preset,
            ["Coin A", "Coin B", "Difficulty", "Turbo Shot",
             "Start Stage", "Start Loop", "Lives", "Bonus Life",
             "Invincibility", "Demo Sounds", "Region",
             "Flip Screen", "Service Mode"],
            0x000000,  # DSWA=00 DSWB=00 TJUMP=00 (Japan)
            rotate_default=None)  # horizontal: no Rotate entry
    region = next(v for v in variables if v["name"] == "Region")
    region_options = [(o["name"], int(o["value"], 16))
                      for o in region["options"]]
    if region_options != [("Japan", 0x00000), ("USA", 0x10000),
                          ("Europe", 0x20000)]:
        sys.exit(f"Hellfire Region must use TJUMP bits 16,17: "
                 f"{region_options}")
    return preset


def zerowing_preset(variant="main"):
    # Zero Wing (2P set, pcb 0) is horizontal like Hellfire: MOD
    # carries neither the vertical bit nor the dipflip xor
    # (0x8000), Flip Screen is the game's own DIP (DSWA bit 1,
    # default OFF) and there is no Rotate screen entry -- the
    # status bit only gates the scaler rotation for vertical
    # games, so it would be a dead toggle here. DIP values follow
    # MAME's zerowing definitions, cross-checked against the
    # upstream MRA; defaults are the MRA's (00,00,00 = USA).
    # Menu order mirrors Hellfire: gameplay first, Turbo Shot
    # after Difficulty, Region right after Demo Sounds, service
    # entry last. The unused DSWA bit 0 and DSWB bit 15 are
    # covered by the Service Mode variable's mask so they cannot
    # leak 1; no grey Default entry.
    # Alternative (Syl, 2026-12-25): the 1P set (zerowing1),
    # alternating players with checkpoints and full power-down.
    # Same board/layout/MOD; DSWA bit 0 becomes Cabinet, DSWB
    # bit 15 Allow Continue, and Region widens to TJUMP bits
    # 16,17 (Japan 0, USA 1, Europe 2/3). Presented as the
    # Japan set, so Region defaults to Japan and the coin labels
    # below are the non-Europe table, as on the main entry.
    variables = [
        # Coinage is region-conditional in MAME (the upstream MRA
        # ids flatten both tables: 7 ids for Coin A, 8 for Coin
        # B). The labels below are the USA table, matching the
        # default Region; Europe swaps in the other table (Coin A
        # 1/1, 2/1, 3/1, 4/1; Coin B 1/2, 1/3, 1/4, 1/6), which
        # the Pocket list cannot express per region.
        dip("Coin A", 1, 0x30, [("1 Coin/1 Credit", 0x00),
                                ("1 Coin/2 Credits", 0x10),
                                ("2 Coins/1 Credit", 0x20),
                                ("2 Coins/3 Credits", 0x30)], 0),
        dip("Coin B", 2, 0xC0, [("1 Coin/1 Credit", 0x00),
                                ("1 Coin/2 Credits", 0x40),
                                ("2 Coins/1 Credit", 0x80),
                                ("2 Coins/3 Credits", 0xC0)], 0),
        # Uniform difficulty labels (Syl, 2026-12-25).
        dip("Difficulty", 3, 0x300, [("Easy", 0x100), ("Normal (default)", 0x000), ("Hard", 0x200), ("Very Hard", 0x300)], 1),
        {"name": "Turbo Shot", "id": 13, "type": "check",
         "enabled": True, "persist": True, "address": "0xfb000000",
         "mask": hex((~(1 << 13)) & 0xFFFFFFFF), "defaultval": 0,
         "value": 1 << 13, "value_off": 0},
        # Disable Red Flash (Syl, 2026-12-25): both arcade sets
        # flash the screen solid red for one frame on every
        # kill (standalone layer 1 Y scroll write 0x8000, or
        # 0x0680 flipped; ROM 0x188/0x192). Persistent status
        # bit 19, Off by default so the original effect stays;
        # On replaces that write with the remembered scroll
        # shadow in the HDL (zerowing_flash) without rebooting.
        # Right after Turbo Shot, like Truxton's Start
        # Stage/Loop.
        {"name": "Disable Red Flash", "id": 19, "type": "check",
         "enabled": True, "persist": True, "address": "0xfb000000",
         "mask": hex((~(1 << 19)) & 0xFFFFFFFF), "defaultval": 0,
         "value": 1 << 19, "value_off": 0},
        # Start Stage / Start Loop (Syl, 2026-12-26): free
        # status bits 16:14 / 18:17, non-persistent like
        # Truxton's, right after Disable Red Flash. The stage
        # counter is unbounded in the program (loop is
        # counter/8, rank derives from it), so Loop 2/3 start
        # at the played-through difficulty. Changing
        # Stage/Loop reboots and auto-starts into the chosen
        # stage, skipping warning and title
        # (truxton_autostart); attract and continue are
        # untouched (zerowing_stage). Stage names are the
        # eight areas' established names (StrategyWiki /
        # Toaplan Wiki stage lists; the arcade program shows
        # only the stage number), numbered like Truxton's.
        status_list("Start Stage", 14, 14,
                    ["1 Natols", "2 Legrous", "3 Pleades",
                     "4 Aquese", "5 Submarine Tunnel",
                     "6 Barricade Zone", "7 Bellon",
                     "8 Gerbarra"]),
        status_list("Start Loop", 15, 17, ["1", "2", "3"]),
        dip("Lives", 5, 0x3000, [("3", 0x0000), ("5", 0x1000),
                                 ("4", 0x2000), ("2", 0x3000)], 0),
        # "Extend" in the upstream MRA; Bonus Life for menu
        # consistency, schedules from MAME.
        dip("Bonus Life", 4, 0xC00,
            [("200k 700k 500k+", 0x000),
             ("500k 1500k 1000k+", 0x400),
             ("500k Only", 0x800), ("None", 0xC00)], 0),
        # 1P set only: Allow Continue (DSWB bit 15, Yes default).
        *([check("Allow Continue", 12, 15, 0, True)]
          if variant == "1p" else []),
        # "No Death Mode" in the upstream MRA, Invulnerability in
        # MAME: same DSWB bit 14 debug switch, uniform label
        # Invincibility (Syl, 2026-12-25).
        check("Invincibility", 6, 14, 1 << 14, False),
        check("Demo Sounds", 7, 3, 0, True),
        # Region mask covers the whole TJUMP byte so the unused
        # jumper bits are forced to 0 instead of leaking 1.
        # Main 2P set: TJUMP bit 17 (0 USA, 1 Europe). 1P set:
        # bits 16,17 (Japan 0, USA 1, Europe 2 and 3; Europe
        # offered once, at MAME's default value 3).
        dip("Region", 11, 0xFF0000,
            [("Japan", 0x00000), ("USA", 0x10000),
             ("Europe", 0x30000)]
            if variant == "1p" else
            [("USA", 0x00000), ("Europe", 0x20000)], 0),
        # 1P set only: Cabinet (DSWA bit 0, Upright default),
        # in the display group before Flip Screen.
        *([dip("Cabinet", 8, 0x1,
               [("Cocktail", 0), ("Upright", 1)], 1)]
          if variant == "1p" else []),
        check("Flip Screen", 9, 1, 2, False),
        # Service Mode (DSWA bit 2, "Test Mode" in the upstream
        # MRA); on the main set the mask also covers the unused
        # DSWA bit 0 and DSWB bit 15, forced 0 in both states.
        # On the 1P set those bits are Cabinet / Allow Continue.
        {"name": "Service Mode", "id": 10, "type": "check",
         "enabled": True, "persist": True, "address": "0xfa000000",
         "mask": hex((~(0x0004 if variant == "1p"
                        else 0x8005)) & 0xFFFFFFFF),
         "defaultval": 0, "value": 4, "value_off": 0},
    ]
    preset = {"interact": {"magic": "APF_VER_1", "variables": variables,
                           "messages": None}}
    if variant == "1p":
        validate_interact_preset(
            preset,
            ["Coin A", "Coin B", "Difficulty", "Turbo Shot",
             "Disable Red Flash", "Start Stage", "Start Loop",
             "Lives", "Bonus Life", "Allow Continue",
             "Invincibility", "Demo Sounds", "Region", "Cabinet",
             "Flip Screen", "Service Mode"],
            0x000001,  # DSWA=01 DSWB=00 TJUMP=00 (Japan, Upright)
            rotate_default=None)
    else:
        validate_interact_preset(
            preset,
            ["Coin A", "Coin B", "Difficulty", "Turbo Shot",
             "Disable Red Flash", "Start Stage", "Start Loop",
             "Lives", "Bonus Life", "Invincibility",
             "Demo Sounds", "Region", "Flip Screen",
             "Service Mode"],
            0x000000,  # DSWA=00 DSWB=00 TJUMP=00 (USA)
            rotate_default=None)
    return preset


def demonsworld_preset(variant="set12"):
    # Demon's World / Horror Story (TP-016, pcb 8) is horizontal:
    # MOD 0x8080, no Rotate screen entry, Flip Screen default OFF.
    # DIP values/defaults follow MAME. Coinage is conditional in
    # the program (region/jumper tables); the Pocket list cannot
    # express that, so labels follow the default region table
    # for each set group and the limitation is documented here.
    # Sets 1-2 default Region Toaplan (TJUMP=01) with the
    # Europe Coins JP2 jumper forced off by the Region mask;
    # sets 3-5 default World/Taito Japan (TJUMP=02).
    if variant == "set12":
        coin_a = [("1 Coin/1 Credit", 0x00),
                  ("1 Coin/2 Credits", 0x10),
                  ("2 Coins/1 Credit", 0x20),
                  ("2 Coins/3 Credits", 0x30)]
        coin_b = [("1 Coin/1 Credit", 0x00),
                  ("1 Coin/2 Credits", 0x40),
                  ("2 Coins/1 Credit", 0x80),
                  ("2 Coins/3 Credits", 0xC0)]
        territory = dip("Region", 11, 0xFF0000,
                        [("Toaplan", 0x010000),
                         ("Japan/Taito Corp", 0x000000)], 0)
        composed = 0x010000
    else:
        coin_a = [("1 Coin/1 Credit", 0x00),
                  ("2 Coins/1 Credit", 0x10),
                  ("3 Coins/1 Credit", 0x20),
                  ("4 Coins/1 Credit", 0x30)]
        coin_b = [("1 Coin/2 Credits", 0x00),
                  ("1 Coin/3 Credits", 0x40),
                  ("1 Coin/4 Credits", 0x80),
                  ("1 Coin/6 Credits", 0xC0)]
        territory = dip("Region", 11, 0xFF0000,
                        [("World/Taito Japan", 0x020000),
                         ("US/Toaplan", 0x030000),
                         ("US/Taito America", 0x010000),
                         ("Japan/Taito Corp", 0x000000)], 0)
        composed = 0x020000
    variables = [
        dip("Coin A", 1, 0x30, coin_a, 0),
        dip("Coin B", 2, 0xC0, coin_b, 0),
        dip("Difficulty", 3, 0x300, [("Easy", 0x100), ("Normal (default)", 0x000), ("Hard", 0x200), ("Very Hard", 0x300)], 1),
        # No Turbo Shot here (Syl, 2026-12-25): the PCB's
        # native Rapid Shot button already covers it.
        # Start Stage (Syl, 2026-12-26): ten stages, plain
        # numbers (no established names), non-persistent;
        # no Start Loop (no loop word/rank progression).
        status_list("Start Stage", 14, 14,
                    [str(i) for i in range(1, 11)], hi_bit=24),
        dip("Lives", 5, 0x3000, [("3", 0x0000), ("5", 0x1000),
                                 ("2", 0x2000), ("1", 0x3000)], 0),
        dip("Bonus Life", 4, 0xC00,
            [("30K, every 100K", 0x000), ("50K and 100K", 0x400),
             ("100K Only", 0x800), ("None", 0xC00)], 0),
        check("Invincibility", 6, 14, 1 << 14, False),
        check("Demo Sounds", 7, 3, 0, True),
        territory,
        check("Flip Screen", 9, 1, 2, False),
        # Service Mode mask also covers unused DSWA bit 0 and
        # DSWB bit 15, forced 0 in both states; no grey Default.
        {"name": "Service Mode", "id": 10, "type": "check",
         "enabled": True, "persist": True, "address": "0xfa000000",
         "mask": hex((~(0x8005)) & 0xFFFFFFFF), "defaultval": 0,
         "value": 4, "value_off": 0},
    ]
    preset = {"interact": {"magic": "APF_VER_1", "variables": variables,
                           "messages": None}}
    validate_interact_preset(
        preset,
        ["Coin A", "Coin B", "Difficulty", "Start Stage",
         "Lives", "Bonus Life", "Invincibility", "Demo Sounds",
         "Region", "Flip Screen", "Service Mode"],
        composed,
        rotate_default=None)
    return preset


def fireshark_preset(variant="main"):
    # Fire Shark (TP-017, pcb 5) is vertical like Truxton/Out
    # Zone: MOD 0x8055 (vertical + dipflip xor + pcb 5), Flip
    # Screen is DSWA bit 1 ("Screen Rotation" in the upstream
    # MRA), Rotate screen defaults ON. DIP values follow the
    # upstream MRA, except Region defaults to Europe as in
    # MAME (DSWA=00, DSWB=00, TJUMP=02). Menu order mirrors the other games: gameplay first,
    # Turbo Shot (smart) after Difficulty, Region right after Demo
    # Sounds, display group lower, service entry last. The
    # unused DSWA bit 0 is covered by the Service Mode variable's
    # mask so it cannot leak 1; no grey Default entry.
    # Alternatives (Syl, 2026-12-24, curated four since the
    # Jiao! Jiao! Jiao! China set was dropped 2026-12-25 as a
    # coinage-only duplicate of Same! 2P): Same! Same! Same!
    # 2P/1P, Fire Shark Korea easier/harder. Same
    # board/layout/MOD; only the TJUMP byte
    # (and, on the 1P set, Cabinet, the absent coin DIPs and
    # MOD bit 3 flagging its shifted player struct for the
    # smart-Turbo snoop) differs, per MAME's toaplan1
    # definitions.
    variables = []
    if variant != "cabinet":
        # Coinage differs from Truxton: Coin A counts coins per
        # credit, Coin B credits per coin (upstream MRA ids).
        variables += [
            dip("Coin A", 1, 0x30, [("1 Coin/1 Credit", 0x00),
                                    ("2 Coins/1 Credit", 0x10),
                                    ("3 Coins/1 Credit", 0x20),
                                    ("4 Coins/1 Credit", 0x30)], 0),
            dip("Coin B", 2, 0xC0, [("1 Coin/2 Credits", 0x00),
                                    ("1 Coin/3 Credits", 0x40),
                                    ("1 Coin/4 Credits", 0x80),
                                    ("1 Coin/6 Credits", 0xC0)], 0),
        ]
    if variant == "main":
        region_vars = [
            dip("Region", 11, 0xFE0000,
                [("Europe", 0x20000), ("USA", 0x40000),
                 ("USA (Romstar)", 0x00000)], 0),
            # Region Notice is inverted (bit 16 = 0 shows it).
            # The APF key is value_off, not valueoff: with the
            # wrong key PocketOS used 0 for both states and the
            # toggle stayed ON (Syl, 2026-12-24).
            check("Region Notice", 8, 16, 0, True),
        ]
    elif variant == "territory":
        # Same 2P / Korea sets: no Region jumper; Region
        # Notice is TJUMP bits 16,17 (0 = show, 3 = hide in
        # MAME). Mask covers the whole TJUMP byte.
        region_vars = [
            {"name": "Region Notice", "id": 8, "type": "check",
             "enabled": True, "persist": True,
             "address": "0xfa000000",
             "mask": hex((~0xFF0000) & 0xFFFFFFFF),
             "defaultval": 1, "value": 0, "value_off": 0x30000},
        ]
    elif variant == "cabinet":
        # Same 1P set: Cabinet is DSWA bit 0 (Upright default),
        # no coin DIPs (DSWA bits 4-7 unknown) and no TJUMP use;
        # the Cabinet mask covers those unused bits so they are
        # forced to 0 instead of leaking 1.
        region_vars = [
            dip("Cabinet", 8, 0xFF00F1,
                [("Cocktail", 0), ("Upright", 1)], 1),
        ]
    else:
        raise ValueError(f"unknown fireshark variant {variant!r}")
    variables += [
        # Uniform difficulty labels (Syl, 2026-12-25): plain
        # words only, no DIP-sheet rank letters.
        dip("Difficulty", 3, 0x300, [("Easy", 0x100), ("Normal (default)", 0x000), ("Hard", 0x200), ("Very Hard", 0x300)], 1),
        # Smart turbo (Syl, 2026-12-25): the red weapon is a
        # continuous flamethrower that needs Shot held steady
        # to reach full length, so the core suspends the pulse
        # train while it is equipped (work-RAM snoop,
        # fireshark_red) and resumes it for blue/green. Same
        # status bit 13 as the other games' Turbo Shot.
        {"name": "Turbo Shot (smart)", "id": 13, "type": "check",
         "enabled": True, "persist": True, "address": "0xfb000000",
         "mask": hex((~(1 << 13)) & 0xFFFFFFFF), "defaultval": 0,
         "value": 1 << 13, "value_off": 0},
        # Start Stage / Start Loop (Syl, 2026-12-26): free
        # status bits 16:14 / 18:17 like the sibling games,
        # non-persistent, right after Turbo Shot (smart). Ten
        # stages (Operation A-J, Toaplan Wiki) overflow the
        # 3-bit stage field, so stage bit 3 rides free status
        # bit 24 (hi_bit), gated to pcb 5 in the HDL. Main set
        # reaches the APF limit of 16 settings with these two;
        # Flip Screen and Rotate screen stay separate.
        status_list("Start Stage", 14, 14,
                    ["1 Operation A", "2 Operation B",
                     "3 Operation C", "4 Operation D",
                     "5 Operation E", "6 Operation F",
                     "7 Operation G", "8 Operation H",
                     "9 Operation I", "10 Operation J"],
                    hi_bit=24),
        status_list("Start Loop", 15, 17, ["1", "2", "3"]),
        # "Hero Counts" in the upstream MRA.
        dip("Lives", 5, 0x3000, [("3", 0x0000), ("5", 0x1000),
                                 ("4", 0x2000), ("2", 0x3000)], 0),
        # "Extend" in the upstream MRA.
        dip("Bonus Life", 4, 0xC00,
            [("70k/200k", 0x000), ("50k/150k", 0x400),
             ("100k", 0x800), ("None", 0xC00)], 0),
        # "Continue Play" in the upstream MRA.
        check("Allow Continue", 6, 15, 0, True),
        # "No Death/Stop Mode" upstream: same DSWB bit 14 debug
        # switch, uniform label Invincibility (Syl, 2026-12-25);
        # also enables the P2-Start pause and debug combos.
        check("Invincibility", 12, 14, 1 << 14, False),
        # "Advertise Sound" in the upstream MRA.
        check("Demo Sounds", 7, 3, 0, True),
        # Region is TJUMP bits 17,18; the mask also covers the
        # unused jumper bits 19-23, forced to 0. Bit 16 is the
        # separate Region Notice check below. MAME's names
        # for the three jumper values are Europe (02, default),
        # USA (04) and USA (Romstar) (00); the upstream MRA's
        # USA-0/USA-1 labels hid that the first is Romstar.
        ] + region_vars + [
        check("Flip Screen", 9, 1, 2, False),
        {"name": "Rotate screen", "id": 0, "type": "check",
         "enabled": True, "persist": True, "address": "0xfb000000",
         "mask": hex((~4) & 0xFFFFFFFF), "defaultval": 4, "value": 4,
         "value_off": 0},
        # Service Mode (DSWA bit 2, "Test Mode" in the upstream
        # MRA); mask also covers the unused DSWA bit 0, forced 0
        # in both states.
        {"name": "Service Mode", "id": 10, "type": "check",
         "enabled": True, "persist": True, "address": "0xfa000000",
         # Cabinet variant: bit 0 is Cabinet, not unused.
         "mask": hex((~(0x0004 if variant == "cabinet"
                        else 0x0005)) & 0xFFFFFFFF),
         "defaultval": 0, "value": 4, "value_off": 0},
    ]
    preset = {"interact": {"magic": "APF_VER_1", "variables": variables,
                           "messages": None}}
    base = ["Difficulty", "Turbo Shot (smart)", "Start Stage",
            "Start Loop", "Lives",
            "Bonus Life", "Allow Continue", "Invincibility",
            "Demo Sounds"]
    tail = ["Flip Screen", "Rotate screen", "Service Mode"]
    orders = {
        "main": (["Coin A", "Coin B"] + base +
                 ["Region", "Region Notice"] + tail, 0x020000),
        "territory": (["Coin A", "Coin B"] + base +
                      ["Region Notice"] + tail, 0x000000),
        "cabinet": (base + ["Cabinet"] + tail, 0x000001),
    }
    order, composed = orders[variant]
    validate_interact_preset(preset, order, composed)
    return preset


def vimana_preset(region_default=2):
    # Vimana (TP-019, pcb 6) is vertical like Fire Shark: MOD
    # 0x8065, Flip Screen DSWA bit 1, Rotate screen ON. DSWB and
    # TJUMP are wired inverted on the board; the preset values
    # are the pre-inversion switch bytes, exactly as MAME's DIP
    # definitions and the upstream MRA list them (the core
    # inverts on Z80 read). Coinage is region-conditional like
    # Hellfire (upstream MRA ids flatten both tables); labels are
    # the Japan table. Region is the 4-bit TJUMP jumper (MAME
    # mask 0x0f; the upstream MRA's bits="16,19" with 16 ids is
    # shorthand) -- distinct regions offered once. Default
    # Europe (TJUMP 02) for the World set per MAME, Japan (00)
    # for the Japan alternative. Unused DSWA bit 0 covered by
    # the Service Mode mask. No Turbo Shot setting (Syl,
    # 2026-12-25): Shot B must stay free to tap for the twin
    # shot or hold to charge; Rapid Shot is a separate button
    # on X instead (INPUT_VIMANA, pulsed in truxton_top).
    regions = [("Japan", 0x00000), ("USA", 0x10000),
               ("Europe", 0x20000), ("Hong Kong", 0x30000),
               ("Korea", 0x40000), ("Taiwan", 0x50000)]
    variables = [
        dip("Coin A", 1, 0x30, [("1 Coin/1 Credit", 0x00),
                                ("2 Coins/1 Credit", 0x10),
                                ("3 Coins/1 Credit", 0x20),
                                ("4 Coins/1 Credit", 0x30)], 0),
        dip("Coin B", 2, 0xC0, [("1 Coin/2 Credits", 0x00),
                                ("1 Coin/3 Credits", 0x40),
                                ("1 Coin/4 Credits", 0x80),
                                ("1 Coin/6 Credits", 0xC0)], 0),
        dip("Difficulty", 3, 0x300, [("Easy", 0x100), ("Normal (default)", 0x000), ("Hard", 0x200), ("Very Hard", 0x300)], 1),
        # Start Stage / Start Loop (Syl, 2026-12-26): six
        # stages, plain numbers (no established names),
        # non-persistent, right after Difficulty where the
        # siblings put Turbo Shot (Vimana has none).
        status_list("Start Stage", 14, 14,
                    [str(i) for i in range(1, 7)]),
        status_list("Start Loop", 15, 17, ["1", "2", "3"]),
        dip("Lives", 5, 0x3000, [("3", 0x0000), ("5", 0x1000),
                                 ("4", 0x2000), ("2", 0x3000)], 0),
        dip("Bonus Life", 4, 0xC00,
            [("70k/200k", 0x000), ("100k/250k", 0x400),
             ("100k Only", 0x800), ("200k Only", 0xC00)], 0),
        check("Allow Continue", 6, 15, 0, True),
        check("Invincibility", 12, 14, 1 << 14, False),
        check("Demo Sounds", 7, 3, 0, True),
        dip("Region", 11, 0xFF0000, regions, region_default),
        check("Flip Screen", 9, 1, 2, False),
        {"name": "Rotate screen", "id": 0, "type": "check",
         "enabled": True, "persist": True, "address": "0xfb000000",
         "mask": hex((~4) & 0xFFFFFFFF), "defaultval": 4, "value": 4,
         "value_off": 0},
        {"name": "Service Mode", "id": 10, "type": "check",
         "enabled": True, "persist": True, "address": "0xfa000000",
         "mask": hex((~0x0005) & 0xFFFFFFFF),
         "defaultval": 0, "value": 4, "value_off": 0},
    ]
    preset = {"interact": {"magic": "APF_VER_1", "variables": variables,
                           "messages": None}}
    validate_interact_preset(
        preset,
        ["Coin A", "Coin B", "Difficulty", "Start Stage",
         "Start Loop", "Lives", "Bonus Life", "Allow Continue",
         "Invincibility", "Demo Sounds", "Region",
         "Flip Screen", "Rotate screen", "Service Mode"],
        regions[region_default][1], turbo=False)
    return preset


def rallybike_preset():
    # Rally Bike / Dash Yarou (TP-012, pcb 7) is vertical
    # (Syl hardware 2026-12-25: declared horizontal it launched
    # rotated 90 degrees CW with no setting to fix it):
    # MOD 0x8075, Rotate screen ON, and no Turbo Shot
    # (button 0 is Accelerator; the top also gates turbo off
    # for pcb 7). Table Type DSWA bit 0 defaults Upright (both
    # players share one controller, turn-based). Region is
    # DSWB bits 12,13; DSWB bits 10,11 and the whole TJUMP byte
    # are unused and covered by the Region mask. Defaults
    # follow the upstream MRA (DSWA=01, DSWB=00). The two USA
    # regions are Taito America (01) and Romstar (11) per MAME;
    # the upstream USA/USA-1 labels said nothing (Syl,
    # 2026-12-25).
    variables = [
        dip("Coin A", 1, 0x30, [("1 Coin/1 Credit", 0x00),
                                ("2 Coins/1 Credit", 0x10),
                                ("3 Coins/1 Credit", 0x20),
                                ("4 Coins/1 Credit", 0x30)], 0),
        dip("Coin B", 2, 0xC0, [("1 Coin/2 Credits", 0x00),
                                ("1 Coin/3 Credits", 0x40),
                                ("1 Coin/4 Credits", 0x80),
                                ("1 Coin/6 Credits", 0xC0)], 0),
        dip("Difficulty", 3, 0x300, [("Easy", 0x100), ("Normal (default)", 0x000), ("Hard", 0x200), ("Very Hard", 0x300)], 1),
        check("Allow Continue", 6, 15, 0, True),
        check("DIP Display", 12, 14, 1 << 14, False),
        check("Demo Sounds", 7, 3, 0, True),
        dip("Region", 11, 0xFF3C00,
            [("Japan", 0x0000), ("USA (Taito America)", 0x1000),
             ("Europe", 0x2000), ("USA (Romstar)", 0x3000)], 0),
        dip("Cabinet", 8, 0x0001,
            [("Cocktail", 0), ("Upright", 1)], 1),
        check("Flip Screen", 9, 1, 2, False),
        {"name": "Rotate screen", "id": 0, "type": "check",
         "enabled": True, "persist": True, "address": "0xfb000000",
         "mask": hex((~4) & 0xFFFFFFFF), "defaultval": 4, "value": 4,
         "value_off": 0},
        {"name": "Service Mode", "id": 10, "type": "check",
         "enabled": True, "persist": True, "address": "0xfa000000",
         "mask": hex((~0x0004) & 0xFFFFFFFF),
         "defaultval": 0, "value": 4, "value_off": 0},
    ]
    preset = {"interact": {"magic": "APF_VER_1", "variables": variables,
                           "messages": None}}
    validate_interact_preset(
        preset,
        ["Coin A", "Coin B", "Difficulty", "Allow Continue",
         "DIP Display", "Demo Sounds", "Region", "Cabinet",
         "Flip Screen", "Rotate screen", "Service Mode"],
        0x000001,  # DSWA=01 (Upright) DSWB=00 TJUMP=00
        turbo=False)
    return preset


MRA = """<misterromdescription>
    <name>Truxton / Tatsujin</name>
    <setname>truxton</setname>
    <rbf>toaplan1</rbf>
    <mameversion>0254</mameversion>
    <year>1988</year>
    <manufacturer>Toaplan / Taito Corporation</manufacturer>
    <players>2</players>
    <joystick>8-way</joystick>
    <rotation>Vertical (CCW)</rotation>
    <region>Japan</region>

    <switches default="01,00,00,00,00,00,00,00">
        <dip name="Cabinet" bits="0" ids="Cocktail,Upright"/>
        <dip name="Flip Screen" bits="1" ids="Off,On"/>
        <dip name="Service Mode" bits="2" ids="Off,On"/>
        <dip name="Demo Sounds" bits="3" ids="On,Off"/>
        <dip name="Coin A" bits="4,5" ids="1/1,1/2,2/1,2/3"/>
        <dip name="Coin B" bits="6,7" ids="1/1,1/2,2/1,2/3"/>
        <dip name="Difficulty" bits="8,9" ids="Normal (default),Easy,Hard,Very Hard"/>
        <dip name="Bonus Life" bits="10,11" ids="70k 270k 200k+,50k 200k 150k+,100k Only,None"/>
        <dip name="Lives" bits="12,13" ids="3,5,4,2"/>
        <dip name="DIP Display" bits="14" ids="Off,On"/>
        <dip name="Allow Continue" bits="15" ids="Yes,No"/>
        <dip name="Region" bits="16,17,18" ids="Japan,USA (Romstar),Europe,Europe,USA,USA,Europe,Europe"/>
    </switches>

    <buttons names="Shot,Bomb,Rapid Shot,-,P1 Start,P2 Start,Coin A,Coin B,Pause" default="B,A,X,Y,R,Start"/>

    <rom index="1">
        <part>04</part>
    </rom>

    <rom index="0" zip="truxton.zip" md5="None">
        <!-- maincpu - starts at 0x0 -->
        <interleave output="16">
            <part name="b65_11.7k" crc="1a62379a" map="01"/>
            <part name="b65_10.7l" crc="aff5195d" map="10"/>
        </interleave>
        <part repeat="0x40000"> FF</part>

        <!-- gfx1 - starts at 0x80000 -->
        <interleave output="32">
            <part name="b65_08.13e" crc="d2315b37" map="0001"/>
            <part name="b65_07.11e" crc="fb83252a" map="0010"/>
            <part name="b65_06.10e" crc="36cedcbe" map="0100"/>
            <part name="b65_05.8e" crc="81cd95f1" map="1000"/>
        </interleave>
        <part repeat="0x80000"> FF</part>

        <!-- gfx2 - starts at 0x180000 -->
        <interleave output="32">
            <part name="b65_04.20c" crc="8c6ff461" map="0001"/>
            <part name="b65_03.20b" crc="58b1350b" map="0010"/>
            <part name="b65_02.20ab" crc="1dd55161" map="0100"/>
            <part name="b65_01.20a" crc="e974937f" map="1000"/>
        </interleave>

        <!-- audiocpu - starts at 0x200000 -->
        <part name="b65_09.2f" crc="1bdd4ddc"/>

        <!-- Total 0x204000 bytes -->
    </rom>
</misterromdescription>
"""

MRA_OUTZONE = """<misterromdescription>
    <name>Out Zone</name>
    <setname>outzone</setname>
    <rbf>toaplan1</rbf>
    <mameversion>0254</mameversion>
    <year>1990</year>
    <manufacturer>Toaplan</manufacturer>
    <players>2</players>
    <joystick>8-way</joystick>
    <rotation>Vertical (CCW)</rotation>
    <region>Japan</region>

    <switches default="00,00,00,00,00,00,00,00">
        <dip name="Flip Screen" bits="1" ids="Off,On"/>
        <dip name="Service Mode" bits="2" ids="Off,On"/>
        <dip name="Demo Sounds" bits="3" ids="On,Off"/>
        <dip name="Coin A" bits="4,5" ids="1/1,1/2,2/1,2/3"/>
        <dip name="Coin B" bits="6,7" ids="1/1,1/2,2/1,2/3"/>
        <dip name="Difficulty" bits="8,9" ids="Normal (default),Easy,Hard,Very Hard"/>
        <dip name="Bonus Life" bits="10,11" ids="Every 300k,200k and 500k,300k Only,None"/>
        <dip name="Lives" bits="12,13" ids="3,5,2,1"/>
        <dip name="Invincibility" bits="14" ids="Off,On"/>
        <dip name="Region" bits="16,17,18,19" ids="Japan,USA,Europe,Hong Kong,Korea,Taiwan,Taiwan (Spacy),USA (Romstar),Hong Kong and China,Japan,Japan,Japan,Japan,Japan,Japan,Japan"/>
    </switches>

    <buttons names="Shot,Bomb,Rapid Shot,-,P1 Start,P2 Start,Coin A,Coin B,Pause" default="B,A,X,Y,R,Start"/>

    <rom index="1">
        <part>02</part>
    </rom>

    <rom index="0" zip="outzone.zip" md5="None">
        <!-- maincpu - starts at 0x0 -->
        <interleave output="16">
            <part name="tp_018_08.bin" crc="127a38d7" map="01"/>
            <part name="tp_018_07.bin" crc="9704db16" map="10"/>
        </interleave>
        <part repeat="0x40000"> FF</part>

        <!-- gfx1 - starts at 0x80000 -->
        <interleave output="32">
            <part name="tp-018_rom5.bin" crc="c64ec7b6" map="0021"/>
            <part name="tp-018_rom6.bin" crc="64b6c5ac" map="2100"/>
        </interleave>

        <!-- gfx2 - starts at 0x180000 -->
        <interleave output="32">
            <part name="tp-018_rom2.bin" crc="6bb72d16" map="0001"/>
            <part name="tp-018_rom1.bin" crc="0934782d" map="0010"/>
            <part name="tp-018_rom3.bin" crc="ec903c07" map="0100"/>
            <part name="tp-018_rom4.bin" crc="50cbf1a8" map="1000"/>
        </interleave>

        <!-- audiocpu - starts at 0x200000 -->
        <part name="tp_018_09.bin" crc="73d8e235"/>

        <!-- Total 0x208000 bytes -->
    </rom>
</misterromdescription>
"""

# Out Zone (Harder) alternative MRA (Syl, 2026-12-26): same
# board/layout/MOD and switches as the main set; only the
# program pair differs. Mind the map order: in MAME the
# harder parts sit at the opposite offsets from the main
# set's (tp_018_07h at maincpu offset 0, tp_018_08h at
# offset 1), so 07h takes map 01 and 08h map 10 -- the
# reverse of the main set's 08/07 naming. The RAM layout
# and start handler are byte-identical to the main set's,
# so Start Stage/Loop substitution works unchanged.
MRA_OUTZONEH = (MRA_OUTZONE
    .replace("<name>Out Zone</name>",
             "<name>Out Zone (Harder)</name>")
    .replace("<setname>outzone</setname>",
             "<setname>outzoneh</setname>")
    .replace('zip="outzone.zip"', 'zip="outzoneh.zip"')
    .replace('<part name="tp_018_08.bin" crc="127a38d7" map="01"/>',
             '<part name="tp_018_07h.6h" crc="0c2ac02d" map="01"/>')
    .replace('<part name="tp_018_07.bin" crc="9704db16" map="10"/>',
             '<part name="tp_018_08h.6f" crc="ca7e48aa" map="10"/>'))

# Hellfire part names below are the merged hellfire.zip names
# (b90_14.10m etc); the upstream MRA names the same CRCs
# b90_14.0, b90_15.1, ... Coin ids are the Japan table only: the
# upstream ids flatten MAME's region-conditional coinage into
# 7/8 entries for a 2-bit switch, which no MRA reader can show.
MRA_HELLFIRE = """<misterromdescription>
    <name>Hellfire (2P Set)</name>
    <setname>hellfire</setname>
    <rbf>toaplan1</rbf>
    <mameversion>0254</mameversion>
    <year>1989</year>
    <manufacturer>Toaplan (Taito License)</manufacturer>
    <players>2</players>
    <joystick>8-way</joystick>
    <rotation>Vertical (CCW)</rotation>
    <region>Japan</region>

    <switches default="00,00,00,00,00,00,00,00">
        <dip name="Flip Screen" bits="1" ids="Off,On"/>
        <dip name="Service Mode" bits="2" ids="Off,On"/>
        <dip name="Demo Sounds" bits="3" ids="On,Off"/>
        <dip name="Coin A" bits="4,5" ids="1/1,2/1,3/1,4/1"/>
        <dip name="Coin B" bits="6,7" ids="1/2,1/3,1/4,1/6"/>
        <dip name="Difficulty" bits="8,9" ids="Normal (default),Easy,Hard,Very Hard"/>
        <dip name="Bonus Life" bits="10,11" ids="70k 270k 200k+,100k 350k 250k+,100k Only,200k Only"/>
        <dip name="Lives" bits="12,13" ids="3,1,2,5"/>
        <dip name="Invincibility" bits="14" ids="Off,On"/>
        <dip name="Region" bits="16,17" ids="Japan,USA,Europe,Europe"/>
    </switches>

    <buttons names="Shot,Shot Direction,-,-,P1 Start,P2 Start,Coin A,Coin B,Pause" default="B,A,X,Y,R,Start"/>

    <rom index="1">
        <part>03</part>
    </rom>

    <rom index="0" zip="hellfire.zip" md5="None">
        <!-- maincpu - starts at 0x0 -->
        <interleave output="16">
            <part name="b90_14.10m" crc="101df9f5" map="01"/>
            <part name="b90_15.9m" crc="e67fd452" map="10"/>
        </interleave>
        <part repeat="0x40000"> FF</part>

        <!-- gfx1 - starts at 0x80000 -->
        <interleave output="32">
            <part name="b90_04.7x" crc="ea6150fc" map="0001"/>
            <part name="b90_05.7v" crc="bb52c507" map="0010"/>
            <part name="b90_06.7t" crc="cf5b0252" map="0100"/>
            <part name="b90_07.7r" crc="b98af263" map="1000"/>
        </interleave>
        <part repeat="0x80000"> FF</part>

        <!-- gfx2 - starts at 0x180000 -->
        <interleave output="32">
            <part name="b90_11.3a" crc="c33e543c" map="0001"/>
            <part name="b90_10.3c" crc="35fd1092" map="0010"/>
            <part name="b90_09.3d" crc="cf01009e" map="0100"/>
            <part name="b90_08.3f" crc="3404a5e3" map="1000"/>
        </interleave>

        <!-- audiocpu - starts at 0x200000 -->
        <part name="b90_03.11e" crc="4058fa67"/>

        <!-- Total 0x208000 bytes -->
    </rom>
</misterromdescription>
"""

# Hellfire (1P set) alternative MRA (Syl, 2026-12-26): same
# layout as the 2P set in this core (audio at 0x200000, total
# 0x208000); only the program pair and the Cabinet / Allow
# Continue switches differ. Region keeps the fixed TJUMP
# bits 16,17 wiring (Japan default), inherited from the main
# set's correction. Rotation is Horizontal (the main set's
# MRA still says Vertical (CCW), a metadata leftover).
MRA_HELLFIRE1 = (MRA_HELLFIRE
    .replace("<name>Hellfire (2P Set)</name>",
             "<name>Hellfire (1P Set)</name>")
    .replace("<setname>hellfire</setname>",
             "<setname>hellfire1</setname>")
    .replace("<rotation>Vertical (CCW)</rotation>",
             "<rotation>Horizontal</rotation>")
    .replace('<switches default="00,00,00,00,00,00,00,00">',
             '<switches default="01,00,00,00,00,00,00,00">\n'
             '        <dip name="Cabinet" bits="0" '
             'ids="Cocktail,Upright"/>')
    .replace('<dip name="Region" bits="16,17" ids="Japan,USA,Europe,Europe"/>',
             '<dip name="Allow Continue" bits="15" '
             'ids="Yes,No"/>\n'
             '        <dip name="Region" bits="16,17" '
             'ids="Japan,USA,Europe,Europe"/>')
    .replace('zip="hellfire.zip"', 'zip="hellfire1.zip"')
    .replace('<part name="b90_14.10m" crc="101df9f5"',
             '<part name="b90_01.10m" crc="034966d3"')
    .replace('<part name="b90_15.9m" crc="e67fd452"',
             '<part name="b90_02.9m" crc="06dd24c7"'))

# Zero Wing MRA follows the upstream 2P-set MRA; coin ids are the
# USA table only (the upstream ids flatten MAME's
# region-conditional coinage into 7/8 entries for a 2-bit switch,
# which no MRA reader can show), and the fourth button is
# dropped: upstream "Slow Scroll" is a debug feature this core
# does not expose (it also ORs into both Start bits in the game
# logic, pcb 0 branch of toaplan_v1.sv).
MRA_ZEROWING = """<misterromdescription>
    <name>Zero Wing (2P Set)</name>
    <setname>zerowing</setname>
    <rbf>toaplan1</rbf>
    <mameversion>0254</mameversion>
    <year>1989</year>
    <manufacturer>Toaplan</manufacturer>
    <players>2</players>
    <joystick>8-way</joystick>
    <rotation>Horizontal</rotation>
    <region>USA</region>

    <switches default="00,00,00,00,00,00,00,00">
        <dip name="Flip Screen" bits="1" ids="Off,On"/>
        <dip name="Service Mode" bits="2" ids="Off,On"/>
        <dip name="Demo Sounds" bits="3" ids="On,Off"/>
        <dip name="Coin A" bits="4,5" ids="1/1,1/2,2/1,2/3"/>
        <dip name="Coin B" bits="6,7" ids="1/1,1/2,2/1,2/3"/>
        <dip name="Difficulty" bits="8,9" ids="Normal (default),Easy,Hard,Very Hard"/>
        <dip name="Bonus Life" bits="10,11" ids="200k 700k 500k+,500k 1500k 1000k+,500k Only,None"/>
        <dip name="Lives" bits="12,13" ids="3,5,4,2"/>
        <dip name="Invincibility" bits="14" ids="Off,On"/>
        <dip name="Region" bits="17" ids="USA,Europe"/>
    </switches>

    <buttons names="Shot,Shield,-,-,P1 Start,P2 Start,Coin A,Coin B,Pause" default="B,A,X,Y,R,Start"/>

    <rom index="1">
        <part>00</part>
    </rom>

    <rom index="0" zip="zerowing.zip" md5="None">
        <!-- maincpu - starts at 0x0 -->
        <interleave output="16">
            <part name="o15-11ii.bin" crc="e697ecb9" map="01"/>
            <part name="o15-12ii.bin" crc="b29ee3ad" map="10"/>
        </interleave>
        <part repeat="0x30000"> FF</part>
        <interleave output="16">
            <part name="o15-09.rom" crc="13764e95" map="01"/>
            <part name="o15-10.rom" crc="351ba71a" map="10"/>
        </interleave>

        <!-- gfx1 - starts at 0x80000 -->
        <interleave output="32">
            <part name="o15-05.rom" crc="4e5dd246" map="0001"/>
            <part name="o15-06.rom" crc="c8c6d428" map="0010"/>
            <part name="o15-07.rom" crc="efc40e99" map="0100"/>
            <part name="o15-08.rom" crc="1b019eab" map="1000"/>
        </interleave>
        <part repeat="0x80000"> FF</part>

        <!-- gfx2 - starts at 0x180000 -->
        <interleave output="32">
            <part name="o15-03.rom" crc="7f245fd3" map="0001"/>
            <part name="o15-04.rom" crc="0b1a1289" map="0010"/>
            <part name="o15-01.rom" crc="70570e43" map="0100"/>
            <part name="o15-02.rom" crc="724b487f" map="1000"/>
        </interleave>

        <!-- audiocpu - starts at 0x200000 -->
        <part name="o15-13.rom" crc="e7b72383"/>

        <!-- Total 0x208000 bytes -->
    </rom>
</misterromdescription>
"""

# Zero Wing (1P set) alternative MRA: same layout as the 2P
# set in this core (audio at 0x200000, total 0x208000 -- the
# consolidated upstream MRA pads to 0x288000, which this core
# does not use); only the program pair and the Cabinet / Allow
# Continue / Region switches differ. Region defaults to Japan.
MRA_ZEROWING1 = (MRA_ZEROWING
    .replace("<name>Zero Wing (2P Set)</name>",
             "<name>Zero Wing (1P Set)</name>")
    .replace("<setname>zerowing</setname>",
             "<setname>zerowing1</setname>")
    .replace("<region>USA</region>", "<region>Japan</region>")
    .replace('<switches default="00,00,00,00,00,00,00,00">',
             '<switches default="01,00,00,00,00,00,00,00">\n'
             '        <dip name="Cabinet" bits="0" '
             'ids="Cocktail,Upright"/>')
    .replace('<dip name="Region" bits="17" ids="USA,Europe"/>',
             '<dip name="Allow Continue" bits="15" '
             'ids="Yes,No"/>\n'
             '        <dip name="Region" bits="16,17" '
             'ids="Japan,USA,Europe,Europe"/>')
    .replace('zip="zerowing.zip"', 'zip="zerowing1.zip"')
    .replace('<part name="o15-11ii.bin" crc="e697ecb9"',
             '<part name="o15-11.rom" crc="6ff2b9a0"')
    .replace('<part name="o15-12ii.bin" crc="b29ee3ad"',
             '<part name="o15-12.rom" crc="9773e60b"'))

# Fire Shark MRA follows the upstream vimana MRA; the audio part
# is named hd647180_tp-017.8m as in current MAME sets (the
# upstream MRA calls the same CRC hd647180.017), and the fourth
# button is dropped: upstream "Slow Scroll" is a debug feature
# this core does not expose. The audio ROM sits at download
# offset 0x280000, past the gfx2 FF pad, so the assembled ROM is
# 0x288000 bytes.
MRA_FIRESHARK = """<misterromdescription>
    <name>Fire Shark</name>
    <setname>fireshrk</setname>
    <rbf>toaplan1</rbf>
    <mameversion>0254</mameversion>
    <year>1990</year>
    <manufacturer>Toaplan</manufacturer>
    <players>2</players>
    <joystick>8-way</joystick>
    <rotation>Vertical (CCW)</rotation>
    <region>World</region>

    <switches default="00,00,02,00,00,00,00,00">
        <dip name="Screen Rotation" bits="1" ids="Off,On"/>
        <dip name="Test Mode" bits="2" ids="Off,On"/>
        <dip name="Advertise Sound" bits="3" ids="On,Off"/>
        <dip name="Coin A" bits="4,5" ids="1/1,2/1,3/1,4/1"/>
        <dip name="Coin B" bits="6,7" ids="1/2,1/3,1/4,1/6"/>
        <dip name="Difficulty" bits="8,9" ids="Normal (default),Easy,Hard,Very Hard"/>
        <dip name="Extend" bits="10,11" ids="70k/200k,50k/150k,100k,None"/>
        <dip name="Hero Counts" bits="12,13" ids="3,5,4,2"/>
        <dip name="Invincibility" bits="14" ids="Off,On"/>
        <dip name="Continue Play" bits="15" ids="Yes,No"/>
        <dip name="Region Notice" bits="16" ids="Yes,No"/>
        <dip name="Region" bits="17,18" ids="USA (Romstar),Europe,USA"/>
    </switches>

    <buttons names="Shot,Bomb,Rapid Shot,-,P1 Start,P2 Start,Coin A,Coin B,Pause" default="B,A,X,Y,R,Start"/>

    <rom index="1">
        <part>05</part>
    </rom>

    <rom index="0" zip="fireshrk.zip" md5="None">
        <!-- maincpu - starts at 0x0 -->
        <interleave output="16">
            <part name="09.8j" crc="f0c70e6f" map="01"/>
            <part name="10.8l" crc="9d253d77" map="10"/>
        </interleave>
        <part repeat="0x30000"> FF</part>
        <interleave output="16">
            <part name="o17_11ii.7j" crc="6beac378" map="01"/>
            <part name="o17_12ii.7l" crc="6adb6eb5" map="10"/>
        </interleave>

        <!-- gfx1 - starts at 0x80000 -->
        <interleave output="32">
            <part name="o17_05.12j" crc="565315f8" map="0001"/>
            <part name="o17_06.13j" crc="95262d4c" map="0010"/>
            <part name="o17_07.12l" crc="4c4b735c" map="0100"/>
            <part name="o17_08.13l" crc="95c6586c" map="1000"/>
        </interleave>
        <part repeat="0x80000"> FF</part>

        <!-- gfx2 - starts at 0x180000 -->
        <interleave output="32">
            <part name="o17_01.1d" crc="ea12e491" map="0001"/>
            <part name="o17_02.3d" crc="32a13a9f" map="0010"/>
            <part name="o17_03.5d" crc="68723dc9" map="0100"/>
            <part name="o17_04.7d" crc="fe0ecb13" map="1000"/>
        </interleave>
        <part repeat="0x80000"> FF</part>

        <!-- audiocpu - starts at 0x280000 -->
        <part name="hd647180_tp-017.8m" crc="43523032"/>

        <!-- Total 0x288000 bytes -->
    </rom>
</misterromdescription>
"""

def fireshark_mra(name, setname, region, players, variant,
                  main1, main2, pad):
    """Alternative Fire Shark set MRA (Syl's curated four).

    Same layout as MRA_FIRESHARK; only the program parts, the
    pad after the first interleave (Korea program parts are 64K
    instead of 32K, so the pad is 0x20000 instead of 0x30000;
    total size unchanged) and the TJUMP/Cabinet switches differ.
    Part names are the merged fireshrk.zip basenames; readers
    match by CRC.
    """
    switches = {
        "territory": (
            "00,00,00,00,00,00,00,00",
            '<dip name="Region Notice" bits="16,17" '
            'ids="Yes,Yes,Yes,No"/>'),
        "cabinet": (
            "01,00,00,00,00,00,00,00",
            '<dip name="Cabinet" bits="0" ids="Cocktail,Upright"/>'),
    }
    default, extra = switches[variant]
    coin_dips = "" if variant == "cabinet" else """
        <dip name="Coin A" bits="4,5" ids="1/1,2/1,3/1,4/1"/>
        <dip name="Coin B" bits="6,7" ids="1/2,1/3,1/4,1/6"/>"""
    return f"""<misterromdescription>
    <name>{name}</name>
    <setname>{setname}</setname>
    <rbf>toaplan1</rbf>
    <mameversion>0254</mameversion>
    <year>1989</year>
    <manufacturer>Toaplan</manufacturer>
    <players>{players}</players>
    <joystick>8-way</joystick>
    <rotation>Vertical (CCW)</rotation>
    <region>{region}</region>

    <switches default="{default}">{coin_dips}
        <dip name="Screen Rotation" bits="1" ids="Off,On"/>
        <dip name="Test Mode" bits="2" ids="Off,On"/>
        <dip name="Advertise Sound" bits="3" ids="On,Off"/>
        <dip name="Difficulty" bits="8,9" ids="Normal (default),Easy,Hard,Very Hard"/>
        <dip name="Extend" bits="10,11" ids="70k/200k,50k/150k,100k,None"/>
        <dip name="Hero Counts" bits="12,13" ids="3,5,4,2"/>
        <dip name="Invincibility" bits="14" ids="Off,On"/>
        <dip name="Continue Play" bits="15" ids="Yes,No"/>
        {extra}
    </switches>

    <buttons names="Shot,Bomb,Rapid Shot,-,P1 Start,P2 Start,Coin A,Coin B,Pause" default="B,A,X,Y,R,Start"/>

    <rom index="1">
        <part>05</part>
    </rom>

    <rom index="0" zip="{setname}.zip" md5="None">
        <!-- maincpu - starts at 0x0 -->
        <interleave output="16">
            <part name="{main1[0][0]}" crc="{main1[0][1]}" map="01"/>
            <part name="{main1[1][0]}" crc="{main1[1][1]}" map="10"/>
        </interleave>
        <part repeat="{pad}"> FF</part>
        <interleave output="16">
            <part name="{main2[0][0]}" crc="{main2[0][1]}" map="01"/>
            <part name="{main2[1][0]}" crc="{main2[1][1]}" map="10"/>
        </interleave>

        <!-- gfx1 - starts at 0x80000 -->
        <interleave output="32">
            <part name="o17_05.12j" crc="565315f8" map="0001"/>
            <part name="o17_06.13j" crc="95262d4c" map="0010"/>
            <part name="o17_07.12l" crc="4c4b735c" map="0100"/>
            <part name="o17_08.13l" crc="95c6586c" map="1000"/>
        </interleave>
        <part repeat="0x80000"> FF</part>

        <!-- gfx2 - starts at 0x180000 -->
        <interleave output="32">
            <part name="o17_01.1d" crc="ea12e491" map="0001"/>
            <part name="o17_02.3d" crc="32a13a9f" map="0010"/>
            <part name="o17_03.5d" crc="68723dc9" map="0100"/>
            <part name="o17_04.7d" crc="fe0ecb13" map="1000"/>
        </interleave>
        <part repeat="0x80000"> FF</part>

        <!-- audiocpu - starts at 0x280000 -->
        <part name="hd647180_tp-017.8m" crc="43523032"/>

        <!-- Total 0x288000 bytes -->
    </rom>
</misterromdescription>
"""


# Parent second program pair, shared by every alternative
# except the Same 1P set.
_FS_MAIN2 = [("o17_11ii.7j", "6beac378"), ("o17_12ii.7l", "6adb6eb5")]
MRA_SAMESAME2 = fireshark_mra(
    "Same! Same! Same! (2P set)", "samesame2", "Japan", 2,
    "territory",
    [("o17_09x.8j", "3472e03e"), ("o17_10x.8l", "a3ac49b5")],
    _FS_MAIN2, "0x30000")
MRA_SAMESAME = fireshark_mra(
    "Same! Same! Same! (1P set)", "samesame", "Japan", 1,
    "cabinet",
    [("o17_09.8j", "3f69e437"), ("o17_10.8l", "4e723e0a")],
    [("o17_11.7j", "be07d101"), ("o17_12.7l", "ef698811")],
    "0x30000")
MRA_FIRESHARKD = fireshark_mra(
    "Fire Shark (Korea, set 1, easier)", "fireshrkd", "Korea", 2,
    "territory",
    [("o17_09dyn.8j", "e25eee27"), ("o17_10dyn.8l", "c4c58cf6")],
    _FS_MAIN2, "0x20000")
MRA_FIRESHARKDH = fireshark_mra(
    "Fire Shark (Korea, set 2, harder)", "fireshrkdh", "Korea", 2,
    "territory",
    [("o17_09dyh.8j", "7b4c14dd"), ("o17_10dyh.8l", "a3f159f9")],
    _FS_MAIN2, "0x20000")

# Demon's World MRAs are unpatched: unlike va7deo's released
# MiSTer MRAs (which patch out the TMS32010 protection checks),
# these append the DSP ROM at 0x208000 and let the real DSP run.
# Part names follow Syl's demonwld.zip / current MAME naming.
def demonsworld_mra(name, setname, year, region, variant,
                    main_parts, audio_part):
    if variant == "set12":
        switches = """    <switches default="00,00,01,00,00,00,00,00">
        <dip name="Flip Screen" bits="1" ids="Off,On"/>
        <dip name="Service Mode" bits="2" ids="Off,On"/>
        <dip name="Demo Sounds" bits="3" ids="On,Off"/>
        <dip name="Coin A" bits="4,5" ids="1/1,1/2,2/1,2/3"/>
        <dip name="Coin B" bits="6,7" ids="1/1,1/2,2/1,2/3"/>
        <dip name="Difficulty" bits="8,9" ids="Normal (default),Easy,Hard,Very Hard"/>
        <dip name="Bonus Life" bits="10,11" ids="30K every 100K,50K and 100K,100K Only,None"/>
        <dip name="Lives" bits="12,13" ids="3,5,2,1"/>
        <dip name="Invincibility" bits="14" ids="Off,On"/>
        <dip name="Region" bits="16" ids="Japan/Taito Corp,Toaplan"/>
    </switches>"""
    else:
        switches = """    <switches default="00,00,02,00,00,00,00,00">
        <dip name="Flip Screen" bits="1" ids="Off,On"/>
        <dip name="Service Mode" bits="2" ids="Off,On"/>
        <dip name="Demo Sounds" bits="3" ids="On,Off"/>
        <dip name="Coin A" bits="4,5" ids="1/1,2/1,3/1,4/1"/>
        <dip name="Coin B" bits="6,7" ids="1/2,1/3,1/4,1/6"/>
        <dip name="Difficulty" bits="8,9" ids="Normal (default),Easy,Hard,Very Hard"/>
        <dip name="Bonus Life" bits="10,11" ids="30K every 100K,50K and 100K,100K Only,None"/>
        <dip name="Lives" bits="12,13" ids="3,5,2,1"/>
        <dip name="Invincibility" bits="14" ids="Off,On"/>
        <dip name="Region" bits="16,17" ids="Japan/Taito Corp,US/Taito America,World/Taito Japan,US/Toaplan"/>
    </switches>"""
    return f"""<misterromdescription>
    <name>{name}</name>
    <setname>{setname}</setname>
    <rbf>toaplan1</rbf>
    <mameversion>0254</mameversion>
    <year>{year}</year>
    <manufacturer>Toaplan / Taito Corporation</manufacturer>
    <players>2</players>
    <joystick>8-way</joystick>
    <rotation>Horizontal</rotation>
    <region>{region}</region>

{switches}

    <buttons names="Shot,Jump,Rapid Shot,-,P1 Start,P2 Start,Coin A,Coin B,Pause" default="B,A,X,Y,R,Start"/>

    <rom index="1">
        <part>08</part>
    </rom>

    <rom index="0" zip="demonwld.zip" md5="None">
        <!-- maincpu - starts at 0x0, unpatched -->
        <interleave output="16">
            <part name="{main_parts[0][0]}" crc="{main_parts[0][1]}" map="01"/>
            <part name="{main_parts[1][0]}" crc="{main_parts[1][1]}" map="10"/>
        </interleave>
        <part repeat="0x40000"> FF</part>

        <!-- gfx1 - starts at 0x80000 -->
        <interleave output="32">
            <part name="rom05" crc="6506c982" map="0001"/>
            <part name="rom07" crc="a3a0d993" map="0010"/>
            <part name="rom06" crc="4fc5e5f3" map="0100"/>
            <part name="rom08" crc="eb53ab09" map="1000"/>
        </interleave>
        <part repeat="0x80000"> FF</part>

        <!-- gfx2 - starts at 0x180000 -->
        <interleave output="32">
            <part name="rom01" crc="1b3724e9" map="0001"/>
            <part name="rom02" crc="7b20a44d" map="0010"/>
            <part name="rom03" crc="2cacdcd0" map="0100"/>
            <part name="rom04" crc="76fd3201" map="1000"/>
        </interleave>

        <!-- audiocpu - starts at 0x200000 -->
        <part name="{audio_part[0]}" crc="{audio_part[1]}"/>

        <!-- TMS32010 DSP - starts at 0x208000 -->
        <interleave output="16">
            <part name="dsp_21.bin" crc="2d135376" map="01"/>
            <part name="dsp_22.bin" crc="79389a71" map="10"/>
        </interleave>

        <!-- Total 0x209000 bytes -->
    </rom>
</misterromdescription>
"""


MRA_DEMONSWORLD = demonsworld_mra(
    "Demon's World (Set 1)", "demonwld", 1990, "World", "set12",
    [("o16-10.v2", "ca8194f3"), ("o16-09.v2", "7baea7ba")],
    ("rom11.v2", "dbe08c85"))
MRA_DEMONSWORLD1 = demonsworld_mra(
    "Demon's World (Set 2)", "demonwld1", 1990, "World", "set12",
    [("demonwld1/o16n-10.bin", "fc38aeaa"),
     ("demonwld1/o16n-09.bin", "74f66643")],
    ("rom11.v2", "dbe08c85"))
MRA_DEMONSWORLD2 = demonsworld_mra(
    "Demon's World (Set 3)", "demonwld2", 1989, "World", "set345",
    [("demonwld2/o16-10.rom", "036ee46c"),
     ("demonwld2/o16-09.rom", "bed746e3")],
    ("demonwld2/rom11", "397eca1b"))
MRA_DEMONSWORLD3 = demonsworld_mra(
    "Demon's World (Set 4)", "demonwld3", 1989, "World", "set345",
    [("demonwld3/o16-10-2.bin", "84ee5218"),
     ("demonwld3/o16-09-2.bin", "cf474cb2")],
    ("demonwld2/rom11", "397eca1b"))
MRA_DEMONSWORLD4 = demonsworld_mra(
    "Demon's World (Set 5)", "demonwld4", 1989, "World", "set345",
    [("demonwld4/o16-10.bin", "6f7468e0"),
     ("demonwld4/o16-09.bin", "a572f5f7")],
    ("demonwld2/rom11", "397eca1b"))


def vimana_mra(name, setname, region, defaults, main_parts):
    parts = "\n".join(
        f'            <part name="{n}" crc="{c}" map="{m}"/>'
        for n, c, m in main_parts)
    return f"""<misterromdescription>
    <name>{name}</name>
    <setname>{setname}</setname>
    <rbf>toaplan1</rbf>
    <mameversion>0254</mameversion>
    <year>1991</year>
    <manufacturer>Toaplan</manufacturer>
    <players>2</players>
    <joystick>8-way</joystick>
    <rotation>Vertical (CCW)</rotation>
    <region>{region}</region>

    <switches default="{defaults}">
        <dip name="Screen Rotation" bits="1" ids="Off,On"/>
        <dip name="Test Mode" bits="2" ids="Off,On"/>
        <dip name="Advertise Sound" bits="3" ids="On,Off"/>
        <dip name="Coin A" bits="4,5" ids="1/1,2/1,1/2,3/1,2/1,4/1,2/3"/>
        <dip name="Coin B" bits="6,7" ids="1/1,1/2,1/2,1/3,2/1,1/4,2/3,1/6"/>
        <dip name="Difficulty" bits="8,9" ids="Normal (default),Easy,Hard,Very Hard"/>
        <dip name="Extend" bits="10,11" ids="70k/200k,100k/250k,100k Only,200k Only"/>
        <dip name="Hero Counts" bits="12,13" ids="3,5,4,2"/>
        <dip name="Invincibility" bits="14" ids="Off,On"/>
        <dip name="Continue Play" bits="15" ids="Yes,No"/>
        <dip name="Region" bits="16,17,18,19" ids="Japan,USA,Europe,Hong Kong,Korea,Taiwan,Taiwan,USA,Hong Kong,Blank,Blank,Blank,Blank,Blank,Blank,Japan"/>
    </switches>

    <buttons names="Shot,Bomb,Rapid Shot,-,P1 Start,P2 Start,Coin A,Coin B,Pause" default="B,A,X,Y,R,Start"/>

    <rom index="1">
        <part>06</part>
    </rom>

    <rom index="0" zip="vimana.zip" md5="None">
        <!-- maincpu - starts at 0x0 -->
        <interleave output="16">
{parts}
        </interleave>
        <part repeat="0x40000"> FF</part>

        <!-- gfx1 - starts at 0x80000 -->
        <interleave output="32">
            <part name="tp-019_rom6.24f" crc="2886878d" map="0001"/>
            <part name="tp-019_rom5.22f" crc="61a63d7a" map="0010"/>
            <part name="tp-019_rom4.20f" crc="b0515768" map="0100"/>
            <part name="tp-019_rom3.18f" crc="0b539131" map="1000"/>
        </interleave>
        <part repeat="0x80000"> FF</part>

        <!-- gfx2 - starts at 0x180000 -->
        <interleave output="32">
            <part name="tp-019_rom1.20a" crc="cdde26cd" map="0021"/>
            <part name="tp-019_rom2.20b" crc="1dbfc118" map="2100"/>
        </interleave>

        <!-- audiocpu - starts at 0x280000 -->
        <part name="hd647180_tp-019.4m" crc="41a97ebe"/>

        <!-- Total 0x288000 bytes - 2592 kBytes -->
    </rom>
</misterromdescription>
"""

MRA_VIMANA = vimana_mra(
    "Vimana (World, set 1)", "vimana", "World",
    "00,00,02,00,00,00,00,00",
    [("tp-019_07a.12h", "5a4bf73e", "01"),
     ("tp-019-08a.12k", "03ba27e8", "10")])
MRA_VIMANAJ = vimana_mra(
    "Vimana (Japan)", "vimanaj", "Japan",
    "00,00,00,00,00,00,00,00",
    [("vimanaj/tp-019_07.12h", "1efaea84", "01"),
     ("vimanaj/tp-019_08.12k", "e45b7def", "10")])
MRA_VIMANAN = vimana_mra(
    "Vimana (World, set 2)", "vimanan", "World",
    "00,00,02,00,00,00,00,00",
    [("vimanan/tp-019_07.12h", "78888ff2", "01"),
     ("vimanan/tp-019_08.12k", "6cd2dc3c", "10")])

MRA_RALLYBIKE = """<misterromdescription>
    <name>Rally Bike / Dash Yarou</name>
    <setname>rallybik</setname>
    <rbf>toaplan1</rbf>
    <mameversion>0254</mameversion>
    <year>1988</year>
    <manufacturer>Toaplan / Taito Corporation</manufacturer>
    <players>2</players>
    <joystick>8-way</joystick>
    <rotation>Vertical (CCW)</rotation>
    <region>Japan</region>

    <switches default="01,00,00,00,00,00,00,00">
        <dip name="Table Type" bits="0" ids="Cocktail,Upright"/>
        <dip name="Screen Rotation" bits="1" ids="Off,On"/>
        <dip name="Test Mode" bits="2" ids="Off,On"/>
        <dip name="Advertise Sounds" bits="3" ids="On,Off"/>
        <dip name="Coin A" bits="4,5" ids="1/1,2/1,1/2,3/1,2/1,4/1,2/3"/>
        <dip name="Coin B" bits="6,7" ids="1/1,1/2,1/2,1/3,2/1,1/4,2/3,1/6"/>
        <dip name="Difficulty" bits="8,9" ids="Normal (default),Easy,Hard,Very Hard"/>
        <dip name="Region" bits="12,13" ids="Japan,USA (Taito America),Europe,USA (Romstar)"/>
        <dip name="Dip-Switch Display" bits="14" ids="Off,On"/>
        <dip name="Continue Play" bits="15" ids="Yes,No"/>
    </switches>

    <buttons names="Accelerator,Brake,-,-,P1 Start,P2 Start,Coin A,Coin B,Pause" default="B,A,X,Y,R,Start"/>

    <rom index="1">
        <part>07</part>
    </rom>

    <rom index="0" zip="rallybik.zip" md5="None">
        <!-- maincpu - starts at 0x0 -->
        <interleave output="16">
            <part name="b45-02.rom" crc="383386d7" map="01"/>
            <part name="b45-01.rom" crc="7602f6a7" map="10"/>
        </interleave>
        <part repeat="0x30000"> FF</part>
        <interleave output="16">
            <part name="b45-04.rom" crc="e9b005b1" map="01"/>
            <part name="b45-03.rom" crc="555344ce" map="10"/>
        </interleave>

        <!-- gfx1 - starts at 0x80000 -->
        <interleave output="32">
            <part name="b45-09.bin" crc="1dc7b010" map="0001"/>
            <part name="b45-08.bin" crc="fab661ba" map="0010"/>
            <part name="b45-07.bin" crc="cd3748b4" map="0100"/>
            <part name="b45-06.bin" crc="144b085c" map="1000"/>
        </interleave>
        <part repeat="0x80000"> FF</part>

        <!-- scu sprite planes - starts at 0x180000. Interleaved
             here (upstream va7deo rallybike keeps them sequential
             into BRAM; this core fetches sprites from SDRAM, so
             one 32-bit word must carry all four planes) -->
        <interleave output="32">
            <part name="b45-11.rom" crc="0d56e8bb" map="0001"/>
            <part name="b45-10.rom" crc="dbb7c57e" map="0010"/>
            <part name="b45-12.rom" crc="cf5aae4e" map="0100"/>
            <part name="b45-13.rom" crc="1683b07c" map="1000"/>
        </interleave>
        <part repeat="0x40000"> FF</part>

        <!-- audiocpu - starts at 0x200000 -->
        <part name="b45-05.rom" crc="10814601"/>

        <!-- Total 0x204000 bytes - 2064 kBytes -->
    </rom>
</misterromdescription>
"""

VIDEO = {
    "video": {
        "magic": "APF_VER_1",
        "scaler_modes": [
            {"width": w, "height": h, "aspect_w": 4, "aspect_h": 3,
             "rotation": r, "mirror": 0}
            for (w, h, r) in [(320, 240, 0), (320, 240, 270),
                              (320, 240, 90), (304, 240, 0),
                              (320, 224, 270), (320, 224, 90),
                              (288, 240, 0), (320, 208, 270)]
        ],
        "display_modes": [{"id": i} for i in
                          ("0x10", "0x20", "0x30", "0x40", "0xE0", "0xE1")],
    }
}

INPUT = {
    "input": {
        "magic": "APF_VER_1",
        "controllers": [{
            "type": "default",
            "mappings": [
                {"id": 0, "name": "Shot", "key": "pad_btn_b"},
                {"id": 1, "name": "Bomb", "key": "pad_btn_a"},
                {"id": 2, "name": "Coin", "key": "pad_btn_select"},
                {"id": 3, "name": "Start", "key": "pad_btn_start"},
                {"id": 4, "name": "Pause", "key": "pad_trig_r"},
            ],
        }],
    }
}

# The core input.json above is shared by every game (Shot/Bomb);
# the per-instance Input preset carries Hellfire's and Zero
# Wing's second button names, Shot Direction and Shield on A,
# with the same physical mapping (button map 0xF5FF01 in every
# instance: Shot on B, second button on A, Pause on R). Turbo Shot pulses
# Shot only, never Direction or Shield.
INPUT_RALLYBIKE = {
    "input": {
        "magic": "APF_VER_1",
        "controllers": [{
            "type": "default",
            "mappings": [
                {"id": 0, "name": "Accelerator", "key": "pad_btn_b"},
                {"id": 1, "name": "Brake", "key": "pad_btn_a"},
                {"id": 2, "name": "Coin", "key": "pad_btn_select"},
                {"id": 3, "name": "Start", "key": "pad_btn_start"},
                {"id": 4, "name": "Pause", "key": "pad_trig_r"},
            ],
        }],
    }
}

INPUT_HELLFIRE = {
    "input": {
        "magic": "APF_VER_1",
        "controllers": [{
            "type": "default",
            "mappings": [
                {"id": 0, "name": "Shot", "key": "pad_btn_b"},
                {"id": 1, "name": "Shot Direction", "key": "pad_btn_a"},
                {"id": 2, "name": "Coin", "key": "pad_btn_select"},
                {"id": 3, "name": "Start", "key": "pad_btn_start"},
                {"id": 4, "name": "Pause", "key": "pad_trig_r"},
            ],
        }],
    }
}


INPUT_ZEROWING = {
    "input": {
        "magic": "APF_VER_1",
        "controllers": [{
            "type": "default",
            "mappings": [
                {"id": 0, "name": "Shot", "key": "pad_btn_b"},
                {"id": 1, "name": "Shield", "key": "pad_btn_a"},
                {"id": 2, "name": "Coin", "key": "pad_btn_select"},
                {"id": 3, "name": "Start", "key": "pad_btn_start"},
                {"id": 4, "name": "Pause", "key": "pad_trig_r"},
            ],
        }],
    }
}

# Vimana: Shot B stays tap-or-hold (twin shot / charge shot),
# so rapid fire is its own button, Rapid Shot on X, pulsed in
# the top level; no Turbo Shot setting (Syl, 2026-12-25).
INPUT_VIMANA = {
    "input": {
        "magic": "APF_VER_1",
        "controllers": [{
            "type": "default",
            "mappings": [
                {"id": 0, "name": "Shot", "key": "pad_btn_b"},
                {"id": 1, "name": "Bomb", "key": "pad_btn_a"},
                {"id": 2, "name": "Rapid Shot", "key": "pad_btn_x"},
                {"id": 3, "name": "Coin", "key": "pad_btn_select"},
                {"id": 4, "name": "Start", "key": "pad_btn_start"},
                {"id": 5, "name": "Pause", "key": "pad_trig_r"},
            ],
        }],
    }
}

# Demon's World has three action buttons: Shot on B, Jump on A,
# Rapid Shot on X (button map 0x5FF201 in its instances). Coin and
# Start keep ids 3/4 here so the third action button has id 2.
INPUT_DEMONSWORLD = {
    "input": {
        "magic": "APF_VER_1",
        "controllers": [{
            "type": "default",
            "mappings": [
                {"id": 0, "name": "Shot", "key": "pad_btn_b"},
                {"id": 1, "name": "Jump", "key": "pad_btn_a"},
                {"id": 2, "name": "Rapid Shot", "key": "pad_btn_x"},
                {"id": 3, "name": "Coin", "key": "pad_btn_select"},
                {"id": 4, "name": "Start", "key": "pad_btn_start"},
                {"id": 5, "name": "Pause", "key": "pad_trig_r"},
            ],
        }],
    }
}

def check_input_mappings():
    # Turbo Shot pulses joystick bit 4 only (truxton_turbo_gate,
    # sim/tb_turbo_gate.v): bit 4 is input id 0 and must stay
    # Shot on B in every game, with the second button (Bomb,
    # Shot Direction, Shield, Jump) on id 1 / A, never pulsed
    # (Syl, 2026-12-25). Demon's World Rapid Shot stays on X.
    for inp, second in ((INPUT, "Bomb"),
                        (INPUT_HELLFIRE, "Shot Direction"),
                        (INPUT_ZEROWING, "Shield"),
                        (INPUT_VIMANA, "Bomb"),
                        (INPUT_DEMONSWORLD, "Jump")):
        maps = inp["input"]["controllers"][0]["mappings"]
        by_id = {m["id"]: m for m in maps}
        if (by_id[0]["name"] != "Shot"
                or by_id[0]["key"] != "pad_btn_b"
                or by_id[1]["name"] != second
                or by_id[1]["key"] != "pad_btn_a"):
            sys.exit(f"input mapping must keep Shot on B (id 0) "
                     f"and {second} on A (id 1): {maps}")
    # Pause on R in every game (Syl, 2026-12-26, like Gradius
    # and Salamander): id 4 in the two-button games, id 5 in
    # Vimana/Demon's World, routed by the button map nibble of
    # the same index (0xF5FF01 / 0x5FF201) to joystick bit 8/9.
    # Coin and Start must stay declared too, or PocketOS does
    # not route docked pad 2 Select/Start (Bomberman lesson).
    for inp, pause_id in ((INPUT, 4), (INPUT_RALLYBIKE, 4),
                          (INPUT_HELLFIRE, 4), (INPUT_ZEROWING, 4),
                          (INPUT_VIMANA, 5),
                          (INPUT_DEMONSWORLD, 5)):
        m = {x["id"]: x for x in
             inp["input"]["controllers"][0]["mappings"]}
        names = {x["name"]: x["key"] for x in m.values()}
        if (m[pause_id]["name"] != "Pause"
                or m[pause_id]["key"] != "pad_trig_r"
                or names.get("Coin") != "pad_btn_select"
                or names.get("Start") != "pad_btn_start"):
            sys.exit(f"Pause must be on R (id {pause_id}) with "
                     f"Coin/Start declared: {m}")
    for inp, game in ((INPUT_DEMONSWORLD, "Demon's World"),
                      (INPUT_VIMANA, "Vimana")):
        m = {x["id"]: x for x in
             inp["input"]["controllers"][0]["mappings"]}
        if m[2]["name"] != "Rapid Shot" or m[2]["key"] != "pad_btn_x":
            sys.exit(f"{game} Rapid Shot must stay on X: {m}")

def main():
    check_input_mappings()
    ap = argparse.ArgumentParser()
    ap.add_argument("--rbf", required=True)
    ap.add_argument("--icon", required=True)
    ap.add_argument("--platform-image")
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    with open(args.rbf, "rb") as f:
        quartus_rbf = f.read()
    # APF RBF_R conversion: reverse the bits of every byte. Guard on
    # the sync pattern so a plain rename (or a double conversion of an
    # already-converted file) cannot slip through: the raw Quartus
    # stream has 6a6a6a6a after the 0xFF padding, the RBF_R 56565656.
    rev = bytes(int("{:08b}".format(i)[::-1], 2) for i in range(256))
    rbf = quartus_rbf.translate(rev)
    if b"\x56\x56\x56\x56" not in rbf[:512]:
        sys.exit("bitstream sync pattern missing after bit reversal; "
                 "is --rbf a raw Quartus .rbf?")
    if b"\x6a\x6a\x6a\x6a" in rbf[:512]:
        sys.exit("bitstream still carries the raw Quartus sync pattern")
    with open(args.icon, "rb") as f:
        icon = f.read()
    if len(icon) != 2592:
        sys.exit(f"icon.bin must be 2592 bytes, got {len(icon)}")
    platform_image = None
    if args.platform_image:
        with open(args.platform_image, "rb") as f:
            platform_image = f.read()
        if len(platform_image) != 171930:
            sys.exit("platform image must be 171930 bytes, got "
                     f"{len(platform_image)}")
    bitstream_name = "toaplan1.rbf_r"
    assert len(bitstream_name) <= 15

    core_json = {"core": {
        "magic": "APF_VER_1",
        "metadata": {
            "platform_ids": [PLATFORM], "shortname": "Toaplan V1",
            "description": "Toaplan V1 arcade games (Truxton / "
                           "Tatsujin, Out Zone, Hellfire, Fire "
                           "Shark, Zero Wing, Demon's World, "
                           "Vimana and Rally Bike / "
                           "Dash Yarou, with Out Zone "
                           "(Harder), Hellfire (1P), Zero Wing "
                           "(1P), Same! Same! Same!, Korea, "
                           "Demon's "
                           "World set and Vimana (Japan) "
                           "alternatives) for the "
                           "Analogue "
                           "Pocket, a Pocket port of Erin Olafson's "
                           "(va7deo) MiSTer core, built on Jotego's "
                           "jtframe framework. Pauses on a plain "
                           "black background while the Pocket "
                           "menu is open, and R pauses the game "
                           "on a slightly dimmed frozen image.",
            "author": "syltendo",
            "url": "https://github.com/syltendo/openfpga-toaplan-v1",
            "version": VERSION, "date_release": DATE,
        },
        "framework": {
            "target_product": "Analogue Pocket", "version_required": "1.1",
            "sleep_supported": False,
            "dock": {"supported": True, "analog_output": False},
            "hardware": {"link_port": False, "cartridge_adapter": 0},
        },
        "cores": [{"name": "Toaplan V1", "id": 0,
                   "filename": bitstream_name}],
    }}
    data_json = {"data": {"magic": "APF_VER_1", "data_slots": [
        {"name": "Game", "id": 0, "required": True,
         "parameters": "0x113", "extensions": ["json"], "address": "",
         "nonvolatile": False},
        {"name": "Load Game", "id": 1, "required": True,
         "parameters": "0x108", "extensions": ["rom"],
         "address": "0x00000000", "nonvolatile": False},
        {"name": "CRT config", "id": 18, "required": False,
         "parameters": "0x1000000", "filename": "crtcfg.bin",
         "extensions": ["bin"], "address": "0x00000000",
         "nonvolatile": False},
    ]}}

    def instance(rom, mod, button_map="0xF5FF01"):
        return {"instance": {
            "magic": "APF_VER_1",
            "variant_select": {"id": 0, "select": False},
            "data_path": "",
            "data_slots": [{"id": 1, "filename": rom}],
            "memory_writes": [
                # MOD: vertical screen (bit 0) + dipflip_xor
                # (bit 2, rotation sense: without it the upright
                # image is upside down, hardware 2026-12-24) +
                # game id in bits 7:4 (see truxton_adapter.v),
                # unity game volume in bits 15:8. Hellfire,
                # Zero Wing and Demon's World are horizontal,
                # so neither bit 0 nor bit 2 is set: Truxton
                # 0x8045, Out Zone 0x8025, Fire Shark 0x8055,
                # Hellfire 0x8030, Zero Wing 0x8000, Demon's
                # World 0x8080 (pcb in bits 7:4).
                {"address": "0xf9000000", "data": mod},
                # Button map: Shot on B, second button on A
                # (Bomb, Shot Direction in Hellfire, Shield
                # in Zero Wing, Jump in Demon's World, which
                # adds Rapid Shot on X via 0x5FF201).
                {"address": "0xfc000000", "data": button_map},
            ],
        }}

    # name, rom, MOD (pcb id in bits 7:4), MRA, preset builder,
    # Input preset (button names are per instance; the shared
    # core input.json keeps Shot/Bomb), subdirectory, button map
    games = [
        # Menu names use " - " (Syl, 2026-12-26): U+2215
        # DIVISION SLASH does not render in the PocketOS font,
        # and a real "/" in the instance filename would make
        # a subfolder. Same for Rally Bike - Dash Yarou when
        # it returns after v0.1.0.
        ("Truxton - Tatsujin", "truxton.rom", "0x8045", MRA,
         truxton_preset, INPUT, ""),
        ("Out Zone", "outzone.rom", "0x8025", MRA_OUTZONE,
         outzone_preset, INPUT, ""),
        ("Hellfire", "hellfire.rom", "0x8030", MRA_HELLFIRE,
         hellfire_preset, INPUT_HELLFIRE, ""),
        ("Fire Shark", "fireshrk.rom", "0x8055", MRA_FIRESHARK,
         fireshark_preset, INPUT, ""),
        ("Zero Wing", "zerowing.rom", "0x8000", MRA_ZEROWING,
         zerowing_preset, INPUT_ZEROWING, ""),
        # Zero Wing (1P set) alternative (Syl, 2026-12-25):
        # same MOD 0x8000, mirrored presets under
        # _alternatives/ like the Fire Shark alternatives.
        # MOD bit 3 (0x8008) flags the 1P set's different RAM
        # layout for the Start Stage/Loop substitution
        # (zerowing_stage), like Same! Same! Same! (1P).
        ("Zero Wing (1P)", "zerowing1.rom", "0x8008",
         MRA_ZEROWING1,
         lambda: zerowing_preset("1p"), INPUT_ZEROWING,
         "_alternatives/"),
        # Out Zone (Harder) alternative (Syl, 2026-12-26):
        # same MOD 0x8025 and preset as the main set (same
        # RAM layout and start handler, so Turbo Shot,
        # Invincibility, Start Stage/Loop and Pause all ride
        # along), mirrored presets under _alternatives/.
        ("Out Zone (Harder)", "outzoneh.rom", "0x8025",
         MRA_OUTZONEH, outzone_preset, INPUT,
         "_alternatives/"),
        # Hellfire (1P) alternative (Syl, 2026-12-26):
        # alternating players; MOD bit 3 (0x8038) flags the
        # 1P set's different RAM layout for the Start
        # Stage/Loop substitution (hellfire_stage), like
        # Zero Wing (1P).
        ("Hellfire (1P)", "hellfire1.rom", "0x8038",
         MRA_HELLFIRE1,
         lambda: hellfire_preset("1p"), INPUT_HELLFIRE,
         "_alternatives/"),
        # Fire Shark alternatives (Syl's curated four,
        # 2026-12-24): same MOD 0x8055, mirrored presets under
        # _alternatives/ like Salamander's version J.
        ("Same! Same! Same! (2P)", "samesame2.rom", "0x8055",
         MRA_SAMESAME2,
         lambda: fireshark_preset("territory"), INPUT,
         "_alternatives/"),
        # MOD bit 3 (0x805d) flags the 1P set for the smart-
        # Turbo red-weapon snoop: its player struct sits at a
        # different RAM address (see truxton_adapter.v).
        ("Same! Same! Same! (1P)", "samesame.rom", "0x805d",
         MRA_SAMESAME,
         lambda: fireshark_preset("cabinet"), INPUT,
         "_alternatives/"),
        ("Fire Shark (Korea, easier)", "fireshrkd.rom", "0x8055",
         MRA_FIRESHARKD,
         lambda: fireshark_preset("territory"), INPUT,
         "_alternatives/"),
        ("Fire Shark (Korea, harder)", "fireshrkdh.rom", "0x8055",
         MRA_FIRESHARKDH,
         lambda: fireshark_preset("territory"), INPUT,
         "_alternatives/"),
        # Demon's World (pcb 8, MOD 0x8080): Set 1 primary,
        # Sets 2-5 alternatives (Sets 3-5 MOD 0x8088, bit 3
        # flags their start-handler stores for Start Stage).
        # Set 6 is built in simulation research but not
        # packaged until Syl curates it.
        ("Demon's World", "demonwld.rom", "0x8080",
         MRA_DEMONSWORLD,
         lambda: demonsworld_preset("set12"), INPUT_DEMONSWORLD,
         "", "0x5FF201"),
        ("Demon's World (Set 2)", "demonwld1.rom", "0x8080",
         MRA_DEMONSWORLD1,
         lambda: demonsworld_preset("set12"), INPUT_DEMONSWORLD,
         "_alternatives/", "0x5FF201"),
        ("Demon's World (Set 3)", "demonwld2.rom", "0x8088",
         MRA_DEMONSWORLD2,
         lambda: demonsworld_preset("set345"), INPUT_DEMONSWORLD,
         "_alternatives/", "0x5FF201"),
        ("Demon's World (Set 4)", "demonwld3.rom", "0x8088",
         MRA_DEMONSWORLD3,
         lambda: demonsworld_preset("set345"), INPUT_DEMONSWORLD,
         "_alternatives/", "0x5FF201"),
        ("Demon's World (Set 5)", "demonwld4.rom", "0x8088",
         MRA_DEMONSWORLD4,
         lambda: demonsworld_preset("set345"), INPUT_DEMONSWORLD,
         "_alternatives/", "0x5FF201"),
        # Vimana (pcb 6, MOD 0x8065, vertical): World set 1
        # primary, Japan alternative; World set 2 is a
        # near-identical revision and stays out (curated).
        ("Vimana", "vimana.rom", "0x8065", MRA_VIMANA,
         vimana_preset, INPUT_VIMANA, "", "0x5FF201"),
        ("Vimana (Japan)", "vimanaj.rom", "0x8065", MRA_VIMANAJ,
         lambda: vimana_preset(0), INPUT_VIMANA, "_alternatives/",
         "0x5FF201"),
        # Rally Bike (pcb 7, MOD 0x8075, vertical): omitted
        # from v0.1.0 while its sprite colours were wrong on
        # hardware; returns in this candidate with the sprite
        # plane-order fix (Syl overnight 2026-12-26).
        ("Rally Bike - Dash Yarou", "rallybik.rom", "0x8075",
         MRA_RALLYBIKE, rallybike_preset, INPUT_RALLYBIKE, ""),
    ]
    platform_json = {"platform": {"category": "Arcade Multi",
                                  "name": "Toaplan V1", "year": 1988,
                                  "manufacturer": "Toaplan"}}
    empty_interact = {"interact": {"magic": "APF_VER_1",
                                   "variables": [], "messages": None}}
    variants = {"variants": {"magic": "APF_VER_1", "variant_list": []}}
    audio = {"audio": {"magic": "APF_VER_1"}}
    readme_common = (
        "Place the game ROMs in this folder "
        "(Assets/toaplan1/common/).\n"
        "Build them from your own zips with the MRAs next to the\n"
        "instance JSONs: truxton.rom 2,113,536 bytes (0x204000),\n"
        "outzone.rom and outzoneh.rom 2,129,920 bytes\n"
        "(0x208000) each,\n"
        "hellfire.rom and hellfire1.rom 2,129,920 bytes\n"
        "(0x208000) each,\n"
        "zerowing.rom and zerowing1.rom 2,129,920 bytes\n"
        "(0x208000) each,\n"
        "fireshrk.rom 2,654,208 bytes (0x288000), and the Fire\n"
        "Shark alternatives samesame2.rom, samesame.rom,\n"
        "fireshrkd.rom, fireshrkdh.rom,\n"
        "2,654,208 bytes each, and Demon's World demonwld.rom,\n"
        "demonwld1.rom, demonwld2.rom, demonwld3.rom,\n"
        "demonwld4.rom, 2,134,016 bytes each (0x209000,\n"
        "including the TMS32010 DSP ROM), and Vimana\n"
        "vimana.rom and vimanaj.rom, 2,654,208 bytes each\n"
        "(0x288000), and Rally Bike rallybik.rom, 2,113,536\n"
        "bytes (0x204000).\n"
        "No ROM is included in this package.\n")
    license_text = (
        "Toaplan V1 Pocket core.\n\n"
        "Free software under the GNU General Public License,\n"
        "version 3 or later. Based on Erin Olafson's (va7deo)\n"
        "MiSTer Toaplan V1 core (zerowing) and Jotego's jtframe\n"
        "framework. Third-party components keep their own\n"
        "licences (OPL2 LGPLv3+, T80 BSD-style, IKA32010\n"
        "BSD-2-Clause). Full licence text and notices:\n"
        "https://github.com/syltendo/openfpga-toaplan-v1\n\n"
        "The platform image is by dyreschlock, used with his\n"
        "permission and credited to him; it is not covered by\n"
        "the licence above. No game ROMs are included.\n")

    files = {
        f"Assets/{PLATFORM}/common/README": readme_common.encode(),
        f"Cores/{CORE}/LICENSE": license_text.encode(),
        f"Cores/{CORE}/audio.json": dumps(audio).encode(),
        f"Cores/{CORE}/{bitstream_name}": rbf,
        f"Cores/{CORE}/core.json": dumps(core_json).encode(),
        f"Cores/{CORE}/data.json": dumps(data_json).encode(),
        f"Cores/{CORE}/icon.bin": icon,
        f"Cores/{CORE}/input.json": dumps(INPUT).encode(),
        f"Cores/{CORE}/interact.json": dumps(empty_interact).encode(),
        f"Cores/{CORE}/variants.json": dumps(variants).encode(),
        f"Cores/{CORE}/video.json": dumps(VIDEO).encode(),
        f"Platforms/{PLATFORM}.json": dumps(platform_json).encode(),
    }
    if platform_image is not None:
        files[f"Platforms/_images/{PLATFORM}.bin"] = platform_image
    for game in games:
        name, rom, mod, mra, preset_fn, input_preset, sub = game[:7]
        button_map = game[7] if len(game) > 7 else "0xF5FF01"
        files[f"Assets/{PLATFORM}/{CORE}/{sub}{name}.json"] = \
            dumps(instance(rom, mod, button_map)).encode()
        files[f"Assets/{PLATFORM}/{CORE}/{sub}{name}.mra"] = \
            mra.encode()
        files[f"Presets/{CORE}/Input/{PLATFORM}/{CORE}/{sub}{name}.json"] = \
            dumps(input_preset).encode()
        files[f"Presets/{CORE}/Interact/{PLATFORM}/{CORE}/{sub}{name}.json"] = \
            dumps(preset_fn()).encode()
    for name, blob in files.items():
        if name.endswith(".rom"):
            sys.exit(f"refusing to ship ROM: {name}")
        if name.endswith(".json"):
            json.loads(blob)  # validate
        if name.endswith(".mra"):
            ET.fromstring(blob)  # validate
    hellfire_mra = ET.fromstring(
        files[f"Assets/{PLATFORM}/{CORE}/Hellfire.mra"])
    hellfire_region = hellfire_mra.find(
        "./switches/dip[@name='Region']")
    if hellfire_region is None or \
            hellfire_region.get("bits") != "16,17" or \
            hellfire_region.get("ids") != "Japan,USA,Europe,Europe":
        sys.exit("Hellfire MRA Region must use TJUMP bits 16,17")
    hellfire1_mra = ET.fromstring(
        files[f"Assets/{PLATFORM}/{CORE}/_alternatives/"
              "Hellfire (1P).mra"])
    hellfire1_region = hellfire1_mra.find(
        "./switches/dip[@name='Region']")
    if hellfire1_region is None or \
            hellfire1_region.get("bits") != "16,17" or \
            hellfire1_region.get("ids") != "Japan,USA,Europe,Europe":
        sys.exit("Hellfire (1P) MRA Region must use TJUMP "
                 "bits 16,17")
    # Alternatives added 2026-12-26: instance, MRA and both
    # mirrored presets must all be present (Syl's approval:
    # Out Zone Harder + Hellfire 1P, curated set only).
    for alt_name in ("Out Zone (Harder)", "Hellfire (1P)"):
        for path in (
                f"Assets/{PLATFORM}/{CORE}/_alternatives/"
                f"{alt_name}.json",
                f"Assets/{PLATFORM}/{CORE}/_alternatives/"
                f"{alt_name}.mra",
                f"Presets/{CORE}/Input/{PLATFORM}/{CORE}/"
                f"_alternatives/{alt_name}.json",
                f"Presets/{CORE}/Interact/{PLATFORM}/{CORE}/"
                f"_alternatives/{alt_name}.json"):
            if path not in files:
                sys.exit(f"alternative file missing: {path}")
    # Dash menu names (Syl, 2026-12-26): U+2215 DIVISION
    # SLASH does not render in the PocketOS font, so the
    # instance, MRA and both preset filenames use " - ";
    # the slash forms must not come back.
    for dash_name in ("Truxton - Tatsujin",
                      "Rally Bike - Dash Yarou"):
        for path in (f"Assets/{PLATFORM}/{CORE}/{dash_name}.json",
                     f"Assets/{PLATFORM}/{CORE}/{dash_name}.mra",
                     f"Presets/{CORE}/Input/{PLATFORM}/{CORE}/"
                     f"{dash_name}.json",
                     f"Presets/{CORE}/Interact/{PLATFORM}/{CORE}/"
                     f"{dash_name}.json"):
            if path not in files:
                sys.exit(f"dash-named file missing: {path}")
    for name in files:
        if "∕" in name:
            sys.exit(f"division slash in package filename: {name}")
    preset_sizes = []
    for name, blob in files.items():
        if "/Interact/" in name:
            if len(blob) > 6000:
                sys.exit(f"interact preset too large: {name} "
                         f"{len(blob)} bytes")
            preset_sizes.append(len(blob))

    with zipfile.ZipFile(args.out, "w", zipfile.ZIP_DEFLATED) as z:
        for name in sorted(files):
            z.writestr(name, files[name])
    print(f"{args.out}: {len(files)} files, zero ROMs, "
          f"interact presets {preset_sizes} bytes, "
          f"bitstream {len(rbf)} bytes")


if __name__ == "__main__":
    main()
