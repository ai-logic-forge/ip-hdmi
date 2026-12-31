// 10:1 TMDS serialiser with OSERDESE2. No logic runs on the fastest
// clock: each OSERDESE2 sends 4 bits per clk_x2p5_i, and a gearbox there
// cuts pairs of 10 bit words into five times 4 bits.
// Related clocks only: clk_x5_i = 5 * clk_i, clk_x2p5_i = 2.5 * clk_i, all of one MMCM.
// Input words must be registered on clk_i.
module hdmi_serializer
(
     input  logic       clk_i
    ,input  logic       rst_i
    ,input  logic       clk_x2p5_i
    ,input  logic       rst_x2p5_i
    ,input  logic       clk_x5_i
    ,input  logic [9:0] lane0_i
    ,input  logic [9:0] lane1_i
    ,input  logic [9:0] lane2_i
    ,output logic [2:0] tmds_data_o
    ,output logic       tmds_clock_o
);

//-----------------------------------------------------------------
// Pairs of words. Each stays for two pixel clocks, five gearbox clocks
//-----------------------------------------------------------------
logic             second_q;
logic             toggle_q;
logic [2:0][9:0]  first_q;
logic [2:0][19:0] pair_q;

always_ff @ (posedge clk_i)
if (rst_i)
begin
    second_q <= 1'b0;
    toggle_q <= 1'b0;
end
else
begin
    second_q <= !second_q;
    toggle_q <= toggle_q ^ second_q;
end

always_ff @ (posedge clk_i)
if (second_q)
    pair_q  <= {lane2_i, first_q[2], lane1_i, first_q[1], lane0_i, first_q[0]};
else
    first_q <= {lane2_i, lane1_i, lane0_i};

//-----------------------------------------------------------------
// Gearbox. The pair is taken in the middle of its five clocks
//-----------------------------------------------------------------
(* ASYNC_REG = "TRUE" *) logic toggle_meta_q;
(* ASYNC_REG = "TRUE" *) logic toggle_sync_q;
logic             toggle_last_q;
logic [3:0][19:0] shift_q;      // lanes 0 to 2, clock

wire load_w = toggle_sync_q ^ toggle_last_q;

always_ff @ (posedge clk_x2p5_i)
if (rst_x2p5_i)
begin
    toggle_meta_q <= 1'b0;
    toggle_sync_q <= 1'b0;
    toggle_last_q <= 1'b0;
end
else
begin
    toggle_meta_q <= toggle_q;
    toggle_sync_q <= toggle_meta_q;
    toggle_last_q <= toggle_sync_q;
end

always_ff @ (posedge clk_x2p5_i)
if (rst_x2p5_i)
    shift_q <= {{2{10'b0000011111}}, 60'b0};
else
begin
    for (int i = 0; i < 3; i++)
        shift_q[i] <= load_w ? pair_q[i] : {4'b0, shift_q[i][19:4]};
    shift_q[3] <= load_w ? {2{10'b0000011111}} : {shift_q[3][3:0], shift_q[3][19:4]};
end

//-----------------------------------------------------------------
// D1 goes first
//-----------------------------------------------------------------
wire [3:0] pins_w;

for (genvar i = 0; i < 4; i++)
begin : g_lane
    /* verilator lint_off PINCONNECTEMPTY */
    OSERDESE2
    #(
         .SERDES_MODE    ("MASTER")
        ,.DATA_RATE_OQ   ("DDR")
        ,.DATA_WIDTH     (4)
        ,.DATA_RATE_TQ   ("BUF")
        ,.TRISTATE_WIDTH (1)
        ,.INIT_OQ        (1'b0)
        ,.SRVAL_OQ       (1'b0)
        ,.INIT_TQ        (1'b0)
        ,.SRVAL_TQ       (1'b0)
    )
    u_oserdes
    (
         .CLK      (clk_x5_i)
        ,.CLKDIV   (clk_x2p5_i)
        ,.RST      (rst_x2p5_i)
        ,.OCE      (1'b1)
        ,.D1       (shift_q[i][0])
        ,.D2       (shift_q[i][1])
        ,.D3       (shift_q[i][2])
        ,.D4       (shift_q[i][3])
        ,.D5       (1'b0)
        ,.D6       (1'b0)
        ,.D7       (1'b0)
        ,.D8       (1'b0)
        ,.T1       (1'b0)
        ,.T2       (1'b0)
        ,.T3       (1'b0)
        ,.T4       (1'b0)
        ,.TCE      (1'b0)
        ,.TBYTEIN  (1'b0)
        ,.SHIFTIN1 (1'b0)
        ,.SHIFTIN2 (1'b0)
        ,.OQ       (pins_w[i])
        ,.TQ       ()
        ,.OFB      ()
        ,.TFB      ()
        ,.TBYTEOUT ()
        ,.SHIFTOUT1()
        ,.SHIFTOUT2()
    );
    /* verilator lint_on PINCONNECTEMPTY */
end

assign tmds_data_o  = pins_w[2:0];
assign tmds_clock_o = pins_w[3];

`ifndef SYNTHESIS
logic       started_q;
logic [2:0] age_q;

always_ff @ (posedge clk_x2p5_i)
if (rst_x2p5_i)
begin
    started_q <= 1'b0;
    age_q     <= '0;
end
else if (load_w)
begin
    started_q <= 1'b1;
    age_q     <= '0;
end
else if (age_q < 3'd7)
    age_q <= age_q + 3'd1;

assert property (@ (posedge clk_x2p5_i) disable iff (rst_x2p5_i) started_q |-> load_w == (age_q == 3'd4))
    else $error("HDMI serializer needs a pair of words every five clocks");
`endif

endmodule
