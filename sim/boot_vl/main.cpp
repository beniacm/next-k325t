// main.cpp (next-k325t): the boot smoke test of sim/boot/tb_boot.vhd on Verilator, for speed.
// zxn_system is converted to Verilog by ghdl --synth (sim/boot_vl/build.sh); clocks, the cpu clock
// selection, the module's SD service and the pass criteria are the same as in tb_boot.vhd:
//   C1 the card sees CMD0, C2 a read of sector 0 is served, C3 >= 16 more reads after it,
//   C4 the first sector of TBBLUE.FW is served, within the time limit.
// Usage: Vzxn_system <card.sectors | card image .img> <fw_lba> <limit_ms> [withhold|full]
//   withhold = the control (no read answered); full = run to the limit after the criteria are met
//   a .img file is read in place (MBR + partitions as on the module); writes stay in memory
// Environment: ZXN_FRAME = file for the last frame (PPM); ZXN_FRAMES_DIR + ZXN_FRAME_EVERY_MS = a frame
//   every N ms (frame_<ms>.ppm); ZXN_KEYS = "<ms>:<hex byte> <hex byte>...;<ms>:..." PS/2 set-2 bytes
//   given to the keyboard input from that time on, one byte per ms
// Copyright (C) 2026 next-k325t contributors
// SPDX-License-Identifier: GPL-3.0-or-later
#include "Vzxn_system.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <string>
#include <vector>

int main(int argc, char **argv) {
    if (argc < 4) { fprintf(stderr, "usage: %s card.sectors fw_lba limit_ms [withhold]\n", argv[0]); return 2; }
    std::map<long, std::vector<unsigned char>> card;
    FILE *img = nullptr;
    size_t al = strlen(argv[1]);
    if (al > 4 && !strcmp(argv[1] + al - 4, ".img")) {
        img = fopen(argv[1], "rb");
        if (!img) { perror(argv[1]); return 2; }
    }
    FILE *f = img ? nullptr : fopen(argv[1], "r");
    if (!img && !f) { perror(argv[1]); return 2; }
    static char line[2048];
    while (f && fgets(line, sizeof line, f)) {
        long lba; char hex[1100];
        if (sscanf(line, "%ld %1100s", &lba, hex) != 2) continue;
        std::vector<unsigned char> s(512);
        for (int i = 0; i < 512; i++) { unsigned v; sscanf(hex + 2 * i, "%2x", &v); s[i] = v; }
        card[lba] = s;
    }
    if (f) fclose(f);
    // key injection: (time in ms, byte)
    std::vector<std::pair<long, unsigned char>> keys;
    if (const char *ks = getenv("ZXN_KEYS")) {
        std::string k(ks);
        size_t p = 0;
        while (p < k.size()) {
            size_t e = k.find(';', p); if (e == std::string::npos) e = k.size();
            std::string grp = k.substr(p, e - p);
            size_t c = grp.find(':');
            if (c != std::string::npos) {
                long t0 = atol(grp.substr(0, c).c_str());
                const char *q = grp.c_str() + c + 1; char *endp;
                for (;;) { unsigned long v = strtoul(q, &endp, 16); if (endp == q) break; keys.push_back({t0, (unsigned char)v}); t0++; q = endp; }
            }
            p = e + 1;
        }
    }
    size_t key_i = 0; int kbd_hold = 0;
    long frame_every = getenv("ZXN_FRAME_EVERY_MS") ? atol(getenv("ZXN_FRAME_EVERY_MS")) : 0;
    const char *frames_dir = getenv("ZXN_FRAMES_DIR");
    long next_frame_ms = frame_every;
    // ZXN_AUDIO_LOG: every change of the core's audio mix (audio_L / audio_R, CLK_28 domain) with its time
    // and duration of the previous value, from ZXN_AUDIO_FROM_MS on
    bool audio_log = getenv("ZXN_AUDIO_LOG") != nullptr;
    long audio_from = getenv("ZXN_AUDIO_FROM_MS") ? atol(getenv("ZXN_AUDIO_FROM_MS")) : 0;
    unsigned last_al = 0xFFFF, last_ar = 0xFFFF; unsigned long long last_a_n = 0; long audio_changes = 0;
    long fw_lba = atol(argv[2]);
    long limit_ms = atol(argv[3]);
    bool withhold = argc > 4 && !strcmp(argv[4], "withhold");
    bool full = argc > 4 && !strcmp(argv[4], "full");      // run to the limit (not a criterion)
    printf("bench: %s, %zu card sectors, TBBLUE.FW at %ld, limit %ld ms%s\n", img ? "image file" : "sector list", card.size(), fw_lba, limit_ms,
           withhold ? ", reads WITHHELD (control)" : "");

    Verilated::commandArgs(argc, argv);
    Vzxn_system *t = new Vzxn_system;
    t->rst_in = 1; t->btn_reset = 0; t->btn_multiface = 0; t->btn_drive = 0;
    t->kbd_valid = 0; t->mse_valid = 0; t->joy_left = 0; t->joy_right = 0;
    t->sd_rd_ready = 0; t->sd_rd_error = 0; t->sd_wr_ack = 0; t->sd_wr_nak = 0; t->sd_rbuf_data = 0;
    t->uart0_rx = 1; t->xdna_do = 0; t->xadc_drdy = 0; t->xadc_do = 0; t->xadc_busy = 0; t->xadc_eoc = 0; t->xadc_eos = 0;

    // one step = half a 140 MHz period (3.5714 ns); CLK_28 = 10 steps
    const double STEP_NS = 1000.0 / 280.0;
    unsigned long long n = 0;
    int c28 = 0, c14 = 0, c7 = 0, csd = 0, cont = 0, sel = 0;
    unsigned char rbuf[512] = {0}, wbuf[512] = {0};
    bool wr_seen = false; int writes = 0;
    // video: the core's RGB333 output on CLK_14 inside its HDMI pixel window (o_HDMI_PIXEL); the last complete
    // frame is written to the file named by ZXN_FRAME (PPM) at the end
    std::vector<std::vector<unsigned short>> frame, last_frame;
    std::vector<unsigned short> vline;
    int prev_hs = 1, prev_vs = 1, prev_c14 = 0;
    int last_seq = -1, last_cnt = -1;
    bool serving = false; unsigned long long serve_at = 0; long serve_lba = 0;
    bool saw_cmd0 = false, saw_lba0 = false, saw_fw = false;
    int served = 0, after0 = 0;
    const unsigned long long steps_per_ms = 280000ULL;
    const unsigned long long serve_steps = 20 * 280ULL;      // 20 us module latency
    unsigned long long end = limit_ms * steps_per_ms;
    auto write_frame = [](const char *fp, std::vector<std::vector<unsigned short>> &lf) {
        size_t w = 0;
        for (auto &l : lf) w = l.size() > w ? l.size() : w;
        FILE *o = fopen(fp, "wb");
        if (!o) return;
        fprintf(o, "P6\n%zu %zu\n255\n", w, lf.size());
        for (auto &l : lf)
            for (size_t x = 0; x < w; x++) {
                unsigned v = x < l.size() ? l[x] : 0x200;
                unsigned char px[3];
                if (v & 0x200) { px[0] = 40; px[1] = 0; px[2] = 40; }      // blanking: dark magenta
                else { px[0] = ((v >> 6) & 7) * 36; px[1] = ((v >> 3) & 7) * 36; px[2] = (v & 7) * 36; }
                fwrite(px, 1, 3, o);
            }
        fclose(o);
    };
    auto read_sector = [&](long lba, unsigned char *dst) {
        auto it = card.find(lba);
        if (it != card.end()) { memcpy(dst, it->second.data(), 512); return; }
        memset(dst, 0, 512);
        if (img && fseek(img, lba * 512L, SEEK_SET) == 0) { size_t r = fread(dst, 1, 512, img); (void)r; }
    };
    for (; n < end; n++) {
        double tns = n * STEP_NS;
        if (tns > 2000.0) t->rst_in = 0;
        csd ^= 1;
        if (n % 5 == 0) {
            c28 ^= 1;
            if (c28 && (n / 5) % 2 == 0) {
                c14 = ((n / 10) % 2 == 0);
                if ((n / 20) % 2 == 0) {
                    c7 = 1;
                    if (t->cpu_clk_lsb && !t->cpu_contend) cont = 0;
                    else if (!t->cpu_clk_lsb) cont = 1;
                } else c7 = 0;
            }
        }
        int sp = t->cpu_speed;
        auto pick = [&](int s) { return s == 0 ? cont : s == 1 ? c7 : s == 2 ? c14 : c28; };
        if (sp != sel && pick(sel) == 0 && pick(sp) == 0) sel = sp;
        t->CLK_SD = csd; t->CLK_28 = c28; t->CLK_28_n = !c28; t->CLK_14 = c14; t->CLK_7 = c7; t->CLK_CPU = pick(sel);
        // keyboard: on the rising CLK_28 edge, one byte per ms from its time on, while the input is not full
        if (c28 && n % 10 == 0) {
            if (kbd_hold) { t->kbd_valid = 0; kbd_hold = 0; }
            else if (key_i < keys.size() && (long)(n / steps_per_ms) >= keys[key_i].first && !t->kbd_full) {
                t->kbd_byte = keys[key_i].second; t->kbd_valid = 1; kbd_hold = 1;
                printf("bench: key byte %02X at %.3f ms\n", keys[key_i].second, tns / 1e6);
                key_i++;
                if (key_i < keys.size() && keys[key_i].first < (long)(n / steps_per_ms) + 1) keys[key_i].first = n / steps_per_ms + 1;
            }
        }
        t->eval();
        if (audio_log && c28 && n % 10 == 0 && (long)(n / steps_per_ms) >= audio_from) {
            unsigned al = t->audio_L, ar = t->audio_R;
            if (al != last_al || ar != last_ar) {
                if (audio_changes < 200000)
                    printf("audio: %.6f ms L %u R %u (previous for %.3f us)\n", tns / 1e6, al, ar, (n - last_a_n) * STEP_NS / 1e3);
                audio_changes++; last_al = al; last_ar = ar; last_a_n = n;
            }
        }
        if (c14 && !prev_c14) {                  // hs / vs every CLK_14 edge, pixels inside the HDMI window
            if (!t->rgb_hs_n && prev_hs) { if (!vline.empty()) frame.push_back(vline); vline.clear(); }
            if (!t->rgb_vs_n && prev_vs) {
                if (frame.size() > 100) {
                    last_frame = frame;
                    if (frame_every && frames_dir && (long)(n / steps_per_ms) >= next_frame_ms) {
                        char fp[1024]; snprintf(fp, sizeof fp, "%s/frame_%06ld.ppm", frames_dir, next_frame_ms);
                        write_frame(fp, last_frame); next_frame_ms += frame_every;
                    }
                }
                frame.clear();
            }
            prev_hs = t->rgb_hs_n; prev_vs = t->rgb_vs_n;
            if (t->hdmi_pixel_en) vline.push_back(t->rgb_blank_n ? (t->rgb & 0x1FF) : 0x200);
        }
        prev_c14 = c14;
        if (!csd) continue;                       // server side on the rising CLK_SD edge
        t->sd_rbuf_data = rbuf[t->sd_rbuf_addr & 511];
        if (!t->sd_rd_req) { t->sd_rd_ready = 0; serving = false; }
        else if ((int)t->sd_seq != last_seq && !withhold && !serving) {
            last_seq = t->sd_seq; t->sd_rd_ready = 0; serving = true; serve_at = n + serve_steps; serve_lba = t->sd_lba;
        }
        if (serving && n >= serve_at) {
            read_sector(serve_lba, rbuf);
            t->sd_rd_ready = 1; serving = false;
            printf("bench: served sector %ld at %.3f ms\n", serve_lba, tns / 1e6);
            if (serve_lba == 0) saw_lba0 = true;
            else if (saw_lba0) after0++;
            if (serve_lba == fw_lba) saw_fw = true;
            served++;
        }
        // writes: the emulator fills its write buffer, then raises wr_req with the block's LBA; the
        // block is stored in the card (later reads see it) and acknowledged
        if (t->sd_wbuf_we) wbuf[t->sd_wbuf_addr & 511] = t->sd_wbuf_data;
        if (t->sd_wr_req && !wr_seen) {
            card[t->sd_lba] = std::vector<unsigned char>(wbuf, wbuf + 512);
            printf("bench: wrote sector %u at %.3f ms\n", (unsigned)t->sd_lba, tns / 1e6);
            wr_seen = true; writes++;
        }
        if (!t->sd_wr_req) wr_seen = false;
        t->sd_wr_ack = t->sd_wr_req;
        if ((int)t->sd_cmd_count != last_cnt) {
            if (last_cnt >= 0 || t->sd_cmd_count != 0) {
                printf("bench: card command %d at %.3f ms\n", t->sd_last_cmd, tns / 1e6);
                if (t->sd_last_cmd == 0) saw_cmd0 = true;
            }
            last_cnt = t->sd_cmd_count;
        }
        if (n % (50 * steps_per_ms) == 2) { printf("bench: %llu ms, %d reads served\n", n / steps_per_ms, served); fflush(stdout); }
        if (!full && saw_cmd0 && saw_lba0 && after0 >= 16 && saw_fw && n > 10 * steps_per_ms) break;
    }
    bool ok = saw_cmd0 && saw_lba0 && after0 >= 16 && saw_fw;
    printf("bench: C1 CMD0 %d, C2 sector 0 %d, C3 reads after it %d, C4 TBBLUE.FW %d, at %.3f ms (%d reads, %d writes)\n",
           saw_cmd0, saw_lba0, after0, saw_fw, n * STEP_NS / 1e6, served, writes);
    printf("%s\n", ok ? "BOOT SIM PASS" : "BOOT SIM FAIL");
    const char *fp = getenv("ZXN_FRAME");
    if (fp && !last_frame.empty()) {
        write_frame(fp, last_frame);
        printf("bench: frame (%zu lines) written to %s\n", last_frame.size(), fp);
    }
    t->final();
    delete t;
    return ok ? 0 : 1;
}
