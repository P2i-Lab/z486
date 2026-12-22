//
// Event Control
// Fault, trap and interrupt redirects of the microsequencer, and the instruction lifecycle
//
`include "z486_platform.svh"
module event_control
    import z486_pkg::*;
#(
    parameter ENABLE_X87 = 0
)
(
    // Clock and reset
    // Clock and reset
    input  logic clk,
    input  logic reset_n,
    input  logic x87_off,               // Dev menu: no coprocessor

    // Microsequencer and E-stage lifecycle (current microword and its enables)
    input  logic [11:0] uc_addr,
    input  logic [6:0] uc_aluop,
    input  logic [5:0] uc_buscode,
    input  logic [6:0] uc_dest,
    input  logic uc_exec,
    input  logic [31:0] uc_flags,
    input  logic uc_jpereq_fwd,
    input  logic stall,
    input  logic repeat_active,
    input  logic q_flush,
    input  logic d2_resident,      // an instruction occupies D2 (port A or port B)
    input  logic i_issue,
    input  logic i_first,
    input  logic i_rni,
    input  logic i_rni_delay,
    input  logic direct_wb_retire,
    input  logic rmw_fallback_delay_r,
    input  logic throttle_parked_r,
    input  logic x87_direct_taken,   // the x87 overlay went direct at issue

    // Decoder: D2 entry and the EX instruction register
    input  dec_entry_t i_bus,
    input  dec_entry_t i,

    // Datapath and architectural state
    input  logic [31:0] COUNTR,
    input  logic [15:0] CS,
    input  logic [31:0] EIP,
    input  logic [31:0] EFLAGS,
    input  logic [31:0] eflags_fwd,
    input  logic [31:0] IND,
    input  logic [31:0] alu_result,
    input  logic [31:0] ea_reg,
    input  logic is_dword,
    input  logic pe,
    input  logic vm,
    input  logic [1:0] cpl,
    input  logic pe_mode_toggle_now,
    input  logic branch_ustep_redirect,
    input  logic flags_backup_active,

    // Segmentation and protection test unit
    input  seg_desc_t desc_cache [0:7],
    input  logic [31:0] desc_raw_hi,
    input  logic tss_access_flag,

    // Fault requests (segmentation, paging, datapath)
    input  logic any_fault,
    input  logic any_fault_r,
    input  logic gp_fault_trigger,
    input  logic gp_fault_r,
    input  logic ss_segment_fault,
    input  logic ss_fault_r,
    input  logic page_fault,
    input  logic data_page_fault,     // the executing instruction's access (not a fetch)
    input  logic [2:0] pg_fault_code,
    input  logic [31:0] pg_cr2_out,
    input  logic div_overflow,

    // Interrupt controller and debug traps
    input  logic intr_pending,
    input  logic nmi_request_active,
    input  logic interrupt_pending,
    input  logic inhibit_interrupts,
    input  logic tf_trap_pending,
    input  logic single_step,
    input  logic boundary_point,     // an instruction boundary decides traps and interrupts now
    input  logic dbg_data_trap,      // an enabled data breakpoint matched in the last instruction
    input  logic dbg_data_trap_now,  // the same, counting this cycle's compare (JNOINT)
    input  logic dbg_exec_fault,     // an enabled instruction breakpoint at the next one, RF clear

    // FPU handshake
    input  logic x87_pereq,
    input  logic x87_busy_n,
    input  logic x87_error_n,
    input  logic x87_ne,             // CR0.NE: an x87 error raises #MF (vector 16)
    input  logic x87_ignne,          // IGNNE#: with NE=0, proceed past a pending error

    // To the microsequencer: conditions and redirect commands
    output logic seq_advance,
    output seq_condition_t seq_conditions,
    output seq_redirect_t seq_fault_redirect,
    output seq_redirect_t seq_boundary_redirect,
    output logic recipe_fallback_taken,
    output logic gate_detect_now,
    output logic uc_double_now,      // P2i Lab: a fault raised by the microcode becomes #DF (874)
    output logic uc_double_ns,       // P2i Lab (seqtgt): the same if the word runs
    output logic gate_detect_cond,
    output logic double_fault_start,

    // Macro-instruction lifecycle and delivery state
    output logic uc_active,
    output logic halted,
    output logic instr_eip_written,
    output logic interrupt_entry,
    output logic fault_suppress_delay_slot,
    output logic tf_active_r,
    output logic tf_trap_suppress_r,
    output logic [2:0] latched_pf_code,
    output logic [31:0] latched_pf_addr,
    output logic misc2_flag,

    // Debug and board
    output logic dbg_first_done,
    output logic [31:0] debug_ip,
    output logic triple_fault_reset
);

wire x87_on = ENABLE_X87 && !x87_off;
// A 486 with CR0.NE=0 freezes only at a waiting FP instruction: WAIT and
// every ESC but the no-wait control forms (FNSTENV, FNSTCW, FNSAVE, FNSTSW,
// FNENI, FNDISI, FNCLEX, FNINIT, FNSETPM), which read the pending error.
wire [2:0] esc_group = i.opcode[2:0];
wire x87_no_wait =
    !i.has_0f && (i.opcode[7:3] == 5'b11011) &&
    ((((esc_group == 3'd1) || (esc_group == 3'd5)) && (i.modrm[7:6] != 2'b11) &&
      i.modrm[5]) ||                                   // /6, /7 memory forms
     ((esc_group == 3'd7) && (i.modrm == 8'hE0)) ||    // FNSTSW AX
     ((esc_group == 3'd3) && (i.modrm[7:3] == 5'b11100) &&
      (i.modrm[2:0] <= 3'd4)));                        // FNENI..FNSETPM
wire x87_frozen = !x87_error_n && !x87_ne && !x87_ignne && !x87_no_wait;
// P2i Lab (mfx): with CR0.NE=1 a 486 raises #MF before a waiting FP instruction runs while an
// unmasked exception is pending. The ESC routines of the 80386 read ERROR# (JBUSY, then #MF once
// PEREQ is low) only inside their wait loop, which ends with BUSY# (FWAIT and the register forms
// read it in the slot after JNBUSY): a 387 keeps BUSY# while an error is pending, the fpu64 x87
// does not, so a memory form went on and ran with the exception pending (#MF came at the next
// FWAIT or register form). With NE=1 the wait now holds for the waiting ESC forms while ERROR#
// is active, and the routine raises #MF; x87_control drops the command that the short loads post
// before their wait (mf_cancel_r). The no-wait set is exact here (D9 / DD memory /6 /7: FNSTENV,
// FNSTCW, FNSAVE, FNSTSW m16; FNSTSW AX; DB E0-E4), as fpu_decode's nowait; x87_no_wait above also
// takes /4 /5 (FLDENV, FLDCW, FRSTOR, which wait on a 486): the NE=0 freeze is left as it was.
// fpu64 x87 only (the other x87 does not drop the command). Simulation: +p2i_mfx_off as before;
// +p2i_mfx_break (a broken version for the checks) takes x87_no_wait's /4 /5 here too.
`ifdef X87_FPU64
logic mfx_off_sim = 1'b0;
logic mfx_break_sim = 1'b0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_mfx_off")) mfx_off_sim = 1'b1;
    if ($test$plusargs("p2i_mfx_break")) mfx_break_sim = 1'b1;
end
// synthesis translate_on
wire x87_mf_wait = x87_ne && !mfx_off_sim && !i.has_0f && (i.opcode[7:3] == 5'b11011) &&
    !((((esc_group == 3'd1) || (esc_group == 3'd5)) && (i.modrm[7:6] != 2'b11) &&
       i.modrm[5] && (i.modrm[4] || mfx_break_sim)) ||  // /6, /7 memory forms
      ((esc_group == 3'd7) && (i.modrm == 8'hE0)) ||    // FNSTSW AX
      ((esc_group == 3'd3) && (i.modrm[7:3] == 5'b11100) &&
       (i.modrm[2:0] <= 3'd4)));                        // FNENI..FNSETPM
`else
wire x87_mf_wait = 1'b0;
`endif
// (timing: x87_mf_wait comes from registers only, like x87_no_wait; ERROR# and BUSY# meet it
// where they met x87_frozen: no new level after them on the JNBUSY condition)
wire x87_mf_hold = !x87_error_n && x87_mf_wait;


// Fault delivery is sequencer control state. Address and data units contribute
// requests through the cross-unit fault signals declared at the front.
localparam logic [1:0] FAULT_IDLE       = 2'd0;
localparam logic [1:0] FAULT_DELIVERING = 2'd1;
localparam logic [1:0] FAULT_DOUBLE     = 2'd2;
reg  [1:0] fault_delivery_state;
reg        fault_seen_r;
reg        fault_combine_active;
reg        gp_fault_double_r;
// P2i Lab (dovst, timing only, 2026-12-20): the delivery's state (below, and deliv_class_r) takes a divide's overflow, a compare of 32 bits,
// from a register, a clock later than the other faults: nobody reads the state before the routine's word SCNTFF (its first one, 824, behind
// its delay slot). Check "P2I DOVST" (simulation). +p2i_dovst_break (simulation only, a broken version for it): never.
reg        div_ovf_r;
logic      dovst_break_sim = 1'b0;
always_ff @(posedge clk) div_ovf_r <= reset_n && div_overflow && !dovst_break_sim;
wire       fd_fault    = gp_fault_trigger || page_fault || div_ovf_r;
wire       fault_start = fd_fault && !fault_seen_r;
// synthesis translate_off
initial if ($test$plusargs("p2i_dovst_break")) dovst_break_sim = 1'b1;
// synthesis translate_on
assign double_fault_start = (fault_delivery_state == FAULT_DELIVERING) &&
                                fault_combine_active;

wire [31:0] countr_masked = i.addr32 ? COUNTR : {16'h0, COUNTR[15:0]};

reg        misc1_flag;              // Set by SMISC1 {-33-}, tested by JMISC1 {-53-}
// misc2_flag: port
reg        error_code_flag;         // Set by SERRCF {-36-}, tested by JNERRC {-56-}
reg        interrupt_hw;            // Set for hardware interrupts, tested by JINTSW {-52-}
reg        task_saved_flag;         // STSKS/CTSKS latch: outgoing TSS has been saved during this switch
reg        no_fault_flag;           // SNOFLT/JNOFLT: descriptor probes fail by clearing ZF, not raising #GP
reg        rep_fault_flag;          // SREPF/CREPF/JREP: interrupted REP MOVS needs index/count correction
// instr_eip_written: port
reg        gate_in_progress;        // Prevent second LDTST (at 5C3) from re-triggering gate detection

// LOOP/REP Condition Logic
wire instr_is_loop = i.repeat_kind != REPEAT_KIND_REP;
wire loop_zf_sense = instr_is_loop ? (i.repeat_kind == REPEAT_KIND_LOOPE)
                                   : i.rep_lock[0];
wire countr_will_be_nonzero = instr_is_loop ? (countr_masked != 32'h1) : (countr_masked != 32'h0);
wire zf_check = instr_is_loop ? (loop_zf_sense == EFLAGS[6]) : (loop_zf_sense != EFLAGS[6]);
wire loopne_condition = instr_is_loop ? (countr_will_be_nonzero && zf_check)
                                      : (!countr_will_be_nonzero || zf_check);


always_comb begin
    seq_conditions = '0;
    seq_conditions.jncond = !condition_true(i.branch_condition, eflags_fwd);
    seq_conditions.count_zero = (countr_masked == 32'h0);
    seq_conditions.count_nonzero = (countr_masked != 32'h0);
    seq_conditions.count_low_not_one = (countr_masked[3:0] != 4'h1);
    seq_conditions.count_not_one = (countr_masked != 32'h1);
    seq_conditions.count_one = (countr_masked == 32'h1);
    seq_conditions.loopne = instr_is_loop ? !loopne_condition : loopne_condition;
    seq_conditions.greater = !uc_flags[6] && (uc_flags[7] == uc_flags[11]);
    seq_conditions.no_carry = !uc_flags[0];
    seq_conditions.no_overflow = !uc_flags[11];
    // PEREQ branches while the request signal is inactive.
    seq_conditions.pereq_inactive = x87_on ? !x87_pereq : uc_jpereq_fwd;
    seq_conditions.flags_backup_inactive = !flags_backup_active;
    seq_conditions.tss_access = tss_access_flag;
    seq_conditions.interrupt_hw = interrupt_hw;
    seq_conditions.misc1 = misc1_flag;
    seq_conditions.task_unsaved = !task_saved_flag;
    seq_conditions.misc2 = misc2_flag;
    seq_conditions.no_error_code = !error_code_flag;
    seq_conditions.no_fault = no_fault_flag;
    seq_conditions.rep_fault = rep_fault_flag;
    seq_conditions.nested_task = EFLAGS[14];
    seq_conditions.io_ok = !pe ||
        (cpl <= EFLAGS[13:12] && (!vm || !i.port_io));
    // A data breakpoint stops a REP string after its iteration, as an
    // interrupt does (RPTI), and is taken at the following boundary.
    seq_conditions.no_interrupt = !interrupt_pending && !dbg_data_trap_now;
    // The 386 microcode takes ERROR# as #MF (FPU_ERRORn). A 486 does that only
    // with CR0.NE; with NE=0 (DOS-compatible) the error goes out as FERR# to
    // IRQ13 and a waiting FP instruction freezes, taking interrupts, until
    // IGNNE# (the IRQ13 handler's write to port F0h) lets it proceed.
    // P2i Lab (mfx): with NE=1 the waiting ESC forms also wait while ERROR# is active (x87_mf_hold)
    seq_conditions.x87_not_busy = x87_on ? x87_busy_n && !x87_frozen && !x87_mf_hold : 1'b1;
    seq_conditions.x87_error = x87_on && !x87_error_n && x87_ne;
    seq_conditions.task_16bit = !desc_cache[6].seg_type[3];
    seq_conditions.desc_accessed = desc_raw_hi[8];
end

always_ff @(posedge clk) begin
    if (!reset_n) begin
        task_saved_flag <= 1'b0;
    end else if (uc_exec) begin
        if (uc_aluop == ALUJMP_STSKS)
            task_saved_flag <= 1'b1;
        else if (uc_aluop == ALUJMP_CTSKS)
            task_saved_flag <= 1'b0;
    end
end

always_ff @(posedge clk) begin
    if (!reset_n) begin
        no_fault_flag  <= 1'b0;
        rep_fault_flag <= 1'b0;
    end else begin
        // Fault/interrupt entry does not pulse i_issue, so these remain visible
        // to the corresponding fault-handler microcode.
        if (i_issue) begin
            no_fault_flag  <= 1'b0;
            rep_fault_flag <= 1'b0;
        end
        if (uc_exec) begin
            if (uc_aluop == ALUJMP_SNOFLT)
                no_fault_flag <= 1'b1;
            if (uc_aluop == ALUJMP_SREPF)
                rep_fault_flag <= 1'b1;
            else if (uc_aluop == ALUJMP_CREPF)
                rep_fault_flag <= 1'b0;
        end
    end
end

// Qualified overlays launch without live architectural state on the ROM
// address. Their first ustep redirects unsafe cases to original microcode;
// the following overlay word is the architectural jump delay slot.
assign recipe_fallback_taken =
    (uc_exec && i_first &&
     (i.ucode_action == RECIPE_ACTION_X87_OVERLAY) &&
     !x87_direct_taken) || rmw_fallback_delay_r;
assign gate_detect_cond = pe && (uc_buscode == BUSOP_SDEL) &&
                          !gate_in_progress && !desc_raw_hi[12] &&
                          (desc_raw_hi[11:8] == 4'hC);
assign gate_detect_now = uc_exec && gate_detect_cond;

// P2i Lab: no i_issue term (timing study 5, fe5-seqadv). seq_advance feeds only the
// sequential step (uaddr + 1) of the microsequencer's uaddr_next, and pb_slot, a later
// assignment there, overrides that step. Every issue has pb_slot: i_issue needs pb_issue_b23 or
// pb_issue (z486.sv), pb_issue_b23 needs pb_valid && (i_rni_delay || !uc_active), pb_issue
// needs pb_valid && pb_dead_slot && pb_b1_ready, and pb_slot = pb_valid && ((pb_dead_slot &&
// pb_b1_ready) || i_rni_delay || !uc_active) (hardwired_control.sv). So the term never chose an
// address, but it was the critical leg of the ROM address (i_issue -> seq_advance -> rom_addr
// -> M10K address register). Checked below and in microsequencer.sv ("P2I SEQADV MISMATCH").
assign seq_advance = (((uc_exec |
                        direct_wb_retire) |
                       (fault_suppress_delay_slot & !stall)) &
                      !halted && !repeat_active);

// synthesis translate_off
// P2i Lab: the old seq_advance, kept here only. Outside an issue cycle the removed term is 0,
// so the new step must be the old one; in an issue cycle microsequencer.sv checks that the ROM
// address does not depend on the step. Both sides read the current inputs only.
wire p2i_seq_adv_old = (((i_issue | uc_exec | direct_wb_retire) |
                         (fault_suppress_delay_slot & !stall)) & !halted && !repeat_active);
always @(posedge clk)
    if (reset_n && !i_issue && (seq_advance !== p2i_seq_adv_old))
        $fatal(1, "P2I SEQADV MISMATCH: seq_advance %b old %b outside an issue cycle (uc_exec %b wb_retire %b fsds %b stall %b halted %b repeat %b uc_addr %03x)",
               seq_advance, p2i_seq_adv_old, uc_exec, direct_wb_retire,
               fault_suppress_delay_slot, stall, halted, repeat_active, uc_addr);
// synthesis translate_on

// Fault redirects override the port-B continuation. A page fault has priority over a
// simultaneous segment/general-protection fault, matching the original tree.
always_comb begin
    seq_fault_redirect = '0;
    if (gp_fault_r) begin
        seq_fault_redirect.valid = 1'b1;
        seq_fault_redirect.target = gp_fault_double_r ? UADDR_DOUBLE_FAULT :
                                    (ss_fault_r ? UADDR_STACK_FAULT :
                                                  UADDR_GENERAL_FAULT1);
    end
    if (page_fault) begin
        seq_fault_redirect.valid = 1'b1;
        seq_fault_redirect.target = double_fault_start
                                  ? UADDR_DOUBLE_FAULT : UADDR_PAGE_FAULT;
    end
end

// Interrupt dispatch is a macro-instruction boundary redirect. The explicit
// page-fault gate preserves fault priority without feeding this command back
// into demand-memory control.
always_comb begin
    seq_boundary_redirect = '0;
    if (boundary_point) begin
        // Debug traps of the last instruction, then the next instruction's
        // breakpoint fault, then NMI, then INTR (486 PRM 9.8).
        if ((tf_trap_pending || dbg_data_trap || dbg_exec_fault) && !single_step) begin
            seq_boundary_redirect.valid = 1'b1;
            seq_boundary_redirect.target = tf_trap_pending ? UADDR_SINGLE_STEP
                                                           : UADDR_BREAKPOINT;
        end else if (nmi_request_active && !single_step) begin
            seq_boundary_redirect.valid = 1'b1;
            seq_boundary_redirect.target = UADDR_NMI;
        end else if (intr_pending && EFLAGS[9] && !single_step &&
                     !inhibit_interrupts) begin
            seq_boundary_redirect.valid = 1'b1;
            seq_boundary_redirect.target = UADDR_HARDWARE_IRQ;
        end
    end
end


wire fault_delivery_done = uc_exec &&
    ((uc_aluop == ALUJMP_USTEP_FAULT_DONE) ||
     (uc_dest == DEST_USTEP_FAULT_DONE));

// P2i Lab: the double fault of a fault raised by the microcode. The microcode's own tests
// (gates, selectors, descriptors: the PLA's redirects to 85A-871, 8BD's jump to 865) raise a
// contributory fault without the fault request above, so a fault met while a contributory
// fault or a page fault was being delivered was delivered after it, and without end when it
// met the same gate again (a #GP whose gate 13 is invalid or past the IDT limit). Every such
// fault, and the hardware #GP and #SS (85B, 863), passes 874, the common tail (its JNOFLT
// leaves there for a LAR/LSL/VERR/VERW probe). As in the Intel486 manual's double-fault table
// (contributory then contributory, page fault then contributory: #DF; such a fault while #DF is
// being delivered: shutdown), 874 then goes to the #DF entry 83F, which clears the error code
// and restores EIP, ESP and EFLAGS as for a hardware #DF (875, the delay slot, only adds to
// SIGMA), or, while #DF is being delivered, requests the reset of a shutdown. deliv_class_r is
// the class being delivered: set by the words that begin delivering a contributory fault or a
// page fault (876, the tail's SCNTFF; AA4, the private #GP of INT n; 824, #DE; 8EE, #PF) or #DF
// (83F), cleared when the delivery is done (as below) or at the next instruction. SCNTFF alone
// does not tell the class: the NMI (83C) and the task switch (9B2) execute it too. Once a
// shutdown has been requested (shutdown_r, until the reset the board then gives), 874 asks for
// neither: unlike a real 486, which stops, this processor goes on running until that reset.
localparam logic [1:0] DCLS_NONE    = 2'd0;
localparam logic [1:0] DCLS_CONTRIB = 2'd1;   // a contributory fault or a page fault
localparam logic [1:0] DCLS_DOUBLE  = 2'd2;   // #DF
reg  [1:0] deliv_class_r;
reg        shutdown_r;
wire       uc_fault_tail = uc_exec && (uc_addr == 12'h874) && !no_fault_flag;
assign     uc_double_ns = (uc_addr == 12'h874) && !no_fault_flag && (deliv_class_r == DCLS_CONTRIB) && !shutdown_r;      // (seqtgt)
assign     uc_double_now = uc_fault_tail && (deliv_class_r == DCLS_CONTRIB) && !shutdown_r;
wire       uc_triple_now = uc_fault_tail && (deliv_class_r == DCLS_DOUBLE) && !shutdown_r;
always_ff @(posedge clk) begin
    if (!reset_n || i_issue || (fault_delivery_done && !fd_fault))             // (dovst)
        deliv_class_r <= DCLS_NONE;
    else if (uc_exec && (uc_addr == UADDR_DOUBLE_FAULT))
        deliv_class_r <= DCLS_DOUBLE;
    else if (uc_exec && (deliv_class_r == DCLS_NONE) &&
             ((uc_addr == 12'h876) || (uc_addr == 12'hAA4) ||
              (uc_addr == UADDR_DIVIDE_ERROR) || (uc_addr == 12'h8EE)))
        deliv_class_r <= DCLS_CONTRIB;
end

// Interrupt paths clear delivery state only after committing handler CS/SS.
// A fault while #DF is being delivered requests processor reset.
always_ff @(posedge clk) begin
    if (!reset_n) begin
        fault_delivery_state <= FAULT_IDLE;
        fault_seen_r <= 1'b0;
        fault_combine_active <= 1'b0;
        gp_fault_double_r <= 1'b0;
        triple_fault_reset <= 1'b0;
        shutdown_r <= 1'b0;
    end else begin
        fault_seen_r <= fd_fault;                                              // (dovst)
        triple_fault_reset <= 1'b0;

        if (gp_fault_trigger)
            gp_fault_double_r <= double_fault_start;

        if (uc_exec && uc_aluop == ALUJMP_SCNTFF)
            fault_combine_active <= 1'b1;

        if (fault_start) begin
            case (fault_delivery_state)
                FAULT_IDLE: begin
                    fault_delivery_state <= FAULT_DELIVERING;
                    fault_combine_active <= 1'b0;
                end
                FAULT_DELIVERING: begin
                    if (fault_combine_active) begin
                        fault_delivery_state <= FAULT_DOUBLE;
                        fault_combine_active <= 1'b0;
                    end
                end
                default: begin
                    triple_fault_reset <= 1'b1;
                    shutdown_r <= 1'b1;
                end
            endcase
        end
        // P2i Lab: a fault raised by the microcode during a delivery (deliv_class_r above)
        if (uc_double_now) begin
            fault_delivery_state <= FAULT_DOUBLE;
            fault_combine_active <= 1'b0;
        end
        if (uc_triple_now) begin
            triple_fault_reset <= 1'b1;
            shutdown_r <= 1'b1;
        end

        if (fault_delivery_done && !fd_fault) begin                            // (dovst)
            fault_delivery_state <= FAULT_IDLE;
            fault_combine_active <= 1'b0;
        end
    end
end

// synthesis translate_off
reg trace_fault_state_en = 1'b0;
initial trace_fault_state_en = $test$plusargs("trace_fault_state");

always @(posedge clk) begin
    if (reset_n && trace_fault_state_en) begin
        if (fault_start)
            $display("%0t FAULT-START state=%0d combine=%b gp=%b ss=%b pf=%b div=%b uaddr=%03x CS:EIP=%04x:%08x addr=%08x",
                     $time, fault_delivery_state, fault_combine_active,
                     gp_fault_trigger, ss_segment_fault, page_fault, div_overflow, uc_addr,
                     CS, EIP, page_fault ? pg_cr2_out : IND);
        if (uc_exec && uc_aluop == ALUJMP_SCNTFF)
            $display("%0t FAULT-COMBINE state=%0d uaddr=%03x", $time,
                     fault_delivery_state, uc_addr);
        if (fault_delivery_done)
            $display("%0t FAULT-DONE state=%0d", $time, fault_delivery_state);
        if (triple_fault_reset)
            $display("%0t TRIPLE-FAULT RESET", $time);
        if (uc_double_now || uc_triple_now)
            $display("%0t UC-%s class=%0d state=%0d", $time, uc_double_now ? "DOUBLE" : "TRIPLE",
                     deliv_class_r, fault_delivery_state);
    end
end
// synthesis translate_on

// Macro-instruction execution lifecycle and architectural boundary handling.
// This state consumes sequencer events but does not select microcode addresses.
always_ff @(posedge clk) begin
    if (!reset_n) begin
        uc_active <= 1'b0;
        halted <= 1'b0;
        instr_eip_written <= 1'b0;
        dbg_first_done <= 1'b0;
        debug_ip <= 32'h0;
        gate_in_progress <= 1'b0;
        interrupt_entry <= 1'b0;
        tf_active_r <= 1'b0;
        tf_trap_suppress_r <= 1'b0;
    end else begin
        if (!stall)
            interrupt_entry <= 1'b0;

        // Interrupt dispatch owns this registered cleanup cycle before the
        // first handler uStep can execute.  Clear the RPTI ownership marker
        // from that local pulse rather than extending its input mux with the
        // live interrupt-recognition cone.
        if (interrupt_entry)
            instr_eip_written <= 1'b0;

        if (i_rni_delay && !stall && !page_fault) begin
            dbg_first_done <= 1'b1;
            if (single_step)
                halted <= 1'b1;
            if (!i_issue)
                uc_active <= 1'b0;
        end

        if (uc_exec) begin
            if ((uc_aluop == ALUJMP_PTSELE) && gate_in_progress)
                gate_in_progress <= 1'b0;

            if (i_rni && uc_active && !instr_eip_written && !any_fault) begin
                if (branch_ustep_redirect)
                    debug_ip <= ea_reg;
                else if (uc_dest == DEST_EIP || uc_dest == DEST_eIP)
                    debug_ip <= is_dword ? alu_result : {EIP[31:16], alu_result[15:0]};
                else
                    debug_ip <= EIP;
            end

            if (uc_dest == DEST_USTEP_RPTI_EIP)
                instr_eip_written <= 1'b1;

            if (i_rni && uc_active && instr_eip_written && !stall)
                uc_active <= 1'b0;  // RPTI restart

            if (gate_detect_now)
                gate_in_progress <= 1'b1;
        end

        if (direct_wb_retire && uc_active && !instr_eip_written && !any_fault)
            debug_ip <= EIP;

        fault_suppress_delay_slot <= any_fault || any_fault_r ||
                                     (fault_suppress_delay_slot && stall);

        if (i_issue) begin
            uc_active <= 1'b1;
            tf_active_r <= EFLAGS[8];
            tf_trap_suppress_r <=
                (i_bus.boundary_action == BOUNDARY_ACTION_LOAD_SS) ||
                (i_bus.boundary_action == BOUNDARY_ACTION_SOFT_INT) ||
                ((i_bus.boundary_action == BOUNDARY_ACTION_INTO) && EFLAGS[11]);
            instr_eip_written <= 1'b0;
            gate_in_progress <= 1'b0;
        end

        // A faulting instruction does not complete, so its single-step trap
        // is not taken: TF traps after the instruction re-executes. A fetch
        // fault belongs to an instruction that never issued and keeps the
        // previous one's trap.
        if (gp_fault_trigger || data_page_fault || div_overflow) begin
            tf_active_r <= 1'b0;
            tf_trap_suppress_r <= 1'b0;
        end

        if (q_flush && pe_mode_toggle_now)
            uc_active <= 1'b0;

        // Fetch faults may arrive while no uop is active.
        if (page_fault) begin
            uc_active <= 1'b1;
            latched_pf_code <= pg_fault_code;
            latched_pf_addr <= pg_cr2_out;
        end

        // Interrupt recognition is last so it overrides speculative successor state.
        if (boundary_point) begin
            if ((tf_trap_pending || dbg_data_trap || dbg_exec_fault) && !single_step) begin
                uc_active <= 1'b1;
                interrupt_entry <= 1'b1;
                tf_active_r <= 1'b0;
                tf_trap_suppress_r <= 1'b0;
            end else if (nmi_request_active && !single_step) begin
                uc_active <= 1'b1;
                interrupt_entry <= 1'b1;
            end else if (intr_pending && EFLAGS[9] && !single_step && !inhibit_interrupts) begin
                uc_active <= 1'b1;
                interrupt_entry <= 1'b1;
            end
        end
    end
end

// synthesis translate_off
always @(posedge clk)
    if (reset_n && throttle_parked_r && !d2_resident)
        $fatal(1, "throttle parked without a resident D2 successor");

// RPTI marks its restarted instruction by writing EIP before presenting an
// interrupt boundary. That ownership must not leak into interrupt delivery,
// where it suppresses the delivery routine's normal completion boundary.
reg interrupt_entry_check_r;
always @(posedge clk)
    interrupt_entry_check_r <= interrupt_entry;
always @(posedge clk)
    if (reset_n && interrupt_entry_check_r && instr_eip_written)
        $fatal(1, "restart EIP ownership leaked into interrupt delivery");
// synthesis translate_on


// Sequencer predicates are control state, not architectural flags.
always_ff @(posedge clk) begin
    if (!reset_n) begin
        misc1_flag <= 1'b0;
        misc2_flag <= 1'b0;
        error_code_flag <= 1'b0;
        interrupt_hw <= 1'b0;
    end else begin
        if (i_issue && !halted) begin
            misc1_flag <= 1'b0;
            misc2_flag <= 1'b0;
            error_code_flag <= 1'b0;
            interrupt_hw <= 1'b0;
        end
        if (uc_exec) begin
            case (uc_aluop)
                ALUJMP_SMISC1: misc1_flag <= 1'b1;
                ALUJMP_SMISC2: misc2_flag <= 1'b1;
                ALUJMP_CMISC2: misc2_flag <= 1'b0;
                ALUJMP_SERRCF: error_code_flag <= 1'b1;
                ALUJMP_SINTHW: interrupt_hw <= 1'b1;
                default: ;
            endcase
        end
    end
end


// synthesis translate_off
// P2I DOVST: the state as the former rule makes it, compared when somebody reads it: at a fault, at SCNTFF's word, at the delivery's end
logic [1:0] p2i_dv_st = 2'd0;
logic       p2i_dv_seen = 1'b0, p2i_dv_act = 1'b0;
longint     p2i_dv_n = 0, p2i_dv_cmp = 0;
wire        p2i_dv_look = any_fault || (uc_exec && (uc_aluop == ALUJMP_SCNTFF)) || fault_delivery_done || uc_fault_tail;
always @(posedge clk) begin
    if (!reset_n) begin p2i_dv_st <= FAULT_IDLE; p2i_dv_seen <= 1'b0; p2i_dv_act <= 1'b0; end
    else begin
        p2i_dv_seen <= any_fault;
        if (div_overflow) p2i_dv_n <= p2i_dv_n + 1;
        if (uc_exec && uc_aluop == ALUJMP_SCNTFF) p2i_dv_act <= 1'b1;
        if (any_fault && !p2i_dv_seen)
            case (p2i_dv_st)
                FAULT_IDLE: begin p2i_dv_st <= FAULT_DELIVERING; p2i_dv_act <= 1'b0; end
                FAULT_DELIVERING: if (p2i_dv_act) begin p2i_dv_st <= FAULT_DOUBLE; p2i_dv_act <= 1'b0; end
                default: ;
            endcase
        if (uc_double_now) begin p2i_dv_st <= FAULT_DOUBLE; p2i_dv_act <= 1'b0; end
        if (fault_delivery_done && !any_fault) begin p2i_dv_st <= FAULT_IDLE; p2i_dv_act <= 1'b0; end
        if (p2i_dv_look) begin
            p2i_dv_cmp <= p2i_dv_cmp + 1;
            if ({fault_delivery_state, fault_combine_active} !== {p2i_dv_st, p2i_dv_act})
                $fatal(1, "P2I DOVST MISMATCH: the delivery's state %0d (contributory %b), before %0d (%b), at word %03x",
                       fault_delivery_state, fault_combine_active, p2i_dv_st, p2i_dv_act, uc_addr);
        end
        if (div_ovf_r && ((uc_exec && (uc_aluop == ALUJMP_SCNTFF)) || fault_delivery_done || uc_fault_tail || gp_fault_trigger || page_fault))
            $fatal(1, "P2I DOVST: word %03x reads the delivery's state right behind a divide's overflow", uc_addr);
    end
end
final $display("[event_control] dovst coverage: divide overflows %0d, states compared %0d", p2i_dv_n, p2i_dv_cmp);
// synthesis translate_on

endmodule
