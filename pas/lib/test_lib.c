/* libpta's test (synthetic data only): arguments checked, round trips when
   the model takes the data, stored .pta files read, damaged and cut ones
   refused, four threads at once, no signal handlers installed, and on Linux
   no memory. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "pta.h"
#ifndef _WIN32
#include <pthread.h>
#include <signal.h>
#include <unistd.h>
#endif
#ifdef __linux__
#include <sys/resource.h>
#include <sys/wait.h>
#endif

static int fails, checks;
static void check(int ok, const char *what) {
  checks++;
  if (!ok) { fails++; printf("FAIL: %s\n", what); }
}

static unsigned char *blocks(size_t n) {
  unsigned char *p = calloc(1, n ? n : 1);
  if (!p) exit(1);
  for (size_t i = 0; i < n; i += 16) p[i] = 0x40;
  return p;
}

/* blocks of every mode (the reserved one too) from a small pool, so that the
   model codes all its fields and still finds something to predict */
static unsigned char *mixed_blocks(size_t n) {
  unsigned char pool[9][16], *p = blocks(n);
  uint32_t x = 2463534242u;
  for (int m = 0; m < 9; m++) {
    for (int k = 0; k < 16; k++) {
      x ^= x << 13; x ^= x >> 17; x ^= x << 5;
      pool[m][k] = (unsigned char)(x >> 11);
    }
    pool[m][0] = m == 8 ? 0 : (unsigned char)((pool[m][0] & ~((2 << m) - 1)) | (1 << m));
  }
  for (size_t i = 0; i < n / 16; i++) {
    memcpy(p + i * 16, pool[(i / 5) % 9], 16);
    if (!(i & 3)) p[i * 16 + 15] = (unsigned char)(i >> 2);
  }
  return p;
}

/* one round trip; 1 if the data was taken */
static int trip(const pta_texture *t, size_t count, const unsigned char *d, size_t n, int threads) {
  void *z = NULL, *back = NULL;
  size_t zn = 0, bn = 0, cnt = 0;
  uint64_t orig = 0;
  pta_texture *list = NULL;
  int r = pta_compress_many(t, count, d, n, &z, &zn, 0, threads);
  if (r == PTA_E_NOT_TAKEN) { check(!z && !zn, "not taken returns nothing"); return 0; }
  check(r == PTA_OK && z && zn < n, "compress");
  if (r != PTA_OK) return 0;
  check(pta_list(z, zn, &orig, &list, &cnt) == PTA_OK && orig == n && cnt == count &&
        !memcmp(list, t, count * sizeof *t), "list");
  pta_free(list);
  check(pta_decompress(z, zn, &back, &bn, 0, threads) == PTA_OK && bn == n && !memcmp(back, d, n), "decompress");
  pta_free(back);
  check(pta_decompress(z, zn, &back, &bn, n - 1, 1) == PTA_E_MEMORY && !back && !bn, "max_size");
  for (size_t i = 0; i < zn; i += 1 + zn / 500) {
    int e = pta_decompress(z, i, &back, &bn, 0, 1);
    check(e != PTA_OK && e != PTA_E_INTERNAL && !back, "cut");
    unsigned char *q = malloc(zn);
    memcpy(q, z, zn);
    q[i] ^= 0x55;
    e = pta_decompress(q, zn, &back, &bn, 1 << 26, 2);
    check(e != PTA_E_INTERNAL && (e != PTA_OK || (bn == n && !memcmp(back, d, n))), "damaged");
    pta_free(back);
    free(q);
  }
  pta_free(z);
  return 1;
}

#ifndef _WIN32
static void *worker(void *arg) {
  pta_texture t = {PTA_BC7, 128, 128, 8};
  size_t n = pta_data_size(&t);
  unsigned char *d = blocks(n);
  for (int i = 0; i < 20; i++) {
    void *z = NULL, *back = NULL;
    size_t zn = 0, bn = 0;
    int r = pta_compress(&t, d, n, &z, &zn, 0, 2);
    if (r == PTA_OK) {
      if (pta_decompress(z, zn, &back, &bn, 0, 2) != PTA_OK || bn != n || memcmp(back, d, n)) *(int *)arg = 1;
    } else if (r != PTA_E_NOT_TAKEN) *(int *)arg = 1;
    pta_free(z);
    pta_free(back);
  }
  free(d);
  return NULL;
}
#endif

#ifdef __linux__
/* calls of several threads, several at once, with `extra` bytes of address
   space to spare: each returns OK or PTA_E_MEMORY, the process lives, and
   the library works again afterwards. In a child of its own. */
typedef struct { const pta_texture *t; size_t count; const unsigned char *d; size_t n; const void *z; size_t zn;
                 int decompress, bad; } low_t;

static void *low_call(void *p) {
  low_t *a = p;
  for (int k = 0; k < 2; k++) {
    void *o = NULL;
    size_t on = 0;
    int r = a->decompress ? pta_decompress(a->z, a->zn, &o, &on, 0, 8)
                          : pta_compress_many(a->t, a->count, a->d, a->n, &o, &on, 0, 8);
    if (r != PTA_OK && r != PTA_E_MEMORY) a->bad = 1;
    if (r != PTA_OK && o) a->bad = 1;
    if (r == PTA_OK && a->decompress && (on != a->n || memcmp(o, a->d, on))) a->bad = 1;
    pta_free(o);
  }
  return NULL;
}

static void low_memory(void) {
  enum { TEX = 8 };
  pta_texture t[TEX];
  for (int i = 0; i < TEX; i++) t[i] = (pta_texture){PTA_BC7, 128, 128, 1};
  size_t n = TEX * pta_data_size(&t[0]);
  unsigned char *d = mixed_blocks(n);
  static const long extra_kb[] = {0, 500, 1000, 4000, 9000, 12000, 16000, 24000, 32000, 48000, 100000, 200000};
  for (int decompress = 0; decompress < 2; decompress++)
    for (size_t e = 0; e < sizeof extra_kb / sizeof *extra_kb; e++)
      for (int hosts = 1; hosts <= 4; hosts += 3)
        for (int warm = 0; warm < 2; warm++) {
          fflush(stdout);
          pid_t pid = fork();
          if (pid == 0) {
            alarm(120);
            void *z = NULL, *w = NULL;
            size_t zn = 0, wn = 0;
            if (decompress && pta_compress_many(t, TEX, d, n, &z, &zn, 0, 1) != PTA_OK) _exit(8);
            if (warm) {
              if (pta_compress(&t[0], d, pta_data_size(&t[0]), &w, &wn, 0, 1) != PTA_OK) _exit(7);
              pta_free(w);
            }
            low_t a[4];
            pthread_t th[4];
            pthread_attr_t at;
            pthread_attr_init(&at);
            pthread_attr_setstacksize(&at, 256 * 1024);
            for (int i = 0; i < hosts; i++) a[i] = (low_t){t, TEX, d, n, z, zn, decompress, 0};
            FILE *f = fopen("/proc/self/statm", "r");
            unsigned long pages = 0;
            if (!f || fscanf(f, "%lu", &pages) != 1) _exit(9);
            fclose(f);
            struct rlimit lim = {0, 0};
            getrlimit(RLIMIT_AS, &lim);
            rlim_t was = lim.rlim_cur;
            lim.rlim_cur = pages * sysconf(_SC_PAGESIZE) + extra_kb[e] * 1024 +
                           (hosts > 1 ? hosts * (256 + 64) * 1024 : 0);
            setrlimit(RLIMIT_AS, &lim);
            if (hosts == 1) low_call(&a[0]);
            else {
              int made = 0;
              while (made < hosts && !pthread_create(&th[made], &at, low_call, &a[made])) made++;
              for (int i = 0; i < made; i++) pthread_join(th[i], NULL);
            }
            lim.rlim_cur = was;
            setrlimit(RLIMIT_AS, &lim);
            for (int i = 0; i < hosts; i++)
              if (a[i].bad) _exit(3);
            void *o = NULL;
            size_t on = 0;
            if (pta_compress_many(t, TEX, d, n, &o, &on, 0, 8) != PTA_OK) _exit(4);
            _exit(0);
          }
          int status = 0;
          waitpid(pid, &status, 0);
          int good = WIFEXITED(status) && WEXITSTATUS(status) == 0;
          check(good, "little memory: an error code, and the process goes on");
          if (!good)
            printf("  %s extra %ld KB, %d host thread(s), warm %d: status %x\n",
                   decompress ? "decompress" : "compress", extra_kb[e], hosts, warm, status);
        }
  free(d);
}

/* a "Vm...:" line of /proc/self/status, in bytes; 0 if not there */
static uint64_t vm_bytes(const char *key) {
  FILE *f = fopen("/proc/self/status", "r");
  if (!f) return 0;
  char line[256];
  unsigned long long kb = 0;
  while (fgets(line, sizeof line, f))
    if (!strncmp(line, key, strlen(key))) sscanf(line + strlen(key), "%llu", &kb);
  fclose(f);
  return kb * 1024;
}

/* compressing takes no more than pta_memory says. The data: a little of it
   random and the rest the same, so that the .pta is a few KiB, small enough
   to be placed beside a workspace in the runtime's heap (0.0.1 then took a
   second workspace to verify). In a child, where nothing has run before; not
   checked where the peak cannot be reset */
static void memory_figure(void) {
  pta_texture t = {PTA_BC3, 1024, 512, 1};
  size_t n = pta_data_size(&t);
  unsigned char *d = blocks(n);
  uint32_t x = 2463534242u;
  for (size_t i = 0; i < n / 500; i++) {
    x ^= x << 13; x ^= x >> 17; x ^= x << 5;
    d[i] = (unsigned char)(x >> 11);
  }
  fflush(stdout);
  pid_t pid = fork();
  if (pid == 0) {
    uint64_t figure = pta_memory(&t, 1, 0, 1, 1);
    FILE *f = fopen("/proc/self/clear_refs", "w");
    if (!f || fputs("5", f) < 0 || fclose(f)) _exit(0);
    uint64_t before = vm_bytes("VmRSS:");
    void *z = NULL;
    size_t zn = 0;
    if (pta_compress(&t, d, n, &z, &zn, 0, 1) != PTA_OK) _exit(3);
    uint64_t peak = vm_bytes("VmHWM:");
    /* 2 MiB for code and stack pages first touched here */
    if (before && peak > before + figure + zn + (2 << 20)) {
      printf("  peak %llu bytes, pta_memory %llu\n", (unsigned long long)(peak - before - zn),
             (unsigned long long)figure);
      fflush(stdout);
      _exit(4);
    }
    _exit(0);
  }
  int status = 0;
  waitpid(pid, &status, 0);
  check(WIFEXITED(status) && WEXITSTATUS(status) == 0, "compress takes no more than pta_memory says");
  free(d);
}
#endif

int main(int argc, char **argv) {
  (void)argc;
  (void)argv;
#ifndef _WIN32
  int sigs[] = {SIGSEGV, SIGFPE, SIGBUS, SIGILL, SIGINT, SIGTERM};
  /* a parent may hand down ignored signals (a shell's background job ignores
     SIGINT): start again with the defaults, so that what is seen below is
     what loading the library did */
  if (!getenv("PTA_TEST_SIGNALS_RESET")) {
    for (int i = 0; i < 6; i++) signal(sigs[i], SIG_DFL);
    setenv("PTA_TEST_SIGNALS_RESET", "1", 1);
#ifdef __linux__
    execv("/proc/self/exe", argv);
#else
    execvp(argv[0], argv);
#endif
    perror("test_lib: cannot start again");
    return 1;
  }
  for (int i = 0; i < 6; i++) {
    struct sigaction sa;
    sigaction(sigs[i], NULL, &sa);
    check(sa.sa_handler == SIG_DFL, "no signal handler installed by the library");
  }
#endif
  printf("%s\n", pta_version());
  pta_texture t = {PTA_BC7, 64, 64, 7}, bad;
  size_t n = pta_data_size(&t);
  check(n == 5488, "data_size");
  unsigned char *d = blocks(n);
  void *z = (void *)1;
  size_t zn = 1;
  check(pta_compress(NULL, d, n, &z, &zn, 0, 1) == PTA_E_ARG && !z && !zn, "null texture");
  check(pta_compress(&t, NULL, n, &z, &zn, 0, 1) == PTA_E_ARG, "null data");
  check(pta_compress(&t, d, n, NULL, &zn, 0, 1) == PTA_E_ARG, "null out");
  check(pta_compress(&t, d, n - 1, &z, &zn, 0, 1) == PTA_E_ARG, "wrong size");
  check(pta_compress_many(&t, 0, d, n, &z, &zn, 0, 1) == PTA_E_ARG, "count 0");
  bad = t; bad.width = 0; check(!pta_data_size(&bad) && pta_compress(&bad, d, n, &z, &zn, 0, 1) == PTA_E_ARG, "width 0");
  bad = t; bad.width = 65537; check(pta_compress(&bad, d, n, &z, &zn, 0, 1) == PTA_E_ARG, "width 65537");
  bad = t; bad.mips = 8; check(pta_compress(&bad, d, n, &z, &zn, 0, 1) == PTA_E_ARG, "mips past 1x1");
  bad = t; bad.format = 99; check(pta_compress(&bad, d, n, &z, &zn, 0, 1) == PTA_E_NOT_TAKEN, "unknown format");
  bad = t; bad.format = 9;
  check(!pta_data_size(&bad) && pta_compress(&bad, d, n, &z, &zn, 0, 1) == PTA_E_NOT_TAKEN, "format 9");
  const int fmts[] = {PTA_BC1, PTA_BC2, PTA_BC3, PTA_BC4, PTA_BC5, PTA_BC6H, PTA_BC6HS, PTA_ETC1, PTA_ETC2_RGB,
                      PTA_ETC2_RGBA1, PTA_ETC2_RGBA, PTA_EAC_R11, PTA_EAC_R11S, PTA_EAC_RG11, PTA_EAC_RG11S};
  for (int k = 0; k < 15; k++) {
    int f = fmts[k];
    pta_texture b = {(uint32_t)f, 64, 64, 7};
    size_t bn = pta_data_size(&b), back_n = 0;
    void *bz = NULL, *back = NULL;
    size_t bzn = 0;
    unsigned char *bd = malloc(bn);
    for (size_t i = 0; i < bn; i++) bd[i] = (unsigned char)((i % 8) * 17 + i / 512);
    int small = f == PTA_BC1 || f == PTA_BC4 || f == PTA_ETC1 || f == PTA_ETC2_RGB || f == PTA_ETC2_RGBA1 ||
                f == PTA_EAC_R11 || f == PTA_EAC_R11S;
    check(bn == (size_t)(small ? 2744 : 5488), "BCn data_size");
    check(pta_compress(&b, bd, bn, &bz, &bzn, 0, 2) == PTA_OK && bzn < bn, "BCn compress");
    check(pta_decompress(bz, bzn, &back, &back_n, 0, 2) == PTA_OK && back_n == bn && !memcmp(back, bd, bn),
          "BCn round trip");
    check(pta_memory(&b, 1, 0, 1, 1) > bn, "BCn memory");
    pta_free(bz);
    pta_free(back);
    free(bd);
  }
  check(pta_decompress(d, n, &z, &zn, 0, 1) == PTA_E_DATA && !z, "not a .pta");
  check(pta_decompress(NULL, 0, &z, &zn, 0, 1) == PTA_E_DATA, "empty");

  /* a stored .pta by hand: the BLAKE3-128 of nothing */
  unsigned char stored[32] = {'P', 'T', 'A', 0x1a, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0xaf, 0x13, 0x49, 0xb9, 0xf5, 0xf9, 0xa1, 0xa6, 0xa0, 0x40, 0x4d, 0xea, 0x36, 0xdc, 0xc9, 0x49};
  size_t cnt = 9;
  uint64_t orig = 9;
  pta_texture *list = (pta_texture *)1;
  check(pta_list(stored, 32, &orig, &list, &cnt) == PTA_OK && !orig && !cnt && !list, "list stored");
  check(pta_decompress(stored, 32, &z, &zn, 0, 1) == PTA_OK && z && !zn, "decompress stored empty");
  pta_free(z);
  stored[4] = 9;
  check(pta_decompress(stored, 32, &z, &zn, 0, 1) == PTA_E_VERSION, "newer");

  check(pta_compress(&t, d, n, &z, &zn, 1, 1) == PTA_E_ARG && !z, "unknown level");
  check(pta_memory(&t, 1, 0, 1, 1) > n && pta_memory(&t, 1, 0, 0, 1) > n, "memory");
  check(!pta_memory(&t, 1, 1, 1, 1) && !pta_memory(&bad, 1, 0, 1, 1) && !pta_memory(NULL, 1, 0, 1, 1), "no memory figure");
  check(!pta_memory(&t, 0, 0, 1, 1), "no memory figure: count 0");
  {
    /* more than PTA takes: the size is known, the memory figure is not */
    pta_texture huge = {PTA_BC7, 65536, 65536, 1};
    check(pta_data_size(&huge) == UINT64_C(4294967296), "data_size over 2047 MiB");
    check(!pta_memory(&huge, 1, 0, 1, 4) && !pta_memory(&huge, 1, 0, 0, 4), "no memory figure: over 2047 MiB");
    pta_texture *lots = malloc(65537 * sizeof *lots);
    if (!lots) exit(1);
    for (int i = 0; i < 65537; i++) lots[i] = (pta_texture){PTA_BC7, 4, 4, 1};
    check(pta_memory(lots, 65536, 0, 1, 1) > 0, "memory figure: 65536 textures");
    check(!pta_memory(lots, 65537, 0, 1, 1), "no memory figure: 65537 textures");
    free(lots);
  }

  /* textures of several segments */
  {
    pta_texture split[2] = {{PTA_BC7, 4096, 264, 13}, {PTA_BC7, 1024, 1032, 1}};
    size_t sn = pta_data_size(&split[0]) + pta_data_size(&split[1]);
    unsigned char *sd = mixed_blocks(sn);
    void *a = NULL, *b = NULL, *back = NULL;
    size_t an = 0, bn = 0, kn = 0;
    check(pta_compress_many(split, 2, sd, sn, &a, &an, 0, 1) == PTA_OK, "segments: compress");
    check(pta_compress_many(split, 2, sd, sn, &b, &bn, 0, 7) == PTA_OK && an == bn && !memcmp(a, b, an),
          "segments: the same bytes on 7 threads");
    for (int th = 1; th <= 7; th += 3) {
      check(pta_decompress(a, an, &back, &kn, 0, th) == PTA_OK && kn == sn && !memcmp(back, sd, sn),
            "segments: decompress");
      pta_free(back);
    }
    for (size_t i = 40; i < an; i += 1 + an / 12) {
      unsigned char *q = malloc(an);
      memcpy(q, a, an);
      q[i] ^= 0x55;
      int e = pta_decompress(q, an, &back, &kn, 1 << 26, 3);
      check(e != PTA_E_INTERNAL && (e != PTA_OK || (kn == sn && !memcmp(back, sd, sn))), "segments: damaged");
      pta_free(back);
      free(q);
    }
    pta_free(a);
    pta_free(b);
    free(sd);
  }

  int taken = trip(&t, 1, d, n, 1);
  pta_texture many[3] = {{PTA_BC7, 64, 64, 7}, {PTA_BC7, 5, 3, 1}, {PTA_BC7, 256, 256, 9}};
  size_t mn = pta_data_size(&many[0]) + pta_data_size(&many[1]) + pta_data_size(&many[2]);
  unsigned char *md = blocks(mn);
  trip(many, 3, md, mn, 4);
  unsigned char *xd = mixed_blocks(mn);
  check(trip(many, 3, xd, mn, 2) == 1, "mixed modes are taken");
  free(xd);
  printf(taken ? "the model takes the data\n" : "the model stores everything: no round trips\n");

#ifndef _WIN32
  pthread_t th[4];
  int bad_thread[4] = {0};
  for (int i = 0; i < 4; i++) pthread_create(&th[i], NULL, worker, &bad_thread[i]);
  for (int i = 0; i < 4; i++) { pthread_join(th[i], NULL); check(!bad_thread[i], "four threads"); }
#endif
#ifdef __linux__
  /* out of memory: an error code, and the process goes on */
  pta_texture big = {PTA_BC7, 8192, 8192, 1};
  size_t bn = pta_data_size(&big);
  unsigned char *bd = blocks(bn);
  fflush(stdout);
  pid_t pid = fork();
  if (pid == 0) {
    struct rlimit lim = {0, 0};
    FILE *f = fopen("/proc/self/statm", "r");
    unsigned long pages = 0;
    if (!f || fscanf(f, "%lu", &pages) != 1) _exit(9);
    fclose(f);
    lim.rlim_cur = lim.rlim_max = pages * sysconf(_SC_PAGESIZE) + 16 * 1024 * 1024;
    setrlimit(RLIMIT_AS, &lim);
    void *o = NULL;
    size_t on = 0;
    int r = pta_compress(&big, bd, bn, &o, &on, 0, 4);
    _exit(r == PTA_E_MEMORY && !o ? 0 : 10 + r);
  }
  int status = 0;
  waitpid(pid, &status, 0);
  check(WIFEXITED(status) && WEXITSTATUS(status) == 0, "no memory is PTA_E_MEMORY");
  if (!WIFEXITED(status) || WEXITSTATUS(status)) printf("  child status %x\n", status);
  free(bd);
  /* no memory even to work the figure out: 0 */
  fflush(stdout);
  pid = fork();
  if (pid == 0) {
    FILE *f = fopen("/proc/self/statm", "r");
    unsigned long pages = 0;
    if (!f || fscanf(f, "%lu", &pages) != 1) _exit(9);
    fclose(f);
    struct rlimit lim = {0, 0};
    getrlimit(RLIMIT_AS, &lim);
    rlim_t was = lim.rlim_cur;
    lim.rlim_cur = pages * sysconf(_SC_PAGESIZE);
    setrlimit(RLIMIT_AS, &lim);
    uint64_t low = pta_memory(&big, 1, 0, 1, 4);
    lim.rlim_cur = was;
    setrlimit(RLIMIT_AS, &lim);
    _exit(low ? 3 : pta_memory(&big, 1, 0, 1, 4) ? 0 : 4);
  }
  waitpid(pid, &status, 0);
  check(WIFEXITED(status) && WEXITSTATUS(status) == 0, "pta_memory with no memory is 0");
  if (!WIFEXITED(status) || WEXITSTATUS(status)) printf("  child status %x\n", status);
  low_memory();
  memory_figure();
#endif
  free(d);
  free(md);
  printf("%d checks, %d failures\n", checks, fails);
  return fails != 0;
}
