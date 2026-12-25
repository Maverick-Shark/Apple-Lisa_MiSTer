module pll(input refclk, rst, output outclk_0, outclk_1, locked);
    assign outclk_0=refclk;
    assign outclk_1=refclk;
    assign locked=1;
endmodule
module ch96_psram_pll(input refclk, phase_en, updn, input [4:0] cntsel,
    output clk, clk_cap, locked, phase_done);
    assign clk=refclk;
    assign clk_cap=refclk;
    assign locked=1;
    assign phase_done=0;
endmodule
module ch96_psram (
    input clk, scanclk, clk_cap, pll_locked, phase_done,
    output phase_en, updn, calibrated,
    output [4:0] cntsel,
    input [20:0] addr,
    input [15:0] din,
    input rd,
    input [1:0] we,
    output [1:0] ready,
    output valid,
    output [15:0] q,
    output PSRAM_CE_N, PSRAM2_CE_N,
    output [3:0] PSRAM_SIO_OUT, PSRAM_SIO_OE, PSRAM2_SIO_OUT, PSRAM2_SIO_OE,
    input [3:0] PSRAM_SIO_IN, PSRAM2_SIO_IN
);
    // Integrated boot uses a fixed-latency memory model in master ticks.
    // memory.sh covers the independent clocks, real PHY and pad protocol.
    reg [15:0] mem[0:2097151];
    reg [3:0] delay_count=0;
    reg [15:0] data;
    assign q=data;
    assign valid=delay_count==1;
    assign calibrated=1;
    assign ready={2{!delay_count}};
    always @(posedge clk) begin
        if(delay_count) delay_count<=delay_count-1;
        if(rd || |we) begin
            if(delay_count || (rd && |we)) $fatal(1,"overlap");
            if(we[0]) mem[addr][7:0]<=din[7:0];
            if(we[1]) mem[addr][15:8]<=din[15:8];
            if(rd) begin
                data<=mem[addr];
                delay_count<=14;
            end
        end
    end
endmodule

module boot (
    input clk, reset, uio, strobe,
    input [15:0] word,
    output pixel, hs, vs, de, powered, running, selected, twiggy,
    output [7:0] green,
    output [23:0] addr,
    output reg [31:0] writes=0, reads=0, cpu_reads=0, fetches=0
);
    wire [45:0] hb;
    assign hb[35:33]={1'b0,uio,strobe};
    assign hb[31:16]=word;
    emu dut(.CLK_50M(clk),.RESET(reset),.HPS_BUS(hb),
            .CE_PIXEL(pixel),.VGA_HS(hs),.VGA_VS(vs),.VGA_DE(de),.VGA_G(green));
    assign powered=dut.lisa_on;
    assign running=dut.core.cpu_board._RESET;
    assign addr={dut.core.cpu_board.UA,1'b0};
    assign selected=dut.cpu_3a;
    assign twiggy=dut.twiggy;
    reg as_d=1;
    always @(posedge clk) begin
        as_d<=dut.core._AS;
        if(running && as_d && !dut.core._AS) fetches<=fetches+1;
        if(|dut.ps_we) writes<=writes+1;
        if(dut.ps_rd) begin
            reads<=reads+1;
            if(!dut.core.cpu_board.VIDEO) cpu_reads<=cpu_reads+1;
        end
        if(dut.speed_4x) $fatal(1,"unexpected turbo mode");
        if(dut.DDRAM_RD || dut.DDRAM_WE) $fatal(1,"unexpected DDR access");
    end
endmodule
