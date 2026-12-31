module hdmi_period
(
     input  logic              rst_i
    ,input  logic [10:0]       x_i
    ,input  logic [9:0]        y_i
    ,input  logic              blank_i
    ,input  logic              hsync_i
    ,input  logic              vsync_i
    ,output hdmi_pkg::period_t period_o
    ,output logic [4:0]        packet_index_o
    ,output logic              slot_request_o
    ,output logic              hsync_o
    ,output logic              vsync_o
);
import hdmi_pkg::*;
localparam int unsigned SLOT0_PREAMBLE = H_ACTIVE + 16;
localparam int unsigned SLOT1_PREAMBLE = H_ACTIVE + 80;
localparam int unsigned PREAMBLE_SIZE  = 8;
localparam int unsigned GUARD_SIZE     = 2;
localparam int unsigned PACKET_SIZE    = 32;
localparam int unsigned VIDEO_PREAMBLE = H_TOTAL - PREAMBLE_SIZE - GUARD_SIZE;
logic next_line_active_w;

assign next_line_active_w = int'(y_i) < V_ACTIVE - 1 || int'(y_i) == V_TOTAL - 1;
assign hsync_o            = hsync_i;
assign vsync_o            = vsync_i;

//-----------------------------------------------------------------
// Two independent single-packet islands on every line
//-----------------------------------------------------------------
always_comb
begin
    period_o       = PERIOD_CONTROL;
    packet_index_o = '0;
    slot_request_o = 1'b0;

    if (!rst_i)
    begin
        if (!blank_i)
            period_o = PERIOD_VIDEO;

        for (int slot_idx = 0; slot_idx < 2; slot_idx++)
        begin
            if (int'(x_i) >= (slot_idx == 0 ? SLOT0_PREAMBLE : SLOT1_PREAMBLE) &&
                int'(x_i) < (slot_idx == 0 ? SLOT0_PREAMBLE : SLOT1_PREAMBLE) + PREAMBLE_SIZE)
                period_o = PERIOD_ISLAND_PREAMBLE;
            else if (int'(x_i) >= (slot_idx == 0 ? SLOT0_PREAMBLE : SLOT1_PREAMBLE) + PREAMBLE_SIZE &&
                     int'(x_i) < (slot_idx == 0 ? SLOT0_PREAMBLE : SLOT1_PREAMBLE) + PREAMBLE_SIZE + GUARD_SIZE)
                period_o = PERIOD_ISLAND_GUARD;
            else if (int'(x_i) >= (slot_idx == 0 ? SLOT0_PREAMBLE : SLOT1_PREAMBLE) + PREAMBLE_SIZE + GUARD_SIZE &&
                     int'(x_i) < (slot_idx == 0 ? SLOT0_PREAMBLE : SLOT1_PREAMBLE) + PREAMBLE_SIZE + GUARD_SIZE + PACKET_SIZE)
            begin
                period_o       = PERIOD_ISLAND_DATA;
                packet_index_o = 5'(int'(x_i) - (slot_idx == 0 ? SLOT0_PREAMBLE : SLOT1_PREAMBLE) - PREAMBLE_SIZE - GUARD_SIZE);
            end
            else if (int'(x_i) >= (slot_idx == 0 ? SLOT0_PREAMBLE : SLOT1_PREAMBLE) + PREAMBLE_SIZE + GUARD_SIZE + PACKET_SIZE &&
                     int'(x_i) < (slot_idx == 0 ? SLOT0_PREAMBLE : SLOT1_PREAMBLE) + PREAMBLE_SIZE + 2*GUARD_SIZE + PACKET_SIZE)
                period_o = PERIOD_ISLAND_GUARD;
        end

        slot_request_o = int'(x_i) == SLOT0_PREAMBLE || int'(x_i) == SLOT1_PREAMBLE;

        if (next_line_active_w && int'(x_i) >= VIDEO_PREAMBLE)
        begin
            if (int'(x_i) < H_TOTAL - GUARD_SIZE)
                period_o = PERIOD_VIDEO_PREAMBLE;
            else
                period_o = PERIOD_VIDEO_GUARD;
        end
    end

    // No clock is needed by this fixed combinational calendar. Check the fully
    // calculated outputs here instead of retaining an assertion-only clock port.
`ifndef SYNTHESIS
    if (!rst_i)
    begin
        assert (int'(x_i) < H_TOTAL && int'(y_i) < V_TOTAL)
            else $error("HDMI calendar requires fixed-mode coordinates");
        assert (blank_i || period_o == PERIOD_VIDEO)
            else $error("HDMI auxiliary period overlaps active video");
    end
`endif
end

endmodule
