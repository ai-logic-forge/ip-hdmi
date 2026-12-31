module hdmi_audio_fifo
#(
    parameter int unsigned DEPTH = 16
)
(
     input  logic                      clk_i
    ,input  logic                      rst_i
    ,input  logic                      push_i
    ,input  logic signed [15:0]        left_i
    ,input  logic signed [15:0]        right_i
    ,input  logic                      pop_i
    ,output logic                      valid_o
    ,output logic signed [15:0]        left_o
    ,output logic signed [15:0]        right_o
    ,output logic [$clog2(DEPTH):0]    level_o
    ,output logic                      overflow_o
    ,output logic                      underflow_o
);
localparam int unsigned PTR_WIDTH = $clog2(DEPTH);
localparam int unsigned LEVEL_WIDTH = PTR_WIDTH + 1;

//-----------------------------------------------------------------
// Atomic stereo storage and acceptance rules; no empty bypass
//-----------------------------------------------------------------
logic [31:0] mem_q [DEPTH];
logic [PTR_WIDTH-1:0] rd_ptr_q;
logic [PTR_WIDTH-1:0] wr_ptr_q;
logic [LEVEL_WIDTH-1:0] level_q;
logic [LEVEL_WIDTH-1:0] level_d;
logic pop_w;
logic push_w;
logic overflow_q;
logic underflow_q;

initial
    assert (DEPTH >= 2 && (DEPTH & (DEPTH - 1)) == 0)
        else $fatal(1, "Audio FIFO depth must be a power of two >= 2");

assign valid_o     = level_q != 0;
assign pop_w       = pop_i && valid_o;
assign push_w      = push_i && (level_q < LEVEL_WIDTH'(DEPTH) || pop_w);
assign left_o      = valid_o ? $signed(mem_q[rd_ptr_q][31:16]) : 16'sd0;
assign right_o     = valid_o ? $signed(mem_q[rd_ptr_q][15:0]) : 16'sd0;
assign level_o     = level_q;
assign overflow_o  = overflow_q;
assign underflow_o = underflow_q;

always_comb
begin
    level_d = level_q;

    if (push_w && !pop_w)
        level_d = level_q + 1'b1;
    else if (pop_w && !push_w)
        level_d = level_q - 1'b1;
end

//-----------------------------------------------------------------
// Pointers, occupancy and sticky diagnostics
//-----------------------------------------------------------------
always_ff @ (posedge clk_i)
if (rst_i)
begin
    rd_ptr_q    <= '0;
    wr_ptr_q    <= '0;
    level_q     <= '0;
    overflow_q  <= 1'b0;
    underflow_q <= 1'b0;
end
else
begin
    level_q <= level_d;

    if (push_w)
    begin
        mem_q[wr_ptr_q] <= {left_i, right_i};
        wr_ptr_q       <= wr_ptr_q + 1'b1;
    end

    if (pop_w)
        rd_ptr_q <= rd_ptr_q + 1'b1;

    if (push_i && !push_w)
        overflow_q <= 1'b1;

    if (pop_i && !pop_w)
        underflow_q <= 1'b1;
end

assert property (@ (posedge clk_i) disable iff (rst_i)
    level_q <= LEVEL_WIDTH'(DEPTH))
    else $error("Audio FIFO occupancy out of range");

assert property (@ (posedge clk_i) disable iff (rst_i)
    valid_o && !pop_i |=> valid_o && $stable({left_o, right_o}))
    else $error("Audio FIFO head changed without pop");

endmodule
