//--------------------------------------------------------------------------------
//  Engineer: Mike Field <hamster@snap.net.nz>
//
//  Description: TMDS Encoder
//      8 bits colour, 2 control bits and one blanking bits in
//        10 bits of TMDS encoded data out
//      Clocked at the pixel clock
//
//--------------------------------------------------------------------------------
//  See: http://hamsterworks.co.nz/mediawiki/index.php/Dvid_test
//       http://hamsterworks.co.nz/mediawiki/index.php/FPGA_Projects
//
//  Copyright (c) 2012 Mike Field <hamster@snap.net.nz>
//
//  Permission is hereby granted, free of charge, to any person obtaining a copy
//  of this software and associated documentation files (the "Software"), to deal
//  in the Software without restriction, including without limitation the rights
//  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
//  copies of the Software, and to permit persons to whom the Software is
//  furnished to do so, subject to the following conditions:
//
//  The above copyright notice and this permission notice shall be included in
//  all copies or substantial portions of the Software.
//
//  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
//  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
//  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
//  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
//  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
//  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
//  THE SOFTWARE.
//--------------------------------------------------------------------------------
module dvi_tmds_encoder
(
     input  logic       clk_i
    ,input  logic       rst_i
    ,input  logic [7:0] data_i
    ,input  logic [1:0] control_i
    ,input  logic       blank_i
    ,output logic [9:0] encoded_o
);

//-----------------------------------------------------------------
// Transition-minimized XOR and XNOR words
//-----------------------------------------------------------------
logic [8:0] xored_w;
logic [8:0] xnored_w;
logic [3:0] ones_w;
logic [8:0] data_word_w;
logic [8:0] data_word_inv_w;
logic [3:0] data_word_disparity_w;

always_comb
begin
    xored_w     = '0;
    xnored_w    = '0;
    xored_w[0]  = data_i[0];
    xnored_w[0] = data_i[0];

    for (int bit_idx = 1; bit_idx < 8; bit_idx++)
    begin
        xored_w[bit_idx]  = data_i[bit_idx] ^ xored_w[bit_idx - 1];
        xnored_w[bit_idx] = ~(data_i[bit_idx] ^ xnored_w[bit_idx - 1]);
    end

    xored_w[8]  = 1'b1;
    xnored_w[8] = 1'b0;
end

assign ones_w = 4'($countones(data_i));

assign data_word_w = (ones_w > 4'd4 || (ones_w == 4'd4 && !data_i[0]))
                   ? xnored_w : xored_w;
assign data_word_inv_w = ~data_word_w;

// Preserve the original four-bit, modulo-16 disparity arithmetic.
assign data_word_disparity_w = 4'b1100 + 4'($countones(data_word_w[7:0]));

//-----------------------------------------------------------------
// TMDS encoding and running disparity next state
//-----------------------------------------------------------------
logic [9:0] encoded_q;
logic [9:0] encoded_d;
logic [3:0] dc_bias_q;
logic [3:0] dc_bias_d;

always_comb
begin
    encoded_d = encoded_q;
    dc_bias_d = dc_bias_q;

    if (blank_i)
    begin
        case (control_i)
        2'b00:   encoded_d = 10'b1101010100;
        2'b01:   encoded_d = 10'b0010101011;
        2'b10:   encoded_d = 10'b0101010100;
        default: encoded_d = 10'b1010101011;
        endcase

        dc_bias_d = '0;
    end
    else if (dc_bias_q == 4'b0000 || data_word_disparity_w == 4'b0000)
    begin
        if (data_word_w[8])
        begin
            encoded_d = {2'b01, data_word_w[7:0]};
            dc_bias_d = dc_bias_q + data_word_disparity_w;
        end
        else
        begin
            encoded_d = {2'b10, data_word_inv_w[7:0]};
            dc_bias_d = dc_bias_q - data_word_disparity_w;
        end
    end
    else if (dc_bias_q[3] == data_word_disparity_w[3])
    begin
        encoded_d = {1'b1, data_word_w[8], data_word_inv_w[7:0]};
        dc_bias_d = dc_bias_q + {3'b000, data_word_w[8]} - data_word_disparity_w;
    end
    else
    begin
        encoded_d = {1'b0, data_word_w};
        dc_bias_d = dc_bias_q - {3'b000, data_word_inv_w[8]} + data_word_disparity_w;
    end
end

always_ff @ (posedge clk_i or posedge rst_i)
if (rst_i)
begin
    encoded_q <= '0;
    dc_bias_q <= '0;
end
else
begin
    encoded_q <= encoded_d;
    dc_bias_q <= dc_bias_d;
end

assign encoded_o = encoded_q;

//-----------------------------------------------------------------
// Control-period encoding checks
//-----------------------------------------------------------------
assert property (@ (posedge clk_i) disable iff (rst_i)
    blank_i |=> dc_bias_q == 4'b0000)
    else $error("TMDS blanking did not clear running disparity");

assert property (@ (posedge clk_i) disable iff (rst_i)
    blank_i && control_i == 2'b00 |=> encoded_o == 10'b1101010100)
    else $error("TMDS control 00 encoding failed");

assert property (@ (posedge clk_i) disable iff (rst_i)
    blank_i && control_i == 2'b01 |=> encoded_o == 10'b0010101011)
    else $error("TMDS control 01 encoding failed");

assert property (@ (posedge clk_i) disable iff (rst_i)
    blank_i && control_i == 2'b10 |=> encoded_o == 10'b0101010100)
    else $error("TMDS control 10 encoding failed");

assert property (@ (posedge clk_i) disable iff (rst_i)
    blank_i && control_i == 2'b11 |=> encoded_o == 10'b1010101011)
    else $error("TMDS control 11 encoding failed");

endmodule
