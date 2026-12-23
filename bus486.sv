//
// bus486: the external bus of a 486 board, for the pacer (P2i Lab)
//
// The Intel486 clock counts that pace486 charges assume that code and data hit the 8 KB
// internal cache and that the write buffers are never full (Intel486 Programmer's Reference
// Manual, appendix E, "Instruction Clock Count Assumptions" 1, 3, 6, 7). On a real board the
// CPU waits for its bus: every write goes out (the internal cache is write-through), a line
// that is not in the cache is filled by a burst, the video memory and the I/O ports answer
// slowly. A 486DX2-66, whose core runs at twice its 33 MHz bus, is therefore far below its
// clock counts on code that writes much or runs once: in TOPBENCH's database of real PCs it
// is hardly faster than a 486DX-33 on the Opcodes and MemEA tests.
//
// This module keeps what such a board's timing depends on and charges the pacer the waits:
//  - a shadow of the 486's internal cache: 8 KB unified, 4 ways of 128 sets, 16-byte lines,
//    the 486's pseudo-LRU (an invalid way first, else B0 picks the pair, B1 / B2 the way),
//    write-through without allocation on a write. It is looked up with the physical line of
//    every cacheable data read, direct load and code line z486 makes (a repeated lookup of a
//    line hits, so a load z486 replays costs nothing more). z486's own caches are larger and
//    split: they do not tell what a 486 misses.
//  - the bus: the time until it is free (busy) and the end of each of the four write buffers,
//    as countdowns that the pacer's payment (the 486 time that elapses) brings down, to the
//    pacer's credit floor at most (the CPU is never further behind its schedule).
// One bus event is worked out every other cycle:
//  - a write (cacheable or to the video memory) is posted: the CPU waits only when the four
//    buffers are pending, until the oldest ends; it then holds the bus for W bus clocks (the
//    video memory: VGA_NS);
//  - a data read that misses waits for the bus and its first transfer (R bus clocks); the
//    line fill keeps the bus for R + 3B;
//  - a code line that misses is filled the same way. The 486 prefetches: the line after the
//    one the CPU starts is fetched while that one executes, so a line z486 asks for right
//    after the line before it (the next 16 bytes) is filled from the CPU's place at that
//    earlier request, and the CPU waits only for what is left of the fill when it gets
//    there; the first line after a jump waits for its first two transfers (R + B). LEAD
//    clocks more are hidden by the 32-byte queue;
//  - a read of the video memory waits for VGA_NS, an I/O access for IO_NS (0: not modelled,
//    the pacer's IN / OUT counts only).
// The CPU's place on the 486 schedule is the pacer's debt (positive: ahead, held; negative:
// behind) plus the wait charged in the cycle before. A wait is the time from that place to the
// moment the bus delivers; it is charged to the pacer like an instruction's clocks. The video
// memory window (A0000h-BFFFFh) is never cacheable; z486 sends its accesses around the L1
// (as those to addresses without RAM, ramin, 2026-12-23, which are charged like the video memory's: on a real board nothing answers there)
// (unc_*).
//
// Units: 1/256 clock of the 486 core (the pacer counts 1/65536 half clocks: >> 9), 22 bits
// signed. Written in the SystemVerilog that Quartus 17 takes (no casts, no typedef'd nets).
//
// The two boards, from TOPBENCH's database of real PCs (whole-system simulation of TOPBENCH 0.40b
// on the user's disk, 2026-11-30):
//  - 486DX-33: the 1995 board of the database's "486dx-33 Clone" (UM8498F, 256 KB L2, EDO):
//    bursts 2-1-1-1, writes 3 clocks. Simulated 142/41/46/152/43 us (MemTest, MemEA, Opcodes,
//    VidMem, 3DGames), score 128; the real one 143/31/44/143/43, 130 (MemEA: z486's own speed).
//  - 486DX2-66: a typical 1993-94 board (the PCI 486-66 clones, IBM EduQuest 55, Compaq):
//    bursts 3-2-2-2, writes 3 bus clocks. Simulated 86/46/37/151/32, score 175 (2-1-1-1 gave
//    84/34/29/176/25); the real ones 80-90 / 41-77 / 41-57 / 84-228 / 30-38, 170-218.
module bus486 #(
    parameter integer R_BUS     = 2,     // 486DX-33 board: bus clocks of the first transfer of a read
    parameter integer B_BUS     = 1,     //   bus clocks of each further transfer of a burst
    parameter integer W_BUS     = 3,     //   bus clocks of a write
    parameter integer R_BUS2    = 3,     // 486DX2-66 board: the same
    parameter integer B_BUS2    = 2,
    parameter integer W_BUS2    = 3,
    parameter integer VGA_NS    = 390,   // a video memory access
    parameter integer IO_NS     = 0,     // an I/O access beyond the pacer's IN / OUT counts
    parameter integer LEAD      = 0,     // core clocks of a code fill the prefetch queue hides
    parameter integer CREDIT    = 128    // the pacer's PACE_CREDIT (clocks)
) (
    input  logic        clk,
    input  logic        reset_n,
    input  logic        on,              // the pacer is on
    input  logic        dx2,             // the core runs at twice the bus (486DX2), else at it
    input  logic signed [29:0] debt,     // the pacer's debt (1/65536 half clocks)
    input  logic signed [29:0] pay,      // what the pacer pays this cycle (same units, >= 0)

    // accesses (registered taps, one cycle after they are accepted)
    input  logic        rd_v,            // a cacheable data read (demand path)
    input  logic [27:0] rd_line,         //   physical address [31:4]
    input  logic        rd2_v,           // a direct load resolving
    input  logic [27:0] rd2_line,
    input  logic        wr_v,            // a cacheable write
    input  logic        code_v,          // a code line
    input  logic [27:0] code_line,
    input  logic        unc_v,           // an access around the L1: video memory or I/O
    input  logic        unc_wr,
    input  logic        unc_io,
    input  logic        st_dump,         // (simulation) print the statistics

    output logic signed [29:0] chg       // the wait to charge (pacer units), this cycle
);

//------------------------------------------------------------------------------ parameters

localparam integer FB = 8;                                         // fraction bits of a clock
localparam logic signed [21:0] FLOOR    = -(CREDIT * 256);
localparam logic signed [21:0] WAIT_MAX = 22'sd524288;             // 2048 clocks at most

// the core at 66.67 (DX2) or 33.33 MHz (DX): ns to 1/256 clocks (mhz3 = 3 x MHz)
function automatic integer ns_units(input integer ns, input integer mhz3);
    ns_units = (ns * 256 * mhz3 + 1500) / 3000;
endfunction

// The waits per setting, from the parameters; the simulation may set them (+bus_*). In
// synthesis these variables keep their initial values: constants.
logic signed [21:0] r1 = R_BUS * 256,                 r2 = 2 * R_BUS2 * 256;
logic signed [21:0] j1 = (R_BUS + B_BUS) * 256,       j2 = 2 * (R_BUS2 + B_BUS2) * 256;
logic signed [21:0] f1 = (R_BUS + 3 * B_BUS) * 256,   f2 = 2 * (R_BUS2 + 3 * B_BUS2) * 256;
logic signed [21:0] w1 = W_BUS * 256,                 w2 = 2 * W_BUS2 * 256;
logic signed [21:0] v1 = ns_units(VGA_NS, 100),       v2 = ns_units(VGA_NS, 200);
logic signed [21:0] i1 = ns_units(IO_NS, 100),        i2 = ns_units(IO_NS, 200);
logic signed [21:0] ld = LEAD * 256;
logic               io_on   = (IO_NS != 0);
logic               off_sim = 1'b0;
// synthesis translate_off
initial begin
    int r, b, w, r2_, b2_, w2_, vns, ins, lead;
    r = R_BUS; b = B_BUS; w = W_BUS; r2_ = R_BUS2; b2_ = B_BUS2; w2_ = W_BUS2;
    vns = VGA_NS; ins = IO_NS; lead = LEAD;
    // +bus_r / b / w set both boards; +bus_r2 / b2 / w2 the 486DX2-66 board after them
    if ($value$plusargs("bus_r=%d", r)) r2_ = r;
    if ($value$plusargs("bus_b=%d", b)) b2_ = b;
    if ($value$plusargs("bus_w=%d", w)) w2_ = w;
    void'($value$plusargs("bus_r2=%d", r2_));
    void'($value$plusargs("bus_b2=%d", b2_));
    void'($value$plusargs("bus_w2=%d", w2_));
    void'($value$plusargs("bus_vga_ns=%d", vns));
    void'($value$plusargs("bus_io_ns=%d", ins));
    void'($value$plusargs("bus_lead=%d", lead));
    off_sim = $test$plusargs("bus_off");
    r1 = r * 256;           r2 = 2 * r2_ * 256;
    j1 = (r + b) * 256;     j2 = 2 * (r2_ + b2_) * 256;
    f1 = (r + 3 * b) * 256; f2 = 2 * (r2_ + 3 * b2_) * 256;
    w1 = w * 256;           w2 = 2 * w2_ * 256;
    v1 = ns_units(vns, 100); v2 = ns_units(vns, 200);
    i1 = ns_units(ins, 100); i2 = ns_units(ins, 200);
    ld = lead * 256;
    io_on = (ins != 0);
    if (!off_sim)
        $display("[bus486] 486DX-33 board %0d-%0d write %0d, 486DX2-66 board %0d-%0d write %0d (bus clocks), video %0d ns, I/O %0d ns, lead %0d clocks",
                 r, b, w, r2_, b2_, w2_, vns, ins, lead);
    else
        $display("[bus486] off (+bus_off)");
end
// synthesis translate_on

wire signed [21:0] c_r    = dx2 ? r2 : r1;      // the first transfer of a read
wire signed [21:0] c_jmp  = dx2 ? j2 : j1;      // the first two transfers (a jump's target line)
wire signed [21:0] c_fill = dx2 ? f2 : f1;      // a line fill
wire signed [21:0] c_w    = dx2 ? w2 : w1;      // a write
wire signed [21:0] c_vga  = dx2 ? v2 : v1;      // a video memory access
wire signed [21:0] c_io   = dx2 ? i2 : i1;      // an I/O access

wire        run    = on && !off_sim;

//------------------------------------------------------------------------------ shadow cache

// One set, 91 bits: [90:88] the pseudo-LRU bits B2 B1 B0, [87:84] the valid bits of ways 3..0,
// then the tags [31:11] of ways 3, 2, 1, 0 ([83:63], [62:42], [41:21], [20:0]).
(* ramstyle = "M10K, no_rw_check" *) logic [90:0] sh_mem [0:127];
logic [6:0]  clr_idx;            // the clear sweep after a reset
logic        clr_on;

// The lookup requests: data reads (demand or direct) and code lines, each in a 2-entry
// queue; one lookup per cycle, by turns when both wait.
logic [27:0] dq_line [0:1];
logic [1:0]  dq_n;
logic [27:0] cq_line [0:1];
logic [1:0]  cq_n;
logic        turn_code;
// The video memory window never reaches here for data (z486 routes it around the L1 and a
// direct load of it does not resolve); a code fetch there would, and is left out too.
function automatic logic is_vga(input logic [27:0] l);
    is_vga = (l[27:13] == 15'h0005);             // A0000h-BFFFFh
endfunction

wire         take_code = (cq_n != 2'd0) && (turn_code || dq_n == 2'd0);
wire         take_data = (dq_n != 2'd0) && !take_code;
wire         look      = run && !clr_on && (take_code || take_data);
wire  [27:0] look_line = take_code ? cq_line[0] : dq_line[0];

logic        dq_drop, cq_drop;   // (statistics) a request lost to a full queue
always_ff @(posedge clk) begin
    if (!reset_n || !run) begin
        dq_n      <= 2'd0;
        cq_n      <= 2'd0;
        turn_code <= 1'b0;
        dq_drop   <= 1'b0;
        cq_drop   <= 1'b0;
    end else begin
        logic [1:0]  n;
        logic [27:0] q0, q1;
        // data: pop, then push the demand read and the direct load
        n = dq_n; q0 = dq_line[0]; q1 = dq_line[1];
        if (look && take_data) begin q0 = q1; n = n - 2'd1; end
        dq_drop <= 1'b0;
        if (rd_v && !is_vga(rd_line)) begin
            if (n == 2'd0) begin q0 = rd_line; n = 2'd1; end
            else if (n == 2'd1) begin q1 = rd_line; n = 2'd2; end
            else dq_drop <= 1'b1;
        end
        if (rd2_v && !is_vga(rd2_line)) begin
            if (n == 2'd0) begin q0 = rd2_line; n = 2'd1; end
            else if (n == 2'd1) begin q1 = rd2_line; n = 2'd2; end
            else dq_drop <= 1'b1;
        end
        dq_n <= n; dq_line[0] <= q0; dq_line[1] <= q1;
        // code
        n = cq_n; q0 = cq_line[0]; q1 = cq_line[1];
        if (look && take_code) begin q0 = q1; n = n - 2'd1; end
        cq_drop <= 1'b0;
        if (code_v && !is_vga(code_line)) begin
            if (n == 2'd0) begin q0 = code_line; n = 2'd1; end
            else if (n == 2'd1) begin q1 = code_line; n = 2'd2; end
            else cq_drop <= 1'b1;
        end
        cq_n <= n; cq_line[0] <= q0; cq_line[1] <= q1;
        if (look) turn_code <= !take_code;
    end
end

// stage L1: the set read (registered RAM output), the request kept
logic        l1_v, l1_code;
logic [27:0] l1_line;
logic [90:0] sh_q;
always_ff @(posedge clk) begin
    sh_q    <= sh_mem[look_line[6:0]];
    l1_v    <= look;
    l1_code <= take_code;
    l1_line <= look_line;
end

// The set written in the previous cycle (its read in that cycle returned the old one).
logic        fw_v;
logic [6:0]  fw_idx;
logic [90:0] fw_set;

// stage L1: compare, pick the way, write the set back
logic [90:0] cur;
logic [3:0]  hit_w;
logic        hit;
logic [1:0]  way;
logic [90:0] nxt;
wire  [20:0] l1_tag = l1_line[27:7];
always_comb begin
    cur   = (fw_v && fw_idx == l1_line[6:0]) ? fw_set : sh_q;
    hit_w = {cur[87] && cur[83:63] == l1_tag, cur[86] && cur[62:42] == l1_tag,
             cur[85] && cur[41:21] == l1_tag, cur[84] && cur[20:0]  == l1_tag};
    hit   = |hit_w;
    if (hit)
        way = hit_w[0] ? 2'd0 : hit_w[1] ? 2'd1 : hit_w[2] ? 2'd2 : 2'd3;
    else if (!cur[84]) way = 2'd0;
    else if (!cur[85]) way = 2'd1;
    else if (!cur[86]) way = 2'd2;
    else if (!cur[87]) way = 2'd3;
    else               way = !cur[88] ? (cur[89] ? 2'd1 : 2'd0)
                                      : (cur[90] ? 2'd3 : 2'd2);
    nxt = cur;
    if (!hit) begin
        case (way)
            2'd0:    begin nxt[84] = 1'b1; nxt[20:0]  = l1_tag; end
            2'd1:    begin nxt[85] = 1'b1; nxt[41:21] = l1_tag; end
            2'd2:    begin nxt[86] = 1'b1; nxt[62:42] = l1_tag; end
            default: begin nxt[87] = 1'b1; nxt[83:63] = l1_tag; end
        endcase
    end
    // the way used: B0 then points to the other pair, B1 / B2 to the other way of its pair
    case (way)
        2'd0:    begin nxt[88] = 1'b1; nxt[89] = 1'b1; end
        2'd1:    begin nxt[88] = 1'b1; nxt[89] = 1'b0; end
        2'd2:    begin nxt[88] = 1'b0; nxt[90] = 1'b1; end
        default: begin nxt[88] = 1'b0; nxt[90] = 1'b0; end
    endcase
end

always_ff @(posedge clk) begin
    if (clr_on)
        sh_mem[clr_idx] <= 91'd0;
    else if (l1_v)
        sh_mem[l1_line[6:0]] <= nxt;
    fw_v   <= l1_v && !clr_on;
    fw_idx <= l1_line[6:0];
    fw_set <= nxt;
end

// A reset invalidates the cache, as on a 486 (a sweep of 128 cycles; lookups wait for it).
always_ff @(posedge clk) begin
    if (!reset_n) begin
        clr_on  <= 1'b1;
        clr_idx <= 7'd0;
    end else if (clr_on) begin
        clr_idx <= clr_idx + 7'd1;
        if (clr_idx == 7'd127) clr_on <= 1'b0;
    end
end

// To the bus: a data read that misses, and every code line (hit or miss: its time places the
// next line's prefetch), with "the line after the previous code line" (one per cycle at most).
logic [27:0] last_code;
always_ff @(posedge clk) if (l1_v && l1_code) last_code <= l1_line;
wire         ev_v    = l1_v && (l1_code || !hit);
wire  [2:0]  ev_info = {l1_code, hit, l1_line == last_code + 28'd1};   // code, hit, sequential

//------------------------------------------------------------------------------ the bus

localparam logic [2:0] E_WR = 3'd0, E_RD = 3'd1, E_CODE = 3'd2, E_VGA_WR = 3'd3, E_VGA_RD = 3'd4,
                       E_IO = 3'd5;

// events waiting for the bus: writes are counted, misses / code lines and accesses around the
// L1 queued
logic [3:0]  wr_pend;
logic [2:0]  mq_n;
logic [2:0]  mq_info [0:3];      // code, hit, sequential
logic [1:0]  uq_n;
logic [1:0]  uq_kind [0:1];      // 0 video write, 1 video read, 2 I/O
logic        wr_drop, mq_drop, uq_drop;

// the bus state: countdowns, down to FLOOR; cp: the CPU's place at the last code line
logic signed [21:0] busy;
logic signed [21:0] wb [0:3];
logic signed [21:0] cp;

// The CPU's place: the debt, and the wait charged in the cycle before (not in the debt yet).
wire  signed [21:0] debt_b  = {debt[29], debt[29:9]};
wire  signed [21:0] chg_b   = {chg[29], chg[29:9]};
wire  signed [21:0] c_now   = debt_b + chg_b;
wire  signed [29:0] pay_rnd = pay + 30'sd256;
wire  signed [21:0] pay_b   = {pay_rnd[29], pay_rnd[29:9]};

// stages B1 and B2: an event every other cycle
logic        b1_v;
logic [2:0]  b2_kind;
logic signed [21:0] b2_c, b2_busy, b2_wait, b2_first, b2_dur, b2_from;
logic [1:0]  b2_slot;
logic        b2_hit;
logic signed [21:0] pay_r;

wire         have_u  = uq_n != 2'd0;
wire         have_m  = mq_n != 3'd0;
wire         have_w  = wr_pend != 4'd0;
wire         start   = run && !b1_v && (have_u || have_m || have_w);
wire  [2:0]  kind    = have_u ? ((uq_kind[0] == 2'd0) ? E_VGA_WR :
                                 (uq_kind[0] == 2'd1) ? E_VGA_RD : E_IO) :
                       have_m ? (mq_info[0][2] ? E_CODE : E_RD) : E_WR;
wire         posted  = kind == E_WR || kind == E_VGA_WR;
wire         m_hit   = mq_info[0][1];
wire         m_seq   = mq_info[0][0];

// the write buffers at the CPU's place: pending ones, the oldest, a free one
wire  [3:0]  pend    = {wb[3] > c_now, wb[2] > c_now, wb[1] > c_now, wb[0] > c_now};
wire  [1:0]  old01   = (wb[1] < wb[0]) ? 2'd1 : 2'd0;
wire  [1:0]  old23   = (wb[3] < wb[2]) ? 2'd3 : 2'd2;
wire  [1:0]  oldest  = (wb[old23] < wb[old01]) ? old23 : old01;
wire  [1:0]  free_i  = !pend[0] ? 2'd0 : !pend[1] ? 2'd1 : !pend[2] ? 2'd2 : 2'd3;

// stage B2's arithmetic (times from B1's cycle). b2_from: when the transfer may start (the
// CPU's place, after the wait for a write buffer; for a code line that follows the previous
// one, the CPU's place at that earlier line, when the 486 started prefetching this one).
wire  signed [21:0] t_start = (b2_from > b2_busy) ? b2_from : b2_busy;
wire  signed [21:0] t_end   = t_start + b2_dur;
wire  signed [21:0] w_raw   = t_start + b2_first - b2_c - ((b2_kind == E_CODE) ? ld : 22'sd0);
wire  signed [21:0] wait_a  = (b2_kind == E_WR || b2_kind == E_VGA_WR) ? b2_wait :
                              (b2_kind == E_CODE && b2_hit) ? 22'sd0 :
                              ((w_raw > 22'sd0) ? w_raw : 22'sd0);
wire  signed [21:0] wait_b2 = (wait_a > WAIT_MAX) ? WAIT_MAX : wait_a;
// the new countdowns, from the next cycle: two payments since B1
wire  signed [21:0] end_now = t_end - pay_r - pay_b;
wire  signed [21:0] c_next  = b2_c + wait_b2 - pay_r - pay_b;  // the CPU's place, for the next code line

function automatic logic signed [21:0] run_down(input logic signed [21:0] x,
                                                input logic signed [21:0] p);
    logic signed [21:0] y;
    y = x - p;
    run_down = (y < FLOOR) ? FLOOR : y;
endfunction
function automatic logic signed [21:0] at_least_floor(input logic signed [21:0] x);
    at_least_floor = (x < FLOOR) ? FLOOR : x;
endfunction

always_ff @(posedge clk) begin
    if (!reset_n || !run) begin
        wr_pend <= 4'd0;
        mq_n    <= 3'd0;
        uq_n    <= 2'd0;
        busy    <= FLOOR;
        cp      <= FLOOR;
        wb[0]   <= FLOOR;
        wb[1]   <= FLOOR;
        wb[2]   <= FLOOR;
        wb[3]   <= FLOOR;
        b1_v    <= 1'b0;
        pay_r   <= 22'sd0;
        chg     <= 30'sd0;
        wr_drop <= 1'b0;
        mq_drop <= 1'b0;
        uq_drop <= 1'b0;
    end else begin
        logic [3:0] nw;
        logic [2:0] m;
        logic [2:0] i0, i1, i2, i3;
        logic [1:0] n;
        logic [1:0] u0, u1, k;
        pay_r <= pay_b;
        // the countdowns run down
        busy  <= run_down(busy, pay_b);
        cp    <= run_down(cp, pay_b);
        wb[0] <= run_down(wb[0], pay_b);
        wb[1] <= run_down(wb[1], pay_b);
        wb[2] <= run_down(wb[2], pay_b);
        wb[3] <= run_down(wb[3], pay_b);
        // queues: pop at B1, push the new events
        nw = wr_pend;
        if (start && kind == E_WR) nw = nw - 4'd1;
        wr_drop <= 1'b0;
        if (wr_v) begin
            if (nw != 4'd15) nw = nw + 4'd1; else wr_drop <= 1'b1;
        end
        wr_pend <= nw;
        m = mq_n; i0 = mq_info[0]; i1 = mq_info[1]; i2 = mq_info[2]; i3 = mq_info[3];
        if (start && !have_u && have_m) begin i0 = i1; i1 = i2; i2 = i3; m = m - 3'd1; end
        mq_drop <= 1'b0;
        if (ev_v) begin
            case (m)
                3'd0: i0 = ev_info;
                3'd1: i1 = ev_info;
                3'd2: i2 = ev_info;
                3'd3: i3 = ev_info;
                default: ;
            endcase
            if (m != 3'd4) m = m + 3'd1; else mq_drop <= 1'b1;
        end
        mq_n <= m; mq_info[0] <= i0; mq_info[1] <= i1; mq_info[2] <= i2; mq_info[3] <= i3;
        n = uq_n; u0 = uq_kind[0]; u1 = uq_kind[1];
        if (start && have_u) begin u0 = u1; n = n - 2'd1; end
        uq_drop <= 1'b0;
        k = unc_io ? 2'd2 : unc_wr ? 2'd0 : 2'd1;
        if (unc_v && (!unc_io || io_on)) begin
            if (n == 2'd0) begin u0 = k; n = 2'd1; end
            else if (n == 2'd1) begin u1 = k; n = 2'd2; end
            else uq_drop <= 1'b1;
        end
        uq_n <= n; uq_kind[0] <= u0; uq_kind[1] <= u1;

        // stage B1: the event, the CPU's place, the bus and the buffers
        b1_v <= start;
        if (start) begin
            b2_kind  <= kind;
            b2_c     <= c_now;
            b2_busy  <= busy;
            b2_hit   <= m_hit;
            b2_wait  <= (posted && &pend) ? wb[oldest] - c_now : 22'sd0;
            b2_from  <= (posted && &pend) ? wb[oldest] :
                        (kind == E_CODE && m_seq) ? cp : c_now;
            b2_slot  <= &pend ? oldest : free_i;
            b2_first <= (kind == E_RD) ? c_r : (kind == E_CODE) ? (m_seq ? c_fill : c_jmp) :
                        (kind == E_VGA_RD) ? c_vga : (kind == E_IO) ? c_io : 22'sd0;
            b2_dur   <= (kind == E_WR) ? c_w : (kind == E_RD || kind == E_CODE) ? c_fill :
                        (kind == E_IO) ? c_io : c_vga;
        end
        // stage B2: the wait, the bus and the buffer it takes; a code line places the next
        chg <= 30'sd0;
        if (b1_v) begin
            chg <= {wait_b2[20:0], 9'd0};
            if (!(b2_kind == E_CODE && b2_hit))
                busy <= at_least_floor(end_now);
            if (b2_kind == E_WR || b2_kind == E_VGA_WR)
                wb[b2_slot] <= at_least_floor(end_now);
            if (b2_kind == E_CODE)
                cp <= at_least_floor(c_next);
        end
    end
end

// synthesis translate_off
// Statistics: lookups, misses, events and the clocks charged; printed when a bench program
// reports its end (OUT to port E0h, as pace486's statistics) and every 2^24 cycles.
longint st_look, st_miss_d, st_miss_c, st_wr, st_vga, st_io, st_drop, st_chg_units, st_cyc;
initial begin st_look = 0; st_miss_d = 0; st_miss_c = 0; st_wr = 0; st_vga = 0; st_io = 0;
              st_drop = 0; st_chg_units = 0; st_cyc = 0; end
always_ff @(posedge clk) begin
    st_cyc <= st_cyc + 1;
    if (reset_n && run) begin
        if (l1_v) st_look <= st_look + 1;
        if (l1_v && !hit && !l1_code) st_miss_d <= st_miss_d + 1;
        if (l1_v && !hit && l1_code)  st_miss_c <= st_miss_c + 1;
        if (wr_v) st_wr <= st_wr + 1;
        if (unc_v && !unc_io) st_vga <= st_vga + 1;
        if (unc_v && unc_io) st_io <= st_io + 1;
        if (dq_drop || cq_drop || wr_drop || mq_drop || uq_drop) st_drop <= st_drop + 1;
        st_chg_units <= st_chg_units + longint'(chg);
    end
    if (run && (st_dump || st_cyc[23:0] == 24'hFFFFFF))
        $display("bus486: lookups %0d data_misses %0d code_misses %0d writes %0d video %0d io %0d drops %0d charged_clocks %0d",
                 st_look, st_miss_d, st_miss_c, st_wr, st_vga, st_io, st_drop,
                 st_chg_units / 131072);
end
// synthesis translate_on

endmodule
