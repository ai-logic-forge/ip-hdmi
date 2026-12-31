# Integration

The top level is `hdmi_top_axi`. Compile the files in the order of `src/filelist.f`.

## Video mode

720p is built by default. Define `HDMI_800X600` for all of the source files to build 800 x 600. See
[video-modes.md](video-modes.md).

## Clocks and reset

| Signal | 720p | 800 x 600 | |
| --- | --- | --- | --- |
| `clk_i` | 74.25 MHz | 40 MHz | Pixel clock. The registers, AXI port and interrupt are on this clock |
| `clk_x2p5_i` | 185.6 MHz | 100 MHz | Serialiser gearbox |
| `clk_x5_i` | 371.25 MHz | 200 MHz | Serialiser bit clock |

The three clocks must come from one PLL, with fixed phase.

| Reset | |
| --- | --- |
| `rst_i` | Reset for `clk_i`, active high, released synchronously |
| `rst_x2p5_i` | Reset for `clk_x2p5_i`, active high, released synchronously and no later than `rst_i` |

Two modules in `src/` can provide these:

- `xilinx7/hdmi_xilinx7_clock.sv` (not in `filelist.f`): an MMCM set up for the mode from a 100 MHz
  reference. At 720p its pixel clock is 74.286 MHz, 0.05% above nominal. For another reference, set
  `REFERENCE_HZ`, `MULTIPLY` and `DIVIDE`. Set `INPUT_BUFFER=0` if the reference is already buffered.
- `hdmi_link_reset.sv`: makes both resets from an external reset, PLL lock and hot plug detect. It holds
  the pixel domain in reset for 1024 clocks after the last of these (`HOLD_CYCLES`).

Reset does not wait for reads that are in flight. Only assert it when the AXI port has none outstanding,
or reset the connected interconnect port with it. To stop the DMA first, write 0 to `CONTROL` and wait for
`STATUS` to read 3. A loss of PLL lock or hot plug resets the core, registers included.

## TMDS outputs

`tmds_data_o[2:0]` (blue, green, red) and `tmds_clock_o` are single ended. Connect each to a differential
output buffer (`OBUFDS` with `TMDS_33` on 7-series).

The core sends a fixed 800 x 600 mode. It does not read the monitor's EDID and has no DDC or CEC.

## APB

A 32-bit target with 8-bit byte addresses and no wait states. There is no `PSTRB`: use full-word writes.
See [registers.md](registers.md). `irq_o` is level sensitive and active high.

## AXI4

A master with 32-bit addresses and 64-bit data. It only reads: the write channels stay idle.

- Incrementing bursts. Video reads 16 beats (128 bytes, aligned to 128), audio 2 beats (16 bytes, aligned
  to 16).
- ID 0 is video, ID 1 is audio. `AXI_ID_W` sets the ID width (default 4).
- Up to 128 video and 8 audio bursts can be outstanding. Space for the data is reserved, so video data is
  always accepted.
- `ARCACHE` is `0011` (normal, non-cacheable, bufferable) and `ARPROT` is `000`.
- `RRESP` is not checked. Make sure that the framebuffer and audio ring addresses are valid.
- The handshake signals are combinational through the wrapper. Add register slices if the interconnect
  needs registered paths.

| Video bandwidth | 720p | 800 x 600 |
| --- | --- | --- |
| Average | 111 MB/s | 58 MB/s |
| During active lines | 149 MB/s | 80 MB/s |
| Latency covered by the 16 KB FIFO | about 110 us | about 200 us |

The framebuffer and audio samples must be visible in memory to this master: if a CPU writes them through a
data cache, use an uncached mapping or flush the cache.

## Other system clocks

A system that does not run at the pixel clock needs clock domain crossings on the APB and AXI ports, such as your
FPGA vendor's asynchronous AXI and APB bridges, and a synchroniser for `irq_o`. These are not included.

## Example

A 7-series board wrapper with a 100 MHz reference. The buses stay on the pixel clock, which is an output
here together with its reset; connect the clock crossings to them.

```systemverilog
module hdmi_board
(
     input             clkref_i        // 100 MHz, from a pin
    ,input             rst_i

    // Pixel clock and reset for the bus logic
    ,output            clk_pix_o
    ,output            rst_pix_o

    // Registers (clk_pix_o)
    ,input  [7:0]      apb_paddr_i
    ,input             apb_psel_i
    ,input             apb_penable_i
    ,input             apb_pwrite_i
    ,input  [31:0]     apb_pwdata_i
    ,output            apb_pready_o
    ,output [31:0]     apb_prdata_o
    ,output            apb_pslverr_o
    ,output            irq_o

    // AXI4 master (clk_pix_o): reads
    ,output            axi_arvalid_o
    ,input             axi_arready_i
    ,output [3:0]      axi_arid_o
    ,output [31:0]     axi_araddr_o
    ,output [7:0]      axi_arlen_o
    ,output [2:0]      axi_arsize_o
    ,output [1:0]      axi_arburst_o
    ,input             axi_rvalid_i
    ,output            axi_rready_o
    ,input  [3:0]      axi_rid_i
    ,input  [63:0]     axi_rdata_i
    ,input  [1:0]      axi_rresp_i
    ,input             axi_rlast_i

    // TMDS pairs: blue, green, red, clock
    ,output [3:0]      tmds_p_o
    ,output [3:0]      tmds_n_o
);

//-----------------------------------------------------------------
// Clocks and resets
//-----------------------------------------------------------------
wire clk_x5_w;
wire clk_x2p5_w;
wire locked_w;
wire rst_x2p5_w;

hdmi_xilinx7_clock
u_clock
(
     .ref_clk_i(clkref_i)
    ,.rst_i(1'b0)
    ,.clk_o(clk_pix_o)
    ,.clk_x5_o(clk_x5_w)
    ,.clk_x2p5_o(clk_x2p5_w)
    ,.locked_o(locked_w)
);

// Tie hpd_i high if the board has no hot plug detect
hdmi_link_reset
u_reset
(
     .clk_i(clk_pix_o)
    ,.clk_x2p5_i(clk_x2p5_w)
    ,.rst_i(rst_i)
    ,.pll_locked_i(locked_w)
    ,.hpd_i(1'b1)
    ,.rst_o(rst_pix_o)
    ,.rst_x2p5_o(rst_x2p5_w)
);

//-----------------------------------------------------------------
// Controller
//-----------------------------------------------------------------
wire [3:0] tmds_w;

/* verilator lint_off PINCONNECTEMPTY */
hdmi_top_axi
#(
    .AXI_ID_W(4)
)
u_hdmi
(
     .clk_i(clk_pix_o)
    ,.clk_x5_i(clk_x5_w)
    ,.clk_x2p5_i(clk_x2p5_w)
    ,.rst_i(rst_pix_o)
    ,.rst_x2p5_i(rst_x2p5_w)
    ,.tmds_data_o(tmds_w[2:0])
    ,.tmds_clock_o(tmds_w[3])
    ,.apb_paddr_i(apb_paddr_i)
    ,.apb_psel_i(apb_psel_i)
    ,.apb_penable_i(apb_penable_i)
    ,.apb_pwrite_i(apb_pwrite_i)
    ,.apb_pwdata_i(apb_pwdata_i)
    ,.apb_pready_o(apb_pready_o)
    ,.apb_prdata_o(apb_prdata_o)
    ,.apb_pslverr_o(apb_pslverr_o)
    ,.irq_o(irq_o)

    // Writes are never issued
    ,.outport_awvalid_o()
    ,.outport_awready_i(1'b0)
    ,.outport_awid_o()
    ,.outport_awaddr_o()
    ,.outport_awlen_o()
    ,.outport_awsize_o()
    ,.outport_awburst_o()
    ,.outport_awlock_o()
    ,.outport_awcache_o()
    ,.outport_awprot_o()
    ,.outport_awqos_o()
    ,.outport_wvalid_o()
    ,.outport_wready_i(1'b0)
    ,.outport_wdata_o()
    ,.outport_wstrb_o()
    ,.outport_wlast_o()
    ,.outport_bvalid_i(1'b0)
    ,.outport_bready_o()
    ,.outport_bid_i(4'd0)
    ,.outport_bresp_i(2'd0)

    ,.outport_arvalid_o(axi_arvalid_o)
    ,.outport_arready_i(axi_arready_i)
    ,.outport_arid_o(axi_arid_o)
    ,.outport_araddr_o(axi_araddr_o)
    ,.outport_arlen_o(axi_arlen_o)
    ,.outport_arsize_o(axi_arsize_o)
    ,.outport_arburst_o(axi_arburst_o)
    ,.outport_arlock_o()
    ,.outport_arcache_o()
    ,.outport_arprot_o()
    ,.outport_arqos_o()
    ,.outport_rvalid_i(axi_rvalid_i)
    ,.outport_rready_o(axi_rready_o)
    ,.outport_rid_i(axi_rid_i)
    ,.outport_rdata_i(axi_rdata_i)
    ,.outport_rresp_i(axi_rresp_i)
    ,.outport_rlast_i(axi_rlast_i)
);
/* verilator lint_on PINCONNECTEMPTY */

//-----------------------------------------------------------------
// Differential outputs
//-----------------------------------------------------------------
for (genvar i = 0; i < 4; i++)
begin : g_tmds
    OBUFDS
    #(
         .IOSTANDARD("TMDS_33")
        ,.SLEW("FAST")
    )
    u_pins
    (
         .I(tmds_w[i])
        ,.O(tmds_p_o[i])
        ,.OB(tmds_n_o[i])
    );
end

endmodule
```

## Constraints

Constrain the reference clock and let the tool derive the MMCM's outputs. Give the TMDS pins the `TMDS_33`
I/O standard, with pin locations from your board:

```tcl
create_clock -period 10.000 [get_ports clkref_i]
set_property IOSTANDARD TMDS_33 [get_ports {tmds_p_o[*] tmds_n_o[*]}]
```

`clk_i`, `clk_x2p5_i` and `clk_x5_i` are related clocks. The paths from `clk_i` to `clk_x2p5_i` must be timed,
not declared false or asynchronous. See [serializer.md](serializer.md).
