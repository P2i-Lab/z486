//
// Interrupt Latches
// Architectural interrupt latches and the STI/MOV SS interrupt shadow
//
module interrupt_controller
    import z486_pkg::*;
(
    input  logic       clk,
    input  logic       reset_n,
    input  logic       intr,
    input  logic       nmi,
    input  logic       iflag,
    input  logic       i_rni,
    input  logic       shadow_start,
    input  logic       ss_hold,            // P2i Lab (sshold): MOV SS / POP SS in EX: NMI waits too
    input  logic       uc_exec,
    input  logic [6:0] uc_aluop,
    input  logic       nmi_accept_boundary,
    input  logic       xfer_undo,          // P2i Lab (xlevt, z486.sv): the event just taken becomes the fault of the transfer before it
    output logic       intr_pending,
    output logic       nmi_request_active,
    output logic       interrupt_pending,
    output logic       inhibit_interrupts
);

logic intr_latch_inhibit;
logic popfint_break_sim = 1'b0;
// synthesis translate_off
initial popfint_break_sim = $test$plusargs("p2i_popfint_break");
// synthesis translate_on
logic nmi_pending;
logic nmi_blocked;
logic nmi_prev;

// P2i Lab (nmikeep, 2026-12-22): an NMI that comes while another one's handler runs was lost. One is kept until the handler's IRET
// (80386 and 486 data sheets; a later processor does it). +p2i_evfix_off=400 (simulation only): as before.
logic nmikeep_off_sim = 1'b0;
// synthesis translate_off
logic [12:0] evfix_off_sim = 13'd0;
initial begin
    if (!$value$plusargs("p2i_evfix_off=%h", evfix_off_sim)) evfix_off_sim = 13'd0;
    nmikeep_off_sim = evfix_off_sim[10];
end
// synthesis translate_on
wire nmi_edge = nmi && !nmi_prev && !(nmi_blocked && nmikeep_off_sim);

assign nmi_request_active = (nmi_pending || nmi_edge) && !nmi_blocked && !ss_hold;
assign interrupt_pending = nmi_request_active || (intr_pending && iflag);

always_ff @(posedge clk) begin
    if (!reset_n) begin
        nmi_prev             <= 1'b0;
        nmi_pending          <= 1'b0;
        nmi_blocked          <= 1'b0;
        intr_pending         <= 1'b0;
        intr_latch_inhibit   <= 1'b0;
        inhibit_interrupts   <= 1'b0;
    end else begin
        nmi_prev <= nmi;
        if (nmi_edge && !nmi_accept_boundary)
            nmi_pending <= 1'b1;

        // INTR is level-sensitive. CINTLA suppresses re-latching until the
        // external request is deasserted.
        if (!intr)
            intr_latch_inhibit <= 1'b0;
        // P2i Lab (popfint): INTR was only latched while IF was 1, so that after a POPF that sets IF the waiting interrupt was
        // seen one instruction late, or never when that instruction was a CLI. The request is now registered whatever IF is (each
        // use looks at IF). While IF = 1 it is held until the acknowledge, as before; while IF = 0 it follows INTR, so that
        // a request that is masked at the controller in the meantime leaves no interrupt behind.
        intr_pending <= (intr && !intr_latch_inhibit && (iflag || !popfint_break_sim)) ||
                        (intr_pending && (iflag || popfint_break_sim));

        if (shadow_start)
            inhibit_interrupts <= 1'b1;
        else if (i_rni && inhibit_interrupts)
            inhibit_interrupts <= 1'b0;

        if (uc_exec) begin
            case (uc_aluop)
                ALUJMP_CLRNMI: nmi_blocked <= 1'b0;
                ALUJMP_SETNMI: nmi_blocked <= 1'b1;
                ALUJMP_CINTLA: begin
                    intr_pending       <= 1'b0;
                    intr_latch_inhibit <= 1'b1;
                end
                default: ;
            endcase
        end

        if (nmi_accept_boundary)
            nmi_pending <= 1'b0;
        // P2i Lab (xlevt): an NMI taken there was not delivered (its first word, SETNMI, stands in EX): it waits for the next boundary
        if (xfer_undo && (uc_aluop == ALUJMP_SETNMI)) begin
            nmi_blocked <= 1'b0;
            nmi_pending <= 1'b1;
        end
    end
end

endmodule
