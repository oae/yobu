// A compositor without a screen that shows one window, the nested Hyprland: Hyprland needs another compositor or a real
// screen to start on, and draws on the GPU this one names. Only for scripts/figures.sh.
#include <stdlib.h>
#include <unistd.h>
#include <wayland-server-core.h>
#include <wlr/backend/headless.h>
#include <wlr/render/allocator.h>
#include <wlr/render/wlr_renderer.h>
#include <wlr/types/wlr_compositor.h>
#include <wlr/types/wlr_output.h>
#include <wlr/types/wlr_scene.h>
#include <wlr/types/wlr_seat.h>
#include <wlr/types/wlr_subcompositor.h>
#include <wlr/types/wlr_xdg_shell.h>

static struct wlr_scene *scene;
static struct wlr_scene_output *view;
static struct wlr_xdg_toplevel *window;

static void on_frame(struct wl_listener *listener, void *data) {
	struct timespec now;
	wlr_scene_output_commit(view, NULL);
	clock_gettime(CLOCK_MONOTONIC, &now);
	wlr_scene_output_send_frame_done(view, &now);
}

static void on_commit(struct wl_listener *listener, void *data) {
	if (window->base->initial_commit) wlr_xdg_toplevel_set_size(window, 1920, 1080);
}

static void on_window(struct wl_listener *listener, void *data) {
	static struct wl_listener commit = {.notify = on_commit};
	if (window) return;
	window = data;
	wlr_scene_xdg_surface_create(&scene->tree, window->base);
	wl_signal_add(&window->base->surface->events.commit, &commit);
}

// Keeps the GPU awake: some drop their clock to a tenth when there is little to do, and how far it has dropped would
// decide how long an opening takes. A new program that draws brings it back up for a few seconds.
static int keep_awake(struct wl_event_loop *loop) {
	for (;;) {
		struct wlr_backend *backend = wlr_headless_backend_create(loop);
		struct wlr_renderer *renderer = wlr_renderer_autocreate(backend);
		if (!renderer) return 1;
		usleep(1500000);
		wlr_renderer_destroy(renderer);
		wlr_backend_destroy(backend);
	}
}

int main(int argc, char **argv) {
	struct wl_display *display = wl_display_create();
	if (argc == 1) return keep_awake(wl_display_get_event_loop(display));
	struct wlr_backend *backend = wlr_headless_backend_create(wl_display_get_event_loop(display));
	struct wlr_renderer *renderer = wlr_renderer_autocreate(backend);
	struct wlr_allocator *allocator = renderer ? wlr_allocator_autocreate(backend, renderer) : NULL;
	if (argc != 2 || !allocator || !wlr_renderer_init_wl_display(renderer, display)) return 1;
	wlr_compositor_create(display, 6, renderer);
	wlr_subcompositor_create(display);
	wlr_seat_create(display, "seat0");
	scene = wlr_scene_create();
	struct wl_listener window_ = {.notify = on_window}, frame = {.notify = on_frame};
	wl_signal_add(&wlr_xdg_shell_create(display, 6)->events.new_toplevel, &window_);
	if (wl_display_add_socket(display, argv[1]) || !wlr_backend_start(backend)) return 1;
	struct wlr_output *output = wlr_headless_add_output(backend, 1920, 1080);
	struct wlr_output_state state;
	wlr_output_init_render(output, allocator, renderer);
	view = wlr_scene_output_create(scene, output);
	wl_signal_add(&output->events.frame, &frame);
	wlr_output_state_init(&state);
	wlr_output_state_set_enabled(&state, true);
	if (!wlr_output_commit_state(output, &state)) return 1;
	wl_display_run(display);
	return 0;
}
