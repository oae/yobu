// What the daemon (pkg/daemon/native/wall.cpp) and yobu-plug.exe (windows.c) know of each other, on Windows.
#pragma once
#include <stdint.h>

#define PLUG_PAGE 16384u             // of an image
#define PLUG_ANSWER_MOST 4000000u
#define PLUG_HOLE (64u << 20)        // nothing below the stack: more than any single frame of a plugin
#define PLUG_STACK (4u << 20)
#define PLUG_QUESTION_MOST (1u << 20)
#define PLUG_ANSWER (4096 + PLUG_QUESTION_MOST)          // where the answer goes
#define PLUG_TALK (PLUG_ANSWER + PLUG_ANSWER_MOST)
#define PLUG_ROOM (128u << 20)

// How far it is. Each writes only what comes next; the plugin's process can write anything here, but nobody reads it before that is gone.
enum { PLUG_BORN, PLUG_WALLED, PLUG_GO, PLUG_SAID, PLUG_FAILED };

// The memory that both have: this, on its first page, then the question, then from PLUG_ANSWER on the answer.
struct plug_talk {
    volatile uint32_t state;
    uint32_t kind, n;                // the answer: 'T', 'E', 'F', and how long it is
    uint32_t name, text;             // the question: so many bytes that say what to do, and to do it with
    uint32_t image;                  // the size of the piece with the image
    uint64_t handle;                 // and the number of its handle in the plugin's process, which gets it when its turn comes
};
