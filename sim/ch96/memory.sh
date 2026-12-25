#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
base=template/sys/psram
iverilog -g2012 -DMODEL_WAIT_EB="${WAIT_EB:-7}" -s tb_memory -Ptb_memory.RETRY="${RETRY:-0}" \
    -Ptb_memory.FULL="${FULL:-0}" -o "$work/memory" sim/ch96/tb_memory.sv rtl/ch96/*.sv \
    rtl/{clock_divider.v,mem_board_2mb.sv,SDRAM_Controller_Flat.sv,parity_generator_LS280.sv} \
    "$base"/{psram,psram_cal3,psram_dps}.sv "$base/sim/aps6404l_model.sv"
vvp "$work/memory"
