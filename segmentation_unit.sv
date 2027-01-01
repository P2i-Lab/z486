//
// Segmentation Unit
// Descriptor caches, segment limit and access checks, and address formation
//
`include "z486_platform.svh"
// P2i Lab (owntwo, timing only, 2026-12-17): the limit check of one of the two registers that can hold the offset (address_unit.sv: the
// address that an issuing instruction left, or the one that a microcode word worked out). Both are checked at once, each gated by
// its own ownership, so the choice between them, with the widest fan-out of the check, no longer stands in front of the compares.
// offset + k == limit without a carry chain as before (limeq, in the unit below). With 16-bit addressing the offset's upper half
// counts as zero: then the limit's bits 31:17 are zero and its bit 16 is the carry of the lower half. Check "P2I OWNTWO" (z486.sv and
// the unit below). +p2i_owntwo_break=N (simulation only, broken versions for it): 1, the ownership of the clock before; 2, that
// carry is not looked at; 3, a store's page is compared with the other register.
module seg_limit_check (
    input  logic [31:0] off,
    input  logic        full,            // 32-bit addressing, or a descriptor table
    input  logic [31:0] lim,
    input  logic [2:0]  en_sz,           // the last byte counts: an access of two bytes or more, of three or more, of four
    input  logic        en_ob,           // the first byte counts
    input  logic        en_ed,           // an expand-down segment
    input  logic        ed_big,          //   whose upper bound is 4 GB
    input  logic [1:0]  size,            // the access's bytes less one
    input  logic        brk,
    input  logic        rwf,             // P2i Lab (gpflat): the segment may not be written or read: in the second half only, for the fault's last gate (z486.sv)
    input  logic        xd,              // P2i Lab (xdown): an expand-down segment: whether its rooms count (rm8, rm16)
    input  logic        xd_on,           //   (0: it has none, as before)
    output logic        fault,
    output logic        rm8,             // P2i Lab (roomlim): eight bytes from the offset are inside the limit, and inside 64 KB with a 16-bit address
    output logic        rm16,            //   sixteen, and one more
    output logic [1:0]  part             // P2i Lab (limx): its two halves: the last byte's, and the first byte's or the expand-down segment's
);
    function automatic logic [31:0] meets(input logic [31:0] a, input logic [31:0] k, input logic [31:0] l);
        logic [31:0] given;
        given = (a & k) | ((a ^ k) & ~l);
        meets = ~(a ^ k ^ l ^ {given[30:0], 1'b0});
    endfunction
    wire [31:0] q0 = ~(off ^ lim);
    wire [31:0] q1 = meets(off, 32'd1, lim);
    wire [31:0] q2 = meets(off, 32'd2, lim);
    `Z486_KEEP_NODE wire [15:0] p0;
    `Z486_KEEP_NODE wire [15:0] p1;
    `Z486_KEEP_NODE wire [15:0] p2;
    genvar g;
    generate
    for (g = 0; g < 16; g = g + 1) begin : pair
        assign p0[g] = &q0[2*g +: 2];
        assign p1[g] = &q1[2*g +: 2];
        assign p2[g] = &q2[2*g +: 2];
    end
    endgenerate
    // P2i Lab (limx, timing only, 2026-12-20): what kind of access it is (behind the microcode word, and the x87's operand reads) stood
    // three gates before the fault, and the address's size five: the size is now chosen in the compares' last gate, and the kind of access
    // behind them. The fault stops every word that asks for the memory: some thirty groups of paths at 100 MHz began here. Check
    // "P2I OWNTWO" as before (below, and in z486.sv).
    `Z486_KEEP_NODE wire [2:0] nz;                                         // the limit's bits 31:26, 25:20 and 19:17 are 0
    `Z486_KEEP_NODE wire [2:0] ga;                                         // bits 11:0
    `Z486_KEEP_NODE wire [2:0] gb;                                         // bits 15:12
    `Z486_KEEP_NODE wire [2:0] gc;                                         // bits 27:16
    `Z486_KEEP_NODE wire [2:0] gd;                                         // bits 31:28
    `Z486_KEEP_NODE wire [1:0] gm;                                         // or the upper half of a 16-bit offset
    assign nz = {lim[31:26] == 6'd0, lim[25:20] == 6'd0, lim[19:17] == 3'd0};
    assign ga = {&p2[5:0], &p1[5:0], &p0[5:0]};
    assign gb = {&p2[7:6], &p1[7:6], &p0[7:6]};
    assign gc = {&p2[13:8], &p1[13:8], &p0[13:8]};
    assign gd = {&p2[15:14], &p1[15:14], &p0[15:14]};
    assign gm = {(&nz) && (brk ? !lim[16] : (lim[16] == (off[15] && !lim[15]))), (&nz) && !lim[16]};
    `Z486_KEEP_NODE wire m0 = ga[0] && gb[0] && (full ? (gc[0] && gd[0]) : gm[0]);
    `Z486_KEEP_NODE wire m1 = ga[1] && gb[1] && (full ? (gc[1] && gd[1]) : gm[1]);
    `Z486_KEEP_NODE wire m2 = ga[2] && gb[2] && (full ? (gc[2] && gd[2]) : gm[1]);
    wire [32:0] diff = {1'b0, lim} - {1'b0, off[31:16] & {16{full}}, off[15:0]};
    wire        ob = diff[32];                                             // the first byte is past the limit
    `Z486_KEEP_NODE wire lo3 = ({1'b0, off[2:0]} + {2'b00, size}) > 4'd7;
    `Z486_KEEP_NODE wire elo = (&off[15:3]) && lo3;
    `Z486_KEEP_NODE wire ehi = (&off[31:16]) && full;
    `Z486_KEEP_NODE wire eho = (|off[31:16]) && full;
    `Z486_KEEP_NODE wire ee = ed_big ? (ehi && elo) : (eho || elo);        // (limx)
    `Z486_KEEP_NODE wire fs = (m0 && en_sz[0]) || (m1 && en_sz[1]) || (m2 && en_sz[2]);
    `Z486_KEEP_NODE wire fo = (en_ob && ob) || (en_ed && (!ob || ee));
    `Z486_KEEP_NODE wire fo_p = (en_ob && ob) || (en_ed && (!ob || ee)) || rwf;          // (gpflat)
    assign part = {fs, fo_p};
    assign fault = fs || fo;
    // P2i Lab (roomlim, space only, 2026-12-23): the room behind the offset (room8, room16, below) from this subtraction, not from a third one behind the
    // choice between the two registers. Checks "P2I ROOM8", "P2I ROOM16" as before.
    wire far16 = |diff[31:4];
    wire top16 = (&off[15:4]) && !full;
    // P2i Lab (xdown, the Fast core, 2026-12-29): AN EXPAND-DOWN SEGMENT HAS ROOM TOO. Windows 95 gives every 32-bit program one: SS = DS = ES = 013Fh begins at 0
    // and holds what lies above its limit (some 50 KB, against null pointers) up to 4 GB. It had no room here, so REP MOVS and REP STOS never took their short
    // loops in such a program (4 clocks a double word instead of 2 and 1), nor an x87 operand of 8 bytes its one read. With the B bit and a 32-bit
    // address, an offset above the limit (ob) and below the last megabyte has 16 bytes behind it.
    `Z486_KEEP_NODE wire xd_r = xd_on && ed_big && full && !(&off[31:20]);
    wire rm8_a = far16 || diff[3] || (&diff[2:0]);
    wire top8  = top16 && off[3];
    assign rm16 = xd ? (ob && xd_r) : (!ob && far16 && !top16);
    assign rm8  = xd ? (ob && xd_r) : (!ob && rm8_a && !top8);
endmodule

module segmentation_unit
    import z486_pkg::*;
#(
    parameter [31:0] RESET_CS_BASE = 32'hFFFF_0000                   // P2i Lab (romlow, z486.sv)
)
(
    input              clk,
    input              reset_n,

    // Command interface — descriptor cache manipulation
    input              seg_cmd_valid,       // 1 when command should actually execute
    input              stssaf_pulse,        // STSSAF aluop: sideband so it coexists with a busop
    input              flt_tss,             // P2i Lab (tssflt): a limit fault in the TSS: the flag is set whether its word ran or not
    input              ctssaf_pulse,        // CTSSAF aluop: 608 pairs CTSSAF with SDEL, 74B STSSAF with IN=+
    input              instr_done,          // Instruction completed (RNI delay slot): clears the TSS access flag
    input      [3:0]   seg_cmd,            // SEG_CMD_* command (computed stall-independently)
    input      [3:0]   seg_target,         // Target segment (SEG_ES..SEG_GDT, SEG_NONE)
    input      [3:0]   exec_seg_cmd,       // Microcode command, independent of issue INIT_SEG
    input      [6:0]   exec_seg_go,        // P2i Lab (segcmd): its descriptor write: {DESC, SBRM, SAR, SLIM, SDEH, SDES, SDEL}
    input              exec_seg_upd,       // P2i Lab (segpre): it is UPDATE_SEG (a register beside the word)
    input              exec_seg_dsw,       //   or DESCSW
    input      [3:0]   exec_seg_target,    // Microcode target, independent of issue INIT_SEG
    input      [3:0]   exec_seg_own,       // P2i Lab (segkind): the word's own part of it (0, ES's code, when another names it)
    input              exec_seg_irf,       //   COUNTR names it,
    input              exec_irf_own,       //   and names a segment register
    input      [2:0]   exec_em_pre,        // P2i Lab (effpre): the word's {DESSTK, a table or I/O, a segment selected}
    input              exec_em_ss,         //   it selects the segment of the instruction's address, SS
    input      [2:0]   exec_xd_ix,         // P2i Lab (xdidx, xdpre): the descriptor register that the word reads, whatever names it
    input              exec_xd_sts,        // P2i Lab (xdpre): the word is STSSAF and selects no segment (a register beside the word)
    input      [1:0]   exec_seg_wcs,       //   and holds SDES, SDEL (the same; whether it writes: exec_seg_go)
    input      [3:0]   exec_seg_wck,       // P2i Lab (segsrc): and SBRM, SAR, SLIM, SDEH: its own kind, for the choice of the data
    input      [10:0]  exec_seg_sel,       // P2i Lab (segwt): the descriptor register that it writes, a bit for each (ucode_rom.sv, wdst_predecode),
    input      [2:0]   exec_seg_sr,        //   the instruction's segment field,
    input      [3:0]   exec_seg_cnt,       //   the segment that COUNTR names
    input      [31:0]  exec_seg_sval,      // P2i Lab (segsrc): the value of SAR, SLIM, SDEH and a table's base or limit, from the registers that they read
    input      [31:0]  exec_seg_tval,      //   the one of SDES and SDEL
    // P2i Lab: the microcode word's own payload and STSSAF / CTSSAF (exact under uc_exec), and
    // the INIT_SEG target of an issuing instruction, so that i_issue selects at the last level.
    input      [31:0]  exec_seg_data,
    // P2i Lab (study 7, ssrt): dest_value (= exec_seg_data under SAR / SLIM / SDEH) and
    // alu_src_data (= exec_seg_data under SDES / SDEL)
    input      [31:0]  exec_seg_dval,
    input      [31:0]  exec_seg_aval,
    input              exec_stssaf,
    input              exec_ctssaf,
    input      [3:0]   init_seg_target,
    input              init_addr32,        // D2 instruction address size for INIT_SEG
    input              init_esc,           // P2i Lab (xwrap): it is an x87 instruction: behind its first address no step is cut
    input              init_stack_op,      // D2 stack operation for INIT_SEG
    input              clear_descsw,       // DESSTK mode bit for UPDATE_SEG
    input      [31:0]  seg_data,           // Descriptor command payload
    input      [31:0]  desc_lo,            // Descriptor low DWORD (from TMPC)
    input      [31:0]  desc_hi,            // Descriptor high DWORD (saved at PTOVRR)
    input      [15:0]  slctr,              // SLCTR register (null selector check for SDEL)
    input prot_transition_t transition,    // Protection-driven descriptor updates

    output seg_desc_t  desc_cache [0:7],   // ES..GS, TR, and LDTR hidden descriptors
    // P2i Lab: {L >= 16, L - 16} of the SS entry, L = its effective limit capped at FFFFh,
    // registered with desc_cache[SS] (z486.sv: the 16-bit stack room check)
    output logic       ss_room_tv,
    output logic [15:0] ss_room_t,
    output logic        ss_room_we,              // P2i Lab (roomq): the word writes SS's limit: ss_room_t changes
    // P2i Lab: the flat flags of desc_cache[SS] / desc_cache[DS], registered with them (z486.sv,
    // data_access.sv: the direct POP / RET of a flat 32-bit SS and MOV AL/eAX,moffs of a flat DS)
    output logic       ss_flat32,
    output             ss_xds,          // P2i Lab (xdown): SS is an expand-down segment with the B bit and a limit below 1 MB, and no word writes it now
    output logic       ds_flat,
    output logic [31:0] idt_base,
    output logic [19:0] idt_limit,
    output logic [31:0] gdt_base,
    output logic [19:0] gdt_limit,
    input              lbas_dr_sel,        // COUNTR selects DR0-3/TR6-7: LBAS reads lbas_dr_value
    input      [31:0]  lbas_dr_value,

    // Segment state (set by commands, used by address translation and z486)
    output reg [3:0]   seg_sel,            // Active segment for memory ops
    output reg         seg_is_io,          // seg_sel == SEG_IO, mirrored at every seg_sel write
                                           // (keeps the 4-bit compare out of the stall/uc_exec cone)
    output reg         is_dtable,          // Accessing GDT/IDT
    output reg         descsw_mode,        // Cross-privilege stack switch active
    output reg         tss_access_flag,    // TSS access flag (for JTSSAF)

    // Address translation — offset → linear address + fault check
    input              pe,                 // CR0.PE - protected mode enable
    input              vm,                 // EFLAGS.VM - V86 mode
    input      [1:0]   cpl,                // Current privilege level
    input      [31:0]  offset,             // Segment offset (EA or IND)
    input      [1:0]   access_size,        // 0=byte, 1=word, 3=dword
    input              check_en,           // Limit check enabled this cycle
    input              is_mem_op,          // Memory operation (needs limit check)
    input              is_write,           // Write operation (needs writable check)
    input              is_write_wd,        // P2i Lab (gpflat): the word in execution writes, or checks the right to: a register beside it

    output             eff_mask_pending,   // Next (addr_size || is_dtable): 0 => mask offset to 16b
    output     [31:0]  seg_base_exec,      // Pending base excluding issue-only INIT_SEG
    output             eff_mask_exec,      // Pending mask excluding issue-only INIT_SEG
    output             seg_fault,          // Segment limit/protection fault
    output             is_stack_fault,     // Fault is on SS (→ #SS not #GP)
    output             limit_fault_any,    // P2i Lab: the limit part of seg_fault, check_en aside
    output     [1:0]   lim_f,              // P2i Lab (owntwo): the limit part alone, from each of the two registers of the offset
    output logic [3:0] lim_p,               // P2i Lab (limx): each register's answer in its two halves
    output             rw_fault,           //   and the write / read permission's
    input              x87_wrap,           // P2i Lab (xwrap, z486.sv): the offset has gone round the end of its segment
    output             offset_top,         //   the offset's highest bit
    output             room8,              // P2i Lab (m64x): 8 bytes from the offset fit (see below)
    output             room16,             // P2i Lab (fmv): 16 bytes from the offset fit, and one more
    output             lim_al,             // P2i Lab (fst): the limit is the last byte of a double word

    // Decoder D2: issuing instruction, EA recipe, displacement and D2 segment base (ISLA/IESSEG, K2Q)
    input  logic au_instr_issue,
    input  dec_entry_t au_instr,
    input  logic au_d2_start,
    input  logic au_d2_start_rst,    // P2i Lab (easrst): the same, or a reset
    input  ea_dec_t au_d2_ea,
    input  ea_dec_t au_d2_ea_raw,         // P2i Lab (earraw, address_unit.sv)
    input  logic au_d2_ea_on,
    input  logic au_d2_ea_cx,
    input  logic au_d2_ea_si,                                                           // P2i Lab (lods3)
    input  ea_dec_t au_d2_ea_kept,        // P2i Lab (eaidx): the kept target's instruction (dtc), which D2 takes at a flush
    input  logic au_d2_kept,
    input  logic au_d2_ea3_d1,             // P2i Lab (easel)
    input  logic au_d2_ea3_kept,
    input  logic au_split_ea_prepare,
    input  logic au_split_ea_use,
    input  logic [2:0] au_split_ea_adjust,
    input  logic [31:0] au_displacement,
    input  logic [31:0] au_moffs_lit,            // P2i Lab (mofflit)
    input  logic au_branch_relative,
    input  logic [31:0] au_branch_target_eip,
    input  logic [31:0] au_issue_seg_base,
    input  logic au_issue_eff_mask,

    // Datapath: I-bus base/index reads and E-stage operands
    output gpr_ref_t au_ea_base,
    output gpr_ref_t au_ea_index,
    output logic [1:0] au_ea_vk,          // P2i Lab (eavld)
    output logic [2:0] au_ea_base_cmp,         // P2i Lab (eafold)
    output logic [2:0] au_ea_index_cmp,
    output logic [19:0] au_ea_sel_b,           // P2i Lab (easel)
    output logic [17:0] au_ea_sel_x,
    input  logic [31:0] au_ea_base_value,
    input  logic [31:0] au_ea_index_value,
    input  logic [31:0] au_ea_base_sum,        // P2i Lab (eahit)
    input  logic [31:0] au_ea_index_sum,
    output logic [31:0] au_ea_partial,
    input  logic [31:0] au_forwarded_esp,
    input  logic [31:0] au_esp_new,            // P2i Lab (stkthr)
    input  logic [31:0] au_esp_sig,
    input  logic [31:0] au_esp_reg,
    input  logic        au_esp_is_new,
    input  logic        au_esp_is_sig,
    input  logic [31:0] au_source_value,
    input  logic [31:0] au_alu_value,
    input  logic [31:0] au_alu_value_hold,
    input  logic [31:0] au_iv_a,                   // P2i Lab (ivsrc)
    input  logic [31:0] au_iv_b,
    input  logic [15:0] au_iv_xa,
    input  logic [15:0] au_iv_xb,
    output logic        au_iv_m16,
    input  logic au_is_dword,

    // Microsequencer: E-stage IND control
    input  logic au_exec,
    input  logic au_exec_addr32,
    input  logic [5:0] au_alu_source,
    input  logic [8:0] au_ind_ctrl,
    input  logic au_jcc_word,

    // Paging and control registers: fault readback
    input  logic [2:0] au_fault_code,
    input  logic [31:0] au_fault_addr,
    input  logic [31:0] au_cr3,

    // LA bus to paging and cache
    output logic [31:0] au_issue_linear,
    output logic [1:0] au_issue_linear_low,
    output logic [31:0] au_issue_mem_linear,
    output logic [31:0] au_lin_m,          // P2i Lab (linsel): the pieces of au_issue_mem_linear
    output logic [15:0] au_lin_w,
    output logic        au_lin_c,
    output logic        au_lin_ea,
    output logic        au_lin_ea16,
    output logic [31:0] au_lin_oth,
    output logic        au_ea_a16,         //   the ModR/M address in D2 has 16 bits
    output logic [31:0] au_lin_iss,        // P2i Lab (owntwo)
    output logic [31:0] au_lin_exe,
    output logic        au_lin_own,
    output logic [31:0] au_ind_linear,
    output logic au_ind_linear_valid,

    // EA bus and IND to control and datapath
    output logic [31:0] au_issue_ea,
    output logic [31:0] au_ea,
    output logic [31:0] au_ind,
    output logic [31:0] au_ind_delta,
    output logic        au_ind_delta_dword   // P2i Lab: au_ind_delta is +4 or -4 (a register)
);

reg [3:0]   desc_write_seg;     // Tracks target segment for SDES/SDEL
reg         stack_push_mode;    // Stack push direction active (internal; demoted from output)
reg         dt_target_idt;      // Tracks GDTR vs IDTR for SBAS/SLIM_TABLE
reg         addr_size;          // 1=32-bit, 0=16-bit effective address
reg [31:0]  seg_base_r;         // Registered segment base
reg [31:0]  seg_limit_r;        // Registered segment limit
reg         seg_expdown_r;      // Registered segment is expand-down data
reg         seg_big_r;          // and its B bit (upper bound 4 GB, else 64 KB)

// Full hidden descriptors exist only for the six architectural segment
// registers, TR, and LDTR. GDTR/IDTR contain only base+limit, and SEG_IO is a
// stateless pseudo-segment. Keeping those out of the variable-write array
// avoids synthesizing complete descriptor entries and their write muxes.
function automatic [2:0] desc_index(input [3:0] target);
    case (target)
        SEG_ES, SEG_CS, SEG_SS, SEG_DS, SEG_FS, SEG_GS:
            desc_index = target[2:0];
        SEG_TR:  desc_index = 3'd6;
        SEG_LDT: desc_index = 3'd7;
        default: desc_index = 3'd0;
    endcase
endfunction

function automatic logic desc_target_valid(input [3:0] target);
    desc_target_valid = (target <= SEG_GS) || (target == SEG_TR) ||
                        (target == SEG_LDT);
endfunction

function automatic seg_desc_t desc_for(input [3:0] target);
    seg_desc_t d;
    begin
        d = '0;
        case (target)
            SEG_ES, SEG_CS, SEG_SS, SEG_DS, SEG_FS, SEG_GS:
                d = desc_cache[target[2:0]];
            SEG_TR:  d = desc_cache[6];
            SEG_LDT: d = desc_cache[7];
            SEG_IDT: begin
                d = seg_desc_idt_real_mode();
                d.base = idt_base;
                d.limit = idt_limit;
            end
            SEG_GDT: begin
                d = seg_desc_idt_real_mode();
                d.base = gdt_base;
                d.limit = gdt_limit;
            end
            default: ;
        endcase
        desc_for = d;
    end
endfunction

// Instruction state latched from SEG_CMD_INIT_SEG
reg         i_addr32_r;
reg         i_stack_op_r;

wire [31:0] ES_base = desc_cache[SEG_ES].base;
wire [31:0] CS_base = desc_cache[SEG_CS].base;
wire [31:0] SS_base = desc_cache[SEG_SS].base;
wire [31:0] DS_base = desc_cache[SEG_DS].base;
wire [31:0] FS_base = desc_cache[SEG_FS].base;
wire [31:0] GS_base = desc_cache[SEG_GS].base;
// (the old seg_sel-keyed `seg_base` combinational mux was dead -- seg_base_r is
//  driven from seg_base_for(seg_target); removed to recover the 6-way mux.)

wire [31:0] eff_offset = (addr_size || is_dtable) ? offset : {16'h0, offset[15:0]};
// P2i Lab (space, 2026-12-23): +p2i_sgsp_break=N (simulation only): broken versions for the checks of this file's space changes: 1, the room behind
// the offset is the other register's (roomlim); 2, a new limit gives room in the very next clock (roomthr); 3, half of the "no limit" is
// lost (limones); 4, a real mode load of ES moves the interrupt table (idtsb).
logic [2:0] sgsp_break_sim = 3'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_sgsp_break=%d", sgsp_break_sim)) sgsp_break_sim = 3'd0;
// synthesis translate_on

// Compute the older microcode instruction's relocation view independently of
// a simultaneous issue-time INIT_SEG.  This prevents D2 admission and its EA
// from selecting the execution address register's base/mask inputs.
reg        addr_size_exec_c;
logic      xwrap_off_sim = 1'b0;                         // P2i Lab (xwrap, z486.sv)
// synthesis translate_off
initial if ($test$plusargs("p2i_xwrap_off")) xwrap_off_sim = 1'b1;
// synthesis translate_on
// A 16-bit address at the end of 64 KB, in a segment whose limit is above FFFFh, goes on beyond 64 KB: a later processor does the same for
// every operand of up to 8 bytes. That one cuts the address of the later pieces of a 10-byte operand and of the images to 16 bits; here
// they go on in line too (nothing is known of a 486 there; tests/p2i/p2i_xwrap5).
wire       init_esc32 = init_esc && !xwrap_off_sim;
logic      rmss_off_sim = 1'b0;                          // P2i Lab (rmss, address_unit.sv)
// synthesis translate_off
initial if ($test$plusargs("p2i_rmss_off")) rmss_off_sim = 1'b1;
// synthesis translate_on
reg        is_dtable_exec_c;
always_comb begin
    addr_size_exec_c = addr_size;
    is_dtable_exec_c = is_dtable;
    case (exec_seg_cmd)
        SEG_CMD_UPDATE_SEG: begin
            is_dtable_exec_c = (exec_seg_target == SEG_IDT ||
                                exec_seg_target == SEG_GDT);
            if (clear_descsw) begin
                addr_size_exec_c = (pe || !rmss_off_sim) ? desc_cache[SEG_SS].D_B : i_addr32_r;
            end else if (exec_seg_target == SEG_IO) begin
                addr_size_exec_c = 1'b1;
            end else begin
                addr_size_exec_c = i_addr32_r;                     // (popssm: also when that segment is SS)
            end
        end
        SEG_CMD_DESCSW: begin
            addr_size_exec_c = (pe || !rmss_off_sim) ? desc_cache[SEG_CS].D_B : i_addr32_r;
            is_dtable_exec_c = 1'b0;
        end
        default: ;
    endcase
end
// P2i Lab (effpre, timing only, 2026-12-22): the same from what the word's predecode says (ucode_rom.sv em_pre_predecode). The word's bus code
// and destination became a command and a target, the target was compared with the segments' numbers, and the size came behind that:
// six gates in front of the address adder. No word that selects a segment names SS otherwise than by DEST_DESSTK or by the instruction's
// address. Check "P2I EFFPRE". +p2i_effpre_break=N (simulation only, broken versions for it): 1, a table or the I/O space has the
// code's size; 2, the former rule for the instruction's address in SS (popssm, below); 3, the new stack's descriptor (DESCSW, in CS)
// is not looked at.
// P2i Lab (popssm, 2026-12-22): only the stack itself (DESSTK, DESCSW) has the address size of its descriptor's B bit. The one word of
// a stack instruction that selects the instruction's own address, POP's 0AD ("POP m"), took B as well when that address was in SS:
// POP [ESP] or POP [EBP+n] from 32-bit code with a 16-bit stack went to the address's low 16 bits, and a 16-bit address with a
// 32-bit stack was not cut. It now has the instruction's address size, as it has through any other segment.
logic [1:0] effpre_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_effpre_break=%d", effpre_break_sim)) effpre_break_sim = 2'd0;
// synthesis translate_on
wire em_one  = exec_em_pre[1] && (effpre_break_sim != 2'd1);
wire em_hold = !exec_em_pre[0] && !exec_seg_dsw && (addr_size || is_dtable);
wire em_cs   = exec_seg_dsw && (effpre_break_sim != 2'd3);                                                    // the CS slot's descriptor
wire em_ssm  = exec_em_ss && (i_stack_op_r || stack_push_mode) && (effpre_break_sim == 2'd2);
wire em_stk  = (pe || !rmss_off_sim) && (exec_em_pre[2] || exec_seg_dsw || em_ssm);
`Z486_KEEP_NODE wire em_db = em_cs ? desc_cache[SEG_CS].D_B : desc_cache[SEG_SS].D_B;
assign eff_mask_exec = em_one || em_hold || (em_stk ? em_db : ((exec_em_pre[0] || exec_seg_dsw) && i_addr32_r));
// synthesis translate_off
longint p2i_em_n [0:4];
initial for (int k = 0; k < 5; k++) p2i_em_n[k] = 0;
always @(posedge clk) if (reset_n && au_exec) begin
    if (eff_mask_exec !== (addr_size_exec_c || is_dtable_exec_c))
        $fatal(1, "P2I EFFPRE MISMATCH: 32-bit addresses %b, before %b (command %0d target %0d, predecode %b, SS %b)", eff_mask_exec,
               addr_size_exec_c || is_dtable_exec_c, exec_seg_cmd, exec_seg_target, exec_em_pre, exec_em_ss);
    if (exec_em_pre[0]) begin
        if (em_one) p2i_em_n[0] <= p2i_em_n[0] + 1;
        else if (exec_em_pre[2]) p2i_em_n[1] <= p2i_em_n[1] + 1;
        else if (exec_em_ss && (i_stack_op_r || stack_push_mode)) p2i_em_n[2] <= p2i_em_n[2] + 1;
        else p2i_em_n[3] <= p2i_em_n[3] + 1;
    end
    if (exec_seg_dsw) p2i_em_n[4] <= p2i_em_n[4] + 1;
end
final $display("[segmentation_unit] effpre coverage: tables and I/O %0d, DESSTK %0d, a stack instruction's own address in SS %0d, other segments %0d, DESCSW %0d",
               p2i_em_n[0], p2i_em_n[1], p2i_em_n[2], p2i_em_n[3], p2i_em_n[4]);
// synthesis translate_on

// P2i Lab (segsel, 2026-12-16): the microcode word in EX reads the descriptor registers once. A
// word needs one descriptor at most: the segment it selects (UPDATE_SEG), CS (DESCSW), SS
// (STSSAF, when SS is the selected segment), or the target of its readback into IND (LAR, LLIM,
// LBAS; such a word carries no segment command). One index (xd_idx) therefore serves the new base
// (the relocation of IND, seg_base_r) and LBAS, the new limit and LLIM, the expand-down and B bits
// and LAR's access rights; the table bases and limits, the constants and the held base join after
// the read. Until then every one of them had its own read of the eight registers. The same values
// in every word that uses them: checks SEGSEL below and SEG REF (the old blocks) further down.
// +p2i_segsel_break (simulation only, broken versions for the checks): 1 the SS slot for DESCSW
// (z486.sv), 2 no reload at STSSAF, 3 the GDT's base for a selector with TI = 1.
logic [1:0] segsel_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_segsel_break=%d", segsel_break_sim)) segsel_break_sim = 2'd0;
// synthesis translate_on
wire        rb_lar  = (au_ind_ctrl[3:0] == 4'd6);       // the readbacks' codes (ucode_rom.sv, ind_ctrl)
wire        rb_llim = (au_ind_ctrl[3:0] == 4'd7);
wire        rb_lbas = (au_ind_ctrl[3:0] == 4'd8);
wire        xs_upd  = exec_seg_upd;                     // (exec_seg_cmd == SEG_CMD_UPDATE_SEG: check SEGPRE in z486.sv)
wire        xs_dsw  = exec_seg_dsw;
wire        xs_sts  = exec_xd_sts && (seg_sel == SEG_SS) && (segsel_break_sim != 2'd2);                          // (xdpre)
wire        xt_arch = (exec_seg_target <= SEG_GS);      // ES, CS, SS, DS, FS, GS
wire        xt_tr   = (exec_seg_target == SEG_TR);
wire        xt_ldt  = (exec_seg_target == SEG_LDT);
wire        xt_gdt  = (exec_seg_target == SEG_GDT);
wire        xt_idt  = (exec_seg_target == SEG_IDT);
// P2i Lab (xdidx, xdpre): exec_xd_ix is the register to read (TR 6; LDT 7, also for a GDT target with TI = 1; CS for DESCSW: it holds
// the new stack's descriptor).
wire [2:0] xd_idx = exec_xd_ix;
// synthesis translate_off
logic [2:0] p2i_xd_ref;                                 // (segsel: as it was written)
always_comb begin
    if (xs_dsw)
        p2i_xd_ref = 3'd1;
    else if (xs_sts)
        p2i_xd_ref = 3'd2;
    else if (xt_arch)
        p2i_xd_ref = (xs_upd && (exec_seg_target == SEG_SS) && descsw_mode && !clear_descsw) ? 3'd1 : exec_seg_target[2:0];
    else
        p2i_xd_ref = xt_tr ? 3'd6 : 3'd7;
end
always @(posedge clk)
    // (xdpre: where it is read, by a word that runs: with a breakpoint armed the words behind an instruction's end stand there unexecuted, and the exit of an
    // interrupted string has left descsw_mode set)
    if (reset_n && au_exec && (xs_upd || xs_dsw || xs_sts || rb_lar || rb_llim || rb_lbas) && (xd_idx !== p2i_xd_ref))
        $fatal(1, "P2I XDIDX MISMATCH: descriptor %0d, the target %0d's is %0d", xd_idx, exec_seg_target, p2i_xd_ref);
always @(posedge clk)
    if (reset_n && ((xs_sts !== (exec_stssaf && (seg_sel == SEG_SS) && !xs_upd && !xs_dsw && (segsel_break_sim != 2'd2))) ||
                    ((exec_seg_go != 7'd0) && ((|exec_seg_wcs) !== (exec_seg_go[1] || exec_seg_go[0])))))
        $fatal(1, "P2I XDIDX MISMATCH: STSSAF %b, SDES SDEL %b, the word writes %b", xs_sts, exec_seg_wcs, exec_seg_go);
// synthesis translate_on
wire [31:0] xd_base = desc_cache[xd_idx].base;
wire [20:0] xd_lim  = {desc_cache[xd_idx].G, desc_cache[xd_idx].limit};
wire [7:0]  xd_ar   = {desc_cache[xd_idx].P, desc_cache[xd_idx].DPL, desc_cache[xd_idx].S,
                       desc_cache[xd_idx].seg_type};
wire        xd_db   = desc_cache[xd_idx].D_B;
// P2i Lab (segkind, timing only, both cores, 2026-12-24): WHAT KIND OF SEGMENT A WORD NAMES. The target (exec_seg_target) is put together from the word,
// the instruction's address, its segment field and COUNTR; its decode stood behind that, and the choice of the base and of the limit behind the
// decode: in nine compiles of ten one of the slowest ways into IND, by words that do not exist (a readback of the segment that the
// instruction's field names). A word that selects a segment names it itself, or it is the one of the instruction's address, always one
// of the six (its own part is 0, ES's code, then); a word that reads a descriptor back names it itself or by COUNTR. So the kind comes from the
// word's own registers in one gate. LLIM's value has a choice of its own beside the limit that a word loads. Checks "P2I SEGKIND" (the
// kinds) and "P2I SEGSEL" (the values), as before. +p2i_segkind_break=N (simulation only, broken versions for them): 1, TR is no descriptor for a word
// that selects it; 2, nor for a readback; 3, LLIM of a table gives 0.
logic [1:0] segkind_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_segkind_break=%d", segkind_break_sim)) segkind_break_sim = 2'd0;
// synthesis translate_on
wire        xk_desc = (exec_seg_own <= SEG_GS) || ((exec_seg_own == SEG_TR) && (segkind_break_sim != 2'd1));
wire        xk_gdt  = (exec_seg_own == SEG_GDT);
wire        xk_idt  = (exec_seg_own == SEG_IDT);
`Z486_KEEP_NODE wire        rk_desc = exec_seg_irf ? exec_irf_own
                                                   : (exec_seg_own <= SEG_GS) || ((exec_seg_own == SEG_TR) && (segkind_break_sim != 2'd2)) || (exec_seg_own == SEG_LDT);
// synthesis translate_off
always @(posedge clk)
    if (reset_n && ((xs_upd && (exec_seg_irf || (xk_desc !== (xt_arch || xt_tr)))) || ((rb_lar || rb_llim || rb_lbas) && (rk_desc !== (xt_arch || xt_tr || xt_ldt))) ||
                    ((xs_upd || rb_lar || rb_llim || rb_lbas) && ((xk_gdt !== xt_gdt) || (xk_idt !== xt_idt)))))
        $fatal(1, "P2I SEGKIND MISMATCH: target %0d (the word's own %0d, by COUNTR %b %b): a descriptor %b %b, GDT %b, IDT %b (selects %b, reads back %b%b%b)",
               exec_seg_target, exec_seg_own, exec_seg_irf, exec_irf_own, xk_desc, rk_desc, xk_gdt, xk_idt, xs_upd, rb_lar, rb_llim, rb_lbas);
// synthesis translate_on
// the base: a descriptor, GDTR, IDTR, zero (I/O and the targets without a base) or the held one
wire        xb_desc = xs_dsw || xs_sts ||
                      (xs_upd && (xk_desc || (xk_gdt && slctr[2] && (segsel_break_sim != 2'd3)))) ||
                      (rb_lbas && rk_desc);
wire        xb_hold = !(xs_upd || rb_lbas);             // (DESCSW and STSSAF: xb_desc goes first)
wire [31:0] xb_oth  = xb_hold ? seg_base_r : xk_gdt ? gdt_base : xk_idt ? idt_base : 32'h0;
wire [31:0] seg_base_exec_x = xb_desc ? xd_base : xb_oth;
assign seg_base_exec = seg_base_exec_x;
// the limit: {G, limit} of a descriptor, the table limits (LLIM), no limit (4 GB) or zero
// (segkind: the limit that a word loads; LLIM's is rl_val, below)
wire        xl_desc = xs_dsw || xs_sts || (xs_upd && xk_desc);
// P2i Lab (rmidt, 2026-12-23): in real mode the read of an interrupt's vector (the only word that selects the IDT there: 8A5, read at 8A6)
// is checked against the IDT's limit: "a double fault if the interrupt's vector lies beyond the IDT's limit" on the 386 and 486 (Intel,
// Architecture Compatibility; the Pentium manual's real-mode chapter), and a shutdown when vector 8 lies beyond it too: LIDT with a limit
// of 0 and an INT 3 reset a PC in real mode as in protected mode. There was no limit there. The fault is a double fault (event_control.sv,
// rm_idt_fault), not the general protection of a later processor. In protected mode the gate's test is protection.sv's.
// +p2i_rmidt_off (simulation): as before.
logic       rmidt_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_rmidt_off")) rmidt_off_sim = 1'b1;
// synthesis translate_on
wire        xl_idt  = xk_idt && !pe && !rmidt_off_sim;
wire [20:0] xl_oth  = {21{!xl_idt}} | {5'd0, idt_limit[15:0]};
// P2i Lab (xdpre): the descriptor's limit is spread by its own G bit in the gate that takes it; the others come whole.
// P2i Lab (limones, space only, 2026-12-23): the others are a table's limit of 16 bits, or all ones: their upper half is one signal (it was sixteen gates
// kept by name). Check "P2I LIMONES" (simulation).
`Z486_KEEP_NODE wire        xl_ones = !xl_desc && !xl_idt;
`Z486_KEEP_NODE wire [15:0] xl_o16  = xl_desc ? 16'd0 : xl_oth[15:0];
wire [31:0] xl_o32  = {{8{xl_ones && (sgsp_break_sim != 3'd3)}}, {8{xl_ones}}, xl_o16};
wire [31:0] xl_val  = ({32{xl_desc}} & (xd_lim[20] ? {xd_lim[19:0], 12'hFFF} : {12'h000, xd_lim[19:0]})) | xl_o32;
// synthesis translate_off
always @(posedge clk)
    if (reset_n && (xl_o32 !== (xl_desc ? 32'd0 : expand_raw_limit(xl_oth))))
        $fatal(1, "P2I LIMONES MISMATCH: limit %08x, before %08x (table limits %05x %05x)", xl_o32, xl_desc ? 32'd0 : expand_raw_limit(xl_oth),
               gdt_limit, idt_limit);
// synthesis translate_on
// {expand-down, B}: a data segment's; during DESCSW the new stack descriptor sits in the CS slot
wire        xe_desc = xs_dsw || xs_sts || (xs_upd && xt_arch && (exec_seg_target != SEG_CS));
wire [1:0]  xe_val  = xe_desc ? {!xd_ar[3] && xd_ar[2], xd_db} : 2'b00;
// LAR: the access rights (IDTR and GDTR: those of seg_desc_idt_real_mode())
wire [7:0]  xa_val  = rk_desc ? xd_ar : (xk_gdt || xk_idt) ? 8'h92 : 8'h00;                    // (segkind)
// LLIM (segkind): the descriptor's limit, spread by its G bit, or a table's
wire [15:0] rl_tab  = (({16{xk_gdt}} & gdt_limit[15:0]) | ({16{xk_idt}} & idt_limit[15:0])) & {16{segkind_break_sim != 2'd3}};
wire [31:0] rl_val  = rk_desc ? (xd_lim[20] ? {xd_lim[19:0], 12'hFFF} : {12'h000, xd_lim[19:0]}) : {16'd0, rl_tab};

// P2i Lab: the next (addr_size || is_dtable): an issuing instruction's INIT_SEG mask (the
// decoder's issue mask, the same expression), else the microcode word's, else the held one.
assign eff_mask_pending = au_instr_issue ? au_issue_eff_mask
                        : au_exec ? eff_mask_exec
                        : (addr_size || is_dtable);

assign is_stack_fault = (seg_sel == SEG_SS);

// Split into subtractor + size comparison to keep access_size off the 32-bit critical path
wire [32:0] base_diff = {1'b0, seg_limit_r} - {1'b0, eff_offset};
wire start_out_of_bounds = base_diff[32];
// access_size encoding (0=byte,1=word,3=dword) == bytes-1, so check remaining < access_size
wire [31:0] diff_res = base_diff[31:0];
// P2i Lab (timing study 8, limcmp): diff_res < access_size (diff_res[31:3] == 0 && diff_res[2:0] <
// access_size) is (diff == 0 && s > 0) || (diff == 1 && s > 1) || (diff == 2 && s > 2), and diff == k
// is eff_offset == seg_limit_r - k (mod 2^32): three equality compares, so the fault no longer waits for
// the subtractor's sum bits; the subtractor stays for start_out_of_bounds. Check LIMCMP below.
// P2i Lab (limeq, timing only, 2026-12-17): offset + k == limit needs no carry chain: each bit of the sum is the limit's
// when its carry in is offset ^ k ^ limit there, and it then gives the carry (offset & k) | ((offset ^ k) & ~limit) to the
// next one; the sum is the limit when every carry given is the one needed. Two bits ask for one 6-input function, where the
// limit's two decrements were carry chains in front of the compares. +p2i_limeq_break=1 (simulation only, a broken version
// for the check LIMCMP): the two lowest bits of offset + 1 are not looked at.
logic        limeq_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_limeq_break")) limeq_break_sim = 1'b1;
// synthesis translate_on
function automatic logic [31:0] plus_meets(input logic [31:0] a, input logic [31:0] k, input logic [31:0] l);
    logic [31:0] given;
    given = (a & k) | ((a ^ k) & ~l);
    plus_meets = ~(a ^ k ^ l ^ {given[30:0], 1'b0});
endfunction
wire [31:0] lq_o1 = plus_meets(eff_offset, 32'd1, seg_limit_r);
wire [31:0] lq_o2 = plus_meets(eff_offset, 32'd2, seg_limit_r);
`Z486_KEEP_NODE wire [15:0] lq_p1;
`Z486_KEEP_NODE wire [15:0] lq_p2;
genvar lqc;
generate
for (lqc = 0; lqc < 16; lqc = lqc + 1) begin : limeq_pair
    assign lq_p1[lqc] = (&lq_o1[2*lqc +: 2]) || (limeq_break_sim && (lqc == 0));
    assign lq_p2[lqc] = &lq_o2[2*lqc +: 2];
end
endgenerate
wire size_fault = ((access_size != 2'd0) && (eff_offset == seg_limit_r)) ||
                  ((access_size[1]) && (&lq_p1)) ||
                    ((access_size == 2'd3) && (&lq_p2));
// synthesis translate_off
wire p2i_size_fault_old = (diff_res[31:3] == 29'd0) && (diff_res[2:0] < access_size);
always @(posedge clk)
    if ((^{seg_limit_r, eff_offset, access_size} !== 1'bx) && (size_fault !== p2i_size_fault_old))
        $fatal(1, "P2I LIMCMP MISMATCH: size fault %b old %b (limit %08x offset %08x size %0d)",
               size_fault, p2i_size_fault_old, seg_limit_r, eff_offset, access_size);
// synthesis translate_on
// Expand-down data segments allow offsets limit+1 .. 0xFFFF (B=0) or
// 0xFFFFFFFF (B=1); the access faults if it starts at or below the limit or
// its last byte passes the upper bound.
wire [3:0] low_end = {1'b0, eff_offset[2:0]} + {2'b00, access_size};
wire ed_end_fault = seg_big_r
                  ? ((&eff_offset[31:3]) && low_end[3])
                  : ((|eff_offset[31:16]) || ((&eff_offset[15:3]) && low_end[3]));
wire limit_violated = seg_expdown_r
                    ? (!start_out_of_bounds || ed_end_fault)
                    : (start_out_of_bounds | size_fault);

// P2i Lab (rmdown, both cores, 2026-12-24): REAL MODE KEEPS THE DIRECTION THAT A DESCRIPTOR LEFT. A segment register loaded with an expand-down descriptor keeps it, with its limit
// and size, on the way back to real mode, until a load in protected mode: its accesses are checked as in protected mode (Intel asks programs to load ordinary segments
// first). It was taken for an ordinary one there. Tests: ms_s30, ms_s31. +p2i_rmdown_off (simulation): as before.
logic rmdown_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_rmdown_off")) rmdown_off_sim = 1'b1;
// synthesis translate_on
wire seg_down = seg_expdown_r && !is_dtable && (pe || !rmdown_off_sim);
// Real mode: a boundary-crossing access always faults (even SS -> #SS, e.g.
// POPAD at SP=0xFFFE); only start-out-of-bounds keeps the 16-bit-stack wrap.
wire rm_limit_fault = !pe && !seg_down && (size_fault ||
                      (start_out_of_bounds && !(is_stack_fault && !addr_size)));

wire pm_limit_fault = (pe || seg_down) && limit_violated && !is_dtable;

wire seg_writable = (seg_sel == SEG_ES) ? (!desc_cache[SEG_ES].seg_type[3] && desc_cache[SEG_ES].seg_type[1]) :
                    (seg_sel == SEG_CS) ? vm :
                    (seg_sel == SEG_SS) ? 1'b1 :
                    (seg_sel == SEG_DS) ? (!desc_cache[SEG_DS].seg_type[3] && desc_cache[SEG_DS].seg_type[1]) :
                    (seg_sel == SEG_FS) ? (!desc_cache[SEG_FS].seg_type[3] && desc_cache[SEG_FS].seg_type[1]) :
                    (seg_sel == SEG_GS) ? (!desc_cache[SEG_GS].seg_type[3] && desc_cache[SEG_GS].seg_type[1]) :
                    1'b1;  // TR/IDT/GDT/IO: no write check
wire write_fault = pe && is_write && !seg_writable && !is_dtable;

// Reads need a readable descriptor: data, or code with R set. A null selector
// loads type 0 with S=0 (a system type no data register can hold otherwise),
// so this also makes any use of a null ES/DS/FS/GS #GP(0).
function automatic logic desc_readable(input seg_desc_t d);
    desc_readable = d.S && (!d.seg_type[3] || d.seg_type[1]);
endfunction
// P2i Lab (csread, both cores, 2026-12-24): a read of data through CS asks for a readable code segment, too: a far transfer accepts an execute-only one.
// Tests: ms_cs04, lvV4_c1, lvV4_w1, lvV24_a, lvV24_h. +p2i_csread_off (simulation): as before.
logic csread_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_csread_off")) csread_off_sim = 1'b1;
// synthesis translate_on
// (Without S: a far JMP in real mode leaves the rights 82h in CS, S = 0, and a program may read through CS between PE = 1 and its next far jump.)
wire seg_readable = (seg_sel == SEG_CS) ? (!desc_cache[SEG_CS].seg_type[3] || desc_cache[SEG_CS].seg_type[1] || csread_off_sim) :
                    (seg_sel == SEG_ES) ? desc_readable(desc_cache[SEG_ES]) :
                    (seg_sel == SEG_DS) ? desc_readable(desc_cache[SEG_DS]) :
                    (seg_sel == SEG_FS) ? desc_readable(desc_cache[SEG_FS]) :
                    (seg_sel == SEG_GS) ? desc_readable(desc_cache[SEG_GS]) :
                    1'b1;  // SS: checked at load; TR/IDT/GDT/IO: none
wire read_fault = pe && !vm && !is_write && !seg_readable && !is_dtable;

// P2i Lab (owntwo): the limit check on both registers of the offset
wire [31:0] off_iss, off_exe;                                                    // (address_unit, below)
wire        off_own;
logic [1:0] owntwo_break_sim = 2'd0;
logic       owntwo_old_sim = 1'b0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_owntwo_break=%d", owntwo_break_sim)) owntwo_break_sim = 2'd0;
always @(posedge clk) owntwo_old_sim <= off_own;
// synthesis translate_on
wire        lc_own  = (owntwo_break_sim == 2'd1) ? owntwo_old_sim : off_own;
wire        lc_full = addr_size || is_dtable;
wire        lc_ed   = seg_down;                                                  // (rmdown)
wire        lc_up   = is_dtable ? !pe : !seg_down;                               // the last byte counts: an ordinary segment, or real mode's table
wire        lc_ob   = !seg_down && (pe ? !is_dtable : !(is_stack_fault && !addr_size));
wire [4:0]  lc_en   = {lc_ed, lc_ob, lc_up && (access_size == 2'd3), lc_up && access_size[1], lc_up && (access_size != 2'd0)};
logic [1:0] gpflat35_sim = 2'd0;                                                 // +p2i_gpflat_break=3, =5 (z486.sv)
// synthesis translate_off
integer p2i_gpfb;
initial if ($value$plusargs("p2i_gpflat_break=%d", p2i_gpfb)) gpflat35_sim = {p2i_gpfb == 5, p2i_gpfb == 3};
// synthesis translate_on
`Z486_KEEP_NODE wire rwf_w = pe && !seg_writable && !is_dtable;                    // P2i Lab (gpflat): the segment's part of the two permissions, from registers
`Z486_KEEP_NODE wire rwf_r = pe && !vm && !seg_readable && !is_dtable;
wire        rwf_wd = ((is_write_wd && !gpflat35_sim[1]) ? rwf_w : rwf_r) || x87_wrap;   // rw_fault of the word in execution
wire [1:0]  lim_rm8, lim_rm16;                                                   // (roomlim: of the issue's register, of the word's)
// P2i Lab (xdown): +p2i_xdown_off (simulation): an expand-down segment has no fast paths, as before
logic xdown_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_xdown_off")) xdown_off_sim = 1'b1;
// synthesis translate_on
`ifdef P2I_CORE_FAST
wire xdown_on = !xdown_off_sim;
`else
wire xdown_on = 1'b0;
`endif
`Z486_KEEP_NODE wire [4:0] lc_iss = lc_en & {5{lc_own}};
`Z486_KEEP_NODE wire [4:0] lc_exe = lc_en & {5{!lc_own}};
seg_limit_check lim_iss (.off(off_iss), .full(lc_full), .lim(seg_limit_r), .en_sz(lc_iss[2:0]), .en_ob(lc_iss[3]), .en_ed(lc_iss[4]),
                         .ed_big(seg_big_r), .size(access_size), .brk(owntwo_break_sim == 2'd2), .rwf(1'b0), .fault(lim_f[1]), .part(lim_p[3:2]),
                         .xd(seg_expdown_r), .xd_on(xdown_on), .rm8(lim_rm8[1]), .rm16(lim_rm16[1]));                  // (roomlim, xdown)
seg_limit_check lim_exe (.off(off_exe), .full(lc_full), .lim(seg_limit_r), .en_sz(lc_exe[2:0]), .en_ob(lc_exe[3]), .en_ed(lc_exe[4]),
                         .ed_big(seg_big_r), .size(access_size), .brk(owntwo_break_sim == 2'd2), .rwf(rwf_wd && !gpflat35_sim[0]), .fault(lim_f[0]), .part(lim_p[1:0]),
                         .xd(seg_expdown_r), .xd_on(xdown_on), .rm8(lim_rm8[0]), .rm16(lim_rm16[0]));
assign rw_fault = write_fault || read_fault || x87_wrap;                         // (xwrap)
assign offset_top = offset[31];
// synthesis translate_off
longint p2i_owntwo_n = 0, p2i_owntwo_i = 0;
always @(posedge clk) if (reset_n && (^{off_iss, off_exe, off_own, seg_limit_r, access_size, lc_en, lc_full, seg_big_r} !== 1'bx)) begin
    if ((|lim_f) !== (rm_limit_fault || pm_limit_fault))
        $fatal(1, "P2I OWNTWO MISMATCH: limit fault %b (registers %08x %08x, the issue's %b), before %b (offset %08x limit %08x size %0d 32-bit %b)",
               lim_f, off_iss, off_exe, off_own, rm_limit_fault || pm_limit_fault, eff_offset, seg_limit_r, access_size, lc_full);
    if (|lim_f) begin p2i_owntwo_n <= p2i_owntwo_n + 1; if (off_own) p2i_owntwo_i <= p2i_owntwo_i + 1; end
end
final $display("[segmentation_unit] owntwo coverage: clocks past a limit %0d, of the issue's register %0d", p2i_owntwo_n, p2i_owntwo_i);
// synthesis translate_on
assign seg_fault = check_en && is_mem_op && (seg_sel != SEG_IO) && ((|lim_f) || rw_fault);
// P2i Lab: the limit part of seg_fault for the presented memory word, whether or not the check
// is enabled in this cycle: data_access's check of a direct load, whose token holds it off.
assign limit_fault_any = is_mem_op && (seg_sel != SEG_IO) && (|lim_f);          // (owntwo)
// P2i Lab (m64x, the Fast core, 2026-12-11): the presented offset has room for 8 bytes in an
// expand-up segment (offset + 7 <= limit) with no 16-bit wrap of offset + 7 in 16-bit addressing.
// data_access.sv takes an x87 m64 load's two double words in its first read only then: the second
// read (at offset + 4, from the overlay's IND += 4) could not have raised a limit fault either.
// The subtractor's sum (base_diff) is used here; the path ends in a register (ucrd_x_r).
// +p2i_room8_break (simulation, a broken version for the check p2i_m64x_lim): room8 always.
wire rl_own = off_own ^ (sgsp_break_sim == 3'd1);                                // (roomlim)
reg room8_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_room8_break")) room8_break_sim = 1'b1;
// synthesis translate_on
assign room8 = room8_break_sim || (rl_own ? lim_rm8[1] : lim_rm8[0]);             // (roomlim; xdown: the unit asks for the direction)
// P2i Lab (fmv, the Fast core, 2026-12-16): the same for 16 bytes (offset + 16 <= limit, expand-up, no 16-bit wrap
// up to offset + 15): REP MOVS's short loop (z486.sv), which then needs no limit check of its next double words.
// It ends in registers too (fmv_src_ok_r, fmv_dst_ok_r, fmv_go_r).
assign room16 = rl_own ? lim_rm16[1] : lim_rm16[0];                                // (roomlim; xdown)
assign lim_al = (&seg_limit_r[1:0]) || (seg_expdown_r && xdown_on);                                               // P2i Lab (fst; xdown: its room ends at 4 GB)
// synthesis translate_off
wire p2i_xd_room = xdown_on && seg_big_r && (addr_size || is_dtable) && (eff_offset > seg_limit_r) && (eff_offset < 32'hFFF0_0000);               // (xdown)
longint p2i_xdr_n = 0;
always @(posedge clk) if (reset_n && check_en && is_mem_op && seg_expdown_r && room16) p2i_xdr_n <= p2i_xdr_n + 1;
final $display("[segmentation_unit] xdown coverage: accesses with room in an expand-down segment %0d", p2i_xdr_n);
always @(posedge clk)
    if ((^{seg_limit_r, eff_offset, seg_expdown_r, addr_size, is_dtable} !== 1'bx) &&
        (room16 !== (seg_expdown_r ? p2i_xd_room : ({1'b0, seg_limit_r} >= ({1'b0, eff_offset} + 33'd16)) &&
                     (addr_size || is_dtable || (eff_offset[15:0] < 16'hFFF0)))))
        $fatal(1, "P2I ROOM16 MISMATCH: room16 %b (limit %08x offset %08x)", room16, seg_limit_r, eff_offset);
// synthesis translate_on
// synthesis translate_off
wire p2i_room8_ref = room8_break_sim ||
                     (seg_expdown_r ? p2i_xd_room : ({1'b0, seg_limit_r} >= ({1'b0, eff_offset} + 33'd7)) &&
                      (addr_size || is_dtable || (eff_offset[15:0] <= 16'hFFF7)));
always @(posedge clk)
    if ((^{seg_limit_r, eff_offset, seg_expdown_r, addr_size, is_dtable} !== 1'bx) &&
        (room8 !== p2i_room8_ref))
        $fatal(1, "P2I ROOM8 MISMATCH: room8 %b ref %b (limit %08x offset %08x)",
               room8, p2i_room8_ref, seg_limit_r, eff_offset);
// synthesis translate_on

function automatic [31:0] seg_base_for(input [3:0] sel, input dsw);
    case (sel)
        SEG_ES: seg_base_for = ES_base;
        SEG_CS: seg_base_for = CS_base;
        SEG_SS: seg_base_for = dsw ? CS_base : SS_base;
        SEG_DS: seg_base_for = DS_base;
        SEG_FS: seg_base_for = FS_base;
        SEG_GS: seg_base_for = GS_base;
        SEG_TR: seg_base_for = desc_cache[6].base;
        // Descriptor-table pseudo-segments: the table base is the relocation
        // base (offset = selector index*8 / IDT offset lives in IND).  GDT vs LDT
        // is chosen by the selector's TI bit (slctr[2]); all DESSDT accesses
        // route the selector through SLCTR.
        SEG_GDT: seg_base_for = slctr[2] ? desc_cache[7].base : gdt_base;
        SEG_IDT: seg_base_for = idt_base;
        default: seg_base_for = 32'h0;
    endcase
endfunction

function automatic [20:0] raw_limit_for(input [3:0] sel, input dsw);
    case (sel)
        SEG_ES:  raw_limit_for = {desc_cache[SEG_ES].G, desc_cache[SEG_ES].limit};
        SEG_CS:  raw_limit_for = {desc_cache[SEG_CS].G, desc_cache[SEG_CS].limit};
        SEG_SS:  raw_limit_for = dsw
                               ? {desc_cache[SEG_CS].G, desc_cache[SEG_CS].limit}
                               : {desc_cache[SEG_SS].G, desc_cache[SEG_SS].limit};
        SEG_DS:  raw_limit_for = {desc_cache[SEG_DS].G, desc_cache[SEG_DS].limit};
        SEG_FS:  raw_limit_for = {desc_cache[SEG_FS].G, desc_cache[SEG_FS].limit};
        SEG_GS:  raw_limit_for = {desc_cache[SEG_GS].G, desc_cache[SEG_GS].limit};
        SEG_TR:  raw_limit_for = {desc_cache[6].G, desc_cache[6].limit};
        SEG_LDT: raw_limit_for = {desc_cache[7].G, desc_cache[7].limit};
        default: raw_limit_for = 21'h1F_FFFF;
    endcase
endfunction

function automatic [31:0] expand_raw_limit(input [20:0] raw_limit);
    expand_raw_limit = raw_limit[20]
                     ? {raw_limit[19:0], 12'hFFF}
                     : {12'h000, raw_limit[19:0]};
endfunction

// {expand-down, B} of a data segment; during DESCSW the new stack
// descriptor sits in the CS slot, as in raw_limit_for.
function automatic [1:0] seg_expdown_for(input [3:0] sel, input dsw);
    seg_desc_t d;
    begin
        case (sel)
            SEG_ES, SEG_DS, SEG_FS, SEG_GS: d = desc_cache[sel[2:0]];
            SEG_SS: d = dsw ? desc_cache[SEG_CS] : desc_cache[SEG_SS];
            default: d = '0;
        endcase
        seg_expdown_for = {!d.seg_type[3] && d.seg_type[2], d.D_B};
    end
endfunction

function automatic [31:0] seg_limit_for(input [3:0] sel, input dsw);
    case (sel)
        SEG_ES, SEG_CS, SEG_SS, SEG_DS, SEG_FS, SEG_GS, SEG_TR:
            seg_limit_for = expand_raw_limit(raw_limit_for(sel, dsw));
        SEG_IDT: seg_limit_for = (pe || rmidt_off_sim) ? 32'hFFFFFFFF : {12'h000, idt_limit};       // (rmidt)
        default: seg_limit_for = 32'hFFFFFFFF;
    endcase
endfunction

function automatic [3:0] effective_target(input [3:0] target);
    effective_target = (target == SEG_NONE) ? desc_write_seg : target;
endfunction

// LAR/LLIM/LBAS: z486 routes these to IND in same cycle. P2i Lab (rbiss): never in the cycle in
// which an instruction issues: no word that ends an instruction carries one, nor the word that runs
// after it (its delay slot, or the target of the jump just before it). So the readback follows the
// microcode word's target only, and shares segsel's read above.
wire [31:0] lar_exec  = {16'h0, xa_val, 8'h0};
wire [31:0] llim_exec = rl_val;                         // (segkind)
wire [31:0] lbas_exec = lbas_dr_sel ? lbas_dr_value : seg_base_exec_x;

// synthesis translate_off
// P2i Lab: simulation references of segsel: the former lookups, one per reader, on the same state.
function automatic [31:0] llim_for(input [3:0] target);
    case (target)
        SEG_ES, SEG_CS, SEG_SS, SEG_DS, SEG_FS, SEG_GS, SEG_TR, SEG_LDT:
            llim_for = expand_raw_limit(raw_limit_for(target, 1'b0));
        SEG_IDT: llim_for = {12'h0, idt_limit};
        SEG_GDT: llim_for = {12'h0, gdt_limit};
        default: llim_for = 32'h0;
    endcase
endfunction
seg_desc_t   p2i_rb_desc;
logic [31:0] p2i_rb_lim, p2i_xb_ref;
always_comb begin
    p2i_rb_desc = desc_for(exec_seg_target);
    p2i_rb_lim  = llim_for(exec_seg_target);
    p2i_xb_ref  = seg_base_r;
    if (exec_stssaf && seg_sel == SEG_SS)
        p2i_xb_ref = SS_base;
    case (exec_seg_cmd)
        SEG_CMD_UPDATE_SEG: begin
            if (clear_descsw)
                p2i_xb_ref = seg_base_for(exec_seg_target, 1'b0);
            else if (exec_seg_target == SEG_IO)
                p2i_xb_ref = 32'h0;
            else
                p2i_xb_ref = seg_base_for(exec_seg_target, descsw_mode);
        end
        SEG_CMD_DESCSW: p2i_xb_ref = CS_base;
        default: ;
    endcase
end
longint p2i_rb_n = 0, p2i_xs_n = 0;
always @(posedge clk) if (reset_n && au_exec) begin
    if (rb_lar || rb_llim || rb_lbas) begin
        p2i_rb_n <= p2i_rb_n + 1;
        if (au_instr_issue)
            $fatal(1, "P2I RBISS MISMATCH: a LAR / LLIM / LBAS word (op %0d, target %0d) in an issue cycle",
                   au_ind_ctrl[3:0], exec_seg_target);
        if (xs_upd || xs_dsw || (exec_stssaf && (seg_sel == SEG_SS)))
            $fatal(1, "P2I SEGSEL MISMATCH: a readback word (op %0d) with a segment command %0d, stssaf %b",
                   au_ind_ctrl[3:0], exec_seg_cmd, exec_stssaf);
        if (rb_lar && (xa_val !== {p2i_rb_desc.P, p2i_rb_desc.DPL, p2i_rb_desc.S, p2i_rb_desc.seg_type}))
            $fatal(1, "P2I SEGSEL MISMATCH: LAR of target %0d: %02x", exec_seg_target, xa_val);
        if (rb_llim && (llim_exec !== p2i_rb_lim))
            $fatal(1, "P2I SEGSEL MISMATCH: LLIM of target %0d: %08x ref %08x", exec_seg_target, llim_exec, p2i_rb_lim);
        if (rb_lbas && (seg_base_exec_x !== p2i_rb_desc.base))
            $fatal(1, "P2I SEGSEL MISMATCH: LBAS of target %0d: %08x ref %08x", exec_seg_target,
                   seg_base_exec_x, p2i_rb_desc.base);
    end else begin
        if (xs_upd || xs_dsw || exec_stssaf)
            p2i_xs_n <= p2i_xs_n + 1;
        if (seg_base_exec_x !== p2i_xb_ref)
            $fatal(1, "P2I SEGSEL MISMATCH: base %08x ref %08x (cmd %0d target %0d)", seg_base_exec_x,
                   p2i_xb_ref, exec_seg_cmd, exec_seg_target);
    end
end
final $display("[segmentation_unit] segsel coverage: %0d readbacks, %0d words that select a segment",
               p2i_rb_n, p2i_xs_n);
// synthesis translate_on

`ifdef VERILATOR
seg_desc_t seg_init_es, seg_init_cs, seg_init_ss, seg_init_ds;
seg_desc_t seg_init_fs, seg_init_gs, seg_init_idt, seg_init_tr;
seg_desc_t seg_init_ldt, seg_init_gdt;
initial begin
    seg_init_es  = seg_desc_real_mode(16'h0000);
    seg_init_cs  = seg_desc_reset_cs(RESET_CS_BASE);
    seg_init_ss  = seg_desc_real_mode(16'h0000);
    seg_init_ds  = seg_desc_real_mode(16'h0000);
    seg_init_fs  = seg_desc_real_mode(16'h0000);
    seg_init_gs  = seg_desc_real_mode(16'h0000);
    seg_init_idt = seg_desc_idt_real_mode();
    seg_init_tr  = seg_desc_real_mode(16'h0000);
    seg_init_ldt = seg_desc_real_mode(16'h0000);
    seg_init_gdt = seg_desc_idt_real_mode();
end
`endif

//=============================================================================
// Segment descriptor cache
//=============================================================================
// P2i Lab (segwb, 2026-12-16): one write bus for the eight descriptor registers: one index, one
// value per field, one write enable per group of fields, instead of a choice between every source
// in front of every bit of every register. The commands (the microcode word's own; no word with one of them
// runs in the clock of an issue: ssroom, wbgo below):
//   SBRM  real-mode load: base = selector x 16 (a load of CS also clears D). Limit and granularity
//         are NOT reset, thus preserving "unreal mode". Its target is ES..GS.
//   SAR   access rights; SLIM limit; SDEH the descriptor's bytes 5-7; DESC the whole descriptor:
//         the word's target, or the last one (desc_write_seg) when it names none
//   SDES  the descriptor's bytes 2-5; SDEL its bytes 0-1, or for a null selector the null
//         descriptor (base and limit all ones, present, type 0): desc_write_seg
// SDES and SDEL carry alu_src_data, every other command dest_value. The same values as the former
// case per register (simulation reference SEG REF below).
// +p2i_segwb_break (simulation only, broken versions for the check): 1 SBRM leaves CS.D,
// 2 the null descriptor is not present, 3 SDEH leaves the limit's high bits.
logic [1:0] segwb_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_segwb_break=%d", segwb_break_sim)) segwb_break_sim = 2'd0;
// synthesis translate_on
// P2i Lab (sdehar, 2026-12-22): SDEH carries the descriptor's high dword and writes its access rights too (byte 5; it wrote the base's
// and the limit's high bits, G and D only). Everywhere but in one place SDES follows with the same byte. That place is a return to an
// outer level (6A9, "IRF <- ZERO"): it empties the data segment registers that the new level may not use, and SDEH with 0 is all that
// it does to the descriptor. The selector became 0 while the descriptor stayed present, readable and writable: an access through that
// register went on with the old segment where a 486 raises #GP(0). +p2i_sdehar_break (simulation only, a broken version): as before.
logic       sdehar_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_sdehar_break")) sdehar_break_sim = 1'b1;
// synthesis translate_on
// P2i Lab (seg1): +p2i_ldfend_break=2 (z486.sv): DESC leaves the limit's low bits to the word behind, void then (ldf_eslot_r).
logic       ldfend2_break_sim = 1'b0;
// synthesis translate_off
logic [1:0] ldfend_break_v;
initial if ($value$plusargs("p2i_ldfend_break=%d", ldfend_break_v)) ldfend2_break_sim = (ldfend_break_v == 2'd2);
// synthesis translate_on
// P2i Lab (wbgo, timing only, 2026-12-23): it was au_exec && !au_instr_issue. The issue, one of the last signals of the clock, went to the
// enables of all these registers at the other side of the chip, and says nothing: no word that writes a descriptor or a table's base
// or limit runs in the clock of an issue (ssroom, below). Check "P2I SSROOM", now for every such word. +p2i_wbgo_break (z486.sv, simulation
// only, a broken version for it): the word in the delay slot behind a segment load writes too.
wire         wb_go   = au_exec;
wire         wc_sbrm, wc_sar, wc_slim, wc_sdeh, wc_sdes, wc_sdel, wc_desc;        // P2i Lab (segcmd): not from the command's number
assign       {wc_desc, wc_sbrm, wc_sar, wc_slim, wc_sdeh, wc_sdes, wc_sdel} = exec_seg_go;
wire         wb_null = (slctr[15:2] == 14'b0);
wire         wc_null = wc_sdel && wb_null;
// P2i Lab (segwt, timing only, 2026-12-24): THE DESCRIPTOR REGISTER THAT A WORD WRITES. It was a number behind six gates: the target out of four places,
// the register of the load in progress for a word that names none, the number of either, its decode, the segments written at once; then the enables
// at the other side of the chip. Each of the eight registers has its own select now, two gates behind registers: the word's own bit for it,
// predecoded (wdst_predecode, ucode_rom.sv), the instruction's segment field, the segment that COUNTR names, or the load in progress (SDES, SDEL,
// a target that says none, the tail of a load). Check "P2I SEGWT": the former selects, for every word that writes a descriptor.
// +p2i_segwt_break=N (simulation only, broken versions for it): 1, a load's tail goes to the segment that its word names; 2, a word whose
// COUNTR names no segment writes nothing; 3, the load in progress is the one of the instruction's segment field.
logic [1:0]  segwt_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_segwt_break=%d", segwt_break_sim)) segwt_break_sim = 2'd0;
// synthesis translate_on
// P2i Lab (v86a, 2026-12-23): SAR and SLIM may write the six segment registers at once (IRETD to virtual mode), SAR the four data ones (the
// entry from there to level 0). +p2i_v86a_break=N (simulation only, broken versions for the checks): 1 GS is left out, 2 CS.
wire         wb_all  = (exec_seg_target == SEG_ALL);
wire         wb_dsg  = (exec_seg_target == SEG_DSEGS);
logic [1:0]  v86a_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_v86a_break=%d", v86a_break_sim)) v86a_break_sim = 2'd0;
// synthesis translate_on
wire         sw_tail = wc_desc && (segwt_break_sim != 2'd1);
wire         sw_cur  = sw_tail || exec_seg_sel[10] || (exec_seg_sel[9] && !exec_irf_own && (segwt_break_sim != 2'd2));
wire [3:0]   sw_ld   = (segwt_break_sim == 2'd3) ? {1'b0, exec_seg_sr} : desc_write_seg;
logic [7:0]  sw_own, sw_cnt, sw_dws;
always_comb begin
    for (int k = 0; k < 8; k++) begin
        sw_own[k] = !sw_tail && (exec_seg_sel[k] || ((k < 6) && exec_seg_sel[8] && (exec_seg_sr == 3'(k))));
        sw_cnt[k] = !sw_tail && (k < 6) && exec_seg_sel[9] && (exec_seg_cnt == 4'(k));
        sw_dws[k] = (sw_ld == ((k < 6) ? 4'(k) : (k == 6) ? SEG_TR : SEG_LDT));
    end
    sw_dws[0] = (sw_ld == SEG_ES) || ((|exec_seg_wcs) && !desc_target_valid(sw_ld));                  // (SDES, SDEL: as the number's decode gave)
    if ((v86a_break_sim == 2'd1) && (wb_all || wb_dsg)) sw_own[5] = 1'b0;
    if ((v86a_break_sim == 2'd2) && wb_all)             sw_own[1] = 1'b0;
end
`Z486_KEEP_NODE wire [7:0] wb_sel = sw_own | sw_cnt | ({8{sw_cur}} & sw_dws);
// synthesis translate_off
// the former number and its decode
wire [3:0]   wb_tgt  = effective_target(exec_seg_target);
wire         wc_sdx  = |exec_seg_wcs;
wire [2:0]   wb_idx  = wc_sdx ? desc_index(desc_write_seg)
                     : wc_sbrm ? exec_seg_target[2:0] : desc_index(wb_tgt);
wire         wb_val  = wc_sdx ? 1'b1
                     : wc_sbrm ? (exec_seg_target[2:0] < 3'd6) : desc_target_valid(wb_tgt);
wire [7:0]   p2i_wb_sel = (wb_val ? (8'h01 << wb_idx) : 8'h00) |
                       {2'b00, (wb_all || wb_dsg) && (v86a_break_sim != 2'd1), {2{wb_all || wb_dsg}}, wb_all, wb_all && (v86a_break_sim != 2'd2),
                        wb_all || wb_dsg};
longint p2i_sgw_n [0:4];
initial for (int k = 0; k < 5; k++) p2i_sgw_n[k] = 0;
always @(posedge clk) if (reset_n && wb_go && (exec_seg_go != 7'd0)) begin
    if (wb_sel !== p2i_wb_sel)
        $fatal(1, "P2I SEGWT MISMATCH: a word (%b) writes the descriptor registers %b, before %b (target %0d, load in progress %0d)", exec_seg_go, wb_sel,
               p2i_wb_sel, exec_seg_target, desc_write_seg);
    if (sw_tail)              p2i_sgw_n[0] <= p2i_sgw_n[0] + 1;
    else if (exec_seg_sel[8]) p2i_sgw_n[1] <= p2i_sgw_n[1] + 1;
    else if (exec_seg_sel[9]) p2i_sgw_n[2] <= p2i_sgw_n[2] + 1;
    else if (sw_cur)          p2i_sgw_n[3] <= p2i_sgw_n[3] + 1;
    else                      p2i_sgw_n[4] <= p2i_sgw_n[4] + 1;
end
final $display("[segmentation_unit] segwt coverage: descriptor writes by a load's tail %0d, the segment field %0d, COUNTR %0d, for the load in progress %0d, by the word itself %0d",
               p2i_sgw_n[0], p2i_sgw_n[1], p2i_sgw_n[2], p2i_sgw_n[3], p2i_sgw_n[4]);
// synthesis translate_on
wire         wg_bh   = wc_sbrm || wc_sdeh || wc_desc || wc_null;
wire         wg_bl   = wc_sbrm || wc_sdes || wc_desc || wc_null;
wire         wg_lh   = wc_slim || (wc_sdeh && (segwb_break_sim != 2'd3)) || wc_desc || wc_null;
wire         wg_ll   = wc_slim || wc_sdel || (wc_desc && !ldfend2_break_sim);
wire         wg_ar   = wc_sar  || wc_sdes || wc_desc || wc_null || (wc_sdeh && !sdehar_break_sim);                          // (sdehar)
wire         wg_gd   = wc_sar  || wc_sdeh || wc_desc || wc_null;
// P2i Lab (segsrc, timing only, 2026-12-24): WHERE A DESCRIPTOR'S FIELDS COME FROM. SAR, SLIM and SDEH write the word's first operand, SDES and SDEL
// its second one. The ways of all their sources, the general registers with a load's data and the selectors among them, ended at the limits, the
// rights and the upper halves of the bases; but such words read only TMPB, TMPC, SIGMA, TMPG, TMPE, COUNTR, MDTMP, OPR_R and constants, and
// TMPB, TMPC and TMPD (checked over the whole microcode, ucode_rom.sv, wsrc_known). The data unit gives these by themselves (seg_sval, seg_tval); SBRM
// alone, a selector's move, keeps the whole operand. And which of the data goes in is the word's own kind, a register: whether it writes is the enables'.
// Checks "P2I SEGSRC" and "P2I SEGWB". +p2i_segsrc_break=N (simulation only, broken versions for it): 1, SDEH's G and D/B from SAR's place; 2, SDEL's limit
// from the first operand; 3 (data_unit.sv), SIGMA is left out.
logic [1:0]  segsrc_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_segsrc_break=%d", segsrc_break_sim)) segsrc_break_sim = 2'd0;
// synthesis translate_on
wire         wk_sbrm, wk_sar, wk_slim, wk_sdeh, wk_sdes, wk_sdel;
assign       {wk_sbrm, wk_sar, wk_slim, wk_sdeh, wk_sdes, wk_sdel} = {exec_seg_wck, exec_seg_wcs};
wire [7:0]   wb_bh   = wc_desc ? desc_hi[31:24] : wk_sdeh ? exec_seg_sval[31:24] : {8{!wk_sbrm}};
// P2i Lab (tim25, timing only, 2026-12-31): SBRM's selector, the word's whole operand and the last signal of this clock, passes the last gate alone. Check "P2I SEGSRC", as before.
`Z486_KEEP_NODE wire        wb_ksb  = wk_sbrm && !wc_desc;
`Z486_KEEP_NODE wire [23:0] wb_blo  = wb_ksb ? 24'd0 : wc_desc ? {desc_hi[7:0], desc_lo[31:16]} : wk_sdes ? exec_seg_tval[23:0] : 24'hFF_FFFF;
wire [23:0]  wb_bl   = wb_blo | ({24{wb_ksb}} & {4'h0, exec_seg_dval[15:0], 4'h0});
wire [3:0]   wb_lh   = wc_desc ? desc_hi[19:16] : wk_sdel ? 4'hF : exec_seg_sval[19:16];
wire [15:0]  wb_ll   = wc_desc ? desc_lo[15:0]
                     : (wk_sdel && (segsrc_break_sim != 2'd2)) ? (exec_seg_tval[15:0] | {16{wb_null}}) : exec_seg_sval[15:0];
wire [7:0]   wb_ar   = wc_desc ? desc_hi[15:8] : (wk_sar || wk_sdeh) ? exec_seg_sval[15:8]       // {P, DPL, S, type}
                     : wk_sdes ? exec_seg_tval[31:24] : {segwb_break_sim != 2'd2, 7'h00};
wire [1:0]   wb_gd   = wc_desc ? desc_hi[23:22] : (wk_sdeh && (segsrc_break_sim != 2'd1)) ? exec_seg_sval[23:22]        // {G, D/B}
                     : (wk_sar || (wk_sdeh && (segsrc_break_sim == 2'd1))) ? exec_seg_sval[7:6] : 2'b00;
// synthesis translate_off
wire [7:0]   p2i_wb_bh = wc_sdeh ? exec_seg_dval[31:24] : wc_desc ? desc_hi[31:24] : {8{!wc_sbrm}};
wire [23:0]  p2i_wb_bl = wc_sbrm ? {4'h0, exec_seg_dval[15:0], 4'h0}
                     : wc_sdes ? exec_seg_aval[23:0]
                     : wc_desc ? {desc_hi[7:0], desc_lo[31:16]} : 24'hFF_FFFF;
wire [3:0]   p2i_wb_lh = wc_desc ? desc_hi[19:16] : wc_sdel ? 4'hF : exec_seg_dval[19:16];
wire [15:0]  p2i_wb_ll = wc_desc ? desc_lo[15:0]
                     : wc_sdel ? (exec_seg_aval[15:0] | {16{wb_null}}) : exec_seg_dval[15:0];
wire [7:0]   p2i_wb_ar = (wc_sar || wc_sdeh) ? exec_seg_dval[15:8]
                     : wc_sdes ? exec_seg_aval[31:24]
                     : wc_desc ? desc_hi[15:8] : {segwb_break_sim != 2'd2, 7'h00};
wire [1:0]   p2i_wb_gd = wc_sar  ? exec_seg_dval[7:6]
                     : wc_sdeh ? exec_seg_dval[23:22]
                     : wc_desc ? desc_hi[23:22] : 2'b00;
longint p2i_sgs_n [0:5];
initial for (int k = 0; k < 6; k++) p2i_sgs_n[k] = 0;
always @(posedge clk) if (reset_n && wb_go) begin
    if ((exec_seg_go != 7'd0) &&
        ((wg_bh && (wb_bh !== p2i_wb_bh)) || (wg_bl && (wb_bl !== p2i_wb_bl)) || (wg_lh && (wb_lh !== p2i_wb_lh)) || (wg_ll && (wb_ll !== p2i_wb_ll)) ||
         (wg_ar && (wb_ar !== p2i_wb_ar)) || (wg_gd && (wb_gd !== p2i_wb_gd))))
        $fatal(1, "P2I SEGSRC MISMATCH: a word (%b) writes base %02x %06x limit %01x %04x rights %02x %b, before %02x %06x %01x %04x %02x %b", exec_seg_go,
               wb_bh, wb_bl, wb_lh, wb_ll, wb_ar, wb_gd, p2i_wb_bh, p2i_wb_bl, p2i_wb_lh, p2i_wb_ll, p2i_wb_ar, p2i_wb_gd);
    if (((exec_seg_cmd == SEG_CMD_SBAS) || (exec_seg_cmd == SEG_CMD_SLIM_TABLE)) && (exec_seg_sval !== exec_seg_dval))
        $fatal(1, "P2I SEGSRC MISMATCH: a table's base or limit %08x, before %08x", exec_seg_sval, exec_seg_dval);
    for (int k = 0; k < 6; k++) if (exec_seg_go[k]) p2i_sgs_n[k] <= p2i_sgs_n[k] + 1;
end
final $display("[segmentation_unit] segsrc coverage: SBRM %0d, SAR %0d, SLIM %0d, SDEH %0d, SDES %0d, SDEL %0d", p2i_sgs_n[5], p2i_sgs_n[4], p2i_sgs_n[3],
               p2i_sgs_n[2], p2i_sgs_n[1], p2i_sgs_n[0]);
// synthesis translate_on
// synthesis translate_off
// The premise of the two sources (SAR / SLIM / SDEH / SDES / SDEL: also checked at SSRT below).
always @(posedge clk)
    if (reset_n && wb_go && !$isunknown(exec_seg_data) &&
        (exec_seg_cmd inside {SEG_CMD_SBRM, SEG_CMD_SBAS, SEG_CMD_SLIM_TABLE, SEG_CMD_SAR,
                              SEG_CMD_SLIM, SEG_CMD_SDEH, SEG_CMD_SDES, SEG_CMD_SDEL}) &&
        (exec_seg_data !== ((wc_sdes || wc_sdel) ? exec_seg_aval : exec_seg_dval)))
        $fatal(1, "P2I SEGWB MISMATCH: payload %08x of command %0d is not its source", exec_seg_data, exec_seg_cmd);
// synthesis translate_on
always_ff @(posedge clk) begin
    if (!reset_n) begin
`ifdef VERILATOR
        desc_cache[0] <= seg_init_es;
        desc_cache[1] <= seg_init_cs;
        desc_cache[2] <= seg_init_ss;
        desc_cache[3] <= seg_init_ds;
        desc_cache[4] <= seg_init_fs;
        desc_cache[5] <= seg_init_gs;
        desc_cache[6] <= seg_init_tr;
        desc_cache[7] <= seg_init_ldt;
        idt_base <= seg_init_idt.base;
        idt_limit <= seg_init_idt.limit;
        gdt_base <= seg_init_gdt.base;
        gdt_limit <= seg_init_gdt.limit;
`else
        desc_cache[0] <= seg_desc_real_mode(16'h0000);
        desc_cache[1] <= seg_desc_reset_cs(RESET_CS_BASE);
        desc_cache[2] <= seg_desc_real_mode(16'h0000);
        desc_cache[3] <= seg_desc_real_mode(16'h0000);
        desc_cache[4] <= seg_desc_real_mode(16'h0000);
        desc_cache[5] <= seg_desc_real_mode(16'h0000);
        desc_cache[6] <= seg_desc_real_mode(16'h0000);
        desc_cache[7] <= seg_desc_real_mode(16'h0000);
        idt_base <= 32'h0;
        idt_limit <= 20'h003FF;
        gdt_base <= 32'h0;
        gdt_limit <= 20'h003FF;
`endif
    end else begin
        for (int k = 0; k < 8; k++) begin
            if (wb_go && wb_sel[k] && wg_bh) desc_cache[k].base[31:24]  <= wb_bh;
            if (wb_go && wb_sel[k] && wg_bl) desc_cache[k].base[23:0]   <= wb_bl;
            if (wb_go && wb_sel[k] && wg_lh) desc_cache[k].limit[19:16] <= wb_lh;
            if (wb_go && wb_sel[k] && wg_ll) desc_cache[k].limit[15:0]  <= wb_ll;
            if (wb_go && wb_sel[k] && wg_ar) begin
                desc_cache[k].P        <= wb_ar[7];
                desc_cache[k].DPL      <= wb_ar[6:5];
                desc_cache[k].S        <= wb_ar[4];
                desc_cache[k].seg_type <= wb_ar[3:0];
                desc_cache[k].A        <= wb_ar[0];
            end
            if (wb_go && wb_sel[k] && wg_gd) begin
                desc_cache[k].G   <= wb_gd[1];
                desc_cache[k].D_B <= wb_gd[0];
            end
        end
        // A real-mode load of CS also selects the 16-bit default size.
        if (wb_go && wc_sbrm && wb_sel[1] && (segwb_break_sim != 2'd1))
            desc_cache[1].D_B <= 1'b0;
        // LTR's SDEL marks the TSS busy.
        if (wb_go && wc_sdel && !wb_null && (desc_write_seg == SEG_TR))
            desc_cache[6].seg_type[1] <= 1'b1;
        // P2i Lab (idtsb, space only, 2026-12-23): a real mode load whose target is number 6, the interrupt table's, moved it to selector x 16. No word asks
        // for it: SBRM names one of the six segment registers, or the instruction's segment field, and a MOV to number 1, 6 or 7 raises
        // #UD at its decode. Checks "P2I IDTSB" and "P2I SEG REF" (simulation).
        // synthesis translate_off
        if (wb_go && wc_sbrm && (exec_seg_target[2:0] == 3'd6))
            $fatal(1, "P2I IDTSB MISMATCH: a real mode load of the interrupt table (selector %04x)", exec_seg_dval[15:0]);
        if (wb_go && wc_sbrm && (exec_seg_target[2:0] == 3'd0) && (sgsp_break_sim == 3'd4))
            idt_base <= {12'h0, exec_seg_dval[15:0], 4'h0};
        // synthesis translate_on
        if (wb_go && (exec_seg_cmd == SEG_CMD_SBAS)) begin
            if (dt_target_idt)
                idt_base <= exec_seg_sval;                                    // (segsrc)
            else
                gdt_base <= exec_seg_sval;
        end
        if (wb_go && (exec_seg_cmd == SEG_CMD_SLIM_TABLE)) begin
            if (dt_target_idt)
                idt_limit <= {4'h0, exec_seg_sval[15:0]};                     // (segsrc)
            else
                gdt_limit <= {4'h0, exec_seg_sval[15:0]};
        end

        if (seg_cmd_valid) begin
            // (retcpl, z486.sv: PTGEN 2Eh writes CPL alone; SS's DPL comes with its descriptor)
            if (transition.conform_dpl)
                desc_cache[1].DPL <= transition.conform_dpl_value;
        end
    end
end

//=============================================================================
// P2i Lab: the 16-bit stack room threshold of the SS entry
//=============================================================================
// z486.sv's direct POP / RET on a 16-bit stack needs ESP[15:0] >= 16 and ESP[15:0] + 16 <= L,
// L = the SS entry's effective limit capped at FFFFh ({limit, FFFh} when page-granular). For
// 16-bit values that is |ESP[15:4] && L >= 16 && ESP[15:0] <= L - 16, so z486.sv compares ESP
// with a register, {ss_room_tv, ss_room_t} = ss_room_thr(G, limit) = {L >= 16, L - 16} of the
// SS entry, with no adder after ESP. The register is loaded on every edge with ss_room_thr of
// the value desc_cache[2] takes on that edge. The writers of desc_cache[2].G / .limit (the block
// above) are the reset and, under au_exec, the microcode word's SAR / SLIM /
// SDEH / DESC aimed at SS (effective_target; SAR and SLIM also at the six segments at once, SEG_ALL,
// v86a) and SDEL with desc_write_seg = SS. ss_room_thr is
// applied to each writer's value and the late select comes last; with no write, to the entry
// itself (the register's own value in hardware; it also takes up a testbench write to
// desc_cache[2] one edge later).
// P2i Lab (roomx, the Fast core, 2026-12-29): 7 BYTES ARE ENOUGH AT THE UPPER END. The 16 were a round number: a direct POP or RET reads four
// bytes at most, at the registered pointer or at most four bytes above it (one pop on its way), so its last byte is at the pointer + 7 at
// most. A program whose stack begins at the top of its segment (a .COM file's, 3DBench's) had its outermost POPs and RETs by the microcode. The
// condition is |ESP[15:4] && L >= 16 && ESP[15:0] <= L - 7 now; the lower end stays. The other cores keep 16. +p2i_roomx_off (simulation):
// 16 here too; +p2i_roomx_break (simulation only, a broken version): 3 bytes, a pop behind another may end beyond the limit. Check "P2I SSROOM".
logic roomx_off_sim = 1'b0, roomx_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_roomx_off")) roomx_off_sim = 1'b1;
initial if ($test$plusargs("p2i_roomx_break")) roomx_break_sim = 1'b1;
// synthesis translate_on
`ifdef P2I_CORE_FAST
wire [4:0] ss_room_k = roomx_off_sim ? 5'd16 : roomx_break_sim ? 5'd3 : 5'd7;
`else
wire [4:0] ss_room_k = 5'd16;
`endif
function automatic [16:0] ss_room_thr(input g, input [19:0] lim, input [4:0] k);
    if (g)
        ss_room_thr = {1'b1, ((|lim[19:4]) ? 4'hF : lim[3:0]), 12'hFFF - {7'd0, k}};
    else if (|lim[19:16])
        ss_room_thr = {1'b1, 16'hFFFF - {11'd0, k}};
    else
        ss_room_thr = {(|lim[15:4]), lim[15:0] - {11'd0, k}};
endfunction

seg_desc_t   ss_room_rst;               // the SS entry's reset value (as in the block above)
`ifdef VERILATOR
assign ss_room_rst = seg_init_ss;
`else
assign ss_room_rst = seg_desc_real_mode(16'h0000);
`endif
seg_desc_t   ss_room_desc;              // the value a DESC writes
assign ss_room_desc = decode_descriptor(desc_lo, desc_hi);
// P2i Lab (roomthr, space only, 2026-12-23): the threshold straight from the SS entry's registers: the register that held it took, on every edge, the
// threshold of what the entry takes on that edge, from three places with a subtraction in each. Behind a SAR, SLIM or SDEH of SS it said "no
// room" for a clock (ssrlate, below): one bit says so now. All that reads it is a register of z486.sv (ss16_room_q, roomq). Check "P2I
// ROOMTHR" (simulation: the former register).
wire  [16:0] ss_room_now = ss_room_thr(desc_cache[2].G, desc_cache[2].limit, ss_room_k);
logic        ssr_late_r;
assign       ss_room_tv = ss_room_now[16] && (!ssr_late_r || (sgsp_break_sim == 3'd2));
assign       ss_room_t  = ss_room_now[15:0];
// synthesis translate_off
wire  [16:0] ss_room_hold = ss_room_now;
// synthesis translate_on
// P2i Lab (study 7, ssrt): each command's threshold on its own source. SAR / SLIM / SDEH carry
// dest_value (exec_seg_dval), SDEL alu_src_data (exec_seg_aval), DESC the descriptor; the
// commands are mutually exclusive and each write condition is the old case arm's. The dest_value
// arms come last (the late operand), the rest is a kept node; with no write, the hold.
// P2i Lab (ssroom, timing only, 2026-12-18): the issue stood in front of these thresholds and flags, one of the last signals of the
// clock. No word that writes a descriptor runs in the clock of an issue: the words that end an instruction and hold such a command
// are the microcode's own, behind which an instruction issues in the delay slot at the earliest, and the slot words with a
// segment command (B65, B6D and B75: SDEL behind the word that has written the whole descriptor) are void (ldf_eslot_r, z486.sv). Check "P2I SSROOM"; the values: "P2I SSRT MISMATCH" below.
wire         ssr_exec   = au_exec;
// synthesis translate_off
longint p2i_ssroom_n = 0, p2i_ssroom_i = 0;
always @(posedge clk) if (reset_n) begin
    if (au_exec && ((exec_seg_go != 7'd0) || (exec_seg_cmd == SEG_CMD_SBAS) || (exec_seg_cmd == SEG_CMD_SLIM_TABLE))) begin      // (wbgo)
        p2i_ssroom_n <= p2i_ssroom_n + 1;
        if (au_instr_issue)
            $fatal(1, "P2I SSROOM: a word that writes a descriptor (%b, command %0d) runs in the clock of an issue", exec_seg_go, exec_seg_cmd);
    end
    if (au_exec && au_instr_issue) p2i_ssroom_i <= p2i_ssroom_i + 1;
end
final $display("[segmentation] ssroom coverage: words that write a descriptor %0d, words in the clock of an issue %0d", p2i_ssroom_n,
               p2i_ssroom_i);
// synthesis translate_on
wire         ssr_tgt_ss = (effective_target(exec_seg_target) == SEG_SS) || wb_all;                  // (v86a)
wire         ssr_tgt_ds = (effective_target(exec_seg_target) == SEG_DS) || wb_all || wb_dsg;
wire         ssr_w_slim = wc_slim && ssr_tgt_ss;                                   // (segcmd)
wire         ssr_w_dv2  = (wc_sar || wc_sdeh) && ssr_tgt_ss;
wire         ssr_w_sdel = wc_sdel && (desc_write_seg == SEG_SS);
wire         ssr_w_desc = wc_desc && ssr_tgt_ss;
// synthesis translate_off
wire  [16:0] ssr_v_sdel = (slctr[15:2] == 14'b0)                                  // (roomthr: from here the former register's values, for the checks)
                        ? ss_room_thr(1'b0, 20'hFFFFF, ss_room_k)
                        : ss_room_thr(desc_cache[2].G,
                                      {desc_cache[2].limit[19:16], exec_seg_aval[15:0]}, ss_room_k);
wire  [16:0] ssr_v_desc = ss_room_thr(ss_room_desc.G, ss_room_desc.limit, ss_room_k);
wire  [16:0] ssr_rest   = (ssr_exec && ssr_w_sdel) ? ssr_v_sdel
                        : (ssr_exec && ssr_w_desc) ? ssr_v_desc : ss_room_hold;
// synthesis translate_on
// P2i Lab (ssrlate, timing only, 2026-12-17): SAR, SLIM and SDEH carry dest_value, the last value of the clock, and the
// threshold's subtraction stood behind it. Behind such a write the flags say "no" for one clock (no room, not flat: the
// microcode's own path, with its check) and take the entry's new value on the next edge, as they do whenever nothing is
// written. No instruction can issue in that clock: of the words with these commands only two end an instruction, and
// those write ES (65A, which nothing reaches any more) or the LDT (6DE). Checks: "P2I SSRLATE" here and in z486.sv (nothing that reads the flags
// issues then).
// +p2i_ssrlate_break=1 (simulation only): the flags keep the old entry's value in that clock.
logic        ssrlate_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_ssrlate_break")) ssrlate_break_sim = 1'b1;
// synthesis translate_on
wire         ssr_w_dval = ssr_exec && (ssr_w_slim || ssr_w_dv2) && !ssrlate_break_sim;
// synthesis translate_off
wire  [16:0] ssr_next   = {ssr_rest[16] && !ssr_w_dval, ssr_rest[15:0]};
// synthesis translate_on
assign       ss_room_we = ssr_exec && (ssr_w_slim || ssr_w_dv2 || ssr_w_sdel || ssr_w_desc);      // P2i Lab (roomq)
// synthesis translate_off
// The old block on exec_seg_data: the reference of the "P2I SSRT MISMATCH" check below.
logic        ss_room_wr;                // the microcode word writes desc_cache[2].G / .limit
logic [16:0] ss_room_wr_thr;            // ss_room_thr of the value it writes
always_comb begin
    ss_room_wr = 1'b0;
    ss_room_wr_thr = ss_room_hold;
    case (exec_seg_cmd)
        SEG_CMD_SAR: begin              // G
            ss_room_wr = (effective_target(exec_seg_target) == SEG_SS) || (exec_seg_target == SEG_ALL);
            ss_room_wr_thr = ss_room_thr(exec_seg_data[7], desc_cache[2].limit, ss_room_k);
        end
        SEG_CMD_SLIM: begin             // limit
            ss_room_wr = (effective_target(exec_seg_target) == SEG_SS) || (exec_seg_target == SEG_ALL);
            ss_room_wr_thr = ss_room_thr(desc_cache[2].G, exec_seg_data[19:0], ss_room_k);
        end
        SEG_CMD_SDEH: begin             // G and limit[19:16]
            ss_room_wr = (effective_target(exec_seg_target) == SEG_SS);
            ss_room_wr_thr = ss_room_thr(exec_seg_data[23],
                                         {exec_seg_data[19:16], desc_cache[2].limit[15:0]}, ss_room_k);
        end
        SEG_CMD_SDEL: begin             // null selector: the null descriptor (G = 0, limit FFFFFh)
            ss_room_wr = (desc_write_seg == SEG_SS);
            ss_room_wr_thr = (slctr[15:2] == 14'b0)
                           ? ss_room_thr(1'b0, 20'hFFFFF, ss_room_k)
                           : ss_room_thr(desc_cache[2].G,
                                         {desc_cache[2].limit[19:16], exec_seg_data[15:0]}, ss_room_k);
        end
        SEG_CMD_DESC: begin             // the whole descriptor
            ss_room_wr = (effective_target(exec_seg_target) == SEG_SS);
            ss_room_wr_thr = ss_room_thr(ss_room_desc.G, ss_room_desc.limit, ss_room_k);
        end
        default: ;
    endcase
end
// synthesis translate_on
always_ff @(posedge clk) ssr_late_r <= reset_n && ssr_w_dval;                    // (roomthr)
// synthesis translate_off
logic [16:0] p2i_srt_r;                                                          // (the former register)
logic [1:0]  p2i_srt_e = 2'd0;                                                   // (a bench may write the entry itself behind the reset)
longint      p2i_srt_n = 0, p2i_srt_c = 0;
always_ff @(posedge clk) begin
    if (!reset_n)
        p2i_srt_r <= ss_room_thr(ss_room_rst.G, ss_room_rst.limit, ss_room_k);
    else
        p2i_srt_r <= ssr_next;
    p2i_srt_e <= !reset_n ? 2'd0 : (p2i_srt_e != 2'd3) ? p2i_srt_e + 2'd1 : p2i_srt_e;
    if (reset_n && (p2i_srt_e == 2'd3)) begin
        if ((ss_room_tv !== p2i_srt_r[16]) || (ss_room_tv && (ss_room_t !== p2i_srt_r[15:0])))
            $fatal(1, "P2I ROOMTHR MISMATCH: the stack's room threshold %b %04x, before %b %04x (behind a limit write %b)", ss_room_tv, ss_room_t,
                   p2i_srt_r[16], p2i_srt_r[15:0], ssr_late_r);
        p2i_srt_n <= p2i_srt_n + 1;
        if (ss_room_we) p2i_srt_c <= p2i_srt_c + 1;
    end
end
final $display("[segmentation_unit] roomthr coverage: clocks compared %0d, writes of the stack's limit %0d", p2i_srt_n, p2i_srt_c);
// synthesis translate_on

//=============================================================================
// P2i Lab: the flat flags of the SS and DS entries (timing study 5, stk5-2)
//=============================================================================
// data_access.sv's direct POP / RET on a flat 32-bit SS and MOV AL/eAX,moffs on a flat DS read
//     ss_flat32 = G && D_B && &limit && (seg_type[3] || !seg_type[2])   of desc_cache[SS]
//     ds_flat   = G && &limit && (seg_type[3] || !seg_type[2])          of desc_cache[DS]
// (page-granular, 4 GB limit, not expand-down). Both are registers, loaded on every edge with the
// flag of the value desc_cache[2] / [3] takes on that edge, as ss_room_t above. The writers of
// G / D_B / limit / seg_type (the desc_cache block) are the reset and, under au_exec,
// SAR (G, D_B, seg_type), SLIM (limit), SDEH (G, D_B, limit[19:16]) and DESC (the
// whole entry) aimed at the entry by effective_target, and SDES (seg_type) and SDEL (null selector:
// the null descriptor, G = 0; else limit[15:0]) with desc_write_seg = the entry (desc_index(t) is 2
// only for SEG_SS, 3 only for SEG_DS). SBRM, SBAS, SLIM_TABLE and the DPL transitions touch none of
// these fields. Each writer's flag takes the fields it leaves from the entry and the late select
// comes last; with no write, the flag of the entry itself (the register's own value in hardware;
// it also takes up a testbench write to desc_cache[2] / [3] one edge later). Checked in z486.sv
// ("P2I STKSS MISMATCH (flat)").
function automatic logic flat_ss_f(input g, input db, input [19:0] lim, input [3:0] ty);
    flat_ss_f = g && db && (&lim) && (ty[3] || !ty[2]);
endfunction
function automatic logic flat_ds_f(input g, input [19:0] lim, input [3:0] dty);
    flat_ds_f = g && (&lim) && (dty[3] || !dty[2]);
endfunction

seg_desc_t   ds_flat_rst;               // the DS entry's reset value (as in the desc_cache block)
`ifdef VERILATOR
assign ds_flat_rst = seg_init_ds;
`else
assign ds_flat_rst = seg_desc_real_mode(16'h0000);
`endif
wire         ssf_hold = flat_ss_f(desc_cache[2].G, desc_cache[2].D_B, desc_cache[2].limit,
                                  desc_cache[2].seg_type);
wire         dsf_hold = flat_ds_f(desc_cache[3].G, desc_cache[3].limit, desc_cache[3].seg_type);
// P2i Lab (study 7, ssrt): the same split as ss_room above. SAR / SLIM / SDEH on dest_value
// (exec_seg_dval, last), SDES / SDEL on alu_src_data (exec_seg_aval), DESC on the descriptor.
wire         ssf_w_dv = (wc_sar || wc_slim || wc_sdeh) && ssr_tgt_ss;              // (segcmd)
wire         ssf_w_av = (wc_sdes || wc_sdel) && (desc_write_seg == SEG_SS);
wire         ssf_av   = wc_sdes
                      ? flat_ss_f(desc_cache[2].G, desc_cache[2].D_B, desc_cache[2].limit,
                                  exec_seg_tval[27:24])                                       // (segsrc)
                      : (slctr[15:2] == 14'b0)
                      ? flat_ss_f(1'b0, 1'b0, 20'hFFFFF, 4'h0)
                      : flat_ss_f(desc_cache[2].G, desc_cache[2].D_B,
                                  {desc_cache[2].limit[19:16], exec_seg_tval[15:0]},
                                  desc_cache[2].seg_type);
wire         ssf_w_rg = wc_desc && ssr_tgt_ss;
wire         ssf_rg   = flat_ss_f(ss_room_desc.G, ss_room_desc.D_B, ss_room_desc.limit,
                                  ss_room_desc.seg_type);
`Z486_KEEP_NODE wire ssf_rest = (ssr_exec && ssf_w_av) ? ssf_av
                              : (ssr_exec && ssf_w_rg) ? ssf_rg : ssf_hold;
wire         ssf_next = ssf_rest && !(ssr_exec && ssf_w_dv && !ssrlate_break_sim);     // (ssrlate)
wire         dsf_w_dv = (wc_sar || wc_slim || wc_sdeh) && ssr_tgt_ds;              // (segcmd)
wire         dsf_w_av = (wc_sdes || wc_sdel) && (desc_write_seg == SEG_DS);
wire         dsf_av   = wc_sdes
                      ? flat_ds_f(desc_cache[3].G, desc_cache[3].limit, exec_seg_tval[27:24])
                      : (slctr[15:2] == 14'b0)
                      ? flat_ds_f(1'b0, 20'hFFFFF, 4'h0)
                      : flat_ds_f(desc_cache[3].G,
                                  {desc_cache[3].limit[19:16], exec_seg_tval[15:0]},
                                  desc_cache[3].seg_type);
wire         dsf_w_rg = wc_desc && ssr_tgt_ds;
wire         dsf_rg   = flat_ds_f(ss_room_desc.G, ss_room_desc.limit, ss_room_desc.seg_type);
`Z486_KEEP_NODE wire dsf_rest = (ssr_exec && dsf_w_av) ? dsf_av
                              : (ssr_exec && dsf_w_rg) ? dsf_rg : dsf_hold;
wire         dsf_next = dsf_rest && !(ssr_exec && dsf_w_dv && !ssrlate_break_sim);     // (ssrlate)
// synthesis translate_off
// P2i Lab (ssrlate): the clock behind such a write, for z486.sv's checks of the flags
logic ssr_late_s = 1'b0, ssr_late_d = 1'b0;
longint p2i_ssl_n = 0;
always @(posedge clk) begin
    ssr_late_s <= reset_n && ssr_exec && (ssr_w_slim || ssr_w_dv2);
    ssr_late_d <= reset_n && ssr_exec && dsf_w_dv;
    if (reset_n && ssr_exec && (ssr_w_slim || ssr_w_dv2 || dsf_w_dv)) p2i_ssl_n <= p2i_ssl_n + 1;
    if (reset_n && ((ssr_late_s && (ss_room_tv || ss_flat32)) || (ssr_late_d && ds_flat)))
        $fatal(1, "P2I SSRLATE MISMATCH: room %0d, flat %0d %0d behind a limit write", ss_room_tv, ss_flat32, ds_flat);
end
final $display("[segmentation_unit] ssrlate coverage: %0d writes", p2i_ssl_n);
// synthesis translate_on
// synthesis translate_off
// The old block on exec_seg_data: the reference of the "P2I SSRT MISMATCH" check below.
logic        ssf_wr, dsf_wr;            // the microcode word writes those fields of [2] / [3]
logic        ssf_val, dsf_val;          // the flag of the value it writes
always_comb begin
    ssf_wr = 1'b0;
    ssf_val = ssf_hold;
    dsf_wr = 1'b0;
    dsf_val = dsf_hold;
    case (exec_seg_cmd)
        SEG_CMD_SAR: begin              // G, D_B, seg_type
            ssf_wr = (effective_target(exec_seg_target) == SEG_SS) || (exec_seg_target == SEG_ALL);
            ssf_val = flat_ss_f(exec_seg_data[7], exec_seg_data[6], desc_cache[2].limit,
                                exec_seg_data[11:8]);
            dsf_wr = (effective_target(exec_seg_target) == SEG_DS) || (exec_seg_target == SEG_ALL) || (exec_seg_target == SEG_DSEGS);
            dsf_val = flat_ds_f(exec_seg_data[7], desc_cache[3].limit, exec_seg_data[11:8]);
        end
        SEG_CMD_SLIM: begin             // limit
            ssf_wr = (effective_target(exec_seg_target) == SEG_SS) || (exec_seg_target == SEG_ALL);
            ssf_val = flat_ss_f(desc_cache[2].G, desc_cache[2].D_B, exec_seg_data[19:0],
                                desc_cache[2].seg_type);
            dsf_wr = (effective_target(exec_seg_target) == SEG_DS) || (exec_seg_target == SEG_ALL) || (exec_seg_target == SEG_DSEGS);
            dsf_val = flat_ds_f(desc_cache[3].G, exec_seg_data[19:0], desc_cache[3].seg_type);
        end
        SEG_CMD_SDEH: begin             // G, D_B and limit[19:16]
            ssf_wr = (effective_target(exec_seg_target) == SEG_SS);
            ssf_val = flat_ss_f(exec_seg_data[23], exec_seg_data[22],
                                {exec_seg_data[19:16], desc_cache[2].limit[15:0]},
                                exec_seg_data[11:8]);                                  // (sdehar)
            dsf_wr = (effective_target(exec_seg_target) == SEG_DS);
            dsf_val = flat_ds_f(exec_seg_data[23],
                                {exec_seg_data[19:16], desc_cache[3].limit[15:0]},
                                exec_seg_data[11:8]);
        end
        SEG_CMD_SDES: begin             // seg_type
            ssf_wr = (desc_write_seg == SEG_SS);
            ssf_val = flat_ss_f(desc_cache[2].G, desc_cache[2].D_B, desc_cache[2].limit,
                                exec_seg_data[27:24]);
            dsf_wr = (desc_write_seg == SEG_DS);
            dsf_val = flat_ds_f(desc_cache[3].G, desc_cache[3].limit, exec_seg_data[27:24]);
        end
        SEG_CMD_SDEL: begin             // null selector: the null descriptor (G = 0, D_B = 0,
                                        // limit FFFFFh, type 0); else limit[15:0]
            ssf_wr = (desc_write_seg == SEG_SS);
            ssf_val = (slctr[15:2] == 14'b0)
                    ? flat_ss_f(1'b0, 1'b0, 20'hFFFFF, 4'h0)
                    : flat_ss_f(desc_cache[2].G, desc_cache[2].D_B,
                                {desc_cache[2].limit[19:16], exec_seg_data[15:0]},
                                desc_cache[2].seg_type);
            dsf_wr = (desc_write_seg == SEG_DS);
            dsf_val = (slctr[15:2] == 14'b0)
                    ? flat_ds_f(1'b0, 20'hFFFFF, 4'h0)
                    : flat_ds_f(desc_cache[3].G,
                                {desc_cache[3].limit[19:16], exec_seg_data[15:0]},
                                desc_cache[3].seg_type);
        end
        SEG_CMD_DESC: begin             // the whole descriptor
            ssf_wr = (effective_target(exec_seg_target) == SEG_SS);
            ssf_val = flat_ss_f(ss_room_desc.G, ss_room_desc.D_B, ss_room_desc.limit,
                                ss_room_desc.seg_type);
            dsf_wr = (effective_target(exec_seg_target) == SEG_DS);
            dsf_val = flat_ds_f(ss_room_desc.G, ss_room_desc.limit, ss_room_desc.seg_type);
        end
        default: ;
    endcase
end
// coverage (+p2i_ssrt_cov): the first two edges on which each new arm writes (SS: SLIM,
// SAR / SDEH, SDEL, DESC; flat flags: the dest_value, alu_src_data and descriptor arms of SS and
// DS), with the payloads, as "P2I-COV SSRT" lines
int p2i_ssrt_cov [0:9];
bit p2i_ssrt_cov_on;
initial begin
    p2i_ssrt_cov_on = $test$plusargs("p2i_ssrt_cov");
    for (int i = 0; i < 10; i++) p2i_ssrt_cov[i] = 0;
end
always @(posedge clk) begin
    if (reset_n && ssr_exec && p2i_ssrt_cov_on) begin
        for (int i = 0; i < 10; i++) begin
            if ((i == 0 && ssr_w_slim) || (i == 1 && ssr_w_dv2) || (i == 2 && ssr_w_sdel) ||
                (i == 3 && ssr_w_desc) || (i == 4 && ssf_w_dv) || (i == 5 && ssf_w_av) ||
                (i == 6 && ssf_w_rg) || (i == 7 && dsf_w_dv) || (i == 8 && dsf_w_av) ||
                (i == 9 && dsf_w_rg)) begin
                if (p2i_ssrt_cov[i] < 2)
                    $display("P2I-COV SSRT arm %0d cmd %0d dval %08h aval %08h data %08h", i,
                             exec_seg_cmd, exec_seg_dval, exec_seg_aval, exec_seg_data);
                p2i_ssrt_cov[i] = p2i_ssrt_cov[i] + 1;
            end
        end
    end
end
always @(posedge clk) begin
    if (reset_n) begin
        if ((exec_seg_cmd == SEG_CMD_SAR || exec_seg_cmd == SEG_CMD_SLIM ||
             exec_seg_cmd == SEG_CMD_SDEH) && !$isunknown(exec_seg_data) &&
            exec_seg_data !== exec_seg_dval)
            $fatal(1, "P2I SSRT MISMATCH (premise dval): cmd %0d data %08h dval %08h",
                   exec_seg_cmd, exec_seg_data, exec_seg_dval);
        if ((exec_seg_cmd == SEG_CMD_SDES || exec_seg_cmd == SEG_CMD_SDEL) &&
            !$isunknown(exec_seg_data) && exec_seg_data !== exec_seg_aval)
            $fatal(1, "P2I SSRT MISMATCH (premise aval): cmd %0d data %08h aval %08h",
                   exec_seg_cmd, exec_seg_data, exec_seg_aval);
        if (!(ssr_exec && (ssr_w_slim || ssr_w_dv2)) &&                                                        // (ssrlate)
            (ssr_next !== ((ssr_exec && ss_room_wr) ? ss_room_wr_thr : ss_room_hold)))
            $fatal(1, "P2I SSRT MISMATCH (ss_room): cmd %0d new %05h old %05h", exec_seg_cmd,
                   ssr_next, (ssr_exec && ss_room_wr) ? ss_room_wr_thr : ss_room_hold);
        if (!(ssr_exec && ssf_w_dv) && (ssf_next !== ((ssr_exec && ssf_wr) ? ssf_val : ssf_hold)))
            $fatal(1, "P2I SSRT MISMATCH (ss_flat): cmd %0d new %0d old %0d", exec_seg_cmd,
                   ssf_next, (ssr_exec && ssf_wr) ? ssf_val : ssf_hold);
        if (!(ssr_exec && dsf_w_dv) && (dsf_next !== ((ssr_exec && dsf_wr) ? dsf_val : dsf_hold)))
            $fatal(1, "P2I SSRT MISMATCH (ds_flat): cmd %0d new %0d old %0d", exec_seg_cmd,
                   dsf_next, (ssr_exec && dsf_wr) ? dsf_val : dsf_hold);
    end
end
// synthesis translate_on
// P2i Lab (xdown): the same for the stack of Windows 95's 32-bit programs (see seg_limit_check): it is no flat one, but a pointer that is far above its limit
// and far below 4 GB (z486.sv) has as much room. A clock behind the entry's fields, and 0 while a word writes them and in the clock behind.
logic        ss_xds_r;
wire         ss_xd_we = ssr_exec && (ssf_w_dv || ssf_w_av || ssf_w_rg);
always_ff @(posedge clk)
    ss_xds_r <= reset_n && pe && xdown_on && !ss_xd_we && desc_cache[2].D_B && !desc_cache[2].seg_type[3] && desc_cache[2].seg_type[2] &&
                (!desc_cache[2].G || (desc_cache[2].limit[19:8] == 12'd0));
assign       ss_xds = ss_xds_r && !ss_xd_we;
always_ff @(posedge clk) begin
    if (!reset_n) begin
        ss_flat32 <= flat_ss_f(ss_room_rst.G, ss_room_rst.D_B, ss_room_rst.limit,
                               ss_room_rst.seg_type);
        ds_flat   <= flat_ds_f(ds_flat_rst.G, ds_flat_rst.limit, ds_flat_rst.seg_type);
    end else begin
        ss_flat32 <= ssf_next;
        ds_flat   <= dsf_next;
    end
end

always_ff @(posedge clk) begin
    if (!reset_n) begin
        dt_target_idt <= 1'b0;
        desc_write_seg <= 4'd0;
    end else if (au_instr_issue) begin
        // P2i Lab: the INIT_SEG target of the issuing instruction, else the microcode's.
        if (init_seg_target == SEG_IDT)
            dt_target_idt <= 1'b1;
        else if (init_seg_target == SEG_GDT)
            dt_target_idt <= 1'b0;

        if (init_seg_target != SEG_NONE &&
            init_seg_target != SEG_IDT && init_seg_target != SEG_GDT && init_seg_target != SEG_IO)
            desc_write_seg <= init_seg_target;
    end else if (au_exec) begin
        if (exec_seg_target == SEG_IDT)
            dt_target_idt <= 1'b1;
        else if (exec_seg_target == SEG_GDT)
            dt_target_idt <= 1'b0;

        if (exec_seg_target != SEG_NONE &&
            exec_seg_target != SEG_IDT && exec_seg_target != SEG_GDT && exec_seg_target != SEG_IO)
            desc_write_seg <= exec_seg_target;
    end
end

//=============================================================================
// Segment selection, address size, and mode flags
//=============================================================================
// P2i Lab (segsel): the issuing instruction's segment is one of the six (init_seg_target <= GS).
wire [2:0]  is_idx = init_seg_target[2:0];
wire [23:0] is_lo  = {desc_cache[{1'b0, is_idx[1:0]}].G, desc_cache[{1'b0, is_idx[1:0]}].limit,
                      desc_cache[{1'b0, is_idx[1:0]}].seg_type[3:2], desc_cache[{1'b0, is_idx[1:0]}].D_B};
wire [23:0] is_fs  = {desc_cache[4].G, desc_cache[4].limit, desc_cache[4].seg_type[3:2], desc_cache[4].D_B};
wire [23:0] is_gs  = {desc_cache[5].G, desc_cache[5].limit, desc_cache[5].seg_type[3:2], desc_cache[5].D_B};
wire [23:0] is_dsc = is_idx[2] ? (is_idx[0] ? is_gs : is_fs) : is_lo;
wire [20:0] is_lim = is_dsc[23:3];
wire [1:0]  is_exp = (is_idx == 3'd1) ? 2'b00 : {!is_dsc[2] && is_dsc[1], is_dsc[0]};
always_ff @(posedge clk) begin
    if (!reset_n) begin
        seg_sel <= SEG_DS;
        seg_is_io <= 1'b0;
        is_dtable <= 1'b0;
        addr_size <= 1'b0;
        seg_base_r <= 32'h0;  // DS_base at reset
        seg_limit_r <= 32'hFFFF;
        {seg_expdown_r, seg_big_r} <= 2'b00;
        stack_push_mode <= 1'b0;
        descsw_mode <= 1'b0;
        tss_access_flag <= 1'b0;
        i_addr32_r <= 1'b0;
        i_stack_op_r <= 1'b0;
    end else begin
        // The TSS access flag marks a fault taken while the microcode reads or
        // writes a TSS (FAULT then skips setting RF, 893). Nothing in the
        // microcode clears it after a completed task switch, so it ends with
        // the instruction, like RF; a same-cycle STSSAF/CTSSAF below wins.
        if (flt_tss)
            tss_access_flag <= 1'b1;
        else if (instr_done)
            tss_access_flag <= 1'b0;
        // P2i Lab: an issuing instruction (INIT_SEG) and a microcode word select at the last
        // level; the same values as the old seg_cmd-keyed block.
        if (au_instr_issue) begin
            // P2i Lab (segsel): the D2 base is this one (z486.sv: the decoder's segment)
            seg_base_r <= au_issue_seg_base;
            addr_size  <= au_issue_eff_mask || init_esc32;                               // (xwrap)
            is_dtable  <= 1'b0;
            if (stssaf_pulse)
                tss_access_flag <= 1'b1;
            if (ctssaf_pulse)
                tss_access_flag <= 1'b0;
            seg_sel <= init_seg_target;
            seg_is_io <= (init_seg_target == SEG_IO);
            seg_limit_r <= expand_raw_limit(is_lim);
            {seg_expdown_r, seg_big_r} <= is_exp;
            i_addr32_r <= init_addr32 || init_esc32;
            i_stack_op_r <= init_stack_op;
            stack_push_mode <= 1'b0;
            descsw_mode <= 1'b0;
        end else if (au_exec) begin
            if (!rb_lbas)                  // (an LBAS word has no segment command: held)
                seg_base_r <= seg_base_exec_x;
            if (xs_upd || xs_dsw || xs_sts) begin
                seg_limit_r <= xl_val;
                {seg_expdown_r, seg_big_r} <= xe_val;
            end
            addr_size  <= addr_size_exec_c;
            is_dtable  <= is_dtable_exec_c;
            // STSSAF/CTSSAF arrive as aluop sidebands so the same uop's busop
            // seg_cmd still executes (608: CTSSAF+SDEL dropped the new-stack
            // limit, leaving a stale CS limit for the gate frame pushes).
            // Applied before the case so a same-cycle command wins conflicts.
            if (exec_stssaf) begin
                stack_push_mode <= 1'b0;
                descsw_mode <= 1'b0;
                tss_access_flag <= 1'b1;
            end
            if (exec_ctssaf)
                tss_access_flag <= 1'b0;
            case (exec_seg_cmd)
                SEG_CMD_UPDATE_SEG: begin
                    seg_sel <= exec_seg_target;
                    seg_is_io <= (exec_seg_target == SEG_IO);
                    if (clear_descsw)
                        descsw_mode <= 1'b0;
                end

                SEG_CMD_SPCR: begin
                    stack_push_mode <= 1'b1;
                end

                SEG_CMD_DESCSW: begin
                    stack_push_mode <= 1'b1;
                    seg_sel <= SEG_SS;
                    seg_is_io <= 1'b0;
                    descsw_mode <= 1'b1;
                end

                default: ;
            endcase
        end
    end
end

// synthesis translate_off
// P2i Lab: simulation reference of the old seg_cmd-keyed blocks (verbatim, written to *_ref).
seg_desc_t  desc_cache_ref [0:7];
logic [31:0] idt_base_ref, gdt_base_ref, seg_base_r_ref, seg_limit_r_ref;
logic [19:0] idt_limit_ref, gdt_limit_ref;
logic [3:0]  desc_write_seg_ref, seg_sel_ref;
logic        dt_target_idt_ref, seg_is_io_ref, is_dtable_ref, addr_size_ref;
logic        seg_expdown_r_ref, seg_big_r_ref, stack_push_mode_ref, descsw_mode_ref;
logic        tss_access_flag_ref, i_addr32_r_ref, i_stack_op_r_ref;
reg [31:0] seg_base_pending_ref_c;
reg        addr_size_pending_ref_c;
reg        is_dtable_pending_ref_c;
always_comb begin
    seg_base_pending_ref_c  = seg_base_r;         // hold when no command
    addr_size_pending_ref_c = addr_size;
    is_dtable_pending_ref_c = is_dtable;
    if (seg_cmd_valid) begin
        if (stssaf_pulse && seg_sel == SEG_SS)
            seg_base_pending_ref_c = SS_base;      // (does not change addr_size/is_dtable)
        case (seg_cmd)
            SEG_CMD_INIT_SEG: begin
                seg_base_pending_ref_c  = seg_base_for(seg_target, 1'b0);
                addr_size_pending_ref_c = (init_stack_op && (pe || !rmss_off_sim)) ? desc_cache[SEG_SS].D_B
                                                            : init_addr32;
                is_dtable_pending_ref_c = 1'b0;
            end
            SEG_CMD_UPDATE_SEG: begin
                is_dtable_pending_ref_c = (seg_target == SEG_IDT || seg_target == SEG_GDT);
                if (clear_descsw) begin
                    seg_base_pending_ref_c  = seg_base_for(seg_target, 1'b0);
                    addr_size_pending_ref_c = (pe || !rmss_off_sim) ? desc_cache[SEG_SS].D_B : i_addr32_r;
                end else if (seg_target == SEG_IO) begin
                    // I/O is not a segmented memory offset. Preserve reserved
                    // 32-bit coprocessor ports; IN/OUT sources are already
                    // zero-extended to their architectural port width.
                    seg_base_pending_ref_c  = 32'h0;
                    addr_size_pending_ref_c = 1'b1;
                end else begin
                    seg_base_pending_ref_c  = seg_base_for(seg_target, descsw_mode);
                    addr_size_pending_ref_c = i_addr32_r;                  // (popssm)
                end
            end
            SEG_CMD_DESCSW: begin
                seg_base_pending_ref_c  = CS_base;
                addr_size_pending_ref_c = (pe || !rmss_off_sim) ? desc_cache[SEG_CS].D_B : i_addr32_r;
                is_dtable_pending_ref_c = 1'b0;
            end
            default: ;                         // SPCR/others: keep stssaf-or-hold
        endcase
    end
end
always_ff @(posedge clk) begin
    for (int k = 0; k < 8; k++)
        desc_cache_ref[k] <= desc_cache[k];
    idt_base_ref <= idt_base;
    idt_limit_ref <= idt_limit;
    gdt_base_ref <= gdt_base;
    gdt_limit_ref <= gdt_limit;
    if (!reset_n) begin
`ifdef VERILATOR
        desc_cache_ref[0] <= seg_init_es;
        desc_cache_ref[1] <= seg_init_cs;
        desc_cache_ref[2] <= seg_init_ss;
        desc_cache_ref[3] <= seg_init_ds;
        desc_cache_ref[4] <= seg_init_fs;
        desc_cache_ref[5] <= seg_init_gs;
        desc_cache_ref[6] <= seg_init_tr;
        desc_cache_ref[7] <= seg_init_ldt;
        idt_base_ref <= seg_init_idt.base;
        idt_limit_ref <= seg_init_idt.limit;
        gdt_base_ref <= seg_init_gdt.base;
        gdt_limit_ref <= seg_init_gdt.limit;
`else
        desc_cache_ref[0] <= seg_desc_real_mode(16'h0000);
        desc_cache_ref[1] <= seg_desc_reset_cs(RESET_CS_BASE);
        desc_cache_ref[2] <= seg_desc_real_mode(16'h0000);
        desc_cache_ref[3] <= seg_desc_real_mode(16'h0000);
        desc_cache_ref[4] <= seg_desc_real_mode(16'h0000);
        desc_cache_ref[5] <= seg_desc_real_mode(16'h0000);
        desc_cache_ref[6] <= seg_desc_real_mode(16'h0000);
        desc_cache_ref[7] <= seg_desc_real_mode(16'h0000);
        idt_base_ref <= 32'h0;
        idt_limit_ref <= 20'h003FF;
        gdt_base_ref <= 32'h0;
        gdt_limit_ref <= 20'h003FF;
`endif
    end else if (seg_cmd_valid) begin
        case (seg_cmd)
            SEG_CMD_SBRM: begin
                // Real-mode segment register load: set base = segment × 16.
                // Limit and granularity are NOT reset, thus preserving "unreal mode"
                case (seg_target[2:0])
                    SEG_ES:  desc_cache_ref[0].base <= {12'h0, seg_data[15:0], 4'h0};
                    SEG_CS: begin
                        desc_cache_ref[1].base <= {12'h0, seg_data[15:0], 4'h0};
                        desc_cache_ref[1].D_B <= 1'b0;
                    end
                    SEG_SS:  desc_cache_ref[2].base <= {12'h0, seg_data[15:0], 4'h0};
                    SEG_DS:  desc_cache_ref[3].base <= {12'h0, seg_data[15:0], 4'h0};
                    SEG_FS:  desc_cache_ref[4].base <= {12'h0, seg_data[15:0], 4'h0};
                    SEG_GS:  desc_cache_ref[5].base <= {12'h0, seg_data[15:0], 4'h0};
                    SEG_IDT: idt_base_ref <= {12'h0, seg_data[15:0], 4'h0};
                    default: ;
                endcase
            end

            SEG_CMD_SAR: begin
                automatic logic [3:0] sar_seg;
                automatic logic [2:0] sar_idx;
                sar_seg = effective_target(seg_target);
                sar_idx = desc_index(sar_seg);
                if (desc_target_valid(sar_seg)) begin
                    desc_cache_ref[sar_idx].P        <= seg_data[15];
                    desc_cache_ref[sar_idx].DPL      <= seg_data[14:13];
                    desc_cache_ref[sar_idx].S        <= seg_data[12];
                    desc_cache_ref[sar_idx].seg_type <= seg_data[11:8];
                    desc_cache_ref[sar_idx].G        <= seg_data[7];
                    desc_cache_ref[sar_idx].D_B      <= seg_data[6];
                    desc_cache_ref[sar_idx].A        <= seg_data[8];
                end
                for (int k = 0; k < 6; k++)                                                   // (v86a)
                    if ((seg_target == SEG_ALL) || ((seg_target == SEG_DSEGS) && (k != 1) && (k != 2))) begin
                        {desc_cache_ref[k].P, desc_cache_ref[k].DPL, desc_cache_ref[k].S, desc_cache_ref[k].seg_type} <= seg_data[15:8];
                        {desc_cache_ref[k].G, desc_cache_ref[k].D_B} <= seg_data[7:6];
                        desc_cache_ref[k].A <= seg_data[8];
                    end
            end

            SEG_CMD_SLIM: begin
                automatic logic [3:0] slim_seg;
                slim_seg = effective_target(seg_target);
                if (desc_target_valid(slim_seg))
                    desc_cache_ref[desc_index(slim_seg)].limit <= seg_data[19:0];
                for (int k = 0; k < 6; k++) if (seg_target == SEG_ALL) desc_cache_ref[k].limit <= seg_data[19:0];           // (v86a)
            end

            SEG_CMD_SDEH: begin
                automatic logic [3:0] sdeh_seg;
                automatic logic [2:0] sdeh_idx;
                sdeh_seg = effective_target(seg_target);
                sdeh_idx = desc_index(sdeh_seg);
                if (desc_target_valid(sdeh_seg)) begin
                    desc_cache_ref[sdeh_idx].base[31:24]  <= seg_data[31:24];
                    desc_cache_ref[sdeh_idx].G            <= seg_data[23];
                    desc_cache_ref[sdeh_idx].D_B          <= seg_data[22];
                    desc_cache_ref[sdeh_idx].limit[19:16] <= seg_data[19:16];
                    desc_cache_ref[sdeh_idx].P            <= seg_data[15];                 // (sdehar)
                    desc_cache_ref[sdeh_idx].DPL          <= seg_data[14:13];
                    desc_cache_ref[sdeh_idx].S            <= seg_data[12];
                    desc_cache_ref[sdeh_idx].seg_type     <= seg_data[11:8];
                    desc_cache_ref[sdeh_idx].A            <= seg_data[8];
                end
            end

            SEG_CMD_SDES: begin
                automatic logic [2:0] sdes_idx;
                sdes_idx = desc_index(desc_write_seg);
                desc_cache_ref[sdes_idx].P          <= seg_data[31];
                desc_cache_ref[sdes_idx].DPL        <= seg_data[30:29];
                desc_cache_ref[sdes_idx].S          <= seg_data[28];
                desc_cache_ref[sdes_idx].seg_type   <= seg_data[27:24];
                desc_cache_ref[sdes_idx].base[23:0] <= seg_data[23:0];
                desc_cache_ref[sdes_idx].A          <= seg_data[24];
            end

            SEG_CMD_SDEL: begin
                if (slctr[15:2] == 14'b0) begin
                    automatic seg_desc_t null_desc;
                    null_desc = '0;
                    null_desc.base = 32'hFFFFFFFF;
                    null_desc.limit = 20'hFFFFF;
                    null_desc.P = 1'b1;
                    desc_cache_ref[desc_index(desc_write_seg)] <= null_desc;
                end else begin
                    desc_cache_ref[desc_index(desc_write_seg)].limit[15:0] <= seg_data[15:0];
                    if (desc_write_seg == SEG_TR)
                        desc_cache_ref[6].seg_type[1] <= 1'b1;
                end
            end

            SEG_CMD_DESC: begin
                automatic logic [3:0] full_seg;
                full_seg = effective_target(seg_target);
                if (desc_target_valid(full_seg))
                    desc_cache_ref[desc_index(full_seg)] <= decode_descriptor(desc_lo, desc_hi);
            end

            SEG_CMD_SBAS: begin
                if (dt_target_idt)
                    idt_base_ref <= seg_data;
                else
                    gdt_base_ref <= seg_data;
            end

            SEG_CMD_SLIM_TABLE: begin
                if (dt_target_idt)
                    idt_limit_ref <= {4'h0, seg_data[15:0]};
                else
                    gdt_limit_ref <= {4'h0, seg_data[15:0]};
            end

            default: ;
        endcase

        if (transition.conform_dpl)
            desc_cache_ref[1].DPL <= transition.conform_dpl_value;
    end
end

always_ff @(posedge clk) begin
    dt_target_idt_ref <= dt_target_idt;
    desc_write_seg_ref <= desc_write_seg;
    if (!reset_n) begin
        dt_target_idt_ref <= 1'b0;
        desc_write_seg_ref <= 4'd0;
    end else if (seg_cmd_valid) begin
        if (seg_target == SEG_IDT)
            dt_target_idt_ref <= 1'b1;
        else if (seg_target == SEG_GDT)
            dt_target_idt_ref <= 1'b0;

        if (seg_target != SEG_NONE &&
            seg_target != SEG_IDT && seg_target != SEG_GDT && seg_target != SEG_IO)
            desc_write_seg_ref <= seg_target;
    end
end

//=============================================================================
// Segment selection, address size, and mode flags
//=============================================================================
always_ff @(posedge clk) begin
    seg_sel_ref <= seg_sel;
    seg_is_io_ref <= seg_is_io;
    is_dtable_ref <= is_dtable;
    addr_size_ref <= addr_size;
    seg_base_r_ref <= seg_base_r;
    seg_limit_r_ref <= seg_limit_r;
    {seg_expdown_r_ref, seg_big_r_ref} <= {seg_expdown_r, seg_big_r};
    stack_push_mode_ref <= stack_push_mode;
    descsw_mode_ref <= descsw_mode;
    tss_access_flag_ref <= tss_access_flag;
    i_addr32_r_ref <= i_addr32_r;
    i_stack_op_r_ref <= i_stack_op_r;
    if (!reset_n) begin
        seg_sel_ref <= SEG_DS;
        seg_is_io_ref <= 1'b0;
        is_dtable_ref <= 1'b0;
        addr_size_ref <= 1'b0;
        seg_base_r_ref <= 32'h0;  // DS_base at reset
        seg_limit_r_ref <= 32'hFFFF;
        {seg_expdown_r_ref, seg_big_r_ref} <= 2'b00;
        stack_push_mode_ref <= 1'b0;
        descsw_mode_ref <= 1'b0;
        tss_access_flag_ref <= 1'b0;
        i_addr32_r_ref <= 1'b0;
        i_stack_op_r_ref <= 1'b0;
    end else begin
        // The TSS access flag marks a fault taken while the microcode reads or
        // writes a TSS (FAULT then skips setting RF, 893). Nothing in the
        // microcode clears it after a completed task switch, so it ends with
        // the instruction, like RF; a same-cycle STSSAF/CTSSAF below wins.
        if (flt_tss)
            tss_access_flag_ref <= 1'b1;
        else if (instr_done)
            tss_access_flag_ref <= 1'b0;
        if (seg_cmd_valid) begin
            seg_base_r_ref <= seg_base_pending_ref_c;
            addr_size_ref  <= addr_size_pending_ref_c;
            is_dtable_ref  <= is_dtable_pending_ref_c;
            // STSSAF/CTSSAF arrive as aluop sidebands so the same uop's busop
            // seg_cmd still executes (608: CTSSAF+SDEL dropped the new-stack
            // limit, leaving a stale CS limit for the gate frame pushes).
            // Applied before the case so a same-cycle command wins conflicts.
            if (stssaf_pulse) begin
                stack_push_mode_ref <= 1'b0;
                descsw_mode_ref <= 1'b0;
                tss_access_flag_ref <= 1'b1;
                if (seg_sel == SEG_SS) begin
                    seg_limit_r_ref <= seg_limit_for(SEG_SS, 1'b0);
                    {seg_expdown_r_ref, seg_big_r_ref} <= seg_expdown_for(SEG_SS, 1'b0);
                end
            end
            if (ctssaf_pulse)
                tss_access_flag_ref <= 1'b0;
            case (seg_cmd)
                SEG_CMD_INIT_SEG: begin
                    seg_sel_ref <= seg_target;
                    seg_is_io_ref <= (seg_target == SEG_IO);
                    seg_limit_r_ref <= seg_limit_for(seg_target, 1'b0);
                    {seg_expdown_r_ref, seg_big_r_ref} <= seg_expdown_for(seg_target, 1'b0);
                    i_addr32_r_ref <= init_addr32 || init_esc32;
                    addr_size_ref <= addr_size_pending_ref_c || init_esc32;              // (xwrap)
                    i_stack_op_r_ref <= init_stack_op;
                    stack_push_mode_ref <= 1'b0;
                    descsw_mode_ref <= 1'b0;
                end

                SEG_CMD_UPDATE_SEG: begin
                    seg_sel_ref <= seg_target;
                    seg_is_io_ref <= (seg_target == SEG_IO);
                    if (clear_descsw) begin
                        descsw_mode_ref <= 1'b0;
                        seg_limit_r_ref <= seg_limit_for(seg_target, 1'b0);
                        {seg_expdown_r_ref, seg_big_r_ref} <= seg_expdown_for(seg_target, 1'b0);
                    end else begin
                        seg_limit_r_ref <= seg_limit_for(seg_target, descsw_mode);
                        {seg_expdown_r_ref, seg_big_r_ref} <= seg_expdown_for(seg_target, descsw_mode);
                    end
                end

                SEG_CMD_SPCR: begin
                    stack_push_mode_ref <= 1'b1;
                end

                SEG_CMD_DESCSW: begin
                    stack_push_mode_ref <= 1'b1;
                    seg_sel_ref <= SEG_SS;
                    seg_is_io_ref <= 1'b0;
                    descsw_mode_ref <= 1'b1;
                    seg_limit_r_ref <= seg_limit_for(SEG_CS, 1'b0);
                    {seg_expdown_r_ref, seg_big_r_ref} <= seg_expdown_for(SEG_SS, 1'b1);
                end

                default: ;
            endcase
        end
    end
end

int p2i_seg_ref_n = 0;
always @(posedge clk) begin
    if (!reset_n)
        p2i_seg_ref_n <= 0;
    else if (p2i_seg_ref_n < 2)
        p2i_seg_ref_n <= p2i_seg_ref_n + 1;
    if (reset_n && p2i_seg_ref_n >= 1) begin
        for (int k = 0; k < 8; k++)
            if (desc_cache[k] !== desc_cache_ref[k])
                $fatal(1, "P2I SEG REF MISMATCH: desc_cache[%0d] %h ref %h", k, desc_cache[k], desc_cache_ref[k]);
        if ({idt_base, idt_limit, gdt_base, gdt_limit} !==
            {idt_base_ref, idt_limit_ref, gdt_base_ref, gdt_limit_ref})
            $fatal(1, "P2I SEG REF MISMATCH: IDTR/GDTR");
        if ({dt_target_idt, desc_write_seg, seg_sel, seg_is_io, is_dtable, addr_size,
             seg_expdown_r, seg_big_r, stack_push_mode, descsw_mode, tss_access_flag,
             i_addr32_r, i_stack_op_r} !==
            {dt_target_idt_ref, desc_write_seg_ref, seg_sel_ref, seg_is_io_ref, is_dtable_ref,
             addr_size_ref, seg_expdown_r_ref, seg_big_r_ref, stack_push_mode_ref,
             descsw_mode_ref, tss_access_flag_ref, i_addr32_r_ref, i_stack_op_r_ref})
            $fatal(1, "P2I SEG REF MISMATCH: flags %b ref %b",
                   {dt_target_idt, desc_write_seg, seg_sel, seg_is_io, is_dtable, addr_size,
                    seg_expdown_r, seg_big_r, stack_push_mode, descsw_mode, tss_access_flag,
                    i_addr32_r, i_stack_op_r},
                   {dt_target_idt_ref, desc_write_seg_ref, seg_sel_ref, seg_is_io_ref, is_dtable_ref,
                    addr_size_ref, seg_expdown_r_ref, seg_big_r_ref, stack_push_mode_ref,
                    descsw_mode_ref, tss_access_flag_ref, i_addr32_r_ref, i_stack_op_r_ref});
        if ({seg_base_r, seg_limit_r} !== {seg_base_r_ref, seg_limit_r_ref})
            $fatal(1, "P2I SEG REF MISMATCH: base %h limit %h ref %h %h",
                   seg_base_r, seg_limit_r, seg_base_r_ref, seg_limit_r_ref);
        if (eff_mask_pending !== (addr_size_pending_ref_c || is_dtable_pending_ref_c))
            $fatal(1, "P2I SEG REF MISMATCH: eff_mask_pending");
    end
end
// synthesis translate_on

address_unit address_unit_inst (
    .clk(clk),
    .reset_n(reset_n),
    .instr_issue(au_instr_issue),
    .instr(au_instr),
    .d2_start(au_d2_start),
    .d2_start_rst(au_d2_start_rst),  // P2i Lab (easrst)
    .d2_ea_d1(au_d2_ea),
    .d2_ea_raw(au_d2_ea_raw),
    .d2_ea_on(au_d2_ea_on),
    .d2_ea_cx(au_d2_ea_cx),
    .d2_ea_si(au_d2_ea_si),                                                             // P2i Lab (lods3)
    .d2_ea_kept(au_d2_ea_kept),
    .d2_kept(au_d2_kept),
    .d2_ea3_d1(au_d2_ea3_d1),                  // P2i Lab (easel)
    .d2_ea3_kept(au_d2_ea3_kept),
    .split_ea_prepare(au_split_ea_prepare),
    .split_ea_use(au_split_ea_use),
    .split_ea_adjust(au_split_ea_adjust),
    .displacement(au_displacement),
    .moffs_lit(au_moffs_lit),
    .ea_base(au_ea_base),
    .ea_index(au_ea_index),
    .ea_vk(au_ea_vk),                      // P2i Lab (eavld)
    .ea_base_cmp(au_ea_base_cmp),              // P2i Lab (eafold)
    .ea_index_cmp(au_ea_index_cmp),
    .ea_sel_b(au_ea_sel_b),                    // P2i Lab (easel)
    .ea_sel_x(au_ea_sel_x),
    .ea_base_value(au_ea_base_value),
    .ea_index_value(au_ea_index_value),
    .ea_base_sum(au_ea_base_sum),              // P2i Lab (eahit)
    .ea_index_sum(au_ea_index_sum),
    .ea_partial(au_ea_partial),
    .branch_relative(au_branch_relative),
    .branch_target_eip(au_branch_target_eip),
    .forwarded_esp(au_forwarded_esp),
    .esp_new(au_esp_new),                      // P2i Lab (stkthr)
    .esp_sig(au_esp_sig),
    .esp_reg(au_esp_reg),
    .esp_is_new(au_esp_is_new),
    .esp_is_sig(au_esp_is_sig),
    .ss_stack32(desc_cache[SEG_SS].D_B),
    .ss_base(desc_cache[SEG_SS].base),         // P2i Lab (stkone)
    .issue_seg_base(au_issue_seg_base),
    .issue_eff_mask(au_issue_eff_mask),
    .exec(au_exec),
    .exec_addr32(xwrap_off_sim ? au_exec_addr32 : i_addr32_r),                                 // (xwrap: the same but for the x87's)
    .alu_source(au_alu_source),
    .ind_ctrl(au_ind_ctrl),
    .source_value(au_source_value),
    .alu_value(au_alu_value),
    .alu_value_hold(au_alu_value_hold),
    .iv_a(au_iv_a),                            // P2i Lab (ivsrc)
    .iv_b(au_iv_b),
    .iv_xa(au_iv_xa),
    .iv_xb(au_iv_xb),
    .iv_m16(au_iv_m16),
    .jcc_word(au_jcc_word),
    .pe(pe),
    .is_dword(au_is_dword),
    .descsw_mode(descsw_mode),
    .cs_stack32(desc_cache[SEG_CS].D_B),
    .seg_cmd(exec_seg_cmd),
    .seg_sel(seg_sel),
    .seg_base_pending(seg_base_exec),
    .eff_mask_pending(eff_mask_exec),
    .cur_addr32(lc_full),                          // P2i Lab (rmss, ipdsz)
    // P2i Lab: each readback is valid in its own word (segsel)
    .lar_exec(lar_exec),
    .llim_exec(llim_exec),
    .lbas_exec(lbas_exec),
    .fault_code(au_fault_code),
    .fault_addr(au_fault_addr),
    .cr3(au_cr3),
    .ind(au_ind),
    .ind_delta(au_ind_delta),
    .ind_delta_dword(au_ind_delta_dword),
    .ind_iss(off_iss),                             // P2i Lab (owntwo)
    .ind_exe(off_exe),
    .ind_own(off_own),
    .lin_iss(au_lin_iss),
    .lin_exe(au_lin_exe),
    .lin_own(au_lin_own),
    .ind_linear(au_ind_linear),
    .ind_linear_valid(au_ind_linear_valid),
    .ea(au_ea),
    .issue_ea(au_issue_ea),
    .issue_linear(au_issue_linear),
    .issue_linear_low(au_issue_linear_low),
    .issue_mem_linear(au_issue_mem_linear),
    .lin_m(au_lin_m),                          // P2i Lab (linsel)
    .lin_w(au_lin_w),
    .lin_c(au_lin_c),
    .lin_ea(au_lin_ea),
    .lin_ea16(au_lin_ea16),
    .lin_oth(au_lin_oth),
    .ea_a16(au_ea_a16)
);

endmodule
