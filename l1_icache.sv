//
// L1 Instruction Cache
// Read-only physically indexed, physically tagged instruction cache
//
`include "z486_platform.svh"
module l1_icache #(
    // 8KB icache (128 sets x 4 ways x 16 B); use SET_BITS=8 for 16KB.
    parameter integer SET_BITS = 7,
    parameter ENABLE_SHARED_MAILBOX = 0
) (
    input         clk,
    input         reset,

    // CPU side — physical read request/response.
    input  [31:0] cpu_addr,
    output [127:0] cpu_line,
    input         cpu_valid,
    output        cpu_ready,
    output        cpu_resp_valid,

    // Memory side.
    output [31:0] mem_addr,
    input  [31:0] mem_dout,
    input [127:0] mem_line_dout,
    output  [3:0] mem_be,
    output  [7:0] mem_burstcount,
    input         mem_busy,
    input         mem_hold,            // P2i Lab (icearly): a store to the fill's line is not in memory yet
    output        mem_valid,
    input         mem_ready,
    input         mem_resp_valid,
    input         mem_line_resp_valid,
    // P2i Lab (fline): the line a fill reads (address bits 11:4), for the data cache's store queue
    output  [7:0] fill_idx,

    // CPU stores patch matching cached words; external DMA writes only
    // invalidate. Separate addresses keep DMA out of the hit-response cone.
    input  [31:0] patch_addr,
    input  [31:0] patch_data,
    input   [3:0] patch_be,
    input         patch_valid,
    input         store_waits,         // P2i Lab (spopen): a store that waits in the data cache will write at patch_addr
    input  [31:0] invalidate_addr,
    input         invalidate_valid,

    input         vid_go,              // P2i Lab (vidcode): the program needs the bytes of the line asked for: read it from the video memory too
    output        cpu_vid_ref,         //   with cpu_resp_valid: a line of the video memory, not read (cpu_line says nothing)

    input         cache_enable
);

localparam integer WORD_OFFSET_BITS = 2;
localparam integer BYTE_OFFSET_BITS = 2;
localparam integer LINE_OFFSET_BITS = WORD_OFFSET_BITS + BYTE_OFFSET_BITS;
localparam integer NUM_SETS = 1 << SET_BITS;
localparam integer PHYS_ADDR_BITS = 27; // maximum supported RAM is 128MB
localparam integer TAG_BITS = PHYS_ADDR_BITS - LINE_OFFSET_BITS - SET_BITS;
localparam integer SET_LSB = LINE_OFFSET_BITS;
localparam integer SET_MSB = SET_LSB + SET_BITS - 1;
localparam integer TAG_LSB = SET_MSB + 1;
localparam integer TAG_MSB = PHYS_ADDR_BITS - 1;
localparam integer TAG_RAM_BITS = (TAG_BITS < 16) ? 16 : (TAG_BITS + 1);
localparam integer TAG_VALID_BIT = TAG_BITS;
localparam [SET_BITS-1:0] LAST_SET = SET_BITS'(NUM_SETS - 1);
localparam integer SET_DW_LSB = SET_LSB - BYTE_OFFSET_BITS;
localparam integer SET_DW_MSB = SET_MSB - BYTE_OFFSET_BITS;
localparam integer TAG_DW_LSB = TAG_LSB - BYTE_OFFSET_BITS;
localparam integer TAG_DW_MSB = TAG_MSB - BYTE_OFFSET_BITS;

wire [TAG_BITS-1:0] cpu_tag = cpu_addr[TAG_MSB:TAG_LSB];
wire [SET_BITS-1:0] cpu_set = cpu_addr[SET_MSB:SET_LSB];
wire [TAG_BITS-1:0] patch_tag = patch_addr[TAG_MSB:TAG_LSB];
wire [SET_BITS-1:0] patch_set = patch_addr[SET_MSB:SET_LSB];
wire [WORD_OFFSET_BITS-1:0] patch_word = patch_addr[LINE_OFFSET_BITS-1:BYTE_OFFSET_BITS];
// The prefetcher consumes whole 16-byte lines, so an uncacheable fetch reads
// the full line like a fill and delivers it without installing it.
// P2i Lab (icfar, 2026-12-23): the tags hold 27 address bits (128 MB). A fetch above them took the code of the RAM 128 MB (or a multiple)
// below, and left its own line there, for ever (INVD empties nothing here): such a fetch neither hits nor stays. Between the RAM's end and
// 128 MB a kept line does no harm: nothing is written there, and all ones is what the memory answers. (A line of the video window, A0000h-BFFFFh, is never
// kept: vidcode, below.) +p2i_icfar_off (simulation): as before.
logic icfar_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_icfar_off")) icfar_off_sim = 1'b1;
// synthesis translate_on
wire cpu_uncacheable = !cache_enable || ((|cpu_addr[31:27]) && !icfar_off_sim) ||
                      (ENABLE_SHARED_MAILBOX && (cpu_addr[31:13] == 19'h67));
reg  fill_uncached_r;                  // the current fill must not install
// P2i Lab (vidcode, a correction, both cores, 2026-12-24): CODE IN THE VIDEO MEMORY. A line of A0000h-BFFFFh was asked for like any other, four double
// words in one request, and kept here. Where the VGA answers, the machine gives all ones to such a request (main_memory.sv: one VGA read would leave the
// line waiting, and a line on a wrong path would load the plane latches): code copied there did not run. Where the VGA's mode leaves the window to the
// RAM (A0000h-B7FFFh in a colour text mode) it ran, but the line stayed here, and the writes to the window go round both caches: code written there again ran
// its old bytes. On a PC such a line is read each time, a double word at a time (KEN# is off). nand2mario's text has the same fault.
// Now a line of the window is never kept. And it is not read at once: the prefetch is told so (cpu_vid_ref) and waits until the decoder has nothing left, as
// the fault of a fetch waits; then it asks again with vid_go, and the line comes by four single reads, behind every older write to the window (bus_unit.sv).
// So a line ahead of the program, or on a wrong path, reads no video memory. Everything here comes from registers; a line elsewhere keeps its clocks.
// Check "P2I VIDCODE" (simulation). +p2i_vidcode_off (simulation): as before. +p2i_vidcode_break=N (simulation only, broken versions for the check and the
// tests): 1, the line is kept; 2, all four reads are of its first double word; 3, it is read at once; 4 (the Fast core), the target lines keep it.
logic       vidcode_off_sim = 1'b0;
logic [2:0] vidcode_break_sim = 3'd0;
// synthesis translate_off
initial if ($test$plusargs("p2i_vidcode_off")) vidcode_off_sim = 1'b1;
initial if (!$value$plusargs("p2i_vidcode_break=%d", vidcode_break_sim)) vidcode_break_sim = 3'd0;
// synthesis translate_on
reg  fill_vref_r;                      // the line asked for lies in the window and is not read
reg  fill_vone_r;                      //   or is read, a double word at a time
reg  resp_vref_r;
assign cpu_vid_ref = resp_vref_r;

`Z486_BLOCK_RAM reg [TAG_RAM_BITS-1:0] tag_way0 [0:NUM_SETS-1];
`Z486_BLOCK_RAM reg [TAG_RAM_BITS-1:0] tag_way1 [0:NUM_SETS-1];
`Z486_BLOCK_RAM reg [TAG_RAM_BITS-1:0] tag_way2 [0:NUM_SETS-1];
`Z486_BLOCK_RAM reg [TAG_RAM_BITS-1:0] tag_way3 [0:NUM_SETS-1];
reg [2:0] plru_set [0:NUM_SETS-1];

// P2i Lab (icst2, 2026-12-31): Quartus 17.0 keeps a memory that is written by bytes in block RAMs only when each byte's write is written out (P2I_ICW_WR below; of a loop over the
// bytes it made 32,768 registers a way), and without logic beside them only when a read in the clock of a write to the same word may give anything. Such a read happens (a store's
// second clock can be the clock in which its set is read), but its line is never used: the lookup meets the store (req_snoop_conflict_r) and is read again. In simulation it gives
// the wrong bytes. Check "P2I ICRW".
`Z486_BLOCK_RAM_NO_RW_CHECK reg [15:0][7:0] data_way0 [0:NUM_SETS-1]; // (icst) written by bytes
`Z486_BLOCK_RAM_NO_RW_CHECK reg [15:0][7:0] data_way1 [0:NUM_SETS-1]; // (icst) written by bytes
`Z486_BLOCK_RAM_NO_RW_CHECK reg [15:0][7:0] data_way2 [0:NUM_SETS-1]; // (icst) written by bytes
`Z486_BLOCK_RAM_NO_RW_CHECK reg [15:0][7:0] data_way3 [0:NUM_SETS-1]; // (icst) written by bytes

// Register each complete tag word as one RAM read.  Keeping the valid bit in
// the otherwise unused tag-RAM bit removes four 256-bit register arrays while
// preserving the existing synchronous CPU lookup boundary.
reg [TAG_RAM_BITS-1:0] rd_tag_entry0_r, rd_tag_entry1_r;
reg [TAG_RAM_BITS-1:0] rd_tag_entry2_r, rd_tag_entry3_r;
reg [TAG_RAM_BITS-1:0] snoop_tag_entry0_r, snoop_tag_entry1_r;
reg [TAG_RAM_BITS-1:0] snoop_tag_entry2_r, snoop_tag_entry3_r;
wire [TAG_BITS-1:0] rd_tag0_r = rd_tag_entry0_r[TAG_BITS-1:0];
wire [TAG_BITS-1:0] rd_tag1_r = rd_tag_entry1_r[TAG_BITS-1:0];
wire [TAG_BITS-1:0] rd_tag2_r = rd_tag_entry2_r[TAG_BITS-1:0];
wire [TAG_BITS-1:0] rd_tag3_r = rd_tag_entry3_r[TAG_BITS-1:0];
wire rd_valid0_r = rd_tag_entry0_r[TAG_VALID_BIT];
wire rd_valid1_r = rd_tag_entry1_r[TAG_VALID_BIT];
wire rd_valid2_r = rd_tag_entry2_r[TAG_VALID_BIT];
wire rd_valid3_r = rd_tag_entry3_r[TAG_VALID_BIT];
reg [127:0] rd_line0_r, rd_line1_r, rd_line2_r, rd_line3_r;
reg [2:0] rd_plru_r;

reg        req_valid_r;
reg [31:0] req_addr_r;
reg        req_uncacheable_r;
reg [TAG_BITS-1:0] req_tag_r;
// (req_snoop_conflict_r, the request's tag read raced a snoop's tag clear: icconf, below)
reg [SET_BITS-1:0] req_set_r;

reg        mem_valid_r;
reg [31:0] mem_addr_r;
reg  [7:0] mem_burstcount_r;

assign mem_valid = mem_valid_r;
assign mem_addr = mem_addr_r;
assign fill_idx = req_addr_r[11:4];
assign mem_be = 4'hF;
assign mem_burstcount = mem_burstcount_r;

localparam [2:0] S_RESET_INIT  = 3'd0;
localparam [2:0] S_IDLE        = 3'd1;
localparam [2:0] S_LOOKUP      = 3'd2;
localparam [2:0] S_FILL        = 3'd3;

reg [2:0] state;
reg [SET_BITS-1:0] init_set;
reg [TAG_BITS-1:0] snoop_tag_r;
reg [SET_BITS-1:0] snoop_set_r;
reg snoop_valid_r;
reg [WORD_OFFSET_BITS-1:0] fill_count;
reg [1:0] fill_way;
reg [127:0] fill_line;
reg [15:0] fill_own;                   // P2i Lab (icmerge): fill_line's bytes written by stores
reg fill_requested;
// P2i Lab (icrq, space only, 2026-12-23): the line being filled is the request's, and the request's registers stand still in S_LOOKUP and
// S_FILL (they load in S_IDLE, icap). fill_tag, fill_set and fill_plru_r held copies of them from the lookup on and are read in S_FILL only;
// with the request itself a store and a snoop are each compared once, for the lookup and for the fill. Check "P2I ICRQ" (simulation): the
// former copies in every clock of S_FILL, the former compares in S_LOOKUP. +p2i_icrq_break=N (simulation only, broken versions for it): 1,
// the set's lowest bit is lost; 2, a store to the line in the lookup is not seen.
logic [1:0] icrq_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_icrq_break=%d", icrq_break_sim)) icrq_break_sim = 2'd0;
// synthesis translate_on
wire [SET_BITS-1:0] fill_set = {req_set_r[SET_BITS-1:1], req_set_r[0] && (icrq_break_sim != 2'd1)};
wire [TAG_BITS-1:0] fill_tag = req_tag_r;

reg [127:0] line_r;
reg resp_valid_r;
reg ready_r;

assign cpu_ready = ready_r;

function automatic [1:0] way_encode(input [3:0] hit_vec);
begin
    way_encode = hit_vec[0] ? 2'd0 :
                 hit_vec[1] ? 2'd1 :
                 hit_vec[2] ? 2'd2 : 2'd3;
end
endfunction

// (way_line_mux: icwy, in its check)
// select_word removed: the single-word read path is dead (superseded by the
// 128-bit cpu_line output).

function automatic [2:0] plru_update(input [2:0] plru, input [1:0] way);
begin
    case (way)
        2'd0: plru_update = {plru[2], 1'b1, 1'b1};
        2'd1: plru_update = {plru[2], 1'b0, 1'b1};
        2'd2: plru_update = {1'b1, plru[1], 1'b0};
        default: plru_update = {1'b0, plru[1], 1'b0};
    endcase
end
endfunction

function automatic [1:0] plru_victim(input [2:0] plru);
begin
    if (!plru[0])
        plru_victim = plru[1] ? 2'd1 : 2'd0;
    else
        plru_victim = plru[2] ? 2'd3 : 2'd2;
end
endfunction

wire [3:0] lookup_hit_vec = {
    rd_valid3_r && (rd_tag3_r == req_tag_r),
    rd_valid2_r && (rd_tag2_r == req_tag_r),
    rd_valid1_r && (rd_tag1_r == req_tag_r),
    rd_valid0_r && (rd_tag0_r == req_tag_r)
};
wire lookup_hit = |lookup_hit_vec;
wire [1:0] lookup_way = way_encode(lookup_hit_vec);
// P2i Lab (icwy, space only, 2026-12-23): the line of the way that hit goes through two gates of 5 inputs a bit (two bits in one ALM), and the
// second one takes the fill's line too (cpu_line, below); it was one of 6 inputs and one behind it, and the hits were coded into a way's
// number first. The same choice: the first way that hits, way 3 when none of the others does. Check "P2I ICWY" (simulation): the former
// line, in every clock of a lookup. +p2i_icwy_break=1 (simulation only, a broken version for it): way 2 is read as way 3.
logic icwy_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_icwy_break")) icwy_break_sim = 1'b1;
// synthesis translate_on
// P2i Lab (ichcpy, timing only, 2026-12-24): the way that hits is the last thing known of the line, and the decode ROMs' next address and the
// queue wait for it: the hits of ways 0, 1 and 2 had 130 readers each, all over the line. Each compare stands in six kept parts (three bits
// of the tag each, the valid bit in the last), and the gate that joins them stands four times a way, once beside each word of the line. The
// hit itself, the way's number and the fill keep lookup_hit_vec. Checks "P2I ICHCPY" (simulation): the copies are lookup_hit_vec in every
// clock with a lookup; ICWY, the line, as before. +p2i_ichcpy_break=N (simulation only, broken versions for it): 1, the valid bit is not
// asked for way 0; 2, the tag's lowest three bits are not compared for way 1.
logic [1:0] ichcpy_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_ichcpy_break=%d", ichcpy_break_sim)) ichcpy_break_sim = 2'd0;
// synthesis translate_on
localparam integer TAG_X = (TAG_BITS > 17) ? TAG_BITS : 17;     // (the unit tests build caches of 8 sets: 20 bits)
function automatic [5:0] tag_parts(input valid, input [TAG_BITS-1:0] a, input [TAG_BITS-1:0] b);
    reg [TAG_X:0] x;                                           // the bits that differ, and "no line here"
begin
    x = {!valid, {(TAG_X-TAG_BITS){1'b0}}, a ^ b};
    tag_parts = {!(|x[TAG_X:15]), !(|x[14:12]), !(|x[11:9]), !(|x[8:6]), !(|x[5:3]), !(|x[2:0])};
end
endfunction
`Z486_KEEP_NODE wire [5:0] ich_p0 = tag_parts(rd_valid0_r || (ichcpy_break_sim == 2'd1), rd_tag0_r, req_tag_r);
`Z486_KEEP_NODE wire [5:0] ich_p1 = tag_parts(rd_valid1_r, rd_tag1_r, req_tag_r) | {5'd0, ichcpy_break_sim == 2'd2};
`Z486_KEEP_NODE wire [5:0] ich_p2 = tag_parts(rd_valid2_r, rd_tag2_r, req_tag_r);
`Z486_KEEP_NODE wire [3:0] ich_h0 = {&ich_p0, &ich_p0, &ich_p0, &ich_p0};             // one for each word of the line
`Z486_KEEP_NODE wire [3:0] ich_h1 = {&ich_p1, &ich_p1, &ich_p1, &ich_p1};
`Z486_KEEP_NODE wire [3:0] ich_h2 = {&ich_p2, &ich_p2, &ich_p2, &ich_p2};
`Z486_KEEP_NODE wire [127:0] lw_rest;                                                 // the line of ways 1 to 3
wire [127:0] lw_all;                                                                  // the line of the way that hits
genvar ich_w;
generate
    for (ich_w = 0; ich_w < 4; ich_w = ich_w + 1) begin : ich_g
        assign lw_rest[32*ich_w +: 32] = ich_h1[ich_w]                      ? rd_line1_r[32*ich_w +: 32] :
                                         (ich_h2[ich_w] && !icwy_break_sim) ? rd_line2_r[32*ich_w +: 32] : rd_line3_r[32*ich_w +: 32];
        assign lw_all[32*ich_w +: 32] = ich_h0[ich_w] ? rd_line0_r[32*ich_w +: 32] : lw_rest[32*ich_w +: 32];
    end
endgenerate
// synthesis translate_off
int p2i_ichc_n [0:3] = '{default: 0};
always @(posedge clk) if (!reset && req_valid_r) begin
    if ({ich_h2, ich_h1, ich_h0} !== {{4{lookup_hit_vec[2]}}, {4{lookup_hit_vec[1]}}, {4{lookup_hit_vec[0]}}})
        $fatal(1, "P2I ICHCPY MISMATCH: the hits for the line's words %b %b %b, the hits %b (tag %h, valid %b%b%b%b)", ich_h2, ich_h1, ich_h0, lookup_hit_vec,
               req_tag_r, rd_valid3_r, rd_valid2_r, rd_valid1_r, rd_valid0_r);
    for (int k = 0; k < 4; k++) if (lookup_hit_vec[k]) p2i_ichc_n[k] <= p2i_ichc_n[k] + 1;
end
final $display("[l1_icache] ichcpy coverage: lookups that hit way 0 %0d, way 1 %0d, way 2 %0d, way 3 %0d", p2i_ichc_n[0], p2i_ichc_n[1], p2i_ichc_n[2], p2i_ichc_n[3]);
// synthesis translate_on
// A CPU store can arrive after the synchronous RAM lookup captured a valid
// line, so reject that live collision. External DMA invalidation is held and
// reaches the registered snoop before the pending DMA write can commit; keeping
// it out of this hit cone avoids a system-to-prefetch timing path.
// P2i Lab (icconf, timing only, 2026-12-17): the invalidation of the clock in which the request was accepted is compared here, with the
// request's registers (S_LOOKUP is one clock): a copy of it one clock later. It was compared with the fetch's address itself, as
// that came out of the translation. Check: ICAP. +p2i_icconf_break (simulation only, a broken version for it): the copy's set is
// not compared.
reg                     snoop_vq;
reg  [TAG_BITS-1:0]     snoop_tq;
reg  [SET_BITS-1:0]     snoop_sq;
logic icconf_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_icconf_break")) icconf_break_sim = 1'b1;
// synthesis translate_on
wire req_snoop_conflict_r = snoop_vq && (snoop_tq == req_tag_r) && ((snoop_sq == req_set_r) || icconf_break_sim);
// (icrq) the store and the registered snoop against the request, for the lookup and for the fill
`Z486_KEEP_NODE wire snp_pat_hit = ({patch_tag, patch_set} == {req_tag_r, req_set_r});
wire registered_snoop_fill_conflict = snoop_valid_r && (snoop_set_r == req_set_r) && (snoop_tag_r == req_tag_r);
// P2i Lab (spopen, the Fast core, 2026-12-23; l1_cache.sv): a store that waits for the data cache's read port counts like the one that
// writes: the line is read again behind it (mem_hold). The prefetch keeps a line unless a store to it was taken two clocks before its
// request or later; an older store is in the caches by then, or it waits here.
logic spopen_nog_sim = 1'b0;
// synthesis translate_off
logic [2:0] spopen_brk_ic = 3'd0;
initial begin
    if (!$value$plusargs("p2i_spopen_break=%d", spopen_brk_ic)) spopen_brk_ic = 3'd0;
    spopen_nog_sim = (spopen_brk_ic == 3'd4);
end
int p2i_spoi_n = 0;
always @(posedge clk) if (!reset && store_waits && req_valid_r && !req_uncacheable_r && lookup_hit && (patch_tag == req_tag_r) && (patch_set == req_set_r)) begin
    p2i_spoi_n <= p2i_spoi_n + 1;
    if (cpu_resp_valid)
        $fatal(1, "P2I SPOPEN MISMATCH: the instruction cache gives the line %08x that a waiting store will write", {patch_addr[31:4], 4'd0});
end
final if (p2i_spoi_n != 0) $display("[l1_icache] spopen coverage: lines refused because a waiting store will write them %0d", p2i_spoi_n);
// synthesis translate_on
wire lookup_snoop_conflict = req_snoop_conflict_r || registered_snoop_fill_conflict ||
    ((patch_valid || (store_waits && !spopen_nog_sim)) && snp_pat_hit && (icrq_break_sim != 2'd2));
wire lookup_hit_usable = lookup_hit && !lookup_snoop_conflict;
wire can_accept_cpu = (state == S_IDLE) && !reset;
wire accept_cpu = cpu_valid && ready_r && can_accept_cpu;
// P2i Lab (icearly, the Fast core only, 2026-12-15): a miss asks memory in its S_LOOKUP cycle when
// its port register is free and no store to the line is on its way to memory (mem_hold: fline in
// cache_unit; fill_idx is the request's line in S_LOOKUP too); it used to ask in S_FILL, a cycle
// later, and only once the memory bus was free. The request waits for the bus in the port register:
// bus_unit lets the data cache and the pending answers go first. A store that comes after the
// request reaches the fill as a patch, as before. +p2i_icearly_off (simulation): as before.
// +p2i_icearly_break=1 (simulation only, a broken version for the tests): the request does not wait
// for the store to its line.
`ifdef P2I_CORE_FAST
localparam bit ICEARLY = 1'b1;
`else
localparam bit ICEARLY = 1'b0;
`endif
logic       icearly_off_sim = 1'b0;
logic [3:0] icearly_break_sim = 4'd0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_icearly_off")) icearly_off_sim = 1'b1;
    if (!$value$plusargs("p2i_icearly_break=%d", icearly_break_sim)) icearly_break_sim = 4'd0;
end
longint p2i_ice_n = 0, p2i_ice_late = 0;
final $display("[l1_icache] icearly coverage: lines asked for in the lookup %0d, later %0d", p2i_ice_n, p2i_ice_late);
// synthesis translate_on
wire icearly = ICEARLY && !icearly_off_sim;
wire req_vid = (req_addr_r[31:17] == 15'h5) && !vidcode_off_sim;               // P2i Lab (vidcode): the request's line lies in the video window
wire icearly_go = icearly && !mem_valid_r && (!mem_hold || (icearly_break_sim == 4'd1)) && !req_vid;
// P2i Lab (icap, 2026-12-06): the request registers (address, uncacheable, tag, set, snoop race) load
// in every S_IDLE clock, not only with an accepted request. Their enable is then the state alone, out
// of the code-fetch translation's cone: the TLB hit, the user check, fast_pf_candidate, accept_cpu,
// then a 2.5 ns route to about sixty enables (the slim build zx-s1's -5.879 ns paths, from the
// paging unit's tlb_lookup_addr_r to req_tag_r). The last S_IDLE clock is the accept clock, so
// S_LOOKUP and S_FILL read the accepted request as before; nothing reads these registers in S_IDLE
// (cpu_line and cpu_resp_valid use them in S_LOOKUP only; fill_idx only reaches mem_busy, read in
// S_FILL). Check "P2I ICAP" (simulation, below). +p2i_icap_break=1 / 2 (simulation only, broken
// versions the check stops): the accept clock keeps the previous clock's address / loses the snoop
// race.
logic [3:0] icap_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_icap_break=%d", icap_break_sim)) icap_break_sim = 4'd0;
// synthesis translate_on
// P2i Lab (icconf): the copy of the registered invalidation, one clock later
always @(posedge clk) begin
    snoop_vq <= snoop_valid_r && !reset && (icap_break_sim != 4'd2);
    snoop_tq <= snoop_tag_r;
    snoop_sq <= snoop_set_r;
end
wire lookup_read_hit_now = (state == S_LOOKUP) && req_valid_r &&
                           !req_uncacheable_r && lookup_hit_usable;
// P2i Lab (icmerge, 2026-12-15): a store to the line being filled goes into the fill line itself,
// and memory's bytes do not replace the bytes it wrote (fill_own). A fill used to take such stores
// from a queue of the last three stores to any address: code written just before it ran, while its
// line was already on its way from memory, lost its first bytes when three more stores followed
// within the wait, and the line stayed in the cache with the old byte (found with random programs,
// tests/p2i/memrand.py, then p2i_smc_fill). A store taken before the fill's request needs nothing here:
// the request waits until it is in memory (cache_unit, fline). +p2i_icmerge_break=N (simulation
// only, broken versions for the tests): 1, memory's bytes replace a store's; 2, a store between two
// of memory's dwords is lost.
wire fill_patch_hit = patch_valid && snp_pat_hit;                                    // (icrq)
logic [3:0] icmerge_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_icmerge_break=%d", icmerge_break_sim)) icmerge_break_sim = 4'd0;
longint p2i_icm_n = 0;
always @(posedge clk) if (!reset && fill_patch_hit && (state == S_FILL)) p2i_icm_n <= p2i_icm_n + 1;
final $display("[l1_icache] icmerge coverage: stores to a line being filled %0d", p2i_icm_n);
// synthesis translate_on
// P2i Lab (icst, the Fast core, 2026-12-31): A STORE TO A LINE THAT THIS CACHE HOLDS WRITES ITS BYTES INTO THE LINE. It cleared the line's tag, as an external write
// still does; the next fetch of the line then waited until the store was in memory and read the line again, 9 to 14 clocks: DOOM's drawing loops write their own
// constants in front of every column and every span. The tags of the store's set are read in the clock that shows it and compared in the next one; for this clock its bytes stand in
// the fill line (in every double word of it), so it is kept only while the fill line is free (no fill, or its request not yet made and no store in it): else its tag
// is cleared as before. A line that is looked up in the clocks of a store to it is still read again (lookup_snoop_conflict), but for the prefetch alone: the copy here gets the
// store. Check "P2I ICST" (simulation). +p2i_icst_off: as before; +p2i_icst_break=N (simulation only, broken versions for the check): 1, the store's byte enables are lost; 2, its
// double word is; 3, it is kept during a fill too; 4, a line read again for the prefetch is installed a second time; 5, it goes to the fill's set.
`ifdef P2I_CORE_FAST
localparam bit ICST = 1'b1;
`else
localparam bit ICST = 1'b0;
`endif
logic       icst_off_sim = 1'b0;
logic [2:0] icst_break_sim = 3'd0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_icst_off")) icst_off_sim = 1'b1;
    if (!$value$plusargs("p2i_icst_break=%d", icst_break_sim)) icst_break_sim = 3'd0;
end
// synthesis translate_on
wire icst_on = ICST && !icst_off_sim;
reg  icst_own_r;                         // the line being filled holds bytes of a store already (fill_own)
wire icst_take = icst_on && patch_valid && !invalidate_valid &&
                 ((state != S_FILL) || (!fill_requested && (fill_count == {WORD_OFFSET_BITS{1'b0}}) && !icst_own_r) || (icst_break_sim == 3'd3));
reg         icst_we_r;                   // the store's second clock: its bytes stand in fill_line
reg  [15:0] icst_be_r;
reg         icst_r;                      // the snoop's registers hold a store that is kept (no clear, not in their later clocks either)
// P2i Lab (icfl, space only, 2026-12-23): one gate a bit. A byte takes this clock's store; or memory's byte, when its dword is the one that
// comes next and no store wrote it since the request; or keeps itself. It takes memory's bytes in the clocks before they are valid too:
// the last clock with its dword's number is the one in which the dword comes, and nobody reads the byte before. So the line needs no enable
// and no clear. line_r, the line given, is not to be saved: the prefetcher's RAMs also keep what stands on the bus when no line is given (with an
// entry that a store ends), and the decoder's guess at a near Jcc may see that. Check "P2I ICFL" (simulation): the former line and its stores'
// bytes in every fill, the bus in every clock. +p2i_icfl_break=N (simulation only, broken versions for it): 1, a store's byte enables are lost;
// 2, the stores' bytes are not forgotten with the next request; 3, the line is given from fill_line.
logic [1:0] icfl_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_icfl_break=%d", icfl_break_sim)) icfl_break_sim = 2'd0;
// synthesis translate_on
`Z486_KEEP_NODE logic [15:0] fl_p;     // the byte takes this clock's store
`Z486_KEEP_NODE logic [15:0] fl_m;     // ...or memory's byte (mem_line_resp_valid: of a whole line, a native DDR backend)
`Z486_KEEP_NODE logic [15:0] fl_t;     // (icst) ...the byte takes this clock's store, or one that is written into a line in the next clock
logic [127:0] fill_line_next;
always_comb
    for (int b = 0; b < 16; b++) begin
        fl_p[b] = fill_patch_hit && (patch_word == 2'(b / 4)) && (patch_be[b % 4] || (icfl_break_sim == 2'd1)) &&
                  !((icmerge_break_sim == 4'd2) && !mem_resp_valid && !mem_line_resp_valid);
        fl_m[b] = (mem_line_resp_valid || (fill_count == 2'(b / 4))) && (!fill_own[b] || (icmerge_break_sim == 4'd1));
        fl_t[b] = fl_p[b] || icst_take;
        fill_line_next[8*b +: 8] = fl_t[b] ? patch_data[8*(b % 4) +: 8] :
                                   fl_m[b] ? (mem_line_resp_valid ? mem_line_dout[8*b +: 8] : mem_dout[8*(b % 4) +: 8]) :
                                             fill_line[8*b +: 8];
    end
always_ff @(posedge clk) begin
    fill_line <= fill_line_next;
    if ((state == S_LOOKUP) && (icfl_break_sim != 2'd2)) fill_own <= 16'h0;
    else                                                 fill_own <= fill_own | fl_p;
end
// P2i Lab (iclast, timing only, both cores, 2026-12-24): ONLY THE LAST DWORD OF A FILLED LINE COMES STRAIGHT FROM MEMORY. The line goes into the RAMs, and to the
// fetch unit, in the clock of its last dword; the three in front of it are in fill_line by then, and still passed the gate that takes memory's bytes for
// any of the four: 512 ends of a wire of 11 ns from the memory's pins. fl_c is that line, with memory's bytes in the last dword alone (a whole line: a native
// DDR backend). Check "P2I ICLAST" (simulation): it is fill_line_next in the clock in which the line is written or given. +p2i_iclast_break=N (simulation only,
// broken versions for it): 1, a store's bytes to the first three dwords in that clock are lost; 2, the last dword is taken from fill_line as the others are.
logic [1:0] iclast_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_iclast_break=%d", iclast_break_sim)) iclast_break_sim = 2'd0;
// synthesis translate_on
logic [127:0] fl_c;
always_comb
    for (int b = 0; b < 16; b++)
        fl_c[8*b +: 8] = ((b >= 12) && (iclast_break_sim != 2'd2)) ? fill_line_next[8*b +: 8] :
                         (fl_p[b] && (iclast_break_sim != 2'd1))   ? patch_data[8*(b % 4) +: 8] :
                         (mem_line_resp_valid && !fill_own[b])     ? mem_line_dout[8*b +: 8] : fill_line[8*b +: 8];

// synthesis translate_off
// P2i Lab: the former way's line (icwy), the copies of the request that the fill had (icrq), the filled line and
// the line given (icfl), as they were written before; p2i_line_r is loaded with the last dword and holds.
logic [127:0]        p2i_way_line, p2i_fl_line = '0, p2i_fl_base, p2i_fl_next, p2i_fl_wide, p2i_line_r = '0;
logic [15:0]         p2i_fl_own = '0, p2i_fl_own_now;
logic [TAG_BITS-1:0] p2i_rq_tag = '0;
logic [SET_BITS-1:0] p2i_rq_set = '0;
logic [2:0]          p2i_rq_plru = '0;
longint              p2i_icfl_n[4];
initial for (int k = 0; k < 4; k++) p2i_icfl_n[k] = 0;
always_comb begin
    case (lookup_way)
        2'd0: p2i_way_line = rd_line0_r;
        2'd1: p2i_way_line = rd_line1_r;
        2'd2: p2i_way_line = rd_line2_r;
        default: p2i_way_line = rd_line3_r;
    endcase
    p2i_fl_base = p2i_fl_line;
    p2i_fl_own_now = p2i_fl_own;
    if (patch_valid && (patch_addr[TAG_MSB:TAG_LSB] == p2i_rq_tag) && (patch_addr[SET_MSB:SET_LSB] == p2i_rq_set)) begin
        for (int k = 0; k < 4; k++)
            if (patch_be[k]) p2i_fl_base[{patch_word, 2'(k), 3'b000} +: 8] = patch_data[8*k +: 8];
        p2i_fl_own_now[{patch_word, 2'b00} +: 4] = p2i_fl_own[{patch_word, 2'b00} +: 4] | patch_be;
    end
    p2i_fl_next = p2i_fl_base;
    p2i_fl_wide = p2i_fl_base;
    for (int b = 0; b < 16; b++)
        if (!p2i_fl_own_now[b]) begin
            if (fill_count == b[3:2])
                p2i_fl_next[8*b +: 8] = mem_dout[8*(b % 4) +: 8];
            p2i_fl_wide[8*b +: 8] = mem_line_dout[8*b +: 8];
        end
end
always @(posedge clk) begin
    if (reset) begin
        p2i_fl_line <= '0;
        p2i_fl_own <= '0;
        p2i_line_r <= '0;
    end else begin
        if (state == S_LOOKUP) begin
            if (!(lookup_hit_usable && !req_uncacheable_r)) begin
                p2i_rq_tag <= req_tag_r;
                p2i_rq_set <= req_set_r;
                p2i_rq_plru <= rd_plru_r;
                p2i_fl_line <= '0;
                p2i_fl_own <= '0;
            end
            if (lookup_snoop_conflict !== (req_snoop_conflict_r || (snoop_valid_r && (snoop_tag_r == req_tag_r) && (snoop_set_r == req_set_r)) ||
                                           ((patch_valid || (store_waits && !spopen_nog_sim)) && (patch_tag == req_tag_r) && (patch_set == req_set_r))))
                $fatal(1, "P2I ICRQ MISMATCH: a store or a snoop to the line that is looked up %b (%08x, store %b %08x)", lookup_snoop_conflict,
                       req_addr_r, patch_valid, patch_addr);
            if (req_valid_r && (cpu_line !== p2i_way_line))
                $fatal(1, "P2I ICWY MISMATCH: the line of the way that hit %h, before %h (hits %b)", cpu_line, p2i_way_line, lookup_hit_vec);
        end
        if (state == S_FILL) begin
            p2i_fl_own <= p2i_fl_own_now;
            p2i_fl_line <= mem_line_resp_valid ? p2i_fl_wide : mem_resp_valid ? p2i_fl_next : p2i_fl_base;
            if (mem_line_resp_valid || (mem_resp_valid && (fill_count == 2'd3)))
                p2i_line_r <= mem_line_resp_valid ? p2i_fl_wide : p2i_fl_next;
            if ((fill_tag !== p2i_rq_tag) || (fill_set !== p2i_rq_set) || (rd_plru_r !== p2i_rq_plru))
                $fatal(1, "P2I ICRQ MISMATCH: the line being filled tag %h set %h plru %b, before %h %h %b (%08x)", fill_tag, fill_set, rd_plru_r,
                       p2i_rq_tag, p2i_rq_set, p2i_rq_plru, req_addr_r);
            if ((fill_own !== p2i_fl_own) ||
                ((mem_line_resp_valid || (mem_resp_valid && (fill_count == 2'd3))) && (fill_line_next !== (mem_line_resp_valid ? p2i_fl_wide : p2i_fl_next))))
                $fatal(1, "P2I ICFL MISMATCH: the filled line %h, before %h (dword %0d, whole %b, stores' bytes %b, before %b)", fill_line_next,
                       mem_line_resp_valid ? p2i_fl_wide : p2i_fl_next, fill_count, mem_line_resp_valid, fill_own, p2i_fl_own);
            if (|fl_p) p2i_icfl_n[0] <= p2i_icfl_n[0] + 1;
            if ((|fl_p) && mem_resp_valid && (fill_count == patch_word)) p2i_icfl_n[1] <= p2i_icfl_n[1] + 1;
            if ((|fl_p) && mem_resp_valid && (fill_count == 2'd3)) p2i_icfl_n[2] <= p2i_icfl_n[2] + 1;
        end
        if (resp_valid_r) p2i_icfl_n[3] <= p2i_icfl_n[3] + 1;
        if ((cpu_line !== (req_valid_r ? p2i_way_line : p2i_line_r)) && (icline_break_sim != 4'd1))
            $fatal(1, "P2I ICFL MISMATCH: the line on the bus %h, before %h (state %0d, request %b, given %b)", cpu_line,
                   req_valid_r ? p2i_way_line : p2i_line_r, state, req_valid_r, cpu_resp_valid);
    end
end
final $display("[l1_icache] icfl coverage: lines filled %0d, clocks with a store to one %0d, with memory's same dword %0d, with the last one %0d",
               p2i_icfl_n[3], p2i_icfl_n[0], p2i_icfl_n[1], p2i_icfl_n[2]);
// synthesis translate_on

// P2i Lab (icline, timing only, 2026-12-17): the line is taken only with cpu_resp_valid, so its select needs no hit:
// req_valid_r is 1 in S_LOOKUP only, resp_valid_r in S_IDLE only. The tag compares and the store patch's
// conflict (patch_conflict, from the data cache's request address) stood in front of every bit of the line, then
// of the queue, the window and the decode ROMs' addresses. They still stand in front of cpu_resp_valid.
// Check "P2I ICLINE" (simulation). +p2i_icline_break=1 (simulation only, a broken version for it): the line of a
// fill is given from the cache.
logic [3:0] icline_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_icline_break=%d", icline_break_sim)) icline_break_sim = 4'd0;
always @(posedge clk)
    if (!reset && cpu_resp_valid && (cpu_line !== (lookup_read_hit_now ? p2i_way_line : p2i_line_r)))
        $fatal(1, "P2I ICLINE MISMATCH: line %h, with the hit %h (state %0d valid %b hit %b resp %b)",
               cpu_line, lookup_read_hit_now ? p2i_way_line : p2i_line_r, state, req_valid_r, lookup_read_hit_now, resp_valid_r);
// synthesis translate_on
assign cpu_line = (req_valid_r || (icline_break_sim == 4'd1)) ? lw_all :      // (icwy, ichcpy)
                  (icfl_break_sim == 2'd3) ? fill_line : line_r;
assign cpu_resp_valid = lookup_read_hit_now || resp_valid_r;

wire tag_reset_write = (state == S_RESET_INIT);
wire tag_fill_write = (state == S_FILL) &&
                      (mem_line_resp_valid ||
                       (mem_resp_valid &&
                        fill_count == {WORD_OFFSET_BITS{1'b1}}));
// synthesis translate_off
longint p2i_icl_n [0:1] = '{default: 0};                                              // (iclast)
always @(posedge clk) if (!reset && tag_fill_write) begin
    if (fl_c !== fill_line_next)
        $fatal(1, "P2I ICLAST MISMATCH: the line that is written %h, before %h (dword %0d, whole %b, a store's bytes %b, stores' before %b)", fl_c, fill_line_next,
               fill_count, mem_line_resp_valid, fl_p, fill_own);
    p2i_icl_n[|fl_p[11:0]] <= p2i_icl_n[|fl_p[11:0]] + 1;
end
final $display("[l1_icache] iclast coverage: lines written %0d, with a store's bytes to one of the first three dwords in that clock %0d", p2i_icl_n[0], p2i_icl_n[1]);
// synthesis translate_on
wire [TAG_RAM_BITS-1:0] tag_fill_entry =
    {{(TAG_RAM_BITS-TAG_BITS-1){1'b0}}, 1'b1, fill_tag};
wire snoop_capture = invalidate_valid || patch_valid;
wire [SET_BITS-1:0] snoop_capture_set = invalidate_valid ?
                                              invalidate_addr[SET_MSB:SET_LSB] :
                                              patch_set;
wire [TAG_BITS-1:0] snoop_capture_tag = invalidate_valid ?
                                              invalidate_addr[TAG_MSB:TAG_LSB] :
                                              patch_tag;
// (icst)
always_ff @(posedge clk) begin
    icst_we_r <= icst_take && !reset;
    if (reset) icst_r <= 1'b0;
    else if (snoop_capture) icst_r <= icst_take;
    if (state != S_FILL) icst_own_r <= 1'b0;
    else if (fill_patch_hit) icst_own_r <= 1'b1;
    for (int b = 0; b < 16; b++)
        icst_be_r[b] <= ((patch_word == 2'(b / 4)) || (icst_break_sim == 3'd2)) && (patch_be[b % 4] || (icst_break_sim == 3'd1));
end
// P2i Lab (snpar, timing only, 2026-12-20): the snoop's address and the store patch's were chosen first, by the data cache's state (a patch
// holds a waiting snoop back), then compared with the line being filled, in front of the tag and data RAMs' write enables. Both are
// compared now, and the choice comes last. The same value: check "P2I SNPAR". +p2i_snpar_break (simulation only, a broken version for
// it): a store's patch does not stop the line's installation.
logic snpar_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_snpar_break")) snpar_break_sim = 1'b1;
// synthesis translate_on
`Z486_KEEP_NODE wire snp_inv_hit = ({invalidate_addr[TAG_MSB:TAG_LSB], invalidate_addr[SET_MSB:SET_LSB]} == {fill_tag, fill_set});
wire live_snoop_fill_conflict = invalidate_valid ? snp_inv_hit : (patch_valid && snp_pat_hit && !snpar_break_sim);
// synthesis translate_off
int p2i_snpar_n [0:1] = '{default: 0};
always @(posedge clk)
    if (!reset) begin
        if (live_snoop_fill_conflict !== (snoop_capture && (snoop_capture_set == fill_set) && (snoop_capture_tag == fill_tag)))
            $fatal(1, "P2I SNPAR MISMATCH: the line being filled against a snoop or a patch: %b, before %b (snoop %b patch %b)", live_snoop_fill_conflict,
                   snoop_capture && (snoop_capture_set == fill_set) && (snoop_capture_tag == fill_tag), invalidate_valid, patch_valid);
        if ((state == S_FILL) && invalidate_valid && snp_inv_hit) p2i_snpar_n[0] <= p2i_snpar_n[0] + 1;
        if ((state == S_FILL) && !invalidate_valid && patch_valid && snp_pat_hit) p2i_snpar_n[1] <= p2i_snpar_n[1] + 1;
    end
final if (p2i_snpar_n[0] + p2i_snpar_n[1] != 0)
    $display("[z486] snpar coverage: the line being filled hit by a snoop %0d, by a store's patch %0d", p2i_snpar_n[0], p2i_snpar_n[1]);
// synthesis translate_on
wire tag_snoop_hit0 = snoop_tag_entry0_r[TAG_VALID_BIT] &&
                      (snoop_tag_entry0_r[TAG_BITS-1:0] == snoop_tag_r);
wire tag_snoop_match0 = tag_snoop_hit0 && !icst_r;                               // (icst) a clear
wire tag_snoop_hit1 = snoop_tag_entry1_r[TAG_VALID_BIT] &&
                      (snoop_tag_entry1_r[TAG_BITS-1:0] == snoop_tag_r);
wire tag_snoop_match1 = tag_snoop_hit1 && !icst_r;                               // (icst) a clear
wire tag_snoop_hit2 = snoop_tag_entry2_r[TAG_VALID_BIT] &&
                      (snoop_tag_entry2_r[TAG_BITS-1:0] == snoop_tag_r);
wire tag_snoop_match2 = tag_snoop_hit2 && !icst_r;                               // (icst) a clear
wire tag_snoop_hit3 = snoop_tag_entry3_r[TAG_VALID_BIT] &&
                      (snoop_tag_entry3_r[TAG_BITS-1:0] == snoop_tag_r);
wire tag_snoop_match3 = tag_snoop_hit3 && !icst_r;                               // (icst) a clear
// Each way is a separate RAM and can accept its own write.  A snoop matching
// another way must not suppress the fill tag: doing so while still writing the
// fill data leaves the victim's old valid tag paired with the new line.  If
// both operations need the same way RAM for different lines, the fill may
// win: replacing the old tag also invalidates the snooped line.  Only a snoop
// targeting the line being filled must leave that fill uncached.
// P2i Lab (snoopway, 2026-12-06): the fill wins only at the snooped line's own set (its tag write
// then replaces the snooped tag). A way RAM has one write port: a fill at another set skipped the
// clear (the "else if" below), and the registered snoop repeats it a clock later only if no new
// snoop is captured in the fill's clock. Two stores in a row (a store across two lines, a store then
// the PUSH of a CALL) lost it, the code line stayed valid and the CALL ran its old bytes
// (tests/p2i/p2i_smc_way; tests/p2i/p2i_xstore X forms, a word / dword store into a routine's
// immediate across a line, on every core since a795f1b). Even without a new snoop, the late clear
// landed on the edge of the next lookup's tag read, which saw the old tag. Now, in the clock where a
// snoop's clear is first written (snoop_valid_r), a fill of the same way at another set leaves the
// arrays untouched (its line still goes to the prefetcher; the next fetch of it fills again). The
// registered snoop repeats its clear until the next capture; those repeats find the line already
// cleared and a fill may win over them, as before. +p2i_snoopway_off (simulation): as before.
logic snoopway_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_snoopway_off")) snoopway_off_sim = 1'b1;
// synthesis translate_on
wire [3:0] tag_snoop_match_vec = {tag_snoop_match3, tag_snoop_match2,
                                  tag_snoop_match1, tag_snoop_match0};
wire fill_way_snoop_clear = snoop_valid_r && tag_snoop_match_vec[fill_way] &&
                            (snoop_set_r != fill_set) && !snoopway_off_sim;
wire fill_install_allowed = !fill_uncached_r && !live_snoop_fill_conflict &&
                            !registered_snoop_fill_conflict && !fill_way_snoop_clear;
wire data_fill_write = tag_fill_write && fill_install_allowed;
// P2i Lab (dmafill, 2026-12-15): a DMA write that memory takes after a line's request, two clocks or
// more before the line's last dword is in, found no tag to clear and was forgotten: the line, read
// before that write, stayed in the cache with the old bytes (tests/tb_l1_icache.sv). Such a line
// still goes to the prefetcher but is not kept (fill_uncached_r, set in S_FILL).
// +p2i_dmafill_off (simulation): as before.
logic dmafill_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_dmafill_off")) dmafill_off_sim = 1'b1;
// synthesis translate_on

// synthesis translate_off
// P2i Lab (snoopway): "P2I ICTAG" check, every lookup. A shadow of the four tag RAMs takes the
// writes as RAMs with a write port per operation would: each snoop's clear in its first clock
// (snoop_valid_r: later repeats of it only clear again), then the installed fill (at the same set and
// way the fill replaces the snooped tag). It is read on the same edges as the real tags
// (accept_cpu); a lookup hit whose tag entry differs from the shadow's is a lost clear (a stale line
// returned). The real RAMs may hold fewer valid lines than the shadow (the repeats): those miss.
logic [TAG_RAM_BITS-1:0] p2i_ictag_sh [0:3][0:NUM_SETS-1];
logic [TAG_RAM_BITS-1:0] p2i_ictag_rd [0:3];
always @(posedge clk) begin
    if (tag_reset_write) begin
        for (int w = 0; w < 4; w++)
            p2i_ictag_sh[w][init_set] <= '0;
    end else begin
        for (int w = 0; w < 4; w++)
            if (snoop_valid_r && tag_snoop_match_vec[w] &&
                !(tag_fill_write && fill_install_allowed && (fill_way == 2'(w)) &&
                  (fill_set == snoop_set_r)))
                p2i_ictag_sh[w][snoop_set_r] <= '0;
        if (tag_fill_write && fill_install_allowed)
            p2i_ictag_sh[fill_way][fill_set] <= tag_fill_entry;
    end
    if (accept_cpu)
        for (int w = 0; w < 4; w++)
            p2i_ictag_rd[w] <= p2i_ictag_sh[w][cpu_set];
    if (!reset && (state == S_LOOKUP) && req_valid_r && !req_uncacheable_r && lookup_hit_usable) begin
        automatic logic [TAG_RAM_BITS-1:0] real_e = (lookup_way == 2'd0) ? rd_tag_entry0_r :
                                                    (lookup_way == 2'd1) ? rd_tag_entry1_r :
                                                    (lookup_way == 2'd2) ? rd_tag_entry2_r :
                                                                           rd_tag_entry3_r;
        if (real_e !== p2i_ictag_rd[lookup_way])
            $fatal(1, "P2I ICTAG: I-cache hit on line %08x way %0d with tag entry %05x, the shadow holds %05x (a lost tag write)",
                   req_addr_r, lookup_way, real_e, p2i_ictag_rd[lookup_way]);
    end
end
// synthesis translate_on

// synthesis translate_off
// P2i Lab (icap): "P2I ICAP" check. The p2i_icap_* copies load as the request registers did before
// icap, only with an accepted request; in every S_LOOKUP and S_FILL clock the real registers must
// equal them. p2i_icap_addr is also the accepted request's address for z486.sv's code mirrors
// (p2i_smc, p2i_qcap): they read it a clock after a fill's response, when req_addr_r already holds
// the next idle clock's address.
reg [31:0]         p2i_icap_addr = 32'h0;
reg                p2i_icap_unc = 1'b0;
reg                p2i_icap_conf = 1'b0;
reg                p2i_icap_loaded = 1'b0;
reg [TAG_BITS-1:0] p2i_icap_tag = '0;
reg [SET_BITS-1:0] p2i_icap_set = '0;
integer p2i_icap_n = 0;
integer p2i_icap_race = 0;
always @(posedge clk) begin
    if (accept_cpu) begin
        p2i_icap_addr <= cpu_addr;
        p2i_icap_unc <= cpu_uncacheable;
        p2i_icap_tag <= cpu_tag;
        p2i_icap_set <= cpu_set;
        p2i_icap_conf <= snoop_valid_r && (snoop_tag_r == cpu_tag) && (snoop_set_r == cpu_set);
        p2i_icap_loaded <= 1'b1;
        if (snoop_valid_r && (snoop_tag_r == cpu_tag) && (snoop_set_r == cpu_set))
            p2i_icap_race <= p2i_icap_race + 1;
    end
    if (!reset && p2i_icap_loaded && (state == S_LOOKUP) && (req_snoop_conflict_r !== p2i_icap_conf))      // (icconf)
        $fatal(1, "P2I ICAP: an invalidation meets the accepted request %b, from its registers %b (%08x)", p2i_icap_conf, req_snoop_conflict_r, req_addr_r);
    if (!reset && p2i_icap_loaded && ((state == S_LOOKUP) || (state == S_FILL))) begin
        p2i_icap_n <= p2i_icap_n + 1;
        if ({req_addr_r, req_uncacheable_r, req_tag_r, req_set_r} !==
            {p2i_icap_addr, p2i_icap_unc, p2i_icap_tag, p2i_icap_set})
            $fatal(1, "P2I ICAP: request registers %08x unc %0d conflict %0d, the accepted request %08x unc %0d conflict %0d",
                   req_addr_r, req_uncacheable_r, req_snoop_conflict_r, p2i_icap_addr, p2i_icap_unc, p2i_icap_conf);
    end
end
final $display("[l1_icache] icap coverage: lookup and fill clocks %0d, accepts racing a snoop %0d", p2i_icap_n, p2i_icap_race);
// synthesis translate_on

// P2i Lab (ictd, space only, 2026-12-23): an entry that is cleared (reset, a snoop) loses its valid bit only; the bits of the tag beside it are
// those of the request's line, whatever they are. Every reader looks at the valid bit with the tag (the lookup's hits, the snoop's), so
// the tag of an entry that is not valid is not seen. A bit of the four entries needs no gate in front of its RAM. Check "P2I ICTD"
// (simulation): the former entries beside the RAMs, in every lookup and every snoop. +p2i_ictd_break=1 (simulation only, a broken version for
// it): a cleared entry stays valid.
logic ictd_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_ictd_break")) ictd_break_sim = 1'b1;
// synthesis translate_on
function automatic [TAG_RAM_BITS-1:0] tag_wr_entry(input v, input [TAG_BITS-1:0] tag);
    tag_wr_entry = {{(TAG_RAM_BITS-TAG_BITS-1){1'b0}}, v, tag};
endfunction
wire [3:0] tag_put = {4{data_fill_write}} & {fill_way == 2'd3, fill_way == 2'd2, fill_way == 2'd1, fill_way == 2'd0};
wire [SET_BITS-1:0] tag_wa0 = tag_reset_write ? init_set : tag_put[0] ? fill_set : snoop_set_r;
wire [SET_BITS-1:0] tag_wa1 = tag_reset_write ? init_set : tag_put[1] ? fill_set : snoop_set_r;
wire [SET_BITS-1:0] tag_wa2 = tag_reset_write ? init_set : tag_put[2] ? fill_set : snoop_set_r;
wire [SET_BITS-1:0] tag_wa3 = tag_reset_write ? init_set : tag_put[3] ? fill_set : snoop_set_r;
// (icst) the data RAMs' write port: the store's second clock is never a fill's last one
wire [SET_BITS-1:0] dw_wa = (icst_we_r && (icst_break_sim != 3'd5)) ? snoop_set_r : fill_set;
wire [3:0]  dw_we = tag_put | ({4{icst_we_r}} & {tag_snoop_hit3, tag_snoop_hit2, tag_snoop_hit1, tag_snoop_hit0});
wire [15:0] dw_be = icst_be_r | {16{!icst_we_r}};
logic [127:0] fl_w;
always_comb
    for (int b = 0; b < 16; b++)
        fl_w[8*b +: 8] = icst_we_r ? fill_line[8*b +: 8] : fl_c[8*b +: 8];
// synthesis translate_off
logic [TAG_RAM_BITS-1:0] p2i_td [0:3][0:NUM_SETS-1];           // the former contents
logic [TAG_RAM_BITS-1:0] p2i_td_rd [0:3], p2i_td_sn [0:3];
longint p2i_ictd_n[2];
initial for (int k = 0; k < 2; k++) p2i_ictd_n[k] = 0;
logic [TAG_RAM_BITS-1:0] p2i_td_r [0:3], p2i_td_s [0:3];
always_comb begin
    p2i_td_r[0] = rd_tag_entry0_r;
    p2i_td_r[1] = rd_tag_entry1_r;
    p2i_td_r[2] = rd_tag_entry2_r;
    p2i_td_r[3] = rd_tag_entry3_r;
    p2i_td_s[0] = snoop_tag_entry0_r;
    p2i_td_s[1] = snoop_tag_entry1_r;
    p2i_td_s[2] = snoop_tag_entry2_r;
    p2i_td_s[3] = snoop_tag_entry3_r;
end
always @(posedge clk) begin
    for (int w = 0; w < 4; w++) begin
        if (tag_reset_write)
            p2i_td[w][init_set] <= '0;
        else if (tag_fill_write && fill_install_allowed && (fill_way == 2'(w)))
            p2i_td[w][fill_set] <= tag_fill_entry;
        else if (tag_snoop_match_vec[w])
            p2i_td[w][snoop_set_r] <= '0;
        if (accept_cpu) p2i_td_rd[w] <= p2i_td[w][cpu_set];
        if (snoop_capture) p2i_td_sn[w] <= p2i_td[w][snoop_capture_set];
        if (!reset && (state == S_LOOKUP) &&
            ((p2i_td_r[w][TAG_VALID_BIT] !== p2i_td_rd[w][TAG_VALID_BIT]) || (p2i_td_rd[w][TAG_VALID_BIT] && (p2i_td_r[w] !== p2i_td_rd[w]))))
            $fatal(1, "P2I ICTD MISMATCH: a lookup reads way %0d's entry %05x, before %05x (%08x)", w, p2i_td_r[w], p2i_td_rd[w], req_addr_r);
        if (!reset && (state != S_RESET_INIT) && snoop_valid_r &&
            ((p2i_td_s[w][TAG_VALID_BIT] !== p2i_td_sn[w][TAG_VALID_BIT]) || (p2i_td_sn[w][TAG_VALID_BIT] && (p2i_td_s[w] !== p2i_td_sn[w]))))
            $fatal(1, "P2I ICTD MISMATCH: a snoop reads way %0d's entry %05x, before %05x (set %h)", w, p2i_td_s[w], p2i_td_sn[w], snoop_set_r);
        if ((state == S_LOOKUP) && !p2i_td_r[w][TAG_VALID_BIT] && (p2i_td_r[w][TAG_BITS-1:0] == req_tag_r)) p2i_ictd_n[1] <= p2i_ictd_n[1] + 1;
    end
    if (!reset && (|tag_snoop_match_vec)) p2i_ictd_n[0] <= p2i_ictd_n[0] + 1;
end
final if (p2i_ictd_n[0] != 0)
    $display("[l1_icache] ictd coverage: clocks in which a snoop clears a tag %0d, lookups that meet their own tag without its valid bit %0d", p2i_ictd_n[0],
             p2i_ictd_n[1]);
// synthesis translate_on

// P2i Lab (icrd, timing only, 2026-12-29): the instruction cache's memories (tags, lines, plru) are read in every S_IDLE clock, not only with an accepted request, as
// the request's registers beside them are (icap, above): their read enables, pins of some forty RAM blocks, hang on the state alone and no longer on the code fetch's
// translation (the TLB hit, fast_pf_candidate, accept_cpu: 0.41 ns over in a compile at 110 MHz). The last S_IDLE clock is the accept clock, so S_LOOKUP and S_FILL
// find what the accepted request read; nothing looks at these registers in S_IDLE. Checks: "P2I ICTD", "P2I ICRQ" (the plru until the end of a fill). +p2i_icrd_break
// (simulation only, a broken version for them): they are read in every clock.
logic icrd_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_icrd_break")) icrd_break_sim = 1'b1;
logic [127:0] p2i_crd_line [0:3];
logic   [2:0] p2i_crd_plru;
longint       p2i_crd_n[2];
initial for (int k = 0; k < 2; k++) p2i_crd_n[k] = 0;
wire [3:0]    p2i_rwc = dw_we & {4{dw_wa == cpu_set}};         // (icst2) the ways that are written in this clock at the set that is read
logic [3:0]   p2i_rwc_r = '0;
longint       p2i_icrw_n[2];
initial for (int k = 0; k < 2; k++) p2i_icrw_n[k] = 0;
always @(posedge clk) begin
    if (accept_cpu) p2i_rwc_r <= p2i_rwc;
    if (!reset && (state == S_LOOKUP)) begin
        if (lookup_read_hit_now && p2i_rwc_r[lookup_way])
            $fatal(1, "P2I ICRW MISMATCH: the line %08x is given from way %0d, which was written in the clock of its read", {req_addr_r[31:4], 4'd0}, lookup_way);
        if (|p2i_rwc_r) p2i_icrw_n[lookup_hit && p2i_rwc_r[lookup_way]] <= p2i_icrw_n[lookup_hit && p2i_rwc_r[lookup_way]] + 1;
    end
end
final if (p2i_icrw_n[0] + p2i_icrw_n[1] != 0)
    $display("[l1_icache] icrw coverage: lookups whose set was written in the clock of its read: another line %0d, their own line %0d (read again)", p2i_icrw_n[0], p2i_icrw_n[1]);
always @(posedge clk) begin
    if (accept_cpu) begin
        p2i_crd_line[0] <= data_way0[cpu_set] ^ {128{p2i_rwc[0]}};
        p2i_crd_line[1] <= data_way1[cpu_set] ^ {128{p2i_rwc[1]}};
        p2i_crd_line[2] <= data_way2[cpu_set] ^ {128{p2i_rwc[2]}};
        p2i_crd_line[3] <= data_way3[cpu_set] ^ {128{p2i_rwc[3]}};
        p2i_crd_plru <= plru_set[cpu_set];
        p2i_crd_n[0] <= p2i_crd_n[0] + 1;
    end
    if (can_accept_cpu && !accept_cpu) p2i_crd_n[1] <= p2i_crd_n[1] + 1;
    if (!reset && (state == S_LOOKUP) &&
        ({rd_line0_r, rd_line1_r, rd_line2_r, rd_line3_r} !== {p2i_crd_line[0], p2i_crd_line[1], p2i_crd_line[2], p2i_crd_line[3]}))
        $fatal(1, "P2I ICRD MISMATCH: a lookup's lines are not those of its request (%08x)", req_addr_r);
    if (!reset && ((state == S_LOOKUP) || (state == S_FILL)) && (rd_plru_r !== p2i_crd_plru))
        $fatal(1, "P2I ICRD MISMATCH: the plru of a lookup or a fill %b, its request's %b (%08x)", rd_plru_r, p2i_crd_plru, req_addr_r);
end
final if (p2i_crd_n[0] != 0) $display("[l1_icache] icrd coverage: requests read %0d, idle clocks read for nothing %0d", p2i_crd_n[0], p2i_crd_n[1]);
// synthesis translate_on
`define P2I_ICW_WR(M, W) \
    if (dw_we[W]) begin \
        if (dw_be[0]) M[dw_wa][0] <= fl_w[7:0]; \
        if (dw_be[1]) M[dw_wa][1] <= fl_w[15:8]; \
        if (dw_be[2]) M[dw_wa][2] <= fl_w[23:16]; \
        if (dw_be[3]) M[dw_wa][3] <= fl_w[31:24]; \
        if (dw_be[4]) M[dw_wa][4] <= fl_w[39:32]; \
        if (dw_be[5]) M[dw_wa][5] <= fl_w[47:40]; \
        if (dw_be[6]) M[dw_wa][6] <= fl_w[55:48]; \
        if (dw_be[7]) M[dw_wa][7] <= fl_w[63:56]; \
        if (dw_be[8]) M[dw_wa][8] <= fl_w[71:64]; \
        if (dw_be[9]) M[dw_wa][9] <= fl_w[79:72]; \
        if (dw_be[10]) M[dw_wa][10] <= fl_w[87:80]; \
        if (dw_be[11]) M[dw_wa][11] <= fl_w[95:88]; \
        if (dw_be[12]) M[dw_wa][12] <= fl_w[103:96]; \
        if (dw_be[13]) M[dw_wa][13] <= fl_w[111:104]; \
        if (dw_be[14]) M[dw_wa][14] <= fl_w[119:112]; \
        if (dw_be[15]) M[dw_wa][15] <= fl_w[127:120]; \
    end
always_ff @(posedge clk) begin
    if (can_accept_cpu || icrd_break_sim) begin                                                             // P2i Lab (icrd)
        rd_tag_entry0_r <= tag_way0[cpu_set];
        rd_tag_entry1_r <= tag_way1[cpu_set];
        rd_tag_entry2_r <= tag_way2[cpu_set];
        rd_tag_entry3_r <= tag_way3[cpu_set];
        rd_line0_r <= data_way0[cpu_set];
        rd_line1_r <= data_way1[cpu_set];
        rd_line2_r <= data_way2[cpu_set];
        rd_line3_r <= data_way3[cpu_set];
        rd_plru_r <= plru_set[cpu_set];
    end
    // synthesis translate_off
    if (can_accept_cpu || icrd_break_sim) begin                                                             // (icst2)
        if (p2i_rwc[0]) rd_line0_r <= ~data_way0[cpu_set];
        if (p2i_rwc[1]) rd_line1_r <= ~data_way1[cpu_set];
        if (p2i_rwc[2]) rd_line2_r <= ~data_way2[cpu_set];
        if (p2i_rwc[3]) rd_line3_r <= ~data_way3[cpu_set];
    end
    // synthesis translate_on

    // Keep each data RAM's synchronous read and write in the same process.
    // Vivado otherwise implements the 4 x 256 x 128-bit instruction cache as
    // flip-flops instead of inferring simple dual-port block RAMs.
    // (icst) a filled line (iclast), or the bytes of a store to the way that holds its line
    `P2I_ICW_WR(data_way0, 0)
    `P2I_ICW_WR(data_way1, 1)
    `P2I_ICW_WR(data_way2, 2)
    `P2I_ICW_WR(data_way3, 3)

    // The second synchronous tag read is launched from the live snoop input
    // while its address and payload are registered.  Its result is therefore
    // aligned with snoop_valid_r on the following lookup cycle, when the
    // existing conflict mask already prevents a stale CPU hit.
    if (snoop_capture) begin
        snoop_tag_entry0_r <= tag_way0[snoop_capture_set];
        snoop_tag_entry1_r <= tag_way1[snoop_capture_set];
        snoop_tag_entry2_r <= tag_way2[snoop_capture_set];
        snoop_tag_entry3_r <= tag_way3[snoop_capture_set];
    end

    // Keep each tag array in one write process so Quartus can retain the tag
    // memories as M10Ks.  An unrelated snoop and fill can update different
    // way RAMs together.  For a same-way/different-line collision the fill
    // replaces the snooped tag, satisfying both operations with one write.
    if (tag_reset_write || tag_put[0] || tag_snoop_match0) tag_way0[tag_wa0] <= tag_wr_entry(tag_put[0] || ictd_break_sim, fill_tag);
    if (tag_reset_write || tag_put[1] || tag_snoop_match1) tag_way1[tag_wa1] <= tag_wr_entry(tag_put[1], fill_tag);
    if (tag_reset_write || tag_put[2] || tag_snoop_match2) tag_way2[tag_wa2] <= tag_wr_entry(tag_put[2], fill_tag);
    if (tag_reset_write || tag_put[3] || tag_snoop_match3) tag_way3[tag_wa3] <= tag_wr_entry(tag_put[3], fill_tag);
end

// synthesis translate_off
// "P2I ICST": the lines as memory holds them, beside the RAMs: each line that is installed, then every store to it in the clock that shows it. A line given from this cache is that
// one; no line stands in two ways; the data RAMs' write port has one user.
logic [127:0] p2i_icd [0:3][0:NUM_SETS-1];
logic         p2i_icst_p = 1'b0;                 // the snoop's registers hold a CPU store
longint       p2i_icst_n[4];
initial for (int k = 0; k < 4; k++) p2i_icst_n[k] = 0;
always @(posedge clk) begin
    if (snoop_capture) p2i_icst_p <= patch_valid && !invalidate_valid;
    for (int w = 0; w < 4; w++) begin
        if (patch_valid && p2i_ictag_sh[w][patch_set][TAG_VALID_BIT] && (p2i_ictag_sh[w][patch_set][TAG_BITS-1:0] == patch_tag))
            for (int k = 0; k < 4; k++)
                if (patch_be[k]) p2i_icd[w][patch_set][{patch_word, 2'(k), 3'b000} +: 8] <= patch_data[8*k +: 8];
        if (data_fill_write && (fill_way == 2'(w))) p2i_icd[w][fill_set] <= fl_c;
    end
    if (!reset && lookup_read_hit_now) begin
        if (lw_all !== p2i_icd[lookup_way][req_set_r])
            $fatal(1, "P2I ICST MISMATCH: the instruction cache gives %h for the line %08x (way %0d), memory holds %h", lw_all, {req_addr_r[31:4], 4'd0}, lookup_way,
                   p2i_icd[lookup_way][req_set_r]);
        if ($countones(lookup_hit_vec) != 1) $fatal(1, "P2I ICST MISMATCH: the line %08x stands in the ways %b", {req_addr_r[31:4], 4'd0}, lookup_hit_vec);
    end
    if (!reset && icst_we_r && (tag_fill_write || ((state == S_FILL) && (mem_resp_valid || mem_line_resp_valid))))
        $fatal(1, "P2I ICST MISMATCH: a fill's bytes come in the clock in which a store is written (%08x)", req_addr_r);
    if (!reset && icst_we_r && (|{tag_snoop_hit3, tag_snoop_hit2, tag_snoop_hit1, tag_snoop_hit0})) p2i_icst_n[0] <= p2i_icst_n[0] + 1;
    if (!reset && snoop_valid_r && p2i_icst_p && (|tag_snoop_match_vec)) p2i_icst_n[1] <= p2i_icst_n[1] + 1;
    if (!reset && icst_on && (state == S_LOOKUP) && lookup_hit && lookup_snoop_conflict && !req_uncacheable_r) p2i_icst_n[2] <= p2i_icst_n[2] + 1;
    if (!reset && icst_we_r && (state == S_FILL)) p2i_icst_n[3] <= p2i_icst_n[3] + 1;
end
final if ((p2i_icst_n[0] + p2i_icst_n[1]) != 0)
    $display("[l1_icache] icst coverage: stores written into a line %0d (beside a fill's first clocks %0d), stores that cleared one %0d, lines read again for the prefetch alone %0d",
             p2i_icst_n[0], p2i_icst_n[3], p2i_icst_n[1], p2i_icst_n[2]);
// synthesis translate_on

// synthesis translate_off
// P2I VIDCODE: no line of the video window is kept, asked for in one request, or read while the prefetch does not say that the program needs it; its four
// reads go to its four double words in their order.
reg   [2:0] p2i_vc_k = 3'd0;
longint     p2i_vc_ref = 0, p2i_vc_n = 0;
always @(posedge clk) if (reset) p2i_vc_k <= 3'd0; else if (!vidcode_off_sim) begin
    if (state == S_LOOKUP) p2i_vc_k <= 3'd0;
    if (resp_vref_r) p2i_vc_ref <= p2i_vc_ref + 1;
    if ((state == S_LOOKUP) && (req_addr_r[31:17] == 15'h5) && !req_uncacheable_r && (|lookup_hit_vec))
        $fatal(1, "P2I VIDCODE MISMATCH: the instruction cache holds the line %08x of the video memory", {req_addr_r[31:4], 4'd0});
    if (tag_fill_write && fill_install_allowed && (req_addr_r[31:17] == 15'h5))
        $fatal(1, "P2I VIDCODE MISMATCH: the line %08x of the video memory is kept", {req_addr_r[31:4], 4'd0});
    if ((state == S_LOOKUP) && (req_addr_r[31:17] == 15'h5) && !vid_go && (vidcode_break_sim == 3'd3))
        $fatal(1, "P2I VIDCODE MISMATCH: the line %08x of the video memory is read, but the program does not need it yet", {req_addr_r[31:4], 4'd0});
    if (mem_valid_r && mem_ready && (mem_addr_r[31:17] == 15'h5)) begin
        if ((mem_burstcount_r != 8'd1) || (mem_addr_r !== {req_addr_r[31:4], p2i_vc_k[1:0], 2'b00}) || p2i_vc_k[2])
            $fatal(1, "P2I VIDCODE MISMATCH: read %0d of the line %08x of the video memory asks for %0d double words at %08x", p2i_vc_k, {req_addr_r[31:4], 4'd0},
                   mem_burstcount_r, mem_addr_r);
        p2i_vc_k <= p2i_vc_k + 3'd1;
        if (p2i_vc_k == 3'd3) p2i_vc_n <= p2i_vc_n + 1;
    end
end
final if ((p2i_vc_ref + p2i_vc_n) != 0)
    $display("[l1_icache] vidcode coverage: lines of the video memory asked for ahead of the program and not read %0d, read for it %0d", p2i_vc_ref, p2i_vc_n);
// synthesis translate_on

always_ff @(posedge clk) begin
    if (reset) begin
        state <= S_RESET_INIT;
        init_set <= {SET_BITS{1'b0}};
        req_valid_r <= 1'b0;
        ready_r <= 1'b0;
        resp_valid_r <= 1'b0;
        resp_vref_r <= 1'b0;                                // (vidcode)
        line_r <= 128'h0;
        mem_valid_r <= 1'b0;
        mem_addr_r <= 32'h0;
        mem_burstcount_r <= 8'h0;
        fill_requested <= 1'b0;
        snoop_tag_r <= {TAG_BITS{1'b0}};
        snoop_set_r <= {SET_BITS{1'b0}};
        snoop_valid_r <= 1'b0;
    end else begin
        ready_r <= (state == S_IDLE);
        resp_valid_r <= 1'b0;
        resp_vref_r <= 1'b0;                                // (vidcode)
        snoop_valid_r <= invalidate_valid || patch_valid;
        if (invalidate_valid) begin
            snoop_tag_r <= invalidate_addr[TAG_MSB:TAG_LSB];
            snoop_set_r <= invalidate_addr[SET_MSB:SET_LSB];
        end else if (patch_valid) begin
            snoop_tag_r <= patch_tag;
            snoop_set_r <= patch_set;
        end

        if (mem_valid_r && mem_ready)
            mem_valid_r <= 1'b0;

        case (state)
            S_RESET_INIT: begin
                plru_set[init_set] <= 3'b000;
                if (init_set == LAST_SET) begin
                    state <= S_IDLE;
                    ready_r <= 1'b1;
                end else begin
                    init_set <= init_set + 1'b1;
                end
            end

            S_IDLE: begin
                // P2i Lab (icap): the request registers load in every idle clock; the accept
                // clock's load is the request's (see icap above)
                if (!((icap_break_sim == 4'd1) && cpu_valid)) begin
                    req_addr_r <= cpu_addr;
                    req_uncacheable_r <= cpu_uncacheable;
                    req_tag_r <= cpu_tag;
                    req_set_r <= cpu_set;
                end
                // (A matching snoop clears its tag on this edge, while this
                // request reads the old one: icconf, above.)
                if (accept_cpu) begin
                    ready_r <= 1'b0;
                    req_valid_r <= 1'b1;
                    state <= S_LOOKUP;
                end
            end

            S_LOOKUP: begin
                req_valid_r <= 1'b0;
                if (icearly_go) begin                       // P2i Lab (icearly): the line a miss asks for
                    mem_addr_r <= {req_addr_r[31:4], 4'b0000};
                    mem_burstcount_r <= 8'd4;
                end

                if (lookup_hit_usable && !req_uncacheable_r) begin
                    plru_set[req_set_r] <= plru_update(rd_plru_r, lookup_way);
                    state <= S_IDLE;
                    ready_r <= 1'b1;
                end else begin
                    fill_way <= plru_victim(rd_plru_r);
                    fill_count <= {WORD_OFFSET_BITS{1'b0}};
                    fill_requested <= icearly_go;           // P2i Lab (icearly)
                    if (icearly_go)
                        mem_valid_r <= 1'b1;
                    // synthesis translate_off
                    if (icearly_go) p2i_ice_n <= p2i_ice_n + 1; else p2i_ice_late <= p2i_ice_late + 1;
                    // synthesis translate_on
                    fill_uncached_r <= req_uncacheable_r || (req_vid && (vidcode_break_sim != 3'd1)) ||      // (vidcode)
                                       (icst_on && lookup_hit && (icst_break_sim != 3'd4));                    // (icst) its copy here is kept
                    fill_vone_r <= req_vid && (vid_go || (vidcode_break_sim == 3'd3));
                    fill_vref_r <= req_vid && !(vid_go || (vidcode_break_sim == 3'd3));
                    state <= S_FILL;
                end
            end

            S_FILL: begin
                if (!fill_requested && !mem_valid_r && !(icearly ? mem_hold : mem_busy) && !fill_vref_r) begin
                    mem_valid_r <= 1'b1;
                    mem_addr_r <= {req_addr_r[31:4], (fill_vone_r && (vidcode_break_sim != 3'd2)) ? fill_count : 2'b00, 2'b00};      // (vidcode)
                    mem_burstcount_r <= fill_vone_r ? 8'd1 : 8'd4;
                    fill_requested <= 1'b1;
                end
                if (fill_vref_r) begin                      // P2i Lab (vidcode): a line of the video memory, not read
                    resp_valid_r <= 1'b1;
                    resp_vref_r <= 1'b1;
                    state <= S_IDLE;
                    ready_r <= 1'b1;
                end

                if (invalidate_valid && snp_inv_hit && !dmafill_off_sim)        // (snpar: live_snoop_fill_conflict)
                    fill_uncached_r <= 1'b1;                // P2i Lab (dmafill)

                if (mem_line_resp_valid) begin
                    line_r <= fl_c;                               // (iclast)
                    resp_valid_r <= 1'b1;
                    plru_set[fill_set] <= plru_update(rd_plru_r, fill_way);
                    state <= S_IDLE;
                    ready_r <= 1'b1;
                end else if (mem_resp_valid) begin
                    if (fill_count == {WORD_OFFSET_BITS{1'b1}}) begin
                        line_r <= fl_c;                               // (iclast)
                        resp_valid_r <= 1'b1;
                        // Only the tag-RAM fill write sets valid for fill_way.
                        // Do not restore any other way from the fill-start
                        // snapshot: a snoop during this fill must survive.
                        plru_set[fill_set] <= plru_update(rd_plru_r, fill_way);
                        state <= S_IDLE;
                        ready_r <= 1'b1;
                    end else if (fill_vone_r)
                        fill_requested <= 1'b0;             // (vidcode): the next double word
                    fill_count <= fill_count + 1'b1;
                end
            end

            default: state <= S_IDLE;
        endcase
    end
end

endmodule
