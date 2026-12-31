module hdmi_packet_scheduler
(
     input  logic                    clk_i
    ,input  logic                    rst_i
    ,input  logic                    frame_start_i
    ,input  logic                    slot_request_i
    ,input  logic                    packet_valid_i
    ,input  hdmi_pkg::packet_t       packet_i
    ,output logic                    packet_ready_o
    ,output hdmi_pkg::packet_t       selected_packet_o
    ,output logic                    selected_valid_o
    ,output logic                    deadline_event_o
    ,output logic                    deadline_error_o
);
import hdmi_pkg::*;
localparam int unsigned ACR_CYCLES = PIXEL_HZ / 1000;
logic [16:0] acr_timer_q;
logic [16:0] acr_timer_d;
logic [2:0] pending_q;
logic [2:0] pending_d;
logic frame_seen_q;
logic frame_seen_d;
logic deadline_error_q;
logic deadline_error_d;
logic selected_valid_q;
packet_t selected_packet_q;
packet_t aux_packet_w;
packet_kind_t kind_w;
logic acr_due_w;

assign acr_due_w         = acr_timer_q == 17'(ACR_CYCLES - 1);
assign packet_ready_o    = !rst_i && slot_request_i && kind_w == PACKET_AUDIO;
assign selected_packet_o = selected_packet_q;
assign selected_valid_o  = selected_valid_q;
assign deadline_event_o  = (acr_due_w && pending_q[0]) ||
                          (frame_start_i && frame_seen_q && (pending_q[1] || pending_q[2]));
assign deadline_error_o  = deadline_error_q;

hdmi_aux_packet u_aux (.kind_i(kind_w), .packet_o(aux_packet_w));

//-----------------------------------------------------------------
// Exact nominal ACR rate; pending flags absorb bounded calendar jitter
//-----------------------------------------------------------------
always_comb
begin
    acr_timer_d      = acr_due_w ? 17'd0 : acr_timer_q + 17'd1;
    pending_d        = pending_q;
    frame_seen_d     = frame_seen_q;
    deadline_error_d = deadline_error_q || deadline_event_o;
    kind_w           = PACKET_NULL;

    if (acr_due_w)
    begin
        pending_d[0] = 1'b1;
    end

    if (frame_start_i)
    begin
        pending_d[2:1] = 2'b11;
        frame_seen_d   = 1'b1;
    end

    // Audio has priority to satisfy HDMI 1.3 section 7.8 delivery timing.
    if (packet_valid_i)
        kind_w = PACKET_AUDIO;
    else if (pending_d[0])
        kind_w = PACKET_ACR;
    else if (pending_d[1])
        kind_w = PACKET_AVI;
    else if (pending_d[2])
        kind_w = PACKET_AUDIO_INFO;

    if (slot_request_i)
    begin
        case (kind_w)
        PACKET_ACR:        pending_d[0] = 1'b0;
        PACKET_AVI:        pending_d[1] = 1'b0;
        PACKET_AUDIO_INFO: pending_d[2] = 1'b0;
        default: ;
        endcase
    end
end

always_ff @ (posedge clk_i)
if (rst_i)
begin
    acr_timer_q       <= '0;
    pending_q         <= 3'b111;
    frame_seen_q      <= 1'b0;
    deadline_error_q  <= 1'b0;
    selected_valid_q  <= 1'b0;
    selected_packet_q <= '0;
end
else
begin
    acr_timer_q      <= acr_timer_d;
    pending_q        <= pending_d;
    frame_seen_q     <= frame_seen_d;
    deadline_error_q <= deadline_error_d;

    if (slot_request_i)
    begin
        selected_packet_q <= kind_w == PACKET_AUDIO ? packet_i : aux_packet_w;
        selected_valid_q  <= 1'b1;
    end
end

assert property (@ (posedge clk_i) disable iff (rst_i)
    !slot_request_i |=> $stable(selected_packet_o))
    else $error("HDMI packet snapshot changed outside a slot");

assert property (@ (posedge clk_i) disable iff (rst_i)
    acr_timer_q < 17'(ACR_CYCLES))
    else $error("HDMI scheduler mode or timer invalid");

endmodule
