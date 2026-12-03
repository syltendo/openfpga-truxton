# Banc de parité — Jalon 1 (extraction de `toaplan_v1`)

Ce document décrit le banc de simulation qui prouve que l'extraction
mécanique de `toaplan_v1` hors du monolithe MiSTer `emu` (zerowing,
© Erin Olafson / va7deo) ne change rien à la logique préservée. Aucune
intégration APF/Pocket n'est faite à ce jalon : pas de PLL Pocket, pas de
top APF, pas de vidéo/audio Pocket.

## Architecture

```
                 +---------------- tb_parity (Verilator, sim/tb_parity.sv)
                 |  horloges fournies par le harnais C++ (sim/main.cpp) :
                 |    CLK_50M = 70 MHz (2 evals/cycle), CLK_AUDIO = 24,576 MHz
                 |    (accumulateur DDS ; au plus un demi-front d'horloge
                 |    audio par cycle clk_sys, aucun front perdu)
                 |  RESET maintenu 100 cycles.
                 |
   -DORIGINAL    |    dut = emu (src/orig/zerowing.sv, copie du référence)
                 |    (défaut) dut = truxton_test_top (sim/truxton_test_top.sv)
                 |
                 |  sdram_chip_model (sim/sdram_chip_model.v) derrière les
                 |  broches SDRAM_* du DUT, identique pour les deux bancs.
                 |
                 |  Traces DPI (sim/main.cpp) -> fichiers binaires + hashs
                 |  FNV-1a-64 : voir « Traces ».
                 +----------------
```

Les deux DUT partagent : le même `tb_parity`, le même modèle de puce
SDRAM, les mêmes sources `src/shared/*`, les mêmes netlists GHDL, la même
pompe ioctl, le même modèle comportemental `dual_port_ram`, le même
scénario (voir « Contrat de scénario »).

### DUT original

`emu` verbatim (copie de travail du dépôt gelé zerowing @ cb3a5537), avec
les substitutions de banc ci-dessous. Les defines de construction MiSTer
que le code source suppose sont appliquées : `-DMISTER_FB` (les ports
FB_* de `emu` et le `.*` de `screen_rotate` les exigent) et
`-DPAUSE_OUTPUT_DIM` (le port `dim_video` de `pause` que `zerowing.sv`
connecte sans condition). Le fichier `build_id.v` (généré par le build
MiSTer, absent du dépôt) est remplacé par un stub définissant
`` `BUILD_DATE "sim" `` (sim/build_id.v) ; il ne sert qu'à la chaîne
CONF_STR.

### DUT extrait

`truxton_test_top` (fichier de banc, PAS un top APF) contient :

- `toaplan_v1` (src/extract/toaplan_v1.sv) — l'extraction mécanique ;
- le contrôleur SDRAM (netlist GHDL de sdram.vhd), à l'extérieur du
  module, conformément au schéma §7.1 de la cartographie Mission 3 ; son
  reset est `~locked` du PLL comportemental du top de test ;
- la même pompe ioctl, qui produit les signaux ioctl/joy/sw du module ;
- `pcb` lié à `4'd4`, `sw0/sw1/sw2` = 01/00/00, les entrées « status
  réduits » du module liées aux mêmes valeurs que le scénario original
  (tout à 0, voir le contrat) ;
- le reset composé du module : `RESET_tb | (ioctl_download & !ioctl_index)`,
  c'est-à-dire exactement l'expression de `emu` une fois status[0],
  buttons[1] et key_reset fixés à 0 par le scénario.

## Substitutions identiques pour les deux DUT

| Bloc réel | Substitution | Fidélité / limite |
|---|---|---|
| `hps_io` (framework MiSTer) | `sim/hps_io_stub.v` + `sim/ioctl_pump.v` : mêmes ports, protocole joué autonomement sur clk_sys | status=0, boutons/joysticks/PS2 à 0 ; voir le contrat |
| PLL Altera (`rtl/pll.v`) | `sim/pll_behavioral.v` : passthrough (le banc drive CLK_50M à 70 MHz, la vraie fréquence de clk_sys), `locked` après 16 cycles | le déphasage de clk_70M (SDRAM_CLK) n'est pas reproduit ; le modèle de puce est synchrone à SDRAM_CLK et échantillonne/drive avec la même convention pré-front, ce qui préserve le protocole contrôleur↔puce |
| `dual_port_ram` (altsyncram) | `sim/dual_port_ram_model.v`, UN modèle paramétré | reproduit la configuration exacte du generic map de dual_port_ram.vhd : BIDIR_DUAL_PORT, adresses/données/contrôles enregistrés par port sur son horloge (A: CLOCK0, B: CLOCK1), sorties NON enregistrées, NEW_DATA_NO_NBE_READ sur les deux ports, mémoire initialisée à 0 (power_up_uninitialized="FALSE"). Limite connue : le cas lecture/écriture inter-ports à la même adresse au même cycle suit la sémantique « new data » du modèle partagé ; les deux DUT partagent le modèle, donc tout écart résiduel éventuel est commun |
| puce SDRAM | `sim/sdram_chip_model.v` | mémoire 16 bits plate indexée {bank,row,col} ; décode ACTIVE/READ/WRITE, latence CAS 2, burst 2 séquentiel (la donnée de lecture est présentée exactement aux cycles où le contrôleur la verrouille : first_word à wait_counter=2, read_done à 3) ; LOAD MODE/PRECHARGE/AUTO REFRESH acceptés sans effet. Le contrôleur, lui, est le VRAI sdram.vhd converti par GHDL (géométrie d'origine COL=9/ROW=13/BANK=2, CLK_FREQ=70.0) |
| `arcade_video`, `screen_rotate` | stubs à ports identiques, sorties à 0 (sim/arcade_video_stub.v, sim/screen_rotate_stub.v) — DUT original seulement | ce sont des puits de sortie purs : rien de ce qu'ils produisent ne revient dans la logique de jeu ; les signaux tracés (rgb/hsync/vsync/hbl/vbl) sont en amont des deux |
| `pause` | présent côté original avec OSD_STATUS=0 et aucune demande : `pause_cpu=0` en permanence. Côté extrait, le module est absent et `pause_cpu` vaut 0 par construction | c'est le contrat du banc : la parité est prouvée sous pause_cpu=0 permanent |
| CLK_AUDIO 24,576 MHz | fourni par le harnais C++ côté original ; absent côté extrait (l'audio extrait est entièrement en clk_sys, voir « Écart fonctionnel prévu ») | seule la SÉQUENCE des échantillons est comparée, pas leur phase |

### La pompe ioctl (sim/ioctl_pump.v)

Un seul module, instancié à l'identique dans le stub hps_io (original) et
dans le top de test (extrait). Scénario, dans l'ordre du MRA Truxton :

1. écriture index 1 : `pcb = 4` ;
2. écritures index 254 : `sw[0]=0x01, sw[1]=0x00, sw[2]=0x00` (défauts DIP
   du MRA) ;
3. download index 0 : `truxton.rom` (lu par `$readmemh` depuis le
   répertoire d'exécution, jamais copié dans le dépôt) streamé octet par
   octet dans l'ordre du fichier, un pulse `ioctl_wr` par octet, adresse
   = adresse de l'octet. Après le 4e octet de chaque mot de 32 bits, la
   pompe GÈLE adresse et donnée jusqu'à l'impulsion `sdram_ack` (règle
   Mission 3 §3.2 : la voie d'écriture n'a aucun handshake hôte ; la règle
   couvre tout le fichier, y compris la queue son ≥ 0x200000 qui est aussi
   écrite en SDRAM par le contrôleur pendant le download).

L'ack est observé par la référence hiérarchique absolue
`tb_parity.dut.sdram_ack` : l'instance DUT s'appelle `dut` et le net ack
s'appelle `sdram_ack` dans les deux bancs (net interne de `emu` côté
original ; net du top de test entre contrôleur et cœur côté extrait).
Mécanisme de simulation uniquement : sur le vrai hardware, l'adaptateur
recevra ack comme un port (jalon 3).

Délai de démarrage : 4096 cycles clk_sys avant la session 1 (le premier
mot attend de toute façon le premier ack, donc la fin de l'INIT SDRAM de
14000 cycles est absorbée par la règle de gel).

## Contrat de scénario (identique des deux côtés)

- `status = 64'd0` : pas de reset OSD, pas de turbo 68k (status[15]=0),
  pas d'échange P1/P2 (status[38]=0), scroll-debug off (status[32]=0,
  donc pas de forcing DIP « No Death »), refresh_mod = 0 (status[19]),
  offsets/largeurs de sync = 0, **volume OPL2 = status[44:43] = 0, soit le
  gain 0x0c (75 %)** — premier échelon de l'option CONF_STR
  « OPL2 Volume » (100/75/50/25 % : l'échelon 0 vaut 75 % dans le tableau
  `opl2_mult` de zerowing.sv).
- boutons = 0, ps2_key = 0 (le handler PS/2 ne tire jamais : les nets
  key_* restent à 0, exactement comme côté extrait où le handler est
  supprimé), joysticks = 0, direct_video = 0, video_rotated = 0.
- `pause_cpu = 0` en permanence (voir substitutions).
- Arrêt : download terminé + 150 frames complètes après le download
  (le boot inclut le long test RAM du 68000 ; 150 frames ≈ boot + ≥ 2 s
  d'attract à 57,61 Hz). Plafond de sécurité du harnais : 600 M cycles.

## Conversions GHDL (artefacts reproductibles, hors dépôt)

Les blocs VHDL conservés (T80 : 7 fichiers ; sdram.vhd ; download_buffer ;
segment ×3 configurations) sont convertis par GHDL 4.1.0 en netlists
Verilog, gardées sous `~/workspace/truxton-work/jalon1/ghdl/final/` avec le
script qui les régénère : `~/workspace/truxton-work/jalon1/ghdl_convert.sh`.
Le Makefile les copie dans `sim/netlists/` (git-ignoré). Adaptations
documentées dans le script :

- entrées de conversion (copies de travail uniquement) : A1 mot-clé
  `entity` ajouté aux 4 instantiations directes façon Quartus du T80 ;
  A2 masque `x"7"` explicite en 9 bits dans le calcul de parité BTR
  (sémantique Synopsys d'origine) ; A3 générique réel `CLK_FREQ` de
  sdram.vhd lié en constante 70.0 (GHDL 4.1 ne sait pas surcharger un
  générique `real` par -g) — c'est la valeur instanciée par zerowing.sv ;
- post-traitements des netlists : P1 paramètres factices portant les
  valeurs d'instanciation (les génériques sont déjà figés par GHDL, les
  sources DUT verbatim gardent leurs `#(...)`) ; P2 renommage des modules
  segment en segment_prog/tile/sprite (les 3 sites d'instanciation de la
  copie de rom_controller.v sont renommés à l'identique — seul écart de la
  copie rom_controller, purement nominal) ; P3 port `DIRSet`→`DIRSET` et
  port `Stop` pendant ajouté à T80pa (zerowing.sv connecte `.Stop()` à un
  port que l'entité T80pa n'exporte pas ; Quartus le tolère, Verilator
  non ; le port ajouté n'est pas drivé, comme une connexion ouverte) ;
  P4 identifiant `do` (mot-clé SystemVerilog) renommé `do_out`, et
  `u0_\reg` renommé `u0_reg` ; P5 déclaration dupliquée de `alu_q` et
  auto-assignation `assign alu_q = alu_q;` (défauts de la netlist GHDL)
  retirées — alu_q garde exactement un driver, la sortie q du sous-module
  ALU, comme dans le VHDL.

`dual_port_ram.vhd` n'est PAS converti : il est remplacé par le modèle
comportemental ci-dessus (c'est une substitution documentée, identique
pour les deux DUT).

## Adaptations des copies de sources (banc uniquement)

Les dépôts de référence ne sont jamais modifiés ; les copies de travail
dans `src/` diffèrent de l'original uniquement par :

1. `src/orig/zerowing.sv` : (a) la table constante `dac` — la déclaration
   `wire [7:0] dac [0:31] = '{...}` n'est pas analysable par Verilator
   5.020 ; elle est remplacée par un `reg` initialisé dans un bloc
   `initial` avec les 32 mêmes valeurs (table en lecture seule, équivalence
   exacte) ; (b) `.HALT_n ( 1'b1 )` → `.HALT_n ( )` dans l'instanciation
   T80pa : Verilator rejette une sortie reliée à une constante (erreur
   PORTSHORT non désactivable) ; HALT_n n'a aucun consommateur dans emu.
   L'extraction hérite de ces deux formes.
2. `src/shared/rom_controller.v` : renommages segment_* (voir P2).
3. `src/extract/opl2_pkg.sv` : l'écart fonctionnel prévu ci-dessous.

Options Verilator liées au style des sources d'origine (identiques pour
les deux builds) : `-Wno-PROCASSWIRE` (les sources assignent
procéduralement des signaux déclarés `wire`, comme l'accepte Quartus ;
fx68k et le cœur partagent ce style) et `-Wno-BLKANDNBLK` (fx68k mélange
assignations bloquantes et non bloquantes sur `Nanod` — c'est aussi le
style accepté par le banc Verilator propre à fx68k).

## Écart fonctionnel prévu (le seul)

Côté extrait, dans la copie de travail des sources OPL2 :
`opl2_pkg.sv` passe `INSTANTIATE_SAMPLE_DAC_CDC` de 1 à 0. Le flux
d'échantillons de l'OPL2 vit alors dans le domaine clk_sys. Le gain
(status[44:43] → valeurs `opl2_mult` d'origine : 0x0c/0x08/0x04/0x00) est
appliqué dans le domaine clk_sys en réutilisant `jtframe_mixer` tel quel
(clk = clk_sys, cen = 1, rst = reset, ch0 = échantillon OPL2) ; un
registre final verrouille la sortie du mixer à chaque `sample_valid`.
Note : le mixer est un gain combinatoire + un registre (latence 1 cycle),
pas un décimateur ; le laisser à cen=1 en clk_sys reproduit la même
séquence de valeurs qu'en CLK_AUDIO. L'audio est comparé en séquence
d'échantillons finaux (après gain) ; un éventuel décalage constant entre
les deux séquences est mesuré et rapporté par sim/compare.py.

## Traces

Échantillonnage (conventions identiques des deux côtés ; valeurs
pré-front, comme les registres du design eux-mêmes) :

| Flux | Contenu | Échantillonné |
|---|---|---|
| bus | `{5'b0, cpu_a[23:0], cpu_as_n, cpu_rw, dtack_n, cpu_dout[15:0], cpu_din[15:0]}` (8 octets) | à chaque pulse clk_10M |
| vid | `{36'b0, rgb[23:0], hsync, vsync, hbl, vbl}` (8 octets) | à chaque pulse clk_7M |
| frm | hash FNV-1a-64 du flux rgb d'une frame (8 octets) | à chaque front montant de vbl (dans le flux échantillonné à clk_7M) |
| aud | valeur de sortie finale 16 bits (2 octets) | à chaque événement sample_valid de l'OPL2 (original : AUDIO_L aux fronts CLK_AUDIO ; extrait : registre final aux fronts clk_sys) |

Critères d'acceptation : identité stricte (octet par octet) des flux bus,
vid et frm ; séquence audio identique (au décalage constant documenté
près) ; download complet + boot + ≥ 2 s d'attract des deux côtés ; zéro
divergence inexpliquée.

## Commandes

```sh
# netlists (si absentes) :
~/workspace/truxton-work/jalon1/ghdl_convert.sh

cd sim
make orig        # build du simulateur DUT original  (obj-orig/truxton_orig)
make extr        # build du simulateur DUT extrait   (obj-extr/truxton_extr)
make run-orig    # traces -> ~/workspace/truxton-work/jalon1/traces/orig_*
make run-extr    # traces -> ~/workspace/truxton-work/jalon1/traces/extr_*
make compare     # comparaison octet par octet + analyse audio
```

La ROM (`~/workspace/truxton-work/truxton.rom`, 0x204000 octets, MD5
fab6d13483be00787f1ec1d45accda5e) n'est jamais copiée dans le dépôt : le
Makefile la convertit en `truxton.hex` dans le répertoire d'exécution
(git-ignoré) et la pompe la lit par `$readmemh`. Les `microrom.mem` /
`nanorom.mem` de fx68k (données du microcode du CPU, partie des sources
GPL) sont copiés dans le répertoire d'exécution par le Makefile.

## Résultat de l'étape 2 — référence originale (porte de passage franchie)

Run complet du DUT original (2026-12-02) :

```
RESULT cycles=326057992 bus=93159426 vid=32605800 frames=150 aud=231575
HASH bus=53f81d107da874d4 vid=66d13a8314333e59 frm=c3a73b78e2fb3558 aud=7a714353565a9d5d
STOPPED COMPLETE
```

Download complet, boot passé, 150 frames après le download (attract).
Chronologie du boot observée sur le bus : tests RAM march (~0x4f40) et
contrôles associés jusqu'à ~100 M cycles ; libération du Z80 (écritures
0 puis 1 à 0x1D0000 dès ~5,3 M cycles) ; handshake sonore 68000↔Z80 via
la RAM partagée (motif 0xff02ffaa à 0x180000, acquittement Z80) ;
programmation du CRTC à ~144 M cycles (crtc = 41e0/2717/0e86/0c06,
soit 449×269 à 7 MHz ≈ 57,9 Hz) ; boucle principale cadencée par la
frame ensuite (int_en basculé à chaque frame). Avant la programmation
du CRTC, video_timing dégénère conformément à son RTL (HTOTAL=1,
vbl jamais levé) : c'est le comportement de l'original, pas un défaut
du banc. Note de surveillance : le fichier de trace `frm` est tamponné
(64 Ko) côté C++ — sa taille sur disque reste à 0 tant que le processus
tourne ; seuls les compteurs et hashs imprimés en fin de run font foi.

## Extraction (étape 3)

`src/extract/toaplan_v1.sv` est produit par un script d'éditions à
ancres exactes (`~/workspace/truxton-work/jalon1/extract.py`, hors
dépôt, rejouable) à partir de `src/orig/zerowing.sv` ; le diff complet
vis-à-vis de l'original a été relu ligne par ligne : il ne contient
que les suppressions/recâblages autorisés (en-tête et ports, hps_io +
CONF_STR, sw/pcb par ports, handler PS/2 → constantes 0, PLL interne,
composition du reset externalisée, pause → `pause_cpu = 1'b0`,
arcade_video/screen_rotate/plomberie, chaîne CLK_AUDIO → gain en
clk_sys + registre final sur sample_valid, instance sdram →
interface en ports, `status[19]` → `status19` dans video_timing et la
FSM de rendu, `status[32]` → `scroll_debug`, `status[38]` →
`swap_p1p2`, `status[15]` → `turbo_68k`). Deux corrections du script
lui-même, sans effet logique : la déclaration `logic signed [15:0]
mono;` de l'original (que la coupe de la région audio emportait) est
préservée, et les déclarations `wire hsync/vsync` du corps sont
retirées car les ports les déclarent désormais (comme rgb/hbl/vbl).
`src/extract/opl2_pkg.sv` = copie du package d'origine avec le seul
écart prévu (INSTANTIATE_SAMPLE_DAC_CDC 1→0). Le top de test de
l'extrait (`sim/truxton_test_top.sv`) rejoue le même scénario :
verrouillage PLL comportemental identique, même pompe, contrôleur
SDRAM (netlist GHDL) externe au cœur, reset composé à l'identique
(`RESET | (ioctl_download & !ioctl_index)`), pcb=4, sw=01/00/00,
entrées réduites aux valeurs du scénario.

Contrôle intermédiaire : sur les 12 premiers M cycles (download +
début du boot), les traces bus/vid/aud de l'extrait sont déjà
octet-identiques à celles de l'original.

## Résultat de l'étape 4 — comparaison (parité complète)

Run de l'extrait, mêmes conditions, même condition d'arrêt :

```
RESULT cycles=326057992 bus=93159426 vid=32605800 frames=150 aud=231575
HASH bus=53f81d107da874d4 vid=66d13a8314333e59 frm=c3a73b78e2fb3558 aud=7a714353565a9d5d
STOPPED COMPLETE
```

`make compare` (comparaison octet par octet des fichiers de traces) :

```
bus: orig 93159426 records, extr 93159426 records -> IDENTICAL
vid: orig 32605800 records, extr 32605800 records -> IDENTICAL
frm: orig 150 records, extr 150 records -> IDENTICAL
aud: orig 231575 samples, extr 231575 samples
aud: IDENTICAL (offset 0)
VERDICT: PARITY OK
```

Même nombre de cycles clk_sys des deux côtés (326 057 992), identité
stricte du bus 68000 cycle par cycle, identité du flux vidéo et des
150 hashs de frames, séquence audio identique sans décalage (offset
0 : la convention d'échantillonnage du registre final sur
sample_valid reproduit exactement la séquence AUDIO_L de l'original).
Zéro divergence. La fenêtre couverte : download complet + boot
complet + 150 frames d'attract (≈ 2,6 s d'attract effectif).

## Revalidation Jalon 2 — ports d'observation pxl_cen / pxl2_cen

Au jalon 2 (intégration APF), deux sorties d'observation ont été
ajoutées à `src/extract/toaplan_v1.sv` : `pxl_cen` et `pxl2_cen`,
reliées par deux `assign` aux nets internes existants `clk_7M` et
`clk_14M` (aucune logique ajoutée ni modifiée — voir le diff du
commit). Le banc a été intégralement relancé (`make extr`,
`make run-extr`, `make compare`) le 2026-12-02 :

```
RESULT cycles=326057992 bus=93159426 vid=32605800 frames=150 aud=231575
HASH bus=53f81d107da874d4 vid=66d13a8314333e59 frm=c3a73b78e2fb3558 aud=7a714353565a9d5d
STOPPED COMPLETE

bus: orig 93159426 records, extr 93159426 records -> IDENTICAL
vid: orig 32605800 records, extr 32605800 records -> IDENTICAL
frm: orig 150 records, extr 150 records -> IDENTICAL
aud: IDENTICAL (offset 0)
VERDICT: PARITY OK
```

Les quatre hashs sont inchangés par rapport au jalon 1 : l'ajout des
ports d'observation est sans effet sur le comportement du module.
