// Tries `pkg/daemon/native/dib.h`: pictures that are right, and very many that are not. Built with -fsanitize=address,undefined, which
// ends it at the first byte that is read past the end of one.
#include "../../pkg/daemon/native/dib.h"
#include <stdio.h>
#include <vector>
typedef std::vector<uint8_t> Bytes;
static void w4(Bytes &b, size_t at, uint32_t v) { for (int i = 0; i < 4; i++) b[at + i] = (uint8_t)(v >> i * 8); }
/// A header of `size` bytes, `extra` more behind it, and room for the rows.
static Bytes made(uint32_t size, int32_t w, int32_t h, uint32_t bits, uint32_t how, size_t extra) {
    size_t rows = h < 0 ? -(int64_t)h : h; Bytes b(size + extra + ((size_t)w * bits + 31) / 32 * 4 * rows); w4(b, 0, size); w4(b, 4, w); w4(b, 8, h); b[12] = 1; b[14] = (uint8_t)bits; w4(b, 16, how); return b;
}
static int bad; static void is(const char *what, const Bytes &b, bool ok, bool clear, const Bytes &want) {
    // Exactly as much room as it has.
    uint8_t *own = (uint8_t *)malloc(b.size() ? b.size() : 1); if (b.size()) memcpy(own, b.data(), b.size());
    Pixels p; bool got = dib_read(own, b.size(), p); bool same = got == ok && (!ok || (p.clear == clear && (size_t)p.w * p.h * 4 == want.size() && !memcmp(p.px, want.data(), want.size())));
    if (!same) { printf("not ok: %s\n", what); bad++; } if (got) free(p.px); free(own);
}
int main() {
    // Two rows: what comes first is the lower one.
    Bytes b = made(40, 1, 2, 24, 0, 0); b[40] = 1; b[41] = 2; b[42] = 3; b[44] = 7; b[45] = 8; b[46] = 9;
    is("24 bits", b, true, false, { 7, 8, 9, 255, 1, 2, 3, 255 }); w4(b, 8, -2); is("24 bits from above", b, true, false, { 1, 2, 3, 255, 7, 8, 9, 255 });
    Bytes c = b; c.pop_back(); is("a byte short", c, false, false, {}); c = b; w4(c, 4, 2000000000); is("wider than it is", c, false, false, {}); w4(c, 4, -1); is("less than nothing", c, false, false, {});
    c = b; w4(c, 8, 0x80000000u); is("the lowest number", c, false, false, {}); c = b; w4(c, 16, 1); is("packed", c, false, false, {}); c = b; w4(c, 0, 0xffffffffu); is("a header without end", c, false, false, {}); is("nothing", {}, false, false, {});
    b = made(40, 1, 1, 32, 0, 0); b[40] = 1; b[41] = 2; b[42] = 3; b[43] = 9; is("32 bits, of which the last say nothing", b, true, false, { 1, 2, 3, 255 });
    b = made(124, 2, 1, 32, 3, 0); w4(b, 40, 0xff0000); w4(b, 44, 0xff00); w4(b, 48, 0xff); w4(b, 52, 0xff000000); b[124] = 1; b[125] = 2; b[126] = 3; b[127] = 128; is("see-through", b, true, true, { 1, 2, 3, 128, 0, 0, 0, 0 });
    { Bytes d = made(124, 2, 1, 32, 3, 12); memcpy(&d[40], &b[40], 16); memcpy(&d[124], &b[40], 12); memcpy(&d[136], &b[124], 8); is("the colours said twice", d, true, true, { 1, 2, 3, 128, 0, 0, 0, 0 }); }
    b[127] = 0; is("see-through everywhere is solid", b, true, false, { 1, 2, 3, 255, 0, 0, 0, 255 });
    b = made(40, 1, 1, 32, 3, 12); w4(b, 40, 0xff); w4(b, 44, 0xff00); w4(b, 48, 0xff0000); b[52] = 1; b[53] = 2; b[54] = 3; is("red first", b, true, false, { 3, 2, 1, 255 });
    b = made(40, 2, 1, 16, 0, 0); b[40] = 0; b[41] = 0x7c; b[42] = 0x1f; is("15 bits", b, true, false, { 0, 0, 255, 255, 255, 0, 0, 255 });
    b = made(40, 3, 1, 1, 0, 8); b[44] = 5; b[45] = 6; b[46] = 7; b[48] = 0xa0; is("one bit", b, true, false, { 5, 6, 7, 255, 0, 0, 0, 255, 5, 6, 7, 255 });
    b = made(40, 2, 1, 8, 0, 8); w4(b, 32, 2); b[44] = 9; b[48] = 1; b[49] = 200; is("a colour that there is not", b, true, false, { 9, 0, 0, 255, 0, 0, 0, 255 });
    b = made(40, 3, 1, 4, 0, 64); b[40 + 4 * 11] = 1; b[40 + 4 * 2] = 2; b[104] = 0xb2; b[105] = 0xb0; is("four bits", b, true, false, { 1, 0, 0, 255, 2, 0, 0, 255, 1, 0, 0, 255 });
    // Numbers that go wrong, the same each time.
    uint64_t r = 0x9e3779b97f4a7c15ull; auto roll = [&](uint64_t n) { r ^= r << 13; r ^= r >> 7; r ^= r << 17; return r % n; };
    const uint32_t odd[] = { 0, 1, 2, 3, 4, 6, 12, 16, 39, 40, 41, 51, 52, 56, 108, 124, 255, 256, 257, 0x7fffffff, 0x80000000, 0xffffffff, 0xfffffff0, 65536 }, depths[] = { 1, 4, 8, 16, 24, 32 }, sizes[] = { 40, 52, 56, 108, 124 }, hows[] = { 0, 3, 6 };
    size_t read = 0, all = 400000;
    for (size_t i = 0; i < all; i++) {
        Bytes x = made(sizes[roll(5)], 1 + (int)roll(9), (int)roll(2) ? 1 + (int)roll(9) : -1 - (int)roll(9), depths[roll(6)], hows[roll(3)], roll(3) ? roll(20) : 1024);
        for (size_t k = 40; k < x.size(); k++) x[k] = (uint8_t)roll(256);
        for (size_t k = roll(4); k--;) { size_t at = roll(14) * 4; if (at + 4 <= x.size()) w4(x, at, odd[roll(sizeof odd / sizeof *odd)]); }
        if (!roll(3)) x.resize(roll(x.size() + 1));
        uint8_t *own = (uint8_t *)malloc(x.size() ? x.size() : 1); if (x.size()) memcpy(own, x.data(), x.size());
        Pixels p; if (dib_read(own, x.size(), p)) { read++; unsigned sum = 0; for (size_t k = 0; k < (size_t)p.w * p.h * 4; k++) sum += p.px[k]; volatile unsigned keep = sum; (void)keep; free(p.px); }
        free(own);
    }
    // Neither all refused nor all taken: both ways were gone.
    if (read < all / 20 || read > all * 19 / 20) { printf("not ok: %zu of %zu were read\n", read, all); bad++; }
    if (!bad) printf("ok: %zu of %zu odd pictures could be read, and none past its end\n", read, all);
    return bad != 0;
}
