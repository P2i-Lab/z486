//
// x87 Control (fpu64)
// The P2i Lab x87 FPU (fpu_core) behind the stream interface of x87_control
//
// A drop-in replacement of x87/x87_control.sv: same module name, same ports, same protocol
// towards x87_bridge and x87_unit. The numeric core is fpu_core (fpu_core.v, fpu_arith.v,
// fpu_decode.v): the complete 486 x87 instruction set with the 64-bit significand of a real
// x87, checked instruction by instruction against a real x87 and with Berkeley TestFloat.
//
// What this module does:
//   - commands: an ESC opcode (FOP) goes to fpu_core when it is idle; a direct m32 command
//     (FOP and operand together) waits in a one-entry queue, ahead of later bridge commands;
//     its operand (m32, m64, m80, the FLDCW word) goes to fpu_core with the command (R15);
//     the same image command sent again before its first operand word (the 80386 replays an
//     ESC instruction after an interrupt) is accepted and ignored; a command that arrives
//     while a data operand is still expected (the 80386 took a fault or an interrupt while it
//     read the operand, and runs the instruction again or another one) makes fpu_core drop
//     that operand with nothing changed, then is taken;
//   - operands in: the CPU sends whole words or double words in the low byte lanes (double
//     words, or words from 16-bit code and the tail of an m80); fpu_core takes double words
//     (a word for m16 and for the tail of an m80), so two words are paired when needed;
//   - results out: fpu_core produces double words (a word for m16 and the tail of an m80);
//     the CPU reads each entry in one or two requests, by its byte enables;
//   - images: FLDENV / FNSTENV are seven entries (control, status and tag word, then four
//     pointer slots: the 80386 keeps the instruction and operand pointers and supplies or
//     discards them), FRSTOR / FNSAVE add the eight registers as twenty double words;
//     fpu_core runs them in its 32-bit format, one double word per entry;
//   - FNSTSW (AX and m16) and FNSTCW are read by the CPU from the command port (f8): the
//     status or the control word of fpu_core, read when the CPU asks; the word that fpu_core
//     would hand over for the m16 forms is dropped;
//   - BUSY# while fpu_core works (not while it waits for an operand or holds a result),
//     PEREQ from the acceptance of a command to its end and two cycles after each transfer
//     (the coprocessor-wait microcode leaves on PEREQ), ERROR# = fpu_core's ES.
//   - 486 durations (t_rate, from the pacer pace486): fpu_core lasts each instruction its
//     Intel486 clock count; t_hold tells the CPU to wait (the part of the instruction that a
//     486 does not overlap with integer instructions), t_wait that a command waits for the
//     FPU busy with an older instruction.
//   - a store stopped by an unmasked exception (fpu_core st_skip) writes nothing: a data
//     store raises PEREQ only when its result is there (the 80386 store routine waits for
//     PEREQ at 568, then skips the transfer if PEREQ is low again at 56A); a stopped store
//     answers with a PEREQ of two cycles and hands nothing to the CPU. The direct m32 store
//     of x87_unit reads the data port without PEREQ: it is taken only with every exception
//     masked (queue_safe), which also falls while an instruction that loads the control word
//     is in flight.
//   - the direct stores of x87_unit (P2i Lab): the command comes through the direct queue at
//     the issue of the instruction, before the CPU has checked the destination (direct_spec);
//     fpu_core converts but holds its write-back until spec_go; spec_drop (the check faulted)
//     takes the command out of the queue, or out of the FPU with nothing changed. The result
//     double words are taken with st_take, with no port cycle.
//
module x87_control (
    input  logic        clk,                    // Core/system clock.
    input  logic        reset,                  // Synchronous active-high reset.

    input  logic        cpu_abort,              // The CPU abandons the instruction in execution
                                                // (fault or interrupt taken).
    input  logic        cmd_drop,               // ...and its command still posted in the bridge is
                                                // dropped there: not taken in this cycle.
    input  logic        abort_nl,               // P2i Lab (poplim): cpu_abort without the segment's limit check,
    input  logic        abort_lim,              //   that check alone (both together are cpu_abort),
    input  logic        drop_nl,                //   cmd_drop without it,
    input  logic        spec_drop_nl,           //   and spec_drop.
    input  logic        cpu_ne,                 // P2i Lab (mfx): CR0.NE (an x87 error raises #MF).

    input  logic [16:0] t_rate,                 // 486 durations: half 486 clocks per cycle x 65536
    input  logic [24:0] t_credit,               // The pacer's credit.
    input  logic [2:0]  t_extra,                // Prefix and index clocks of the instruction.
    output logic [24:0] t_take,                 // Credit taken by the command (with t_take_v).
    output logic        t_take_v,
    output logic [24:0] t_over,                 // Overshoot of the release (with t_over_v).
    output logic        t_over_v,
    output logic [24:0] t_lim,                  // The credit kept at FWAIT / a status read,
    output logic        t_lim_grow,             //   and it grows in this cycle (fpu_core).
    output logic        t_ecross,               //   ...the duration ended in the cycle before.
    output logic        t_hold,                 // The CPU waits for the instruction.
    output logic        t_wait,                 // A command waits for the FPU, or is taken now.
    output logic        t_pend,                 // ...the same, also behind a late FPU.
    output logic        t_late,                 // The instruction runs beyond its 486 duration.

    input  logic        cmd_valid,              // CPU presents an x87 command.
    input  logic [10:0] cmd_fop,                // Encoded ESC opcode and ModR/M.
    output logic        cmd_ready,              // Core can accept cmd_fop now.

    input  logic        direct_m32_valid,       // Direct path posts a fault-checked m32 operand.
    input  logic [10:0] direct_m32_fop,         // Memory-form FOP for direct_m32_data.
    input  logic [31:0] direct_m32_data,        // Operand returned by demand memory.
    output logic        direct_m32_ready,       // One-entry direct command queue is available.
    output logic        direct_m32_free,        // P2i Lab (x87sl): ...seen from registers alone, every exception masked.
    output logic        direct_m32_free1,       // P2i Lab (cw4): ...its first place (an FLDCW takes no other).
    input  logic        dl_go,                  // P2i Lab (dl): an m32 form that went as a direct load gives its command now
    input  logic        dl_any,                 //   (direct_m32_fop, always taken); ...one is on its way;
    input  logic [31:0] dl_data,                //   ...its operand, in the cycle after dl_go.
    input  logic        dl_infl,                // ...another command may still be on its way at its issue.
    output logic        dl_ok,                  // ...an m32 form issuing now may go so: nothing can stop it once it is queued,
    output logic        dl_room,                // ...and there is a place for it.
    input  logic        direct_one,             // P2i Lab (xq2): the direct command needs the first place (m64, m80, FLDCW).
    output logic        quiet,                  // P2i Lab: idle, nothing queued or in transfer.
    output logic [15:0] sw_now,                 // The status word (valid when quiet).
    output logic [15:0] cw_now,                 // The control word (valid when quiet).
    output logic        cw_quiet,               // P2i Lab (cwq): cw_now valid (no control-word change in flight).
    input  logic        direct_cw_form,         // P2i Lab (cwsel): the instruction is an FLDCW, whether its command goes or not
    input  logic        direct_cw,              // P2i Lab: the direct command is FLDCW, its operand direct_w16 (dopnd).
    input  logic        direct_m64,             // P2i Lab: the direct operand is an m64 one,
    input  logic        direct_m80,             // P2i Lab: ...an m80 one (with direct_m64).
    // P2i Lab (dopnd, space only, 2026-12-23): x87_unit's registers as they are: direct_m32_data is the double word read last (an m32, an
    // m64's high one, an m80's last word in its high half), direct_lo the one read first (m64, m80), direct_mid an m80's second one;
    // direct_word: the operand is the word direct_w16 (FLDCW, m16 integer).
    input  logic [31:0] direct_lo,
    input  logic [31:0] direct_mid,
    input  logic        direct_word,
    input  logic [15:0] direct_w16,
    input  logic        direct_x3,              // P2i Lab (x80): an m80's last word is direct_w16 too, not the high half of direct_m32_data
    input  logic        direct_spec,            // P2i Lab: the direct command is a memory store
                                                //   started ahead of its destination check;
    input  logic        spec_go,                //   the destination is checked (held);
    input  logic        spec_drop,              //   the CPU gave that instruction up.
    input  logic        rg_drop,                // P2i Lab (rgiss): the command given last, in the clock before, is a register form's that
                                                //   faults: the FPU takes no command in this clock, and that one leaves the queue.
    output logic        spec_res,               // P2i Lab (umx2): such a store holds its result
    output logic        spec_stop,              //   (waits for spec_go); its write-back would stop
                                                //   it (an unmasked exception: nothing stored).
    output logic        st_sx, st_sa, st_sb,    // P2i Lab (strel): the parts of "such a store holds its result and may go": the FPU's
                                                //   state; its store, started with no error pending; nothing stops it
    output logic        st_pre,                 // P2i Lab (st4): the unit of a store started ahead of its check
                                                //   is ready in the next cycle, if spec_go holds in this one;
    output logic        st_unit_valid,          // P2i Lab: a unit of a data store is ready;
    output logic [31:0] st_unit_data,
    input  logic        st_take,                //   x87_unit takes it (no port cycle).

    input  logic        word_in_valid,          // Operand-transfer word is valid.
    input  logic  [3:0] word_in_be,             // Valid bytes in word_in_data.
    input  logic [31:0] word_in_data,           // CPU-to-x87 transfer data.
    output logic        word_in_ready,          // Core can accept a transfer word.

    input  logic        read_req_valid,         // CPU requests status or result data.
    input  logic        read_req_data_port,     // 1=result data; 0=status word.
    input  logic  [3:0] read_req_be,            // Requested result-data byte lanes.
    output logic        read_req_ready,         // Core can accept the read request.
    output logic        read_resp_valid,        // read_resp_data is valid.
    output logic [31:0] read_resp_data,         // x87-to-CPU status/result data.

    output logic        busy_n,                 // Active-low arithmetic busy status.
    output logic        pereq,                  // CPU operand-transfer/completion request.
    output logic        error_n,                // Active-low unmasked-error status.
    output logic        queue_safe,             // Masked exceptions permit one queued command.
    output logic        queue_safe_iss,         // P2i Lab (cwla): queue_safe for x87_unit's issue decisions.
    output logic        p3_quiet,               // P2i Lab (umx3): one instruction runs that can raise no
                                                //   unmasked exception (an arithmetic one; umx5: FLD ST(i),
                                                //   FXCH), nothing else in flight.
    output logic        p3_st,                  // P2i Lab (umx3s): ...its result is ST(0) once it is over
                                                //   (OM, UM masked); only a store's command may wait.

    output logic [31:0] debug_state             // Not used by this implementation.
);

// fpu_decode classes, sub-operations and memory formats (fpu_decode.v)
localparam logic [3:0] CLS_ARITH = 4'd1, CLS_CMP = 4'd2, CLS_LOAD = 4'd3, CLS_STORE = 4'd5,
                       CLS_CTRL = 4'd11;
localparam logic [3:0] CTRL_FLDCW = 4'd2, CTRL_FNSTCW = 4'd3, CTRL_FNSTSW_M = 4'd4,
                       CTRL_FNSTSW_AX = 4'd5, CTRL_FLDENV = 4'd6, CTRL_FNSTENV = 4'd7,
                       CTRL_FRSTOR = 4'd8, CTRL_FNSAVE = 4'd9;
localparam logic [2:0] MF_F32 = 3'd1, MF_F64 = 3'd2, MF_F80 = 3'd3, MF_I16 = 3'd4,
                       MF_I32 = 3'd5, MF_I64 = 3'd6, MF_BCD = 3'd7;

function automatic logic [2:0] transfer_byte_count(input logic [3:0] be);
    return {2'b00, be[0]} + {2'b00, be[1]} + {2'b00, be[2]} + {2'b00, be[3]};
endfunction

// The bytes of an entry from byte_offset on, packed into the requested lanes. (P2i Lab, rdport: the reference of "P2I RDPORT" alone)
// synthesis translate_off
function automatic logic [31:0] select_transfer_bytes(
    input logic [31:0] data,
    input logic [2:0]  byte_offset,
    input logic [3:0]  be
);
    logic [31:0] selected;
    integer lane;
    integer source;
    begin
        selected = 32'h0;
        source = byte_offset;
        for (lane = 0; lane < 4; lane = lane + 1) begin
            if (be[lane] && (source < 4)) begin
                selected[lane*8 +: 8] = data[source*8 +: 8];
                source = source + 1;
            end
        end
        return selected;
    end
endfunction
// synthesis translate_on

// FNSTSW (AX, m16) reads the status word at f8; the other f8 reads return the control word.
function automatic logic fop_reads_status(input logic [10:0] fop);
    return (fop == 11'h7e0) ||
           ((fop[10:8] == 3'd5) && (fop[7:6] != 2'b11) && (fop[5:3] == 3'b111));
endfunction

//=============================================================================
// The FPU
//=============================================================================

logic        f_cmd_valid, f_cmd_ready;
logic        f_cmd_idle;                // R19: the FPU is idle (f_cmd_ready: or in a last state)
logic        f_es_h;                    // P2i Lab (rdylast): an error is pending, as an FPU at work tells it (f_es = f_cmd_idle ? f_sw[7] : f_es_h)
logic [10:0] f_cmd_fop;
logic        f_ld_valid, f_ld_ready;
logic [31:0] f_ld_data;
logic        f_st_valid, f_st_skip, f_st_ack;
logic        f_st_vdat;                 // P2i Lab (stvd): fpu_core's st_vdat
logic [31:0] f_st_data;
logic [15:0] f_sw, f_cw;
logic        f_es, f_busy;
logic        f_ld_cancel;
logic        f_cmd_ld;                  // R15: the command brings its operand (the direct queue's)
logic [79:0] f_cmd_opnd;                // P2i Lab (dl): ...that operand
logic        f_hold;
logic        f_late;
logic        core_cmd_direct;
logic        direct_spec_r;             // The queued direct command is a store ahead of its check.
logic        direct_cw_r;               // The queued direct command is FLDCW.
logic        core_spec_r;               // ...the store in the FPU is one.
logic        f_spec_res, f_spec_stop;   // P2i Lab (umx2): fpu_core's spec_res, spec_stop
logic        f_spec_sa;                 // P2i Lab (strel)
logic [4:0]  f_cmd_k;                   // P2i Lab (fopx, set below)
logic        f_cwm;                     // P2i Lab (esreg): every exception masked
logic        f_p3_safe;                 // P2i Lab (umx3): fpu_core's p3_safe
logic        f_p3_res0;                 // P2i Lab (umx3s): fpu_core's p3_res0
logic        f_p3_push_ok;              // P2i Lab (umx6): fpu_core's p3_push_ok
logic        f_cmd_u6;                  // P2i Lab (umx6): the command is an FLD found safe (its check)
logic        f_cmd_u10;                 // P2i Lab (umx10): the command is an FLD m32 / m64 of a plain number
logic        f_p3s_take;                // P2i Lab (umx11): fpu_core takes a command found safe at its command
logic        f_st_pre;                  // P2i Lab (st4): fpu_core's st_pre
logic        rx_cancelling;             // The FPU drops the operand it still expects.
// P2i Lab (xcnt, space only, 2026-12-23): the units of a transfer are counted once, in fpu_core: each comes or goes there in the clock in which it does
// here. The bytes to come, the bytes to go and the image's entry had a counter each here, and the command taken last a second register. x_left:
// units still to come or to go: the double words of a data operand (the last one of an m80, an m16 is a word: x_tail), or the entries of an image: 7,
// or 27 with the registers (DD, not D9: x_env), the environment first. All read during a transfer, a replay or a read of the status alone.
// Check "P2I XCNT": the former registers and all that is read of them, in every clock of those. +p2i_x87ct_break=3, 4, 9 (broken versions): an
// m80's last unit is a double word; FNSAVE's environment is not seen; the command at the port is taken for the last one.
logic [4:0]  x_left;
logic        x_tail;
logic [10:0] f_i_fop;                   // fpu_core's last command

fpu_core core (
    .clk(clk), .rst_n(!reset),
    // double-word units and the 32-bit protected-mode image, whatever the CPU's operand size:
    // this module converts; the instruction and operand pointers live in the 80386
    .cmd_valid(f_cmd_valid), .cmd_may(f_cmd_may), .cmd_ready(f_cmd_ready), .cmd_idle(f_cmd_idle), .cmd_fop(f_cmd_fop), .cmd_o32(1'b1),
    .cmd_pm(1'b1), .cmd_cs(16'd0), .cmd_ip(32'd0), .cmd_ds(16'd0), .cmd_dp(32'd0),
    .cmd_extra(t_extra),
    .cmd_spec(core_cmd_direct && direct_spec_r), .spec_go(spec_go && !rx_cancelling),
    .cmd_ld(f_cmd_ld), .cmd_opnd(f_cmd_opnd),                                  // (dl: f_cmd_opnd)
    .ld_valid(f_ld_valid), .ld_data(f_ld_data), .ld_ready(f_ld_ready),
    .st_valid(f_st_valid), .st_data(f_st_data), .st_skip(f_st_skip), .st_ack(f_st_ack), .st_vdat(f_st_vdat),
    .sw(f_sw), .cw_out(f_cw), .cw_msk(f_cwm), .es(f_es), .es_h(f_es_h), .busy(f_busy),          // P2i Lab (esreg: cw_msk)
    .t_rate(t_rate), .t_credit(t_credit), .t_take(t_take), .t_take_v(t_take_v),
    .t_over(t_over), .t_over_v(t_over_v), .t_lim(t_lim), .t_lim_grow(t_lim_grow), .t_ecross(t_ecross),
    .hold(f_hold), .late(f_late), .xfer_cancel(f_ld_cancel), .xfer_cancel_st(f_st_cancel), .abort_req(1'b0), .aborted(),
    .st_pre(f_st_pre),
    .spec_res(f_spec_res), .spec_stop(f_spec_stop), .spec_sx(st_sx), .spec_sa(f_spec_sa), .p3_safe(f_p3_safe), .p3_res0(f_p3_res0),
    .p3_push_ok(f_p3_push_ok), .cmd_u6(f_cmd_u6), .cmd_u10(f_cmd_u10), .cmd_k(f_cmd_k),
    .p3s_take(f_p3s_take),
    .i_fop(f_i_fop), .x_left(x_left), .x_tail(x_tail)                            // P2i Lab (xcnt)
);
// P2i Lab (umx2): the store ahead of its check that x87_unit waits for (not one it drops)
assign spec_res  = f_spec_res && core_spec_r && !rx_cancelling;
assign spec_stop = f_spec_stop;
(* keep *) wire st_sa_k = f_spec_sa && core_spec_r && !rx_cancelling;                      // (strel)
(* keep *) wire st_sb_k = !f_spec_stop;
assign st_sa     = st_sa_k;
assign st_sb     = st_sb_k;
assign st_pre    = f_st_pre && core_spec_r && !rx_cancelling;     // P2i Lab (st4)
// Once the CPU is released, an instruction still running beyond its 486 duration delays it:
// the credit is not absorbed (t_late: the pacer counts that time, the next instructions catch up).
// Not for an image load that the CPU abandoned before its first word (rx_left_alone): the FPU
// keeps waiting for the image, the CPU must be free to run the handler and the instruction again.
assign t_hold = f_hold && (t_rate != 17'd0) && !rx_left_alone;
// P2i Lab (R14): a command presented to the FPU, waiting for it or taken in this cycle (the
// cycle the duration of the instruction starts in): the pacer absorbs its credit (the 486 CPU
// waits for its FPU, then the instruction starts: fpu_core header) and counts no time (the
// integer instructions that the CPU runs meanwhile come after the instruction's hold on a 486).
// Not while the FPU runs beyond the duration of the instruction before (late: the CPU's delay).
// t_pend: such a command, late FPU or not: the pacer keeps the charges of the instructions
// issued meanwhile apart (pace486 acc).
// (Timing: without cmd_drop. cmd_drop comes from the CPU's fault and interrupt detection in the
// same cycle (abort): through t_pend it reached the pacer's whole debt arithmetic and its
// release_ready (-8.5 ns at 85 MHz). A posted command dropped in this cycle therefore still
// counts as pending for that one cycle: the pacer withholds that cycle's payment and absorbs the
// credit at the start of the fault or interrupt. At Fast (t_rate 0) nothing changes.)
assign t_pend = (core_cmd_direct || cmd_valid) && (t_rate != 17'd0);
assign t_wait = t_pend && !f_late;
assign t_late = f_late;

// The command offered to the FPU: the queued direct command first.
logic        direct_m32_pending;
logic [10:0] direct_m32_fop_r;
// R15: the queued operand, top-aligned as fpu_core's obuf holds it (m32 in 79:48, m64 in 79:16,
// m80 in 79:0, the FLDCW word in 79:64; the bits below are not used): it goes to fpu_core with
// the command (cmd_ld), which then takes no unit (before, dfeed gave it a unit per cycle).
logic [79:0] direct_opnd_r;
// P2i Lab (dopnd, space only, 2026-12-23): the high half of the double word read last is always the operand's top, but for a word. x87_unit chose
// between its registers by the form (what is m32, low or high), and the four halves were chosen here again. The bits below the operand
// (an m32's 47:0, an m64's 15:0) were copies of it: fpu_core reads them for no form (P2I DL: the masks). Check "P2I DOPND": the operand as
// it was put together before, the form's bits, in every clock in which the queue takes a command.
// +p2i_x87ct_break=N (simulation only): broken versions of the space changes here and in x87_unit; 1: an m80's two double words exchanged;
// 2: an m16 integer's word is not placed.
logic  [3:0] ct_brk = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_x87ct_break=%d", ct_brk)) ct_brk = 4'd0;
// synthesis translate_on
wire         dq_w16 = (direct_word && !((ct_brk == 4'd2) && !direct_cw_form)) || direct_x3;       // (x80)
wire  [31:0] dq_mid = (ct_brk == 4'd1) ? direct_lo : direct_mid;
wire  [31:0] dq_top = { dq_w16 ? direct_w16 : direct_m32_data[31:16], direct_m32_data[15:0] };       // (all but an m80's)
wire  [79:0] direct_opnd = {
    dq_top[31:16],
    direct_m80 ? dq_mid[31:16] : dq_top[15:0],
    direct_m80 ? dq_mid[15:0] : direct_lo[31:16],
    direct_m80 ? direct_lo[31:16] : direct_lo[15:0],
    direct_lo[15:0] };
// synthesis translate_off
wire  [31:0] p2i_do_lo = direct_word ? (direct_cw_form ? {16'h0, direct_w16} : {direct_w16, 16'h0}) : direct_m64 ? direct_lo : direct_m32_data;
wire  [31:0] p2i_do_hi = direct_m80 ? direct_mid : direct_m32_data;
wire  [79:0] p2i_do = {
    direct_cw_form ? p2i_do_lo[15:0] : direct_m80 ? (direct_x3 ? direct_w16 : direct_m32_data[31:16]) : direct_m64 ? p2i_do_hi[31:16] : p2i_do_lo[31:16],
    direct_m80 ? p2i_do_hi[31:16] : direct_m64 ? p2i_do_hi[15:0] : p2i_do_lo[15:0],
    direct_m80 ? p2i_do_hi[15:0] : p2i_do_lo[31:16],
    direct_m80 ? p2i_do_lo[31:16] : p2i_do_lo[15:0],
    p2i_do_lo[15:0] };
wire  [79:0] p2i_do_m = (direct_spec || (direct_m32_fop[7:6] == 2'b11)) ? 80'd0 : direct_word ? {16'hFFFF, 64'd0} : direct_m80 ? {80{1'b1}} :
                        direct_m64 ? {{64{1'b1}}, 16'd0} : {32'hFFFFFFFF, 48'd0};
int          p2i_do_w = 0, p2i_do_3 = 0, p2i_do_6 = 0, p2i_do_8 = 0;
always_ff @(posedge clk) if (!reset && direct_m32_valid && direct_m32_ready) begin
    if (((direct_opnd ^ p2i_do) & p2i_do_m) !== 80'd0)
        $fatal(1, "P2I DOPND MISMATCH: %03x queued with the operand %020x, before %020x (word %b FLDCW %b m64 %b m80 %b)", direct_m32_fop, direct_opnd,
               p2i_do, direct_word, direct_cw_form, direct_m64, direct_m80);
    if (direct_cw && (direct_w16[5:0] !== p2i_do_lo[5:0])) $fatal(1, "P2I DOPND MISMATCH: the masks of an FLDCW");
    if (p2i_do_m != 80'd0) begin
        if (direct_word) p2i_do_w <= p2i_do_w + 1;
        else if (direct_m80) p2i_do_8 <= p2i_do_8 + 1;
        else if (direct_m64) p2i_do_6 <= p2i_do_6 + 1;
        else p2i_do_3 <= p2i_do_3 + 1;
    end
end
final $display("[z486] dopnd coverage: operands queued: words %0d, m32 %0d, m64 %0d, m80 %0d", p2i_do_w, p2i_do_3, p2i_do_6, p2i_do_8);
// synthesis translate_on
assign       core_cmd_direct = direct_m32_pending;
// P2i Lab (xq2, the Fast core, 2026-12-16): a second place behind that one (q1_*), for a command with at most an m32
// operand: a load or an arithmetic form (m32, m32int), a register form (x87_unit's reg_dq: it no longer goes through the bridge,
// which takes a command every two cycles), or a store ahead of its check. Before, the CPU waited with its next x87
// instruction until the FPU had taken the one before it: 4.6 % of Quake's cycles, as an add or a multiply lasts two cycles and
// the CPU has them ready one after the other. The order is the programs': the first place, the second one, then the
// bridge's command (a command enters the queue only while the bridge holds none). The second place is used only at the Fast
// setting (t_rate 0) with every exception masked, no error pending and no control-word change queued or in flight: nothing
// that waits there can then be stopped by what runs before it. A store ahead of its check is always the last one given, so
// x87_unit takes back the second place if it is there (spec_drop). An FLDCW, an m64 or an m80 operand takes the first
// place only. +p2i_xq2_off (simulation): one place, as before; +p2i_xq2_break=N (broken versions for the checks): 1, a
// store given up stays in the second place; 2, the second place gives its command with the operand of the first one; 3, the
// second place is used behind an FLDCW.
`ifdef P2I_CORE_FAST
logic        q1_v;                      // The second place holds a command:
logic [10:0] q1_fop;
logic [31:0] q1_data;                   // ...its m32 operand (a load or an arithmetic form),
logic        q1_spec;                   // ...a store ahead of its check.
logic        xq2_off_sim = 1'b0;
logic [1:0]  xq2_break_sim = 2'd0;
// synthesis translate_off
int          xq2_brk = 0;
initial begin
    if ($test$plusargs("p2i_xq2_off")) xq2_off_sim = 1'b1;
    if ($value$plusargs("p2i_xq2_break=%d", xq2_brk)) xq2_break_sim = xq2_brk[1:0];
end
// synthesis translate_on
// P2i Lab (dl, the Fast core, 2026-12-20): a third place behind these two (q2_*), and the commands of the m32 forms that go through the
// integer loads' pipeline (data_access.sv "P2i Lab (dl"): dl_go, with the operand on dl_data in the cycle after. Where such a
// command then stands, in any of the three places, dq_wd_r, q1_wd or q2_wd says that its operand comes in this cycle: the FPU, or the
// place that it moves up to, takes it from dl_data. Those marks follow dl_any, from registers; the late dl_go sets the valid bits only.
// The third place takes the same commands as the second one, under the same conditions. A command of such a load cannot wait: its
// issue waits for dl_room, a place for it behind what the queue holds and what may still be on its way (dl_infl: one command at most).
// +p2i_dl_off (simulation): two places, no such load; +p2i_q3_off: two places; +p2i_dl_break=N (broken versions for the checks,
// data_access.sv): 1, dl_infl not counted; 3, the FPU takes the command with the operand that the first place's register held.
logic        q2_v;                      // The third place holds a command (then the second one does too):
logic [10:0] q2_fop;
logic [31:0] q2_data;
logic        q2_spec;
logic        dq_wd_r, q1_wd, q2_wd;     // The operand of the command in that place is on dl_data in this cycle.
logic        dl_off_sim = 1'b0;
logic        q3_off_sim = 1'b0;
logic [2:0]  dl_break_sim = 3'd0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_dl_off")) dl_off_sim = 1'b1;
    if ($test$plusargs("p2i_q3_off")) q3_off_sim = 1'b1;
    if (!$value$plusargs("p2i_dl_break=%d", dl_break_sim)) dl_break_sim = 3'd0;
end
// synthesis translate_on
wire         q3_on = !dl_off_sim && !q3_off_sim;
wire  [31:0] q1_dn = q1_wd ? dl_data : q1_data;
wire  [31:0] q2_dn = q2_wd ? dl_data : q2_data;
assign       f_cmd_opnd = {(dq_wd_r && (dl_break_sim != 3'd3)) ? dl_data : direct_opnd_r[79:48], direct_opnd_r[47:0]};
`else
wire         q1_v = 1'b0;
wire         dq_wd_r = 1'b0;
assign       f_cmd_opnd = direct_opnd_r;
`endif
assign       f_cmd_fop = core_cmd_direct ? direct_m32_fop_r : cmd_fop;
// P2i Lab (fopx, timing only, both cores, 2026-12-24): the kinds of command that the FPU's safe rules look at, from each of the two words by itself; the choice
// between them comes last. (Its story and its check: fpu_core.v.)
function [4:0] fop_kind;                    // {FLD ST(i), FXCH ST(i), FSTP1 (D9 D8+i), another store to a register, a constant}
    input [10:0] f;
    fop_kind = {f[10:3] == 8'b001_11_000, (f[7:3] == 5'b11_001) && f[8] && (f[10:9] != 2'b01), f[10:3] == 8'b001_11_011,
                (f[7:4] == 4'b11_01) && f[10] && f[8], (f[10:3] == 8'b001_11_101) && (f[2:0] != 3'd7)};
endfunction
logic [1:0]  fopx_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_fopx_break=%d", fopx_break_sim)) fopx_break_sim = 2'd0;
// synthesis translate_on
(* keep *) wire [4:0] fk_dir = fop_kind(direct_m32_fop_r);
(* keep *) wire [4:0] fk_brg = fop_kind(cmd_fop);
assign       f_cmd_k = ((core_cmd_direct || (fopx_break_sim == 2'd2)) ? fk_dir : fk_brg) & {3'b111, fopx_break_sim != 2'd1, 1'b1};
// (a store ahead of its check, the other direct command, has no operand)
assign       f_cmd_ld  = core_cmd_direct && !direct_spec_r;

// P2i Lab (cdec, space only, 2026-12-23): what this module asks of a command, from its bits. A second fpu_decode (fpu_core has its own) gave the class, the
// operation and the operand's format of every instruction, which went through compares here. Memory forms: D8, DA, DC, DE read an operand; D9, DB, DD
// and DF read one with /0 and store one with /2, /3; the m80, m64 and BCD forms are DB, DF /4 to /7 (d_wide), the control forms D9, DD /4 to /7 (d_ctl).
// Check "P2I CDEC" (below): the former decode, in every clock; all 2048 values were compared too. +p2i_x87ct_break=10 (a broken version): no m80.
wire [2:0] d_esc     = f_cmd_fop[10:8];
wire [2:0] d_reg     = f_cmd_fop[5:3];
wire       d_mem     = (f_cmd_fop[7:6] != 2'b11);
wire       d_wide    = d_esc[1] && d_reg[2] && (d_esc[2] || (d_reg[0] && (ct_brk != 4'd10)));
wire       d_ld_data = d_mem && (!d_esc[0] || (d_reg == 3'd0) || (d_wide && !d_reg[1]));
wire       d_st_data = d_mem && d_esc[0] && ((d_reg[2:1] == 2'b01) || (d_wide && d_reg[1]));
wire       d_ctl     = d_mem && (d_esc[1:0] == 2'b01) && d_reg[2];
wire       d_ld_cw   = d_ctl && !d_esc[2] && (d_reg[1:0] == 2'b01);                       // FLDCW
wire       d_ld_img  = d_ctl && (d_reg[1:0] == 2'b00);                                    // FLDENV, FRSTOR
wire       d_st_img  = d_ctl && (d_reg[1:0] == 2'b10);                                    // FNSTENV, FNSAVE
wire       d_drain   = d_ctl && (d_reg[1:0] == 2'b11);                                    // FNSTCW, FNSTSW m16
wire       d_sw_ax   = (f_cmd_fop == 11'h7E0);                                            // FNSTSW AX
wire       d_status  = d_drain || d_sw_ax;
wire       d_init    = (f_cmd_fop == 11'h3E3);                                            // FNINIT
// P2i Lab (mfx): a no-wait form (these, FNCLEX, and DB E0, E1, E4)
wire       d_nowait  = (d_ctl && d_reg[1]) || d_sw_ax || ((f_cmd_fop[10:3] == 8'h7C) && (f_cmd_fop[2:0] <= 3'd4));

//=============================================================================
// Protocol state
//=============================================================================

wire  [10:0] last_fop = (ct_brk == 4'd9) ? f_cmd_fop : f_i_fop;                 // Most recently accepted FOP. (xcnt)
wire         x_env = !last_fop[10];     // The image in transfer is an environment alone.
wire         x_one = (x_left == 5'd1);

logic        rx_active;                 // Operand words are expected from the CPU.
logic        rx_img;                    // ...as the entries of an image.
logic        rx_started;                // The CPU sent at least one word.
logic        rx_left_alone;             // The CPU abandoned an image load before its first word.
logic        rx_half_v;                 // The low word of a double-word unit is kept.
logic [15:0] rx_half;

logic        tx_active;                 // Result entries go to the CPU.
logic        tx_ref;                    // P2i Lab (poplim): the former statements of tx_active (simulation: nothing else reads it)
logic        tx_img;                    // ...as the entries of an image.
logic        drain;                     // Drop the word of FNSTCW / FNSTSW m16.

logic        tx_seen;                   // The result of the data store has shown up.
logic        skip_mask;                 // A stopped store: PEREQ low after its pulse.
logic [1:0]  skip_pulse;
logic        cw_busy;                   // FLDCW / FLDENV / FRSTOR in flight.
// P2i Lab (cwq, the Fast setting: t_rate 0, x87_unit): FNSTCW stores cw_now without waiting for the
// FPU to be quiet, once no command that changes the control word (FNINIT, FLDCW, FLDENV, FRSTOR,
// FNSTENV, FNSAVE) is queued, posted or executing (cw_quiet). +p2i_cwq_break (simulation, a broken
// version for the checks): an executing control-word change is not waited for.
logic        cwq_busy;                  // the FPU executes a command that changes the control word
reg          cwq_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_cwq_break")) cwq_break_sim = 1'b1;
// synthesis translate_on
// P2i Lab (cwla, the Fast setting: t_rate 0): a direct FLDCW in flight (in the direct queue, or
// in the FPU until it is idle again: cw_busy_d) whose new control word masks every exception keeps
// the direct paths open for the instructions after it (queue_safe_iss: x87_unit's decisions at
// the issue). Their commands follow it in order, so they run under that control word, where no
// exception stops them. queue_safe (direct_m32_ready, the stall path) is unchanged. Simulation
// switches: +p2i_cwla_off (as before), +p2i_cwla_break (broken version for the checks: the new
// control word's masks are not looked at).
logic        cw_busy_d;                 // cw_busy comes from a direct FLDCW,
logic        cw_la_r;                   // ...whose new control word masks every exception.
reg          cwla_off_sim = 1'b0;
reg          cwla_break_sim = 1'b0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_cwla_off")) cwla_off_sim = 1'b1;
    if ($test$plusargs("p2i_cwla_break")) cwla_break_sim = 1'b1;
end
// synthesis translate_on

logic        status_read_pending;       // The CPU has yet to read f8 for FNSTSW / FNSTCW.
logic        command_complete_pulse;
logic [1:0]  pereq_release_hold;

// One command at a time: nothing of the previous one is left on the CPU side.
wire protocol_idle = !rx_active && !tx_active && !drain && !read_resp_valid && !rx_cancelling;

// P2i Lab (mfx): with CR0.NE=1 the CPU raises #MF in the wait of a waiting ESC instruction while
// an unmasked exception is pending (event_control.sv x87_mf_hold), before the instruction runs.
// The short loads of the 80386 (data loads, arithmetic and compares with an m32 / m64 / m16int /
// m32int operand: routine 51C) post their command before that wait: the FPU takes it at once
// when idle and asks for its operand (PEREQ), and the routine raises #MF only once PEREQ is low.
// Such a command, taken from the bridge in S_IDLE (es is es_live there) with es and NE, is
// dropped in the next cycle as rx_cancel drops an abandoned operand: nothing changed, PEREQ
// falls after pereq_release_hold, the CPU raises #MF and runs the instruction again after the
// handler. No operand word can have come: ERROR# holds the CPU in its wait. A take in a last
// state (R19) has every exception masked: none is pending. Registered, and from registers only
// (the take without cmd_drop, whose abort comes late from the CPU's fault detection: a command
// dropped there sets no rx_active, so the pulse then does nothing); rx_cancel gets one more
// register input. The other routines raise #MF before their command; a register form or a
// store has no rx_active (no effect).
// Simulation: +p2i_mfx_off as before; +p2i_mfx_break (with event_control's) leaves FLDCW,
// FLDENV and FRSTOR out (they then run with the exception pending).
logic        mf_cancel_r;
logic        mfx_off2_sim = 1'b0;
logic        mfx_break2_sim = 1'b0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_mfx_off")) mfx_off2_sim = 1'b1;
    if ($test$plusargs("p2i_mfx_break")) mfx_break2_sim = 1'b1;
end
// synthesis translate_on

// The 80386 replays a memory instruction when an interrupt arrives between its command and
// its first operand word: accept the same command again, the FPU still waits for the operand.
wire replay = !core_cmd_direct && cmd_valid && rx_active && rx_img && !rx_started &&
              (cmd_fop == last_fop);
// A command while a data operand is still expected: the 80386 took a fault or an interrupt
// while it read the operand (the short loads post the command first) and runs the instruction
// again, or another one. The FPU drops the operand, nothing changed, then takes the command.
// The same when the CPU abandons the instruction (a 486 instruction that faults has changed
// nothing): the operand request ends, so an instruction that waits for PEREQ to fall goes on.
// P2i Lab (mfx): and the waiting command taken with an unmasked exception pending (mf_cancel_r).
wire rx_cancel = (cmd_valid || core_cmd_direct || cpu_abort || mf_cancel_r) && rx_active && !rx_img;
// A data store whose words the CPU has not all read, when the CPU abandons the instruction:
// the FPU drops it before the pop (the 80386 probed the destination before the command, so
// this is an interrupt taken while it waited for the result).
// The same for a store started ahead of its check, when x87_unit drops it.
wire tx_cancel = (cpu_abort || (spec_drop && core_spec_r)) && tx_active && !tx_img;
assign f_ld_cancel = rx_cancel || tx_cancel || rx_cancelling;
// P2i Lab (poplim, timing only, both cores, 2026-12-29): A STORE WHOSE UNITS LEAVE DOES NOT WAIT FOR THE LIMIT CHECK. A fault ends the store in progress, and the segment's limit
// check, the latest of the faults, went through the CPU's fault signal, the store's drop and this cancel into the pop of the register stack (-5.44 ns at 110 MHz). But a store's units
// leave only once its whole destination was checked (a short store's first word, the 80386's probe in front of the command): that check cannot refuse it any more. What
// can still end it is an interrupt, or a fault that does not come from there. Check "P2I POPLIM" (fpu_core.v, x87_unit.sv). +p2i_poplim_break=N (simulation only, broken versions for
// the checks): 1, nothing ends a store whose units leave; 2, tx_active (below) does not see the limit check; 3, p3q_r (p3drop) not the drop.
logic [1:0] poplim_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_poplim_break=%d", poplim_break_sim)) poplim_break_sim = 2'd0;
// synthesis translate_on
wire tx_cancel_nl  = (abort_nl || (spec_drop_nl && core_spec_r)) && tx_active && !tx_img;
wire f_st_cancel   = (tx_cancel_nl || rx_cancelling) && (poplim_break_sim != 2'd1);

assign f_cmd_valid = (core_cmd_direct || (cmd_valid && !cmd_drop)) && protocol_idle && !rg_drop;                    // (rgiss)
// P2i Lab (p3drop, timing only, both cores, 2026-12-29): that the command which the FPU takes now is a safe one (p3s_take) is asked by a waiting instruction (x87_unit: umx_go)
// and by p3q_r. A command of the bridge may be dropped in that very clock, by a fault, in the end by the segment's limit check: that stood in front of the question, and
// behind it seven registers of x87_unit. But x87_unit does not go on while the bridge holds a command (posted_pending), dropped or not: it asks without the drop now;
// p3q_r takes the drop into its own gate. Check "P2I P3DROP".
wire   f_cmd_may   = (core_cmd_direct || cmd_valid) && protocol_idle && !rg_drop;
wire   core_take   = f_cmd_valid && f_cmd_ready;
// P2i Lab (mfx): see mf_cancel_r
wire   mf_waits    = !d_nowait && !(mfx_break2_sim && (d_ld_cw || d_ld_img));
always_ff @(posedge clk)
    mf_cancel_r <= !reset && !mfx_off2_sim && cmd_valid && !core_cmd_direct && protocol_idle &&
                   f_cmd_idle && f_es && cpu_ne && mf_waits;
assign cmd_ready   = !core_cmd_direct && !cmd_drop && ((protocol_idle && f_cmd_ready) || replay);
// Direct memory commands remain ordered ahead of later bridge commands. Only masked-exception
// mode permits capture while a predecessor is still active.
// P2i Lab: also when the FPU is idle with no error pending, whatever the masks: a direct
// operand read under an all-masked control word is never left waiting (the CPU stalls on it)
// because an older instruction unmasked an exception meanwhile.
// (R15: the queue is free again from the cycle after the FPU takes its command: the operand
// goes with the command. A store queued at its issue (direct_spec) can come that early.)
// (R19: idle, as before: a command taken in a last state needs every exception masked, where
// queue_safe holds; and this path reaches the CPU's stall through x87_unit's direct_release)
// P2i Lab (umx3, the Fast core): also behind an instruction that can raise no unmasked exception (an
// arithmetic one; umx5: an FLD ST(i) or FXCH) (p3_quiet in the cycle before, p3q_r: from a register
// on this path); the command then
// waits in the queue until that instruction is over (fpu_core takes it in its last state, R19, or
// in S_IDLE), as under a masked control word.
logic p3q_r;
// P2i Lab (x87sl): queue_safe with the masks of the cycle before. f_cw leaves an all-masked value only by an FLDCW,
// FLDENV or FRSTOR, and cw_busy stays set one cycle beyond that write (it ends with f_cmd_idle), so cw_masked_r is the
// masks' value whenever cw_busy is clear (FNINIT and FNSAVE only mask more: a cycle late). Checked in x87_unit.
logic cw_masked_r;
logic esfree_break_sim = 1'b0;
always_ff @(posedge clk)
    cw_masked_r <= !reset && (f_cwm || esfree_break_sim);            // (esreg)
// P2i Lab (esfree, timing only, the Fast setting, 2026-12-24): NO ERROR IS PENDING UNDER THESE MASKS. With every exception masked in the clock before and no
// FLDCW, FLDENV or FRSTOR under way there is none: an idle FPU tells the error of now, under those masks; one at work tells that of its instruction's start, and
// an instruction started before the masks were set is one of those three, or one that ends as it sets them (FNINIT, FNSAVE, FNSTENV: t_done holds at this setting).
// So what looks at cw_masked_r does not ask the FPU for an error too: that gate, with its 15 readers, stood in front of the issue, the operand's read and the
// cache's probe. Check "P2I ESFREE", in every clock. +p2i_esfree_break=1 (simulation only, a broken version for it): the masks always count as set.
wire  cwm_en = (t_rate == 17'd0) || error_n;
// synthesis translate_off
initial if ($test$plusargs("p2i_esfree_break")) esfree_break_sim = 1'b1;
int   p2i_esf_n = 0, p2i_esf_c = 0;
always @(posedge clk) if (!reset) begin
    if ((t_rate == 17'd0) && (cw_masked_r || f_cwm) && !cw_busy && !error_n)
        $fatal(1, "P2I ESFREE MISMATCH: an error is pending (idle %b) under masks set in the clock before; control word %04x", f_cmd_idle, f_cw);
    if (!error_n)                           p2i_esf_n <= p2i_esf_n + 1;
    if (!error_n && cw_masked_r && cw_busy) p2i_esf_c <= p2i_esf_c + 1;
end
final if (p2i_esf_n != 0) $display("[x87_control] esfree coverage: clocks with an error pending %0d, under set masks while a control word changes %0d", p2i_esf_n, p2i_esf_c);
// synthesis translate_on
reg   x87sl_brk3_sim = 1'b0;   // +p2i_x87sl_break=3 (a broken version for the checks): under unmasked exceptions too
// synthesis translate_off
int   x87sl_brk_sim = 0;
initial if ($value$plusargs("p2i_x87sl_break=%d", x87sl_brk_sim)) x87sl_brk3_sim = (x87sl_brk_sim == 3);
// synthesis translate_on
`ifdef P2I_CORE_FAST
reg    xq2_on_r;                         // (xq2: the Fast setting, from a register: direct_m32_ready goes into the CPU's stall)
always_ff @(posedge clk)
    xq2_on_r <= !reset && (t_rate == 17'd0) && !xq2_off_sim;
wire   q1_free = (q3_on ? !q2_v : !q1_v) && xq2_on_r;                                                     // (xq2, dl)
wire   q1_safe = cw_masked_r && cwm_en && !cw_busy && (!direct_cw_r || (xq2_break_sim == 2'd3));       // (xq2)
assign direct_m32_free = x87sl_brk3_sim ? direct_m32_ready :
                         !cmd_valid && cw_masked_r && cwm_en && !cw_busy &&             // (esfree)
                         (!direct_m32_pending || (q1_free && (!direct_cw_r || (xq2_break_sim == 2'd3))));
`else
assign direct_m32_free = x87sl_brk3_sim ? direct_m32_ready :
                         !direct_m32_pending && !cmd_valid && cw_masked_r && cwm_en && !cw_busy;
`endif
assign direct_m32_free1 = !direct_m32_pending && !cmd_valid && cw_masked_r && cwm_en && !cw_busy;        // P2i Lab (cw4)
// P2i Lab (rdylast, timing only, both cores, 2026-12-24): THE DIRECT QUEUE IS READY. This goes on into a load's release, the CPU's stall and the word's execution;
// it was three gates deep behind registers, and the FPU's state stood in front of the first one (whether an error is pending asks for it too). Each part is one gate
// now: the second place (rq_2nd: the queue and the masks; rq_one: the command behind which it is), a free first place under set masks or behind a safe
// instruction (rq_mask), the bridge's peace with no error (rq_calm); they and the FPU's idle state meet in one more. Under set masks no error is pending
// (esfree; an idle FPU: esreg); at the 486's settings one at work tells its start's (f_es_h). Check "P2I RDYLAST": the former signal, in every clock.
// +p2i_rdylast_break=N (simulation only, broken versions for it): 1, an idle FPU is ready although an error is pending; 2, although the bridge gives a command.
logic [1:0] rdylast_break_sim = 2'd0;
`ifdef P2I_CORE_FAST
(* keep *) wire rq_2nd = q1_free && cw_masked_r && !cw_busy && (!direct_cw_r || (xq2_break_sim == 2'd3));                // (xq2)
(* keep *) wire rq_one = direct_m32_pending && !cmd_valid && !direct_one;
`else
wire   rq_2nd  = 1'b0;
wire   rq_one  = 1'b0;
`endif
(* keep *) wire rq_1st  = !direct_m32_pending && (!cmd_valid || (rdylast_break_sim == 2'd2));
(* keep *) wire rq_mask = !direct_m32_pending && !cmd_valid && (p3q_r || (f_cwm && !cw_busy && ((t_rate == 17'd0) || f_cmd_idle || !f_es_h)));
(* keep *) wire rq_calm = protocol_idle && (!f_sw[7] || (rdylast_break_sim == 2'd1));
assign direct_m32_ready = (rq_2nd && rq_one) || rq_mask || (rq_1st && f_cmd_idle && rq_calm);
// synthesis translate_off
initial if (!$value$plusargs("p2i_rdylast_break=%d", rdylast_break_sim)) rdylast_break_sim = 2'd0;
`ifdef P2I_CORE_FAST
wire   p2i_rdy_old = !cmd_valid && (direct_m32_pending ? (q1_free && !direct_one && q1_safe) :
                                    (queue_safe || (protocol_idle && f_cmd_idle && error_n) || p3q_r));
`else
wire   p2i_rdy_old = !direct_m32_pending && !cmd_valid && (queue_safe || (protocol_idle && f_cmd_idle && error_n) || p3q_r);
`endif
int    p2i_rdy_n = 0, p2i_rdy_q = 0;
always @(posedge clk) if (!reset) begin
    if (direct_m32_ready !== p2i_rdy_old)
        $fatal(1, "P2I RDYLAST MISMATCH: the direct queue is ready %b, before %b (FPU idle %b, waiting %b, bridge %b, error %b)", direct_m32_ready, p2i_rdy_old,
               f_cmd_idle, direct_m32_pending, cmd_valid, !error_n);
    if (direct_m32_ready && rq_1st && !rq_mask) p2i_rdy_n <= p2i_rdy_n + 1;
    if (direct_m32_ready && direct_m32_pending) p2i_rdy_q <= p2i_rdy_q + 1;
end
final $display("[x87_control] rdylast coverage: clocks in which the FPU's idle alone makes the queue ready %0d, with a second place %0d", p2i_rdy_n, p2i_rdy_q);
// synthesis translate_on

// P2i Lab (dl): an m32 form may go as a direct load (registers alone): every exception masked, no error, no control-word change queued or
// in flight, no command in the bridge, no operand word still expected from the CPU (it would come behind this command); a place for it
`ifdef P2I_CORE_FAST
assign dl_ok   = !cmd_valid && cw_masked_r && cwm_en && !cw_busy && !(direct_m32_pending && direct_cw_r) && !rx_active;
assign dl_room = q3_on ? (!q2_v && !(q1_v && dl_infl && (dl_break_sim != 3'd1)))
                       : (!q1_v && !(direct_m32_pending && dl_infl && (dl_break_sim != 3'd1)));
wire   dq_enq  = (direct_m32_valid && direct_m32_ready) || dl_go;
wire   dq_adv  = !direct_m32_pending || core_take;
`else
assign dl_ok   = 1'b0;
assign dl_room = 1'b0;
`endif

//----------------------------------------------------------------------------- operands in

wire [2:0] in_bytes      = transfer_byte_count(word_in_be);
wire       rx_unit4      = !(x_tail && x_one && (ct_brk != 4'd3));      // The FPU expects a double word. (xcnt)
wire       rx_pair       = !rx_img && rx_unit4 && (in_bytes <= 3'd2);
wire       rx_store_half = rx_active && rx_pair && !rx_half_v;
wire       rx_pass       = rx_active && !rx_store_half;
wire       rx_last       = x_one;                             // (xcnt)

assign f_ld_valid    = rx_pass && word_in_valid;
assign f_ld_data     = rx_pair ? {word_in_data[15:0], rx_half} : word_in_data;
assign word_in_ready = rx_active && (rx_store_half || f_ld_ready);
wire   word_in_fire  = word_in_valid && word_in_ready;

//----------------------------------------------------------------------------- results out

// A data store stopped by an unmasked exception: its units are dropped, one per cycle.
wire       tx_data        = tx_active && !tx_img;
wire       tx_skip        = tx_data && f_st_valid && f_st_skip;
// ...and one whose result is not there yet: no PEREQ, the store routine waits.
wire       store_wait     = tx_data && !tx_seen && !(f_st_valid && !f_st_skip);
wire       tx_entry_valid = tx_active && f_st_valid && !tx_skip;
// (xcnt: the first three entries of an image: 7 to 5 left of 7, 27 to 25 left of 27; the first seven: all of 7, 27 to 21 of 27)
wire       tx_hd3         = tx_img && (x_env ? (x_left[2] && (x_left[1:0] != 2'd0)) : (x_left[4] && x_left[3] && (x_left[2:0] != 3'd0)));
wire       tx_hd7         = tx_img && (ct_brk != 4'd4) && (x_env || (x_left[4] && (x_left[3] || (x_left[2] && (x_left[1:0] != 2'd0)))));
// The seven entries of an environment: control, status and tag word in the low word, then
// the four pointer slots, which the 80386 fills itself.
// P2i Lab (x87img): the upper halves of the first three are ones, as an 80486 stores them (scripts/ucode_optimize.py, 40E; a 32-bit
// image only: the CPU stores the low halves of a 16-bit one). +p2i_x87img_off (simulation): zeros, as before.
logic x87img_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_x87img_off")) x87img_off_sim = 1'b1;
// synthesis translate_on
// P2i Lab (rdport, space only, 2026-12-23): the port of the results has one address, a multiple of four, and only the microcode reads it: a double
// word (byte enables 1111) or a word (0011). A word ends an entry that is one (the environment's seven, an m16, an m80's tail); of a double word it
// is the low half, then the high one (tx_half): so the 80287's way of the store routines reads (54D, 54E, 451: CR0.ET = 0, which a program of the
// bench can have; on the board the bit stands at 1 and every double word is read whole). The bytes need no placing by enables and offset.
// Check "P2I RDPORT": the enables, the answer, the half and the entry's end by the former function. +p2i_x87ct_break=5, 6, 11, 12 (broken versions): an
// environment's pointers are not zeros; the upper halves of its first three words are; a word ends every entry; the high half is the low one again.
logic      tx_half;                                          // The CPU has read the low half of the double word at the port.
wire       tx_dw    = read_req_be[2];
wire       tx_whole = tx_dw || tx_half || tx_hd7 || (x_tail && x_one) || (ct_brk == 4'd11);         // This read ends the entry.
wire       tx_last  = x_one;

logic [31:0] rd_word;                   // P2i Lab (rdport): the answer to a read
always_comb begin
    case ({read_req_data_port, read_req_data_port ? (tx_half && (ct_brk != 4'd12)) : fop_reads_status(last_fop)})
        2'b00:   rd_word[15:0] = f_cw;
        2'b01:   rd_word[15:0] = f_sw;
        2'b10:   rd_word[15:0] = f_st_data[15:0];
        default: rd_word[15:0] = f_st_data[31:16];
    endcase
    if (read_req_data_port && tx_hd7 && !tx_hd3 && (ct_brk != 4'd5)) rd_word[15:0] = 16'h0;           // (the four pointers' slots)
    rd_word[31:16] = (f_st_data[31:16] & {16{read_req_data_port && tx_dw && !tx_hd7 && !tx_half}}) |
                     {16{read_req_data_port && tx_dw && tx_hd3 && !x87img_off_sim && (ct_brk != 4'd6)}};
end
assign read_req_ready = !read_resp_valid && (!read_req_data_port || tx_entry_valid);
wire   read_fire      = read_req_valid && read_req_ready;
wire   tx_consume     = read_fire && read_req_data_port && tx_whole;     // (rdport)
// P2i Lab: a whole unit of a data store (a double word; the last word of an m80), taken by
// x87_unit with no port cycle.
// (stvd, timing only, 2026-12-20: the image's units, the bytes they hold and the size of the next one have no part in it: they came
// through two adders, and the answer holds the store's word, hence the CPU's stall. Check "P2I STVD". +p2i_stvd_break, a broken
// version for it: a stopped store's unit counts too.)
logic stvd_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_stvd_break")) stvd_break_sim = 1'b1;
always @(posedge clk)
    if (!reset && (st_unit_valid !== (tx_entry_valid && !tx_img && !tx_half)))
        $fatal(1, "P2I STVD MISMATCH: a store's unit ready %b, by the FPU's answer %b (image %b, half read %b)", st_unit_valid, f_st_valid, tx_img, tx_half);
// synthesis translate_on
assign st_unit_valid  = tx_active && !tx_img && f_st_vdat && (!f_st_skip || stvd_break_sim) && !tx_half;
assign st_unit_data   = f_st_data;
wire   st_fire        = st_take && st_unit_valid;
assign f_st_ack       = (drain && f_st_valid) || tx_consume || tx_skip || st_fire;

//----------------------------------------------------------------------------- pins

assign error_n    = !f_es;
assign quiet      = !f_busy && !cmd_valid && !direct_m32_pending && protocol_idle &&
                    !status_read_pending;
assign sw_now     = f_sw;
assign cw_now     = f_cw;
assign cw_quiet   = (!cwq_busy || cwq_break_sim) && !cmd_valid && !direct_m32_pending && protocol_idle &&
                    !status_read_pending;                       // P2i Lab (cwq)
// (not while a direct FLDCW is queued either: it is about to change the masks)
assign queue_safe = f_cwm && cwm_en && !cw_busy && !(direct_m32_pending && direct_cw_r);          // (esreg)
// P2i Lab (cwla): see cw_busy_d
wire   cw_la_fly      = (direct_m32_pending && direct_cw_r) || cw_busy_d;
wire   queue_safe_la  = error_n && !(cw_busy && !cw_busy_d) &&
                        (cw_la_fly ? (cw_la_r || cwla_break_sim) : f_cwm);                   // (esreg)
assign queue_safe_iss = ((t_rate == 17'd0) && !cwla_off_sim) ? queue_safe_la : queue_safe;
// P2i Lab (umx3, the Fast core): the FPU runs one instruction that can raise no unmasked exception
// (an arithmetic one; umx5: an FLD ST(i) or FXCH: fpu_core's p3_safe; never at the 486 settings), with
// no error pending, no control-word
// change in flight, and nothing else queued, in transfer or to read: the next x87 instruction may
// send its command under a control word that leaves an exception unmasked (x87_unit's umx_go); it
// runs once that instruction is over, which ends with ES as it started. Nothing can be taken by
// the FPU in the cycle after (nothing is queued), so p3q_r still holds for direct_m32_ready then.
// P2i Lab (umx6, the Fast core, 2026-12-11): or with one command queued, an FLD m32 or m64 whose operand
// is a normal number or a zero, behind an arithmetic instruction found safe that leaves the register
// its push takes empty (fpu_core's p3_push_ok): that FLD can raise nothing either (IE needs a signaling
// NaN or a full ST(7), DE a denormal; an infinity or a quiet NaN raise nothing, but are left out), so
// the FPU's two instructions end with ES as it is: the next one may send its command (it runs after
// the FLD), as behind the arithmetic one alone. In the cycle after (p3q_r), the queue may take a command
// while the FPU runs that FLD: the same holds. WinPlay3's synthesis loop under 0x133A (FLD m32, FMUL
// m64 pairs): each FMUL waited for the FLD before it read its operand. The operand test reads the
// queued operand (direct_opnd_r, top-aligned: m32 79:48, m64 79:16). +p2i_umx6_off (simulation): as
// before; +p2i_umx6_break (a broken version for the checks): neither the operand nor the stack is
// looked at. UMX6-CHECK (fpu_core): a line when an FLD found safe raises an exception.
reg   umx6_off_sim = 1'b0;
reg   umx6_break_sim = 1'b0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_umx6_off")) umx6_off_sim = 1'b1;
    if ($test$plusargs("p2i_umx6_break")) umx6_break_sim = 1'b1;
end
// synthesis translate_on
wire  dq_fld = !direct_spec_r && !direct_cw_r && (direct_m32_fop_r[7:6] != 2'b11) &&
               (direct_m32_fop_r[5:3] == 3'd0) && (direct_m32_fop_r[9:8] == 2'b01);   // D9 /0, DD /0
wire  dq_m64 = direct_m32_fop_r[10];                                                     // DD
wire  dq_e1  = dq_m64 ? (&direct_opnd_r[78:68]) : (&direct_opnd_r[78:71]);     // infinity, NaN
wire  dq_e0  = dq_m64 ? !(|direct_opnd_r[78:68]) : !(|direct_opnd_r[78:71]);   // zero, denormal
wire  dq_f0  = dq_m64 ? !(|direct_opnd_r[67:16]) : !(|direct_opnd_r[70:48]);   // fraction 0
wire  u6_ok  = !umx6_off_sim && dq_fld && !dq_wd_r &&                                    // (dl: dq_wd_r, the operand is not there yet)
               (umx6_break_sim || (!dq_e1 && (!dq_e0 || dq_f0) && f_p3_push_ok));
// P2i Lab (umx11, the Fast core, 2026-12-14): or the FPU takes in this cycle a command found safe at its command
// (fpu_core's p3s_take), with nothing else queued once it is taken (a direct command taken leaves no bridge command
// behind it; a bridge command is taken only with no direct one queued): from the next cycle on the FPU runs that
// instruction, found safe (p3_safe), as p3q_r then says. The next x87 instruction no longer holds its first word a
// cycle for it.
wire  p3s_tk   = f_p3s_take && (!core_cmd_direct || !cmd_valid);
assign p3_quiet = ((f_p3_safe && !cmd_valid && (!direct_m32_pending || u6_ok)) || p3s_tk) && !q1_v &&     // (xq2: q1_v)
                  error_n && !cw_busy && protocol_idle && !status_read_pending;
always_ff @(posedge clk)
    p3q_r <= !reset && p3_quiet && (!cmd_drop || (poplim_break_sim == 2'd3));                             // (p3drop)
// synthesis translate_off
longint p2i_p3d_n = 0, p2i_p3d_d = 0;
logic   p2i_p3q = 1'b0, p2i_p3v = 1'b0;
wire    p2i_p3o = ((f_p3_safe && !cmd_valid && (!direct_m32_pending || u6_ok)) || (p3s_tk && f_cmd_valid)) && !q1_v && error_n && !cw_busy && protocol_idle && !status_read_pending;
always @(posedge clk) begin
    p2i_p3v <= !reset; p2i_p3q <= !reset && p2i_p3o;
    if (!reset && p2i_p3v && (p3q_r !== p2i_p3q)) $fatal(1, "P2I P3DROP MISMATCH: a safe instruction runs %b, before %b", p3q_r, p2i_p3q);
    if (!reset && ((p3_quiet !== p2i_p3o) && !cmd_valid)) $fatal(1, "P2I P3DROP MISMATCH: safe %b, before %b, with no command in the bridge", p3_quiet, p2i_p3o);
    if (!reset && cmd_valid && p3s_tk) p2i_p3d_n <= p2i_p3d_n + 1;
    if (!reset && cmd_drop && p3s_tk) p2i_p3d_d <= p2i_p3d_d + 1;
end
final if (p2i_p3d_n != 0) $display("[x87_control] p3drop coverage: safe commands of the bridge %0d, dropped in the clock in which the FPU could take them %0d", p2i_p3d_n, p2i_p3d_d);
// synthesis translate_on
// (for UMX6-CHECK: the queued FLD was found safe in a cycle since it was queued; Quartus drops it, as
// fpu_core reads cmd_u6 only in simulation)
logic u6_seen_r;
always_ff @(posedge clk)
    if (reset || (direct_m32_valid && direct_m32_ready) || dl_go || q1_v) u6_seen_r <= 1'b0;         // (xq2: q1_v; dl)
    else if (direct_m32_pending && u6_ok)              u6_seen_r <= 1'b1;
assign f_cmd_u6 = core_cmd_direct && (u6_seen_r || u6_ok);
// P2i Lab (umx10, the Fast core, 2026-12-14): the direct command is an FLD m32 / m64 whose operand is a
// normal number or a zero (umx6's test, without the instruction before): fpu_core finds it safe at its
// command when its ST(7) is empty (p3s_n). +p2i_umx10_off (simulation): not given; +p2i_umx10_break (a
// broken version for the checks): the operand is not looked at.
reg   umx10_off_sim = 1'b0;
reg   umx10_break_sim = 1'b0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_umx10_off")) umx10_off_sim = 1'b1;
    if ($test$plusargs("p2i_umx10_break")) umx10_break_sim = 1'b1;
end
// synthesis translate_on
`ifdef P2I_CORE_FAST
assign f_cmd_u10 = !umx10_off_sim && core_cmd_direct && dq_fld && !dq_wd_r &&                // (dl)
                   (umx10_break_sim || (!dq_e1 && (!dq_e0 || dq_f0)));
`else
assign f_cmd_u10 = 1'b0;
`endif
// P2i Lab (umx3s, the Fast core): the same instruction, whose result is ST(0) once it is over with OM
// and UM masked (fpu_core's p3_res0), and nothing else queued, in transfer or to read but a store
// taken ahead of its check (x87_unit holds such a store at its first word: nothing comes after it):
// that store, if it is the next instruction, can raise no unmasked exception (x87_unit's st_release).
assign p3_st = f_p3_res0 && error_n && !cw_busy && !cmd_valid && (!direct_m32_pending || direct_spec_r) && !q1_v &&
               protocol_idle && !status_read_pending;
// BUSY#: the FPU works. Not while it waits for an operand word or holds a result word: the
// 80386 waits for BUSY# to end before it transfers. A direct command is busy from the moment
// it is queued (its operand goes with it: the FPU never waits for one then): FWAIT and the
// next ESC wait for it.
assign busy_n     = !(direct_m32_pending || (f_busy && !f_ld_ready && !f_st_valid));
// PEREQ releases the 80386 coprocessor-wait microcode as well as requesting operand transfers:
// asserted throughout an accepted command, and two cycles after each transfer.
assign pereq      = skip_mask  ? (skip_pulse != 2'b00) :
                    store_wait ? 1'b0 :
                    rx_active || tx_active || drain || direct_m32_pending || f_busy ||
                    status_read_pending || command_complete_pulse ||
                    (pereq_release_hold != 2'b00);
assign debug_state = 32'h0;

//=============================================================================
// Sequencing
//=============================================================================

// P2i Lab (pdrop, timing only, the Fast core, 2026-12-24): THE FIRST PLACE'S VALID BIT. A store ahead of its check that the CPU gives up leaves the queue: this was the last
// of four assignments, and the giving up (a taken branch's flush, a limit check: the last signal of a clock) went through three gates in front of the register. Now
// the place is as it would be without it (pq_keep), whether a giving up empties it is known (pq_void), and the giving up joins in the last gate. The second
// place's bit the same, with a load that its cache hit sends (dl_go, as late) beside it. Check "P2I PDROP": the former assignments. +p2i_pdrop_break=N (simulation
// only, broken versions for it): 1, a store given up in the first place stays; 2, one that moves up from the second place does; 3, one in the second place.
`ifdef P2I_CORE_FAST
logic [1:0] pdrop_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_pdrop_break=%d", pdrop_break_sim)) pdrop_break_sim = 2'd0;
// synthesis translate_on
wire   pq_k2 = q2_v && q2_spec && (xq2_break_sim != 2'd1);                               // the store given up waits in the third place,
wire   pq_k1 = q1_v && !q2_v && q1_spec && (xq2_break_sim != 2'd1);                      // ...in the second one
(* keep *) wire pq_keep = (!dq_adv || q1_v || dq_enq) && !(rg_drop && !q2_v && !q1_v);
(* keep *) wire pq_void = pq_k1 ? (core_take && (pdrop_break_sim != 2'd2)) :
                                  (!pq_k2 && direct_m32_pending && direct_spec_r && (pdrop_break_sim != 2'd1));
wire   pq_enq0 = direct_m32_valid && direct_m32_ready;                                   // (dq_enq without dl_go)
wire   pq_rg1  = rg_drop && !q2_v && q1_v;
(* keep *) wire p2_keep = (dq_adv ? (q2_v || (q1_v && pq_enq0)) : (q1_v || pq_enq0)) && !pq_rg1;
(* keep *) wire p2_dl   = (!dq_adv || q1_v) && !pq_rg1;
(* keep *) wire p2_void = pq_k2 ? core_take : (pq_k1 && (pdrop_break_sim != 2'd3));
// synthesis translate_off
logic       p2i_pd_r = 1'b0, p2i_pd_1 = 1'b0;
int         p2i_pd_n = 0, p2i_pd_m = 0, p2i_pd_s = 0, p2i_pd_t = 0;
always @(posedge clk)
    if (reset) begin p2i_pd_r <= 1'b0; p2i_pd_1 <= 1'b0; end
    else begin
        p2i_pd_r <= direct_m32_pending;
        p2i_pd_1 <= q1_v;
        if (dq_adv) p2i_pd_r <= q1_v || dq_enq;
        if (dq_adv) p2i_pd_1 <= q2_v || (q1_v && dq_enq);
        else if (dq_enq) p2i_pd_1 <= 1'b1;
        if (rg_drop) begin
            if (q2_v) begin end
            else if (q1_v) p2i_pd_1 <= 1'b0;
            else           p2i_pd_r <= 1'b0;
        end
        if (spec_drop && q2_v && q2_spec && (xq2_break_sim != 2'd1)) begin
            if (core_take) p2i_pd_1 <= 1'b0;
            p2i_pd_t <= p2i_pd_t + 1;
        end else if (spec_drop && q1_v && !q2_v && q1_spec && (xq2_break_sim != 2'd1)) begin
            p2i_pd_1 <= 1'b0;
            if (core_take) begin p2i_pd_r <= 1'b0; p2i_pd_m <= p2i_pd_m + 1; end
            else p2i_pd_s <= p2i_pd_s + 1;
        end else if (spec_drop && direct_m32_pending && direct_spec_r) begin p2i_pd_r <= 1'b0; p2i_pd_n <= p2i_pd_n + 1; end
    end
always @(posedge clk) if (!reset && ((direct_m32_pending !== p2i_pd_r) || (q1_v !== p2i_pd_1)))
    $fatal(1, "P2I PDROP MISMATCH: commands wait in the first place %b, the second %b; before %b %b", direct_m32_pending, q1_v, p2i_pd_r, p2i_pd_1);
final if ((p2i_pd_n + p2i_pd_m + p2i_pd_s + p2i_pd_t) != 0) $display("[x87_control] pdrop coverage: stores given up in the first place %0d, on their way to it %0d, in the second %0d, in the third %0d",
                                                                    p2i_pd_n, p2i_pd_m, p2i_pd_s, p2i_pd_t);
// synthesis translate_on
`endif
always_ff @(posedge clk) begin
    if (reset) begin
        direct_m32_pending <= 1'b0;
        direct_m32_fop_r <= 11'h000;
        direct_opnd_r <= 80'h0;
        direct_spec_r <= 1'b0;
        direct_cw_r <= 1'b0;
`ifdef P2I_CORE_FAST
        q1_v <= 1'b0;                        // P2i Lab (xq2)
        q1_fop <= 11'h000;
        q1_data <= 32'h0;
        q1_spec <= 1'b0;
        q2_v <= 1'b0;                        // P2i Lab (dl)
        q2_fop <= 11'h000;
        q2_data <= 32'h0;
        q2_spec <= 1'b0;
        dq_wd_r <= 1'b0;
        q1_wd <= 1'b0;
        q2_wd <= 1'b0;
`endif
        core_spec_r <= 1'b0;
        rx_active <= 1'b0;
        rx_img <= 1'b0;
        rx_started <= 1'b0;
        rx_half_v <= 1'b0;
        rx_half <= 16'h0;
        rx_cancelling <= 1'b0;
        rx_left_alone <= 1'b0;
        tx_ref <= 1'b0;
        tx_img <= 1'b0;
        tx_half <= 1'b0;
        drain <= 1'b0;
        status_read_pending <= 1'b0;
        command_complete_pulse <= 1'b0;
        pereq_release_hold <= 2'b00;
        read_resp_valid <= 1'b0;
        read_resp_data <= 32'h0;
        tx_seen <= 1'b0;
        skip_mask <= 1'b0;
        skip_pulse <= 2'b00;
        cw_busy <= 1'b0;
        cw_busy_d <= 1'b0;
        cw_la_r <= 1'b0;
        cwq_busy <= 1'b0;
    end else begin
        read_resp_valid <= 1'b0;
        command_complete_pulse <= 1'b0;
        pereq_release_hold <= {1'b0, pereq_release_hold[1]};
        skip_pulse <= {1'b0, skip_pulse[1]};
        if (f_cmd_idle) begin
            cw_busy <= 1'b0;
            cw_busy_d <= 1'b0;
            cwq_busy <= 1'b0;
        end
        if (tx_data && f_st_valid && !f_st_skip)
            tx_seen <= 1'b1;
        // A stopped store: the PEREQ pulse starts, its units are dropped.
        if (tx_skip) begin
            if (!skip_mask) begin
                skip_mask <= 1'b1;
                skip_pulse <= 2'b11;
            end
            if (tx_last)
                tx_ref <= 1'b0;
        end

`ifdef P2I_CORE_FAST
        // P2i Lab (xq2, dl): the first place is free, or its command goes to the FPU in this cycle: the commands behind it move up one
        // place. A new one takes the first free place (none comes while the last place is taken). Every place is loaded in each cycle in
        // which it is free or left, whether a command comes or not: only the valid bits say so.
        if (dq_adv) begin
            direct_m32_fop_r <= q1_v ? q1_fop : direct_m32_fop;
            direct_opnd_r[47:0] <= direct_opnd[47:0];        // P2i Lab (dopnd: whatever comes with a command of the second place, at most an m32)
            direct_spec_r <= q1_v ? q1_spec : direct_spec;
            direct_cw_r <= !q1_v && direct_cw;
            dq_wd_r <= !q1_v && dl_any;
            q2_v <= 1'b0;
        end else begin
            dq_wd_r <= 1'b0;
            if (dq_enq)
                q2_v <= q1_v;
        end
        if (dq_adv || dq_wd_r) begin                       // P2i Lab (dopnd: one choice out of four a bit; the same as before)
            case ({dq_adv && !q1_v, dq_adv && (q1_v ? !q1_wd : dq_w16)})
            2'b00:   direct_opnd_r[79:64] <= dl_data[31:16];
            2'b01:   direct_opnd_r[79:64] <= (xq2_break_sim == 2'd2) ? direct_opnd_r[79:64] : q1_data[31:16];
            2'b10:   direct_opnd_r[79:64] <= direct_m32_data[31:16];
            default: direct_opnd_r[79:64] <= direct_w16;
            endcase
            case ({dq_adv && !q1_v, dq_adv && (q1_v ? !q1_wd : direct_m80)})
            2'b00:   direct_opnd_r[63:48] <= dl_data[15:0];
            2'b01:   direct_opnd_r[63:48] <= (xq2_break_sim == 2'd2) ? direct_opnd_r[63:48] : q1_data[15:0];
            2'b10:   direct_opnd_r[63:48] <= direct_m32_data[15:0];
            default: direct_opnd_r[63:48] <= dq_mid[31:16];
            endcase
        end
        if (!q1_v || (dq_adv && !q2_v)) begin
            q1_fop <= direct_m32_fop;
            q1_data <= dq_top;
            q1_spec <= direct_spec;
            q1_wd <= dl_any;
        end else if (dq_adv) begin
            q1_fop <= q2_fop;
            q1_data <= q2_dn;
            q1_spec <= q2_spec;
            q1_wd <= 1'b0;
        end else begin
            if (q1_wd) q1_data <= dl_data;
            q1_wd <= 1'b0;
        end
        if (!q2_v || dq_adv) begin
            q2_fop <= direct_m32_fop;
            q2_data <= dq_top;
            q2_spec <= direct_spec;
            q2_wd <= dl_any;
        end else begin
            if (q2_wd) q2_data <= dl_data;
            q2_wd <= 1'b0;
        end
        if (direct_m32_valid && direct_m32_ready)
            cw_la_r <= direct_cw && (&direct_w16[5:0]);        // P2i Lab (cwla; dopnd)
`else
        if (direct_m32_valid && direct_m32_ready) begin
            direct_m32_pending <= 1'b1;
            direct_m32_fop_r <= direct_m32_fop;
            direct_opnd_r <= direct_opnd;
            direct_spec_r <= direct_spec;
            direct_cw_r <= direct_cw;
            cw_la_r <= direct_cw && (&direct_w16[5:0]);        // P2i Lab (cwla; dopnd)
        end
`endif

        // A command goes to the FPU: what the CPU will transfer for it.
        if (core_take) begin
            tx_seen <= 1'b0;
            skip_mask <= 1'b0;
            skip_pulse <= 2'b00;
            cw_busy <= d_ld_cw || d_ld_img;
            cwq_busy <= d_ld_cw || d_ld_img || d_st_img || d_init;                // P2i Lab (cwq): FNINIT too
            cw_busy_d <= core_cmd_direct && direct_cw_r;          // P2i Lab (cwla)
            command_complete_pulse <= 1'b1;
            pereq_release_hold <= 2'b11;
            status_read_pending <= d_status;
            drain <= d_drain;
            rx_started <= 1'b0;
            rx_half_v <= 1'b0;
            tx_half <= 1'b0;
            core_spec_r <= core_cmd_direct && direct_spec_r;
            if (core_cmd_direct) begin
                // the operand goes with the command (f_cmd_ld); a store ahead of its check has none
`ifndef P2I_CORE_FAST
                direct_m32_pending <= 1'b0;                  // (the Fast core: above, xq2)
`endif
                if (d_st_data) begin
                    tx_ref <= 1'b1;
                    tx_img <= 1'b0;
                end
            end else begin
                if (d_ld_data || d_ld_cw) begin
                    rx_active <= 1'b1;
                    rx_img <= 1'b0;
                end else if (d_ld_img) begin
                    rx_active <= 1'b1;
                    rx_img <= 1'b1;
                end
                if (d_st_data) begin
                    tx_ref <= 1'b1;
                    tx_img <= 1'b0;
                end else if (d_st_img) begin
                    tx_ref <= 1'b1;
                    tx_img <= 1'b1;
                end
            end
        end

        // An image load abandoned before its first word, until the instruction comes again.
        if (!rx_active || !rx_img || rx_started || (cmd_valid && cmd_ready))
            rx_left_alone <= 1'b0;
        else if (cpu_abort)
            rx_left_alone <= 1'b1;

        // The operand in transfer is dropped: until the FPU is idle again.
        if (rx_cancel || tx_cancel) begin
            rx_active <= 1'b0;
            rx_started <= 1'b0;
            rx_half_v <= 1'b0;
            tx_ref <= 1'b0;
            tx_half <= 1'b0;
            rx_cancelling <= 1'b1;
        end else if (f_cmd_idle)
            rx_cancelling <= 1'b0;

        // A store ahead of its check that x87_unit drops while it is still queued: out of the
        // queue; if the FPU takes it in this very cycle, it is dropped there (taken earlier,
        // tx_cancel above does it).
`ifdef P2I_CORE_FAST
        // (xq2: from the second place, or on its way from there to the first one)
        // (dl: or from the third one, on its way to the second)
        // P2i Lab (rgiss): the last place taken is given back; nothing moves in this clock (f_cmd_valid)
        // (pdrop: the first two places' bits, direct_m32_pending and q1_v, are written below, with all that empties them)
        if (rg_drop && q2_v)
            q2_v <= 1'b0;
        if (spec_drop && pq_k2)
            q2_v <= 1'b0;
        else if (!(spec_drop && pq_k1))
`endif
        if (spec_drop && direct_m32_pending && direct_spec_r) begin
`ifndef P2I_CORE_FAST
            direct_m32_pending <= 1'b0;
`endif
            if (core_take) begin
                tx_ref <= 1'b0;
                rx_cancelling <= 1'b1;
            end
        end

`ifdef P2I_CORE_FAST
        direct_m32_pending <= pq_keep && !(spec_drop && pq_void);                         // (pdrop)
        q1_v <= (p2_keep || (dl_go && p2_dl)) && !(spec_drop && p2_void);
`endif

        // A store double word taken by x87_unit.
        if (st_fire) begin
            pereq_release_hold <= 2'b11;
            if (tx_last)
                tx_ref <= 1'b0;
        end

        // An operand word from the CPU.
        if (word_in_fire) begin
            // Keep PEREQ visible through the CPU microcode branch that observes completion.
            pereq_release_hold <= 2'b11;
            rx_started <= 1'b1;
            if (rx_store_half) begin
                rx_half <= word_in_data[15:0];
                rx_half_v <= 1'b1;
            end else begin
                rx_half_v <= 1'b0;
                if (rx_last)
                    rx_active <= 1'b0;
            end
        end

        // The word of FNSTCW / FNSTSW m16: the CPU reads f8 instead.
        if (drain && f_st_valid)
            drain <= 1'b0;

        // A read from the CPU.
        if (read_fire) begin
            pereq_release_hold <= 2'b11;
            read_resp_valid <= 1'b1;
            read_resp_data <= rd_word;                         // P2i Lab (rdport)
            if (!read_req_data_port)
                status_read_pending <= 1'b0;
            else begin
                tx_half <= !tx_whole;
                if (tx_whole && tx_last)
                    tx_ref <= 1'b0;
            end
        end
    end
end

// P2i Lab (poplim): tx_active's own statement, in the order of the block above, with the faults but the limit check; that check joins in the last gate: it ends every store
// (its command waits, is taken now or runs), but not an image on its way (FNSAVE, FNSTENV). tx_ref, above: the former statements, for the check "P2I POPLIM".
wire  tx_take_nl = (core_cmd_direct || (cmd_valid && !drop_nl)) && protocol_idle && !rg_drop && f_cmd_ready;
wire  rx_can_nl  = (cmd_valid || core_cmd_direct || abort_nl || mf_cancel_r) && rx_active && !rx_img;
`Z486_KEEP_NODE wire tx_n;
assign tx_n = !(rx_can_nl || tx_cancel_nl) && !(spec_drop_nl && direct_m32_pending && direct_spec_r && tx_take_nl) &&
              !(st_fire && tx_last) && !(read_fire && read_req_data_port && tx_whole && tx_last) &&
              ((tx_take_nl && (d_st_data || (d_st_img && !core_cmd_direct))) || (tx_active && !(tx_skip && tx_last)));
`Z486_KEEP_NODE wire tx_keep = tx_active && tx_img;
always_ff @(posedge clk)
    tx_active <= !reset && tx_n && !(abort_lim && !tx_keep && (poplim_break_sim != 2'd2));
// synthesis translate_off
longint p2i_txl_n = 0, p2i_txl_t = 0;
always @(posedge clk) begin
    if (!reset && (tx_active !== tx_ref))
        $fatal(1, "P2I POPLIM MISMATCH: a store on its way %b, before %b (limit check %b, others %b)", tx_active, tx_ref, abort_lim, abort_nl);
    if (!reset && (cpu_abort !== (abort_nl || abort_lim))) $fatal(1, "P2I POPLIM MISMATCH: a fault or an interrupt %b, in its parts %b %b", cpu_abort, abort_nl, abort_lim);
    if (!reset && abort_lim && tx_active) p2i_txl_n <= p2i_txl_n + 1;
    if (!reset && abort_lim && !tx_active && direct_m32_pending && direct_spec_r) p2i_txl_t <= p2i_txl_t + 1;
end
final if ((p2i_txl_n + p2i_txl_t) != 0) $display("[x87_control] poplim coverage: stores ended by the limit check at work %0d, waiting for the FPU %0d", p2i_txl_n, p2i_txl_t);
// synthesis translate_on

// synthesis translate_off
// P2I XCNT, P2I RDPORT: the former counters, moved as they were, against the new one: what is read of them, in every clock of a transfer;
// and each answer to the CPU against the former function
logic [6:0]  p2i_rx_left = 7'd0, p2i_tx_left = 7'd0;
logic [4:0]  p2i_tx_idx = 5'd0;
logic [2:0]  p2i_tx_off = 3'd0;
logic [10:0] p2i_lfop = 11'h000;
logic [3:0]  p2i_cls, p2i_sub;                      // P2I CDEC: the former decode against the terms taken from the command's bits
logic [2:0]  p2i_mf;
logic        p2i_nw;
fpu_decode command_decode (
    .fop(f_cmd_fop), .cls(p2i_cls), .sub(p2i_sub), .mfmt(p2i_mf), .dest_sti(), .rev(), .pops(), .nowait(p2i_nw), .ctrl()
);
wire  [6:0]  p2i_bytes = ((p2i_mf == MF_F32) || (p2i_mf == MF_I32)) ? 7'd4 : ((p2i_mf == MF_F64) || (p2i_mf == MF_I64)) ? 7'd8 :
                         ((p2i_mf == MF_F80) || (p2i_mf == MF_BCD)) ? 7'd10 : (p2i_mf == MF_I16) ? 7'd2 : 7'd0;
wire         p2i_ct = (p2i_cls == CLS_CTRL);
wire  [8:0]  p2i_de = {d_mem && ((p2i_cls == CLS_ARITH) || (p2i_cls == CLS_CMP) || (p2i_cls == CLS_LOAD)) && (p2i_bytes != 7'd0),
                       d_mem && (p2i_cls == CLS_STORE) && (p2i_bytes != 7'd0), p2i_ct && (p2i_sub == CTRL_FLDCW),
                       p2i_ct && ((p2i_sub == CTRL_FLDENV) || (p2i_sub == CTRL_FRSTOR)), p2i_ct && ((p2i_sub == CTRL_FNSTENV) || (p2i_sub == CTRL_FNSAVE)),
                       p2i_ct && ((p2i_sub == CTRL_FNSTCW) || (p2i_sub == CTRL_FNSTSW_M) || (p2i_sub == CTRL_FNSTSW_AX)),
                       p2i_ct && ((p2i_sub == CTRL_FNSTCW) || (p2i_sub == CTRL_FNSTSW_M)), p2i_ct && (p2i_sub == 4'd0), p2i_nw};
always @(posedge clk)
    if ({d_ld_data, d_st_data, d_ld_cw, d_ld_img, d_st_img, d_status, d_drain, d_init, d_nowait} !== p2i_de)
        $fatal(1, "P2I CDEC MISMATCH: the command %03x is %b, before %b (class %0d.%0d format %0d)", f_cmd_fop,
               {d_ld_data, d_st_data, d_ld_cw, d_ld_img, d_st_img, d_status, d_drain, d_init, d_nowait}, p2i_de, p2i_cls, p2i_sub, p2i_mf);
wire         p2i_rx_u4 = rx_img || (p2i_rx_left >= 7'd4);
wire         p2i_rx_lst = rx_img ? (p2i_rx_left == 7'd1) : (p2i_rx_left <= (p2i_rx_u4 ? 7'd4 : 7'd2));
wire  [2:0]  p2i_eb = tx_img ? ((p2i_tx_idx < 5'd7) ? 3'd2 : 3'd4) : ((p2i_tx_left >= 7'd4) ? 3'd4 : 3'd2);
wire  [2:0]  p2i_rb = transfer_byte_count(read_req_be);
wire         p2i_cons = ({1'b0, p2i_tx_off} + {1'b0, p2i_rb}) >= {1'b0, p2i_eb};
wire         p2i_tx_lst = tx_img ? (p2i_tx_left == 7'd1) : (p2i_tx_left <= {4'd0, p2i_eb});
wire  [31:0] p2i_ed = !tx_img ? f_st_data : (p2i_tx_idx < 5'd3) ? {{16{!x87img_off_sim}}, f_st_data[15:0]} : (p2i_tx_idx < 5'd7) ? 32'h0 : f_st_data;
wire  [31:0] p2i_rw = read_req_data_port ? select_transfer_bytes(p2i_ed, p2i_tx_off, read_req_be) :
                      fop_reads_status(p2i_lfop) ? {16'h0, f_sw} : {16'h0, f_cw};
longint      p2i_xc_n = 0;
int          p2i_rd_n [0:5];
initial for (int i = 0; i < 6; i++) p2i_rd_n[i] = 0;
always_ff @(posedge clk) begin
    if (reset) begin
        p2i_rx_left <= 7'd0;
        p2i_tx_left <= 7'd0;
        p2i_tx_idx <= 5'd0;
        p2i_tx_off <= 3'd0;
        p2i_lfop <= 11'h000;
    end else begin
        if (tx_skip) p2i_tx_left <= p2i_tx_left - {4'd0, p2i_eb};
        if (core_take) begin
            p2i_tx_off <= 3'd0;
            p2i_tx_idx <= 5'd0;
            p2i_lfop <= f_cmd_fop;
            if (d_ld_data || d_ld_cw) p2i_rx_left <= d_ld_cw ? 7'd2 : p2i_bytes;
            else if (d_ld_img) p2i_rx_left <= (p2i_sub == CTRL_FLDENV) ? 7'd7 : 7'd27;
            if (d_st_data) p2i_tx_left <= p2i_bytes;
            else if (d_st_img) p2i_tx_left <= (p2i_sub == CTRL_FNSTENV) ? 7'd7 : 7'd27;
        end
        if (rx_cancel || tx_cancel) p2i_tx_off <= 3'd0;
        if (st_fire) p2i_tx_left <= p2i_tx_left - {4'd0, p2i_eb};
        if (word_in_fire && !rx_store_half) p2i_rx_left <= rx_img ? p2i_rx_left - 7'd1 : p2i_rx_left - (p2i_rx_u4 ? 7'd4 : 7'd2);
        if (read_fire && read_req_data_port) begin
            if (p2i_cons) begin
                p2i_tx_off <= 3'd0;
                p2i_tx_idx <= p2i_tx_idx + 5'd1;
                p2i_tx_left <= tx_img ? p2i_tx_left - 7'd1 : p2i_tx_left - {4'd0, p2i_eb};
            end else p2i_tx_off <= p2i_tx_off + p2i_rb;
        end
        if (rx_active || tx_active) p2i_xc_n <= p2i_xc_n + 1;
        if (rx_active && tx_active) $fatal(1, "P2I XCNT MISMATCH: an operand to come and a result to go");
        if (tx_half !== (p2i_tx_off != 3'd0)) $fatal(1, "P2I RDPORT MISMATCH: a double word is half read %b, before %0d bytes of it", tx_half, p2i_tx_off);
        if ((rx_active || tx_active || status_read_pending || (read_fire && !read_req_data_port)) && (last_fop !== p2i_lfop))
            $fatal(1, "P2I XCNT MISMATCH: the command taken last is %03x, before %03x", last_fop, p2i_lfop);
        if (rx_active && ({rx_unit4, rx_last} !== {p2i_rx_u4, p2i_rx_lst}))
            $fatal(1, "P2I XCNT MISMATCH: an operand's unit is a double word %b, the last one %b; before %b %b (%0d left, image %b; units %0d, tail %b)",
                   rx_unit4, rx_last, p2i_rx_u4, p2i_rx_lst, p2i_rx_left, rx_img, x_left, x_tail);
        if (tx_active && ({tx_last, tx_hd3, tx_hd7} !== {p2i_tx_lst, tx_img && (p2i_tx_idx < 5'd3), tx_img && (p2i_tx_idx < 5'd7)}))
            $fatal(1, "P2I XCNT MISMATCH: a result's unit is the last one %b, of the first 3 %b, 7 %b; before %0d bytes, %0d left, entry %0d, offset %0d (image %b)",
                   tx_last, tx_hd3, tx_hd7, p2i_eb, p2i_tx_left, p2i_tx_idx, p2i_tx_off, tx_img);
        if (read_fire) begin
            if (read_req_data_port && (read_req_be != 4'hF) && (read_req_be != 4'h3))
                $fatal(1, "P2I RDPORT MISMATCH: a result read with the byte enables %b", read_req_be);
            if ((rd_word !== p2i_rw) || (read_req_data_port && (tx_whole !== p2i_cons)))
                $fatal(1, "P2I RDPORT MISMATCH: the CPU reads %08x, the entry is over %b; before %08x %b (port %b enables %b offset %0d entry %0d image %b)", rd_word,
                       tx_whole, p2i_rw, p2i_cons, read_req_data_port, read_req_be, p2i_tx_off, p2i_tx_idx, tx_img);
            if (read_req_data_port && !tx_whole) p2i_rd_n[5] <= p2i_rd_n[5] + 1;
            if (!read_req_data_port) p2i_rd_n[0] <= p2i_rd_n[0] + 1;
            else if (tx_img) p2i_rd_n[(read_req_be == 4'hF) ? 1 : 2] <= p2i_rd_n[(read_req_be == 4'hF) ? 1 : 2] + 1;
            else p2i_rd_n[(read_req_be == 4'hF) ? 3 : 4] <= p2i_rd_n[(read_req_be == 4'hF) ? 3 : 4] + 1;
        end
    end
end
final $display("[z486] xcnt coverage: clocks of a transfer %0d; the CPU's reads: status %0d, images %0d (by words %0d), results %0d (by words %0d), low halves %0d",
               p2i_xc_n, p2i_rd_n[0], p2i_rd_n[1] + p2i_rd_n[2], p2i_rd_n[2], p2i_rd_n[3] + p2i_rd_n[4], p2i_rd_n[4], p2i_rd_n[5]);
`ifdef P2I_CORE_FAST
// "P2I DQREF" (rgiss): the queue as a list: what enters, in its order, is what the FPU takes, but for a command given up by the CPU
// (a table and a count, no queue variable: the whole-PC simulator with saved states cannot be built with one; a state saved by an older text holds no
// table: the comparison then begins in the first clock in which nothing waits)
logic [11:0] p2i_dqr [0:3];
logic [2:0]  p2i_dqr_s = 3'd0;                      // how many wait
logic [11:0] p2i_dqr_l = 12'd0;                     // the last of them
logic        p2i_dqr_on = 1'b0;
longint      p2i_dqr_n = 0, p2i_dqr_x = 0;
wire  [2:0]  p2i_dqr_w = 3'(direct_m32_pending) + 3'(q1_v) + 3'(q2_v);
always @(posedge clk) begin
    if (reset) begin
        p2i_dqr_s  = 3'd0;
        p2i_dqr_on = 1'b1;
    end else if (p2i_dqr_on || (p2i_dqr_w == 3'd0)) begin
        p2i_dqr_on = 1'b1;
        if (p2i_dqr_s != p2i_dqr_w)
            $fatal(1, "P2I DQREF MISMATCH: %0d commands wait, the places %b%b%b", p2i_dqr_s, direct_m32_pending, q1_v, q2_v);
        if (core_take && core_cmd_direct) begin
            if ((p2i_dqr_s == 3'd0) || (p2i_dqr[0] !== {direct_spec_r, f_cmd_fop}))
                $fatal(1, "P2I DQREF MISMATCH: the FPU takes %b %03x, the first of %0d is %03x", direct_spec_r, f_cmd_fop, p2i_dqr_s, p2i_dqr[0]);
            p2i_dqr[0] = p2i_dqr[1];
            p2i_dqr[1] = p2i_dqr[2];
            p2i_dqr[2] = p2i_dqr[3];
            p2i_dqr_s  = p2i_dqr_s - 3'd1;
            p2i_dqr_n <= p2i_dqr_n + 1;
        end
        p2i_dqr_l = p2i_dqr[2'(p2i_dqr_s - 3'd1)];
        if (rg_drop) begin
            if (core_take || dq_enq || (p2i_dqr_s == 3'd0) || (p2i_dqr_l[11] !== 1'b0) || (p2i_dqr_l[7:6] !== 2'b11))
                $fatal(1, "P2I DQREF MISMATCH: a register form's command given back, of %0d the last is %03x (taken %b, another one %b)", p2i_dqr_s,
                       p2i_dqr_l, core_take, dq_enq);
            p2i_dqr_s  = p2i_dqr_s - 3'd1;
            p2i_dqr_x <= p2i_dqr_x + 1;
        end else if (spec_drop && (p2i_dqr_s != 3'd0) && p2i_dqr_l[11] && (xq2_break_sim != 2'd1)) p2i_dqr_s = p2i_dqr_s - 3'd1;
        if (dq_enq) begin
            p2i_dqr[p2i_dqr_s[1:0]] = {direct_spec, direct_m32_fop};
            p2i_dqr_s = p2i_dqr_s + 3'd1;
        end
    end
end
final $display("[z486] dqref coverage: commands taken from the queue %0d, register forms' given back %0d", p2i_dqr_n, p2i_dqr_x);
// P2i Lab (xq2): the second place never without the first; no change of the masks, no error and no bridge command taken while
// a command waits there; a wide operand or an FLDCW never there.
int p2i_xq2_n = 0, p2i_xq2_reg = 0, p2i_xq2_st = 0, p2i_xq2_full = 0;
always_ff @(posedge clk) begin
    if (!reset && q1_v && !direct_m32_pending)
        $fatal(1, "P2I XQ2: a command in the second place, none in the first");
    if (!reset && q1_v && (!(&f_cw[5:0]) || !error_n || cw_busy || (direct_cw_r && (xq2_break_sim != 2'd3))) && (xq2_break_sim != 2'd3))
        $fatal(1, "P2I XQ2: a command waits in the second place behind a control-word change or an error (cw %04x error %0d)", f_cw, !error_n);
    if (!reset && q1_v && cmd_valid && cmd_ready)
        $fatal(1, "P2I XQ2: the bridge's command passes the second place");
    if (!reset && direct_m32_valid && direct_m32_ready && (direct_cw !== direct_cw_form) && (direct_m32_fop[7:6] != 2'b11) && !direct_spec)
        $fatal(1, "P2I CWSEL MISMATCH: the queue takes a command with an operand, FLDCW %b, its operand chosen as an FLDCW's %b (fop %03x)",
               direct_cw, direct_cw_form, direct_m32_fop);
    if (!reset && direct_m32_valid && direct_m32_ready && direct_m32_pending && (direct_m64 || direct_m80 || direct_cw))
        $fatal(1, "P2I XQ2: a wide operand or an FLDCW for the second place");
    if (!reset && direct_m32_valid && direct_m32_ready && rx_active && !rx_img)
        $fatal(1, "P2I XQ2: a command queued while an operand word is still expected");
    if (!reset && direct_m32_valid && direct_m32_ready && direct_m32_pending && !core_take) begin
        p2i_xq2_n <= p2i_xq2_n + 1;
        if (direct_spec) p2i_xq2_st <= p2i_xq2_st + 1;
        else if (direct_m32_fop[7:6] == 2'b11) p2i_xq2_reg <= p2i_xq2_reg + 1;
    end
    if (!reset && direct_m32_valid && (q3_on ? q2_v : q1_v)) p2i_xq2_full <= p2i_xq2_full + 1;
end
// P2i Lab (dl): "P2I DL MISMATCH" (here): the queue against a list of the commands given to it, with their operands: what it offers to the
// FPU is always the oldest one; a store given up is the last one; a load's command finds its place and nothing that could stop it.
typedef struct packed {
    logic [10:0] fop;
    logic [79:0] op;
    logic [79:0] msk;
    logic        spec;
    logic        cw;
} p2i_dlq_t;
p2i_dlq_t p2i_dlq [0:3];
int       p2i_dlq_n = 0;
p2i_dlq_t p2i_dlq_new;
logic     p2i_dlq_wd = 1'b0;
longint   p2i_dl_n = 0, p2i_dl_1 = 0, p2i_dl_2 = 0, p2i_dl_3 = 0, p2i_dl_by = 0, p2i_dl_q3 = 0, p2i_dl_full = 0;
always @(posedge clk) begin
    if (reset) begin
        p2i_dlq_n = 0;
        p2i_dlq_wd = 1'b0;
    end else begin
        if (p2i_dlq_wd && (p2i_dlq_n != 0)) p2i_dlq[p2i_dlq_n-1].op[79:48] = dl_data;
        p2i_dlq_wd = 1'b0;
        if ((core_cmd_direct !== (p2i_dlq_n != 0)) || ((1 + q1_v + q2_v) * core_cmd_direct != p2i_dlq_n))
            $fatal(1, "P2I DL MISMATCH: %0d commands in the queue, places %b %b %b", p2i_dlq_n, core_cmd_direct, q1_v, q2_v);
        if (core_cmd_direct && ((direct_m32_fop_r !== p2i_dlq[0].fop) || (direct_spec_r !== p2i_dlq[0].spec) || (direct_cw_r !== p2i_dlq[0].cw) ||
                                (((f_cmd_opnd ^ p2i_dlq[0].op) & p2i_dlq[0].msk) !== 80'd0)))
            $fatal(1, "P2I DL MISMATCH: the queue offers %03x operand %020x (store %b FLDCW %b), given %03x %020x (%b %b)", direct_m32_fop_r, f_cmd_opnd,
                   direct_spec_r, direct_cw_r, p2i_dlq[0].fop, p2i_dlq[0].op, p2i_dlq[0].spec, p2i_dlq[0].cw);
        if (core_take && core_cmd_direct) begin
            if (dq_wd_r) p2i_dl_by <= p2i_dl_by + 1;
            p2i_dlq[0] = p2i_dlq[1];
            p2i_dlq[1] = p2i_dlq[2];
            p2i_dlq[2] = p2i_dlq[3];
            p2i_dlq_n = p2i_dlq_n - 1;
        end
        if (spec_drop && (p2i_dlq_n != 0) && p2i_dlq[p2i_dlq_n-1].spec) p2i_dlq_n = p2i_dlq_n - 1;
        if (rg_drop && (p2i_dlq_n != 0)) p2i_dlq_n = p2i_dlq_n - 1;                                        // (rgiss)
        if (dq_enq) begin
            if (dl_go !== dl_any) $fatal(1, "P2I DL MISMATCH: a command queued beside a load that is not over");
            if (p2i_dlq_n >= (q3_on ? 3 : 2)) $fatal(1, "P2I DL MISMATCH: a command for a full queue (%0d)", p2i_dlq_n);
            p2i_dlq_new.fop  = direct_m32_fop;
            p2i_dlq_new.op   = direct_opnd;
            p2i_dlq_new.spec = direct_spec;
            p2i_dlq_new.cw   = direct_cw;
            p2i_dlq_new.msk  = (direct_spec || (direct_m32_fop[7:6] == 2'b11)) ? 80'd0 : direct_cw ? {16'hFFFF, 64'd0} :
                               direct_m80 ? {80{1'b1}} : direct_m64 ? {{64{1'b1}}, 16'd0} : {32'hFFFFFFFF, 48'd0};
            if (dl_go) p2i_dlq_new.msk = {32'hFFFFFFFF, 48'd0};
            p2i_dlq[p2i_dlq_n] = p2i_dlq_new;
            p2i_dlq_n = p2i_dlq_n + 1;
            p2i_dlq_wd = dl_go;
            if (p2i_dlq_n == 3) p2i_dl_q3 <= p2i_dl_q3 + 1;
        end
        if (dl_go) begin
            p2i_dl_n <= p2i_dl_n + 1;
            if (p2i_dlq_n == 1) p2i_dl_1 <= p2i_dl_1 + 1;
            else if (p2i_dlq_n == 2) p2i_dl_2 <= p2i_dl_2 + 1;
            else p2i_dl_3 <= p2i_dl_3 + 1;
            if (q2_v || cmd_valid || (direct_m32_valid && direct_m32_ready) || direct_cw || direct_spec || !(&f_cw[5:0]) || !error_n || cw_busy ||
                (direct_m32_pending && direct_cw_r) || rx_active || cmd_drop)
                $fatal(1, "P2I DL MISMATCH: a load's command %03x that could be stopped (full %b bridge %b other %b cw %04x error %b change %b %b operand %b)",
                       direct_m32_fop, q2_v, cmd_valid, direct_m32_valid && direct_m32_ready, f_cw, !error_n, cw_busy, direct_m32_pending && direct_cw_r,
                       rx_active);
        end
        if (q2_v && !q1_v) $fatal(1, "P2I DL MISMATCH: a command in the third place, none in the second");
        if (!dl_room && dl_ok) p2i_dl_full <= p2i_dl_full + 1;
    end
end
final $display("[z486] dl coverage: m32 forms queued by the loads' pipeline %0d (first place %0d, second %0d, third %0d; taken with their operand on its way %0d), third places used %0d, cycles without a place %0d",
               p2i_dl_n, p2i_dl_1, p2i_dl_2, p2i_dl_3, p2i_dl_by, p2i_dl_q3, p2i_dl_full);
final $display("[z486] xq2 coverage: %0d commands in the second place (%0d register forms, %0d stores), %0d cycles full", p2i_xq2_n, p2i_xq2_reg, p2i_xq2_st, p2i_xq2_full);
`endif
always_ff @(posedge clk) begin
    if (!reset && word_in_fire && !rx_img &&
        !((word_in_be == 4'hf) || (word_in_be == 4'h3)))
        $error("x87 operand fragment be=%h is not a low-lane dword/word", word_in_be);
    if (!reset && word_in_fire && !rx_img && rx_half_v && (in_bytes > 3'd2))
        $error("x87 operand: a double word after a single word");
    if (!reset && word_in_fire && !rx_img && !rx_unit4 && (in_bytes > 3'd2))
        $error("x87 operand: a double word where a word ends the operand");
end
// synthesis translate_on

`ifdef Z486_COSIM
`ifndef Z486_USE_ALTERA_MEMORY
// The whole-system harness links against the co-simulation hooks of x87_control (state
// restore and compare with the 86Box reference). With this x87 they are not supported: the
// restore does nothing, the compare sees the control and the status word only.
export "DPI-C" task cosim_load_x87;
task cosim_load_x87(input int cw, input int sw, input int tw, input int row,
                    input int lo, input int hi, input int se);
endtask

export "DPI-C" function cosim_x87_word;
function int cosim_x87_word(input int idx);
    if (idx == 0) return int'(f_cw);
    if (idx == 1) return int'(f_sw);
    return 0;
endfunction
`endif
`endif

wire _unused_ok = &{1'b0, f_st_skip, 1'b0};

endmodule
