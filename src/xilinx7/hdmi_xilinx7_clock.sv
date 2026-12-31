// Xilinx 7-series MMCM: pixel, 2.5x and 5x clocks for the mode in hdmi_pkg.
// The defaults are for a 100 MHz single-ended reference, not a board pinout.
module hdmi_xilinx7_clock
    import hdmi_pkg::*;
#(
     parameter int unsigned REFERENCE_HZ = 100_000_000
    ,parameter int unsigned MULTIPLY     = MMCM_MULTIPLY
    ,parameter int unsigned DIVIDE       = MMCM_DIVIDE
    ,parameter bit          INPUT_BUFFER = 1'b1
)
(
     input  logic ref_clk_i
    ,input  logic rst_i
    ,output logic clk_o
    ,output logic clk_x5_o
    ,output logic clk_x2p5_o
    ,output logic locked_o
);
localparam real INPUT_PERIOD_NS = 1.0e9 / real'(REFERENCE_HZ);
localparam real VCO_HZ = real'(REFERENCE_HZ) * real'(MULTIPLY) / real'(DIVIDE);
logic reference_w;
logic feedback_w;
logic feedback_buffered_w;
logic pixel_w;
logic fast_w;
logic gear_w;

initial
begin
    assert (REFERENCE_HZ > 0 && MULTIPLY >= 2 && MULTIPLY <= 64 && DIVIDE >= 1 && DIVIDE <= 106)
        else $fatal(1, "Unsupported HDMI MMCM parameters");
    assert (VCO_HZ / real'(PIXEL_DIV) > 0.995 * real'(PIXEL_HZ) &&
            VCO_HZ / real'(PIXEL_DIV) < 1.005 * real'(PIXEL_HZ))
        else $fatal(1, "HDMI MMCM parameters do not give the pixel clock");
end

if (INPUT_BUFFER)
begin : gen_input_buffer
    IBUF u_reference (.I(ref_clk_i), .O(reference_w));
end
else
begin : gen_buffered_input
    assign reference_w = ref_clk_i;
end

//-----------------------------------------------------------------
// Common MMCM and global buffers; fixed zero phase on both output clocks
//-----------------------------------------------------------------
/* verilator lint_off PINCONNECTEMPTY */
MMCME2_BASE
#(
     .BANDWIDTH("OPTIMIZED")
    ,.CLKIN1_PERIOD(INPUT_PERIOD_NS)
    ,.DIVCLK_DIVIDE(DIVIDE)
    ,.CLKFBOUT_MULT_F(real'(MULTIPLY))
    ,.CLKFBOUT_PHASE(0.0)
    ,.CLKOUT0_DIVIDE_F(real'(PIXEL_DIV))
    ,.CLKOUT0_DUTY_CYCLE(0.5)
    ,.CLKOUT0_PHASE(0.0)
    ,.CLKOUT1_DIVIDE(PIXEL_DIV / 5)
    ,.CLKOUT1_DUTY_CYCLE(0.5)
    ,.CLKOUT1_PHASE(0.0)
    ,.CLKOUT2_DIVIDE(2 * PIXEL_DIV / 5)
    ,.CLKOUT2_DUTY_CYCLE(0.5)
    ,.CLKOUT2_PHASE(0.0)
    ,.STARTUP_WAIT("FALSE")
)
u_mmcm
(
     .CLKIN1(reference_w), .CLKFBIN(feedback_buffered_w), .RST(rst_i), .PWRDWN(1'b0)
    ,.CLKFBOUT(feedback_w), .CLKFBOUTB(), .CLKOUT0(pixel_w), .CLKOUT0B()
    ,.CLKOUT1(fast_w), .CLKOUT1B(), .CLKOUT2(gear_w), .CLKOUT2B(), .CLKOUT3(), .CLKOUT3B()
    ,.CLKOUT4(), .CLKOUT5(), .CLKOUT6(), .LOCKED(locked_o)
);
/* verilator lint_on PINCONNECTEMPTY */

BUFG u_feedback (.I(feedback_w), .O(feedback_buffered_w));
BUFG u_pixel    (.I(pixel_w), .O(clk_o));
BUFG u_fast     (.I(fast_w), .O(clk_x5_o));
BUFG u_gear     (.I(gear_w), .O(clk_x2p5_o));

endmodule
