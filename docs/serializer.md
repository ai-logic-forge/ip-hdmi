# Serializer

`hdmi_serializer` takes three 10-bit words on the pixel clock and sends each one least significant bit first.
Lane zero is blue, lane one green, lane two red. The fourth output is the TMDS clock, high for the first five
bit times of each word.

| Clock | Rate | Use |
| --- | --- | --- |
| `clk_i` | pixel | Takes the words, and holds them in pairs |
| `clk_x2p5_i` | 2.5 x pixel | Gearbox: cuts each pair of words (20 bits) into five groups of 4 bits |
| `clk_x5_i` | 5 x pixel | `OSERDESE2` bit clock, double data rate |

Each output is one `OSERDESE2` with 4:1 DDR serialisation, so no fabric logic runs on the fastest clock.

A pair of words is held for two pixel clocks. A toggle, synchronised into the gearbox clock, tells it when to
take the pair, in the middle of the time that the pair is stable. The pair registers are not synchronised bit
by bit: time the paths from `clk_i` to `clk_x2p5_i`, do not cut them.

The three clocks must come from one PLL with fixed phase. The word boundary of the output can move at the
first load after reset.

Another FPGA family needs its own serialiser here.
