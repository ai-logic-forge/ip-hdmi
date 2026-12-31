// Video mode, clock and packet definitions
package hdmi_pkg;

//-----------------------------------------------------------------
// Video mode: 1280x720 at 60 Hz (CEA-861 VIC 4) by default, or
// 800x600 at 60 Hz when HDMI_800X600 is defined. Syncs are positive.
// PIXEL_DIV is the MMCM output divider from a VCO near PIXEL_HZ * PIXEL_DIV.
//-----------------------------------------------------------------
`ifdef HDMI_800X600
localparam int unsigned PIXEL_HZ     = 40_000_000;
localparam int unsigned H_ACTIVE     = 800;
localparam int unsigned H_SYNC_START = 840;
localparam int unsigned H_SYNC_END   = 968;
localparam int unsigned H_TOTAL      = 1056;
localparam int unsigned V_ACTIVE     = 600;
localparam int unsigned V_SYNC_START = 601;
localparam int unsigned V_SYNC_END   = 605;
localparam int unsigned V_TOTAL      = 628;

// AVI InfoFrame: picture aspect 4:3, no video code
localparam logic [7:0] AVI_ASPECT = 8'h10;
localparam logic [7:0] AVI_VIC    = 8'h00;

// 48 kHz = PIXEL_HZ * AUDIO_STEP / AUDIO_MODULO
localparam int unsigned AUDIO_STEP   = 3;
localparam int unsigned AUDIO_MODULO = 2500;

// MMCM settings for a 100 MHz reference: VCO 1000 MHz
localparam int unsigned MMCM_DIVIDE   = 1;
localparam int unsigned MMCM_MULTIPLY = 10;
localparam int unsigned PIXEL_DIV     = 25;
`else
localparam int unsigned PIXEL_HZ     = 74_250_000;
localparam int unsigned H_ACTIVE     = 1280;
localparam int unsigned H_SYNC_START = 1390;
localparam int unsigned H_SYNC_END   = 1430;
localparam int unsigned H_TOTAL      = 1650;
localparam int unsigned V_ACTIVE     = 720;
localparam int unsigned V_SYNC_START = 725;
localparam int unsigned V_SYNC_END   = 730;
localparam int unsigned V_TOTAL      = 750;

// AVI InfoFrame: picture aspect 16:9, video code 4
localparam logic [7:0] AVI_ASPECT = 8'h20;
localparam logic [7:0] AVI_VIC    = 8'h04;

localparam int unsigned AUDIO_STEP   = 8;
localparam int unsigned AUDIO_MODULO = 12375;

// MMCM settings for a 100 MHz reference: VCO 742.86 MHz, so the pixel
// clock is 74.286 MHz, 0.05% above nominal
localparam int unsigned MMCM_DIVIDE   = 7;
localparam int unsigned MMCM_MULTIPLY = 52;
localparam int unsigned PIXEL_DIV     = 10;
`endif

typedef enum logic [2:0]
{
    PERIOD_CONTROL,
    PERIOD_VIDEO_PREAMBLE,
    PERIOD_VIDEO_GUARD,
    PERIOD_VIDEO,
    PERIOD_ISLAND_PREAMBLE,
    PERIOD_ISLAND_GUARD,
    PERIOD_ISLAND_DATA
} period_t;

typedef enum logic [2:0]
{
    PACKET_NULL,
    PACKET_ACR,
    PACKET_AVI,
    PACKET_AUDIO_INFO,
    PACKET_AUDIO
} packet_kind_t;

// Byte zero is always explicitly indexed first, regardless of packed order.
// Never serialize the aggregate struct as an unqualified bit vector.
typedef struct packed
{
    logic [2:0][7:0]      header;
    logic [3:0][6:0][7:0] body;
} packet_t;

typedef struct packed
{
    logic [3:0][7:0]      header;
    logic [3:0][7:0][7:0] body;
} protected_packet_t;

endpackage
