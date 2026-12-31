module hdmi_audio_dma
    import hdmi_pkg::*;
(
     input  logic        clk_i
    ,input  logic        rst_i
    ,input  logic [31:4] ring_base_i
    ,input  logic [8:0]  ring_size_i
    ,input  logic [8:0]  wr_count_i
    ,output logic [8:0]  rd_count_o
    ,input  logic        enable_i
    ,input  logic        ring_reset_i
    ,output logic        idle_o
    ,output logic        cmd_valid_o
    ,input  logic        cmd_ready_i
    ,output logic [31:0] cmd_addr_o
    ,input  logic        resp_valid_i
    ,input  logic [63:0] resp_data_i
    ,output logic        resp_ready_o
    ,output logic        sample_valid_o
    ,output logic signed [15:0] left_o
    ,output logic signed [15:0] right_o
    ,output logic        underrun_event_o
    ,output logic        underrun_o
);
logic [63:0] mem_q [16];
logic [4:0] write_q;
logic [4:0] read_q;
logic [4:0] reserve_q;
logic [8:0] fetch_q;
logic [8:0] completed_q;
logic [8:0] mask_w;
logic [8:0] offset_w;
logic [27:0] addr_q;
logic command_q;
logic second_q;
logic upper_q;
logic underrun_q;
logic [13:0] phase_q;
logic [13:0] phase_sum_w;
logic [13:0] phase_d;
logic tick_w;
logic available_w;
logic take_w;
logic pop_w;
logic push_w;
logic issue_w;
logic clear_w;
logic [31:0] sample_w;

assign mask_w         = ring_size_i - 9'd1;
assign offset_w       = fetch_q & mask_w;
assign cmd_valid_o    = command_q;
assign cmd_addr_o     = {addr_q, 4'b0};
assign issue_w        = command_q && cmd_ready_i;
assign resp_ready_o   = write_q != reserve_q;
assign push_w         = resp_valid_i && resp_ready_o;
assign idle_o         = !enable_i && !command_q && write_q == reserve_q;
assign clear_w        = ring_reset_i && idle_o;
assign rd_count_o     = completed_q;

// 48 kHz from the pixel clock. Preserve cadence through ring resets.
assign phase_sum_w    = phase_q + 14'(AUDIO_STEP);
assign tick_w         = phase_sum_w >= 14'(AUDIO_MODULO);
assign phase_d        = tick_w ? phase_sum_w - 14'(AUDIO_MODULO) : phase_sum_w;
assign available_w    = write_q != read_q;
assign take_w         = tick_w && enable_i && available_w;
assign pop_w          = take_w && upper_q;
assign sample_w       = upper_q ? mem_q[read_q[3:0]][63:32] : mem_q[read_q[3:0]][31:0];
assign sample_valid_o = tick_w;
assign left_o         = take_w ? sample_w[15:0] : 16'd0;
assign right_o        = take_w ? sample_w[31:16] : 16'd0;
assign underrun_event_o = tick_w && enable_i && !available_w;
assign underrun_o     = underrun_q;

always_ff @ (posedge clk_i)
if (rst_i)
    phase_q <= '0;
else
    phase_q <= phase_d;

// Reserve both response slots at command acceptance. The extended
// pointers distinguish full from empty without a separate level counter.
always_ff @ (posedge clk_i)
if (rst_i || clear_w)
begin
    write_q     <= '0;
    read_q      <= '0;
    reserve_q   <= '0;
    fetch_q     <= '0;
    completed_q <= '0;
    addr_q      <= '0;
    command_q   <= 1'b0;
    second_q    <= 1'b0;
    upper_q     <= 1'b0;
    underrun_q  <= 1'b0;
end
else
begin
    if (issue_w)
    begin
        command_q <= 1'b0;
        reserve_q <= reserve_q + 5'd2;
        fetch_q   <= fetch_q + 9'd1;
    end
    else if (!command_q && enable_i && fetch_q != wr_count_i &&
             (reserve_q - read_q) <= 5'd14)
    begin
        command_q <= 1'b1;
        addr_q    <= ring_base_i + 28'(offset_w);
    end

    if (push_w)
    begin
        mem_q[write_q[3:0]] <= resp_data_i;
        write_q             <= write_q + 5'd1;
        second_q            <= !second_q;
        if (second_q)
            completed_q <= completed_q + 9'd1;
    end

    if (take_w)
        upper_q <= !upper_q;

    if (pop_w)
        read_q <= read_q + 5'd1;

    if (underrun_event_o)
        underrun_q <= 1'b1;
end

assert property (@ (posedge clk_i) disable iff (rst_i)
    (reserve_q - read_q) <= 5'd16);
assert property (@ (posedge clk_i) disable iff (rst_i)
    enable_i |-> ring_size_i inside {[9'd1:9'd256]} &&
    (ring_size_i & mask_w) == 0 && (wr_count_i - completed_q) <= ring_size_i);
assert property (@ (posedge clk_i) disable iff (rst_i)
    cmd_valid_o && !cmd_ready_i |=> cmd_valid_o && $stable(cmd_addr_o));
endmodule
