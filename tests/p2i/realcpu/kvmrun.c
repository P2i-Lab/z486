/* kvmrun.c - P2i Lab: runs one program of tests/programs on the real processor of this computer (Linux KVM), as the test bench
   starts it (memory image, registers, segment registers, tables), and prints the words that it writes on port E4.
   kvmrun CONFIG IMAGE [seconds]: CONFIG = lines "name value..." written by kvmcfg.py, IMAGE = the raw memory from address 0.
   Last line: PASS / FAIL (port E0), HLT, SHUTDOWN (triple fault), TIMEOUT, or what stopped it.
   Port E8 as the bench's: 1, 3 or 4 = an interrupt (vector: port F4) that waits until the processor takes it, 2 = an NMI; without the
   bench's delays (ports EC, F0). */
#include <errno.h>
#include <fcntl.h>
#include <linux/kvm.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/time.h>
#include <unistd.h>
#define MEMSZ (64u << 20)
static void die(const char *s) { perror(s); exit(3); }
static volatile sig_atomic_t late = 0;
static struct kvm_run *run;
static void alarmed(int s) { (void)s; late = 1; if (run) run->immediate_exit = 1; }
struct seg { unsigned sel, base, limit, flags; };
static unsigned long num(const char *s) { return strtoul(s, 0, 0); }
static void setseg(struct kvm_segment *k, struct seg *s, int cs, int real) {
    unsigned type = (s->flags >> 12) & 15, g = (s->flags >> 6) & 1, lim = s->limit & 0xFFFFF;
    memset(k, 0, sizeof *k);
    k->selector = s->sel; k->base = s->base; k->limit = g ? (lim << 12) | 0xFFF : lim; k->type = type | 1;
    if (real) k->type = cs ? 0xB : 3;
    k->s = 1; k->dpl = (s->flags >> 9) & 3; k->present = (s->flags >> 8) & 1; k->db = (s->flags >> 7) & 1;
    k->g = k->limit > 0xFFFFF;
    if (g && !k->g) k->g = 0;
}
int main(int argc, char **argv) {
    if (argc < 3) return 3;
    struct seg sg[6]; memset(sg, 0, sizeof sg); const char *names[6] = {"cs", "ds", "ss", "es", "fs", "gs"};
    unsigned cr0 = 0x11, cr3 = 0, eip = 0, prot = 1, d_init = 1, esp = 0xFF00, conth = 0, quiet = 0; char line[256];
    FILE *f = fopen(argv[1], "r"); if (!f) die(argv[1]);
    while (fgets(line, sizeof line, f)) {
        char n[32], a[32] = "", b[32] = "", c[32] = "", d[32] = "";
        if (sscanf(line, "%31s %31s %31s %31s %31s", n, a, b, c, d) < 2) continue;
        if (!strcmp(n, "cr0")) cr0 = num(a); else if (!strcmp(n, "cr3")) cr3 = num(a); else if (!strcmp(n, "eip")) eip = num(a);
        else if (!strcmp(n, "prot")) prot = num(a); else if (!strcmp(n, "d_init")) d_init = num(a); else if (!strcmp(n, "esp")) esp = num(a);
        else if (!strcmp(n, "continue_on_hlt")) conth = num(a); else if (!strcmp(n, "quiet")) quiet = num(a);
        else for (int i = 0; i < 6; i++) if (!strcmp(n, names[i])) { sg[i].sel = num(a); sg[i].base = num(b); sg[i].limit = num(c); sg[i].flags = num(d); }
    }
    fclose(f);
    int kvm = open("/dev/kvm", O_RDWR | O_CLOEXEC); if (kvm < 0) die("/dev/kvm");
    int vm = ioctl(kvm, KVM_CREATE_VM, 0UL); if (vm < 0) die("vm");
    if (ioctl(vm, KVM_SET_TSS_ADDR, 0xFFFBD000UL) < 0) die("tss");
    uint64_t im = 0xFFFBC000UL; ioctl(vm, KVM_SET_IDENTITY_MAP_ADDR, &im);
    uint8_t *mem = mmap(0, MEMSZ, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANONYMOUS, -1, 0); if (mem == MAP_FAILED) die("mmap");
    f = fopen(argv[2], "rb"); if (!f) die(argv[2]);
    size_t got = fread(mem, 1, MEMSZ, f); (void)got; fclose(f);
    struct kvm_userspace_memory_region r = {.slot = 0, .guest_phys_addr = 0, .memory_size = MEMSZ, .userspace_addr = (uint64_t)mem};
    if (ioctl(vm, KVM_SET_USER_MEMORY_REGION, &r) < 0) die("memory");
    int cpu = ioctl(vm, KVM_CREATE_VCPU, 0UL); if (cpu < 0) die("vcpu");
    int rs = ioctl(kvm, KVM_GET_VCPU_MMAP_SIZE, 0); run = mmap(0, rs, PROT_READ | PROT_WRITE, MAP_SHARED, cpu, 0); if (run == MAP_FAILED) die("run");
    struct kvm_sregs s; if (ioctl(cpu, KVM_GET_SREGS, &s) < 0) die("sregs");
    s.cr0 = cr0 | 0x10; s.cr3 = cr3; s.cr4 = 0; s.efer = 0;
    struct kvm_segment *ks[6] = {&s.cs, &s.ds, &s.ss, &s.es, &s.fs, &s.gs};
    for (int i = 0; i < 6; i++) setseg(ks[i], &sg[i], i == 0, !prot);
    s.cs.db = d_init;
    s.gdt.base = 0; s.gdt.limit = 0x3FF; s.idt.base = 0; s.idt.limit = 0x3FF;
    memset(&s.tr, 0, sizeof s.tr); s.tr.type = 11; s.tr.present = 1; s.tr.limit = 0xFFFF;
    memset(&s.ldt, 0, sizeof s.ldt); s.ldt.type = 2; s.ldt.unusable = 1;
    if (ioctl(cpu, KVM_SET_SREGS, &s) < 0) die("set sregs");
    struct kvm_regs g; memset(&g, 0, sizeof g); g.rip = eip; g.rsp = esp; g.rflags = 2;
    if (ioctl(cpu, KVM_SET_REGS, &g) < 0) die("set regs");
    struct kvm_fpu fp; memset(&fp, 0, sizeof fp); fp.fcw = 0x37F; fp.mxcsr = 0x1F80; ioctl(cpu, KVM_SET_FPU, &fp);
    signal(SIGALRM, alarmed); signal(SIGVTALRM, alarmed);
    int secs = argc > 3 ? atoi(argv[3]) : 5; struct sigaction sa; memset(&sa, 0, sizeof sa); sa.sa_handler = alarmed; sigaction(SIGALRM, &sa, 0); alarm(secs);
    long words = 0, hlts = 0, sigs = 0; unsigned vec = 0x20; int waits = 0;
    for (;;) {
        if (waits && run->ready_for_interrupt_injection) { struct kvm_interrupt ir = {.irq = vec}; if (ioctl(cpu, KVM_INTERRUPT, &ir) < 0) die("interrupt"); waits = 0; }
        run->request_interrupt_window = waits;
        if (ioctl(cpu, KVM_RUN, 0) < 0) {
            if (errno == EINTR) { if (late) { ioctl(cpu, KVM_GET_REGS, &g); ioctl(cpu, KVM_GET_SREGS, &s); printf("TIMEOUT cs %04x eip %08llx words %ld signals %ld\n", s.cs.selector, (unsigned long long)g.rip, words, sigs); return 2; } continue; }
            die("run");
        }
        switch (run->exit_reason) {
        case KVM_EXIT_IO: {
            unsigned port = run->io.port, sz = run->io.size, n = run->io.count; uint8_t *d = (uint8_t *)run + run->io.data_offset;
            for (unsigned i = 0; i < n; i++, d += sz) {
                uint32_t v = 0;
                if (run->io.direction == KVM_EXIT_IO_IN) { v = 0xFFFFFFFF; memcpy(d, &v, sz); continue; }
                memcpy(&v, d, sz);
                /* as the bench: the dword on the bus, the port's byte lanes, the rest of the dword as the processor drives it (here 0) */
                unsigned p = port & ~3u;
                if (p == 0xE4 && getenv("PTCHK") && (v >> 16) == 0xCA00) {      /* a random program must leave its page tables alone */
                    static uint32_t pt0[128]; static int have; uint32_t *pt = (uint32_t *)(mem + 0x1000);
                    if (!have) { memcpy(pt0, pt, sizeof pt0); have = 1; }
                    for (int q = 0; q < 128; q++) if ((pt[q] ^ pt0[q]) & ~0x60u) { printf("PT %02x changed: %08x -> %08x, seen at the end of operation %u\n", q, pt0[q], pt[q], v & 0xFFFF); pt0[q] = pt[q]; }
                }
                if (p == 0xE4) { words++; if (!quiet) printf("%08x\n", v << (8 * (port & 3))); }
                else if (p == 0xE0) { v &= 0xFF; if (v == 1 || v == 0xFF) { printf("%s words %ld signals %ld\n", v == 1 ? "PASS" : "FAIL", words, sigs); return v == 1 ? 0 : 1; } }
                else if (p == 0xF4) vec = v & 0xFF;
                else if (p == 0xE8) { sigs++; if ((v & 0xFF) == 2) { if (ioctl(cpu, KVM_NMI) < 0) die("nmi"); } else if ((v & 0xFF) >= 1 && (v & 0xFF) <= 4) waits = 1; }
            }
            break; }
        case KVM_EXIT_HLT:
            if ((conth && hlts++ < 1000) || waits) { if (waits && !run->ready_for_interrupt_injection && !conth) { printf("HLT words %ld signals %ld\n", words, sigs); return 2; } continue; }
            printf("HLT words %ld signals %ld\n", words, sigs); return 2;
        case KVM_EXIT_SHUTDOWN: printf("SHUTDOWN words %ld signals %ld\n", words, sigs); return 2;
        case KVM_EXIT_MMIO: if (!run->mmio.is_write) memset(run->mmio.data, 0xFF, 8); break;
        case KVM_EXIT_INTR: case KVM_EXIT_IRQ_WINDOW_OPEN: break;
        case KVM_EXIT_FAIL_ENTRY: printf("FAIL_ENTRY %llx\n", (unsigned long long)run->fail_entry.hardware_entry_failure_reason); return 2;
        case KVM_EXIT_INTERNAL_ERROR: ioctl(cpu, KVM_GET_REGS, &g); ioctl(cpu, KVM_GET_SREGS, &s);
            printf("INTERNAL_ERROR %u cs %04x eip %08llx words %ld\n", run->internal.suberror, s.cs.selector, (unsigned long long)g.rip, words); return 2;
        default: printf("exit reason %u words %ld\n", run->exit_reason, words); return 2;
        }
    }
}
