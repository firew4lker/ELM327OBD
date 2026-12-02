# Vendored flutter_libserialport 0.6.0

Copy of https://pub.dev/packages/flutter_libserialport 0.6.0 (MIT, see LICENSE)
with the Android platform removed. Its Android build file uses `jcenter()`,
which current Gradle no longer has, so it broke the Android build. The app
only uses it on Linux, Windows and macOS; Android uses `usb_serial`.

Used through `dependency_overrides` in the app's pubspec.yaml. Drop this copy
once upstream fixes the Android build.

Second change: `linux/libserialport/glibc_compat.h` (force-included). Built
against glibc >= 2.42 the library would require glibc 2.42 at run time (new
cfsetispeed & co. symbol versions); the shim maps to the classic versions so
the Linux build runs on older distributions too.
