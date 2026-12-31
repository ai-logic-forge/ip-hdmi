// Board-independent reset/HPD sequencer. Clocks come from the board PLL.
// HPD and PLL lock are asynchronous reset requests; they are never used as clocks.
module hdmi_link_reset
#(
    parameter int unsigned HOLD_CYCLES = 1024
)
(
     input  logic clk_i
    ,input  logic clk_x2p5_i
    ,input  logic rst_i
    ,input  logic pll_locked_i
    ,input  logic hpd_i
    ,output logic rst_o
    ,output logic rst_x2p5_o
);
localparam int unsigned COUNT_WIDTH = HOLD_CYCLES > 1 ? $clog2(HOLD_CYCLES) : 1;
logic reset_request_w;
(* ASYNC_REG = "TRUE" *) logic fast_reset_meta_q;
(* ASYNC_REG = "TRUE" *) logic fast_reset_q;
(* ASYNC_REG = "TRUE" *) logic fast_ready_meta_q;
(* ASYNC_REG = "TRUE" *) logic fast_ready_q;
logic [COUNT_WIDTH-1:0] hold_count_q;
logic pixel_reset_q;

initial
    assert (HOLD_CYCLES >= 1)
        else $fatal(1, "HDMI reset hold must be at least one pixel clock");

assign reset_request_w = rst_i || !pll_locked_i || !hpd_i;
assign rst_o           = pixel_reset_q;
assign rst_x2p5_o        = fast_reset_q;

//-----------------------------------------------------------------
// Immediate assertion even with stopped clocks; two-edge fast release
//-----------------------------------------------------------------
always_ff @ (posedge clk_x2p5_i or posedge reset_request_w)
if (reset_request_w)
begin
    fast_reset_meta_q <= 1'b1;
    fast_reset_q      <= 1'b1;
end
else
begin
    fast_reset_meta_q <= 1'b0;
    fast_reset_q      <= fast_reset_meta_q;
end

//-----------------------------------------------------------------
// Qualify fast-domain readiness in the pixel domain before releasing it
//-----------------------------------------------------------------
always_ff @ (posedge clk_i or posedge reset_request_w)
if (reset_request_w)
begin
    fast_ready_meta_q <= 1'b0;
    fast_ready_q      <= 1'b0;
end
else
begin
    fast_ready_meta_q <= !fast_reset_q;
    fast_ready_q      <= fast_ready_meta_q;
end

// Count only after the synchronized fast-ready indication. This counter holds
// reset for HOLD_CYCLES pixel edges; each HPD/lock interruption restarts it.
always_ff @ (posedge clk_i or posedge reset_request_w)
if (reset_request_w)
begin
    hold_count_q  <= '0;
    pixel_reset_q <= 1'b1;
end
else if (!fast_ready_q)
begin
    hold_count_q  <= '0;
    pixel_reset_q <= 1'b1;
end
else if (pixel_reset_q)
begin
    if (hold_count_q == COUNT_WIDTH'(HOLD_CYCLES - 1))
        pixel_reset_q <= 1'b0;
    else
        hold_count_q <= hold_count_q + 1'b1;
end

assert property (@ (posedge clk_i) disable iff (rst_o)
    1'b1 |-> fast_ready_q && !rst_x2p5_o)
    else $error("HDMI pixel reset released before fast domain was ready");

endmodule
