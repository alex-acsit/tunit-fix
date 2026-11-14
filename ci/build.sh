#!/usr/bin/env bash
# Builds one T Unit core from sources/<dir> with the patches applied.
# usage: ci/build.sh <source dir> <variant: adpcm|dcs> <build date YYMMDD>
# Runs inside a Quartus 17.0 Lite container with sv2v on PATH (or $SV2V).
#
# This replaces blahm1d's Windows build wrapper (tools/build_tunit.sh), which
# needs his shared-host locks and cygpath. It keeps the parts that matter:
# the same sv2v netlist step and defines, the same project and seed, and a
# timing gate between the fit and publishing: quartus_sta exits 0 even when
# timing fails, so the slack is read from the report and a failing build
# never produces an RBF.
set -euo pipefail
SRC="$1"; VARIANT="$2"; DATE="$3"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SV2V="${SV2V:-sv2v}"
WORK="$ROOT/work/$(basename "$SRC")"
rm -rf "$WORK"; mkdir -p "$(dirname "$WORK")"
cp -r "$ROOT/$SRC" "$WORK"
cd "$WORK"

for p in "$ROOT"/patches/*.patch; do
  echo "applying $(basename "$p")"
  patch -p1 --forward < "$p"
done

case "$VARIANT" in
  adpcm) DEF="-DTUNIT_NO_DCS" ;;
  dcs)   DEF="-DTUNIT_NO_ADPCM" ;;
  *) echo "variant must be adpcm or dcs" >&2; exit 2 ;;
esac

mkdir -p build_syn
mapfile -t FILES < <(tr -d '\r' < tools/quartus_sv2v_files.txt | grep -v '^\s*#' | sed '/^\s*$/d')
echo "sv2v: ${#FILES[@]} files, -DSYNTHESIS $DEF"
"$SV2V" -DSYNTHESIS $DEF "${FILES[@]}" > build_syn/tunit_core.v
test -s build_syn/tunit_core.v

# What blahm1d's wrapper exports for tools/tunit_build_guard.tcl and the
# deterministic build-id pre-flow; production policy (no diag, main ascal).
export TUNIT_BUILD_WRAPPER_ACTIVE=1 FPGA_QUARTUS_LOCK_HELD=1 TUNIT_FIFO_TICKET_HELD=1
export FPGA_SESSION=ci TUNIT_BUILD_VARIANT="$VARIANT" TUNIT_ASCAL_POLICY=main
export TUNIT_ARTIFACT_ID="" TUNIT_AB_REFERENCE_MANIFEST="" TUNIT_DIAG_BUILD=0
export TUNIT_BUILD_DATE="$DATE"

quartus_sh --flow compile Arcade-TUnit > quartus.log 2>&1 || { tail -60 quartus.log; exit 1; }

# Timing gate: every slack in the STA summary must be >= 0.
SUM=output_files/Arcade-TUnit.sta.summary
test -f "$SUM"
echo "---- timing summary"
grep -E "^Type|^Slack" "$SUM" | paste - - | sed 's/\s\+/ /g'
NEG=$(awk -F: '/^Slack/ { if ($2+0 < 0) n++ } END { print n+0 }' "$SUM")
CHECKS=$(grep -c '^Slack' "$SUM")
echo "timing checks: $CHECKS, failing: $NEG"
if [ "$NEG" -ne 0 ] || grep -q "Timing requirements not met" output_files/*.sta.rpt; then
  echo "TIMING FAILED: not publishing this RBF" >&2
  mv output_files/Arcade-TUnit.rbf output_files/Arcade-TUnit.rbf.MISTIMED 2>/dev/null || true
  exit 3
fi
test -s output_files/Arcade-TUnit.rbf
echo "OK: output_files/Arcade-TUnit.rbf ($(stat -c %s output_files/Arcade-TUnit.rbf) bytes)"
