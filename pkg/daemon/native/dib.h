// The pictures of Windows as they lie on the clipboard (a DIB): a header, perhaps colours, and rows of pixels. Any program can have
// put it there, so nothing in it is believed: every number is checked against what is there before a pixel is read. Has nothing of
// Windows in it, so that it is tried on every system (`scripts/dib-test.sh`).
#pragma once
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

/// `px`: from the highest row down, four bytes a pixel, blue first. `clear`: the fourth says how solid it is; else it is 255.
struct Pixels { uint32_t w, h; bool clear; uint8_t *px; };

static inline uint32_t dib_32(const uint8_t *b) { return b[0] | b[1] << 8 | b[2] << 16 | (uint32_t)b[3] << 24; }
/// One colour of a pixel, by the bits that it has in it.
struct DibPart { uint32_t mask; int down; uint32_t most; };
static inline DibPart dib_part(uint32_t mask) { DibPart p = { mask, 0, 0 }; if (mask) { while (!(mask >> p.down & 1)) p.down++; p.most = mask >> p.down; } return p; }
static inline uint8_t dib_of_part(uint32_t v, const DibPart &p) { return p.most ? (uint8_t)(((uint64_t)((v & p.mask) >> p.down) * 255 + p.most / 2) / p.most) : 0; }

/// The pixels of a DIB of `n` bytes; false when it is none, is packed, or says that it has more than is there. `out.px` is the caller's.
static inline bool dib_read(const uint8_t *b, size_t n, Pixels &out) {
    enum : uint32_t { PLAIN = 0, FIELDS = 3, FIELDS_AND_CLEAR = 6 };
    out = {}; if (n < 40) return false;
    uint32_t size = dib_32(b), how = dib_32(b + 16), used = dib_32(b + 32); int32_t w = (int32_t)dib_32(b + 4), h = (int32_t)dib_32(b + 8); uint32_t bits = b[14] | b[15] << 8;
    if (size < 40 || size > n || w <= 0 || !h || h == INT32_MIN) return false;
    bool down = h < 0; uint64_t rows = down ? -(int64_t)h : h; if ((uint64_t)w * rows > 1u << 27) return false;
    if (bits != 1 && bits != 4 && bits != 8 && bits != 16 && bits != 24 && bits != 32) return false;
    bool fields = how == FIELDS || how == FIELDS_AND_CLEAR; if ((how != PLAIN && !fields) || (fields && bits != 16 && bits != 32)) return false;
    uint64_t at = size, stride = ((uint64_t)w * bits + 31) / 32 * 4, need = stride * rows;
    uint32_t red = bits == 16 ? 0x7c00 : 0xff0000, green = bits == 16 ? 0x3e0 : 0xff00, blue = bits == 16 ? 0x1f : 0xff, solid = 0;
    if (fields) {
        // They stand behind the oldest header, and in the later ones at the same place.
        uint32_t with = how == FIELDS_AND_CLEAR ? 16 : 12; if (size == 40) at += with;
        if (n < 40 + (uint64_t)with) return false;
        if (size == 40 || size >= 52) { red = dib_32(b + 40); green = dib_32(b + 44); blue = dib_32(b + 48); }
        // Where Windows itself makes the latest header of an older picture, it leaves them behind it as well.
        if (size >= 52 && at + 12 + need <= n && !memcmp(b + size, b + 40, 12)) at += 12;
        if (size == 40 ? how == FIELDS_AND_CLEAR : size >= 56) solid = dib_32(b + 52);
    }
    const uint8_t *colours = nullptr; uint32_t many = 0;
    if (bits <= 8) {
        many = used ? used : 1u << bits; if (many > 256) return false;
        if (at + many * 4ull > n) return false;
        colours = b + at; at += many * 4ull;
    } else if (used && used <= 256 && at + used * 4ull + need <= n) at += used * 4ull;
    if (at + need > n) return false;
    uint8_t *px = (uint8_t *)malloc((size_t)(w * rows * 4)); if (!px) return false;
    const DibPart r = dib_part(red), g = dib_part(green), bl = dib_part(blue), a = dib_part(solid);
    const bool usual = bits == 32 && red == 0xff0000 && green == 0xff00 && blue == 0xff && (!solid || solid == 0xff000000); bool any = false;
    for (uint64_t y = 0; y < rows; y++) {
        const uint8_t *from = b + at + (down ? y : rows - 1 - y) * stride; uint8_t *to = px + y * w * 4;
        for (int32_t x = 0; x < w; x++, to += 4) {
            if (bits <= 8) {
                uint32_t i = from[(uint64_t)x * bits / 8] >> (8 - bits - (uint64_t)x * bits % 8) & ((1u << bits) - 1);
                if (i < many) memcpy(to, colours + i * 4, 3); else memset(to, 0, 3);
                to[3] = 255;
            } else if (bits == 24) { memcpy(to, from + (uint64_t)x * 3, 3); to[3] = 255; }
            else if (usual) { memcpy(to, from + (uint64_t)x * 4, 4); if (!solid) to[3] = 255; else any |= to[3] != 0; }
            else {
                uint32_t v = bits == 16 ? from[x * 2ull] | from[x * 2ull + 1] << 8 : dib_32(from + x * 4ull);
                to[0] = dib_of_part(v, bl); to[1] = dib_of_part(v, g); to[2] = dib_of_part(v, r); to[3] = solid ? dib_of_part(v, a) : 255; any |= solid && to[3];
            }
        }
    }
    // Many say that there is such a part and leave it at zero everywhere: then the picture is solid, not invisible.
    if (solid && !any) for (uint64_t i = 3; i < w * rows * 4; i += 4) px[i] = 255;
    out.w = (uint32_t)w; out.h = (uint32_t)rows; out.clear = solid && any; out.px = px; return true;
}
