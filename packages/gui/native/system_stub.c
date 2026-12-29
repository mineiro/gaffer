// Linux / headless defaults. Accent is unavailable (-1) so the studio falls back to
// crisp Apple Studio Blue; native macOS menu/status-bar hooks are safe no-ops.
#include <stdint.h>

int32_t gaffer_sys_accent(void) { return -1; }
int32_t gaffer_sys_dark(void) { return 1; }
int32_t gaffer_sys_reduce_motion(void) { return 0; }
void gaffer_sys_menu_install(void) {}
void gaffer_sys_menu_sync(
    const uint8_t *status_utf8,
    uint64_t status_len,
    const uint8_t *cues_nl_utf8,
    uint64_t cues_len,
    int32_t active_cue_idx,
    int32_t flags
) {
    (void)status_utf8;
    (void)status_len;
    (void)cues_nl_utf8;
    (void)cues_len;
    (void)active_cue_idx;
    (void)flags;
}
int32_t gaffer_sys_poll_action(void) { return 0; }
int32_t gaffer_sys_take_prefs_dirty(void) { return 0; }
int32_t gaffer_sys_login_state(void) { return 0; }
int32_t gaffer_sys_login_set(int32_t on) { (void)on; return 0; }
void gaffer_sys_show_about(void) {}
void gaffer_sys_show_main(void) {}
void gaffer_sys_menu_teardown(void) {}
