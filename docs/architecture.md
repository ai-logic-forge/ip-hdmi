# Architecture

## Modules

| Module | Function |
| --- | --- |
| `hdmi_top_axi` | `hdmi_top` with an AXI4 master (`sbm_axi4`) |
| `hdmi_top` | Registers, interrupt and `hdmi_fb_top` |
| `hdmi_fb_top` | Data path from the two DMAs to the serializer, and arbitration of their reads |
| `hdmi_video_dma` | Framebuffer fetch |
| `video_gen` | Raster timing |
| `hdmi_pkg` | Video mode constants and packet types |
| `hdmi_audio_dma` | PCM ring fetch and the 48 kHz sample rate |
| `hdmi_audio_fifo`, `hdmi_audio_packet` | Sample buffer and audio sample packets |
| `hdmi_packet_scheduler`, `hdmi_aux_packet` | Choice of packet for each data island: audio, clock regeneration, InfoFrames |
| `hdmi_packet_ecc`, `hdmi_island_mapper`, `hdmi_terc4` | Packet parity and data island coding |
| `hdmi_period`, `hdmi_symbols` | Control, preamble, guard, island and video periods |
| `dvi_tmds_encoder` | TMDS video coding |
| `hdmi_serializer` | 10:1 output through `OSERDESE2` |

Protocol details are in [protocol.md](protocol.md), the output stage in [serializer.md](serializer.md).

## Video timing

1280 x 720 at 60 Hz by default, or 800 x 600. See [video-modes.md](video-modes.md).

## Framebuffer

The framebuffer is contiguous RGB565, 128-byte aligned, with the first pixel in bits [15:0] of the first word.
The components are widened to eight bits by repeating their upper bits.

The response FIFO is 16 KB of block RAM (2048 64-bit words). Space is reserved when a burst is issued. The
FIFO is filled during vertical blank before the frame is shown.

The raster never stalls. If the FIFO runs empty, the rest of the frame is black, the outstanding reads are
drained and the DMA starts again with the next frame. The `VIDEO_UNDERRUN` interrupt records this.

## Audio

Audio is 16-bit stereo PCM at 48 kHz, read from a ring in memory in chunks of 16 bytes (four sample pairs).
A 128 byte FIFO buffers the chunks. When it is empty, silence is sent. The ring is described in
[registers.md](registers.md). The sample rate is divided from the pixel clock.

## Memory reads

Video reads bursts of 16 beats with ID 0, audio bursts of 2 beats with ID 1. A waiting audio read goes first.
A read stays on the bus until it is accepted.

## Packet ECC

The packet parity is computed one byte per clock, after each data island slot is allocated, and is ready
before the island is sent.
