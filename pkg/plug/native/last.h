// What the program, its last page and an image know of each other.
#include <stddef.h>
#include <stdint.h>
#include <linux/filter.h>

#define ANSWER_MOST 4000000u         // what a click may answer
#define QUESTION_ROOM (128u << 10)   // the two shared pieces of an awake plugin; pkg/looks/awake.blood has them, too
#define ANSWER_ROOM (64u << 10)
#define HOLE (64ul << 20)            // nothing below the stack: more than any single frame of a plugin
#define STACK (4ul << 20)            // at its lower end is that of the handler

// The exit codes that are not the image's own.
#define NO_WALL 9
#define CHANGED 8                    // the file is not the one that was allowed
#define WRONG_CPU 7                  // this processor lacks something that images are built for
#define SILENT 1                     // no answer, or a crash

// Door 1, all that an image has of the world. It is called as `door(begin, in, name, n)`: at `in` lie the `name` bytes
// that say what to do, then `n` bytes to do it with. It says one answer. To come back without one is a failure.
struct begin {
    uint8_t *room;                   // memory of its own, all zero
    size_t size;
    void (*say)(const struct begin *, uint32_t kind, const uint8_t *, size_t);      // 'T' a text, 'F' "I cannot"
    void (*quit)(int);               // does not come back
};
typedef void door(const struct begin *, const uint8_t *in, size_t name, size_t n);

struct piece { uintptr_t at; size_t n; };

// What last() needs. It lies on the plugin's own stack, because everything else is gone by then.
struct plan {
    struct begin begin;              // first, so that `say` finds the rest
    door *image;                     // its first instruction, NULL for a plugin.json; `enter` knows that it is here
    door *door;                      // what is called: `enter`, or the reader of a plugin.json
    const uint8_t *question;         // the shared pieces, NULL for a plugin that is asked once
    uint8_t *answer;
    uint32_t said;
    uint32_t pieces;
    struct piece gone[5];            // what is given back; 0 bytes: up to the last address there is
    struct sock_fprog wall;
    struct sock_filter rules[16];
};
_Noreturn void last(struct plan *);
void died(int);                      // for the signals of a crash
door enter;                          // calls the image
extern const char __start_lastpage[], __stop_lastpage[];   // the linker's: from where to where last.c lies
