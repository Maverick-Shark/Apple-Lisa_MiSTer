// Fixed 1x Lisa memory slots. The normal RAM board has already multiplexed
// the DRAM address and applied the installed-size and XL bank masks.
module lisa_memory (
    input clk_sys, clk_ram, calibrated, online,
    input ras_n, cas_n, write,
    input [1:0] lanes,
    input [20:0] addr,
    input [15:0] din,
    output reg [15:0] dout = 0,

    output reg [20:0] ps_addr,
    output reg [15:0] ps_data,
    output rd,
    output [1:0] we,
    input [1:0] ready,
    input valid,
    input [15:0] q
);
    // CAS falls at T2. Sample the forwarded read address on the next
    // master edge. As on the SDRAM path, give writes another clock for
    // the byte strobes and data. A stretched CAS is just one operation.
    reg cas_d = 1, issued = 0, request = 0;
    reg [1:0] mask;
    wire start = online && !ras_n && !cas_n && !issued &&
                 (write ? (!cas_d && |lanes) : cas_d);
    reg [17:0] returning = 0;
    reg [15:0] reply;
    always @(posedge clk_sys) begin
        cas_d <= cas_n;
        if (cas_n || !online) issued <= 0;
        if (start) begin
            issued <= 1;
            request <= !request;
            ps_addr <= addr;
            ps_data <= din;
            mask <= write ? lanes : 2'b00;
        end
        // At 1x there are 20 master periods from T2 to the T7 load.
        // Capture at T7-1 (18 periods after request, 220.86 ns).
        returning <= {returning[16:0], start && !write};
        if (returning[17]) dout <= reply;
    end

    // Bundled data: request payload stays put for the rest of the slot
    // (32 master periods between slots). Up to 3 QPI clocks to launch,
    // then <=22 to the registered byte pair with LEAN=2, 200 ns total
    // at 125 MHz. Hold that pair unchanged until the next read.
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] req_sync = 0;
    reg seen = 0;
    wire launch = calibrated && (&ready) && req_sync[1] != seen;
    assign rd = launch && !mask;
    assign we = {2{launch}} & mask;
    always @(posedge clk_ram) begin
        req_sync <= {req_sync[0], request};
        if (!calibrated || launch) seen <= req_sync[1];
        if (valid) reply <= q;
    end
endmodule
