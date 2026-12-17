// alu.sv against alu_alt.sv: every operation and size on pairs of corner values, then random operands (argument: how many).
#include "Vtb_alu_alt.h"
#include "verilated.h"
#include <cstdint>
#include <cstdio>
#include <cstdlib>

static uint64_t state = 0x9e3779b97f4a7c15ull;
static uint32_t rnd() {
    state ^= state << 13;
    state ^= state >> 7;
    state ^= state << 17;
    return (uint32_t)(state >> 16);
}

static const uint32_t corner[] = {
    0, 1, 2, 3, 5, 6, 9, 0xA, 0xF, 0x10, 0x7F, 0x80, 0x81, 0x99, 0x9A, 0xF9, 0xFA, 0xFE, 0xFF, 0x100, 0x106, 0x7FFF, 0x8000,
    0x8001, 0xFFFE, 0xFFFF, 0x10000, 0x7FFFFFFE, 0x7FFFFFFF, 0x80000000, 0x80000001, 0xFFFFFF7F, 0xFFFFFF80, 0xFFFF7FFF,
    0xFFFF8000, 0xFFFFFF00, 0xFFFF0000, 0xFFFFFFFD, 0xFFFFFFFE, 0xFFFFFFFF, 0x55555555, 0xAAAAAAAA};

int main(int argc, char **argv) {
    auto contextp = new VerilatedContext;
    contextp->commandArgs(argc, argv);
    auto top = new Vtb_alu_alt{contextp};
    long cases = 0, bad = 0;
    auto one = [&](uint32_t src, uint32_t dst, int op, int size, uint32_t flags, int carry) {
        top->op = op;
        top->src = src;
        top->dst = dst;
        top->op_size = size;
        top->flags = flags;
        top->update_carry = carry;
        top->eval();
        cases++;
        if ((top->bad_result || top->bad_flags) && (bad++ < 12))
            printf("op %02x size %d src %08x dst %08x flags %08x carry %d: alu %08x %08x, alu_alt %08x %08x\n", op, size, src,
                   dst, flags, carry, top->result, top->flags_out, top->result_alt, top->flags_alt);
    };
    for (int op = 0; op < 32; op++)
        for (int size = 0; size < 3; size++)
            for (int k = 0; k < 8; k++)
                for (uint32_t a : corner)
                    for (uint32_t b : corner)
                        one(a, b, op, size, (rnd() & ~0x11u) | (k & 1) | ((k & 2) << 3), k >> 2);
    long count = (argc > 1) ? atol(argv[1]) : 5000000;
    for (long i = 0; i < count; i++) {
        uint32_t r = rnd(), a = rnd(), b = rnd(), m = rnd();
        switch (m & 7) {
            case 1: b = a ^ (1u << (m >> 27)); break;
            case 2: b = ~a + ((m >> 8) & 3); break;
            case 3: a &= 0xff; b &= 0xff; break;
            case 4: a &= 0xffff; b &= 0xffff; break;
            case 5: b = a; break;
            default: break;
        }
        one(a, b, r & 31, ((r >> 5) & 0xff) % 3, rnd(), (r >> 13) & 1);
    }
    printf("ALU units: %ld cases, %ld differences: %s\n", cases, bad, bad ? "FAIL" : "PASS");
    delete top;
    delete contextp;
    return bad != 0;
}
