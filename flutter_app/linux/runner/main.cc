#include "my_application.h"

int main(int argc, char** argv) {
  const gint64 deadline = g_get_monotonic_time() + 30 * G_TIME_SPAN_SECOND;
  gulong pause_ms = 50;
  for (;;) {
    {
      g_autoptr(MyApplication) app = my_application_new();
      const int status = g_application_run(G_APPLICATION(app), argc, argv);
      if (status != MAPRISMA_RETRY_LAUNCH) return status;
    }
    if (g_get_monotonic_time() >= deadline) {
      g_printerr("Maprisma is still closing. Please try again.\n");
      return MAPRISMA_RETRY_LAUNCH;
    }
    // A retry only presents the window. If the owner cancels its close or
    // another waiting process wins the name, don't hide that window again.
    int keep = 1;
    for (int i = 1; i < argc; ++i) {
      if (g_strcmp0(argv[i], "--toggle") != 0) argv[keep++] = argv[i];
    }
    argc = keep;
    argv[argc] = nullptr;
    g_usleep(pause_ms * G_TIME_SPAN_MILLISECOND);
    pause_ms = MIN(pause_ms * 2, 400UL);
  }
}
