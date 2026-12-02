/*
 * Portability shim for building libserialport against glibc >= 2.42.
 *
 * glibc 2.42 made speed_t "sane" (B38400 == 38400) and added new symbol
 * versions of cfsetispeed/cfsetospeed/cfgetispeed/cfgetospeed (GLIBC_2.42).
 * A library linked against them refuses to load on older systems (Ubuntu
 * 24.04, Debian 12, Fedora 41...).
 *
 * This header is force-included into serialport.c only (see CMakeLists.txt)
 * and just renames the four calls; glibc_compat.c implements them. It must
 * not include system headers: serialport.c sets feature macros first.
 */
#ifndef ELM327OBD_GLIBC_COMPAT_H
#define ELM327OBD_GLIBC_COMPAT_H

struct termios;
int elm_cfsetispeed(struct termios *t, unsigned int speed);
int elm_cfsetospeed(struct termios *t, unsigned int speed);
unsigned int elm_cfgetispeed(const struct termios *t);
unsigned int elm_cfgetospeed(const struct termios *t);

#define cfsetispeed elm_cfsetispeed
#define cfsetospeed elm_cfsetospeed
#define cfgetispeed elm_cfgetispeed
#define cfgetospeed elm_cfgetospeed

#endif
