#include <gdk/gdk.h>

#include "my_application.h"

int main(int argc, char** argv) {
  // Flutter's native Wayland surface renders at half size inside the window
  // on KDE Plasma (KWin), and does not follow window resizes. Prefer X11
  // (XWayland), which scales and resizes correctly, and fall back to Wayland
  // when X11 is unavailable. GDK_BACKEND=wayland still overrides this.
  gdk_set_allowed_backends("x11,wayland");

  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
