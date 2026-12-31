//-----------------------------------------------------------------
// RGB565 framebuffer source. Bus and pixel logic share clk_i.
//
// Reads are 128 byte bursts into a 16 KiB block RAM FIFO, and
// space is reserved before each one. Colours and raster leave through two
// registers, so x_o, y_o and the syncs match the pixel.
//
// The framebuffer address is sampled at the start of vertical blank and
// must be 128 byte aligned. If the FIFO runs dry the rest of the frame is
// black, and the next one starts afresh.
//-----------------------------------------------------------------
module hdmi_video_dma
    import hdmi_pkg::*;
#(
    parameter logic [15:0] BUS_ID = 16'd0
)
(
     input  logic        clk_i
    ,input  logic        rst_i
    ,input  logic [31:0] fb_base_i
    ,output logic [7:0]  vga_red_o
    ,output logic [7:0]  vga_green_o
    ,output logic [7:0]  vga_blue_o
    ,output logic        vga_blank_o
    ,output logic        vga_hsync_o
    ,output logic        vga_vsync_o
    ,output logic [10:0] x_o
    ,output logic [9:0]  y_o
    ,output logic        line_start_o
    ,output logic        frame_start_o
    ,input  logic        enable_i
    ,output logic        idle_o
    ,output logic        underflow_event_o
    ,output logic        underflow_o
    ,output logic        frame_done_o
    ,output logic        outport_cvalid_o
    ,input  logic        outport_cready_i
    ,output logic        outport_cwrite_o
    ,output logic [31:0] outport_caddr_o
    ,output logic [2:0]  outport_ctype_o
    ,output logic [15:0] outport_cid_o
    ,output logic [7:0]  outport_clen_o
    ,output logic [2:0]  outport_csize_o
    ,output logic        outport_cfirst_o
    ,output logic        outport_clast_o
    ,output logic [63:0] outport_cdata_o
    ,output logic [7:0]  outport_cstrb_o
    ,input  logic        outport_rvalid_i
    ,input  logic [63:0] outport_rdata_i
    ,output logic        outport_rready_o
);
localparam int BURST_WORDS  = 16;
localparam int FRAME_BURSTS = H_ACTIVE * V_ACTIVE * 2 / (BURST_WORDS * 8);
localparam int FIFO_WORDS   = 2048;

//-----------------------------------------------------------------
// Raster
//-----------------------------------------------------------------
logic        blank_w;
logic        hsync_w;
logic        vsync_w;
logic [10:0] x_w;
logic [9:0]  y_w;

video_gen
u_timing
(
     .clk_i(clk_i)
    ,.rst_i(rst_i)
    ,.blank_o(blank_w)
    ,.hsync_o(hsync_w)
    ,.vsync_o(vsync_w)
    ,.x_o(x_w)
    ,.y_o(y_w)
);

typedef enum logic [1:0] {IDLE, PREFETCH, DISPLAY, DRAIN} state_t;
state_t      state_q;
state_t      state_d;
logic [10:0] wr_ptr_q;
logic [10:0] rd_ptr_q;
logic [11:0] level_q;           // words in the FIFO
logic [11:0] reserved_q;        // words in the FIFO or requested
logic [15:0] bursts_q;
logic [31:0] addr_q;
logic        command_q;
logic        underflow_q;
logic        frame_done_q;

wire command_w  = command_q && outport_cready_i;
wire response_w = outport_rvalid_i && outport_rready_o;
wire show_w     = enable_i && (state_q == DISPLAY) && !blank_w;
wire consume_w  = show_w && (level_q != '0);
wire missing_w  = show_w && (level_q == '0);
wire finish_w   = consume_w && (x_w == 11'(H_ACTIVE - 1)) && (y_w == 10'(V_ACTIVE - 1));
wire pop_w      = (consume_w && (x_w[1:0] == 2'd3)) || (state_q == DRAIN && level_q != '0);

assign idle_o            = !enable_i && (state_q == IDLE);
assign underflow_event_o = missing_w;
assign underflow_o       = underflow_q;
assign frame_done_o      = frame_done_q;

//-----------------------------------------------------------------
// Frame lifecycle: prefill in vertical blank, drain before restarting
//-----------------------------------------------------------------
always_comb
begin
    state_d = state_q;

    case (state_q)
    IDLE:
        if (enable_i && (x_w == '0) && (y_w == 10'(V_ACTIVE)))
            state_d = PREFETCH;
    PREFETCH:
        if (!enable_i)
            state_d = DRAIN;
        else if ((x_w == 11'(H_TOTAL - 1)) && (y_w == 10'(V_TOTAL - 1)) && level_q[11])
            state_d = DISPLAY;
    DISPLAY:
        if (!enable_i || missing_w || finish_w)
            state_d = DRAIN;
    DRAIN:
        if ((reserved_q == '0) && !command_q)
            state_d = IDLE;
    default:
        state_d = IDLE;
    endcase
end

always_ff @ (posedge clk_i)
if (rst_i)
begin
    state_q      <= IDLE;
    underflow_q  <= 1'b0;
    frame_done_q <= 1'b0;
end
else
begin
    state_q      <= state_d;
    underflow_q  <= underflow_q || missing_w;
    frame_done_q <= finish_w;
end

//-----------------------------------------------------------------
// FIFO
//-----------------------------------------------------------------
always_ff @ (posedge clk_i)
if (rst_i)
begin
    reserved_q <= '0;
    level_q    <= '0;
    wr_ptr_q   <= '0;
    rd_ptr_q   <= '0;
end
else
begin
    reserved_q <= reserved_q + (command_w ? 12'(BURST_WORDS) : 12'd0) - 12'(pop_w);
    level_q    <= level_q + 12'(response_w) - 12'(pop_w);
    wr_ptr_q   <= wr_ptr_q + 11'(response_w);
    rd_ptr_q   <= rd_ptr_q + 11'(pop_w);
end

logic [63:0] ram_q [FIFO_WORDS];
logic [63:0] word_q;

always_ff @ (posedge clk_i)
if (response_w)
    ram_q[wr_ptr_q] <= outport_rdata_i;

always_ff @ (posedge clk_i)
    word_q <= ram_q[rd_ptr_q];

//-----------------------------------------------------------------
// Pixels: RAM read, then the pixel within the word
//-----------------------------------------------------------------
logic        show1_q;
logic        blank1_q;
logic        hsync1_q;
logic        vsync1_q;
logic [10:0] x1_q;
logic [9:0]  y1_q;
logic [15:0] pixel2_q;
logic        blank2_q;
logic        hsync2_q;
logic        vsync2_q;
logic [10:0] x2_q;
logic [9:0]  y2_q;

always_ff @ (posedge clk_i)
if (rst_i)
begin
    show1_q  <= 1'b0;
    blank1_q <= 1'b1;
    hsync1_q <= 1'b0;
    vsync1_q <= 1'b0;
    x1_q     <= 11'(H_TOTAL - 1);
    y1_q     <= 10'(V_TOTAL - 1);
    pixel2_q <= '0;
    blank2_q <= 1'b1;
    hsync2_q <= 1'b0;
    vsync2_q <= 1'b0;
    x2_q     <= 11'(H_TOTAL - 1);
    y2_q     <= 10'(V_TOTAL - 1);
end
else
begin
    show1_q  <= consume_w;
    blank1_q <= blank_w;
    hsync1_q <= hsync_w;
    vsync1_q <= vsync_w;
    x1_q     <= x_w;
    y1_q     <= y_w;
    pixel2_q <= show1_q ? word_q[x1_q[1:0]*16 +: 16] : 16'd0;
    blank2_q <= blank1_q;
    hsync2_q <= hsync1_q;
    vsync2_q <= vsync1_q;
    x2_q     <= x1_q;
    y2_q     <= y1_q;
end

assign vga_red_o     = {pixel2_q[15:11], pixel2_q[15:13]};
assign vga_green_o   = {pixel2_q[10:5], pixel2_q[10:9]};
assign vga_blue_o    = {pixel2_q[4:0], pixel2_q[4:2]};
assign vga_blank_o   = blank2_q;
assign vga_hsync_o   = hsync2_q;
assign vga_vsync_o   = vsync2_q;
assign x_o           = x2_q;
assign y_o           = y2_q;
assign line_start_o  = (x2_q == '0);
assign frame_start_o = (x2_q == '0) && (y2_q == '0);

//-----------------------------------------------------------------
// Requests, held until accepted
//-----------------------------------------------------------------
always_ff @ (posedge clk_i)
if (rst_i)
begin
    command_q <= 1'b0;
    addr_q    <= '0;
    bursts_q  <= '0;
end
else
begin
    if (state_q == IDLE && state_d == PREFETCH)
    begin
        addr_q   <= fb_base_i;
        bursts_q <= '0;
    end

    if (command_w)
    begin
        command_q <= 1'b0;
        addr_q    <= addr_q + 32'(BURST_WORDS * 8);
        bursts_q  <= bursts_q + 16'd1;
    end
    else if (!command_q && (state_q == PREFETCH || state_q == DISPLAY) && (state_d != DRAIN) &&
             (reserved_q <= 12'(FIFO_WORDS - BURST_WORDS)) && (bursts_q < 16'(FRAME_BURSTS)))
        command_q <= 1'b1;
end

assign outport_cvalid_o = command_q;
assign outport_cwrite_o = 1'b0;
assign outport_caddr_o  = addr_q;
assign outport_ctype_o  = 3'b001;
assign outport_cid_o    = BUS_ID;
assign outport_clen_o   = 8'(BURST_WORDS - 1);
assign outport_csize_o  = 3'd3;
assign outport_cfirst_o = 1'b1;
assign outport_clast_o  = 1'b1;
assign outport_cdata_o  = 64'd0;
assign outport_cstrb_o  = 8'd0;
assign outport_rready_o = 1'b1;     // the space is reserved

assert property (@ (posedge clk_i) disable iff (rst_i)
    level_q <= reserved_q && reserved_q <= 12'(FIFO_WORDS));
assert property (@ (posedge clk_i) disable iff (rst_i)
    outport_cvalid_o && !outport_cready_i |=> outport_cvalid_o && $stable(outport_caddr_o));
assert property (@ (posedge clk_i) disable iff (rst_i)
    state_q == IDLE && state_d == PREFETCH |-> fb_base_i[6:0] == '0);
endmodule
