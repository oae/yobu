// A Wayland compositor with a clipboard, a keyboard nobody types on, and nothing else: no window, no output, no GPU.
// Only for scripts/e2e.sh.
#include <stdlib.h>
#include <wayland-server-core.h>
#include <wlr/backend/headless.h>
#include <wlr/interfaces/wlr_keyboard.h>
#include <wlr/types/wlr_data_device.h>
#include <wlr/types/wlr_ext_data_control_v1.h>
#include <wlr/types/wlr_seat.h>

static struct wlr_seat *seat;

static void on_selection(struct wl_listener *listener, void *data) {
	struct wlr_seat_request_set_selection_event *event = data;
	wlr_seat_set_selection(seat, event->source, event->serial);
}

int main(int argc, char **argv) {
	struct wl_display *display = wl_display_create();
	struct wlr_backend *backend = wlr_headless_backend_create(wl_display_get_event_loop(display));
	seat = wlr_seat_create(display, "seat0");
	struct wl_listener listener = {.notify = on_selection};
	wl_signal_add(&seat->events.request_set_selection, &listener);
	// Its layouts are those of XKB_DEFAULT_LAYOUT and XKB_DEFAULT_VARIANT.
	static const struct wlr_keyboard_impl plain = {.name = "made-up"};
	static struct wlr_keyboard keyboard;
	wlr_keyboard_init(&keyboard, &plain, "made-up");
	wlr_keyboard_set_keymap(&keyboard, xkb_keymap_new_from_names(xkb_context_new(0), NULL, 0));
	wlr_seat_set_keyboard(seat, &keyboard);
	wlr_seat_set_capabilities(seat, WL_SEAT_CAPABILITY_KEYBOARD);
	wlr_data_device_manager_create(display);
	wlr_ext_data_control_manager_v1_create(display, 1);
	if (argc != 2 || wl_display_add_socket(display, argv[1]) || !wlr_backend_start(backend)) return 1;
	wl_display_run(display);
	return 0;
}
