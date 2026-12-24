//
// Page Table Walker for 80386 Paging Unit
// Two-level page table walk: Page Directory Entry (PDE) -> Page Table Entry (PTE)
//
`timescale 1ns/1ns

// P2i Lab (walkq, 2026-12-16): WALKQ = 1 (the Fast core) is a shorter walk with the same result.
// - A page entry is written back only to set its Accessed or Dirty bit. The i486 does the same (its
//   manual: a TLB miss takes 13, 21 or 28 clocks, depending on whether the accessed and/or dirty bit
//   in neither, one or both of the page entries needs to be set in memory). The walk used to write
//   both entries every time: four clocks, and two writes on the memory bus.
// - It ends in its permission check when nothing has to be written.
// - The directory entry is asked for in the clock the request comes (PW_IDLE), or before it (the
//   paging unit, with the miss); the table entry in the clock the directory entry comes (chain_wait,
//   chain_index: the paging unit forms that address): no clock in PW_READ_PDE / PW_READ_PTE.
// +p2i_walkq_off (simulation): the walk as before. +p2i_walkq_break=N (simulation only, broken
// versions for the tests): 1, a write leaves a clear Dirty bit in memory; 2, a clear Accessed bit of
// the directory entry is left; 3, the table entry's index is the former walk's.
module paging_walker
    import z486_pkg::*;
#(
    parameter bit WALKQ = 1'b0
)
(
    input               clk,
    input               reset_n,

    // Request interface
    input               walk_request,
    input        [31:0] linear_addr,
    input               is_write,
    input        [1:0]  cpl,            // Current privilege level
    input        [31:0] cr3,            // Page directory base register
    input               wp_enable,      // CR0.WP - write protect

    // Result interface
    output reg          walk_done,
    output reg          walk_fault,
    output reg   [2:0]  fault_code,     // [2]=U, [1]=W, [0]=P
    output reg   [19:0] result_pfn,
    output reg          result_writable,
    output reg          result_user,
    output reg          result_dirty,

    // Memory interface for page table reads and write-backs
    output reg          mem_rd,
    output reg          mem_wr,
    output reg   [31:0] mem_addr,
    output reg   [31:0] mem_wdata,
    input        [31:0] mem_data,
    input               mem_ready,      // a write has ended
    input               mem_rd_ready,   // P2i Lab (walkrd): a read's data are here
    input               mem_pending,    // P2i Lab (walkq): a request of the walker is on its way
    output              chain_wait,     // P2i Lab (walkq): the directory entry is on its way; the table
                                        // entry is asked for with it
    output        [9:0] chain_index,    // P2i Lab (walkq): the table entry's index
    input               tables_new,     // P2i Lab (cr3walk): CR3 is loaded, or paging was switched, in this clock
    input               pg_new,         // P2i Lab (cr3walk): the second of them: the new CR0 stands for the first clock
    output              walk_old        // P2i Lab (cr3walk): that came behind this walk's start: what it finds belongs to the former tables
);

// Page walk state machine
typedef enum logic [3:0] {
    PW_IDLE,
    PW_READ_PDE,        // Issue PDE read
    PW_WAIT_PDE,        // Wait for PDE data
    PW_READ_PTE,        // Issue PTE read
    PW_WAIT_PTE,        // Wait for PTE data
    PW_CHECK_PERM,      // Check permissions before write-back
    PW_WRITE_PDE,       // Write back PDE with ACCESSED bit
    PW_WAIT_WR_PDE,     // Wait for PDE write completion
    PW_WRITE_PTE,       // Write back PTE with ACCESSED (+ DIRTY if write)
    PW_WAIT_WR_PTE,     // Wait for PTE write completion
    PW_DONE,            // Walk complete (success, after write-back)
    PW_FAULT            // Walk complete (fault, no write-back)
} pw_state_t;

pw_state_t state, next_state;

logic       walkq_off_sim = 1'b0;
logic [3:0] walkq_break_sim = 4'd0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_walkq_off")) walkq_off_sim = 1'b1;
    if (!$value$plusargs("p2i_walkq_break=%d", walkq_break_sim)) walkq_break_sim = 4'd0;
end
// synthesis translate_on
wire walkq = WALKQ && !walkq_off_sim;

// Latched request parameters
reg [31:0] saved_linear;
reg        saved_is_write;
reg [1:0]  saved_cpl;
reg [31:0] saved_cr3;
reg        saved_wp;

// Page directory entry and page table entry
reg [31:0] pde;
reg [31:0] pte;

localparam bit TRACE_PAGING_EN = 1'b0;

// Linear address components
wire [9:0] dir_index   = saved_linear[31:22];   // Page directory index
wire [9:0] table_index = saved_linear[21:12];   // Page table index

// PDE address = CR3[31:12] | dir_index << 2
wire [31:0] pde_addr = {saved_cr3[31:12], dir_index, 2'b00};

// PTE address = PDE[31:12] | table_index << 2
wire [31:0] pte_addr = {pde[31:12], table_index, 2'b00};

// Permission checking
wire pde_present  = pde[PTE_P];
wire pde_writable = pde[PTE_RW];
wire pde_user     = pde[PTE_US];

wire pte_present  = pte[PTE_P];
wire pte_writable = pte[PTE_RW];
wire pte_user     = pte[PTE_US];
wire pte_dirty    = pte[PTE_D];
wire pte_accessed = pte[PTE_A];

// Combined permissions (most restrictive of PDE and PTE)
wire combined_writable = pde_writable & pte_writable;
wire combined_user     = pde_user & pte_user;

// Access checking
wire is_user_mode = (saved_cpl == 2'd3);
wire user_access_ok = !is_user_mode || combined_user;
wire write_access_ok = !saved_is_write ||
                       combined_writable ||
                       (!is_user_mode && !saved_wp);

// P2i Lab (walkq): the entries with a bit to set in memory, and a walk with none
wire set_pde = !walkq || (!pde[PTE_A] && (walkq_break_sim != 4'd2));
wire set_pte = !walkq || !pte[PTE_A] ||
               (saved_is_write && !pte[PTE_D] && (walkq_break_sim != 4'd1));
wire done_in_check = !set_pde && !set_pte && user_access_ok && write_access_ok;
logic [9:0] prev_index_sim = 10'd0;
assign chain_index = (walkq_break_sim == 4'd3) ? prev_index_sim : table_index;
assign chain_wait  = walkq && (state == PW_WAIT_PDE) && mem_pending;

// State machine
always_ff @(posedge clk or negedge reset_n) begin
    if (!reset_n) begin
        state <= PW_IDLE;
        saved_linear <= 32'h0;
        saved_is_write <= 1'b0;
        saved_cpl <= 2'b00;
        saved_cr3 <= 32'h0;
        saved_wp <= 1'b0;
        pde <= 32'h0;
        pte <= 32'h0;
    end else begin
        state <= next_state;

        // Latch request parameters at start
        if (state == PW_IDLE && walk_request) begin
            saved_linear <= linear_addr;
            saved_is_write <= is_write;
            saved_cpl <= cpl;
            saved_cr3 <= cr3;
            saved_wp <= wp_enable;
        end

        // Latch PDE when memory returns
        if (state == PW_WAIT_PDE && mem_rd_ready) begin
            pde <= mem_data;
        end

        // Latch PTE when memory returns
        if (state == PW_WAIT_PTE && mem_rd_ready) begin
            pte <= mem_data;
        end
    end
end

// P2i Lab (cr3walk, a correction, both cores, 2026-12-24): THE PREFETCH'S PAGE WALK BESIDE A LOAD OF CR3. The microcode does not wait for that walk: it went on
// with the former tables and ended behind the load, which had emptied the TLB. Its answer went into the empty TLB and stayed there: a read of the next
// linear page gave the page of the address space that had been left. (An ordinary kernel has the same pages behind its MOV CR3 in every address space
// and does not meet it.) It was so in z486 before our changes. Such an answer does not enter the TLB now, and the prefetch's line is looked up again
// (paging_unit.sv, PG_PF_WALKING). Found by random programs of level 0 code; tests/p2i/p2i_cr3walk. Check "P2I CR3WALK" (paging_unit.sv): no entry from
// another CR3 enters the TLB. +p2i_cr3walk_off (simulation): as before (the check is silent). +p2i_cr3walk_break=N (simulation only, broken versions for
// the tests): 1, the TLB takes the answer; 2, the prefetch takes it; 3, a refusal in the first clock of a new CR0 counts (a page fault though paging is off).
logic cr3walk_off_sim = 1'b0, pgnew_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_cr3walk_off")) cr3walk_off_sim = 1'b1;
int p2i_cb_v;
initial if ($value$plusargs("p2i_cr3walk_break=%d", p2i_cb_v)) pgnew_break_sim = (p2i_cb_v == 3);
// synthesis translate_on
reg old_r;
always_ff @(posedge clk or negedge reset_n)
    if (!reset_n)
        old_r <= 1'b0;
    else if (state == PW_IDLE)
        old_r <= walk_request && tables_new;        // a walk that starts in this very clock takes the former CR3
    else if (tables_new)
        old_r <= 1'b1;
// (A load of CR3 is seen here in the clock before the new value stands, a new CR0 in its first clock: a walk that ends in that very clock is a former one too.)
assign walk_old = (old_r || (pg_new && !pgnew_break_sim)) && !cr3walk_off_sim;

// synthesis translate_off
// (rmwwalk) the entries that the walk has read, keeps and will write
wire p2i_has_pde = set_pde && ((state == PW_READ_PTE) || (state == PW_WAIT_PTE) || (state == PW_CHECK_PERM));
wire p2i_has_pte = set_pte && ((state == PW_CHECK_PERM) || (state == PW_WRITE_PDE) || (state == PW_WAIT_WR_PDE));
// synthesis translate_on

// Next state logic
always_comb begin
    next_state = state;

    case (state)
        PW_IDLE: begin
            if (walk_request)
                next_state = walkq ? PW_WAIT_PDE : PW_READ_PDE;
        end

        PW_READ_PDE: begin
            next_state = PW_WAIT_PDE;
        end

        PW_WAIT_PDE: begin
            if (mem_rd_ready) begin
                if (!mem_data[PTE_P])
                    next_state = PW_FAULT;      // PDE not present
                else if (walkq)
                    next_state = PW_WAIT_PTE;   // PDE OK, the PTE is asked for (chain_wait)
                else
                    next_state = PW_READ_PTE;   // PDE OK, read PTE
            end
        end

        PW_READ_PTE: begin
            next_state = PW_WAIT_PTE;
        end

        PW_WAIT_PTE: begin
            if (mem_rd_ready) begin
                if (!mem_data[PTE_P])
                    next_state = PW_FAULT;      // PTE not present
                else
                    next_state = PW_CHECK_PERM; // Check permissions before write-back
            end
        end

        PW_CHECK_PERM: begin
            // Permission check: only write back A/D bits if access is permitted
            if (!user_access_ok || !write_access_ok)
                next_state = PW_FAULT;          // Protection fault, no write-back
            else if (done_in_check)
                next_state = PW_IDLE;           // P2i Lab (walkq): both entries are right, the walk is over
            else if (!set_pde)
                next_state = PW_WRITE_PTE;
            else
                next_state = PW_WRITE_PDE;      // Permissions OK, write back A/D bits
        end

        PW_WRITE_PDE: begin
            next_state = PW_WAIT_WR_PDE;
        end

        PW_WAIT_WR_PDE: begin
            if (mem_ready)
                next_state = set_pte ? PW_WRITE_PTE : PW_DONE;
        end

        PW_WRITE_PTE: begin
            next_state = PW_WAIT_WR_PTE;
        end

        PW_WAIT_WR_PTE: begin
            if (mem_ready)
                next_state = PW_DONE;
        end

        PW_DONE: begin
            next_state = PW_IDLE;
        end

        PW_FAULT: begin
            next_state = PW_IDLE;
        end

        default: next_state = PW_IDLE;
    endcase
end

// Output logic
always_comb begin
    // Defaults
    walk_done = 1'b0;
    walk_fault = 1'b0;
    fault_code = 3'b000;
    mem_rd = 1'b0;
    mem_wr = 1'b0;
    mem_addr = 32'h0;
    mem_wdata = 32'h0;
    result_pfn = 20'h0;
    result_writable = 1'b0;
    result_user = 1'b0;
    result_dirty = 1'b0;

    case (state)
        PW_IDLE: begin
            // P2i Lab (walkq): the directory entry of the request (saved_* take it on this edge)
            mem_rd = walkq && walk_request;
            mem_addr = {cr3[31:12], linear_addr[31:22], 2'b00};
        end

        PW_READ_PDE: begin
            mem_rd = 1'b1;
            mem_addr = pde_addr;
        end

        PW_WAIT_PDE: begin
            // Hold request intent stable through the response cycle. The
            // paging-unit pending bit prevents reissue, so feeding mem_ready
            // back into these outputs only creates a cache-response control
            // path into unrelated request registers.
            mem_rd = 1'b1;
            mem_addr = pde_addr;
        end

        PW_READ_PTE: begin
            mem_rd = 1'b1;
            mem_addr = pte_addr;
        end

        PW_WAIT_PTE: begin
            mem_rd = 1'b1;
            mem_addr = pte_addr;
        end

        PW_CHECK_PERM: begin
            // Pure transition state — walk_done/walk_fault signaled in PW_FAULT or PW_DONE
            // P2i Lab (walkq): or here, when no entry has to be written back
            walk_done = done_in_check;
            result_pfn = pte[31:12];
            result_writable = combined_writable;
            result_user = combined_user;
            result_dirty = pte_dirty || saved_is_write;
        end

        PW_WRITE_PDE: begin
            mem_wr = 1'b1;
            mem_addr = pde_addr;
            mem_wdata = pde | (32'h1 << PTE_A);  // Set ACCESSED bit
        end

        PW_WAIT_WR_PDE: begin
            mem_wr = 1'b1;
            mem_addr = pde_addr;
            mem_wdata = pde | (32'h1 << PTE_A);
        end

        PW_WRITE_PTE: begin
            mem_wr = 1'b1;
            mem_addr = pte_addr;
            // Set ACCESSED, and DIRTY if this is a write access
            mem_wdata = pte | (32'h1 << PTE_A) | (saved_is_write ? (32'h1 << PTE_D) : 32'h0);
        end

        PW_WAIT_WR_PTE: begin
            mem_wr = 1'b1;
            mem_addr = pte_addr;
            mem_wdata = pte | (32'h1 << PTE_A) |
                        (saved_is_write ? (32'h1 << PTE_D) : 32'h0);
        end

        PW_DONE: begin
            // Walk succeeded with write-back complete
            walk_done = 1'b1;
            result_pfn = pte[31:12];
            result_writable = combined_writable;
            result_user = combined_user;
            result_dirty = pte_dirty || saved_is_write;  // Updated after write-back
        end

        PW_FAULT: begin
            walk_done = 1'b1;
            walk_fault = 1'b1;
            // Determine fault code based on what failed
            if (!pde_present) begin
                fault_code[PF_P] = 1'b0;  // PDE not present
            end else if (!pte_present) begin
                fault_code[PF_P] = 1'b0;  // PTE not present
            end else begin
                fault_code[PF_P] = 1'b1;  // Protection violation
            end
            fault_code[PF_W] = saved_is_write;
            fault_code[PF_U] = is_user_mode;

        end

        default: ;
    endcase
end

// synthesis translate_off
always @(posedge clk) if (state == PW_WAIT_PTE) prev_index_sim <= table_index;   // (walkq, broken version 3)
// synthesis translate_on

endmodule
