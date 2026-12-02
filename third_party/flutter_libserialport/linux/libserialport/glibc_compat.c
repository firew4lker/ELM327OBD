/*
 * See glibc_compat.h. With glibc >= 2.42 headers (numeric Bxxx values) the
 * wrappers translate to the classic Linux CBAUD codes and call the old symbol
 * versions, which every glibc provides. Otherwise they simply forward.
 */
#define _GNU_SOURCE
#include <termios.h>

int elm_cfsetispeed(struct termios *t, unsigned int speed);
int elm_cfsetospeed(struct termios *t, unsigned int speed);
unsigned int elm_cfgetispeed(const struct termios *t);
unsigned int elm_cfgetospeed(const struct termios *t);

#if defined(__linux__) && defined(__GLIBC__) && (B38400 == 38400U) && \
    (defined(__x86_64__) || defined(__aarch64__))

#if defined(__x86_64__)
#define ELM_OLD "GLIBC_2.2.5"
#else
#define ELM_OLD "GLIBC_2.17"
#endif

int elm_old_cfsetispeed(struct termios *t, speed_t s);
int elm_old_cfsetospeed(struct termios *t, speed_t s);
speed_t elm_old_cfgetispeed(const struct termios *t);
speed_t elm_old_cfgetospeed(const struct termios *t);
__asm__(".symver elm_old_cfsetispeed, cfsetispeed@" ELM_OLD);
__asm__(".symver elm_old_cfsetospeed, cfsetospeed@" ELM_OLD);
__asm__(".symver elm_old_cfgetispeed, cfgetispeed@" ELM_OLD);
__asm__(".symver elm_old_cfgetospeed, cfgetospeed@" ELM_OLD);

/* Numeric baud rate -> classic Linux CBAUD code (asm-generic/termbits.h). */
static const unsigned int codes[][2] = {
    {0, 0},           {50, 01},         {75, 02},         {110, 03},
    {134, 04},        {150, 05},        {200, 06},        {300, 07},
    {600, 010},       {1200, 011},      {1800, 012},      {2400, 013},
    {4800, 014},      {9600, 015},      {19200, 016},     {38400, 017},
    {57600, 010001},  {115200, 010002}, {230400, 010003}, {460800, 010004},
    {500000, 010005}, {576000, 010006}, {921600, 010007}, {1000000, 010010},
    {1152000, 010011}, {1500000, 010012}, {2000000, 010013}, {2500000, 010014},
    {3000000, 010015}, {3500000, 010016}, {4000000, 010017},
};
#define NCODES (sizeof codes / sizeof codes[0])

static speed_t to_code(unsigned int s) {
  for (unsigned int i = 0; i < NCODES; i++)
    if (codes[i][0] == s) return codes[i][1];
  return (speed_t)-1; /* non-standard rate: the old call rejects it */
}

static unsigned int from_code(speed_t c) {
  for (unsigned int i = 0; i < NCODES; i++)
    if (codes[i][1] == c) return codes[i][0];
  return c;
}

int elm_cfsetispeed(struct termios *t, unsigned int s) { return elm_old_cfsetispeed(t, to_code(s)); }
int elm_cfsetospeed(struct termios *t, unsigned int s) { return elm_old_cfsetospeed(t, to_code(s)); }
unsigned int elm_cfgetispeed(const struct termios *t) { return from_code(elm_old_cfgetispeed(t)); }
unsigned int elm_cfgetospeed(const struct termios *t) { return from_code(elm_old_cfgetospeed(t)); }

#else

int elm_cfsetispeed(struct termios *t, unsigned int s) { return cfsetispeed(t, s); }
int elm_cfsetospeed(struct termios *t, unsigned int s) { return cfsetospeed(t, s); }
unsigned int elm_cfgetispeed(const struct termios *t) { return cfgetispeed(t); }
unsigned int elm_cfgetospeed(const struct termios *t) { return cfgetospeed(t); }

#endif
