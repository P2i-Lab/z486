//
// Microcode ROM
// Original 80386 microcode with per-word predecode
//
`include "z486_platform.svh"
module ucode_rom
    import z486_pkg::*;
#(
    parameter INIT_HEX = "ucode.hex"
) (
    // Clock
    input              clk,

    // Port A (EX): the sequencer's address; its word feeds the output register
    input              addr_ce,         // load the port-A address register
    input       [11:0] addr,            // port-A word address
    input       [11:0] addr_h,          //   P2i Lab (romhalf): the same, for the word's bits 39:18
    output      [2:0]  q_kind_early,    // recipe kind of port A's word

    // Port B (D2): the D2 skeleton's first word, read when the skeleton loads
    input              addr_b_ce,       // load the port-B address register
    input       [11:0] addr_b,          // port-B word address (the skeleton's entry)
    input       [11:0] addr_bh,         //   P2i Lab (romhalf): the same, for the word's bits 39:18
    output      [2:0]  q_kind_b,        // recipe kind of port B's word

    // Output register: loads port A's word, or port B's at issue (q_sel_b), with predecode
    input              q_ce,            // load the output register
    input              q_sel_b,         // it loads port B's word (registered terms only)
    output      [50:0] q_early,         // the selected word, predecoded, before the register
    output      [50:0] q_early_a,       // P2i Lab: port A's word, predecoded the same way
    output      [50:0] q_early_b,       // P2i Lab: port B's word (q_early = q_sel_b ? q_early_b : q_early_a)
    output      [50:0] q,               // the executing microword
    output      [5:0]  q_shift_source,
    output      [3:0]  q_shift_source_class,
    output      [8:0]  q_shift_src_oh,    // P2i Lab (shsrc): the shifter's source, one bit each, see shift_src_oh_predecode
    output      [1:0]  q_shift2_source,
    output             q_is_shift2,
    output             q_shift_captured,  // P2i Lab: SHIFT2, or SHIFT with source class 3 (SRCREG)
    output      [4:0]  q_shift_pre,       // P2i Lab (shclass; shplain): the shifter's operand terms, see shift_pre_predecode
    output             q_shift_uc_carry,
    output      [5:0]  q_shift_alu_src,
    output      [11:0] q_shift_alu_oh,    // P2i Lab (shalu): the shifter's ALU operand, one bit each, see shift_alu_oh_predecode
    output      [6:0]  q_shift_aluop,
    output      [1:0]  q_shift_sigma_sel,
    output      [6:0]  q_alu_op_sel,     // {from IR, CMP/TEST, constant ALU op}
    output      [2:0]  q_dly_source,
    output      [8:0]  q_mem_ctrl,
    output      [8:0]  q_ind_ctrl,
    output      [8:0]  q_seg_pre,         // P2i Lab (segpre): the word's segment target, see seg_pre_predecode
    output      [5:0]  q_seg_wc,          // P2i Lab (segcmd): the descriptor write that the word holds, see seg_wc_predecode
    output      [2:0]  q_em_pre,          // P2i Lab (effpre): what the word says of the address size, see em_pre_predecode
    output      [5:0]  q_xd_pre,          // P2i Lab (xdpre): the descriptor register that the word reads, see xd_pre_predecode
    output             q_wr_cr0,          // P2i Lab (dlm): the word writes CR0
    output      [2:0]  q_alu_src_pre,     // P2i Lab (alusrc): the word's ALU source is {OPR_R, DSTREG, SRCREG}
    output      [7:0]  q_src_pre,         // P2i Lab (srcsel): what the word's source field is, see src_pre_predecode
    input       [2:0]  irf_ix,            // P2i Lab (irfix): the register that COUNTR names once the word in execution has run
    output      [2:0]  q_src_ix,          // P2i Lab (srccpy): the source field's low three bits (irfix: or the register that COUNTR names),
    output      [27:0] q_src_tree,        //   and the source tree's selects (srcoh), in registers of their own for the data unit
    output      [2:0]  q_alu_ix,          // P2i Lab (alucpy): the same for the ALU source's field
    output      [5:0]  q_alu_tree,
    output      [1:0]  q_wr_sel,          // P2i Lab (xraw): the data of a write are {OPR_R, the word's own source}
    output      [14:0] q_wdst,            // P2i Lab (segwt, gpdst): what the word writes, see wdst_predecode
    output      [8:0]  q_xw,              // P2i Lab (xwpre): what the word is to the x87 and to the segment check, see xw_predecode
    output             q_eip_w,           // P2i Lab (eipword): the word writes EIP by its operand's size (DEST_eIP)
    output      [31:0] q_ivs,             // P2i Lab (ivsrc): what the word adds to make an address (z486_pkg.sv, ivs_predecode), in registers of its own
    output             q_fpu_f8
);

`Z486_KEEP reg [5:0] q_shift_source_r;
`Z486_KEEP reg [3:0] q_shift_source_class_r;
`Z486_KEEP reg [8:0] q_shift_src_oh_r;
`Z486_KEEP reg [1:0] q_shift2_source_r;
`Z486_KEEP reg q_is_shift2_r;
`Z486_KEEP reg q_shift_captured_r;
`Z486_KEEP reg [4:0] q_shift_pre_r;
`Z486_KEEP reg q_shift_uc_carry_r;
`Z486_KEEP reg [5:0] q_shift_alu_src_r;
`Z486_KEEP reg [11:0] q_shift_alu_oh_r = 12'd0;   // P2i Lab (shalu: the all-zero word's ALU source is EAX, none of them)
`Z486_KEEP reg [6:0] q_shift_aluop_r;
`Z486_KEEP reg [1:0] q_shift_sigma_sel_r;
// Powers up as the pre-decode of the all-zero field (ALUJMP_ALU), like the
// raw field it shadows.
`Z486_KEEP reg [6:0] q_alu_op_sel_r = {2'b10, ALU_PASS};
reg [2:0] q_dly_source_r;
`Z486_KEEP reg [8:0] q_mem_ctrl_r;
reg [8:0] q_ind_ctrl_r;
// Powers up as the predecode of the all-zero word (no target, no command).
`Z486_KEEP reg [8:0] q_seg_pre_r = 9'h00F;
`Z486_KEEP reg [5:0] q_seg_wc_r = 6'd0;           // P2i Lab (segcmd)
`Z486_KEEP reg [5:0] q_xd_pre_r = 6'h07;         // P2i Lab (xdpre)
`Z486_KEEP reg [2:0] q_em_pre_r = 3'd0;          // P2i Lab (effpre)
`Z486_KEEP reg [2:0] q_alu_src_pre_r = 3'd0;      // (the all-zero word's ALU source is EAX)
`Z486_KEEP reg [7:0] q_src_pre_r = 8'h09;         // P2i Lab (srcsel: ...and its source)
`Z486_KEEP reg [1:0] q_wr_sel_r = 2'd0;
// P2i Lab (srccpy, timing only, 2026-12-17): copies of the source field, kept apart by synthesis, each with its own gate in front, so that the
// fitter can place them by the data unit's register file and by its source tree: the field itself serves the whole processor.
(* preserve, dont_merge *) reg [2:0] q_src_ix_r = 3'd0;
(* preserve, dont_merge *) reg [27:0] q_src_tree_r = 28'd0;           // P2i Lab (srcoh): z486_pkg.sv, src_tn_predecode
(* preserve, dont_merge *) reg [2:0] q_alu_ix_r = 3'd0;              // P2i Lab (alucpy, timing only, 2026-12-20): the ALU source's field
(* preserve, dont_merge *) reg [5:0] q_alu_tree_r = 6'd0;
(* preserve, dont_merge *) reg [14:0] q_wdst_r = 15'h2400;           // P2i Lab (segwt, gpdst): that of the all-zero word
(* preserve, dont_merge *) reg [8:0] q_xw_r = 9'h000;                // P2i Lab (xwpre; nothing of it in the all-zero word)
(* preserve, dont_merge *) reg q_eip_w_r = 1'b0;                     // P2i Lab (eipword; the all-zero word does not)
(* preserve, dont_merge *) reg [31:0] q_ivs_r = 32'h0000_0800;        // P2i Lab (ivsrc; the all-zero word keeps IND)
reg q_fpu_f8_r;

// P2i Lab (xraw): a write's data: OPR_R's (the four bus codes that write OPR_R), the word's own source (OPR_W is its
// destination, a WR W included: wrown, 2026-12-23), or, with neither, OPR_W.
function automatic logic [1:0] wr_sel_predecode(input [36:0] w);
    logic opr;
    opr = (w[5:0] == BUSOP_WR_OPR) || (w[5:0] == BUSOP_WR_PLUS) || (w[5:0] == BUSOP_WR_FMV) || (w[5:0] == BUSOP_WR_OPR_WORD);
    wr_sel_predecode = {opr, !opr && (w[30:24] == DEST_OPR_W)};
endfunction

// ALU source 1e is the historical 0x800000f8 coprocessor command port. z486
// also reuses that encoding for SIGMA in non-FPU words, so keep the distinction
// as a compact ROM-delay sideband rather than restoring a wide ALU mux input.
function automatic logic fpu_f8_predecode(input [36:0] w);
    logic [5:0] alusrc;
    logic [6:0] dest;
    logic [5:0] source;
    logic [6:0] aluop;
    logic [5:0] buscode;
    begin
        alusrc = w[36:31];
        dest = w[30:24];
        source = w[23:18];
        aluop = w[17:11];
        buscode = w[5:0];
        fpu_f8_predecode = (alusrc == 6'h1e) &&
            (((dest == DEST_DES_IO) && (buscode == BUSOP_IND_ALU2)) ||
             ((dest == DEST_TMPH) && (source == SRC_SIGMA) &&
              (aluop == ALUJMP_PASS2) && (buscode == 6'h0c)));
    end
endfunction

// Source class for architectural GPR writes in an RNI delay slot. The Intel
// ROM uses only these four sources; zero also covers non-forwarding uops.
function automatic [2:0] dly_source_predecode(input [5:0] s);
    case (s)
        SRC_SIGMA:  dly_source_predecode = 3'd1;
        SRC_OPR_R:  dly_source_predecode = 3'd2;
        SRC_COUNTR: dly_source_predecode = 3'd3;
        SRC_NEG1:   dly_source_predecode = 3'd4;
        default:    dly_source_predecode = 3'd0;
    endcase
endfunction

// SHIFT2 uses only four source fields in the immutable Intel ROM. Register a
// compact selector beside q so the flag-critical barrel path avoids the
// high-fanout general source decoder.
function automatic [1:0] shift2_source_predecode(input [5:0] s);
    case (s)
        SRC_TMPC:   shift2_source_predecode = 2'd0;
        SRC_TMPE:   shift2_source_predecode = 2'd1;
        SRC_SIGMA:  shift2_source_predecode = 2'd2;
        SRC_SRCREG: shift2_source_predecode = 2'd3;
        default:    shift2_source_predecode = 2'd0;
    endcase
endfunction

// Only the BSR loop consumes SHIFT2 carry in the immediately following
// micro-jump. Other shift flags retire through the registered flag sideband.
function automatic logic shift_uc_carry_predecode(input [36:0] w);
    shift_uc_carry_predecode = (w[17:11] == ALUJMP_SHIFT2) &&
                               (w[23:18] == SRC_TMPC) &&
                               (w[36:31] == ALUSRC_TMPB);
endfunction

// Compact result selector for the SIGMA write path. Keep the raw seven-bit
// ALU/jump field out of the barrel-result mux and SHIFT2 flag capture.
// ALU operation for the ALU/jump field, classified ahead of the ALU so the
// op select is one registered 2:1 choice instead of a casez on the raw field:
// [6] the op comes from the instruction (decoded_alu_op), [5] CMP/TEST picks
// CMP or AND by the instruction, else [4:0] is the op.
function automatic [6:0] alu_op_predecode(input [6:0] aluop);
    case (aluop)
        ALUJMP_ALU,
        ALUJMP_INCDEC,
        ALUJMP_SZ_EXT,
        ALUJMP_AAAAAS,
        ALUJMP_DAADAS,
        ALUJMP_SERECO: alu_op_predecode = {2'b10, ALU_PASS};
        ALUJMP_CMPTST: alu_op_predecode = {2'b01, ALU_PASS};
        ALUJMP_AND:    alu_op_predecode = {2'b00, ALU_AND};
        ALUJMP_OR:     alu_op_predecode = {2'b00, ALU_OR};
        ALUJMP_XOR:    alu_op_predecode = {2'b00, ALU_XOR};
        ALUJMP_SIGN:   alu_op_predecode = {2'b00, ALU_SIGN};
        ALUJMP_ADD:    alu_op_predecode = {2'b00, ALU_ADD};
        ALUJMP_ADC:    alu_op_predecode = {2'b00, ALU_ADC};
        ALUJMP_SUB:    alu_op_predecode = {2'b00, ALU_SUBT};
        ALUJMP_CMP:    alu_op_predecode = {2'b00, ALU_CMP};
        ALUJMP_PASS2:  alu_op_predecode = {2'b00, ALU_PASS2};
        default:       alu_op_predecode = {2'b00, ALU_PASS};
    endcase
endfunction

function automatic [1:0] shift_sigma_predecode(input [6:0] aluop);
    case (aluop)
        ALUJMP_SHIFT1:
            shift_sigma_predecode = 2'd1;
        ALUJMP_SHIFT,
        ALUJMP_USTEP_AAD_SHIFT,
        ALUJMP_SHIFT2,
        ALUJMP_BITTST:
            shift_sigma_predecode = 2'd2;
        default:
            shift_sigma_predecode = 2'd0;
    endcase
endfunction

// Compact source class for the barrel path. The immutable ROM uses only this
// subset for SHIFT/SHIFT2 words; encoding it beside q avoids decoding the
// sparse six-bit architectural source field during execution.
function automatic [3:0] shift_source_predecode(input [5:0] s);
    case (s)
        SRC_SIGMA:  shift_source_predecode = 4'd1;
        SRC_DSTREG: shift_source_predecode = 4'd2;
        SRC_SRCREG: shift_source_predecode = 4'd3;
        SRC_IMM:    shift_source_predecode = 4'd4;
        SRC_TMPB:   shift_source_predecode = 4'd5;
        SRC_TMPC:   shift_source_predecode = 4'd6;
        SRC_TMPD:   shift_source_predecode = 4'd7;
        SRC_TMPE:   shift_source_predecode = 4'd8;
        SRC_OPR_R:  shift_source_predecode = 4'd9;
        SRC_COUNTR: shift_source_predecode = 4'd10;
        SRC_NEG1:   shift_source_predecode = 4'd11;
        default:    shift_source_predecode = 4'd0;
    endcase
endfunction

// P2i Lab (shsrc, timing only, 2026-12-17): the shifter's source operand, one bit for each value: {the captured register, all
// ones, COUNTR, TMPE, TMPD, TMPC, TMPB, the immediate, SIGMA}. None for DSTREG and OPR_R (shift_pre_predecode's terms) and for
// zero. The shifter selected them from the class above.
function automatic [8:0] shift_src_oh_predecode(input [5:0] s, input [6:0] aluop);
    logic [3:0] cls;
    logic       cap;
    begin
        cls = shift_source_predecode(s);
        cap = (aluop == ALUJMP_SHIFT2) || ((aluop == ALUJMP_SHIFT) && (cls == 4'd3));
        shift_src_oh_predecode = cap ? 9'h100 :
            {1'b0, cls == 4'd11, cls == 4'd10, cls == 4'd8, cls == 4'd7, cls == 4'd6, cls == 4'd5, cls == 4'd4, cls == 4'd1};
    end
endfunction

// P2i Lab (shclass, 2026-12-06): the shifter's four operand terms, registered with the word from
// the same fields as q_shift_source_class_r, q_shift_captured_r and q_shift_alu_src_r (the same
// enable, q_ce): {ALU source SRCREG, ALU source DSTREG or SRCREG, shift source OPR_R (class 9) and
// not captured, shift source DSTREG (class 2) and not captured}. The shifter took them from those
// three registers through a class decode (src_is_gpr / src_is_opr / alu_is_gpr / alu_is_src); as
// flops, its GPR selects and its 39 packing enables (shpk_e*) lose that level (zp-s3's sigma path:
// q_shift_source_class_r -> lo_gpr -> shpk_e23 -> shpk_input -> barrel -> sigma). The shifter
// checks them against the old decode on every edge ("P2I SHCLASS").
// P2i Lab (shplain, 2026-12-23): the ALU source's terms are {DSTREG or SRCREG, SRCREG, DSTREG}: the packing takes each from one bit.
function automatic [4:0] shift_pre_predecode(input [5:0] s, input [6:0] aluop, input [5:0] alusrc);
    logic [3:0] cls;
    logic       cap;
    begin
        cls = shift_source_predecode(s);
        cap = (aluop == ALUJMP_SHIFT2) || ((aluop == ALUJMP_SHIFT) && (cls == 4'd3));
        shift_pre_predecode = {(alusrc == ALUSRC_DSTREG) || (alusrc == ALUSRC_SRCREG),
                               (alusrc == ALUSRC_SRCREG),
                               (alusrc == ALUSRC_DSTREG),
                               !cap && (cls == 4'd9),
                               !cap && (cls == 4'd2)};
    end
endfunction

// Predecoded control bits 50:37, computed from the raw 37-bit word in the
// ROM output register stage (one LUT level between RAM output and q_r).
function automatic [13:0] ucode_predecode(input [36:0] w);
    logic [6:0] aluop;
    logic [5:0] buscode;
    logic [1:0] subcode;
    logic [5:0] alusrc;
    logic       mem_busop;
    aluop   = w[17:11];
    buscode = w[5:0];
    subcode = w[7:6];
    alusrc  = w[36:31];
    // Note: BUSOP_WR_D (SGDT/SIDT base store) was historically missing here
    // (and in the retired gen_ucode45.py), so the base store never issued a
    // memory request — EMM386/VCPI context saves silently lost the IDT/GDT
    // base.  Found via TC3-under-EMM386 whole-system debugging, 2026-06-12.
    mem_busop = (buscode == BUSOP_RD_OPR_WORD) ||
                (buscode == BUSOP_RD_BW) || (buscode == BUSOP_RD_D) ||
                (buscode == BUSOP_RD) || (buscode == BUSOP_RD_WORD) ||
                (buscode == BUSOP_RD_IND) || (buscode == BUSOP_WR) ||
                (buscode == BUSOP_WR_OPR) || (buscode == BUSOP_WR_OPR_WORD) ||
                (buscode == BUSOP_WR_WORD) ||
                (buscode == BUSOP_WR_D) || (buscode == BUSOP_CW) ||
                (buscode == BUSOP_CWB) || (buscode == BUSOP_CRB) ||
                (buscode == BUSOP_WR_PLUS) || (buscode == BUSOP_WR_STEP) ||
                (buscode == BUSOP_RD_STEP) || (buscode == BUSOP_CW_PLUS) ||
                (buscode == BUSOP_RD_FMV) || (buscode == BUSOP_WR_FMV) ||
                (buscode == BUSOP_WR_FST) ||                                    // P2i Lab (fst)
                (buscode == BUSOP_RD_SCD);
    // bit37: ALU group op (arithmetic flags path)
    ucode_predecode[0] = (aluop == ALUJMP_ALU) || (aluop == ALUJMP_INCDEC) ||
                         (aluop == ALUJMP_CMPTST) || (aluop == ALUJMP_ADC) ||
                         (aluop == ALUJMP_CMP) || (aluop == ALUJMP_AAAAAS) ||
                         (aluop == ALUJMP_DAADAS);
    // bit38: bus op or DLY (uc_bus_or_dly)
    ucode_predecode[1] = mem_busop || (buscode == BUSOP_IACK) || (subcode == 2'b00);
    // bit39: memory bus op (uc_is_mem_busop)
    ucode_predecode[2] = mem_busop;
    // bit40: memory write
    ucode_predecode[3] = (buscode == BUSOP_WR) || (buscode == BUSOP_WR_OPR) ||
                         (buscode == BUSOP_WR_OPR_WORD) ||
                         (buscode == BUSOP_WR_WORD) || (buscode == BUSOP_WR_D) ||
                         (buscode == BUSOP_WR_PLUS) || (buscode == BUSOP_WR_STEP) ||
                         (buscode == BUSOP_WR_FMV) || (buscode == BUSOP_WR_FST);
    // bit41: check write (CW)
    //        and the one-byte operand probes: check only, no bus cycle
    ucode_predecode[4] = (buscode == BUSOP_CW) || (buscode == BUSOP_CWB) ||
                         (buscode == BUSOP_CRB) || (buscode == BUSOP_CW_PLUS);
    // bit42: word-sized access
    ucode_predecode[5] = (buscode == BUSOP_RD_OPR_WORD) ||
                         (buscode == BUSOP_RD_WORD) ||
                         (buscode == BUSOP_WR_OPR_WORD) ||
                         (buscode == BUSOP_WR_WORD);
    // bit43: descriptor/auxiliary dword access (always 32-bit regardless of
    // operand size); includes the SGDT/SIDT base store
    ucode_predecode[6] = (buscode == BUSOP_RD_D) || (buscode == BUSOP_RD_IND) ||
                         (buscode == BUSOP_WR_D) ||
                         (buscode == BUSOP_RD_FMV) || (buscode == BUSOP_WR_FMV) ||
                         (buscode == BUSOP_WR_FST) ||
                         (buscode == BUSOP_RD_SCD);
    // bit44: JPEREQ with jump offset (coprocessor jump, always taken)
    ucode_predecode[7] = (aluop == ALUJMP_JPEREQ) && (alusrc != 6'h3F);
    // bit45: IO-capable read buscode (issues an IO read when seg_sel == SEG_IO)
    ucode_predecode[8] = (buscode == BUSOP_RD_BW) ||
                         (buscode == BUSOP_RD_WORD) ||
                         (buscode == BUSOP_RD);
    // bit46: IO-capable write buscode (issues an IO write when seg_sel == SEG_IO)
    ucode_predecode[9] = (buscode == BUSOP_WR_WORD) ||
                         (buscode == BUSOP_WR) ||
                         (buscode == BUSOP_WR_OPR_WORD) ||
                         (buscode == BUSOP_WR_OPR);
    // bit47: IACK bus cycle
    ucode_predecode[10] = (buscode == BUSOP_IACK);
    // bit48: pure DLY — waits for the bus but issues no request itself
    //        (optimistic-read grace may release this uop one cycle early)
    ucode_predecode[11] = (subcode == 2'b00) && !mem_busop && (buscode != BUSOP_IACK);
    // bit49: RPT (repeat) opcode
    ucode_predecode[12] = (w[10:8] == 3'b110);
    // bit50: WIO — wait for interrupt/IO (RPT opcode with WIO subcode)
    ucode_predecode[13] = (w[10:8] == 3'b110) && (subcode == 2'b10);
endfunction

// Dedicated copy of bits 47:39 for the paging request cone. Keeping these
// controls beside q avoids routing the wide, high-fanout ucode bus into TLB
// finalization and request selection.
function automatic [8:0] mem_ctrl_predecode(input [36:0] w);
    logic [13:0] p;
    begin
        p = ucode_predecode(w);
        mem_ctrl_predecode = p[10:2];
    end
endfunction

// Compact registered controls for architectural IND updates. The address
// unit needs only an operation class, one source qualifier, one destination
// class, and STSSAF; keep the raw source/destination/ALU/bus fields out of
// that high-fanout cone.
function automatic [8:0] ind_ctrl_predecode(input [36:0] w);
    logic [3:0] op;
    logic [2:0] dest_class;
    logic [5:0] buscode;
    logic [6:0] dest;
    begin
        buscode = w[5:0];
        dest = w[30:24];
        case (buscode)
            BUSOP_IND_PLUS_ALU: op = 4'd1;
            BUSOP_IND_ALU2:     op = 4'd2;
            BUSOP_IND_SRC,
            BUSOP_RD_FMV,
            BUSOP_WR_FMV,
            BUSOP_IND_FMV:      op = 4'd3;
            BUSOP_IND_PLUS,
            BUSOP_CW_PLUS,
            BUSOP_RD_SCD,
            BUSOP_WR_FST,
            BUSOP_WR_PLUS:      op = 4'd4;
            BUSOP_IN_PLUS_D,
            BUSOP_WR_STEP,
            BUSOP_RD_STEP:      op = 4'd5;
            BUSOP_LAR:          op = 4'd6;
            BUSOP_LLIM:         op = 4'd7;
            BUSOP_LBAS:         op = 4'd8;
            BUSOP_LPCR:         op = 4'd9;
            default:            op = 4'd0;
        endcase
        if (dest == DEST_DESSTK)
            dest_class = 3'd1;
        else if (dest == DEST_DESCOD)
            dest_class = 3'd2;
        else if ((dest == DEST_DES_ES) || (dest == DEST_DES_OS) ||
                 (dest == DEST_DES_SR))
            dest_class = 3'd3;
        else if (dest == DEST_PFERRC)
            dest_class = 3'd4;
        else if (dest == DEST_LATTTF)
            dest_class = 3'd5;
        else if (dest == DEST_PDBR)
            dest_class = 3'd6;
        else if (dest == DEST_IRF)                      // P2i Lab (lbdrs, z486.sv): MOV r32,DRn's readback; the address unit has no class 7: as class 0
            dest_class = 3'd7;
        else
            dest_class = 3'd0;
        ind_ctrl_predecode = {(w[17:11] == ALUJMP_STSSAF), dest_class,
                              (w[23:18] == SRC_IRF2), op};
    end
endfunction

// P2i Lab (pbhold, timing only, both cores, 2026-12-28): THE SECOND PORT READS IN EVERY CLOCK, ITS WORD IS KEPT IN REGISTERS. Its enable came from the issue of the
// instruction in D2, the latest signal of the decode stage, and went to twenty memory blocks in three columns of the chip (13.7 ns in one compile of 110 MHz).
// addr_b_ce now ends at one register: behind a load the memory's output is the word, afterwards the forty registers are. No cycle changes. Check "P2I PBHOLD"
// (simulation, below). +p2i_pbhold_break=1..2 (simulation only, broken versions for it).
wire [39:0] q_b_raw;                // the memory's second output, a new word in every clock
reg         addr_b_ld_r = 1'b0;     // the word that stands there now was asked for by a load
reg  [39:0] q_b_hold = 40'd0;
logic [1:0] pbhold_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_pbhold_break=%d", pbhold_break_sim)) pbhold_break_sim = 2'd0;
// synthesis translate_on
always_ff @(posedge clk) begin
    addr_b_ld_r <= addr_b_ce;
    if (addr_b_ld_r) q_b_hold <= q_b_raw;
end
wire [39:0] q_mem_b = ((addr_b_ld_r && (pbhold_break_sim != 2'd2)) || (pbhold_break_sim == 2'd1)) ? q_b_raw : q_b_hold;
`ifdef Z486_USE_ALTERA_UCODE_ROM
wire [39:0] q_mem_a;

// Two read ports from one copy. Quartus maps it in the M10K's 4K x 2 mode:
// twenty blocks side by side, no output mux, for any depth up to 4,096.
// P2i Lab (romhalf, timing only, both cores, 2026-12-24): THE BLOCKS IN TWO GROUPS. Twenty blocks in three columns of the chip took their address from
// one gate for each of its bits: 1.7 to 2.0 ns of wire at the end of the longest paths of every compile, wherever the fitter put that gate. The word's bits
// 17:0 (bus code, operation, ALU operation) and 39:18 (source, destination, ALU source, kind) are now two memories, each with addresses of its own from
// the same function (microsequencer.sv, decoder.sv). Both hold the whole file; the outputs that nobody reads are left out with their blocks.
// Check "P2I ROMHALF" (simulation): both groups are asked for the same word in every clock in which they load.
wire [39:0] q_lo_a, q_lo_b, q_hi_a, q_hi_b;
assign q_mem_a = {q_hi_a[39:18], q_lo_a[17:0]};
assign q_b_raw = {q_hi_b[39:18], q_lo_b[17:0]};
altsyncram #(
    .operation_mode("BIDIR_DUAL_PORT"),
    .width_a(40),
    .widthad_a(12),
    .numwords_a(UCODE_ROM_DEPTH),
    .width_b(40),
    .widthad_b(12),
    .numwords_b(UCODE_ROM_DEPTH),
    .outdata_reg_a("UNREGISTERED"),
    .outdata_reg_b("UNREGISTERED"),
    .address_reg_b("CLOCK1"),
    .indata_reg_b("CLOCK1"),
    .wrcontrol_wraddress_reg_b("CLOCK1"),
    .address_aclr_a("NONE"),
    .address_aclr_b("NONE"),
    .outdata_aclr_a("NONE"),
    .outdata_aclr_b("NONE"),
    .read_during_write_mode_mixed_ports("DONT_CARE"),
    .power_up_uninitialized("FALSE"),
    .init_file("ucode.mif"),
    .ram_block_type("M10K"),
    .intended_device_family("Cyclone V"),
    .lpm_type("altsyncram")
) ucrom_lo (
    .address_a(addr),
    .address_b(addr_b),
    .clock0(clk),
    .clock1(clk),
    .clocken0(addr_ce),
    .clocken1(1'b1),                                    // P2i Lab (pbhold)
    .data_a(40'd0),
    .data_b(40'd0),
    .wren_a(1'b0),
    .wren_b(1'b0),
    .q_a(q_lo_a),
    .q_b(q_lo_b),
    .aclr0(1'b0),
    .aclr1(1'b0),
    .addressstall_a(1'b0),
    .addressstall_b(1'b0),
    .clocken2(1'b1),
    .clocken3(1'b1),
    .rden_a(1'b1),
    .rden_b(1'b1),
    .byteena_a(1'b1),
    .byteena_b(1'b1),
    .eccstatus()
);
altsyncram #(
    .operation_mode("BIDIR_DUAL_PORT"),
    .width_a(40),
    .widthad_a(12),
    .numwords_a(UCODE_ROM_DEPTH),
    .width_b(40),
    .widthad_b(12),
    .numwords_b(UCODE_ROM_DEPTH),
    .outdata_reg_a("UNREGISTERED"),
    .outdata_reg_b("UNREGISTERED"),
    .address_reg_b("CLOCK1"),
    .indata_reg_b("CLOCK1"),
    .wrcontrol_wraddress_reg_b("CLOCK1"),
    .address_aclr_a("NONE"),
    .address_aclr_b("NONE"),
    .outdata_aclr_a("NONE"),
    .outdata_aclr_b("NONE"),
    .read_during_write_mode_mixed_ports("DONT_CARE"),
    .power_up_uninitialized("FALSE"),
    .init_file("ucode.mif"),
    .ram_block_type("M10K"),
    .intended_device_family("Cyclone V"),
    .lpm_type("altsyncram")
) ucrom_hi (
    .address_a(addr_h),
    .address_b(addr_bh),
    .clock0(clk),
    .clock1(clk),
    .clocken0(addr_ce),
    .clocken1(1'b1),                                    // P2i Lab (pbhold)
    .data_a(40'd0),
    .data_b(40'd0),
    .wren_a(1'b0),
    .wren_b(1'b0),
    .q_a(q_hi_a),
    .q_b(q_hi_b),
    .aclr0(1'b0),
    .aclr1(1'b0),
    .addressstall_a(1'b0),
    .addressstall_b(1'b0),
    .clocken2(1'b1),
    .clocken3(1'b1),
    .rden_a(1'b1),
    .rden_b(1'b1),
    .byteena_a(1'b1),
    .byteena_b(1'b1),
    .eccstatus()
);
`else
`ifdef Z486_USE_LOGIC_UCODE_ROM
(* ramstyle = "logic" *) reg [39:0] microcode_rom [0:UCODE_ROM_DEPTH-1];
`else
`Z486_BLOCK_RAM reg [39:0] microcode_rom [0:UCODE_ROM_DEPTH-1];
`endif
reg [39:0] q_mem_a;
reg [39:0] q_mem_b_rd;                                  // P2i Lab (pbhold)
assign q_b_raw = q_mem_b_rd;

initial begin
    $readmemh(INIT_HEX, microcode_rom);
    // synthesis translate_off
    for (int k = 0; k < UCODE_ROM_DEPTH; k++)                                           // P2i Lab (ivsrc)
        if ((^microcode_rom[k][36:0] !== 1'bx) && !ivs_known(microcode_rom[k][36:0]))
            $fatal(1, "P2I IVSRC MISMATCH: word %03x adds a source to IND that its operands do not have (source %02x, ALU source %02x)", k,
                   microcode_rom[k][23:18], microcode_rom[k][36:31]);
    for (int k = 0; k < UCODE_ROM_DEPTH; k++)                                           // P2i Lab (segsrc, extdst)
        if ((^microcode_rom[k][36:0] !== 1'bx) && !wsrc_known(microcode_rom[k][36:0]))
            $fatal(1, "P2I SEGSRC MISMATCH: word %03x writes a descriptor, CR0 or LDTR from a source that it was not known to read (%02x, ALU source %02x)", k,
                   microcode_rom[k][23:18], microcode_rom[k][36:31]);
    // synthesis translate_on
end

always_ff @(posedge clk) begin
    if (addr_ce) begin                                  // P2i Lab (romhalf)
        q_mem_a[17:0]  <= microcode_rom[addr][17:0];
        q_mem_a[39:18] <= microcode_rom[addr_h][39:18];
    end
    q_mem_b_rd[17:0]  <= microcode_rom[addr_b][17:0];     // P2i Lab (pbhold): in every clock
    q_mem_b_rd[39:18] <= microcode_rom[addr_bh][39:18];
end
// synthesis translate_off
reg  [39:0] p2i_pb_old;                                 // P2i Lab (pbhold): the output of a memory that loads only with the enable
reg         p2i_pb_any = 1'b0;
longint     p2i_pb_n [0:2] = '{default: 0};
always_ff @(posedge clk) if (addr_b_ce) begin
    p2i_pb_old <= {microcode_rom[addr_bh][39:18], microcode_rom[addr_b][17:0]};
    p2i_pb_any <= 1'b1;
end
always @(posedge clk) if (p2i_pb_any) begin
    if (q_ce && q_sel_b) p2i_pb_n[addr_b_ld_r ? 0 : 1] <= p2i_pb_n[addr_b_ld_r ? 0 : 1] + 1;
    if (!addr_b_ld_r && (q_b_raw !== p2i_pb_old)) p2i_pb_n[2] <= p2i_pb_n[2] + 1;
    if ((^p2i_pb_old !== 1'bx) && (q_mem_b !== p2i_pb_old))
        $fatal(1, "P2I PBHOLD MISMATCH: the word of the instruction in D2 is %h, it was %h (loaded at the last edge %b)", q_mem_b, p2i_pb_old, addr_b_ld_r);
end
final $display("[ucode_rom] pbhold coverage: first words from the memory %0d, from the kept word %0d, clocks in which the memory shows another word %0d", p2i_pb_n[0], p2i_pb_n[1], p2i_pb_n[2]);
always @(posedge clk)
    if ((addr_ce && (^addr !== 1'bx) && (addr !== addr_h)) || (addr_b_ce && (^addr_b !== 1'bx) && (addr_b !== addr_bh)))
        $fatal(1, "P2I ROMHALF MISMATCH: the two groups of blocks at %03x and %03x (port A, loads %b), %03x and %03x (port B, loads %b)", addr, addr_h,
               addr_ce, addr_b, addr_bh, addr_b_ce);
// synthesis translate_on
`endif

// P2i Lab (segpre, timing only, 2026-12-17): the segment that the word selects, and the two segment commands that read a
// descriptor, decoded from the memory's output beside the word: {DESCSW, UPDATE_SEG, the register named by COUNTR (DEST_IRF), by
// the instruction's segment field, by its address, the target itself (zero when one of those three gives it)}. z486.sv took them
// from the word's bus code and destination: five LUTs in front of the descriptor registers' read, the limit and IND.
// P2i Lab (srcsel, timing only, 2026-12-17): {OPR_R, the two registers that the instruction names (DSTREG, SRCREG), the multiplier's and
// divider's result, a register that the word names itself, this one by COUNTR, AH or (E)DX, a double word whatever the size}
function automatic [7:0] src_pre_predecode(input [5:0] s);
    logic own;
    begin
        own = (s == SRC_EAX) || (s == SRC_ECX) || (s == SRC_EDX) || (s == SRC_EBX) || (s == SRC_ESP) || (s == SRC_EBP) || (s == SRC_ESI) ||
              (s == SRC_EDI) || (s == SRC_eCX) || (s == SRC_eAX_AL) || (s == SRC_eDX_AH) || (s == SRC_IRF);
        src_pre_predecode = {s == SRC_OPR_R, s == SRC_DSTREG, s == SRC_SRCREG, s == SRC_MDTMP, own, s == SRC_IRF, s == SRC_eDX_AH,
                             (s[5:3] == 3'd0) || (s == SRC_eCX)};
    end
endfunction
// P2i Lab (shalu, timing only, 2026-12-17): the shifter's ALU operand that is no register of the instruction: {the constants by the
// groups of their bits: 31-20, 19-16, 14, (15, 13-9), 8-3, 2, 1, 0; the immediate, TMPD, TMPC, TMPB}
function automatic [11:0] shift_alu_oh_predecode(input [5:0] s);
    logic m16, c1ff, c7, c3;
    begin
        m16  = (s == ALUSRC_MASK16);
        c1ff = (s == ALUSRC_CONST_1FF) || m16;
        c7   = (s == ALUSRC_CONST_7) || c1ff;
        c3   = (s == ALUSRC_CONST_3) || c7;
        shift_alu_oh_predecode = {s == ALUSRC_CONST_FFFF0000, (s == ALUSRC_CONST_F0000) || (s == ALUSRC_CONST_FFFF0000),
                                  (s == ALUSRC_CONST_4000) || m16, m16, c1ff, c7, c3, (s == ALUSRC_CONST_1) || c3,
                                  s == ALUSRC_IMM, s == ALUSRC_TMPD, s == ALUSRC_TMPC, s == ALUSRC_TMPB};
    end
endfunction
// P2i Lab (segcmd, timing only, 2026-12-17): the word's write of a descriptor, one bit for each command: {SBRM, SAR, SLIM (not a table's),
// SDEH, SDES, SDEL}. Its bus code and destination, then the command's number, stood in front of the descriptor registers'
// enables. z486.sv adds what is no part of the word (uc_seg_go).
function automatic [5:0] seg_wc_predecode(input [36:0] w);
    seg_wc_predecode = {w[5:0] == BUSOP_SBRM, w[5:0] == BUSOP_SAR, (w[5:0] == BUSOP_SLIM) && (w[30:24] != DEST_DESPTR),
                        w[5:0] == BUSOP_SDEH, w[5:0] == BUSOP_SDES, w[5:0] == BUSOP_SDEL} & {6{w[30:24] != DEST_DESCSW}};
endfunction
// P2i Lab (xdpre, timing only, 2026-12-17): which of the eight descriptor registers the word reads, for the segment that it selects
// (UPDATE_SEG), the new stack's (DESCSW), the stack's (STSSAF) or a readback (LAR, LLIM, LBAS), as far as the word says it:
// {STSSAF and no other selection, the register that COUNTR names, the one of the instruction's address, the word's own register}.
// The own register (3 bits) is 0 when one of the two others gives it, CS for DESCSW (the new stack's descriptor is there), SS for
// STSSAF, LDT's (7) for a target that has none. No word that reads a descriptor takes the instruction's segment field's.
function automatic [5:0] xd_pre_predecode(input [36:0] w);
    logic [8:0] sp;
    logic       sts;
    begin
        sp  = seg_pre_predecode(w);                                                     // {DESCSW, UPDATE_SEG, irf, sr, mrm, target}
        sts = (w[17:11] == ALUJMP_STSSAF) && !sp[7] && !sp[8];
        xd_pre_predecode = {sts, sp[6] && !sts && !sp[8], sp[4] && !sts && !sp[8],
                            sp[8] ? 3'd1 : sts ? 3'd2 : (sp[6] || sp[4]) ? 3'd0 :
                            (sp[3:0] <= SEG_GS) ? sp[2:0] : (sp[3:0] == SEG_TR) ? 3'd6 : 3'd7};
    end
endfunction
function automatic [8:0] seg_pre_predecode(input [36:0] w);
    logic [6:0] dest;
    logic [5:0] buscode;
    logic       upd, mrm, sr, irf;
    logic [3:0] tgt;
    begin
        dest    = w[30:24];
        buscode = w[5:0];
        upd = (buscode == BUSOP_IND_PLUS_ALU) || (buscode == BUSOP_IND_ALU2) || (buscode == BUSOP_IND_SRC) ||
              (buscode == BUSOP_RD_FMV) || (buscode == BUSOP_WR_FMV) || (buscode == BUSOP_IND_FMV);
        mrm = upd && ((dest == DEST_DES_OS) || (dest == DEST_DES_SR));
        sr  = !mrm && ((dest == DEST_SEGREG) || (dest == DEST_DES_SR));
        irf = (dest == DEST_IRF);
        tgt = (mrm || sr || irf) ? 4'd0 : resolve_seg_target(dest, 3'd0, 6'd0);
        seg_pre_predecode = {dest == DEST_DESCSW, upd && (dest != DEST_DESCSW), irf, sr, mrm, tgt};
    end
endfunction
// P2i Lab (effpre, timing only, 2026-12-22): what the word says of the address size of the segment that it selects (UPDATE_SEG): {the stack
// (DEST_DESSTK), a descriptor table or the I/O space (32 bits), a segment selected at all}.
function automatic [2:0] em_pre_predecode(input [36:0] w);
    logic [8:0] sp;
    begin
        sp = seg_pre_predecode(w);                                                      // {DESCSW, UPDATE_SEG, irf, sr, mrm, target}
        em_pre_predecode = {sp[7] && (w[30:24] == DEST_DESSTK),
                            sp[7] && (sp[6:4] == 3'd0) && ((sp[3:0] == SEG_IDT) || (sp[3:0] == SEG_GDT) || (sp[3:0] == SEG_IO)), sp[7]};
    end
endfunction
// P2i Lab (xwpre, timing only, both cores, 2026-12-24): WHAT A WORD IS TO THE X87 AND TO THE SEGMENT CHECK, decoded with the word. The seven bits of
// its destination were compared behind the register of the word, whose bits have 110 readers all over the chip: a gate and two long ways in front of the
// x87's operand request and its store's wait, and with them of the fault (z486.sv, gpflat) and of the stall. In registers of their own:
//   {it writes or checks the right to, REP MOVS's write or REP STOS's (fst), a bus operation that the segment check looks at by itself, the x87's LDCW, STATUS, STORE2, STORE,
//    LOAD3, LOAD2 word}
// Check "P2I XWPRE" (simulation, below): the decode of the word in execution, in every clock. +p2i_xwpre_break=N (simulation only, broken versions for
// it): 1, the third word of an m80 load counts as the second too; 2, a write of OPR_R is not checked; 3, REP MOVS's write is none.
function automatic [8:0] xw_predecode(input [36:0] w);
    logic [8:0] mc;
    begin
        mc = mem_ctrl_predecode(w);
        xw_predecode = {mc[1] || (mc[2] && !w[2]), (w[5:0] == BUSOP_WR_FMV) || (w[5:0] == BUSOP_WR_FST), mc[0] && (w[5:0] != BUSOP_RD_D), w[30:24] == DEST_USTEP_X87_LDCW, w[30:24] == DEST_USTEP_X87_STATUS,
                        w[30:24] == DEST_USTEP_X87_STORE2, w[30:24] == DEST_USTEP_X87_STORE, w[30:24] == DEST_USTEP_X87_LOAD3, w[30:24] == DEST_USTEP_X87_LOAD2};
    end
endfunction
logic [1:0] xwpre_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_xwpre_break=%d", xwpre_break_sim)) xwpre_break_sim = 2'd0;
// synthesis translate_on
// P2i Lab (segwt, gpdst, timing only, 2026-12-24): WHAT THE WORD WRITES, for the writes themselves.
// [14:11] a general register: {the registers' own ALU writes it (USTEP_ALU), it takes the word's value, one byte (AL, AH), of the operand's size}.
// [10:0] a descriptor register: {the one of the load in progress (SDES, SDEL, and a target that names none), the one that COUNTR names, the one of the
// instruction's segment field, the word's own: a bit for each of ES to GS, TR and LDTR, several when it writes the six or the four at once}.
function automatic [14:0] wdst_predecode(input [36:0] w);
    logic [8:0] sp;
    logic [6:0] ds;
    logic       sx, nm, rg, by, os, al;
    logic [7:0] own;
    begin
        sp  = seg_pre_predecode(w);                                                     // {DESCSW, UPDATE_SEG, irf, sr, mrm, target}
        ds  = w[30:24];
        sx  = (w[5:0] == BUSOP_SDES) || (w[5:0] == BUSOP_SDEL);
        nm  = sx || (sp[6:4] != 3'd0);
        own = (sp[3:0] == SEG_ALL) ? 8'h3F : (sp[3:0] == SEG_DSEGS) ? 8'h39 : (sp[3:0] == SEG_TR) ? 8'h40 : (sp[3:0] == SEG_LDT) ? 8'h80 :
              (sp[3:0] <= SEG_GS) ? (8'h01 << sp[2:0]) : 8'h00;
        al  = (ds == DEST_USTEP_ALU);
        by  = (ds == DEST_AL) || (ds == DEST_AH);
        os  = (ds == DEST_DSTREG) || (ds == DEST_SRCREG) || (ds == DEST_eAX_AL) || (ds == DEST_eDX_AH);
        rg  = by || os || (ds == DEST_EAX) || (ds == DEST_EDX) || (ds == DEST_ESP) || (ds == DEST_eSP) || (ds == DEST_EBP) || (ds == DEST_AX) ||
              (ds == DEST_BP) || (ds == DEST_eCX) || (ds == DEST_eSI) || (ds == DEST_eDI) || (ds == DEST_IRF) || (al && (w[17:11] == ALUJMP_PASS));
`ifdef P2I_CORE_FAST
        rg  = rg || (ds == DEST_ECX) || (ds == DEST_EBX);                               // P2i Lab (p5)
`endif
        wdst_predecode = {al, rg, by, os || al,
                          sx || (!nm && (sp[3:0] == SEG_NONE)), sp[6] && !sx, sp[5] && !sx, nm ? 8'h00 : own};
    end
endfunction
// synthesis translate_off
// P2i Lab (segsrc): the sources of the words that write a descriptor, for the whole microcode: SAR, SLIM, SDEH and a table's base or limit read one of
// ten, SDES and SDEL one of four; CR0's (extdst) one of the ten too, LDTR's the selector in work or OPR_R.
function automatic logic wsrc_known(input [36:0] w);
    logic [5:0] sr, al;
    logic       t10, wd, wx;
    begin
        sr  = w[23:18];
        al  = w[36:31];
        t10 = (sr == SRC_ZERO) || (sr == SRC_TMPB) || (sr == SRC_TMPC) || (sr == SRC_SIGMA) || (sr == SRC_TMPG) || (sr == SRC_TMPE) || (sr == SRC_COUNTR) ||
              (sr == SRC_MDTMP) || (sr == SRC_OPR_R) || (sr == SRC_NEG1);
        wd  = (w[5:0] == BUSOP_SAR) || (w[5:0] == BUSOP_SLIM) || (w[5:0] == BUSOP_SDEH) || ((w[5:0] == BUSOP_SBAS) && (w[30:24] == DEST_DESPTR)) ||
              (w[30:24] == DEST_CR0);
        wx  = (w[5:0] == BUSOP_SDES) || (w[5:0] == BUSOP_SDEL);
        wsrc_known = (!wd || t10) && (!wx || (al == ALUSRC_ZERO) || (al == ALUSRC_TMPB) || (al == ALUSRC_TMPC) || (al == ALUSRC_TMPD)) &&
                     ((w[30:24] != DEST_LDTR) || (sr == SRC_TMP_TR) || (sr == SRC_OPR_R));
    end
endfunction
// synthesis translate_on
// +p2i_segpre_break=N (simulation only, broken versions for the check "P2I SEGPRE" in z486.sv): 1, a word whose target is the
// address's segment takes DS; 2, no UPDATE_SEG for the words of REP MOVS's short loop.
logic [1:0] segpre_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_segpre_break=%d", segpre_break_sim)) segpre_break_sim = 2'd0;
// synthesis translate_on

// The executing word comes from port A, or from port B when the issuing
// instruction's first word was read ahead there. The select is registered, so
// the mux adds no late control to the ROM-output registers.
// P2i Lab (romsel, timing only, both cores, 2026-12-24): THE WORD'S OWN SELECT. Synthesis built this select once with the copies below, which stand by the data
// unit's registers: the port's choice, behind the next instruction's class and its successor's right to the slot, went there (3.3 ns) and back to the
// word (2.0). The word has its own gates now, and the number of the source register takes the port and COUNTR's register in one gate instead of two.
// Check "P2I ROMSEL" (below). +p2i_romsel_break (simulation only, a broken version for it): port A's word says whether COUNTR names the register.
`Z486_KEEP_NODE wire [39:0] q_mem = q_sel_b ? q_mem_b : q_mem_a;
logic romsel_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_romsel_break")) romsel_break_sim = 1'b1;
// synthesis translate_on
reg  [50:0] q_r;
// P2i Lab (timing study 8, ucpre): the x87 F8 predecode as a kept node, so that the late q_ce (the
// microsequencer's advance, through the dead-slot select) reaches q_fpu_f8_r through its enable or
// one LUT instead of being folded into the predecode's LUTs. Check UCPRE below.
// P2i Lab (f8sel, timing only, 2026-12-17): each port's word decoded, the port's select last: it comes with the issue.
`Z486_KEEP_NODE wire fpu_f8_a = fpu_f8_predecode(q_mem_a[36:0]);
`Z486_KEEP_NODE wire fpu_f8_b = fpu_f8_predecode(q_mem_b[36:0]);
logic f8sel_break_sim = 1'b0;            // +p2i_f8sel_break (simulation only, a broken version for the check UCPRE): the ports exchanged
// synthesis translate_off
initial if ($test$plusargs("p2i_f8sel_break")) f8sel_break_sim = 1'b1;
// synthesis translate_on
wire fpu_f8_next = (q_sel_b ^ f8sel_break_sim) ? fpu_f8_b : fpu_f8_a;
// P2i Lab (eipword, timing only, both cores, 2026-12-25): WHETHER THE WORD WRITES EIP BY ITS OPERAND'S SIZE (DEST_eIP) comes from the ROM, as f8sel's. An instruction that issues beside such a word starts at the
// word's value, not at EIP: the compare of the word's 7 bits, made on the way from the ROM's register to that choice (2.1 ns, two gates), stood in front of the choice's 78 readers and of the code limit's
// check behind them (-4.96 ns at 110 MHz). Check "P2I EIPWORD" (below) and "P2I ISTART" (z486.sv). +p2i_eipword_break (simulation only, a broken version for them): the ports exchanged.
logic eipword_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_eipword_break")) eipword_break_sim = 1'b1;
// synthesis translate_on
`Z486_KEEP_NODE wire eip_w_a = (q_mem_a[30:24] == DEST_eIP);
`Z486_KEEP_NODE wire eip_w_b = (q_mem_b[30:24] == DEST_eIP);
always_ff @(posedge clk)
    if (q_ce) q_eip_w_r <= (q_sel_b ^ eipword_break_sim) ? eip_w_b : eip_w_a;
assign q_eip_w = q_eip_w_r;
// synthesis translate_off
longint p2i_epw_n = 0;
always @(posedge clk) begin
    if ((^q[36:0] !== 1'bx) && (q_eip_w !== (q[30:24] == DEST_eIP)))
        $fatal(1, "P2I EIPWORD MISMATCH: beside the word, it writes EIP by its size %b, its decode %b (word %h)", q_eip_w, q[30:24] == DEST_eIP, q[36:0]);
    if (q_ce && q_eip_w) p2i_epw_n <= p2i_epw_n + 1;
end
final $display("[ucode_rom] eipword coverage: words that write EIP by their size %0d", p2i_epw_n);
// synthesis translate_on

// P2i Lab (predsel, timing only, 2026-12-17): the same for every register beside the word. The port's select comes with the issue
// of the next instruction, the latest signal of the decode stage, and the predecodes stood behind it: each port's word is decoded
// now, and the select comes last, one LUT in front of each register. Check "P2I PREDSEL" (simulation, below); +p2i_predsel_break
// (simulation only, a broken version for it): the ports exchanged.
localparam int PRED_W = 201;
// P2i Lab (dlm, timing only, 2026-12-20): an x87 instruction does not go direct in the clock in which the word in execution writes CR0.
// The compare of the word's 7 bits stood in front of the whole choice of the next instruction's path. It is made with the word.
// Check "P2I WRCR0" (z486.sv). +p2i_wrcr0_break (simulation only, a broken version for it): no word writes CR0.
`Z486_KEEP reg q_wr_cr0_r = 1'b0;
assign q_wr_cr0 = q_wr_cr0_r;
logic wrcr0_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_wrcr0_break")) wrcr0_break_sim = 1'b1;
// synthesis translate_on
function automatic [PRED_W-1:0] word_predecode(input [36:0] w);
    word_predecode = {wdst_predecode(w),                                                                           // [200:186] (segwt, gpdst)
                      xw_predecode(w),                                                                             // [185:177] (xwpre)
                      ivs_predecode(w),                                                                            // [176:145] (ivsrc)
                      (w[36:31] == ALUSRC_DSTREG) || (w[36:31] == ALUSRC_SRCREG),                                   // [144] (shplain)
                      em_pre_predecode(w),                                                                         // [143:141] (effpre)
                      src_tn_predecode(w[23:18]),                                                                  // [140:113] (srcoh)
                      w[30:24] == DEST_CR0,                                                                        // [112] (dlm)
                      xd_pre_predecode(w),                                                                         // [111:106] (xdpre)
                      seg_wc_predecode(w),                                                                         // [105:100] (segcmd)
                      shift_alu_oh_predecode(w[36:31]),                                                            // [99:88] (shalu)
                      src_pre_predecode(w[23:18]),                                                                 // [87:80] (srcsel)
                      ucode_predecode(w),                                                                          // [79:66]
                      shift_source_predecode(w[23:18]), shift_src_oh_predecode(w[23:18], w[17:11]),                // [65:62] [61:53]
                      shift2_source_predecode(w[23:18]), w[17:11] == ALUJMP_SHIFT2,                                // [52:51] [50]
                      (w[17:11] == ALUJMP_SHIFT2) ||
                          ((w[17:11] == ALUJMP_SHIFT) && (shift_source_predecode(w[23:18]) == 4'd3)),              // [49]
                      4'(shift_pre_predecode(w[23:18], w[17:11], w[36:31])), shift_uc_carry_predecode(w),          // [48:45] [44]
                      shift_sigma_predecode(w[17:11]), alu_op_predecode(w[17:11]),                                 // [43:42] [41:35]
                      dly_source_predecode(w[23:18]), mem_ctrl_predecode(w), ind_ctrl_predecode(w),                // [34:32] [31:23] [22:14]
                      seg_pre_predecode(w),                                                                        // [13:5]
                      w[36:31] == ALUSRC_OPR_R, w[36:31] == ALUSRC_DSTREG, w[36:31] == ALUSRC_SRCREG,              // [4:2]
                      wr_sel_predecode(w)};                                                                        // [1:0]
endfunction
`Z486_KEEP_NODE wire [PRED_W-1:0] pred_a = word_predecode(q_mem_a[36:0]);
`Z486_KEEP_NODE wire [PRED_W-1:0] pred_b = word_predecode(q_mem_b[36:0]);
logic predsel_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_predsel_break")) predsel_break_sim = 1'b1;
// synthesis translate_on
wire [PRED_W-1:0] pred_n = (q_sel_b ^ predsel_break_sim) ? pred_b : pred_a;
// synthesis translate_off
always @(posedge clk)
    if (q_ce && (^q_mem[36:0] !== 1'bx) && (pred_n !== word_predecode(q_mem[36:0])))
        $fatal(1, "P2I PREDSEL MISMATCH: %h, the decode of the selected word (port %0d) %h", pred_n, q_sel_b, word_predecode(q_mem[36:0]));
// synthesis translate_on

// P2i Lab (srcix, timing only, both cores, 2026-12-25): THE PORT ALONE IN THE LAST GATE. Written as one choice, it became two gates: the port (pb_slot: 237 readers, the latest) chose pred_n[82] halfway, and that
// the number: -4.84 ns at 110 MHz. Each port's number is a node of its own now. The same function: check "P2I ROMSEL" (below) with its broken version +p2i_romsel_break.
`Z486_KEEP_NODE wire [2:0] src_ix_a   = pred_a[82] ? irf_ix : q_mem_a[20:18];
`Z486_KEEP_NODE wire [2:0] src_ix_b   = (romsel_break_sim ? pred_a[82] : pred_b[82]) ? irf_ix : q_mem_b[20:18];
`Z486_KEEP_NODE wire [2:0] src_ix_d   = (q_sel_b ^ predsel_break_sim) ? src_ix_b : src_ix_a;                            // P2i Lab (srccpy, romsel)
`Z486_KEEP_NODE wire [2:0] alu_ix_n   = (q_sel_b ^ predsel_break_sim) ? q_mem_b[33:31] : q_mem_a[33:31];                    // P2i Lab (alucpy)
`Z486_KEEP_NODE wire [5:0] alu_tree_n = (q_sel_b ^ predsel_break_sim) ? q_mem_b[36:31] : q_mem_a[36:31];
always_ff @(posedge clk) begin
    if (q_ce) begin
        q_src_ix_r <= src_ix_d;                              // P2i Lab (srccpy; irfix: pred_n[82], the source is the register that COUNTR names)
        q_src_tree_r <= pred_n[140:113];                     // P2i Lab (srcoh)
        q_alu_ix_r   <= alu_ix_n;                            // P2i Lab (alucpy)
        q_alu_tree_r <= alu_tree_n;
        q_r <= {pred_n[79:66], q_mem[36:0]};
        q_shift_source_r <= q_mem[23:18];
        q_shift_alu_src_r <= q_mem[36:31];
        q_shift_aluop_r <= q_mem[17:11];
        {q_shift_source_class_r, q_shift_src_oh_r, q_shift2_source_r, q_is_shift2_r, q_shift_captured_r, q_shift_pre_r[3:0],
         q_shift_uc_carry_r, q_shift_sigma_sel_r, q_alu_op_sel_r, q_dly_source_r, q_mem_ctrl_r, q_ind_ctrl_r, q_seg_pre_r,
         q_alu_src_pre_r, q_wr_sel_r} <= pred_n[65:0];
        q_src_pre_r <= pred_n[87:80];           // P2i Lab (srcsel)
        q_shift_alu_oh_r <= pred_n[99:88];      // P2i Lab (shalu)
        q_seg_wc_r <= pred_n[105:100];          // P2i Lab (segcmd)
        q_xd_pre_r <= pred_n[111:106];          // P2i Lab (xdpre)
        q_em_pre_r <= pred_n[143:141];          // P2i Lab (effpre)
        q_shift_pre_r[4] <= pred_n[144];        // P2i Lab (shplain)
        q_ivs_r <= pred_n[176:145];             // P2i Lab (ivsrc)
        q_wr_cr0_r <= pred_n[112] && !wrcr0_break_sim;          // (dlm)
        // synthesis translate_off
        if ((segpre_break_sim == 2'd1) && (q_mem[30:24] == DEST_DES_OS))
            q_seg_pre_r <= seg_pre_predecode(q_mem[36:0]) & 9'h1EF | 9'h003;
        if ((segpre_break_sim == 2'd2) && (q_mem[5:0] == BUSOP_WR_FMV))
            q_seg_pre_r <= seg_pre_predecode(q_mem[36:0]) & 9'h17F;
        // synthesis translate_on
        q_fpu_f8_r <= fpu_f8_next;              // P2i Lab (ucpre)
        q_wdst_r <= pred_n[200:186];             // P2i Lab (segwt, gpdst)
        q_xw_r <= pred_n[185:177];              // P2i Lab (xwpre)
        // synthesis translate_off
        if ((xwpre_break_sim == 2'd1) && pred_n[178]) q_xw_r[0] <= 1'b1;
        if ((xwpre_break_sim == 2'd2) && (q_mem[5:0] == BUSOP_WR_OPR)) q_xw_r[6] <= 1'b0;
        if (xwpre_break_sim == 2'd3) q_xw_r[7] <= 1'b0;
        // synthesis translate_on
    end
end

assign q = q_r;
assign q_early = {q_sel_b ? pred_b[79:66] : pred_a[79:66], q_mem[36:0]};                 // (predsel)
// P2i Lab: each port's word with the same predecode, so that a consumer of q_early can decode
// both ports and select with q_sel_b after the decode: q_early == (q_sel_b ? q_early_b : q_early_a).
assign q_early_a = {pred_a[79:66], q_mem_a[36:0]};
assign q_early_b = {pred_b[79:66], q_mem_b[36:0]};
assign q_kind_early = q_mem_a[39:37];
assign q_kind_b = q_mem_b[39:37];

assign q_shift_source = q_shift_source_r;
assign q_shift_source_class = q_shift_source_class_r;
assign q_shift_src_oh = q_shift_src_oh_r;
assign q_shift2_source = q_shift2_source_r;
assign q_is_shift2 = q_is_shift2_r;
assign q_shift_captured = q_shift_captured_r;
assign q_shift_pre = q_shift_pre_r;
assign q_shift_uc_carry = q_shift_uc_carry_r;
assign q_shift_alu_src = q_shift_alu_src_r;
assign q_shift_alu_oh = q_shift_alu_oh_r;
assign q_shift_aluop = q_shift_aluop_r;
assign q_shift_sigma_sel = q_shift_sigma_sel_r;
assign q_alu_op_sel = q_alu_op_sel_r;
assign q_dly_source = q_dly_source_r;
assign q_mem_ctrl = q_mem_ctrl_r;
assign q_ind_ctrl = q_ind_ctrl_r;
assign q_seg_pre = q_seg_pre_r;
assign q_seg_wc = q_seg_wc_r;
assign q_xd_pre = q_xd_pre_r;
assign q_em_pre = q_em_pre_r;
assign q_alu_src_pre = q_alu_src_pre_r;
assign q_src_pre = q_src_pre_r;
assign q_src_ix = q_src_ix_r;
assign q_src_tree = q_src_tree_r;
assign q_alu_ix = q_alu_ix_r;
assign q_alu_tree = q_alu_tree_r;
assign q_wr_sel = q_wr_sel_r;
assign q_wdst = q_wdst_r;
assign q_xw = q_xw_r;
assign q_ivs = q_ivs_r;
assign q_fpu_f8 = q_fpu_f8_r;

// synthesis translate_off
always_ff @(posedge clk)
    if ((^q[36:0] !== 1'bx) &&
        (q_ind_ctrl !== ind_ctrl_predecode(q[36:0])))
        $fatal(1, "IND CONTROL PREDECODE MISMATCH");
always_ff @(posedge clk)                                                                // P2i Lab (ivsrc)
    if ((^q[36:0] !== 1'bx) && (q_ivs !== ivs_predecode(q[36:0])))
        $fatal(1, "P2I IVSRC MISMATCH: the picks beside the word %08x, its decode %08x (word %h)", q_ivs, ivs_predecode(q[36:0]), q[36:0]);
always_ff @(posedge clk)
    if ((^q[36:0] !== 1'bx) &&
        (q_shift_sigma_sel !== shift_sigma_predecode(q[17:11])))
        $fatal(1, "SHIFT SIGMA PREDECODE MISMATCH");
longint p2i_xw_n [0:7] = '{default: 0};                                                 // P2i Lab (xwpre)
always_ff @(posedge clk) begin
    if ((^q[36:0] !== 1'bx) && (q_xw !== xw_predecode(q[36:0])))
        $fatal(1, "P2I XWPRE MISMATCH: beside the word %b, its decode %b (word %h)", q_xw, xw_predecode(q[36:0]), q[36:0]);
    for (int k = 0; k < 8; k++) if (q_xw[k] && q_ce) p2i_xw_n[k] <= p2i_xw_n[k] + 1;
end
final $display("[ucode_rom] xwpre coverage: words with a check of their own %0d, REP MOVS writes %0d, x87 LOAD2 %0d LOAD3 %0d STORE %0d STORE2 %0d STATUS %0d LDCW %0d",
               p2i_xw_n[6], p2i_xw_n[7], p2i_xw_n[0], p2i_xw_n[1], p2i_xw_n[2], p2i_xw_n[3], p2i_xw_n[4], p2i_xw_n[5]);
longint p2i_rsl_n = 0;                                                                  // P2i Lab (romsel)
always_ff @(posedge clk) if (q_ce && (^q_mem[36:0] !== 1'bx)) begin
    if (src_ix_d !== (pred_n[82] ? irf_ix : q_mem[20:18]))
        $fatal(1, "P2I ROMSEL MISMATCH: the next word's source register %0d, before %0d (port %b, by COUNTR %b)", src_ix_d, pred_n[82] ? irf_ix : q_mem[20:18],
               q_sel_b, pred_n[82]);
    if (q_sel_b && (pred_a[82] != pred_b[82])) p2i_rsl_n <= p2i_rsl_n + 1;
end
final $display("[ucode_rom] romsel coverage: first words beside a word of the other port with COUNTR's register %0d", p2i_rsl_n);
always_ff @(posedge clk)                                                                // P2i Lab (segwt, gpdst)
    if ((^q[36:0] !== 1'bx) && (q_wdst !== wdst_predecode(q[36:0])))
        $fatal(1, "P2I SEGWT MISMATCH: what the word writes, beside it %h, its decode %h (word %h)", q_wdst, wdst_predecode(q[36:0]), q[36:0]);
// P2i Lab: UCPRE check (ucpre): the F8 predecode register is the predecode of the registered word.
always_ff @(posedge clk)
    if ((^q[36:0] !== 1'bx) && (q_fpu_f8 !== fpu_f8_predecode(q[36:0])))
        $fatal(1, "P2I UCPRE MISMATCH: q_fpu_f8 %b, predecode of q %b (q %h)", q_fpu_f8,
               fpu_f8_predecode(q[36:0]), q[36:0]);
always_ff @(posedge clk)
    if ((^q[36:0] !== 1'bx) &&
        (q_alu_op_sel !== alu_op_predecode(q[17:11])))
        $fatal(1, "ALU OP PREDECODE MISMATCH: %h vs %h (field %h)", q_alu_op_sel, alu_op_predecode(q[17:11]), q[17:11]);
// synthesis translate_on

endmodule
