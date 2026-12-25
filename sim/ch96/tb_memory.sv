`timescale 1ns/1ps
module tb_memory #(parameter RETRY=0, FULL=0);
    reg clk_ram=0, scanclk=0, clk_cap=0, pll_locked=0;
    always #4 clk_ram = !clk_ram;
    always #10 scanclk = !scanclk;
    wire phase_en, updn, calibrated;
    wire [4:0] cntsel;
    wire phase_done = !phase_en;
    real phase=1.25;
    always @(posedge phase_en) begin
        if (cntsel !== 1) $fatal(1,"wrong DPS counter");
        phase=phase+(updn ? 0.125 : -0.125);
    end
    always @(clk_ram) clk_cap <= #(phase) clk_ram;
    wire PSRAM_CE_N, PSRAM2_CE_N;
    tri0 [3:0] PSRAM_SIO_IN, PSRAM2_SIO_IN;
    wire [3:0] PSRAM_SIO_OUT, PSRAM2_SIO_OUT;
    wire [3:0] PSRAM_SIO_OE, PSRAM2_SIO_OE;
    for (genvar i=0; i<4; i=i+1) begin
        assign PSRAM_SIO_IN[i] = PSRAM_SIO_OE[i] ? PSRAM_SIO_OUT[i] : 1'bz;
        assign PSRAM2_SIO_IN[i] = PSRAM2_SIO_OE[i] ? PSRAM2_SIO_OUT[i] : 1'bz;
    end
    // Use the model's high impedance idle level with the board pull-downs
    // modelled by tri0, so a command can override them as soon as CE falls.
    aps6404l_model #(.IDLE_NS(4'bzzzz),.TACLK_NS(2.0),.MISS_35(RETRY)) chip1 (
        .sclk(clk_ram), .ce_n(PSRAM_CE_N), .sio(PSRAM_SIO_IN));
    aps6404l_model #(.IDLE_NS(4'bzzzz),.TACLK_NS(5.5),.START_QPI(1)) chip2 (
        .sclk(clk_ram), .ce_n(PSRAM2_CE_N), .sio(PSRAM2_SIO_IN));

    reg clk_sys = 0;
    always #6.133 clk_sys = !clk_sys;
    wire [20:0] addr, ps_addr;
    wire [15:0] din, dout, ps_data, q, md;
    wire [1:0] we, ready;
    wire valid, rd, ras_n, cas_n, write, ml, mh, dot;
    reg [1:0] online = 0;
    always @(posedge clk_sys) online <= {online[0], calibrated};
    ch96_psram phy(.clk(clk_ram), .addr(ps_addr), .din(ps_data), .*);
    defparam phy.cal.PASSES = FULL ? 4 : 1;
    defparam phy.cal.N_WORDS = FULL ? 16 : 4;
    lisa_memory dut(.online(online[1]), .lanes({!mh,!ml}), .*);
    clock_divider divider(.clk_sys(clk_sys), .speed_sel(2'b00), .dotck_en(dot));

    reg [20:0] a;
    reg [2:0] size = 5;
    reg [1:0] mask;
    reg [15:0] data;
    reg ras = 1, cas = 1, reading = 1;
    mem_board_2mb board(
        ._OE_SRAM(write), ._UDS_SRAM(mh), ._LDS_SRAM(ml), .DOUT_SRAM(din),
        .RA(ras ? a[15:8] : a[7:0]),
        .A16(1'b0), .A17(a[16]), .A18(a[17]), .A19(a[18]), .A20(a[19]),
        .A21(a[20]), .RAM_SEL(size), .clk_sys(clk_sys), .dotck_en(dot),
        ._UDS(!mask[1]), ._LDS(!mask[0]), ._CAS(cas), ._RAS(ras), .MREAD(reading),
        .MD_IN(data), .MD_OUT(md), ._HDER_in(1'b1), ._SFER_in(1'b1),
        .A_SRAM(addr), .DIN_SRAM(dout), ._RAS_SDRAM_out(ras_n), ._CAS_SDRAM_out(cas_n)
    );

    integer ops = 0, reads = 0, returned = 0, ticks = 0, launch_tick;
    always @(posedge clk_ram) begin
        ticks = ticks + 1;
        if (rd || |we) begin
            if (ready !== 3 || !online[1]) $fatal(1,"premature request");
            ops = ops + 1;
            if (rd) begin
                reads = reads + 1;
                launch_tick = ticks;
            end
        end
        if (valid) begin
            if (ticks - launch_tick > 22) $fatal(1,"late capture");
            returned = returned + 1;
        end
    end

    // Eight dots per slot, matching the CPU board. Check at T7 before
    // the shift register or the CPU could consume stale data.
    task automatic slot(input [20:0] word_addr, input rd_op, input [1:0] lanes,
                        input [15:0] value, input inhibited);
        integer t, prev;
        begin
            a = word_addr; mask = lanes; reading = rd_op; data = value;
            prev = ops;
            for (t = 0; t < 8; t = t + 1) begin
                @(posedge clk_sys);
                while (!dot) @(posedge clk_sys);
                case (t)
                    0: ras <= 0;
                    2: cas <= 0;
                    5: ras <= 1;
                    6: cas <= 1;
                    7: begin
                        if (ops != prev + !inhibited) $fatal(1,"wrong command count at %h",a);
                        if (!inhibited && rd_op && (md !== value || returned != reads))
                            $fatal(1,"T7 at %h expected %h got %h",a,value,md);
                    end
                endcase
            end
            @(negedge clk_sys);
        end
    endtask
    integer i;
    initial begin
        #100; pll_locked = 1;
        wait(online[1]);
        if (chip1.miss35!=RETRY || !chip1.n_qpien || !chip2.n_qpien)
            $fatal(1,"QPI startup sequence");
        @(negedge clk_sys);
        slot(0,0,3,16'h1234,0);
        slot(21'h100000,0,3,16'h5678,0);
        slot(0,0,2,16'hdead,0);
        slot(0,1,3,16'hde34,0);
        slot(0,0,1,16'hbeef,0);
        slot(0,1,3,16'hdeef,0);
        slot(21'h100000,1,3,16'h5678,0);
        slot(21'h1fffff,0,3,16'habcd,0);
        size=4;
        slot(21'h1f0000,0,3,16'h1111,1);
        slot(21'h1fffff,0,3,16'h1111,1);
        slot(21'h0fffff,0,3,16'h4567,0);
        size=5;
        slot(21'h1fffff,1,3,16'habcd,0);
        size=3;
        slot(21'h100000,1,3,16'hdeef,0);
        size=0;
        slot(21'h040000,0,3,16'h0000,1);
        slot(0,0,0,16'h0000,1);
        size=5;
        // Walk both banks at every relative phase, then sustain
        // back-to-back reads with no idle slots.
        for (i=0;i<512;i=i+1)
            slot(21'h10501*i,0,3,i^16'hc632,0);
        for (i=0;i<512;i=i+1)
            slot(21'h10501*i,1,3,i^16'hc632,0);
        if(chip1.tsp_fails || chip2.tsp_fails || chip1.thd_fails || chip2.thd_fails)
            $fatal(1,"PSRAM timing");
        $display("PASS dual QPI, masks, bank and XL hole, %0d T7 reads, tap %0d",reads,phy.cap_c);
        $finish;
    end
    initial #50000000 $fatal(1,"timeout");
endmodule
