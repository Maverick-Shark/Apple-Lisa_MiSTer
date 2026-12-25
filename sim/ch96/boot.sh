#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
work=${1:-$(mktemp -d)}
mkdir -p "$work"
work=$(cd "$work" && pwd)
if [ "$#" = 0 ]; then trap 'rm -rf -- "$work"' EXIT; fi
cp rtl/*.mem "$work/"
printf '`define BUILD_DATE "000000"\n' > "$work/build_id.v"
# Build the upstream T80 simulation netlist in scratch space. Some awks
# lack GNU word boundaries, so do the keyword substitution with sed too.
mkdir -p "$work/rtl"
ln -sfn "$PWD/rtl/T80" "$work/rtl/T80"
script="$PWD/tests/make_t80_netlist.sh"
(cd "$work"; sh "$script")
sed -i 's/\<do\>/do_o/g' "$work/local/t80sim/t80se_net.v"
# The generated COP ROM decodes a 10-bit address into a 1024-bit
# one-hot vector. Use the same table indexed directly in simulation.
awk '
  /^module t420_rom$/ { rom=1 }
  /^endmodule/ { rom=0 }
  rom && /case \(n2152\)/ { sub(/n2152/,"a") }
  rom && /1024.b[01]+:/ {
      bits=substr($1,7,1024)
      if (bits !~ /^0*10*$/ || length(bits)!=1024) exit 1
      n=1024-index(bits,"1")
      if (seen[n]++) exit 1
      $1="10\047d" n ":"
      count++
  }
  { print }
  END { if (count!=1024) exit 1 }
' rtl/t420_notri.v > "$work/cop.sv"
# PS2DIV=0. Bring the disabled PS/2 block declarations into scope.
sed '/wire        io_strobe=/i\
reg kbd_we, kbd_rd, mouse_we, mouse_rd;\
reg [7:0] kbd_data, mouse_data;\
wire [8:0] kbd_data_host, mouse_data_host;' template/sys/hps_io.sv > "$work/hps_io.sv"
mapfile -t rtl < <(awk '$3 ~ /^(SYSTEMVERILOG_FILE|VERILOG_FILE)$/ && $4 !~ /sdram_|rtl\/pll.sv|rtl\/fx68k|uaddrPla|t420_notri/ {print $4}' files.qip)
verilator --cc --exe --build -j 1 --output-split 999999 --output-split-cfuncs 999999 \
    -O2 --top-module boot --Mdir "$work/obj" -Wno-fatal -Wno-BLKANDNBLK \
    -Wno-PROCASSWIRE -Wno-PINMISSING -Wno-WIDTH -Wno-TIMESCALEMOD --bbox-unsup \
    -I"$work" -I"$PWD" -Irtl -DMISTER_CHAMELEON96 \
    sim/ch96/boot.sv rtl/ch96/lisa_memory.sv rtl/{fx68k,fx68kAlu,uaddrPla}.sv \
    "$work"/local/t80sim/t80se_{net,shim}.v "$work"/{cop,hps_io}.sv "${rtl[@]}" \
    template/sys/{math,video_freak}.sv "$PWD/sim/ch96/boot.cpp"
(cd "$work"; obj/Vboot; obj/Vboot xl)
