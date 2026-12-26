// The memory of yobu-plug alone: random work on 4,000 blocks, each one filled and looked at, then everything given back.
// scripts/e2e/plug.py runs it.
#define malloc(n) its_malloc(n)
#define calloc(c, n) its_calloc(c, n)
#define realloc(p, n) its_realloc(p, n)
#define free(p) its_free(p)
#define malloc_usable_size its_size
#define posix_memalign its_memalign
#define dlsym its_dlsym
#define main its_main
#include "../../pkg/plug/native/host.c"
#undef malloc
#undef calloc
#undef realloc
#undef free
#undef main
#include <stdio.h>
#include <stdlib.h>

int plug_work(void) { return 1; }

#define BLOCKS 4000
static unsigned char *block[BLOCKS];
static uint32_t length[BLOCKS];

static void need(int good, const char *what) {
	if (good) return;
	fprintf(stderr, "the memory of yobu-plug: %s\n", what);
	exit(1);
}
static void fill(int k, uint32_t n) {
	length[k] = n;
	for (uint32_t i = 0; i < n; i++) block[k][i] = (unsigned char)(k + i);
}
static void look(int k, uint32_t n) {
	for (uint32_t i = 0; i < n; i++) if (block[k][i] != (unsigned char)(k + i)) need(0, "a block has another one's bytes");
}

// Sizes join up, no two free blocks lie side by side, and what is counted is what is there.
static void walk(void) {
	uint32_t sum = 0, prev = UINT32_MAX, was_free = 0;
	Blk *b = (Blk *)arena;
	for (; b->size; b = after(b)) {
		need(b->prev == prev && !(was_free && b->free), "the chain is broken");
		if (!b->free) sum += b->size + HEAD;
		prev = b->size;
		was_free = b->free;
	}
	need((char *)b == arena + ARENA - HEAD && b->prev == prev && sum == used && used <= most, "the count is wrong");
}

int main(void) {
	need(!take_memory(), "there is none");
	srand(1);
	for (int step = 0; step < 400000; step++) {
		int k = rand() % BLOCKS;
		uint32_t n = (uint32_t)(rand() % (rand() % 50 ? rand() % 9 ? 700 : 9000 : 300000));
		if (block[k]) look(k, length[k]);
		if (!block[k]) block[k] = rand() % 4 ? its_malloc(n) : its_calloc(n, 1);
		else if (rand() % 2) {
			its_free(block[k]);
			block[k] = NULL;
			continue;
		} else {
			block[k] = its_realloc(block[k], n);
			look(k, length[k] < n ? length[k] : n);
		}
		need((uintptr_t)block[k] % 16 == 0 && its_size(block[k]) >= n, "a block is too small");
		fill(k, n);
		if (step % 10000 == 0) walk();
	}
	walk();
	for (int k = 0; k < BLOCKS; k++) its_free(block[k]);
	need(used == 0 && ((Blk *)arena)->free && ((Blk *)arena)->size == ARENA - 2 * HEAD, "something is left");
	unsigned char *zero = its_calloc(1000, 1000);
	for (int i = 0; i < 1000000; i++) need(!zero[i], "calloc gives old bytes");
	return 0;
}
