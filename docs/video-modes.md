# Video modes

The mode is fixed when the design is built. 1280 x 720 is the default. Define `HDMI_800X600` for all of the
source files to get 800 x 600, for example with `+define+HDMI_800X600` or your tool's equivalent.

| | 720p (default) | 800 x 600 |
| --- | --- | --- |
| CEA video code | 4 | none (sent as 0) |
| Pixel clock | 74.25 MHz | 40 MHz |
| Rate per lane | 742.5 Mb/s | 400 Mb/s |
| Active, horizontal / vertical | 1280 / 720 | 800 / 600 |
| Front porch | 110 / 5 | 40 / 1 |
| Sync | 40 / 5 | 128 / 4 |
| Back porch | 220 / 20 | 88 / 23 |
| Total | 1650 / 750 | 1056 / 628 |
| Sync polarity | positive | positive |
| Frame rate | 60 Hz | 60.32 Hz |
| Framebuffer | 1,843,200 bytes | 960,000 bytes |

With the MMCM module in `src/xilinx7/`, the 720p pixel clock is 74.286 MHz. The frame and audio sample rates
are 0.05% high as a result (60.03 Hz, 48.02 kHz).

For 720p, check your device's data sheet for the clock and I/O limits of your speed grade, and the board's
TMDS wiring.

## Adding a mode

The constants are in `hdmi_pkg.sv`: timing, AVI InfoFrame, audio divider and MMCM settings. Also check:

- The data islands start 16 and 80 clocks after the end of the active line (`hdmi_period.sv`), so horizontal
  blanking has to be at least 134 clocks, plus the control periods around them.
- Syncs are positive in `video_gen.sv`. A mode with negative syncs has to invert them.
- The size of a line in bytes, and of a frame, must suit the 128-byte bursts of `hdmi_video_dma`.
- Counter widths: `x` is 11 bits, `y` 10 bits.
- The MMCM output dividers are derived from `PIXEL_DIV`, which must be a multiple of 5.
- `test-sim/` has its own copy of the mode constants.

480p (720 x 480) is not supported. Its horizontal blanking is 138 clocks, so the data islands would have to be
placed differently, and its syncs are negative.

## Colour range

The core sends full range RGB and says so in the AVI InfoFrame. For a CEA mode such as 720p, a monitor or TV
may assume limited range (16 to 235) and crush dark and bright levels. If so, scale the pixels to limited range
and set the quantisation bits in the InfoFrame to match.
