#!/usr/bin/env bash
# Upstream unit tests with the board template's actual host interface.
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
check() {
    local t=$1
    shift
    echo "Testing $t $*"
    iverilog -g2012 -s "tb_$t" -o "$work/test" "tests/tb_$t.sv" "$@"
    vvp "$work/test"
}
board=(rtl/{mem_board_2mb,parity_generator_LS280,SDRAM_Controller_Flat}.sv)
check xl_ram rtl/lisa_page_latch.sv "${board[@]}"
check xl_ram -DSIMULATION rtl/lisa_page_latch.sv "${board[@]}"
check video rtl/clock_divider.v rtl/sdram_lisa.sv "${board[@]}"
vvp "$work/test" +stock
check cpu_rom_override rtl/cpu_rom_override.sv template/sys/hps_io.sv
drives=(rtl/{sony_drive,sony_gcr_encoder}.sv)
check twiggy_rom rtl/6502.v rtl/ALU.v rtl/sony_gcr_encoder.sv
check sony_rom -DSIMULATION rtl/6502.v rtl/ALU.v rtl/addressable_latch_LS259.sv "${drives[@]}"
for test in twiggy_dual sony_media twiggy; do
    check "$test" -DSIMULATION "${drives[@]}"
done
