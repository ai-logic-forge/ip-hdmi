// Decodes the serial TMDS outputs: video pixels and audio sample packets.
// Its only inputs are the four pins. It does not check packet ECC, InfoFrames,
// clock regeneration packets or raster timing.
#pragma once
#include <array>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <vector>

#define CHECK(c) do { if (!(c)) { std::printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); std::exit(1); } } while (0)

struct TmdsMonitor
{
    #ifdef HDMI_800X600
    static constexpr int WIDTH = 800, HEIGHT = 600, TOTAL = 1056 * 628;
    static constexpr unsigned CTS = 40000, VIC = 0;
#else
    static constexpr int WIDTH = 1280, HEIGHT = 720, TOTAL = 1650 * 750;
    static constexpr unsigned CTS = 74250, VIC = 4;
#endif

    std::vector<uint32_t> frame;            // Last complete frame, 0xRRGGBB
    unsigned              frames = 0;       // Complete frames seen
    unsigned              acr_packets = 0, avi_packets = 0;
    std::vector<std::array<int16_t, 2>> audio;  // Audio samples, left and right

    // One bit time: the forwarded clock and the three data lanes
    void bit(bool clock, unsigned lanes)
    {
        // The word starts where the forwarded clock rises
        if (clock && !last_clock_)
        {
            if (aligned_)
            {
                CHECK(count_ == 10);
                word();
            }
            aligned_ = true;
            count_ = 0;
            words_ = {};
        }
        last_clock_ = clock;

        if (aligned_)
        {
            CHECK(count_ < 10);
            CHECK(clock == (count_ < 5));
            for (int i = 0; i < 3; i++)
                words_[i] |= ((lanes >> i) & 1) << count_;
            count_++;
        }
    }

private:
    enum State { CONTROL, VIDEO_GUARD, VIDEO, ISLAND_GUARD, ISLAND, ISLAND_END };

    static int control(unsigned w)
    {
        const unsigned codes[] = {0x354, 0x0ab, 0x154, 0x2ab};
        for (int i = 0; i < 4; i++)
            if (w == codes[i])
                return i;
        return -1;
    }

    static unsigned terc4(unsigned w)
    {
        const unsigned codes[] = {0x29c, 0x263, 0x2e4, 0x2e2, 0x171, 0x11e, 0x18e, 0x13c,
                                  0x2cc, 0x139, 0x19c, 0x2c6, 0x28e, 0x271, 0x163, 0x2c3};
        for (unsigned i = 0; i < 16; i++)
            if (w == codes[i])
                return i;
        CHECK(!"illegal TERC4 code");
        return 0;
    }

    static unsigned tmds(unsigned w)
    {
        unsigned q = (w & 0xff) ^ ((w & 0x200) ? 0xff : 0);
        unsigned d = (q ^ (q << 1)) & 0xff;
        return (w & 0x100) ? d : d ^ 0xfe;
    }

    void word()
    {
        words_seen_++;

        const int c0 = control(words_[0]), c1 = control(words_[1]), c2 = control(words_[2]);
        const bool is_control = c0 >= 0 && c1 >= 0 && c2 >= 0;

        switch (state_)
        {
        case CONTROL:
            if (is_control)
            {
                // Vertical sync marks the gap between frames
                const bool vsync = c0 & 2;
                if (vsync && !last_vsync_)
                {
                    if (!pixels_.empty())
                    {
                        CHECK(pixels_.size() == WIDTH * HEIGHT);
                        frame = pixels_;
                        frames++;
                    }
                    // Raster length, from one vertical sync to the next
                    if (synced_)
                        CHECK(words_seen_ - vsync_at_ == TOTAL);
                    vsync_at_ = words_seen_;
                    pixels_.clear();
                    synced_ = true;
                }
                last_vsync_ = vsync;
                preamble_video_  = c1 == 1 && c2 == 0;
                preamble_island_ = c1 == 1 && c2 == 1;
            }
            else if (preamble_video_)
            {
                CHECK(words_[0] == 0x2cc && words_[1] == 0x133 && words_[2] == 0x2cc);
                state_ = VIDEO_GUARD;
                index_ = 1;
            }
            else if (preamble_island_)
            {
                CHECK(words_[1] == 0x133 && words_[2] == 0x133);
                state_ = ISLAND_GUARD;
                index_ = 1;
            }
            break;

        case VIDEO_GUARD:
            if (++index_ == 2)
            {
                state_ = VIDEO;
                index_ = 0;
            }
            break;

        case VIDEO:
            if (is_control)
            {
                CHECK(index_ == WIDTH);
                state_ = CONTROL;
                preamble_video_ = false;
            }
            else
            {
                if (synced_)
                    pixels_.push_back((tmds(words_[2]) << 16) | (tmds(words_[1]) << 8) | tmds(words_[0]));
                index_++;
            }
            break;

        case ISLAND_GUARD:
            if (++index_ == 2)
            {
                state_ = ISLAND;
                index_ = 0;
                header_ = 0;
                body_ = {};
            }
            break;

        case ISLAND:
        {
            const unsigned n0 = terc4(words_[0]), n1 = terc4(words_[1]), n2 = terc4(words_[2]);
            if (index_ < 24)
                header_ |= ((n0 >> 2) & 1) << index_;
            for (int sub = 0; sub < 4; sub++)
            {
                body_[sub] |= uint64_t((n1 >> sub) & 1) << (2 * index_);
                body_[sub] |= uint64_t((n2 >> sub) & 1) << (2 * index_ + 1);
            }
            if (++index_ == 32)
            {
                packet();
                state_ = ISLAND_END;
                index_ = 0;
            }
            break;
        }

        case ISLAND_END:
            if (++index_ == 2)
            {
                state_ = CONTROL;
                preamble_island_ = false;
            }
            break;
        }
    }

    unsigned byte(int i) const { return (body_[i / 7] >> (8 * (i % 7))) & 0xff; }

    // Audio sample packet: one stereo pair, in the first subpacket
    void packet()
    {
        const unsigned type = header_ & 0xff;

        // Audio clock regeneration: CTS and N
        if (type == 1)
        {
            CHECK(((byte(1) << 16) | (byte(2) << 8) | byte(3)) == CTS);
            CHECK(((byte(4) << 16) | (byte(5) << 8) | byte(6)) == 6144);
            acr_packets++;
        }

        // AVI InfoFrame: checksum and video code
        if (type == 0x82)
        {
            unsigned sum = type + ((header_ >> 8) & 0xff) + ((header_ >> 16) & 0xff);
            for (int i = 0; i <= 13; i++)
                sum += byte(i);
            CHECK((sum & 0xff) == 0);
            CHECK(byte(4) == VIC);
            avi_packets++;
        }

        if (type != 2)
            return;

        audio.push_back({int16_t(body_[0] >> 8), int16_t(body_[0] >> 32)});
    }

    std::array<unsigned, 3> words_ = {};
    std::array<uint64_t, 4> body_ = {};
    std::vector<uint32_t>   pixels_;
    State    state_ = CONTROL;
    uint64_t words_seen_ = 0, vsync_at_ = 0;
    unsigned count_ = 0, index_ = 0, header_ = 0;
    bool     last_clock_ = true, aligned_ = false, synced_ = false, last_vsync_ = true;
    bool     preamble_video_ = false, preamble_island_ = false;
};
