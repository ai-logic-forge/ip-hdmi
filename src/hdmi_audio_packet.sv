// HDMI 1.3 Tables 5-12/13, layout zero, one stereo pair per packet.
module hdmi_audio_packet
(
     input  logic                   clk_i
    ,input  logic                   rst_i
    ,input  logic                   sample_valid_i
    ,input  logic signed [15:0]    left_i
    ,input  logic signed [15:0]    right_i
    ,input  logic                   packet_ready_i
    ,output logic                   sample_pop_o
    ,output logic                   packet_valid_o
    ,output hdmi_pkg::packet_t      packet_o
);
import hdmi_pkg::*;
logic [7:0] frame_q;
logic [7:0] frame_d;
logic       valid_q;
logic       valid_d;
packet_t    packet_q;
packet_t    packet_d;
logic       left_status_w;
logic       right_status_w;

// Consumer PCM, not copyrighted, no emphasis, general category, source zero,
// left/right channels 1/2, 48 kHz (1000 ppm), 16 bits (20-bit maximum field).
// Bytes 0..4: 04/00/10 or 20/02/02; all later status bits are zero.
function automatic logic status_bit(input logic [7:0] position, input logic right_channel);
    logic [7:0] status_byte;
    case (position[7:3])
    5'd0: status_byte = 8'h04;
    5'd2: status_byte = right_channel ? 8'h20 : 8'h10;
    5'd3: status_byte = 8'h02;
    5'd4: status_byte = 8'h02;
    default: status_byte = '0;
    endcase

    return status_byte[position[2:0]];
endfunction

assign left_status_w  = status_bit(frame_q, 1'b0);
assign right_status_w = status_bit(frame_q, 1'b1);
assign sample_pop_o   = !rst_i && sample_valid_i && (!valid_q || packet_ready_i);
assign packet_valid_o = valid_q;
assign packet_o       = packet_q;

//-----------------------------------------------------------------
// One-entry elastic packet buffer; frame advances on sample acceptance
//-----------------------------------------------------------------
always_comb
begin
    packet_d = packet_q;
    valid_d  = valid_q;
    frame_d  = frame_q;

    if (packet_ready_i)
        valid_d = 1'b0;

    if (sample_pop_o)
    begin
        packet_d           = '0;
        valid_d            = 1'b1;
        packet_d.header[0] = 8'h02;
        packet_d.header[1] = 8'h01;
        packet_d.header[2] = frame_q == 0 ? 8'h10 : 8'h00;
        // 16-bit PCM occupies bits 23:8 of the 24-bit sample field.
        packet_d.body[0][1] = left_i[7:0];
        packet_d.body[0][2] = left_i[15:8];
        packet_d.body[0][4] = right_i[7:0];
        packet_d.body[0][5] = right_i[15:8];
        // Each nibble is {P,C,U,V}; even parity covers sample and C/U/V.
        packet_d.body[0][6] = {(^right_i ^ right_status_w), right_status_w, 2'b00,
                              (^left_i ^ left_status_w), left_status_w, 2'b00};
        frame_d = frame_q == 8'd191 ? 8'd0 : frame_q + 8'd1;
    end
end

always_ff @ (posedge clk_i)
if (rst_i)
begin
    frame_q  <= '0;
    valid_q  <= 1'b0;
    packet_q <= '0;
end
else
begin
    frame_q  <= frame_d;
    valid_q  <= valid_d;
    packet_q <= packet_d;
end

assert property (@ (posedge clk_i) disable iff (rst_i)
    packet_valid_o && !packet_ready_i |=> packet_valid_o && $stable(packet_o))
    else $error("Audio packet changed while stalled");

assert property (@ (posedge clk_i) disable iff (rst_i)
    frame_q < 192)
    else $error("Audio channel-status position out of range");

endmodule
