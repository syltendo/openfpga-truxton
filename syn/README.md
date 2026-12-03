# Truxton — projet Quartus Pocket (jalon 2 : squelette)

Squelette APF du port Pocket de Truxton (Toaplan V1, core d'origine
va7deo/zerowing). Objectif du jalon 2 : un projet qui **compile**
(synthèse + fit + timing) sur la cible Pocket, pour prouver le fit.
Le chargement fonctionnel (jalon 3), la vidéo (jalon 4), l'audio
(jalon 5) et les entrées/interact (jalon 6) sont hors périmètre.

## Structure

- `pocket.qpf` / `pocket.qsf` — projet Quartus, révision `truxton`.
  Le QSF reprend les affectations de broches et le device
  (Cyclone V **5CEBA4F23C8**) du `pocket.qsf` du target Pocket de
  jtframe (fork openfpga-gradius), avec `TOP_LEVEL_ENTITY truxton_top`
  et la liste de fichiers du core.
- `pocket.sdc` — copie non modifiée du SDC du target Pocket.
- `core_constraints.sdc` — chargé **avant** `pocket.sdc` :
  `derive_pll_clocks`, horloge générée `dram_clk` depuis la sortie 1
  de la PLL jeu, et les 4 multicycles fx68k (setup ×2 / hold ×1)
  repris de `rtl/fx68k/fx68k.sdc` de zerowing.
- `build.sh` — copie `microrom.mem` / `nanorom.mem` (lus par
  `$readmemb` sous noms nus dans fx68k) puis lance
  `quartus_sh --flow compile pocket -c truxton`.
- `../hdl/` — `truxton_top.v` (top APF), `truxton_adapter.v`
  (adaptateur base ↔ toaplan_v1), `truxton_pll.v` /
  `truxton_pll_0002.v` (PLL jeu), `segment_wrappers.v` (wrappers
  Verilog `segment_prog` / `segment_tile` / `segment_sprite` autour de
  l'entité VHDL unique `segment`).
- `../pocket/` — target Pocket de jtframe vendoré (50 fichiers,
  copies non modifiées du fork openfpga-gradius).
- `../src/vhdl/` — VHDL d'origine zerowing, non modifié :
  `mem/` (sdram, segment, download_buffer, dual_port_ram, math) et
  `t80/` (T80pa + 5 fichiers). Compilé **nativement** par Quartus
  (les netlists GHDL du jalon 1 ne servent qu'au banc Verilator).

## PLL jeu — 70 MHz depuis 74,25 MHz

`truxton_pll` instancie `altera_pll` en mode fractionnaire, dans la
forme des fichiers générés du fork (`pll_audio_0002.v`) et de
zerowing (`pll_0002.v`) : seules les fréquences sont spécifiées,
Quartus dérive les compteurs.

- Référence : `clk_74a` = 74,25 MHz
- Sortie 0 : 70,000 MHz, phase 0 → `clk_sys`
- Sortie 1 : 70,000 MHz, phase −3571 ps (−90° à 70 MHz) → `dram_clk`
- Triplet arithmétique attendu (Mission 7) : N=33, M=280,
  VCO 630 MHz, C=9.

## Tie-offs de squelette (jalon 2)

Valeurs figées pour compiler ; chacune sera traitée à son jalon :

- SDRAM : contrôleur `sdram.vhd` en géométrie **d'origine** (COL=9) ;
  l'adaptation COL=10 est le jalon 3. `sdram_init = pll_locked`,
  `sdram_cs_n` non connecté (comme `jtframe_pocket_top`).
- Chargement : `prog_rdy = sdram_ack` câblé dans l'adaptateur, mais
  la règle de gel d'adresse complète est le jalon 3 ;
  `ioctl_din = 0`, index de slot traduit 1→0, `pcb = 4` figé.
- Options v1 absentes (décision Syl) : `turbo_68k = 0`,
  `swap_p1p2 = 0`, `scroll_debug = 0`, bit status19 = 0, offsets et
  largeurs de sync = 0 — c'est le scénario de parité du jalon 1.
  `ram_tile_buf` conservée ; module Pause non réintroduit
  (bit pause du joystick sans consommateur).
- Vidéo : `rotate = {1'b0, core_mod[0]}` (le sens 90/270 se valide
  au jalon 4) ; sorties analogizer/cartouche et SRAM/CRAM1 du base
  reliées comme les sections inutilisées de `jtframe_pocket_top`.
- Audio : `audio_out` du jeu relié aux entrées son du base,
  `snd_sample = 0` (le chemin audio complet est le jalon 5).

## État du build

**Compilation non exécutée à ce jour** : aucun Quartus réel n'est
installé sur la VM de développement — le chemin documenté
(`~/workspace/toolchain/intelFPGA_lite/22.1/quartus/bin/quartus_sh`)
ne contient qu'un stub (`exit 1`). Vérifications effectuées à la
place : cohérence du QSF (110 affectations de fichiers, 0 manquant),
analyse syntaxique iverilog des 5 fichiers HDL nouveaux (0 erreur de
syntaxe), analyse GHDL des VHDL (propre, hors `altera_mf` qui est une
bibliothèque Quartus). La preuve de fit (LE/M10K/PLL/DSP, slacks)
reste à produire dès qu'un Quartus est disponible (installation
locale ou CI, sur décision de Syl).
