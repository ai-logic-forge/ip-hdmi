//-----------------------------------------------------------------
// HDMI packet ECC, HDMI 1.3 section 5.2.3.5: G(x) = x^8 + x^7 + x^6 + 1.
//
// One byte per clock, for the timing of the pixel clock. start_i comes
// one clock before packet_i changes. The result is ready 8 clocks after
// start_i; it is first used 10 clocks after it.
//-----------------------------------------------------------------
module hdmi_packet_ecc
    import hdmi_pkg::*;
(
     input  logic              clk_i
    ,input  logic              rst_i
    ,input  logic              start_i
    ,input  packet_t           packet_i
    ,output protected_packet_t protected_packet_o
);

function automatic logic [7:0] step(input logic [7:0] crc, input logic [7:0] data);
    step = crc;

    for (int i = 0; i < 8; i++)
        step = (step >> 1) ^ ((step[0] ^ data[i]) ? 8'h83 : 8'h00);
endfunction

logic [2:0]      index_q;       // 7: finished
logic [7:0]      header_q;
logic [3:0][7:0] body_q;

always_ff @ (posedge clk_i)
if (rst_i)
    index_q <= 3'd7;
else if (start_i)
    index_q <= '0;
else if (index_q != 3'd7)
    index_q <= index_q + 3'd1;

always_ff @ (posedge clk_i)
if (start_i)
begin
    header_q <= '0;
    body_q   <= '0;
end
else if (index_q != 3'd7)
begin
    if (index_q < 3'd3)
        header_q <= step(header_q, packet_i.header[index_q[1:0]]);

    for (int s = 0; s < 4; s++)
        body_q[s] <= step(body_q[s], packet_i.body[s][index_q]);
end

always_comb
begin
    protected_packet_o = '0;

    for (int b = 0; b < 3; b++)
        protected_packet_o.header[b] = packet_i.header[b];

    protected_packet_o.header[3] = header_q;

    for (int s = 0; s < 4; s++)
    begin
        for (int b = 0; b < 7; b++)
            protected_packet_o.body[s][b] = packet_i.body[s][b];

        protected_packet_o.body[s][7] = body_q[s];
    end
end

endmodule
