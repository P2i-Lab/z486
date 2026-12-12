//
// Segmentation Unit
// Descriptor caches, segment limit and access checks, and address formation
//
`include "z486_platform.svh"
module segmentation_unit
    import z486_pkg::*;
(
    input              clk,
    input              reset_n,

    // Command interface — descriptor cache manipulation
    input              seg_cmd_valid,       // 1 when command should actually execute
    input              stssaf_pulse,        // STSSAF aluop: sideband so it coexists with a busop
    input              ctssaf_pulse,        // CTSSAF aluop: 608 pairs CTSSAF with SDEL, 74B STSSAF with IN=+
    input              instr_done,          // Instruction completed (RNI delay slot): clears the TSS access flag
    input      [3:0]   seg_cmd,            // SEG_CMD_* command (computed stall-independently)
    input      [3:0]   seg_target,         // Target segment (SEG_ES..SEG_GDT, SEG_NONE)
    input      [3:0]   exec_seg_cmd,       // Microcode command, independent of issue INIT_SEG
    input      [3:0]   exec_seg_target,    // Microcode target, independent of issue INIT_SEG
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
    // P2i Lab: the flat flags of desc_cache[SS] / desc_cache[DS], registered with them (z486.sv,
    // data_access.sv: the direct POP / RET of a flat 32-bit SS and MOV AL/eAX,moffs of a flat DS)
    output logic       ss_flat32,
    output logic       ds_flat,
    output logic [31:0] idt_base,
    output logic [19:0] idt_limit,
    output logic [31:0] gdt_base,
    output logic [19:0] gdt_limit,
    // P2i Lab: the three readbacks are selected by au_instr_issue at the last level (issue:
    // init_seg_target, else exec_seg_target), the same values as keyed by seg_target.
    output     [31:0]  lar_result,         // LAR combinational readback
    output logic [31:0] llim_result,       // LLIM combinational readback
    output     [31:0]  lbas_result,        // LBAS combinational readback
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

    output             eff_mask_pending,   // Next (addr_size || is_dtable): 0 => mask offset to 16b
    output     [31:0]  seg_base_exec,      // Pending base excluding issue-only INIT_SEG
    output             eff_mask_exec,      // Pending mask excluding issue-only INIT_SEG
    output             seg_fault,          // Segment limit/protection fault
    output             is_stack_fault,     // Fault is on SS (→ #SS not #GP)
    output             limit_fault_any,    // P2i Lab: the limit part of seg_fault, check_en aside
    output             room8,              // P2i Lab (m64x): 8 bytes from the offset fit (see below)

    // Decoder D2: issuing instruction, EA recipe, displacement and D2 segment base (ISLA/IESSEG, K2Q)
    input  logic au_instr_issue,
    input  dec_entry_t au_instr,
    input  logic au_d2_start,
    input  ea_dec_t au_d2_ea,
    input  logic au_split_ea_prepare,
    input  logic au_split_ea_use,
    input  logic [2:0] au_split_ea_adjust,
    input  logic [31:0] au_displacement,
    input  logic au_branch_relative,
    input  logic [31:0] au_branch_target_eip,
    input  logic [31:0] au_issue_seg_base,
    input  logic au_issue_eff_mask,

    // Datapath: I-bus base/index reads and E-stage operands
    output gpr_ref_t au_ea_base,
    output gpr_ref_t au_ea_index,
    input  logic [31:0] au_ea_base_value,
    input  logic [31:0] au_ea_index_value,
    input  logic [31:0] au_forwarded_esp,
    input  logic [31:0] au_source_value,
    input  logic [31:0] au_alu_value,
    input  logic [31:0] au_alu_value_hold,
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

// Compute the older microcode instruction's relocation view independently of
// a simultaneous issue-time INIT_SEG.  This prevents D2 admission and its EA
// from selecting the execution address register's base/mask inputs.
reg [31:0] seg_base_exec_c;
reg        addr_size_exec_c;
reg        is_dtable_exec_c;
always_comb begin
    seg_base_exec_c = seg_base_r;
    addr_size_exec_c = addr_size;
    is_dtable_exec_c = is_dtable;
    if (stssaf_pulse && seg_sel == SEG_SS)
        seg_base_exec_c = SS_base;
    case (exec_seg_cmd)
        SEG_CMD_UPDATE_SEG: begin
            is_dtable_exec_c = (exec_seg_target == SEG_IDT ||
                                exec_seg_target == SEG_GDT);
            if (clear_descsw) begin
                seg_base_exec_c = seg_base_for(exec_seg_target, 1'b0);
                addr_size_exec_c = pe ? desc_cache[SEG_SS].D_B : i_addr32_r;
            end else if (exec_seg_target == SEG_IO) begin
                seg_base_exec_c = 32'h0;
                addr_size_exec_c = 1'b1;
            end else begin
                seg_base_exec_c = seg_base_for(exec_seg_target, descsw_mode);
                addr_size_exec_c =
                    ((i_stack_op_r || stack_push_mode) && pe &&
                     exec_seg_target == SEG_SS)
                    ? (descsw_mode ? desc_cache[SEG_CS].D_B
                                   : desc_cache[SEG_SS].D_B)
                    : i_addr32_r;
            end
        end
        SEG_CMD_DESCSW: begin
            seg_base_exec_c = CS_base;
            addr_size_exec_c = pe ? desc_cache[SEG_CS].D_B : i_addr32_r;
            is_dtable_exec_c = 1'b0;
        end
        default: ;
    endcase
end
assign seg_base_exec = seg_base_exec_c;
assign eff_mask_exec = addr_size_exec_c || is_dtable_exec_c;
// P2i Lab: the base seg_base_r takes from a microcode word: seg_base_exec_c with STSSAF from the
// microword field (exact under uc_exec), so that uc_exec is not deep in its cone.
reg [31:0] seg_base_exec_x;
always_comb begin
    seg_base_exec_x = seg_base_r;
    if (exec_stssaf && seg_sel == SEG_SS)
        seg_base_exec_x = SS_base;
    case (exec_seg_cmd)
        SEG_CMD_UPDATE_SEG: begin
            if (clear_descsw)
                seg_base_exec_x = seg_base_for(exec_seg_target, 1'b0);
            else if (exec_seg_target == SEG_IO)
                seg_base_exec_x = 32'h0;
            else
                seg_base_exec_x = seg_base_for(exec_seg_target, descsw_mode);
        end
        SEG_CMD_DESCSW: seg_base_exec_x = CS_base;
        default: ;
    endcase
end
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
// is eff_offset == seg_limit_r - k (mod 2^32): three equality compares, the limit's two decrements
// being carry chains from its register (ready before the offset), so the fault no longer waits for
// the subtractor's sum bits; the subtractor stays for start_out_of_bounds. Check LIMCMP below.
wire [31:0] lim_m1 = seg_limit_r - 32'd1;
wire [31:0] lim_m2 = seg_limit_r - 32'd2;
wire size_fault = ((access_size != 2'd0) && (eff_offset == seg_limit_r)) ||
                  ((access_size[1]) && (eff_offset == lim_m1)) ||
                    ((access_size == 2'd3) && (eff_offset == lim_m2));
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

// Real mode: a boundary-crossing access always faults (even SS -> #SS, e.g.
// POPAD at SP=0xFFFE); only start-out-of-bounds keeps the 16-bit-stack wrap.
wire rm_limit_fault = !pe && (size_fault ||
                      (start_out_of_bounds && !(is_stack_fault && !addr_size)));

wire pm_limit_fault = pe && limit_violated && !is_dtable;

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
wire seg_readable = (seg_sel == SEG_ES) ? desc_readable(desc_cache[SEG_ES]) :
                    (seg_sel == SEG_DS) ? desc_readable(desc_cache[SEG_DS]) :
                    (seg_sel == SEG_FS) ? desc_readable(desc_cache[SEG_FS]) :
                    (seg_sel == SEG_GS) ? desc_readable(desc_cache[SEG_GS]) :
                    1'b1;  // CS/SS: checked at load; TR/IDT/GDT/IO: none
wire read_fault = pe && !vm && !is_write && !seg_readable && !is_dtable;

assign seg_fault = check_en && is_mem_op &&
                   (seg_sel != SEG_IO) &&
                   (rm_limit_fault || pm_limit_fault || write_fault || read_fault);
// P2i Lab: the limit part of seg_fault for the presented memory word, whether or not the check
// is enabled in this cycle: data_access's check of a direct load, whose token holds it off.
assign limit_fault_any = is_mem_op && (seg_sel != SEG_IO) && (rm_limit_fault || pm_limit_fault);
// P2i Lab (m64x, the Fast core, 2026-12-11): the presented offset has room for 8 bytes in an
// expand-up segment (offset + 7 <= limit) with no 16-bit wrap of offset + 7 in 16-bit addressing.
// data_access.sv takes an x87 m64 load's two double words in its first read only then: the second
// read (at offset + 4, from the overlay's IND += 4) could not have raised a limit fault either.
// The subtractor's sum (base_diff) is used here; the path ends in a register (ucrd_x_r).
// +p2i_room8_break (simulation, a broken version for the check p2i_m64x_lim): room8 always.
reg room8_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_room8_break")) room8_break_sim = 1'b1;
// synthesis translate_on
assign room8 = room8_break_sim ||
               (!seg_expdown_r && !start_out_of_bounds &&
                ((|diff_res[31:3]) || (&diff_res[2:0])) &&
                (addr_size || is_dtable || !(&eff_offset[15:3])));
// synthesis translate_off
wire p2i_room8_ref = room8_break_sim ||
                     (!seg_expdown_r && ({1'b0, seg_limit_r} >= ({1'b0, eff_offset} + 33'd7)) &&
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
        default: seg_limit_for = 32'hFFFFFFFF;
    endcase
endfunction

function automatic [3:0] effective_target(input [3:0] target);
    effective_target = (target == SEG_NONE) ? desc_write_seg : target;
endfunction

// LAR/LLIM/LBAS: z486 routes these to IND in same cycle
// P2i Lab: the readback for an issuing instruction's INIT_SEG target and the readback for the
// microcode word's target are computed separately and the issue selects at the last level, so
// that i_issue (through seg_target) is not deep in the exec_ind_r cone. z486.sv drives
// seg_target = i_issue ? init_final_seg : uc_seg_target, the two targets given here as
// init_seg_target / exec_seg_target: each result equals the old seg_target-keyed one.
function automatic [31:0] llim_for(input [3:0] target);
    case (target)
        SEG_ES, SEG_CS, SEG_SS, SEG_DS, SEG_FS, SEG_GS, SEG_TR, SEG_LDT:
            llim_for = expand_raw_limit(raw_limit_for(target, 1'b0));
        SEG_IDT: llim_for = {12'h0, idt_limit};
        SEG_GDT: llim_for = {12'h0, gdt_limit};
        default: llim_for = 32'h0;
    endcase
endfunction
// P2i Lab: the four lookups in an always_comb, not continuous assignments: desc_for / llim_for
// read desc_cache, GDTR and IDTR from the module, and an event-driven simulator re-evaluates a
// continuous assignment only when a function argument changes, an always_comb also when what the
// called function reads changes (LRM 9.2.2.2.1). Synthesis and Verilator: the same logic.
seg_desc_t lar_desc_issue, lar_desc_exec;
logic [31:0] llim_issue, llim_exec;
always_comb begin
    lar_desc_issue = desc_for(init_seg_target);
    lar_desc_exec  = desc_for(exec_seg_target);
    llim_issue     = llim_for(init_seg_target);
    llim_exec      = llim_for(exec_seg_target);
end
wire [7:0] lar_ar_issue = {lar_desc_issue.P, lar_desc_issue.DPL, lar_desc_issue.S, lar_desc_issue.seg_type};
wire [7:0] lar_ar_exec  = {lar_desc_exec.P, lar_desc_exec.DPL, lar_desc_exec.S, lar_desc_exec.seg_type};
assign lar_result = au_instr_issue ? {16'h0, lar_ar_issue, 8'h0} : {16'h0, lar_ar_exec, 8'h0};
always_comb begin
    llim_result = au_instr_issue ? llim_issue : llim_exec;
end
wire [31:0] lbas_issue = lbas_dr_sel ? lbas_dr_value : lar_desc_issue.base;
wire [31:0] lbas_exec  = lbas_dr_sel ? lbas_dr_value : lar_desc_exec.base;
assign lbas_result = au_instr_issue ? lbas_issue : lbas_exec;
// synthesis translate_off
// P2i Lab: simulation reference: the old seg_target-keyed readback (base4's expressions, written
// to *_ref; lar_desc_ref in an always_comb for the simulator reason above, same value).
// Both sides are combinational functions of the same current state: compared on every cycle.
seg_desc_t lar_desc_ref;
wire [7:0] lar_ar_byte_ref = {lar_desc_ref.P, lar_desc_ref.DPL, lar_desc_ref.S, lar_desc_ref.seg_type};
always_comb begin
    lar_desc_ref = desc_for(seg_target);
end
wire [31:0] lar_result_ref = {16'h0, lar_ar_byte_ref, 8'h0};
logic [31:0] llim_result_ref;
always_comb begin
    case (seg_target)
        SEG_ES, SEG_CS, SEG_SS, SEG_DS, SEG_FS, SEG_GS, SEG_TR, SEG_LDT:
            llim_result_ref = expand_raw_limit(raw_limit_for(seg_target, 1'b0));
        SEG_IDT: llim_result_ref = {12'h0, idt_limit};
        SEG_GDT: llim_result_ref = {12'h0, gdt_limit};
        default: llim_result_ref = 32'h0;
    endcase
end
wire [31:0] lbas_result_ref = lbas_dr_sel ? lbas_dr_value : lar_desc_ref.base;
always @(posedge clk) begin
    if (reset_n && (seg_target !== (au_instr_issue ? init_seg_target : exec_seg_target)))
        $fatal(1, "P2I LARRB MISMATCH: seg_target %0d, issue=%0d init=%0d exec=%0d",
               seg_target, au_instr_issue, init_seg_target, exec_seg_target);
    if (reset_n && ({lar_result, llim_result, lbas_result} !==
                    {lar_result_ref, llim_result_ref, lbas_result_ref}))
        $fatal(1, "P2I LARRB MISMATCH: issue=%0d init=%0d exec=%0d lar %h ref %h llim %h ref %h lbas %h ref %h",
               au_instr_issue, init_seg_target, exec_seg_target,
               lar_result, lar_result_ref, llim_result, llim_result_ref,
               lbas_result, lbas_result_ref);
end
// synthesis translate_on

// Testbench can't force unpacked array struct elements, so use individual regs
`ifdef VERILATOR
seg_desc_t seg_init_es, seg_init_cs, seg_init_ss, seg_init_ds;
seg_desc_t seg_init_fs, seg_init_gs, seg_init_idt, seg_init_tr;
seg_desc_t seg_init_ldt, seg_init_gdt;
initial begin
    seg_init_es  = seg_desc_real_mode(16'h0000);
    seg_init_cs  = seg_desc_reset_cs();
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
        desc_cache[1] <= seg_desc_reset_cs();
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
        // P2i Lab: the microcode word's own command. At an issue the command was INIT_SEG,
        // which writes no descriptor, so the issue only kills the write.
        if (au_exec && !au_instr_issue) begin
        case (exec_seg_cmd)
            SEG_CMD_SBRM: begin
                // Real-mode segment register load: set base = segment × 16.
                // Limit and granularity are NOT reset, thus preserving "unreal mode"
                case (exec_seg_target[2:0])
                    SEG_ES:  desc_cache[0].base <= {12'h0, exec_seg_data[15:0], 4'h0};
                    SEG_CS: begin
                        desc_cache[1].base <= {12'h0, exec_seg_data[15:0], 4'h0};
                        desc_cache[1].D_B <= 1'b0;
                    end
                    SEG_SS:  desc_cache[2].base <= {12'h0, exec_seg_data[15:0], 4'h0};
                    SEG_DS:  desc_cache[3].base <= {12'h0, exec_seg_data[15:0], 4'h0};
                    SEG_FS:  desc_cache[4].base <= {12'h0, exec_seg_data[15:0], 4'h0};
                    SEG_GS:  desc_cache[5].base <= {12'h0, exec_seg_data[15:0], 4'h0};
                    SEG_IDT: idt_base <= {12'h0, exec_seg_data[15:0], 4'h0};
                    default: ;
                endcase
            end

            SEG_CMD_SAR: begin
                automatic logic [3:0] sar_seg;
                automatic logic [2:0] sar_idx;
                sar_seg = effective_target(exec_seg_target);
                sar_idx = desc_index(sar_seg);
                if (desc_target_valid(sar_seg)) begin
                    desc_cache[sar_idx].P        <= exec_seg_data[15];
                    desc_cache[sar_idx].DPL      <= exec_seg_data[14:13];
                    desc_cache[sar_idx].S        <= exec_seg_data[12];
                    desc_cache[sar_idx].seg_type <= exec_seg_data[11:8];
                    desc_cache[sar_idx].G        <= exec_seg_data[7];
                    desc_cache[sar_idx].D_B      <= exec_seg_data[6];
                    desc_cache[sar_idx].A        <= exec_seg_data[8];
                end
            end

            SEG_CMD_SLIM: begin
                automatic logic [3:0] slim_seg;
                slim_seg = effective_target(exec_seg_target);
                if (desc_target_valid(slim_seg))
                    desc_cache[desc_index(slim_seg)].limit <= exec_seg_data[19:0];
            end

            SEG_CMD_SDEH: begin
                automatic logic [3:0] sdeh_seg;
                automatic logic [2:0] sdeh_idx;
                sdeh_seg = effective_target(exec_seg_target);
                sdeh_idx = desc_index(sdeh_seg);
                if (desc_target_valid(sdeh_seg)) begin
                    desc_cache[sdeh_idx].base[31:24]  <= exec_seg_data[31:24];
                    desc_cache[sdeh_idx].G            <= exec_seg_data[23];
                    desc_cache[sdeh_idx].D_B          <= exec_seg_data[22];
                    desc_cache[sdeh_idx].limit[19:16] <= exec_seg_data[19:16];
                end
            end

            SEG_CMD_SDES: begin
                automatic logic [2:0] sdes_idx;
                sdes_idx = desc_index(desc_write_seg);
                desc_cache[sdes_idx].P          <= exec_seg_data[31];
                desc_cache[sdes_idx].DPL        <= exec_seg_data[30:29];
                desc_cache[sdes_idx].S          <= exec_seg_data[28];
                desc_cache[sdes_idx].seg_type   <= exec_seg_data[27:24];
                desc_cache[sdes_idx].base[23:0] <= exec_seg_data[23:0];
                desc_cache[sdes_idx].A          <= exec_seg_data[24];
            end

            SEG_CMD_SDEL: begin
                if (slctr[15:2] == 14'b0) begin
                    automatic seg_desc_t null_desc;
                    null_desc = '0;
                    null_desc.base = 32'hFFFFFFFF;
                    null_desc.limit = 20'hFFFFF;
                    null_desc.P = 1'b1;
                    desc_cache[desc_index(desc_write_seg)] <= null_desc;
                end else begin
                    desc_cache[desc_index(desc_write_seg)].limit[15:0] <= exec_seg_data[15:0];
                    if (desc_write_seg == SEG_TR)
                        desc_cache[6].seg_type[1] <= 1'b1;
                end
            end

            SEG_CMD_DESC: begin
                automatic logic [3:0] full_seg;
                full_seg = effective_target(exec_seg_target);
                if (desc_target_valid(full_seg))
                    desc_cache[desc_index(full_seg)] <= decode_descriptor(desc_lo, desc_hi);
            end

            SEG_CMD_SBAS: begin
                if (dt_target_idt)
                    idt_base <= exec_seg_data;
                else
                    gdt_base <= exec_seg_data;
            end

            SEG_CMD_SLIM_TABLE: begin
                if (dt_target_idt)
                    idt_limit <= {4'h0, exec_seg_data[15:0]};
                else
                    gdt_limit <= {4'h0, exec_seg_data[15:0]};
            end

            default: ;
        endcase
        end

        if (seg_cmd_valid) begin
            if (transition.copy_stack_dpl)
                desc_cache[2].DPL <= transition.copy_dpl;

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
// above) are the reset and, under au_exec && !au_instr_issue, the microcode word's SAR / SLIM /
// SDEH / DESC aimed at SS (effective_target) and SDEL with desc_write_seg = SS. ss_room_thr is
// applied to each writer's value and the late select comes last; with no write, to the entry
// itself (the register's own value in hardware; it also takes up a testbench write to
// desc_cache[2] one edge later).
function automatic [16:0] ss_room_thr(input g, input [19:0] lim);
    if (g)
        ss_room_thr = {1'b1, ((|lim[19:4]) ? 16'hFFEF : {lim[3:0], 12'hFEF})};
    else if (|lim[19:16])
        ss_room_thr = {1'b1, 16'hFFEF};
    else
        ss_room_thr = {(|lim[15:4]), lim[15:4] - 12'd1, lim[3:0]};
endfunction

seg_desc_t   ss_room_rst;               // the SS entry's reset value (as in the block above)
`ifdef VERILATOR
assign ss_room_rst = seg_init_ss;
`else
assign ss_room_rst = seg_desc_real_mode(16'h0000);
`endif
seg_desc_t   ss_room_desc;              // the value a DESC writes
assign ss_room_desc = decode_descriptor(desc_lo, desc_hi);
wire  [16:0] ss_room_hold = ss_room_thr(desc_cache[2].G, desc_cache[2].limit);
// P2i Lab (study 7, ssrt): each command's threshold on its own source. SAR / SLIM / SDEH carry
// dest_value (exec_seg_dval), SDEL alu_src_data (exec_seg_aval), DESC the descriptor; the
// commands are mutually exclusive and each write condition is the old case arm's. The dest_value
// arms come last (the late operand), the rest is a kept node; with no write, the hold.
wire         ssr_exec   = au_exec && !au_instr_issue;
wire         ssr_tgt_ss = (effective_target(exec_seg_target) == SEG_SS);
wire         ssr_tgt_ds = (effective_target(exec_seg_target) == SEG_DS);
wire         ssr_w_slim = (exec_seg_cmd == SEG_CMD_SLIM) && ssr_tgt_ss;
wire         ssr_w_dv2  = ((exec_seg_cmd == SEG_CMD_SAR) || (exec_seg_cmd == SEG_CMD_SDEH)) && ssr_tgt_ss;
wire         ssr_w_sdel = (exec_seg_cmd == SEG_CMD_SDEL) && (desc_write_seg == SEG_SS);
wire         ssr_w_desc = (exec_seg_cmd == SEG_CMD_DESC) && ssr_tgt_ss;
wire  [16:0] ssr_v_slim = ss_room_thr(desc_cache[2].G, exec_seg_dval[19:0]);
wire  [16:0] ssr_v_dv2  = (exec_seg_cmd == SEG_CMD_SAR)
                        ? ss_room_thr(exec_seg_dval[7], desc_cache[2].limit)
                        : ss_room_thr(exec_seg_dval[23],
                                      {exec_seg_dval[19:16], desc_cache[2].limit[15:0]});
wire  [16:0] ssr_v_sdel = (slctr[15:2] == 14'b0)
                        ? ss_room_thr(1'b0, 20'hFFFFF)
                        : ss_room_thr(desc_cache[2].G,
                                      {desc_cache[2].limit[19:16], exec_seg_aval[15:0]});
wire  [16:0] ssr_v_desc = ss_room_thr(ss_room_desc.G, ss_room_desc.limit);
`Z486_KEEP_NODE wire [16:0] ssr_rest = (ssr_exec && ssr_w_sdel) ? ssr_v_sdel
                                     : (ssr_exec && ssr_w_desc) ? ssr_v_desc : ss_room_hold;
wire  [16:0] ssr_next   = (ssr_exec && ssr_w_slim) ? ssr_v_slim
                        : (ssr_exec && ssr_w_dv2)  ? ssr_v_dv2 : ssr_rest;
// synthesis translate_off
// The old block on exec_seg_data: the reference of the "P2I SSRT MISMATCH" check below.
logic        ss_room_wr;                // the microcode word writes desc_cache[2].G / .limit
logic [16:0] ss_room_wr_thr;            // ss_room_thr of the value it writes
always_comb begin
    ss_room_wr = 1'b0;
    ss_room_wr_thr = ss_room_hold;
    case (exec_seg_cmd)
        SEG_CMD_SAR: begin              // G
            ss_room_wr = (effective_target(exec_seg_target) == SEG_SS);
            ss_room_wr_thr = ss_room_thr(exec_seg_data[7], desc_cache[2].limit);
        end
        SEG_CMD_SLIM: begin             // limit
            ss_room_wr = (effective_target(exec_seg_target) == SEG_SS);
            ss_room_wr_thr = ss_room_thr(desc_cache[2].G, exec_seg_data[19:0]);
        end
        SEG_CMD_SDEH: begin             // G and limit[19:16]
            ss_room_wr = (effective_target(exec_seg_target) == SEG_SS);
            ss_room_wr_thr = ss_room_thr(exec_seg_data[23],
                                         {exec_seg_data[19:16], desc_cache[2].limit[15:0]});
        end
        SEG_CMD_SDEL: begin             // null selector: the null descriptor (G = 0, limit FFFFFh)
            ss_room_wr = (desc_write_seg == SEG_SS);
            ss_room_wr_thr = (slctr[15:2] == 14'b0)
                           ? ss_room_thr(1'b0, 20'hFFFFF)
                           : ss_room_thr(desc_cache[2].G,
                                         {desc_cache[2].limit[19:16], exec_seg_data[15:0]});
        end
        SEG_CMD_DESC: begin             // the whole descriptor
            ss_room_wr = (effective_target(exec_seg_target) == SEG_SS);
            ss_room_wr_thr = ss_room_thr(ss_room_desc.G, ss_room_desc.limit);
        end
        default: ;
    endcase
end
// synthesis translate_on
always_ff @(posedge clk) begin
    if (!reset_n)
        {ss_room_tv, ss_room_t} <= ss_room_thr(ss_room_rst.G, ss_room_rst.limit);
    else
        {ss_room_tv, ss_room_t} <= ssr_next;
end

//=============================================================================
// P2i Lab: the flat flags of the SS and DS entries (timing study 5, stk5-2)
//=============================================================================
// data_access.sv's direct POP / RET on a flat 32-bit SS and MOV AL/eAX,moffs on a flat DS read
//     ss_flat32 = G && D_B && &limit && (seg_type[3] || !seg_type[2])   of desc_cache[SS]
//     ds_flat   = G && &limit && (seg_type[3] || !seg_type[2])          of desc_cache[DS]
// (page-granular, 4 GB limit, not expand-down). Both are registers, loaded on every edge with the
// flag of the value desc_cache[2] / [3] takes on that edge, as ss_room_t above. The writers of
// G / D_B / limit / seg_type (the desc_cache block) are the reset and, under au_exec &&
// !au_instr_issue, SAR (G, D_B, seg_type), SLIM (limit), SDEH (G, D_B, limit[19:16]) and DESC (the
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
wire         ssf_w_dv = ((exec_seg_cmd == SEG_CMD_SAR) || (exec_seg_cmd == SEG_CMD_SLIM) ||
                         (exec_seg_cmd == SEG_CMD_SDEH)) && ssr_tgt_ss;
wire         ssf_dv   = (exec_seg_cmd == SEG_CMD_SAR)
                      ? flat_ss_f(exec_seg_dval[7], exec_seg_dval[6], desc_cache[2].limit,
                                  exec_seg_dval[11:8])
                      : (exec_seg_cmd == SEG_CMD_SLIM)
                      ? flat_ss_f(desc_cache[2].G, desc_cache[2].D_B, exec_seg_dval[19:0],
                                  desc_cache[2].seg_type)
                      : flat_ss_f(exec_seg_dval[23], exec_seg_dval[22],
                                  {exec_seg_dval[19:16], desc_cache[2].limit[15:0]},
                                  desc_cache[2].seg_type);
wire         ssf_w_av = ((exec_seg_cmd == SEG_CMD_SDES) || (exec_seg_cmd == SEG_CMD_SDEL)) &&
                        (desc_write_seg == SEG_SS);
wire         ssf_av   = (exec_seg_cmd == SEG_CMD_SDES)
                      ? flat_ss_f(desc_cache[2].G, desc_cache[2].D_B, desc_cache[2].limit,
                                  exec_seg_aval[27:24])
                      : (slctr[15:2] == 14'b0)
                      ? flat_ss_f(1'b0, 1'b0, 20'hFFFFF, 4'h0)
                      : flat_ss_f(desc_cache[2].G, desc_cache[2].D_B,
                                  {desc_cache[2].limit[19:16], exec_seg_aval[15:0]},
                                  desc_cache[2].seg_type);
wire         ssf_w_rg = (exec_seg_cmd == SEG_CMD_DESC) && ssr_tgt_ss;
wire         ssf_rg   = flat_ss_f(ss_room_desc.G, ss_room_desc.D_B, ss_room_desc.limit,
                                  ss_room_desc.seg_type);
`Z486_KEEP_NODE wire ssf_rest = (ssr_exec && ssf_w_av) ? ssf_av
                              : (ssr_exec && ssf_w_rg) ? ssf_rg : ssf_hold;
wire         ssf_next = (ssr_exec && ssf_w_dv) ? ssf_dv : ssf_rest;
wire         dsf_w_dv = ((exec_seg_cmd == SEG_CMD_SAR) || (exec_seg_cmd == SEG_CMD_SLIM) ||
                         (exec_seg_cmd == SEG_CMD_SDEH)) && ssr_tgt_ds;
wire         dsf_dv   = (exec_seg_cmd == SEG_CMD_SAR)
                      ? flat_ds_f(exec_seg_dval[7], desc_cache[3].limit, exec_seg_dval[11:8])
                      : (exec_seg_cmd == SEG_CMD_SLIM)
                      ? flat_ds_f(desc_cache[3].G, exec_seg_dval[19:0], desc_cache[3].seg_type)
                      : flat_ds_f(exec_seg_dval[23],
                                  {exec_seg_dval[19:16], desc_cache[3].limit[15:0]},
                                  desc_cache[3].seg_type);
wire         dsf_w_av = ((exec_seg_cmd == SEG_CMD_SDES) || (exec_seg_cmd == SEG_CMD_SDEL)) &&
                        (desc_write_seg == SEG_DS);
wire         dsf_av   = (exec_seg_cmd == SEG_CMD_SDES)
                      ? flat_ds_f(desc_cache[3].G, desc_cache[3].limit, exec_seg_aval[27:24])
                      : (slctr[15:2] == 14'b0)
                      ? flat_ds_f(1'b0, 20'hFFFFF, 4'h0)
                      : flat_ds_f(desc_cache[3].G,
                                  {desc_cache[3].limit[19:16], exec_seg_aval[15:0]},
                                  desc_cache[3].seg_type);
wire         dsf_w_rg = (exec_seg_cmd == SEG_CMD_DESC) && ssr_tgt_ds;
wire         dsf_rg   = flat_ds_f(ss_room_desc.G, ss_room_desc.limit, ss_room_desc.seg_type);
`Z486_KEEP_NODE wire dsf_rest = (ssr_exec && dsf_w_av) ? dsf_av
                              : (ssr_exec && dsf_w_rg) ? dsf_rg : dsf_hold;
wire         dsf_next = (ssr_exec && dsf_w_dv) ? dsf_dv : dsf_rest;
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
            ssf_wr = (effective_target(exec_seg_target) == SEG_SS);
            ssf_val = flat_ss_f(exec_seg_data[7], exec_seg_data[6], desc_cache[2].limit,
                                exec_seg_data[11:8]);
            dsf_wr = (effective_target(exec_seg_target) == SEG_DS);
            dsf_val = flat_ds_f(exec_seg_data[7], desc_cache[3].limit, exec_seg_data[11:8]);
        end
        SEG_CMD_SLIM: begin             // limit
            ssf_wr = (effective_target(exec_seg_target) == SEG_SS);
            ssf_val = flat_ss_f(desc_cache[2].G, desc_cache[2].D_B, exec_seg_data[19:0],
                                desc_cache[2].seg_type);
            dsf_wr = (effective_target(exec_seg_target) == SEG_DS);
            dsf_val = flat_ds_f(desc_cache[3].G, exec_seg_data[19:0], desc_cache[3].seg_type);
        end
        SEG_CMD_SDEH: begin             // G, D_B and limit[19:16]
            ssf_wr = (effective_target(exec_seg_target) == SEG_SS);
            ssf_val = flat_ss_f(exec_seg_data[23], exec_seg_data[22],
                                {exec_seg_data[19:16], desc_cache[2].limit[15:0]},
                                desc_cache[2].seg_type);
            dsf_wr = (effective_target(exec_seg_target) == SEG_DS);
            dsf_val = flat_ds_f(exec_seg_data[23],
                                {exec_seg_data[19:16], desc_cache[3].limit[15:0]},
                                desc_cache[3].seg_type);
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
        if (ssr_next !== ((ssr_exec && ss_room_wr) ? ss_room_wr_thr : ss_room_hold))
            $fatal(1, "P2I SSRT MISMATCH (ss_room): cmd %0d new %05h old %05h", exec_seg_cmd,
                   ssr_next, (ssr_exec && ss_room_wr) ? ss_room_wr_thr : ss_room_hold);
        if (ssf_next !== ((ssr_exec && ssf_wr) ? ssf_val : ssf_hold))
            $fatal(1, "P2I SSRT MISMATCH (ss_flat): cmd %0d new %0d old %0d", exec_seg_cmd,
                   ssf_next, (ssr_exec && ssf_wr) ? ssf_val : ssf_hold);
        if (dsf_next !== ((ssr_exec && dsf_wr) ? dsf_val : dsf_hold))
            $fatal(1, "P2I SSRT MISMATCH (ds_flat): cmd %0d new %0d old %0d", exec_seg_cmd,
                   dsf_next, (ssr_exec && dsf_wr) ? dsf_val : dsf_hold);
    end
end
// synthesis translate_on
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
        if (instr_done)
            tss_access_flag <= 1'b0;
        // P2i Lab: an issuing instruction (INIT_SEG) and a microcode word select at the last
        // level; the same values as the old seg_cmd-keyed block.
        if (au_instr_issue) begin
            seg_base_r <= seg_base_for(init_seg_target, 1'b0);
            addr_size  <= au_issue_eff_mask;
            is_dtable  <= 1'b0;
            if (stssaf_pulse)
                tss_access_flag <= 1'b1;
            if (ctssaf_pulse)
                tss_access_flag <= 1'b0;
            seg_sel <= init_seg_target;
            seg_is_io <= (init_seg_target == SEG_IO);
            seg_limit_r <= seg_limit_for(init_seg_target, 1'b0);
            {seg_expdown_r, seg_big_r} <= seg_expdown_for(init_seg_target, 1'b0);
            i_addr32_r <= init_addr32;
            i_stack_op_r <= init_stack_op;
            stack_push_mode <= 1'b0;
            descsw_mode <= 1'b0;
        end else if (au_exec) begin
            seg_base_r <= seg_base_exec_x;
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
                if (seg_sel == SEG_SS) begin
                    seg_limit_r <= seg_limit_for(SEG_SS, 1'b0);
                    {seg_expdown_r, seg_big_r} <= seg_expdown_for(SEG_SS, 1'b0);
                end
            end
            if (exec_ctssaf)
                tss_access_flag <= 1'b0;
            case (exec_seg_cmd)
                SEG_CMD_UPDATE_SEG: begin
                    seg_sel <= exec_seg_target;
                    seg_is_io <= (exec_seg_target == SEG_IO);
                    if (clear_descsw) begin
                        descsw_mode <= 1'b0;
                        seg_limit_r <= seg_limit_for(exec_seg_target, 1'b0);
                        {seg_expdown_r, seg_big_r} <= seg_expdown_for(exec_seg_target, 1'b0);
                    end else begin
                        seg_limit_r <= seg_limit_for(exec_seg_target, descsw_mode);
                        {seg_expdown_r, seg_big_r} <= seg_expdown_for(exec_seg_target, descsw_mode);
                    end
                end

                SEG_CMD_SPCR: begin
                    stack_push_mode <= 1'b1;
                end

                SEG_CMD_DESCSW: begin
                    stack_push_mode <= 1'b1;
                    seg_sel <= SEG_SS;
                    seg_is_io <= 1'b0;
                    descsw_mode <= 1'b1;
                    seg_limit_r <= seg_limit_for(SEG_CS, 1'b0);
                    {seg_expdown_r, seg_big_r} <= seg_expdown_for(SEG_SS, 1'b1);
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
                addr_size_pending_ref_c = (init_stack_op && pe) ? desc_cache[SEG_SS].D_B
                                                            : init_addr32;
                is_dtable_pending_ref_c = 1'b0;
            end
            SEG_CMD_UPDATE_SEG: begin
                is_dtable_pending_ref_c = (seg_target == SEG_IDT || seg_target == SEG_GDT);
                if (clear_descsw) begin
                    seg_base_pending_ref_c  = seg_base_for(seg_target, 1'b0);
                    addr_size_pending_ref_c = pe ? desc_cache[SEG_SS].D_B : i_addr32_r;
                end else if (seg_target == SEG_IO) begin
                    // I/O is not a segmented memory offset. Preserve reserved
                    // 32-bit coprocessor ports; IN/OUT sources are already
                    // zero-extended to their architectural port width.
                    seg_base_pending_ref_c  = 32'h0;
                    addr_size_pending_ref_c = 1'b1;
                end else begin
                    seg_base_pending_ref_c  = seg_base_for(seg_target, descsw_mode);
                    addr_size_pending_ref_c = ((i_stack_op_r || stack_push_mode) && pe && seg_target == SEG_SS)
                                          ? (descsw_mode ? desc_cache[SEG_CS].D_B : desc_cache[SEG_SS].D_B)
                                          : i_addr32_r;
                end
            end
            SEG_CMD_DESCSW: begin
                seg_base_pending_ref_c  = CS_base;
                addr_size_pending_ref_c = pe ? desc_cache[SEG_CS].D_B : i_addr32_r;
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
        desc_cache_ref[1] <= seg_desc_reset_cs();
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
            end

            SEG_CMD_SLIM: begin
                automatic logic [3:0] slim_seg;
                slim_seg = effective_target(seg_target);
                if (desc_target_valid(slim_seg))
                    desc_cache_ref[desc_index(slim_seg)].limit <= seg_data[19:0];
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

        if (transition.copy_stack_dpl)
            desc_cache_ref[2].DPL <= transition.copy_dpl;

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
        if (instr_done)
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
                    i_addr32_r_ref <= init_addr32;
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
    .d2_ea(au_d2_ea),
    .split_ea_prepare(au_split_ea_prepare),
    .split_ea_use(au_split_ea_use),
    .split_ea_adjust(au_split_ea_adjust),
    .displacement(au_displacement),
    .ea_base(au_ea_base),
    .ea_index(au_ea_index),
    .ea_base_value(au_ea_base_value),
    .ea_index_value(au_ea_index_value),
    .branch_relative(au_branch_relative),
    .branch_target_eip(au_branch_target_eip),
    .forwarded_esp(au_forwarded_esp),
    .ss_stack32(desc_cache[SEG_SS].D_B),
    .issue_seg_base(au_issue_seg_base),
    .issue_eff_mask(au_issue_eff_mask),
    .exec(au_exec),
    .exec_addr32(au_exec_addr32),
    .alu_source(au_alu_source),
    .ind_ctrl(au_ind_ctrl),
    .source_value(au_source_value),
    .alu_value(au_alu_value),
    .alu_value_hold(au_alu_value_hold),
    .jcc_word(au_jcc_word),
    .pe(pe),
    .is_dword(au_is_dword),
    .descsw_mode(descsw_mode),
    .cs_stack32(desc_cache[SEG_CS].D_B),
    .seg_cmd(exec_seg_cmd),
    .seg_sel(seg_sel),
    .seg_base_pending(seg_base_exec),
    .eff_mask_pending(eff_mask_exec),
    // P2i Lab: both readbacks of each kind, selected by au_instr_issue at exec_ind_r's last
    // level (lt5-4); the issue-selected results go along for the simulation check only.
    .lar_issue({16'h0, lar_ar_issue, 8'h0}),
    .lar_exec({16'h0, lar_ar_exec, 8'h0}),
    .llim_issue(llim_issue),
    .llim_exec(llim_exec),
    .lbas_issue(lbas_issue),
    .lbas_exec(lbas_exec),
    .lar_result(lar_result),
    .llim_result(llim_result),
    .lbas_result(lbas_result),
    .fault_code(au_fault_code),
    .fault_addr(au_fault_addr),
    .cr3(au_cr3),
    .ind(au_ind),
    .ind_delta(au_ind_delta),
    .ind_delta_dword(au_ind_delta_dword),
    .ind_linear(au_ind_linear),
    .ind_linear_valid(au_ind_linear_valid),
    .ea(au_ea),
    .issue_ea(au_issue_ea),
    .issue_linear(au_issue_linear),
    .issue_linear_low(au_issue_linear_low),
    .issue_mem_linear(au_issue_mem_linear)
);

endmodule
