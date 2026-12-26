// What the engine gets in place of chance, a clock, a time zone and new code. C, so that the compiler holds it against
// the engine's own header; everything else said to the engine is in work.blood.
#include <stddef.h>
#include <string.h>
#include "quickjs.h"

_Static_assert(sizeof(JSValue) == 16 && offsetof(JSValue, tag) == 8 && sizeof(JSPropertyEnum) == 8, "work.blood takes them to be like this");

static int no_chance(void *o, uint8_t *b, size_t n) { (void)o; memset(b, 0x5a, n); return 0; }
static int64_t no_clock(void *o) { (void)o; return 0; }
static int no_zone(void *o, int64_t t) { (void)o; (void)t; return 0; }
static int no_code(JSContext *c, const JSCompileInfo *i, void *o) { (void)i; (void)o; JS_ThrowTypeError(c, "no new code"); return -1; }

JSRuntime *plug_engine(void) {
    const JSRuntimeOptions o = {
        .version = JS_RUNTIME_OPTIONS_VERSION, .random_bytes = no_chance,
        .realtime_clock = no_clock, .monotonic_clock = no_clock, .timezone_offset = no_zone,
    };
    JSRuntime *r = JS_NewRuntime3(&o);
    if (r) JS_SetMaxStackSize(r, 0);   // no error that a plugin could catch: the memory below the stack is the limit
    return r;
}

void plug_no_new_code(JSRuntime *r) {
    const JSDynamicCodeHooks h = { .ensure_can_compile = no_code };
    JS_SetDynamicCodeHooks(r, &h, NULL);
}
