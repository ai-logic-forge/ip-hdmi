// HDMI 1.3 Figures 5-3/5-4. Fixed one-packet islands only.
module hdmi_island_mapper
(
     input  hdmi_pkg::protected_packet_t packet_i
    ,input  logic [4:0]                  packet_index_i
    ,input  logic                        hsync_i
    ,input  logic                        vsync_i
    ,output logic [3:0]                  lane0_o
    ,output logic [3:0]                  lane1_o
    ,output logic [3:0]                  lane2_o
);
logic [5:0] even_bit_w;
logic [5:0] odd_bit_w;
assign even_bit_w = {packet_index_i, 1'b0};
assign odd_bit_w  = {packet_index_i, 1'b1};

always_comb
begin
    lane0_o = {packet_index_i != 0,
               packet_i.header[packet_index_i[4:3]][packet_index_i[2:0]],
               vsync_i, hsync_i};
    lane1_o = '0;
    lane2_o = '0;

    for (int sub_idx = 0; sub_idx < 4; sub_idx++)
    begin
        lane1_o[sub_idx] = packet_i.body[sub_idx][even_bit_w[5:3]][even_bit_w[2:0]];
        lane2_o[sub_idx] = packet_i.body[sub_idx][odd_bit_w[5:3]][odd_bit_w[2:0]];
    end
end
endmodule
