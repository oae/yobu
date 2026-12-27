"""Makes an image of a program that was linked by hand, and takes its digest: what `yobu plugin build` does, written a
second time from the description in docs/BUILD-CONTRACT.md, so that the two are checked against each other.
    image.py IN.elf OUT.img"""
import functools, struct, sys

PAGE = 16384


def pack(elf):
    cpu, = struct.unpack_from("<H", elf, 18)
    entry, at = struct.unpack_from("<QQ", elf, 24)
    parts = [struct.unpack_from("<IIQQQQQQ", elf, at + i * 56) for i in range(struct.unpack_from("<H", elf, 56)[0])]
    load = [p for p in parts if p[0] == 1]
    end = (max(p[3] + p[6] for p in load) + PAGE - 1) // PAGE * PAGE
    memory = bytearray(end)
    for _, _, from_, to, _, size, _, _ in load:
        memory[to:to + size] = elf[from_:from_ + size]
    code, = [p[3] for p in load if p[1] & 1]
    data = min(p[3] for p in load if p[1] & 2)
    tags, at = {}, next(p[3] for p in parts if p[0] == 2)
    while (tag := struct.unpack_from("<QQ", memory, at))[0]:
        tags[tag[0]] = tag[1]
        at += 16
    places = []
    for i in range(tags.get(8, 0) // 24):
        place, kind, value = struct.unpack_from("<QQQ", memory, tags[7] + i * 24)
        assert kind == {62: 8, 183: 1027}[cpu], f"a relocation of kind {kind}"
        struct.pack_into("<Q", memory, place, value)
        places.append(place)
    body = bytes(memory).rstrip(b"\0").ljust(data, b"\0")
    head = b"YPI2" + struct.pack(f"<7I{len(places)}I", cpu, entry, code, data, len(body), end, len(places), *places)
    return head.ljust(PAGE, b"\0") + body


IV = (0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A, 0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19)
MIX = (2, 6, 3, 10, 7, 0, 4, 13, 1, 11, 12, 5, 9, 14, 15, 8)
ROUND = ((0, 4, 8, 12), (1, 5, 9, 13), (2, 6, 10, 14), (3, 7, 11, 15), (0, 5, 10, 15), (1, 6, 11, 12), (2, 7, 8, 13), (3, 4, 9, 14))


def compress(value, words, counter, n, flags):
    s = [*value, *IV[:4], counter & 0xFFFFFFFF, counter >> 32, n, flags]
    for _ in range(7):
        for i, (a, b, c, d) in enumerate(ROUND):
            for word, right, then in ((words[2 * i], 16, 12), (words[2 * i + 1], 8, 7)):
                s[a] = (s[a] + s[b] + word) & 0xFFFFFFFF
                x = s[d] ^ s[a]
                s[d] = x >> right | x << 32 - right & 0xFFFFFFFF
                s[c] = (s[c] + s[d]) & 0xFFFFFFFF
                x = s[b] ^ s[c]
                s[b] = x >> then | x << 32 - then & 0xFFFFFFFF
        words = [words[i] for i in MIX]
    return [s[i] ^ s[i + 8] for i in range(8)]


@functools.cache
def tree(b, chunk, top):
    if len(b) > 1024:
        left = 1024
        while left * 2 < len(b):
            left *= 2
        return compress(IV, tree(b[:left], chunk, 0) + tree(b[left:], chunk + left // 1024, 0), 0, 64, 4 | top)
    value, last = IV, max(len(b) - 1, 0) // 64
    for i in range(last + 1):
        piece = b[i * 64:i * 64 + 64]
        value = compress(value, struct.unpack("<16I", piece.ljust(64, b"\0")), chunk, len(piece), (i == 0) | (2 | top if i == last else 0))
    return value


def digest(b):
    """BLAKE3 in 64 letters."""
    return struct.pack("<8I", *tree(b, 0, 8)).hex()


if __name__ == "__main__":
    with open(sys.argv[1], "rb") as elf, open(sys.argv[2], "wb") as image:
        image.write(pack(elf.read()))
