// rosetta_nx_fix: small compatibility library for Age of Mythology: Retold on Wine 11 (macOS).
// Loaded into Wine with DYLD_INSERT_LIBRARIES. It changes no game file.
//
// 1. File paths (the part that matters). The game opens its own files with names like
//    "\??\GLOBALROOT\??\C:\...". Windows understands that prefix; this Wine build does not, so the
//    open fails: the game crashes at startup, or its signature check fails and it quits after 2-3
//    minutes (exit code 200). The library drops the prefix so Wine finds the same, unmodified file
//    and the game's own check runs normally:
//      - in the game's direct system calls (they arrive as SIGSYS, see sys_wrapper)
//      - in Wine's NtCreateFile / NtOpenFile / NtQuery*AttributesFile / NtDeleteFile
// 2. Diagnostics: NXFIX_STATS=<file>, NXFIX_FRAMES=<file>, NXFIX_DEBUG=1.
// 3. An early idea, off unless NXFIX_SIGILL=1 and not needed for Retold: report "jumped into a
//    protected page" (SIGILL under Rosetta) as the page fault Windows would raise.
//
// Build: clang -arch x86_64 -O2 -dynamiclib -o rosetta_nx_fix.dylib rosetta_nx_fix.c -lobjc
#include <signal.h>
#include <unistd.h>
#include <string.h>
#include <sys/ucontext.h>
#include <mach/mach.h>
#include <mach/mach_vm.h>
#include <stdio.h>
#include <stdlib.h>
#include <dlfcn.h>
static int dbg;
/* Performance: these handlers run on every direct syscall / illegal instruction the game makes,
   so keep them cheap: env flags are read once, and the SIGILL->page-fault rewrite (not needed for
   Retold, whose pages turned out to be RX) is only installed with NXFIX_SIGILL=1. */
static int env_read, want_sigill;
static volatile long n_sys, n_ill;
static volatile long sys_hist[512];
static volatile unsigned long long ill_pc[8]; static volatile unsigned long long ill_tid[8];
static void read_env(void)
{
    if (env_read) return;
    dbg = getenv("NXFIX_DEBUG") != 0;
    want_sigill = getenv("NXFIX_SIGILL") != 0;
    env_read = 1;
}
#include <pthread.h>
#include <time.h>
static void *stats_thread(void *arg)
{
    FILE *f = fopen((const char *)arg, "a");
    if (!f) return 0;
    long ls = 0, li = 0;
    for (;;) {
        sleep(1);
        long s = n_sys, i = n_ill;
        fprintf(f, "%d %ld sys=%ld ill=%ld", getpid(), (long)time(0), s - ls, i - li);
        for (int k = 0; k < 8; k++) if (ill_pc[k]) {
            const unsigned char *b = (const unsigned char *)ill_pc[k];
            fprintf(f, " [t%llx %llx: %02x %02x %02x %02x %02x %02x]", ill_tid[k], ill_pc[k], b[0], b[1], b[2], b[3], b[4], b[5]);
        }
        for (int k = 0; k < 512; k++) { long v = __atomic_exchange_n(&sys_hist[k], 0, __ATOMIC_RELAXED); if (v >= 20) fprintf(f, " #%x=%ld", k, v); }
        fprintf(f, "\n"); fflush(f);
        ls = s; li = i;
    }
}
__attribute__((constructor)) static void nxfix_init(void)
{
    read_env();
    const char *st = getenv("NXFIX_STATS");
    if (st) { pthread_t t; pthread_create(&t, 0, stats_thread, (void *)st); pthread_detach(t); }
}

typedef void (*sa_handler3)(int, siginfo_t *, void *);

static sa_handler3 wine_segv, wine_ill, wine_sys;
static __thread unsigned char oa_copy[48], us_copy[16];
static void fix_globalroot(unsigned long long *r8)
{
    static const char pfx[] = "\\??\\GLOBALROOT";   /* 14 chars */
    unsigned char *oa = (unsigned char *)*r8;
    if (!oa) return;
    unsigned char *us = *(unsigned char **)(oa + 16);
    if (!us || *(unsigned long long *)(oa + 8)) return;   /* has RootDirectory: leave alone */
    unsigned short len = *(unsigned short *)us;
    unsigned short *w = *(unsigned short **)(us + 8);
    if (!w || len < 2 * 18) return;
    for (int i = 0; i < 14; i++) {
        unsigned short c = w[i], p = (unsigned char)pfx[i];
        if (c >= 'a' && c <= 'z') c -= 32;
        if (c != p) return;
    }
    memcpy(oa_copy, oa, 48); memcpy(us_copy, us, 16);
    *(unsigned short *)us_copy = len - 28;
    *(unsigned short *)(us_copy + 2) = *(unsigned short *)(us + 2) - 28;
    *(unsigned short **)(us_copy + 8) = w + 14;
    *(unsigned char **)(oa_copy + 16) = us_copy;
    *r8 = (unsigned long long)oa_copy;
}

/* ---------------------------------------------------------------------------------------
 * "\??\GLOBALROOT\..." file names for every caller, not only the game's raw syscalls.
 *
 * Retold's integrity check hands paths like "\\.\GLOBALROOT\??\C:\...\steam_api64.dll" to
 * WinVerifyTrust. wintrust opens them with CreateFileW, i.e. through Wine's normal
 * NtCreateFile, which in this Wine build cannot resolve the GLOBALROOT prefix: the open
 * fails with "file not found", every signature check fails, and the game quietly
 * schedules its own exit (code 200) two to three minutes later.
 *
 * So wrap the unix-side NtCreateFile / NtOpenFile / NtQuery(Full)AttributesFile /
 * NtDeleteFile: find every pointer to them in ntdll.so's data (the syscall table) and
 * point it at a wrapper that drops the prefix before calling the real function.
 * ------------------------------------------------------------------------------------- */
#include <mach-o/loader.h>
#include <sys/mman.h>
#include <stdint.h>

struct oa_fix { unsigned char oa[48], us[16]; };

static void *strip_globalroot(void *attr, struct oa_fix *f)
{
    static const char pfx[] = "\\??\\GLOBALROOT";   /* 14 chars */
    unsigned char *oa = attr;
    if (!oa) return attr;
    unsigned char *us = *(unsigned char **)(oa + 16);
    if (!us || *(unsigned long long *)(oa + 8)) return attr;   /* has RootDirectory: leave alone */
    unsigned short len = *(unsigned short *)us;
    unsigned short *w = *(unsigned short **)(us + 8);
    if (!w || len < 2 * 18) return attr;
    for (int i = 0; i < 14; i++) {
        unsigned short c = w[i], p = (unsigned char)pfx[i];
        if (c >= 'a' && c <= 'z') c -= 32;
        if (c != p) return attr;
    }
    if (w[14] != '\\') return attr;
    memcpy(f->oa, oa, 48); memcpy(f->us, us, 16);
    *(unsigned short *)f->us = len - 28;
    *(unsigned short *)(f->us + 2) = *(unsigned short *)(us + 2) - 28;
    *(unsigned short **)(f->us + 8) = w + 14;
    *(unsigned char **)(f->oa + 16) = f->us;
    return f->oa;
}

typedef int (*create_fn)(void *, unsigned, void *, void *, void *, unsigned, unsigned, unsigned, unsigned, void *, unsigned);
typedef int (*open_fn)(void *, unsigned, void *, void *, unsigned, unsigned);
typedef int (*attr_fn)(void *, void *);
typedef int (*del_fn)(void *);
static create_fn real_create; static open_fn real_open; static attr_fn real_qattr, real_qfull; static del_fn real_del;

static int my_NtCreateFile(void *h, unsigned access, void *attr, void *io, void *alloc, unsigned attributes,
                           unsigned sharing, unsigned disp, unsigned options, void *ea, unsigned ea_len)
{ struct oa_fix f; return real_create(h, access, strip_globalroot(attr, &f), io, alloc, attributes, sharing, disp, options, ea, ea_len); }
static int my_NtOpenFile(void *h, unsigned access, void *attr, void *io, unsigned sharing, unsigned options)
{ struct oa_fix f; return real_open(h, access, strip_globalroot(attr, &f), io, sharing, options); }
static int my_NtQueryAttributesFile(void *attr, void *info)
{ struct oa_fix f; return real_qattr(strip_globalroot(attr, &f), info); }
static int my_NtQueryFullAttributesFile(void *attr, void *info)
{ struct oa_fix f; return real_qfull(strip_globalroot(attr, &f), info); }
static int my_NtDeleteFile(void *attr)
{ struct oa_fix f; return real_del(strip_globalroot(attr, &f)); }

static int table_patched;
static void patch_syscall_table(void)
{
    if (table_patched) return;
    void *c = dlsym(RTLD_DEFAULT, "NtCreateFile");
    Dl_info di;
    if (!c || !dladdr(c, &di) || !di.dli_fbase) return;      /* ntdll.so not loaded yet */
    table_patched = 1;
    real_create = (create_fn)c;
    real_open  = (open_fn)dlsym(RTLD_DEFAULT, "NtOpenFile");
    real_qattr = (attr_fn)dlsym(RTLD_DEFAULT, "NtQueryAttributesFile");
    real_qfull = (attr_fn)dlsym(RTLD_DEFAULT, "NtQueryFullAttributesFile");
    real_del   = (del_fn)dlsym(RTLD_DEFAULT, "NtDeleteFile");
    struct { void *from, *to; } map[] = {
        { (void *)real_create, (void *)my_NtCreateFile }, { (void *)real_open, (void *)my_NtOpenFile },
        { (void *)real_qattr, (void *)my_NtQueryAttributesFile }, { (void *)real_qfull, (void *)my_NtQueryFullAttributesFile },
        { (void *)real_del, (void *)my_NtDeleteFile } };
    const struct mach_header_64 *mh = di.dli_fbase;
    if (mh->magic != MH_MAGIC_64) return;
    const struct load_command *lc = (const void *)(mh + 1);
    intptr_t slide = 0; int have_slide = 0, n = 0;
    for (uint32_t i = 0; i < mh->ncmds; i++, lc = (const void *)((const char *)lc + lc->cmdsize)) {
        const struct segment_command_64 *sg = (const void *)lc;
        if (lc->cmd == LC_SEGMENT_64 && !strcmp(sg->segname, "__TEXT")) { slide = (intptr_t)mh - (intptr_t)sg->vmaddr; have_slide = 1; }
    }
    if (!have_slide) return;
    long pg = getpagesize();
    lc = (const void *)(mh + 1);
    for (uint32_t i = 0; i < mh->ncmds; i++, lc = (const void *)((const char *)lc + lc->cmdsize)) {
        const struct segment_command_64 *sg = (const void *)lc;
        if (lc->cmd != LC_SEGMENT_64 || strncmp(sg->segname, "__DATA", 6)) continue;
        void **p = (void **)(sg->vmaddr + slide), **end = (void **)(sg->vmaddr + slide + sg->vmsize);
        for (; p + 1 <= end; p++) {
            for (unsigned k = 0; k < sizeof map / sizeof map[0]; k++) {
                if (!map[k].from || *p != map[k].from) continue;
                void *page = (void *)((uintptr_t)p & ~(uintptr_t)(pg - 1));
                int ro = !(sg->initprot & VM_PROT_WRITE) || !strcmp(sg->segname, "__DATA_CONST");
                if (ro && mprotect(page, pg, PROT_READ | PROT_WRITE)) continue;
                *p = map[k].to; n++;
                if (ro) mprotect(page, pg, PROT_READ);
            }
        }
    }
    if (getenv("NXFIX_DEBUG")) { char b[96]; int l = snprintf(b, sizeof b, "nxfix: GLOBALROOT wrappers installed in %d table slots\n", n); write(2, b, l); }
}

static void sys_wrapper(int sig, siginfo_t *info, void *ctx)
{
    ucontext_t *uc = ctx;
    __atomic_add_fetch(&n_sys, 1, __ATOMIC_RELAXED);
    { unsigned long long nr = uc->uc_mcontext->__ss.__rax; if (nr < 512) __atomic_add_fetch(&sys_hist[nr], 1, __ATOMIC_RELAXED); }
    if (dbg) { char b[128]; int n = snprintf(b, sizeof b, "nxfix: SIGSYS rax=%llx rip=%llx\n", uc->uc_mcontext->__ss.__rax, uc->uc_mcontext->__ss.__rip); write(2, b, n); }
    if (dbg && uc->uc_mcontext->__ss.__rax == 0x55) {
        unsigned char *oa = (unsigned char *)uc->uc_mcontext->__ss.__r8;
        unsigned long long root = *(unsigned long long *)(oa + 8);
        unsigned char *us = *(unsigned char **)(oa + 16);
        unsigned short len = *(unsigned short *)us; unsigned short *w = *(unsigned short **)(us + 8);
        char b[600]; int n = snprintf(b, sizeof b, "nxfix: NtCreateFile root=%llx name=", root);
        for (int i = 0; i < len / 2 && n < 590; i++) b[n++] = w[i] < 128 ? (char)w[i] : '?';
        b[n++] = '\n'; write(2, b, n);
    }
    {   /* NtCreateFile (0x55) / NtOpenFile (0x33): drop a "\\??\\GLOBALROOT" prefix this Wine can't resolve */
        unsigned long long nr = uc->uc_mcontext->__ss.__rax;
        if (nr == 0x55 || nr == 0x33) fix_globalroot(&uc->uc_mcontext->__ss.__r8);
    }
    if (wine_sys) wine_sys(sig, info, ctx);
}

/* Wine's own view of the page (Windows protections), from its unix ntdll */
typedef struct { unsigned long long base, alloc_base; unsigned int alloc_protect; unsigned short part, pad;
                 unsigned long long size; unsigned int state, protect, type, pad2; } MBI;
typedef int (__attribute__((ms_abi)) *query_fn)(void *, void *, int, void *, unsigned long long, unsigned long long *);
static query_fn nt_query;

/* 1 = Windows would refuse to execute here (no-access / non-exec / guard page) */
static int windows_says_noexec(unsigned long long pc)
{
    MBI mbi; unsigned long long ret = 0;
    if (!nt_query) nt_query = (query_fn)dlsym(RTLD_DEFAULT, "NtQueryVirtualMemory");
    if (!nt_query) return 0;
    memset(&mbi, 0, sizeof mbi);
    if (nt_query((void *)~0ULL, (void *)pc, 0, &mbi, sizeof mbi, &ret) != 0) return 0;
    if (mbi.state != 0x1000) return 1;              /* not committed */
    if (mbi.protect & 0x100) return 1;              /* PAGE_GUARD */
    return !(mbi.protect & (0x10 | 0x20 | 0x40 | 0x80)); /* no PAGE_EXECUTE* */
}

static int page_is_rx(mach_vm_address_t addr)
{
    mach_vm_address_t a = addr;
    mach_vm_size_t size = 0;
    vm_region_basic_info_data_64_t info;
    mach_msg_type_number_t count = VM_REGION_BASIC_INFO_COUNT_64;
    mach_port_t obj = MACH_PORT_NULL;
    if (mach_vm_region(mach_task_self(), &a, &size, VM_REGION_BASIC_INFO_64,
                       (vm_region_info_t)&info, &count, &obj) != KERN_SUCCESS)
        return 0;
    if (a > addr) return 0; /* not mapped */
    return (info.protection & (VM_PROT_READ | VM_PROT_EXECUTE)) == (VM_PROT_READ | VM_PROT_EXECUTE);
}

static void ill_wrapper(int sig, siginfo_t *info, void *ctx)
{
    ucontext_t *uc = ctx;
    long c = __atomic_add_fetch(&n_ill, 1, __ATOMIC_RELAXED);
    if (uc && uc->uc_mcontext && (c % 1250) == 0) {
        uint64_t tid; pthread_threadid_np(0, &tid);
        ill_pc[(c / 1250) & 7] = uc->uc_mcontext->__ss.__rip; ill_tid[(c / 1250) & 7] = tid;
    }
    if (want_sigill && wine_segv && uc && uc->uc_mcontext) {
        unsigned long long pc = uc->uc_mcontext->__ss.__rip;
        int rx = page_is_rx(pc) && !windows_says_noexec(pc);
        if (dbg) { char b[128]; int n = snprintf(b, sizeof b, "nxfix: SIGILL pc=%llx rx=%d\n", pc, rx); write(2, b, n); }
        if (!rx) {
            siginfo_t si = *info;
            si.si_signo = SIGSEGV;
            si.si_code = SEGV_ACCERR;
            si.si_addr = (void *)pc;
            uc->uc_mcontext->__es.__trapno = 14;      /* page fault */
            uc->uc_mcontext->__es.__err = 0x10 | 0x4 | 0x1; /* instr fetch, user, present */
            uc->uc_mcontext->__es.__faultvaddr = pc;
            wine_segv(SIGSEGV, &si, ctx);
            return;
        }
    }
    if (wine_ill) wine_ill(sig, info, ctx);
}

static int my_sigaction(int sig, const struct sigaction *act, struct sigaction *old)
{
    patch_syscall_table();
    read_env();
    if (act && dbg) { char b[96]; int n = snprintf(b, sizeof b, "nxfix: sigaction(%d) flags=%x\n", sig, act->sa_flags); write(2, b, n); }
    if (act && (act->sa_flags & SA_SIGINFO)) {
        if (sig == SIGSEGV) wine_segv = act->sa_sigaction;
        if (sig == SIGSYS) { struct sigaction a = *act; wine_sys = act->sa_sigaction; a.sa_sigaction = sys_wrapper; return sigaction(sig, &a, old); }
        if (sig == SIGILL && (want_sigill || getenv("NXFIX_STATS"))) {
            if (dbg) write(2, "nxfix: wrapped SIGILL\n", 22);
            struct sigaction a = *act;
            wine_ill = act->sa_sigaction;
            a.sa_sigaction = ill_wrapper;
            return sigaction(sig, &a, old);
        }
    }
    return sigaction(sig, act, old);
}

__attribute__((used)) static struct { const void *replacement, *replacee; } interposers[]
    __attribute__((section("__DATA,__interpose"))) = {
    { (const void *)my_sigaction, (const void *)sigaction },
};

/* ---------------------------------------------------------------------------------------
 * Frame-time log (diagnostic, only with NXFIX_FRAMES=<file>): time every
 * -[CAMetalLayer nextDrawable] (one per presented frame) and write, once a second,
 * the frame count, the worst gaps and every frame interval.
 * ------------------------------------------------------------------------------------- */
#include <objc/runtime.h>
#include <objc/message.h>
#define FR_N 8192
static volatile unsigned long long fr_t[FR_N], fr_d[FR_N];
static volatile unsigned long fr_w;
static IMP orig_next; static SEL sel_aph, sel_pt; static volatile double pr_t[FR_N]; static volatile unsigned long pr_w; static int lay_info, lay_sync, lay_max;
static id my_nextDrawable(id self, SEL _cmd)
{
    unsigned long long t0 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    id r = ((id (*)(id, SEL))orig_next)(self, _cmd);
    unsigned long long t1 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    unsigned long i = __atomic_fetch_add(&fr_w, 1, __ATOMIC_RELAXED) % FR_N;
    fr_t[i] = t0; fr_d[i] = t1 - t0;
    if (r) {
        if (!sel_aph) { sel_aph = sel_registerName("addPresentedHandler:"); sel_pt = sel_registerName("presentedTime"); }
        ((void (*)(id, SEL, void (^)(id)))objc_msgSend)(r, sel_aph, ^(id d) {
            double pt = ((double (*)(id, SEL))objc_msgSend)(d, sel_pt);
            unsigned long k = __atomic_fetch_add(&pr_w, 1, __ATOMIC_RELAXED) % FR_N;
            pr_t[k] = pt;
        });
        if (!lay_info) { lay_info = 1;
            lay_sync = ((signed char (*)(id, SEL))objc_msgSend)(self, sel_registerName("displaySyncEnabled"));
            lay_max = (int)((unsigned long (*)(id, SEL))objc_msgSend)(self, sel_registerName("maximumDrawableCount")); }
    }
    return r;
}
static void *frames_thread(void *arg)
{
    FILE *f = 0; unsigned long rd = 0; unsigned long long last = 0;
    for (;;) {
        sleep(1);
        if (!orig_next) {
            Class c = objc_getClass("CAMetalLayer");
            if (!c) continue;
            Method m = class_getInstanceMethod(c, sel_registerName("nextDrawable"));
            if (!m) continue;
            orig_next = method_getImplementation(m);
            method_setImplementation(m, (IMP)my_nextDrawable);
            continue;
        }
        unsigned long w = fr_w;
        if (w == rd) continue;
        if (!f) { f = fopen((const char *)arg, "a"); if (!f) return 0; }
        if (w - rd > FR_N) rd = w - FR_N;
        long s = n_sys, il = n_ill; static long ls, li;
        fprintf(f, "%d %.3f n=%lu sys=%ld ill=%ld :", getpid(), clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1e9, w - rd, s - ls, il - li);
        ls = s; li = il;
        for (; rd < w; rd++) {
            unsigned long long t = fr_t[rd % FR_N];
            fprintf(f, " %.1f/%.1f", last ? (t - last) / 1e6 : 0.0, fr_d[rd % FR_N] / 1e6);
            last = t;
        }
        fprintf(f, "\n");
        { static unsigned long prd; static double plast; unsigned long pw = pr_w; if (pw - prd > FR_N) prd = pw - FR_N;
          fprintf(f, "P sync=%d maxdraw=%d n=%lu :", lay_sync, lay_max, pw - prd);
          for (; prd < pw; prd++) { double t = pr_t[prd % FR_N]; if (t == 0) { fprintf(f, " D"); continue; }
              fprintf(f, " %.1f", plast ? (t - plast) * 1e3 : 0.0); plast = t; }
          fprintf(f, "\n"); }
        fflush(f);
    }
}
__attribute__((constructor)) static void nxfix_frames_init(void)
{
    const char *st = getenv("NXFIX_FRAMES");
    if (st) { pthread_t t; pthread_create(&t, 0, frames_thread, (void *)st); pthread_detach(t); }
}
