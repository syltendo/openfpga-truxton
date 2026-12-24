#!/bin/sh
# Truxton Pocket port -- Quartus build (Jalon 2 skeleton).
#
# Full flow: analysis & synthesis, fitter, timing analysis.
# The fx68k microcode ROMs are read by $readmemb with bare file names,
# so they are staged next to the project (copies are git-ignored).
#
# Usage:  ./build.sh            (from this directory)
set -e
cd "$(dirname "$0")"

QUARTUS_BIN="${QUARTUS_BIN:-$HOME/workspace/toolchain/intelFPGA_lite/22.1/quartus/bin}"
export PATH="$QUARTUS_BIN:$PATH"

cp ../src/shared/fx68k/microrom.mem ../src/shared/fx68k/nanorom.mem .

quartus_sh --flow compile pocket -c pocket
quartus_sta -t timing_report.tcl
