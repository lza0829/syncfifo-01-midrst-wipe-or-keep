#!/bin/sh
# Run the mid-stream reset fixture under one authority.
#   $1  midrst_hard_wipe | midrst_soft_keep   (default: hard wipe)
# Writes data/runs/midrst_<policy>.log.  Each authority keeps its own log so
# the harness can prove the two post-reset shapes are mutually exclusive.
set -e
ROOT="$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/data/runs"
mkdir -p "$OUT"
cd "$ROOT"

POLICY="${1:-midrst_hard_wipe}"
case "$POLICY" in
  midrst_soft_keep) SOFT=1 ;;
  *)                POLICY=midrst_hard_wipe; SOFT=0 ;;
esac

RTL="rtl/fifo_mem.v rtl/fifo_ptr.v rtl/fifo_flags.v rtl/sync_fifo.v"
BIN="$OUT/midrst_${POLICY}.vvp"

iverilog -g2012 -I rtl -o "$BIN" $RTL tb/tb_mid_reset.v
vvp "$BIN" +soft="$SOFT" | tee "$OUT/midrst_${POLICY}.log"

grep -q "MIDRST_PASS" "$OUT/midrst_${POLICY}.log"
echo "MIDRST_RUN policy=${POLICY} soft=${SOFT}"
