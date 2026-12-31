// Fixed-mode packets: HDMI 1.3 sections 5.3.2/3/5 and 8.2.1/2.
module hdmi_aux_packet
(
     input  hdmi_pkg::packet_kind_t kind_i
    ,output hdmi_pkg::packet_t      packet_o
);
import hdmi_pkg::*;
localparam int unsigned CTS = PIXEL_HZ / 1000;
localparam logic [7:0] AVI_CHECKSUM = 8'd0 - (8'h99 + AVI_ASPECT + AVI_VIC);
logic [7:0] checksum_w;

always_comb
begin
    packet_o   = '0;
    checksum_w = '0;

    case (kind_i)
    PACKET_ACR:
    begin
        packet_o.header[0] = 8'h01;

        for (int sub_idx = 0; sub_idx < 4; sub_idx++)
        begin
            // CTS = pixel clock in kHz, N = 6144 (0x01800), big-endian fields.
            packet_o.body[sub_idx][1] = 8'(CTS >> 16);
            packet_o.body[sub_idx][2] = 8'(CTS >> 8);
            packet_o.body[sub_idx][3] = 8'(CTS);
            packet_o.body[sub_idx][5] = 8'h18;
        end
    end
    PACKET_AVI:
    begin
        packet_o.header[0] = 8'h82;
        packet_o.header[1] = 8'h02;
        packet_o.header[2] = 8'h0d;
        packet_o.body[0][2] = AVI_ASPECT; // No active-format flag.
        packet_o.body[0][3] = 8'h08;      // RGB full range.
        packet_o.body[0][4] = AVI_VIC;    // No repetition.
    end
    PACKET_AUDIO_INFO:
    begin
        packet_o.header[0] = 8'h84;
        packet_o.header[1] = 8'h01;
        packet_o.header[2] = 8'h0a;
        packet_o.body[0][1] = 8'h01; // Two channels, CT/SS/SF refer to stream.
    end
    default:
        packet_o = '0; // Null; PACKET_AUDIO is built by a separate module.
    endcase

    // The contents are fixed, so the checksums are too. Adding them up here
    // is a 31 term sum that synthesis does not reduce.
    if (kind_i == PACKET_AVI)
        packet_o.body[0][0] = AVI_CHECKSUM;
    else if (kind_i == PACKET_AUDIO_INFO)
        packet_o.body[0][0] = 8'h70;

`ifndef SYNTHESIS
    for (int byte_idx = 0; byte_idx < 3; byte_idx++)
        checksum_w = checksum_w + packet_o.header[byte_idx];

    for (int sub_idx = 0; sub_idx < 4; sub_idx++)
        for (int byte_idx = 0; byte_idx < 7; byte_idx++)
            checksum_w = checksum_w + packet_o.body[sub_idx][byte_idx];

    if (kind_i == PACKET_AVI || kind_i == PACKET_AUDIO_INFO)
        assert (checksum_w == 8'd0) else $error("Infoframe checksum");
`endif
end
endmodule
