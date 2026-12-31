# HDMI framebuffer and audio DMA registers

`hdmi_top_axi` (and `hdmi_top` inside it) exposes these registers through a
zero-wait-state APB target on the pixel clock. `apb_paddr_i[7:0]` is
the byte offset relative to the device's base address. Registers are naturally
aligned, 32-bit and little-endian. Use full-word accesses: there are no byte
strobes. `apb_pready_o` is high and `apb_pslverr_o` is low. Reserved fields read as zero and ignore writes. Unmapped offsets read
as zero and ignore writes. All fields reset to zero except `STATUS.AUDIO_IDLE`
and `STATUS.VIDEO_IDLE`, which reset to one.

| Offset | Register | Access | Purpose |
|---|---|---|---|
| `0x00` | `CONTROL` | RW | Enable framebuffer and PCM DMA |
| `0x04` | `STATUS` | RO | DMA idle state |
| `0x08` | `IRQ_STATUS` | W1C | Latched events, independent of interrupt enable |
| `0x0C` | `IRQ_ENABLE` | RW | Interrupt mask with the same bit layout as `IRQ_STATUS` |
| `0x10` | `FB_BASE` | RW | Framebuffer base byte address |
| `0x14` | `AUDIO_RING_BASE` | RW | PCM ring base byte address |
| `0x18` | `AUDIO_RING_SIZE` | RW | PCM ring capacity in 16-byte chunks |
| `0x1C` | `AUDIO_WR_COUNT` | RW | Producer's committed chunk count |
| `0x20` | `AUDIO_RD_COUNT` | RO | Chunk count copied into the local audio FIFO |
| `0x24` | `COMMAND` | WO | Audio ring reset |
| `0x28` | `AUDIO_CONFIG` | RW | PCM byte order and channel routing |
| `0x2C` | `AUDIO_VOLUME` | RW | 16-level stereo volume |

## Control and status

| Register | Bit | Field | Behavior |
|---|---|---|---|
| `CONTROL` | 0 | `VIDEO_ENABLE` | Start fetching at the next vertical blank. Clearing this bit stops new reads and selects black on the next pixel clock. An already presented command stays valid until accepted. Drain outstanding reads and discard buffered pixels before restarting from the base in a later vertical blank. |
| `CONTROL` | 1 | `AUDIO_ENABLE` | Enable PCM fetching and consumption. Clearing this bit pauses consumption and sends silence. A presented command and outstanding responses drain, retaining buffered PCM for resume. |
| `STATUS` | 0 | `VIDEO_IDLE` | Video is disabled, with no pending command, outstanding response, or buffered framebuffer data. |
| `STATUS` | 1 | `AUDIO_IDLE` | Audio is disabled, with no pending command or outstanding response. Buffered PCM may remain. |
| `COMMAND` | 0 | `AUDIO_RING_RESET` | Write one while `AUDIO_IDLE=1` to discard buffered PCM and clear both ring counters. Writes while busy are ignored. Reads return zero. |

The HDMI raster and packet scheduler continue running with either DMA disabled.
Enabling audio with an invalid ring size leaves `AUDIO_ENABLE` clear and latches
`CONFIG_ERROR`. Writes to the audio base or size are accepted only when audio is
idle and the ring has been reset since its last enable. Other writes to those
fields are ignored and latch `CONFIG_ERROR`.

## Framebuffer

`FB_BASE[31:7]` holds the upper bits of the byte address. Bits `[6:0]` read as
zero and ignore writes. The framebuffer contains contiguous RGB565 pixels:
1280 × 720 with 2,560 bytes per row (1,843,200 bytes), or 800 × 600 with 1,600
bytes per row (960,000 bytes) when built for that mode. Software makes framebuffer writes visible to
the AXI port before publishing the base. The DMA samples the register when it starts
prefetching in vertical blank. A later write applies at the next prefetch and
does not redirect reads already in progress.

## PCM ring

`AUDIO_RING_BASE[31:4]` holds the upper bits of the byte address. Bits `[3:0]`
read as zero and ignore writes. `AUDIO_RING_SIZE[8:0]` holds the capacity, a
power of two from 1 to 256 chunks. Software allocates the full ring in memory reachable from the AXI port.

Both counters use bits `[8:0]` and wrap modulo 512. The producer advances
`AUDIO_WR_COUNT` only after making whole chunks visible to the AXI port. The DMA advances
`AUDIO_RD_COUNT` after storing both 64-bit beats of a chunk. The producer may
reuse the corresponding space at that point. Software keeps
`(AUDIO_WR_COUNT - AUDIO_RD_COUNT) & 0x1ff` at or below the configured capacity.
Chunk `n` starts at `AUDIO_RING_BASE + 16 * (n & (AUDIO_RING_SIZE - 1))`.

Each chunk contains four signed 16-bit stereo pairs at 48 kHz. The first pair
occupies the lowest-addressed 32-bit word, with left in bits `[15:0]` and right
in bits `[31:16]`. To initialize or reconfigure the ring, disable audio, wait
for `AUDIO_IDLE`, reset the ring, program base and size, publish committed
chunks, then enable audio. To pause and resume the same stream, toggle
`AUDIO_ENABLE` without resetting the ring.

## PCM format and volume

| Register | Bits | Field | Behavior |
|---|---|---|---|
| `AUDIO_CONFIG` | 0 | `BYTE_SWAP` | Swap the two bytes within each 16-bit sample. Pair and burst ordering stay the same. |
| `AUDIO_CONFIG` | 1 | `CHANNEL_SWAP` | Exchange left and right within each stereo pair. |
| `AUDIO_VOLUME` | `[3:0]` | `LEVEL` | `0` mutes both channels. Levels `1` through `15` apply a signed arithmetic right shift by `15 - LEVEL` to each sample. `15` is unity gain, and each step down halves the amplitude. |

Apply byte swap, channel swap, then volume as each pair leaves the DMA FIFO,
before the downstream sample FIFO. Both channels use the same settings for a
given sample tick. Writes can take effect during playback at the next sample
tick. Pairs already queued in the downstream FIFO retain their previous
settings. Both registers reset to zero, which selects native PCM ordering and
mute. Software sets `LEVEL=15` for playback at the stored amplitude.

## Interrupts

| Bit | Event | Trigger |
|---|---|---|
| 0 | `FRAME_DONE` | The last active pixel of a framebuffer frame was displayed successfully. |
| 1 | `VIDEO_UNDERRUN` | The framebuffer DMA ran out of pixels during active display and aborted the frame. |
| 2 | `AUDIO_UNDERRUN` | An enabled 48 kHz sample tick found the PCM FIFO empty and emitted silence. |
| 3 | `AUDIO_FIFO_OVERFLOW` | The downstream sample FIFO could not accept a sample. |
| 4 | `AUDIO_FIFO_UNDERFLOW` | The packetizer attempted to pop an empty downstream sample FIFO. |
| 5 | `PACKET_DEADLINE` | An HDMI packet scheduling deadline was missed. |
| 6 | `CONFIG_ERROR` | An invalid audio configuration or a write to a protected ring field was rejected. |

The interrupt output is high while any bit in `IRQ_STATUS & IRQ_ENABLE` is
set. Write ones to `IRQ_STATUS` to clear the corresponding events. A hardware
event in the same cycle as a clear wins. Events are latched at the point of
occurrence, so an older sticky diagnostic cannot reassert a cleared interrupt.
Repeated occurrences can latch the event again. A ring reset leaves interrupt
status intact.
