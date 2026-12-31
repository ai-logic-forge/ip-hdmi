// Simulation-only model of OSERDESE2 for the one configuration used here:
// master, DDR, 4 bits per CLKDIV, D1 first. The latency is not that of the
// device. Do not include in synthesis sources.
module OSERDESE2
#(
     parameter SERDES_MODE    = "MASTER"
    ,parameter DATA_RATE_OQ   = "DDR"
    ,parameter DATA_WIDTH     = 4
    ,parameter DATA_RATE_TQ   = "BUF"
    ,parameter TRISTATE_WIDTH = 1
    ,parameter INIT_OQ        = 1'b0
    ,parameter SRVAL_OQ       = 1'b0
    ,parameter INIT_TQ        = 1'b0
    ,parameter SRVAL_TQ       = 1'b0
)
(
     input      CLK, CLKDIV, RST, OCE
    ,input      D1, D2, D3, D4, D5, D6, D7, D8
    ,input      T1, T2, T3, T4, TCE, TBYTEIN, SHIFTIN1, SHIFTIN2
    ,output reg OQ
    ,output     TQ, OFB, TFB, TBYTEOUT, SHIFTOUT1, SHIFTOUT2
);
    reg [3:0] hold_q;
    reg [3:0] shift_q;
    reg [1:0] count_q;

    initial
        if (SERDES_MODE != "MASTER" || DATA_RATE_OQ != "DDR" || DATA_WIDTH != 4)
            $fatal(1, "Unsupported OSERDESE2 configuration");

    always @(posedge CLKDIV)
        hold_q <= {D4, D3, D2, D1};

    always @(posedge CLK or negedge CLK)
        if (RST) begin
            count_q <= 2'd0;
            shift_q <= 4'd0;
            OQ      <= 1'b0;
        end else begin
            count_q <= count_q + 2'd1;
            OQ      <= (count_q == 2'd0) ? hold_q[0] : shift_q[0];
            shift_q <= (count_q == 2'd0) ? {1'b0, hold_q[3:1]} : {1'b0, shift_q[3:1]};
        end

    assign {TQ, OFB, TFB, TBYTEOUT, SHIFTOUT1, SHIFTOUT2} = 6'd0;
endmodule
