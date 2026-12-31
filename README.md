# HDMI transmitter with framebuffer and audio DMA

An HDMI output with stereo audio, in SystemVerilog, with an AXI4 master that reads the picture and sound from
memory.

- 1280 x 720 at 60 Hz (720p) by default, or 800 x 600 at 60 Hz as a build option
- RGB565 framebuffer in memory
- 16-bit stereo PCM at 48 kHz from a ring buffer in memory, with volume, byte swap and channel swap
- HDMI data islands: audio sample, clock regeneration, AVI and audio InfoFrame packets
- APB registers with interrupts for frame done, underruns and errors

| Mode | Pixel / gearbox / bit clock | Select with |
| --- | --- | --- |
| 1280 x 720, 60 Hz | 74.25 / 185.6 / 371.25 MHz | Default |
| 800 x 600, 60 Hz | 40 / 100 / 200 MHz | Define `HDMI_800X600` |

The mode is fixed when the design is built. See [docs/video-modes.md](docs/video-modes.md).

Not supported: other video modes, EDID (DDC), CEC, hot plug handling in software, HDCP.

The top level is `hdmi_top_axi`.

## Resources

Artix-7 (xc7a100t-1), for `hdmi_top_axi`:

| Mode | LUTs | of these memory | Registers | CARRY4 | RAMB36 | DSP |
| --- | --- | --- | --- | --- | --- | --- |
| 720p | 1446 | 68 | 801 | 85 | 4 | 0 |
| 800 x 600 | 1452 | 68 | 800 | 85 | 4 | 0 |

The block RAM is the 16 KB video FIFO. The clock generator and the differential output buffers are not
included.

## Ports

| Ports | |
| --- | --- |
| `clk_i`, `rst_i` | Pixel clock and reset |
| `clk_x2p5_i`, `rst_x2p5_i` | 2.5 x pixel clock for the serialiser gearbox, and its reset |
| `clk_x5_i` | 5 x pixel clock, the serialiser bit clock |
| `tmds_data_o`, `tmds_clock_o` | TMDS, single ended: connect to differential output buffers |
| `apb_*` | APB target for the registers, on `clk_i` |
| `irq_o` | Interrupt, level, active high |
| `outport_*` | AXI4 master, 32-bit address, 64-bit data, reads only, on `clk_i` |

The output stage uses Xilinx `OSERDESE2` primitives.

## Documentation

- [docs/integration.md](docs/integration.md): clocks, reset, buses, constraints and an example board wrapper
- [docs/registers.md](docs/registers.md): register reference, framebuffer and audio formats
- [docs/architecture.md](docs/architecture.md): how it works
- [docs/protocol.md](docs/protocol.md): HDMI protocol implementation
- [docs/serializer.md](docs/serializer.md): output stage and its timing
- [docs/video-modes.md](docs/video-modes.md): the two modes, and adding others

## Verification status

The design has been tested on Artix-7 FPGAs.

Those systems used the core's native memory bus. The `hdmi_top_axi` wrapper, its AXI4 port and this
repository's build-time mode selection have been tested in simulation only. No drivers are included.

The test in `test-sim/` is a basic sanity test of `hdmi_top_axi`: it sets up the registers, serves a
framebuffer and audio ring from an AXI4 memory with random delays, and decodes whole frames and the audio
samples from the TMDS outputs. It also checks the frame length, the video code and the audio clock
regeneration values. It does not check packet parity, sync pulse positions or electrical behaviour. It needs
Verilator (tested with 5.020) and a C++17 compiler:

```sh
make -C test-sim                 # build and run, 720p
make -C test-sim MODE=800x600
make -C test-sim SEED=3
make -C test-sim lint            # both modes
```

## Repository contents

| Path | |
| --- | --- |
| `src/` | RTL. `filelist.f` gives the compile order |
| `test-sim/` | Sanity test, with a simulation model of `OSERDESE2` |
| `docs/` | Documentation |

## Development

This project was developed with extensive assistance from
generative AI tools, including Anthropic Claude and OpenAI Codex.

The project includes AI-generated RTL, documentation and supporting software.

## Verification

Users should independently verify functional correctness,
protocol compliance, synthesis results and timing closure
before deployment.

This IP is provided without warranty and has not been certified
for safety-critical applications.

## Licence

Unless otherwise specified, source files are licensed
under the [Apache-2.0](LICENSE).

`src/dvi_tmds_encoder.sv` is derived from the TMDS encoder by Mike Field and is under the MIT licence given in
its header.

Third-party components retain their respective licences.
