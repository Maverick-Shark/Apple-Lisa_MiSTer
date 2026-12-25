// Fixed 125 MHz QPI clock independent from the Lisa clock.
// VCO = 50 MHz x 20. C0 and C1 divide by 8. C1 starts 1.25 ns late.
module ch96_psram_pll (
    input refclk, phase_en, updn,
    input [4:0] cntsel,
    output clk, clk_cap, locked, phase_done
);
    altera_pll #(
        .fractional_vco_multiplier("false"), .reference_clock_frequency("50.0 MHz"),
        .operation_mode("direct"), .number_of_clocks(2),
        .output_clock_frequency0("125 MHz"), .phase_shift0("0 ps"), .duty_cycle0(50),
        .output_clock_frequency1("125 MHz"), .phase_shift1("1250 ps"), .duty_cycle1(50),
        .pll_type("Cyclone V"), .pll_subtype("DPS"),
        .m_cnt_hi_div(10), .m_cnt_lo_div(10),
        .n_cnt_hi_div(256), .n_cnt_lo_div(256), .n_cnt_bypass_en("true"),
        .c_cnt_hi_div0(4), .c_cnt_lo_div0(4),
        .c_cnt_hi_div1(4), .c_cnt_lo_div1(4),
        .c_cnt_prst1(2), .c_cnt_ph_mux_prst1(2),
        .pll_vco_div(1), .pll_cp_current(30), .pll_bwctrl(2000),
        .pll_output_clk_frequency("1000.000000 MHz"), .pll_fractional_division("0"),
        .mimic_fbclk_type("gclk"), .pll_fbclk_mux_2("m_cnt"), .pll_slf_rst("true")
    ) altera_pll_i (
        .rst(1'b0), .refclk(refclk), .outclk({clk_cap,clk}), .locked(locked),
        .scanclk(refclk), .cntsel(cntsel), .phase_en(phase_en), .updn(updn),
        .phase_done(phase_done), .fboutclk(), .fbclk(1'b0)
    );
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
    // Calibration is independent of CPU, OSD and download resets. Retry
    // cold/warm chip initialization if the two eyes do not overlap.
    wire cal_done, cal_fail;
    reg [3:0] power = 0;
    always @(posedge clk or negedge pll_locked)
        if (!pll_locked) power <= 0;
        else if (cal_done && cal_fail) power <= 0;
        else power <= {power[2:0],1'b1};
    wire phy_reset_n = power[3];
    assign calibrated = phy_reset_n && cal_done && !cal_fail;

    wire ready1, ready2, crd1, crd2, cwe1, cwe2;
    wire [15:0] dout1, dout2, cdin;
    wire [22:0] caddr;
    wire [1:0] cwtbt;
    wire [2:0] cap_c;
    wire step_req, step_up, step_done, step_err;
    reg clk_det;
    always @(posedge clk_cap) clk_det <= clk;

    // Calibrate before granting either chip to the Lisa.
    psram_cal3 #(.BASE_ADDR(23'h7ff000), .S(32)) cal (
        .clk(clk), .rst_n(phy_reset_n), .recal(1'b0),
        .ready1(ready1), .dout1(dout1), .rd1(crd1), .we1(cwe1),
        .ready2(ready2), .dout2(dout2), .rd2(crd2), .we2(cwe2),
        .addr(caddr), .wtbt(cwtbt), .din(cdin), .cap_c(cap_c),
        .dps_req_tgl(step_req), .dps_req_up(step_up),
        .dps_done_tgl(step_done), .dps_err(step_err),
        .clk_det(clk_det), .done(cal_done), .fail(cal_fail)
    );
    psram_dps #(.CNTSEL(5'd1)) dps (
        .scanclk(scanclk), .rst_n(phy_reset_n),
        .req_tgl(step_req), .req_up(step_up), .done_tgl(step_done),
        .err(step_err), .phase_en(phase_en), .updn(updn),
        .cntsel(cntsel), .phase_done(phase_done)
    );

    // One chip per byte, both addressed by Lisa word number. Only
    // calibration uses word mode. Reads always fetch both lanes.
    wire valid1, valid2;
    assign ready = {ready2,ready1};
    assign valid = calibrated && valid1 && valid2;

    psram #(.LEAN(2), .NEG_LAUNCH(1)) psram1 (
        .clk(clk), .reset(!phy_reset_n), .init(!pll_locked),
        .ce_n(PSRAM_CE_N), .sio_out(PSRAM_SIO_OUT),
        .sio_oe(PSRAM_SIO_OE), .sio_in(PSRAM_SIO_IN),
        .clk_cap(clk_cap), .cap_sel(cap_c), .ready(ready1),
        .addr(calibrated ? {2'b00,addr} : caddr), .wtbt(calibrated ? 2'b00 : cwtbt),
        .rd(calibrated ? rd : crd1), .we(calibrated ? we[0] : cwe1),
        .din(calibrated ? {8'd0,din[7:0]} : cdin), .dout(dout1),
        .qvalid(valid1), .qbyte(q[7:0])
    );

    psram #(.LEAN(2), .NEG_LAUNCH(1)) psram2 (
        .clk(clk), .reset(!phy_reset_n), .init(!pll_locked),
        .ce_n(PSRAM2_CE_N), .sio_out(PSRAM2_SIO_OUT),
        .sio_oe(PSRAM2_SIO_OE), .sio_in(PSRAM2_SIO_IN),
        .clk_cap(clk_cap), .cap_sel(cap_c), .ready(ready2),
        .addr(calibrated ? {2'b00,addr} : caddr), .wtbt(calibrated ? 2'b00 : cwtbt),
        .rd(calibrated ? rd : crd2), .we(calibrated ? we[1] : cwe2),
        .din(calibrated ? {8'd0,din[15:8]} : cdin), .dout(dout2),
        .qvalid(valid2), .qbyte(q[15:8])
    );
endmodule
