// What a plugin's process may ask of macOS: to read, to write, to end, and to give memory back. pkg/plug/native/mac.c says why. The daemon
// makes of it what the kernel understands, once, because that takes some milliseconds (desk.mm), and hands it over as RULES=, in hex.
// Do not add `syscall-mig`: its calls go through one of Mach's, which are refused already, and with it a crash takes a second to end.
#pragma once
#include <stddef.h>
#define YOBU_RULES "(version 1)(deny default (with no-log))" \
    "(deny syscall-unix (with no-log))(allow syscall-unix (syscall-number SYS_read SYS_write SYS_exit SYS_munmap))" \
    "(deny syscall-mach (with no-log))"
// Of /usr/lib/libsandbox.dylib, which has no header. Browsers put their own processes behind a wall with the same two.
struct yobu_rules { char *name; unsigned char *bytes; size_t n; };
