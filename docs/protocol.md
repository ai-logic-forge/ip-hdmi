# HDMI protocol implementation

Primary reference: [HDMI 1.3 specification](https://fpga.mit.edu/6205/_static/F24/default_files/CEC_HDMI_Specification.pdf).
Section numbers below refer to that document.

## Wire representation

`hdmi_pkg::packet_t` has three header bytes and four seven-byte bodies.
`protected_packet_t` appends one parity byte to each block. Packed dimensions
are descending for tool compatibility. Logical indexing always names byte zero
first; aggregate packed order is not wire order.

Sections 5.2.3.4–5 and Figure 5-4 define the packet transport. Byte bits are
consumed least-significant first. BCH uses polynomial 0x1c1, zero initial state;
the equivalent right-shifting recurrence XORs 0x83 on feedback. Parity follows
payload in each block.

## Calendar and control

Each line has two data islands of one packet each. Each island is
surrounded by two guard symbols. Minimum control spacing is 12 clocks including
preamble; the schedule provides at least 16 ordinary control clocks before each
8-clock island preamble. The long control run following the second island also
provides the extended control interval every line. Preambles and guard symbols
must describe the following line correctly at vertical wrap.

Control lane inputs are {VSYNC,HSYNC}, {CTL1,CTL0}, {CTL3,CTL2}.
Video preamble sets CTL0; island preamble sets CTL0 and CTL2.
GCP is omitted: section 5.3.6 makes transmission optional and this design never
enters deep-colour mode or asserts AVMUTE. A future deep-colour implementation
must revisit this choice.

## Audio, metadata and clock decisions

- Channel-zero framing follows Figure 5-3: payload bit 3 is zero at
  the first island payload clock, one thereafter. The current one-packet-island
  interface uses packet index zero for this boundary; multi-packet islands would
  require a separate first-island-clock input.
- IEC 60958 channel status is fixed as bytes 04/00/10/02/02 (left) and
  04/00/20/02/02 (right), followed by zero: consumer PCM, not copyrighted,
  no emphasis, general category, source zero, channels 1/2, 48 kHz with
  1000 ppm tolerance, 16-bit word length and unspecified original rate.
  Field encodings were checked against [ALSA's IEC958 definitions](https://www.alsa-project.org/alsa-doc/alsa-lib/group___digital___audio___interface.html)
  and the [IEC 60958-3 consumer layout](https://cdn.standards.iteh.ai/samples/13686/db2fc3e0c2734282b03057a9e7d558ce/IEC-60958-3-2006.pdf).
  PCM is left-aligned in the 24-bit HDMI sample; parity covers PCM and V/U/C.
  Status advances only when accepting a sample into the packet buffer.
- Audio InfoFrame CT, SS and PCM SF fields must be zero (refer to stream), per
  section 8.2.2; CC declares two channels. Do not encode explicit PCM parameters
  in those three fields. Those values come from IEC status and ACR instead.
- Fixed metadata:
  AVI header 82/02/0d; At 720p PB0..4 = 43/00/20/08/04 (16:9, VIC 4); at
  800 x 600 PB0..4 = 57/00/10/08/00 (4:3, no VIC). Remaining bytes zero.
  Audio header 84/01/0a; PB0..1 = 70/01; remaining bytes zero.
  ACR: N = 6144 and CTS = the nominal pixel clock in kHz (74250, or 40000),
  repeated in all four subpackets.
- Section 7.8.2 requires average CTS transmission rate 128*Fs/N: exactly
  1000/s here. Generate a due event every CTS pixel clocks, with bounded
  slot service delay. Audio is
  prioritized over ACR and metadata per the audio delivery requirement.
  Audio packet timing jitter is checked against one line plus one sample
  period (section 7.8.1); metadata uses remaining slots.
- Serializer capture and load timing: see [serializer.md](serializer.md).
