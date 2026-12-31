// Sanity test of hdmi_top_axi: registers over APB, a framebuffer and an audio
// ring in an AXI4 memory with random delays, and both decoded from the pins.
#include "Vhdmi_top_axi.h"
#include "verilated.h"
#include "tmds_monitor.h"

#include <algorithm>
#include <deque>
#include <memory>
#include <random>
#include <string>

enum : uint32_t
{
    REG_CONTROL = 0x00, REG_STATUS = 0x04, REG_IRQ_STATUS = 0x08, REG_IRQ_ENABLE = 0x0c,
    REG_FB_BASE = 0x10, REG_RING_BASE = 0x14, REG_RING_SIZE = 0x18, REG_WR_COUNT = 0x1c,
    REG_RD_COUNT = 0x20, REG_COMMAND = 0x24, REG_AUDIO_CONFIG = 0x28, REG_VOLUME = 0x2c
};

static constexpr uint32_t FB_BASE     = 0x10000000;
static constexpr unsigned WIDTH       = TmdsMonitor::WIDTH;
static constexpr unsigned HEIGHT      = TmdsMonitor::HEIGHT;
static constexpr uint32_t FB_BYTES    = WIDTH * HEIGHT * 2;
static constexpr uint32_t RING_BASE   = 0x20000000;
static constexpr uint32_t RING_CHUNKS = 16;

static uint16_t pixel(unsigned x, unsigned y) { return uint16_t(x * 37 + y * 101 + (x >> 4) * (y >> 3)); }

//-----------------------------------------------------------------
// Simulation: clocks, AXI4 memory and pin monitor
//-----------------------------------------------------------------
struct Sim
{
    std::unique_ptr<VerilatedContext> ctx{new VerilatedContext};
    std::unique_ptr<Vhdmi_top_axi>    dut;
    std::mt19937 rng;
    TmdsMonitor  monitor;
    uint64_t     steps = 0, cycles = 0, reads = 0;

    // Audio ring: chunk n holds samples 4n+1 to 4n+4
    std::array<int16_t, RING_CHUNKS * 8> ring = {};

    struct Burst { uint32_t addr; unsigned id, beat, beats; uint64_t ready_at; };
    std::deque<Burst> bursts;
    int  active = -1;           // Burst on the R channel

    uint16_t half(uint32_t addr) const
    {
        if (addr >= RING_BASE)
        {
            CHECK(addr - RING_BASE < RING_CHUNKS * 16);
            return ring[(addr - RING_BASE) / 2];
        }
        CHECK(addr >= FB_BASE && addr - FB_BASE < FB_BYTES);
        const uint32_t n = (addr - FB_BASE) / 2;
        return pixel(n % WIDTH, n / WIDTH);
    }

    // Drive the memory's outputs for the next cycle
    void drive_axi()
    {
        dut->outport_arready_i = rng() % 4 != 0;

        if (active < 0)
        {
            // Any burst may answer next, if no older one has the same ID
            std::vector<int> ready;
            bool seen[2] = {};
            for (size_t i = 0; i < bursts.size(); i++)
            {
                if (!seen[bursts[i].id] && bursts[i].ready_at <= cycles)
                    ready.push_back(int(i));
                seen[bursts[i].id] = true;
            }
            if (!ready.empty())
                active = ready[rng() % ready.size()];
        }

        dut->outport_rvalid_i = active >= 0;
        if (active >= 0)
        {
            const Burst &b = bursts[active];
            uint64_t data = 0;
            for (int i = 0; i < 4; i++)
                data |= uint64_t(half(b.addr + b.beat * 8 + i * 2)) << (16 * i);
            dut->outport_rdata_i = data;
            dut->outport_rid_i   = b.id;
            dut->outport_rlast_i = b.beat + 1 == b.beats;
        }
    }

    // One pixel clock: two and a half gearbox clocks, five bit clocks, ten TMDS bits
    void tick()
    {
        drive_axi();

        // Inputs settle before the rising edge of the pixel clock
        dut->clk_i = 0;
        dut->eval();

        CHECK(!dut->outport_awvalid_o && !dut->outport_wvalid_o);

        if (dut->outport_arvalid_o && dut->outport_arready_i)
        {
            // Video reads 128 bytes, audio 16
            const unsigned beats = dut->outport_arid_o ? 2 : 16;
            CHECK(dut->outport_arlen_o == beats - 1 && dut->outport_arsize_o == 3);
            CHECK(dut->outport_arburst_o == 1 && dut->outport_arid_o < 2);
            CHECK(!(dut->outport_araddr_o & (beats * 8 - 1)));
            bursts.push_back({dut->outport_araddr_o, unsigned(dut->outport_arid_o), 0, beats,
                              cycles + 4 + rng() % 40});
            reads++;
        }

        if (dut->outport_rvalid_i && dut->outport_rready_o && ++bursts[active].beat == bursts[active].beats)
        {
            bursts.erase(bursts.begin() + active);
            active = -1;
        }

        // Ten steps, each half a period of clk_x5_i
        for (int i = 0; i < 10; i++, steps++)
        {
            dut->clk_i      = i < 5;
            dut->clk_x2p5_i = !(steps & 2);
            dut->clk_x5_i   = !(steps & 1);
            dut->eval();

            // The first gearbox load after reset moves the word boundary
            if (cycles >= 32)
                monitor.bit(dut->tmds_clock_o, dut->tmds_data_o);
        }
        cycles++;
    }

    //-------------------------------------------------------------
    // APB
    //-------------------------------------------------------------
    uint32_t access(bool write, uint32_t addr, uint32_t data)
    {
        dut->apb_psel_i    = 1;
        dut->apb_penable_i = 0;
        dut->apb_pwrite_i  = write;
        dut->apb_paddr_i   = addr;
        dut->apb_pwdata_i  = data;
        tick();
        dut->apb_penable_i = 1;
        dut->eval();
        CHECK(dut->apb_pready_o && !dut->apb_pslverr_o);
        const uint32_t result = dut->apb_prdata_o;
        tick();
        dut->apb_psel_i    = 0;
        dut->apb_penable_i = 0;
        return result;
    }

    void     write(uint32_t addr, uint32_t data) { access(true, addr, data); }
    uint32_t read(uint32_t addr) { return access(false, addr, 0); }
};

int main(int argc, char **argv)
{
    Sim sim;
    sim.ctx->commandArgs(argc, argv);

    std::string seed = sim.ctx->commandArgsPlusMatch("seed=");
    sim.rng.seed(seed.empty() ? 1 : std::stoul(seed.substr(6)));

    sim.dut.reset(new Vhdmi_top_axi(sim.ctx.get()));

    // Reset
    sim.dut->rst_i = 1;
    sim.dut->rst_x2p5_i = 1;
    for (int i = 0; i < 8; i++)
        sim.tick();
    sim.dut->rst_x2p5_i = 0;
    sim.dut->rst_i = 0;

    CHECK(sim.read(REG_STATUS) == 3);

    // Fill the audio ring and start both DMAs
    uint32_t chunks = 0;
    auto fill = [&](uint32_t n) {
        for (int i = 0; i < 4; i++)
        {
            const int16_t sample = int16_t(n * 4 + i + 1);
            sim.ring[(n % RING_CHUNKS) * 8 + i * 2]     = sample;
            sim.ring[(n % RING_CHUNKS) * 8 + i * 2 + 1] = int16_t(-sample);
        }
    };
    while (chunks < RING_CHUNKS)
        fill(chunks++);

    sim.write(REG_FB_BASE, FB_BASE);
    sim.write(REG_RING_BASE, RING_BASE);
    sim.write(REG_RING_SIZE, RING_CHUNKS);
    sim.write(REG_WR_COUNT, chunks);
    sim.write(REG_VOLUME, 15);
    sim.write(REG_IRQ_ENABLE, 1);
    sim.write(REG_CONTROL, 3);
    std::printf("Running two frames...\n");

    // Refill the ring until two framebuffer frames have been displayed
    unsigned done = 0;
    uint32_t consumed = 0;
    while (done < 2)
    {
        for (int i = 0; i < 500; i++)
            sim.tick();

        consumed += (sim.read(REG_RD_COUNT) - consumed) & 0x1ff;
        while (chunks - consumed < RING_CHUNKS)
            fill(chunks++);
        sim.write(REG_WR_COUNT, chunks & 0x1ff);

        if (sim.dut->irq_o)
        {
            CHECK(sim.read(REG_IRQ_STATUS) == 1);   // Frame done, and no errors
            sim.write(REG_IRQ_STATUS, 1);
            CHECK(!sim.dut->irq_o);
            done++;
        }
        CHECK(sim.cycles < 8000000);
    }

    // Stop, and let the monitor see the end of the second frame
    sim.write(REG_CONTROL, 0);
    const unsigned frames = sim.monitor.frames;
    while (sim.monitor.frames == frames)
    {
        sim.tick();
        CHECK(sim.cycles < 8000000);
    }
    CHECK(sim.read(REG_STATUS) == 3);
    CHECK((sim.read(REG_IRQ_STATUS) & ~1u) == 0);

    // Video: the second frame matches the framebuffer
    for (unsigned y = 0; y < HEIGHT; y++)
        for (unsigned x = 0; x < WIDTH; x++)
        {
            const uint16_t p = pixel(x, y);
            const uint32_t r = p >> 11, g = (p >> 5) & 0x3f, b = p & 0x1f;
            const uint32_t rgb = (((r << 3) | (r >> 2)) << 16) | (((g << 2) | (g >> 4)) << 8) |
                                 ((b << 3) | (b >> 2));
            CHECK(sim.monitor.frame[y * WIDTH + x] == rgb);
        }

    // Audio: silence, then every sample of the ring in order
    int16_t next = 1;
    for (const auto &s : sim.monitor.audio)
    {
        if (s[0] == 0 && s[1] == 0)
            continue;
        CHECK(s[0] == next && s[1] == int16_t(-next));
        next++;
    }
    const unsigned samples = next - 1;
    CHECK(samples > 1500);
    CHECK(sim.monitor.acr_packets > 20 && sim.monitor.avi_packets >= 2);

    sim.dut->final();

    std::printf("PASS: %u frames, %u audio samples, %llu AXI reads\n",
                sim.monitor.frames, samples, (unsigned long long)sim.reads);
    return 0;
}
