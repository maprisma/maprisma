// The bar icon's toggle (maprisma --toggle), as a decision the tests can run
// (flutter_app/test/runner_toggle_test.dart compiles this header).
#ifndef MAPRISMA_TOGGLE_RULE_H_
#define MAPRISMA_TOGGLE_RULE_H_

#include <gio/gio.h>

// Retry only transient registration failures, never permission or policy errors.
static inline gboolean maprisma_owner_left(const GError* error) {
  return g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_UNKNOWN_METHOD) ||
         g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_UNKNOWN_OBJECT) ||
         g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_UNKNOWN_INTERFACE) ||
         g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_SERVICE_UNKNOWN) ||
         g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_NAME_HAS_NO_OWNER) ||
         g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_NO_REPLY);
}

typedef enum { MAPRISMA_TOGGLE_HIDE, MAPRISMA_TOGGLE_SHOW, MAPRISMA_TOGGLE_STAY } MaprismaToggle;

// A shown window hides, focused or not (on COSMIC the panel click takes the
// focus first, and a window behind others counts as shown: the family's
// rule). A hidden one is shown, unless it hid by itself less than 600 ms ago
// (a popup that closed on that same click elsewhere); [hidden_at] 0 = not.
static inline MaprismaToggle maprisma_toggle_step(gboolean visible, gint64 hidden_at, gint64 now) {
  if (visible) return MAPRISMA_TOGGLE_HIDE;
  if (hidden_at != 0 && now - hidden_at < 600 * G_TIME_SPAN_MILLISECOND) return MAPRISMA_TOGGLE_STAY;
  return MAPRISMA_TOGGLE_SHOW;
}

#endif  // MAPRISMA_TOGGLE_RULE_H_
