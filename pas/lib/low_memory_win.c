/* libpta with little memory left, on Windows: a call may fail, with
   PTA_E_MEMORY, but never end the host's process, damage its heap, hang or
   give wrong bytes, and the next call, with memory again, works
   (pas/ptareserve.pas; test_lib.c's low_memory is Linux's). From PJA's
   pas/tests/low_memory_win.c.

       low_memory_win <pta.dll> <threads> <hosts> <from KB> <to KB> <step KB> [warm]

   Eight 128x128 BC7 textures are compressed and decompressed once for each
   limit, in a process of its own that puts itself in a job object: it may
   commit so many KB more than it has. hosts 0: the main thread calls; 1 to
   8: that many new threads of the host's call at once, twice each, and
   free what they got (their stacks, 256 KB each, are beside the limit).
   warm 1: one call before the limit. After the calls, HeapValidate on the
   process heap, which is the library's too; then a call without the limit.
   Writes <pta.dll>.<hosts>.pta (the stream).
   Built with MinGW: gcc -O1 -static low_memory_win.c -lpsapi */
#define _WIN32_WINNT 0x0601
#define PSAPI_VERSION 1
#include <windows.h>
#include <psapi.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "pta.h"

enum { OK, NOMEM = 10, HEAP = 80, WRONG, AFTER, HANG, CODE, BROKEN = 90, PAR = 4 };
enum { TEX = 8, HOST_STACK = 256 * 1024 };

static __typeof__(&pta_compress_many) compress_many;
static __typeof__(&pta_decompress) decompress;
static __typeof__(&pta_free) release;
static pta_texture tex[TEX];
static unsigned char *in, *st;
static size_t inSize, stSize;
static int threads, back;
static volatile LONG bad;

/* blocks of every mode from a small pool (test_lib.c's mixed_blocks) */
static unsigned char *mixed_blocks(size_t n) {
  unsigned char pool[9][16], *p = calloc(1, n);
  uint32_t x = 2463534242u;
  if (!p) exit(BROKEN);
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

static void load(const char *dll) {
  HMODULE h = LoadLibraryA(dll);
  if (!h) { fprintf(stderr, "%s: not loaded, error %lu\n", dll, GetLastError()); exit(BROKEN); }
  compress_many = (void *)GetProcAddress(h, "pta_compress_many");
  decompress = (void *)GetProcAddress(h, "pta_decompress");
  release = (void *)GetProcAddress(h, "pta_free");
  if (!compress_many || !decompress || !release) exit(BROKEN);
}

static int call(void **out, size_t *size) {
  return back ? decompress(st, stSize, out, size, 0, threads)
              : compress_many(tex, TEX, in, inSize, out, size, 0, threads);
}

static int right(const void *out, size_t size) {
  return back ? size == inSize && !memcmp(out, in, size) : size == stSize && !memcmp(out, st, size);
}

/* one call checked and its result freed: OK, NOMEM or what is wrong */
static int one(void) {
  void *out = NULL;
  size_t size = 0;
  int r = call(&out, &size);
  if (r == PTA_E_MEMORY) return out || size ? WRONG : NOMEM;
  if (r != PTA_OK) return CODE;
  int code = right(out, size) ? OK : WRONG;
  release(out);
  return code;
}

static DWORD WINAPI host(LPVOID p) {
  (void)p;
  for (int k = 0; k < 2; k++) {
    int code = one();
    /* what is wrong counts over a call that had no memory */
    if (code == NOMEM) InterlockedCompareExchange(&bad, code, 0);
    else if (code != OK) InterlockedExchange(&bad, code);
  }
  return 0;
}

/* room for kb more than the process has now; below 0, no limit */
static void limit(HANDLE job, long kb) {
  static JOBOBJECT_EXTENDED_LIMIT_INFORMATION l;
  l.BasicLimitInformation.LimitFlags = kb < 0 ? 0 : JOB_OBJECT_LIMIT_PROCESS_MEMORY;
  if (kb >= 0) {
    PROCESS_MEMORY_COUNTERS m;
    GetProcessMemoryInfo(GetCurrentProcess(), &m, sizeof m);
    l.ProcessMemoryLimit = m.PagefileUsage + (size_t)kb * 1024;
  }
  if (!SetInformationJobObject(job, JobObjectExtendedLimitInformation, &l, sizeof l)) ExitProcess(BROKEN);
}

static int child(const char *dll, int hosts, int warm, long kb) {
  HANDLE job = CreateJobObjectA(NULL, NULL), th[8];
  int code = OK, made = 0;
  if (!AssignProcessToJobObject(job, GetCurrentProcess())) return BROKEN;
  load(dll);
  if (warm && one() != OK) return BROKEN;
  limit(job, kb + hosts * (long)(HOST_STACK / 1024 + 64));
  if (!hosts) code = one();
  else {
    while (made < hosts) {
      th[made] = CreateThread(NULL, HOST_STACK, host, NULL, STACK_SIZE_PARAM_IS_A_RESERVATION, NULL);
      if (!th[made]) break;
      made++;
    }
    for (int i = 0; i < made; i++) { WaitForSingleObject(th[i], INFINITE); CloseHandle(th[i]); }
    code = made ? (int)bad : NOMEM;
  }
  limit(job, -1);
  if (!HeapValidate(GetProcessHeap(), 0, NULL)) return HEAP;
  if ((code == OK || code == NOMEM) && one() != OK) return AFTER;
  return code;
}

int main(int argc, char **argv) {
  SetErrorMode(SEM_FAILCRITICALERRORS | SEM_NOGPFAULTERRORBOX);
  if (argc < 7) { fprintf(stderr, "low_memory_win <pta.dll> <threads> <hosts> <from KB> <to KB> <step KB> [warm]\n"); return 2; }
  const char *dll = argv[1];
  threads = atoi(argv[2]);
  int hosts = atoi(argv[3]), warm = argc > 7 && atoi(argv[7]);
  if (hosts < 0 || hosts > 8) return 2;
  char name[600];
  snprintf(name, sizeof name, "%s.%d.pta", dll, hosts);
  for (int i = 0; i < TEX; i++) tex[i] = (pta_texture){PTA_BC7, 128, 128, 1};
  inSize = TEX * 128 * 128;
  in = mixed_blocks(inSize);
  if (argc > 8) {
    /* a child: <from> is its limit, the ninth argument its direction */
    back = atoi(argv[8]);
    FILE *f = fopen(name, "rb");
    if (!f) return BROKEN;
    st = malloc(2 * inSize);
    stSize = fread(st, 1, 2 * inSize, f);
    fclose(f);
    /* not exit: what the library does at the end is not the test */
    TerminateProcess(GetCurrentProcess(), child(dll, hosts, warm, atol(argv[4])));
  }
  load(dll);
  void *out = NULL; size_t size = 0;
  if (compress_many(tex, TEX, in, inSize, &out, &size, 0, 1) != PTA_OK) { printf("FAIL: not taken\n"); return 1; }
  FILE *f = fopen(name, "wb");
  if (!f || fwrite(out, 1, size, f) != size || fclose(f)) return BROKEN;

  long from = atol(argv[4]), to = atol(argv[5]), step = atol(argv[6]);
  int calls = 0, fitted = 0, failed = 0;
  for (back = 0; back < 2; back++) {
    int calls0 = calls, fitted0 = fitted;
    for (long kb = from; kb <= to;) {
      PROCESS_INFORMATION p[PAR]; long at[PAR]; int n = 0;
      for (; n < PAR && kb <= to; n++, kb += step) {
        char line[2000]; STARTUPINFOA si = { sizeof si };
        snprintf(line, sizeof line, "\"%s\" \"%s\" %d %d %ld 0 0 %d %d", argv[0], dll, threads, hosts, kb, warm, back);
        at[n] = kb;
        /* out of a job this process may be in: before Windows 8 a process has one */
        if (!CreateProcessA(NULL, line, NULL, NULL, FALSE, CREATE_BREAKAWAY_FROM_JOB, NULL, NULL, &si, &p[n]) &&
            !CreateProcessA(NULL, line, NULL, NULL, FALSE, 0, NULL, NULL, &si, &p[n])) {
          printf("FAIL: no process, error %lu\n", GetLastError()); return 1;
        }
      }
      for (int i = 0; i < n; i++) {
        DWORD code;
        if (WaitForSingleObject(p[i].hProcess, 60000)) {
          TerminateProcess(p[i].hProcess, HANG);
          WaitForSingleObject(p[i].hProcess, 5000);
        }
        GetExitCodeProcess(p[i].hProcess, &code);
        CloseHandle(p[i].hProcess); CloseHandle(p[i].hThread);
        calls++;
        if (code == OK) { fitted++; continue; }
        if (code == NOMEM) continue;
        failed++;
        printf("FAIL: %s, %d threads, %d hosts, warm %d, %ld KB left: ", back ? "decompress" : "compress",
               threads, hosts, warm, at[i]);
        if (code == HEAP) printf("the heap is damaged\n");
        else if (code == WRONG) printf("wrong bytes\n");
        else if (code == AFTER) printf("the next call, with memory, fails\n");
        else if (code == HANG) printf("not done in 60 s\n");
        else if (code == CODE) printf("an error that is not PTA_E_MEMORY\n");
        else printf("the process ended with %lx\n", code);
      }
    }
    if (fitted == fitted0 || fitted - fitted0 == calls - calls0) {
      failed++;
      printf("FAIL: %s, %d threads, %d hosts: %d of %d had enough memory: the limits test nothing\n",
             back ? "decompress" : "compress", threads, hosts, fitted - fitted0, calls - calls0);
    }
  }
  printf("low memory: %d threads, %d hosts, warm %d: %d processes, %d had enough, %d failures\n",
         threads, hosts, warm, calls, fitted, failed);
  return failed > 0;
}
