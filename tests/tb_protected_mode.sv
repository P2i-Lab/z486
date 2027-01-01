`timescale 1ns/1ns


/* verilator lint_off SYNCASYNCNET */

module tb_protected_mode #(
    parameter ENABLE_X87 = 0,
    parameter ENABLE_SHARED_MAILBOX = 0,
    parameter MEM_SIZE = 1 << 19,
    parameter DCACHE_SET_BITS = 7,
    parameter DCACHE_LINE_WRAP = 1
);
    // Segment cache array indices (from z486_pkg)
    localparam SEG_ES = 0, SEG_CS = 1, SEG_SS = 2, SEG_DS = 3;
    localparam SEG_FS = 4, SEG_GS = 5, SEG_IDT = 6, SEG_TR = 8, SEG_GDT = 10;
    // Clock and reset
    reg clk = 0;
    always #5 clk <= ~clk;  // 100 MHz clock

    reg reset_n = 0;

    // Test control
    int max_cycles = 10_000_000;
    int cycle = 0;
    bit stop_on_hlt = 1'b1;

    // CPU bus interface (32-bit, ready/valid)
    wire [31:2] addr;       // 4-byte aligned address
    wire [3:0]  be;         // Byte enables
    wire [7:0]  burstcount;
    wire [31:0] dout;       // Data output from CPU
    wire        valid, write, io;
    reg  [31:0] din;        // Data input to CPU
    // P2i Lab (ramin): the memory's own output, as the whole machine gives it beside din (DIN_MEM = 1): the same dword in the clock in
    // which one comes from the RAM, nonsense in every other clock and for every other answer (I/O, the VGA window, beyond the memory)
    reg         din_ram_r = 1'b0;
    wire [31:0] din_mem = (resp_valid && din_ram_r) ? din : (din ^ 32'h5AC3_96F1);
    reg   [1:0] ram_size_tb = (MEM_SIZE > 32'h0400_0000) ? 2'd3 : (MEM_SIZE > 32'h0200_0000) ? 2'd2 : (MEM_SIZE > 32'h0100_0000) ? 2'd1 : 2'd0;
    reg         resp_valid;
    reg  [31:0] dma_addr = 32'h0;               // P2i Lab (dmafill): +dma_period, at the end
    reg         dma_valid = 1'b0;
    reg         intr = 0;
    reg         nmi = 0;
    wire        inta;
    wire        triple_fault_reset;
    localparam int MEM_ARR = (MEM_SIZE < 32'h0040_0000) ? 32'h0040_0000 : MEM_SIZE;      // (swA)
    int unsigned mem_lim = MEM_SIZE;                                                      // (swA) +mem_4m, +a20_port, +a20_off: 4 MB
    reg         ready_r;
    // P2i Lab (swA): the A20 gate at port 92h, as the board has it
    bit         a20_port = 1'b0;
    reg         a20_gate = 1'b1;
    int         a20_lead = 2, a20_wait = 5, a20_cnt = 0;
    wire        a20_sel  = a20_port && valid && io && write && !inta && (addr[31:2] == 30'h24) && be[2];
    // P2i Lab (vpost): +mem_vga_post=N: the board's answers to posted video writes, beside whatever the memory does (MiSTer's main_memory.sv): 1, post_ready in the clock in which
    // the write is seen; 2, at random post_ready alone, ready alone, both, or neither (the write waits); 3, the same, seldom. Without it a posted write is an ordinary one
    wire        cpu_posted;
    int         mem_vga_post = 0;
    initial if (!$value$plusargs("mem_vga_post=%d", mem_vga_post)) mem_vga_post = 0;
    reg  [15:0] vp_l = 16'hACE1;
    always @(posedge clk) vp_l <= {vp_l[14:0], vp_l[15] ^ vp_l[13] ^ vp_l[12] ^ vp_l[10]};
    wire        vp_mine = (mem_vga_post != 0) && cpu_posted;
    wire        vp_go   = (mem_vga_post != 3) || (vp_l[6:4] == 3'd0);
    wire        vp_post_ready = vp_mine && ((mem_vga_post == 1) || (vp_go && vp_l[0]));
    wire        vp_ready      = vp_mine && (mem_vga_post != 1) && vp_go && vp_l[1];
    wire        ready    = vp_mine ? vp_ready : (ready_r && !(a20_sel && (a20_cnt < a20_wait + a20_lead)));
    longint     a20_n [0:9] = '{default: 0};
    initial begin
        a20_port = $test$plusargs("a20_port");
        if ($test$plusargs("a20_off")) a20_gate = 1'b0;
        void'($value$plusargs("a20_lead=%d", a20_lead));
        void'($value$plusargs("a20_wait=%d", a20_wait));
        if ($test$plusargs("a20_port") || $test$plusargs("a20_off") || $test$plusargs("mem_4m")) mem_lim = MEM_ARR;
    end
    function automatic logic [31:0] io_word(input logic [15:0] p);
        io_word = (p == 16'h00FC) ? cycle : ((p == 16'h0090) && a20_port) ? {8'hFF, 6'd0, a20_gate, 1'b0, 16'hFFFF} : 32'hFFFFFFFF;
    endfunction
    always @(posedge clk) if (reset_n) begin
        if (!a20_sel || ready) a20_cnt <= 0;
        else                   a20_cnt <= a20_cnt + 1;
        if (a20_sel && (a20_cnt == a20_wait - 1)) begin
            a20_gate <= dout[17];
            if (a20_gate != dout[17]) a20_n[0] <= a20_n[0] + 1;
        end
        // with the gate off (a clock after it moved: a20_r) no write may leave with bit 20; a read may: a line asked for before
        if (!dut.a20_r && !a20_gate && valid && ready && !io && !inta && addr[20]) begin
            if (write) $fatal(1, "P2I A20GATE: a write to %08x leaves the processor while the gate is off", {addr, 2'b00});
            a20_n[1] <= a20_n[1] + 1;
        end
        // coverage: what the core's own mask changed
        if (!dut.a20_r) begin
            if (dut.memory_inst.cache_unit_inst.fast_store_accepted && dut.memory_inst.cache_unit_inst.fast_store_phys_addr_raw[20]) a20_n[2] <= a20_n[2] + 1;
            if (dut.memory_inst.cache_unit_inst.dcache_vipt_resolve_valid && dut.memory_inst.cache_unit_inst.dcache_vipt_resolve_phys_addr_raw[20]) begin
                a20_n[3] <= a20_n[3] + 1;
                if (dut.memory_inst.cache_unit_inst.dcache_vipt_resolve_hit) a20_n[4] <= a20_n[4] + 1;
            end
            if (dut.memory_inst.cache_unit_inst.normal_cache_req && !dut.memory_inst.cache_unit_inst.fast_store_valid && dut.memory_inst.cache_unit_inst.dcache_req_phys_addr_raw[20]) begin
                if (dut.memory_inst.cache_unit_inst.dcache_req_write ? dut.memory_inst.cache_unit_inst.dcache_cpu_wr_ready : dut.memory_inst.cache_unit_inst.dcache_cpu_ready)
                    a20_n[dut.memory_inst.cache_unit_inst.dcache_req_write ? 5 : 6] <= a20_n[dut.memory_inst.cache_unit_inst.dcache_req_write ? 5 : 6] + 1;
            end
            if (dut.memory_inst.cache_unit_inst.icache_req_valid && dut.memory_inst.cache_unit_inst.icache_req_accepted && dut.memory_inst.cache_unit_inst.icache_req_phys_addr_raw[20]) a20_n[7] <= a20_n[7] + 1;
            if (dut.memory_inst.cache_unit_inst.dcache_req_valid && !dut.memory_inst.cache_unit_inst.normal_cache_req && !dut.memory_inst.cache_unit_inst.dcache_req_is_io &&
                dut.memory_inst.cache_unit_inst.dcache_req_phys_addr_raw[20]) a20_n[8] <= a20_n[8] + 1;
            if (dut.fmv_vid_push && dut.fmv_page_r[8]) a20_n[9] <= a20_n[9] + 1;
        end
    end
    final if (a20_port || !a20_gate)
        $display("[TB] a20: changes %0d, bus reads with bit 20 and the gate off %0d; masked by the core: direct stores %0d, direct loads %0d (hits %0d), stores of the paging unit %0d, its loads %0d, code lines %0d, clocks of its other requests %0d, video double words %0d",
                 a20_n[0], a20_n[1], a20_n[2], a20_n[3], a20_n[4], a20_n[5], a20_n[6], a20_n[7], a20_n[8], a20_n[9]);

    // P2i Lab (ferr13, 2026-12-24): THE BOARD'S COPROCESSOR ERROR LOGIC, as the machine's system.sv has it: +ferr_irq13: a rise of FERR# sets the line of IRQ 13, which asks for
    // interrupt 75h until it is acknowledged; a write to port F0h takes the line away and sets IGNNE# if FERR# is up; IGNNE# falls with FERR#. The PC's interrupt
    // controller forgets a request whose line falls before it is acknowledged: a CPU that comes too late gets vector 77h (IRQ 15). An interrupt of the bench's own (port E8,
    // +fuzz_irq_period) goes first, as IRQ 0 does. +ferr_lat=N: clocks from FERR#'s rise to INTR (default 8); +ferr_ilat=N: from the OUT to its effect (default 2).
    // IN from port F0h: 5Ah, acknowledged requests, rises of FERR#, then bit 3 the request, 2 the line, 1 IGNNE#, 0 FERR# (without the switch all ones, as before).
    bit          ferr_on = 1'b0;
    int unsigned ferr_lat = 8, ferr_ilat = 2;
    wire         x87_ferr;
    reg          ferr_d = 1'b0, ferr_irq = 1'b0, ferr_irr = 1'b0, ferr_ign = 1'b0, ferr_f0 = 1'b0, ferr_ack = 1'b0, ferr_inta = 1'b0;
    int unsigned ferr_cnt = 0, ferr_icnt = 0, ferr_gap = 0, ferr_spur = 0;
    longint      ferr_rises = 0, ferr_acks = 0, ferr_outs = 0, ferr_ign_n = 0, ferr_up_n = 0;
    initial begin
        ferr_on = $test$plusargs("ferr_irq13");
        void'($value$plusargs("ferr_lat=%d", ferr_lat));
        void'($value$plusargs("ferr_ilat=%d", ferr_ilat));
    end
    wire         ferr_req = ferr_irr && (ferr_cnt == 0);
    wire         intr_pin = ferr_on ? ((intr || ferr_req) && (ferr_gap == 0)) : intr;       // (low for some clocks behind an acknowledge, as the controller's output)
    always @(posedge clk) if (ferr_on) begin
        ferr_d <= x87_ferr && reset_n;
        if (ferr_gap != 0) ferr_gap <= ferr_gap - 1;
        if (ferr_cnt != 0) ferr_cnt <= ferr_cnt - 1;
        if (reset_n && x87_ferr && !ferr_d) begin
            ferr_irq <= 1'b1;
            if (!ferr_irq) begin ferr_irr <= 1'b1; ferr_cnt <= ferr_lat; end
            ferr_rises <= ferr_rises + 1;
            if ($test$plusargs("trace_io")) $display("[TB] FERR# up at cycle %0d", cycle);
        end
        if (ferr_ack) begin ferr_irr <= 1'b0; ferr_acks <= ferr_acks + 1; end
        if (ferr_inta) ferr_gap <= 4;
        if (ferr_icnt != 0) ferr_icnt <= ferr_icnt - 1;
        if (ferr_f0) begin ferr_icnt <= ferr_ilat; ferr_outs <= ferr_outs + 1; end
        if (!x87_ferr) ferr_ign <= 1'b0;
        if ((ferr_icnt == 1) || (ferr_f0 && (ferr_ilat == 0))) begin
            ferr_irq <= 1'b0; ferr_irr <= 1'b0; ferr_ign <= x87_ferr;
        end
        if (ferr_ign) ferr_ign_n <= ferr_ign_n + 1;
        if (x87_ferr) ferr_up_n <= ferr_up_n + 1;
    end
    final if (ferr_on) $display("[TB] ferr coverage: FERR# rose %0d times (up for %0d clocks), interrupts 75h %0d, 77h %0d, writes to F0h %0d, clocks with IGNNE# %0d",
                                ferr_rises, ferr_up_n, ferr_acks, ferr_spur, ferr_outs, ferr_ign_n);
    function automatic logic [31:0] io_rd(input logic [15:0] p);
        io_rd = ((p == 16'h00FC) || ((p == 16'h0090) && a20_port)) ? io_word(p) :           // (swA)
                (ferr_on && (p == 16'h00F0)) ? {8'h5A, ferr_acks[7:0], ferr_rises[7:0], 4'd0, ferr_irr, ferr_irq, ferr_ign, x87_ferr} : 32'hFFFFFFFF;
    endfunction

    // P2i Lab (2026-12-24): the menu's CPU Speed: +cpu_speed=N (0 full, 1 15 MHz, 2 30, 3 56, 4 to 7: 6, 5, 4, 3 MHz);
    // +cpu_speed_fuzz=P: every P clocks full, 15, 30 or 56 MHz, by a counter of its own ($urandom would move the random interrupts)
    logic  [2:0] p2i_speed = 3'd0;
    int unsigned p2i_speed_fuzz = 0, p2i_speed_cnt = 0;
    logic [15:0] p2i_speed_l = 16'hB5A1;
    initial begin
        void'($value$plusargs("cpu_speed=%d", p2i_speed));
        void'($value$plusargs("cpu_speed_fuzz=%d", p2i_speed_fuzz));
    end
    always @(posedge clk) if (reset_n && (p2i_speed_fuzz != 0)) begin
        p2i_speed_cnt <= (p2i_speed_cnt + 1 >= p2i_speed_fuzz) ? 0 : p2i_speed_cnt + 1;
        p2i_speed_l   <= {p2i_speed_l[14:0], p2i_speed_l[15] ^ p2i_speed_l[13] ^ p2i_speed_l[12] ^ p2i_speed_l[10]};
        if (p2i_speed_cnt == 0) p2i_speed <= {1'b0, p2i_speed_l[4], p2i_speed_l[9]};
    end

    // Instantiate the z486 CPU
    z486 #(
        .ENABLE_X87(ENABLE_X87),
        .ENABLE_SHARED_MAILBOX(ENABLE_SHARED_MAILBOX),
        .DCACHE_SET_BITS(DCACHE_SET_BITS),
        .DCACHE_LINE_WRAP(DCACHE_LINE_WRAP),
        .DIN_MEM(1),
        .POST_BUS(1)                                 // P2i Lab (vpost)
    ) dut (
        .clk(clk),
        .reset_n(reset_n),
        .addr(addr),
        .be(be),
        .burstcount(burstcount),
        .line_read(),
        .ram_size(ram_size_tb),
        .din_mem(din_mem),
        .din(din),
        .line_din(128'd0),
        .dout(dout),
        .valid(valid),
        .write(write),
        .io(io),
        .ready(ready),
        .resp_valid(resp_valid),
        .line_resp_valid(1'b0),
        .posted(cpu_posted),                         // P2i Lab (vpost)
        .post_ready(vp_post_ready),
        .intr(intr_pin),
        .nmi(nmi),
        .inta(inta),
        .x87_ferr(x87_ferr),
        .x87_ignne(ferr_ign),
        .snoop_addr(dma_addr),
        .snoop_valid(dma_valid),
        .a20_enable(a20_gate),                       // P2i Lab (swA)
        .cpu_speed_sel(p2i_speed),
        .pace_sel(2'd0),
        .fast_off_req(1'b0),
        .cache_off_req(1'b0),
        .x87_off_req(1'b0),
        .single_step(1'b0), // Continuous execution
        .dbg_CS(),
        .dbg_EIP(),
        .dbg_pe(),
        .dbg_vm(),
        .dbg_x87_state(),
        .triple_fault_reset(triple_fault_reset)
    );

`include "m0_profile.svh"

    // The regular tests use 512KB. Snapshot replay overrides this parameter
    // with the captured physical-memory size.
    reg [7:0] mem [0:MEM_ARR-1];

    // Instruction counting
    wire instruction_boundary = dut.uc_is_rni && dut.uc_active;
    // The current instruction ran the HLTS bus cycle (it really halted).
    reg hlt_halted = 1'b0;
    always @(posedge clk) begin
        if (dut.i_issue && !dut.stall)
            hlt_halted <= 1'b0;
        else if (dut.uc_exec && dut.uc_buscode == 6'h3C)   // BUSOP_HLTS
            hlt_halted <= 1'b1;
    end
    reg prev_instruction_boundary = 0;
    longint instruction_count = 0;
    longint x87_command_count = 0;
    longint x87_direct_load_count = 0;
    longint x87_control_busy_cycles = 0;
    longint x87_executor_busy_cycles = 0;
    longint x87_wait_stall_cycles = 0;
    longint x87_fop_count [0:2047];
    longint x87_direct_load_fop_count [0:2047];
    longint x87_exec_start_count [0:15];
    longint x87_exec_busy_count [0:15];
    longint cpu_entry_count [0:4095];
    longint cpu_entry_cycles [0:4095];
    longint cpu_entry_mem_stall [0:4095];
    longint cpu_entry_x87_stall [0:4095];
    longint cpu_entry_frontend_wait [0:4095];
    longint cpu_opcode_count [0:255];
    longint cpu_opcode_cycles [0:255];
    longint cpu_hardwired_count [0:1];
    longint cpu_hardwired_cycles [0:1];
    longint cpu_commit_count [0:7];
    longint cpu_commit_cycles [0:7];
    longint cpu_stall_cycles [0:9];
    longint cpu_load_chain [0:11];
    longint cpu_load_intervals [0:16];
    longint cpu_load_issue [0:7];
    longint cpu_load_result [0:7];
    longint cpu_load_successor [0:1][0:3];
    longint cpu_load_path_interval [0:2][0:16];
    longint cpu_load_path_successor_count [0:2][0:3];
    longint cpu_load_path_successor_cycles [0:2][0:3];
    longint cpu_load_form_count [0:2][0:1][0:2][0:2][0:3];
    longint cpu_load_form_cycles [0:2][0:1][0:2][0:2][0:3];
    longint cpu_load_next_entry_count [0:2][0:4095];
    longint cpu_load_next_entry_cycles [0:2][0:4095];
    longint cpu_branch_result [0:7];
    longint cpu_rep_elements [0:4];
    longint cpu_x87_wait_reason [0:7];
    longint cpu_store_intervals [0:16];
    longint cpu_store_states [0:9];
    longint cpu_store_next_entry [0:4095];
    longint cpu_store_next_opcode [0:255];
    longint cpu_store_next_entry_gap [0:4095][0:3];
    longint cpu_store_next_opcode_gap [0:255][0:3];
    longint cpu_current_start;
    logic [11:0] cpu_current_entry;
    logic [7:0] cpu_current_opcode;
    logic cpu_current_hardwired;
    logic [2:0] cpu_current_commit;
    logic [7:0] cpu_current_load_dst_mask;
    logic cpu_current_load_direct;
    logic [1:0] cpu_current_load_path;
    logic cpu_current_load_addr32;
    logic [1:0] cpu_current_load_size;
    logic [1:0] cpu_current_load_ea_class;
    logic [1:0] cpu_current_load_alignment;
    logic cpu_profile_active;
    event load_snapshot_x87_state;
    event clear_x87_regs;                                  // P2i Lab (+reset_at with +rstx_clear)

    // Snapshot-only CPU profiler. Attribute issue-to-issue time to the older
    // instruction and separately count mutually exclusive pipeline states.
    always @(posedge clk) begin
        if (reset_n && $test$plusargs("profile_cpu")) begin
            if (cpu_profile_active && (cpu_current_entry == 12'h013)) begin
                if (dut.i_issue)
                    cpu_store_states[0] += 1;
                else if (dut.stall_mem)
                    cpu_store_states[1] += 1;
                else if (dut.stall_wio || dut.stall_x87_direct)
                    cpu_store_states[2] += 1;
                else if (1'b0)
                    cpu_store_states[3] += 1;
                else if (dut.throttle_parked_r)
                    cpu_store_states[4] += 1;
                else if (!dut.pb_valid)
                    cpu_store_states[5] += 1;
                else if (!dut.d2_ready)
                    cpu_store_states[6] += 1;
                else if (dut.hardwired_control_inst.recipe_state.slot_has_work)
                    cpu_store_states[7] += 1;
                else if (!dut.uc_active)
                    cpu_store_states[8] += 1;
                else
                    cpu_store_states[9] += 1;
            end

            if (dut.i_issue) begin
                if (cpu_profile_active) begin
                    cpu_entry_cycles[cpu_current_entry] += cycle - cpu_current_start;
                    cpu_opcode_cycles[cpu_current_opcode] += cycle - cpu_current_start;
                    cpu_hardwired_cycles[cpu_current_hardwired] += cycle - cpu_current_start;
                    cpu_commit_cycles[cpu_current_commit] += cycle - cpu_current_start;
                    if (cpu_current_entry == 12'h019) begin
                        automatic logic load_data_dependency;
                        automatic logic load_ea_dependency;
                        automatic int load_dependency;
                        automatic int load_interval;
                        if ((cycle - cpu_current_start) >= 16)
                            cpu_load_intervals[16] += 1;
                        else
                            cpu_load_intervals[cycle - cpu_current_start] += 1;
                        load_interval = (cycle - cpu_current_start) >= 16
                                      ? 16 : cycle - cpu_current_start;
                        load_data_dependency =
                            |(cpu_current_load_dst_mask &
                              dut.i_bus.recipe_gpr_read_mask);
                        load_ea_dependency =
                            |(cpu_current_load_dst_mask &
                              (dut.i_bus.ea_base_onehot |
                               dut.i_bus.ea_index_onehot));
                        cpu_load_successor[cpu_current_load_direct]
                            [{load_ea_dependency, load_data_dependency}] += 1;
                        load_dependency = {load_ea_dependency,
                                           load_data_dependency};
                        cpu_load_path_interval[cpu_current_load_path]
                                              [load_interval] += 1;
                        cpu_load_path_successor_count[cpu_current_load_path]
                                                     [load_dependency] += 1;
                        cpu_load_path_successor_cycles[cpu_current_load_path]
                                                      [load_dependency] +=
                            cycle - cpu_current_start;
                        cpu_load_form_count[cpu_current_load_path]
                            [cpu_current_load_addr32][cpu_current_load_size]
                            [cpu_current_load_ea_class]
                            [cpu_current_load_alignment] += 1;
                        cpu_load_form_cycles[cpu_current_load_path]
                            [cpu_current_load_addr32][cpu_current_load_size]
                            [cpu_current_load_ea_class]
                            [cpu_current_load_alignment] +=
                                cycle - cpu_current_start;
                        cpu_load_next_entry_count[cpu_current_load_path]
                                                 [dut.i_bus.entry_point] += 1;
                        cpu_load_next_entry_cycles[cpu_current_load_path]
                                                  [dut.i_bus.entry_point] +=
                            cycle - cpu_current_start;
                    end
                    if (cpu_current_entry == 12'h013) begin
                        automatic int store_gap;
                        if ((cycle - cpu_current_start) >= 16)
                            cpu_store_intervals[16] += 1;
                        else
                            cpu_store_intervals[cycle - cpu_current_start] += 1;
                        store_gap = (cycle - cpu_current_start) >= 3
                                  ? 3 : cycle - cpu_current_start;
                        cpu_store_next_entry[dut.i_bus.entry_point] += 1;
                        cpu_store_next_opcode[dut.i_bus.opcode] += 1;
                        cpu_store_next_entry_gap[dut.i_bus.entry_point][store_gap] += 1;
                        cpu_store_next_opcode_gap[dut.i_bus.opcode][store_gap] += 1;
                    end
                end
                cpu_current_start = cycle;
                cpu_current_entry = dut.i_bus.entry_point;
                cpu_current_opcode = dut.i_bus.opcode;
                cpu_current_hardwired = dut.d2_recipe.hardwired;
                cpu_current_commit = dut.d2_recipe.commit_sel;
                cpu_current_load_dst_mask =
                    8'h01 << ((dut.i_bus.operand_size == 2'd0)
                            ? {1'b0, dut.i_bus.dst_reg_sel[1:0]}
                            : dut.i_bus.dst_reg_sel);
                cpu_current_load_direct = dut.d2_vipt_load;
                cpu_entry_count[dut.i_bus.entry_point] += 1;
                cpu_opcode_count[dut.i_bus.opcode] += 1;
                cpu_hardwired_count[dut.d2_recipe.hardwired] += 1;
                cpu_commit_count[dut.d2_recipe.commit_sel] += 1;
                cpu_profile_active = 1'b1;

                if (dut.i_bus.entry_point == 12'h019) begin
                    automatic int load_bytes;
                    automatic int load_terms;
                    cpu_load_issue[0] += 1;
                    if (dut.d2_vipt_candidate)
                        cpu_load_issue[1] += 1;
                    if (dut.d2_vipt_load)
                        cpu_load_issue[2] += 1;
                    if (!dut.i_bus.addr32)
                        cpu_load_issue[3] += 1;
                    if (dut.i_bus.ea_complex)
                        cpu_load_issue[4] += 1;
                    if (dut.i_bus.rep_lock != z486_pkg::PREFIX_NOREPLOCK)
                        cpu_load_issue[5] += 1;
                    if (dut.d2_vipt_candidate && !dut.dcache_vipt_probe_ready)
                        cpu_load_issue[6] += 1;
                    if (dut.d2_vipt_candidate && dut.data_access_inst.d2_vipt_older_store)
                        cpu_load_issue[7] += 1;
                    cpu_current_load_path = dut.d2_vipt_load ? 2'd0 :
                        dut.d2_recipe.hardwired ? 2'd1 : 2'd2;
                    cpu_current_load_addr32 = dut.i_bus.addr32;
                    cpu_current_load_size = dut.data_access_inst.d2_vipt_mem_size;
                    load_terms = (|dut.i_bus.ea_base_onehot) +
                                 (|dut.i_bus.ea_index_onehot) +
                                 (dut.i_bus.displacement != 32'd0);
                    cpu_current_load_ea_class = dut.i_bus.ea_complex ? 2'd2 :
                                                (load_terms >= 2) ? 2'd1 : 2'd0;
                    load_bytes = 1 << dut.data_access_inst.d2_vipt_mem_size;
                    if (({1'b0, dut.issue_ind_linear[11:0]} + load_bytes) > 4096)
                        cpu_current_load_alignment = 2'd3;
                    else if (({1'b0, dut.issue_ind_linear[3:0]} + load_bytes) > 16)
                        cpu_current_load_alignment = 2'd2;
                    else if ((dut.issue_ind_linear & (load_bytes - 1)) != 0)
                        cpu_current_load_alignment = 2'd1;
                    else
                        cpu_current_load_alignment = 2'd0;
                end

                if (dut.i_bus.entry_point == 12'h065) begin
                    cpu_branch_result[0] += 1;
                    if (dut.pf_spec_req)
                        cpu_branch_result[1] += 1;
                end
            end

            if (dut.vipt_load_ex_r.valid && dut.vipt_load_ex_probed_r) begin
                cpu_load_result[0] += 1;
                if (dut.data_access_inst.vipt_load_ex_hit)
                    cpu_load_result[1] += 1;
                else if (!dut.data_access_inst.vipt_load_ex_contained)
                    cpu_load_result[2] += 1;
                else if (!dut.data_access_inst.vipt_translation_ok)
                    cpu_load_result[3] += 1;
                else if (dut.vipt_tlb_is_vga_mem)
                    cpu_load_result[4] += 1;
                else if (dut.seg_gp_fault)
                    cpu_load_result[5] += 1;
                else
                    cpu_load_result[6] += 1;
            end
            if (dut.data_access_inst.vipt_load_slow_req_r && dut.mem_accepted)
                cpu_load_result[7] += 1;

            if (dut.jcc_fold_active && dut.uc_exec)
                cpu_branch_result[2] += 1;
            if (dut.branch_ustep_exec) begin
                if (dut.branch_ustep_redirect)
                    cpu_branch_result[3] += 1;
                else
                    cpu_branch_result[4] += 1;
            end
            if (dut.q_flush && dut.pf_spec_owner_r) begin
                if (dut.prefetch_inst.spec_line_match)
                    cpu_branch_result[5] += 1;
                else if (dut.prefetch_inst.spec_data_now)
                    cpu_branch_result[6] += 1;
                else
                    cpu_branch_result[7] += 1;
            end

            // Count completed REP elements at the architectural memory
            // handshake. This is stable across memory latency and DLY holds.
            if (dut.mem_accepted) begin
                if ((cpu_current_entry == 12'h1f8) &&
                    ((dut.uc_addr == 12'h1ff) || (dut.uc_addr == 12'h203)))
                    cpu_rep_elements[0] += 1;
                if ((cpu_current_entry == 12'h218) &&
                    (dut.uc_addr == 12'h222))
                    cpu_rep_elements[1] += 1;
                if ((cpu_current_entry == 12'h235) &&
                    (dut.uc_addr == 12'h23d))
                    cpu_rep_elements[2] += 1;
                if ((cpu_current_entry == 12'h24e) &&
                    (dut.uc_addr == 12'h252))
                    cpu_rep_elements[3] += 1;
                if ((cpu_current_entry == 12'h263) &&
                    (dut.uc_addr == 12'h267))
                    cpu_rep_elements[4] += 1;
            end

            cpu_stall_cycles[0] += dut.stall_mem;
            cpu_stall_cycles[1] += !dut.stall_mem && dut.stall_wio;
            cpu_stall_cycles[2] += !dut.stall_mem && !dut.stall_wio && 1'b0;
            cpu_stall_cycles[3] += !dut.stall_mem && !dut.stall_wio &&
                                   !1'b0 && dut.stall_x87_direct;
            cpu_stall_cycles[4] += !dut.stall && dut.throttle_parked_r;
            cpu_stall_cycles[5] += !dut.stall && !dut.throttle_parked_r &&
                                   !dut.uc_active && dut.decq_empty && !dut.pb_valid;
            cpu_stall_cycles[6] += !dut.stall && !dut.throttle_parked_r &&
                                   !dut.uc_active && !(dut.decq_empty && !dut.pb_valid);
            cpu_stall_cycles[7] += dut.decoder_fetch_blocked;
            cpu_stall_cycles[8] += dut.mem_servicing;
            cpu_stall_cycles[9] += dut.q_flush;
            if (cpu_profile_active) begin
                cpu_entry_mem_stall[cpu_current_entry] += dut.stall_mem;
                cpu_entry_x87_stall[cpu_current_entry] += dut.stall_x87_direct;
                cpu_entry_frontend_wait[cpu_current_entry] +=
                    !dut.stall && !dut.throttle_parked_r && !dut.uc_active;
            end

            // Classify the cycle where a hardwired load can preload and chain its
            // successor. This is intentionally hierarchical: it is snapshot
            // profiling instrumentation, not part of the synthesized core.
            if (dut.hardwired_control_inst.recipe_state.hardwired &&
                (dut.hardwired_control_inst.recipe_state.commit_sel ==
                 z486_pkg::RECIPE_COMMIT_MEM) &&
                dut.hardwired_control_inst.uc_exec && dut.hardwired_control_inst.uc_next_rni &&
                !dut.hardwired_control_inst.i_issue) begin
                cpu_load_chain[0] += 1;
                if (dut.hardwired_control_inst.pb_issue)
                    cpu_load_chain[1] += 1;
                else if (dut.hardwired_control_inst.decq_empty)
                    cpu_load_chain[2] += 1;
                else if (!dut.hardwired_control_inst.d2_push)
                    cpu_load_chain[3] += 1;
                else if (!dut.hardwired_control_inst.issue_recipe.hardwired)
                    cpu_load_chain[4] += 1;
                else if (dut.hardwired_control_inst.issue_recipe.reads_flags &&
                         dut.hardwired_control_inst.recipe_state.writes_flags &&
                         !dut.hardwired_control_inst.issue_recipe.jcc)
                    cpu_load_chain[5] += 1;
                else if (dut.hardwired_control_inst.issue_recipe.uses_ea &&
                         dut.hardwired_control_inst.ea2_conflict)
                    cpu_load_chain[6] += 1;
                else if (dut.hardwired_control_inst.loaduse_conflict)
                    cpu_load_chain[7] += 1;
                else if (dut.hardwired_control_inst.mem_confN)
                    cpu_load_chain[8] += 1;
                else if (dut.hardwired_control_inst.shift_confN)
                    cpu_load_chain[9] += 1;
                else if (!dut.hardwired_control_inst.head_issue_safe)
                    cpu_load_chain[10] += 1;
                else
                    cpu_load_chain[11] += 1;
            end
        end
    end

    // P2i Lab: these diagnostics and the snapshot preload look inside z486's own x87_control
`ifndef X87_FPU64
    generate
    if (ENABLE_X87) begin : gen_snapshot_x87_counters
        logic x87_event_window_active = 1'b0;
        longint x87_event_window_start = 0;
        logic [10:0] x87_event_window_fop = 11'h0;
        logic [11:0] x87_event_window_entry = 12'h0;
        longint x87_event_window_mem = 0;
        longint x87_event_window_port = 0;
        longint x87_event_window_guest_mem = 0;
        longint x87_event_window_wio = 0;
        longint x87_event_window_direct = 0;
        longint x87_event_window_frontend = 0;

        always @(posedge clk) begin
            if (reset_n) begin
                if ($test$plusargs("profile_x87_events")) begin
                    if (dut.i_issue) begin
                        if (x87_event_window_active)
                            $display("X87_EVENT WINDOW %0d %0d %0d %03x %03x %0d %0d %0d %0d %0d %0d",
                                     x87_event_window_start, cycle,
                                     cycle - x87_event_window_start,
                                     x87_event_window_fop,
                                     x87_event_window_entry,
                                     x87_event_window_mem,
                                     x87_event_window_port,
                                     x87_event_window_guest_mem,
                                     x87_event_window_wio,
                                     x87_event_window_direct,
                                     x87_event_window_frontend);
                        x87_event_window_active =
                            (dut.i_bus.opcode >= 8'hd8) &&
                            (dut.i_bus.opcode <= 8'hdf);
                        x87_event_window_start = cycle;
                        x87_event_window_fop = dut.i_bus.fop;
                        x87_event_window_entry = dut.i_bus.entry_point;
                        x87_event_window_mem = 0;
                        x87_event_window_port = 0;
                        x87_event_window_guest_mem = 0;
                        x87_event_window_wio = 0;
                        x87_event_window_direct = 0;
                        x87_event_window_frontend = 0;
                        if (x87_event_window_active)
                            $display("X87_EVENT ISSUE %0d %0d %02x %03x %03x %04x %0d",
                                     cycle, instruction_count,
                                     dut.i_bus.opcode, dut.i_bus.fop,
                                     dut.i_bus.entry_point,
                                     dut.x87.gen_x87.control.control_word,
                                     dut.x87.gen_x87.control.top);
                    end else if (x87_event_window_active) begin
                        x87_event_window_mem += dut.stall_mem;
                        x87_event_window_port +=
                            dut.stall_mem &&
                            ((dut.x87.gen_x87.bridge.state != 0) ||
                             dut.dcache_req_is_x87);
                        x87_event_window_guest_mem +=
                            dut.stall_mem &&
                            (dut.x87.gen_x87.bridge.state == 0) &&
                            !dut.dcache_req_is_x87;
                        x87_event_window_wio += dut.stall_wio;
                        x87_event_window_direct += dut.stall_x87_direct;
                        x87_event_window_frontend +=
                            !dut.stall && !dut.throttle_parked_r &&
                            !dut.uc_active;
                    end
                    if (dut.x87.gen_x87.cmd_valid &&
                        dut.x87.gen_x87.cmd_ready)
                        $display("X87_EVENT ACCEPT %0d protocol %03x",
                                 cycle, dut.x87.gen_x87.cmd_fop);
                    if (dut.x87.direct_valid && dut.x87.direct_ready)
                        $display("X87_EVENT ACCEPT %0d direct %03x",
                                 cycle, dut.i.fop);
                    if (dut.x87.gen_x87.control.v2_exec_start)
                        $display("X87_EVENT EXEC_START %0d %0d %0d %03x %0d %0d %0d",
                                 cycle,
                                 dut.x87.gen_x87.control.v2_exec_op,
                                 dut.x87.gen_x87.control.v2_exec_owner,
                                 dut.x87.gen_x87.control.last_fop,
                                 dut.x87.gen_x87.control.top,
                                 dut.x87.gen_x87.control.arith_dest_index,
                                 dut.x87.gen_x87.control.control_word[9:8]);
                    if (dut.x87.gen_x87.control.v2_exec_done)
                        $display("X87_EVENT EXEC_DONE %0d %0d %0d %03x",
                                 cycle,
                                 dut.x87.gen_x87.control.v2_exec_op,
                                 dut.x87.gen_x87.control.v2_exec_owner,
                                 dut.x87.gen_x87.control.last_fop);
                end
                if (dut.x87.gen_x87.cmd_valid && dut.x87.gen_x87.cmd_ready) begin
                    x87_command_count <= x87_command_count + 1;
                    x87_fop_count[dut.x87.gen_x87.cmd_fop] <=
                        x87_fop_count[dut.x87.gen_x87.cmd_fop] + 1;
                end
                if (dut.x87.direct_valid && dut.x87.direct_ready) begin
                    x87_direct_load_count <= x87_direct_load_count + 1;
                    x87_direct_load_fop_count[dut.i.fop] <=
                        x87_direct_load_fop_count[dut.i.fop] + 1;
                end
                if (!dut.x87_busy_n)
                    x87_control_busy_cycles <= x87_control_busy_cycles + 1;
                if (dut.x87.gen_x87.control.executor.busy)
                    x87_executor_busy_cycles <= x87_executor_busy_cycles + 1;
                if (dut.x87.gen_x87.control.v2_exec_start)
                    x87_exec_start_count[dut.x87.gen_x87.control.v2_exec_op] <=
                        x87_exec_start_count[dut.x87.gen_x87.control.v2_exec_op] + 1;
                if (dut.x87.gen_x87.control.executor.busy)
                    x87_exec_busy_count[dut.x87.gen_x87.control.v2_exec_op] <=
                        x87_exec_busy_count[dut.x87.gen_x87.control.v2_exec_op] + 1;
                if (dut.stall_wio)
                    x87_wait_stall_cycles <= x87_wait_stall_cycles + 1;
                if ($test$plusargs("profile_cpu")) begin
                    if (dut.stall_x87_direct) begin
                        cpu_x87_wait_reason[0] += 1;
                        if (!dut.x87.direct_issued_r)
                            cpu_x87_wait_reason[1] += 1;
                        else if (!dut.x87.direct_data_valid_r)
                            cpu_x87_wait_reason[2] += 1;
                        else if (!dut.x87.direct_ready)
                            cpu_x87_wait_reason[3] += 1;
                    end
                    if (dut.stall_wio) begin
                        cpu_x87_wait_reason[4] += 1;
                        if (!dut.x87_busy_n)
                            cpu_x87_wait_reason[5] += 1;
                        if (dut.x87.gen_x87.control.executor.busy)
                            cpu_x87_wait_reason[6] += 1;
                        if (dut.x87.gen_x87.control.direct_m32_pending)
                            cpu_x87_wait_reason[7] += 1;
                    end
                end
            end
        end
    end
    endgenerate

    generate
    if (ENABLE_X87) begin : gen_snapshot_x87_init
        always @(load_snapshot_x87_state) begin
            dut.x87.gen_x87.control.control_word = x87_control_arg;
            dut.x87.gen_x87.control.status_flags = x87_status_arg;
            dut.x87.gen_x87.control.top = x87_top_arg;
            dut.x87.gen_x87.control.tag_word = x87_tag_arg;
            dut.x87.gen_x87.control.stack_mem.mem[0] = x87_fpr_arg[0];
            dut.x87.gen_x87.control.stack_mem.mem[1] = x87_fpr_arg[1];
            dut.x87.gen_x87.control.stack_mem.mem[2] = x87_fpr_arg[2];
            dut.x87.gen_x87.control.stack_mem.mem[3] = x87_fpr_arg[3];
            dut.x87.gen_x87.control.stack_mem.mem[4] = x87_fpr_arg[4];
            dut.x87.gen_x87.control.stack_mem.mem[5] = x87_fpr_arg[5];
            dut.x87.gen_x87.control.stack_mem.mem[6] = x87_fpr_arg[6];
            dut.x87.gen_x87.control.stack_mem.mem[7] = x87_fpr_arg[7];
        end
        always @(clear_x87_regs) for (int i = 0; i < 8; i++) dut.x87.gen_x87.control.stack_mem.mem[i] = 80'd0;
    end
    endgenerate
`endif

    // The 386-gate path clears the gate-width flag before common stack setup.
    reg cmisc2_executed = 1'b0;
    always @(posedge clk) begin
        if (!reset_n) begin
            cmisc2_executed <= 1'b0;
        end else begin
            if (cmisc2_executed && dut.misc2_flag)
                $fatal(1, "CMISC2 failed to clear misc2_flag");
            cmisc2_executed <= dut.uc_exec && (dut.uc_aluop == 7'h3C);
        end
    end

    // Test result tracking
    reg [7:0] test_status = 8'h00;  // 0x00=running, 0x01=pass, 0xFF=fail
    // P2i Lab: the words that a program sends to port E4, their number and sum. A program's description may demand them (sim_plusargs
    // "e4_words=N", "e4_sum=HEX"): they are then the ones that the same program gave on a real Intel processor.
    int unsigned e4_n = 0, e4_nwant = 0;
    logic [31:0] e4_s = 32'd0, e4_want = 32'd0;
    reg [31:0] test_data = 32'h0;
    reg test_done = 0;
    longint vipt_ea_interlock_cycles = 0;
    longint vipt_store_wait_issues = 0;
    longint vipt_store_replays = 0;
    reg vipt_store_replay_pending = 0;

    // A load-to-AGI regression must both exercise the dependency and prevent
    // the dependent instruction from issuing while its EA input is pending.
    always @(posedge clk) begin
        if (reset_n && dut.d2_vipt_ea_hazard)
            vipt_ea_interlock_cycles <= vipt_ea_interlock_cycles + 1;
        if (reset_n && dut.i_issue && dut.d2_vipt_ea_hazard)
            $fatal(1, "VIPT load-to-EA consumer issued before writeback");
        if (!reset_n || dut.q_flush || dut.any_fault) begin
            vipt_store_replay_pending <= 1'b0;
        end else if (dut.data_access_inst.vipt_issue_store_wait) begin
            vipt_store_wait_issues <= vipt_store_wait_issues + 1;
            vipt_store_replay_pending <= 1'b1;
        end else if (vipt_store_replay_pending && dut.data_access_inst.vipt_replay_try &&
                     dut.dcache_vipt_probe_accepted) begin
            vipt_store_replays <= vipt_store_replays + 1;
            vipt_store_replay_pending <= 1'b0;
        end
    end

    // Hardware interrupt emulation
    reg [7:0] intr_vector = 8'h20;     // Vector to return on INTA
    int unsigned fuzz_irq_period = 0;  // +fuzz_irq_period=N: random INTR
    initial void'($value$plusargs("fuzz_irq_period=%d", fuzz_irq_period));
    reg       intr_request = 0;        // Pending INTR request from signal port
    reg       nmi_request = 0;         // Pending NMI request from signal port
    int       intr_delay = 0;          // Cycles to delay before asserting intr/nmi
    int       signal_delay_cycles = 50;// Configurable cycle delay for signal trigger
    int       signal_delay_instr = 0;  // Optional retired-instruction delay for trigger
    int       intr_instr_remaining = 0;
    int       nmi_instr_remaining = 0;
    reg       intr_hardwired_load_arm = 0;
    int       nmi_pulse_cycles = 1;    // NMI high width in cycles (for deterministic edge delivery)
    int       nmi_hold_count = 0;
    reg       inta_first = 0;          // Track first vs second INTA pair
    reg       inta_resp_pending = 0;
    reg [31:0] inta_resp_data = 32'h0;

    // Configurable memory latency (default 1 cycle, +mem_latency=N for more)
    int mem_latency = 1;
    int rd_wait_count = 0;
    reg [31:0] rd_byte_addr = 32'h0;
    reg [7:0] rd_remaining = 8'd0;
    reg [7:0] rd_index = 8'd0;
    reg rd_io_pending = 1'b0;
    // A 4-dword read is a cache line: return it in wrapping order from the
    // requested dword (critical word first; in order for an aligned request).
    reg rd_line = 1'b0;
    // P2i Lab (xord): the Fast core reads a line in a 486's order, dword first XOR n (l1_cache.sv); +p2i_xord_off: round the line
`ifdef P2I_CORE_FAST
    bit         xord = 1'b1;
`else
    bit         xord = 1'b0;
`endif
    initial if ($test$plusargs("p2i_xord_off")) xord = 1'b0;
    // "P2I XORD": the dword that the memory gives to a data line that is being filled is the one the cache writes it as
    reg [29:0]  xord_at = 30'd0;
    reg         xord_v = 1'b0;
    longint     p2i_xord_n = 0;
    always @(posedge clk) if (reset_n && resp_valid && xord_v && (dut.memory_inst.cache_unit_inst.dcache_inst.state == 3'd3) &&
                              dut.memory_inst.cache_unit_inst.dcache_inst.mem_resp_valid) begin
        if (dut.memory_inst.cache_unit_inst.dcache_inst.fill_addr_dw !== xord_at)
            $fatal(1, "P2I XORD MISMATCH: the memory gives the dword at %08x, the cache writes it to %08x", {xord_at, 2'b00},
                   {dut.memory_inst.cache_unit_inst.dcache_inst.fill_addr_dw, 2'b00});
        p2i_xord_n <= p2i_xord_n + 1;
    end
    final $display("[tb] xord coverage: dwords of data lines compared %0d", p2i_xord_n);
    // Idle cycles between dwords (+mem_beat_gap=N; 1 models x16 SDRAM).
    int mem_beat_gap = 0;
    // P2i Lab: +mem_wr_latency=N keeps the memory busy N - 1 cycles after a memory write
    // (the MiSTer SDRAM takes 6 to 7 core cycles per dword; default 1: a write every cycle).
    int mem_wr_latency = 1;
    bit mem_wrap_writes = 1'b0;     // P2i Lab: +mem_wrap_writes (the memory writes below)
    // P2i Lab (ramin): +mem_open: the machine has 64 MB (+ram_size=N: 16 MB << N), of which the first MEM_SIZE bytes and the last page are kept
    // here; everywhere else reads give all ones and writes are lost
    bit mem_open = 1'b0;
    reg [7:0] mem_top [0:4095];
    initial for (int i = 0; i < 4096; i++) mem_top[i] = 8'h00;
    function automatic logic [31:0] open_word(input logic [31:0] a);
        if (a[31:12] == ((20'h01000 << ram_size_tb) - 20'd1)) open_word = {mem_top[a[11:0] + 12'd3], mem_top[a[11:0] + 12'd2], mem_top[a[11:0] + 12'd1], mem_top[a[11:0]]};
        else if (a >= mem_lim)    open_word = 32'hFFFFFFFF;
        else                       open_word = {mem[a+3], mem[a+2], mem[a+1], mem[a+0]};
    endfunction
    function automatic logic is_ram(input logic [31:0] a);          // (what din_mem shows as it is)
        is_ram = (a < (32'h0100_0000 << ram_size_tb)) && (a[31:17] != 15'h5);
    endfunction
    int wr_wait_count = 0;
    longint wr_count = 0, wr_blocked = 0;
    // P2i Lab (vwpass): +mem_vga_beside: a write to A0000h-BFFFFh is taken while the memory is being read, a clock after it is shown, as the
    // MiSTer's main_memory.sv does it (the video memory is another memory). Without it such a write waits for the end of the read
    bit mem_vga_beside = 1'b0;
    initial mem_vga_beside = $test$plusargs("mem_vga_beside");
    longint vga_beside_n = 0;
    wire vga_beside = mem_vga_beside && valid && write && !io && (addr[31:17] == 15'h5) && !inta_resp_pending && !rd_io_pending && (wr_wait_count == 0);
    final if (mem_vga_beside) $display("[TB] video writes taken beside a read of the memory: %0d", vga_beside_n);
    // P2i Lab (vidcode, 2026-12-24): +mem_vga_ones: a line read (burst 4) of A0000h-BFFFFh gives four double words of ones, as the MiSTer's
    // main_memory.sv answers it where the VGA answers (one VGA read would leave the line waiting); single reads there read the memory
    bit mem_vga_ones = 1'b0;
    initial mem_vga_ones = $test$plusargs("mem_vga_ones");
    longint vga_line_n = 0, vga_one_n = 0;
    reg rd_vga_ones = 1'b0;
    wire vga_line_rd = valid && !write && !io && !inta && (addr[31:17] == 15'h5) && (burstcount == 8'd4);
    always @(posedge clk) if (reset_n && valid && ready && !rd_busy) begin
        if (vga_line_rd) vga_line_n <= vga_line_n + 1;
        if (!write && !io && !inta && (addr[31:17] == 15'h5) && (burstcount == 8'd1)) vga_one_n <= vga_one_n + 1;
    end
    final if ((vga_line_n + vga_one_n) != 0) $display("[TB] video window: lines read %0d (all ones %0d), single reads %0d", vga_line_n, mem_vga_ones, vga_one_n);
    wire rd_busy = (rd_wait_count != 0) || (rd_remaining != 0) || inta_resp_pending ||
                   (wr_wait_count != 0);
    always @(posedge clk) begin
        if (wr_wait_count != 0) wr_wait_count <= wr_wait_count - 1;
        if (valid && ready && !rd_busy && write && !io && !vp_mine) begin
            wr_count <= wr_count + 1;
            wr_wait_count <= mem_wr_latency - 1;
        end
        if (valid && (wr_wait_count != 0)) wr_blocked <= wr_blocked + 1;
    end
    final if (mem_wr_latency > 1)
        $display("[TB] memory writes %0d, cycles a request waited behind a write %0d",
                 wr_count, wr_blocked);

    // Memory behavior with configurable latency (ready/valid protocol)
    // Note: din is held stable (not cleared) to allow paging unit to sample it
    // when pg_mem_ready is asserted (which has 1-cycle delay from bus ready)
    always @(posedge clk) begin
        if (ENABLE_X87 && reset_n && valid && io &&
            (dut.i.opcode >= 8'hd8) && (dut.i.opcode <= 8'hdf))
            $fatal(1, "x87 transaction escaped to external I/O: addr=%08x write=%b",
                   {addr, 2'b00}, write);

        ready_r <= !rd_busy || (vga_beside && !ready);                 // (vwpass)
        if (vp_mine && (vp_ready || vp_post_ready)) begin                  // (vpost)
            reg [31:0] vp_addr;
            vp_addr = {addr, 2'b00};
            if (!valid || !write || io || (addr[31:17] != 15'h5))
                $fatal(1, "[TB] a posted write that is none: valid %b write %b io %b at %08x", valid, write, io, vp_addr);
            if (mem_wrap_writes && (vp_addr >= mem_lim)) vp_addr = vp_addr & (mem_lim - 1);
            for (int b = 0; b < 4; b++) if (be[b] && (vp_addr < mem_lim)) mem[vp_addr + b] <= dout[8*b +: 8];
            if ($test$plusargs("trace_mem")) $display("MEM WR @%08x be=%b data=%08x posted", {addr, 2'b00}, be, dout);
        end
        if (vga_beside && ready && rd_busy && !vp_mine) begin
            reg [31:0] vb_addr;
            vb_addr = {addr, 2'b00};
            if (mem_wrap_writes && (vb_addr >= mem_lim)) vb_addr = vb_addr & (mem_lim - 1);
            for (int b = 0; b < 4; b++) if (be[b] && (vb_addr < mem_lim)) mem[vb_addr + b] <= dout[8*b +: 8];
            vga_beside_n <= vga_beside_n + 1;
        end
        resp_valid <= 1'b0;
        ferr_f0 <= 1'b0; ferr_ack <= 1'b0; ferr_inta <= 1'b0;                 // (ferr13)
        // Don't clear din - hold it stable for page walker timing

        // Handle pending read with latency countdown, then return one DWORD per cycle.
        if (inta_resp_pending) begin
            resp_valid <= 1'b1;
            din_ram_r <= 1'b0;                                      // (ramin)
            din <= inta_resp_data;
            inta_resp_pending <= 1'b0;
        end else if (rd_wait_count != 0) begin
            rd_wait_count <= rd_wait_count - 1;
        end else if (rd_remaining != 8'd0) begin
            reg [31:0] byte_addr;
            reg [31:0] rd_open;
            byte_addr = rd_line
                ? {rd_byte_addr[31:4], xord ? rd_byte_addr[3:2] ^ rd_index[1:0] : rd_byte_addr[3:2] + rd_index[1:0], 2'b00}
                : rd_byte_addr + {22'd0, rd_index, 2'b00};
            din_ram_r <= !rd_io_pending && is_ram(byte_addr);        // (ramin)
            xord_at <= byte_addr[31:2]; xord_v <= rd_line;            // (xord)
            rd_open = open_word(byte_addr);
            if (byte_addr >= mem_lim)
                byte_addr = byte_addr & (mem_lim - 1);

            resp_valid <= 1'b1;
            rd_wait_count <= mem_beat_gap;
            if (rd_io_pending) begin
                din <= io_rd(rd_byte_addr[15:0]);
            end else if (rd_vga_ones) begin                                // (vidcode)
                din <= 32'hFFFFFFFF;
            end else if (mem_open) begin
                din <= rd_open;
            end else begin
                din <= {mem[byte_addr+3], mem[byte_addr+2],
                        mem[byte_addr+1], mem[byte_addr+0]};

                if ($test$plusargs("trace_mem"))
                    $display("MEM RESP @%08x = %08x",
                             byte_addr,
                             {mem[byte_addr+3], mem[byte_addr+2],
                              mem[byte_addr+1], mem[byte_addr+0]});
            end

            rd_index <= rd_index + 8'd1;
            rd_remaining <= rd_remaining - 8'd1;
        end

        if (valid && ready && !rd_busy && !vp_mine) begin
            // Coprocessor cycles use reserved 32-bit I/O addresses. The normal
            // I/O trace intentionally truncates to programmed 16-bit ports,
            // which would alias these transactions with test-control ports.
            if ($test$plusargs("trace_x87") && io && addr[31]) begin
                if (write)
                    $display("X87 REQ eip=%08x uc=%03h addr=%08x WR be=%x data=%08x",
                             dut.EIP, dut.uc_addr, {addr, 2'b00}, be, dout);
                else
                    $display("X87 REQ eip=%08x uc=%03h addr=%08x RD be=%x data=ffffffff",
                             dut.EIP, dut.uc_addr, {addr, 2'b00}, be);
            end

            if (inta) begin
                // INTA bus cycle handling
                ready_r <= 1'b0;
                inta_resp_pending <= 1'b1;
                if (!inta_first) begin
                    inta_first <= 1'b1;
                    inta_resp_data <= 32'h0;
                    if ($test$plusargs("trace_io"))
                        $display("INTA cycle 1 (dummy)");
                end else begin
                    inta_first <= 1'b0;
                    if (ferr_on && !intr) begin                                // (ferr13)
                        inta_resp_data <= ferr_req ? 32'h75 : 32'h77;
                        if (ferr_req) ferr_ack <= 1'b1; else ferr_spur <= ferr_spur + 1;
                    end else begin
                        inta_resp_data <= {24'h0, intr_vector};
                        intr <= 1'b0;
                    end
                    ferr_inta <= 1'b1;
                    if ($test$plusargs("trace_io"))
                        $display("INTA cycle 2: vector=0x%02X", (ferr_on && !intr) ? (ferr_req ? 8'h75 : 8'h77) : intr_vector);
                end
            end else if (!write) begin
                // Read
                reg [7:0] burst_len;
                burst_len = io ? 8'd1 : burstcount;
                rd_byte_addr <= {addr, 2'b00};
                rd_line <= !io && (burst_len == 8'd4);
                rd_index <= (mem_latency <= 1) ? 8'd1 : 8'd0;
                rd_wait_count <= (mem_latency <= 1) ? mem_beat_gap : (mem_latency - 1);
                rd_io_pending <= io;
                rd_vga_ones <= mem_vga_ones && vga_line_rd;                   // (vidcode)

                if (!io) begin
                    reg [31:0] byte_addr;
                    reg [31:0] rd_open1;
                    byte_addr = {addr, 2'b00};
                    if (mem_latency <= 1) din_ram_r <= is_ram(byte_addr);      // (ramin)
                    if (mem_latency <= 1) begin xord_at <= byte_addr[31:2]; xord_v <= (burst_len == 8'd4); end      // (xord)
                    rd_open1 = open_word(byte_addr);

                    if (byte_addr >= mem_lim)
                        byte_addr = byte_addr & (mem_lim - 1);

                    if ($test$plusargs("trace_mem"))
                        $display("MEM RD @%08x count=%0d first=%08x", byte_addr, burstcount,
                                 {mem[byte_addr+3], mem[byte_addr+2],
                                  mem[byte_addr+1], mem[byte_addr+0]});
                    if (mem_latency <= 1) begin
                        resp_valid <= 1'b1;
                        din <= (mem_vga_ones && vga_line_rd) ? 32'hFFFFFFFF :  // (vidcode)
                               mem_open ? rd_open1 : {mem[byte_addr+3], mem[byte_addr+2],
                                                      mem[byte_addr+1], mem[byte_addr+0]};
                    end
                end else if (mem_latency <= 1) begin
                    // Port 0xFC reads the testbench cycle counter so directed
                    // programs can assert instruction intervals.
                    resp_valid <= 1'b1;
                    din_ram_r <= 1'b0;                              // (ramin)
                    din <= io_rd({addr[15:2], 2'b00});
                end
                rd_remaining <= (mem_latency <= 1 && burst_len > 8'd1) ?
                                (burst_len - 8'd1) : burst_len;
                ready_r <= (mem_latency <= 1 && burst_len <= 8'd1);
            end else begin
                // Write (P2i Lab: not ready while the model is busy with it, +mem_wr_latency)
                ready_r <= io || (mem_wr_latency <= 1);
                if (io) begin
                // I/O writes - check result ports
                reg [15:0] port;
                port = {addr[15:2], 2'b00};

                // Status port (0xE0) - test result
                if (port == 16'h00E0) begin
                    test_status <= dout[7:0];
                    if (dout[7:0] == 8'h01) begin
                        if ($value$plusargs("e4_sum=%h", e4_want) && $value$plusargs("e4_words=%d", e4_nwant) &&
                            ((e4_s != e4_want) || (e4_n != e4_nwant))) begin
                            test_status <= 8'hFF;
                            $display("");
                            $display("========================================");
                            $display("  TEST FAILED!");
                            $display("  Words on port E4: %0d, sum %08x; a real processor's: %0d, sum %08x", e4_n, e4_s, e4_nwant, e4_want);
                            $display("  Total cycles: %0d", cycle);
                            $display("========================================");
                            test_done <= 1;
                        end else if (($test$plusargs("expect_vipt_ea_interlock") &&
                             (vipt_ea_interlock_cycles == 0)) ||
                            ($test$plusargs("expect_vipt_store_replay") &&
                             ((vipt_store_wait_issues == 0) ||
                              (vipt_store_replays == 0)))) begin
                            test_status <= 8'hFF;
                            $display("");
                            $display("========================================");
                            $display("  TEST FAILED!");
                            if (vipt_ea_interlock_cycles == 0)
                                $display("  VIPT load-to-EA interlock was not exercised");
                            else
                                $display("  VIPT older-store replay was not exercised");
                            $display("========================================");
                            test_done <= 1;
                        end else begin
                            // +dump_mem=file +dump_lo=hex +dump_hi=hex: write memory
                            // [lo, hi) as hex bytes. The status write is I/O, which
                            // waits for posted stores, so memory is final here.
                            begin
                                string dump_file;
                                int unsigned dump_lo, dump_hi;
                                int fd;
                                if ($value$plusargs("dump_mem=%s", dump_file) &&
                                    $value$plusargs("dump_lo=%h", dump_lo) &&
                                    $value$plusargs("dump_hi=%h", dump_hi)) begin
                                    fd = $fopen(dump_file, "w");
                                    for (int unsigned a = dump_lo; a < dump_hi && a < mem_lim; a++)
                                        $fwrite(fd, "%02x\n", mem[a]);
                                    $fclose(fd);
                                end
                            end
                            $display("");
                            $display("========================================");
                            $display("  TEST PASSED!");
                            $display("  Total cycles: %0d", cycle);
                            $display("  Total instructions: %0d", instruction_count);
                            if ($test$plusargs("expect_vipt_ea_interlock"))
                                $display("  VIPT EA interlock cycles: %0d",
                                         vipt_ea_interlock_cycles);
                            if ($test$plusargs("expect_vipt_store_replay"))
                                $display("  VIPT store waits/replays: %0d/%0d",
                                         vipt_store_wait_issues,
                                         vipt_store_replays);
                            $display("========================================");
                            test_done <= 1;
                        end
                    end else if (dout[7:0] == 8'hFF) begin
                        $display("");
                        $display("========================================");
                        $display("  TEST FAILED!");
                        $display("  Failure data: 0x%08X", test_data);
                        $display("  Total cycles: %0d", cycle);
                        $display("  CS:EIP: %04X:%08X", dut.CS, dut.EIP);
                        $display("========================================");
                        test_done <= 1;
                    end
                end

                // Data port (0xE4) - debug/verification data
                if (port == 16'h00E4) begin
                    test_data <= dout;
                    e4_n = e4_n + 1;
                    e4_s = ({e4_s[26:0], e4_s[31:27]} ^ dout) * 32'h2C9277B5 + 32'h0000003D;
                    if ($test$plusargs("trace_io"))
                        $display("TEST DATA: 0x%08X", dout);
                end

                // Signal port (0xE8) - trigger hardware interrupts
                // 1 = assert INTR after short delay
                // 2 = pulse NMI after short delay
                // 3 = assert INTR while IF=0 (masked test)
                // 4 = assert INTR during the next hardwired absolute load,
                //     so it becomes pending at the load's retirement boundary
                if (port == 16'h00E8) begin
                    if (dout[7:0] == 8'h01 || dout[7:0] == 8'h03) begin
                        if (signal_delay_instr > 0) begin
                            intr_instr_remaining <= signal_delay_instr;
                            intr_request <= 1'b1;
                        end else begin
                            intr_request <= 1'b1;
                            intr_delay <= signal_delay_cycles;
                        end
                        if ($test$plusargs("trace_io"))
                            $display("SIGNAL: INTR requested (mode=%0d, cyc=%0d, instr=%0d)",
                                     dout[7:0], signal_delay_cycles, signal_delay_instr);
                    end
                    if (dout[7:0] == 8'h02) begin
                        if (signal_delay_instr > 0) begin
                            nmi_instr_remaining <= signal_delay_instr;
                            nmi_request <= 1'b1;
                        end else begin
                            nmi_request <= 1'b1;
                            intr_delay <= signal_delay_cycles;
                        end
                        if ($test$plusargs("trace_io"))
                            $display("SIGNAL: NMI requested (cyc=%0d, instr=%0d)",
                                     signal_delay_cycles, signal_delay_instr);
                    end
                    if (dout[7:0] == 8'h04) begin
                        intr_hardwired_load_arm <= 1'b1;
                        if ($test$plusargs("trace_io"))
                            $display("SIGNAL: INTR armed for hardwired load boundary");
                    end
                end

                // Signal delay (0xEC) - low 16 bits are cycle delay
                if (port == 16'h00EC) begin
                    signal_delay_cycles <= dout[15:0];
                    if ($test$plusargs("trace_io"))
                        $display("SIGNAL CFG: cycle delay=%0d", dout[15:0]);
                end

                // Signal instruction delay (0xF0) - low 16 bits are retired instruction delay
                // 0 means use cycle delay mode.
                if ((port == 16'h00F0) && ferr_on) ferr_f0 <= 1'b1;             // (ferr13)
                else if (port == 16'h00F0) begin
                    signal_delay_instr <= dout[15:0];
                    if ($test$plusargs("trace_io"))
                        $display("SIGNAL CFG: instruction delay=%0d", dout[15:0]);
                end

                // Signal vector (0xF4) - low 8 bits are INTR vector
                if (port == 16'h00F4) begin
                    intr_vector <= dout[7:0];
                    if ($test$plusargs("trace_io"))
                        $display("SIGNAL CFG: INTR vector=0x%02X", dout[7:0]);
                end

                // NMI pulse width (0xF8) - low 16 bits = cycles to keep nmi asserted
                if (port == 16'h00F8) begin
                    if (dout[15:0] == 0)
                        nmi_pulse_cycles <= 1;
                    else
                        nmi_pulse_cycles <= dout[15:0];
                    if ($test$plusargs("trace_io"))
                        $display("SIGNAL CFG: NMI pulse cycles=%0d",
                                 (dout[15:0] == 0) ? 1 : dout[15:0]);
                end

                if ($test$plusargs("trace_io"))
                    $display("IO WR port=%04x data=%08x", port, dout);
            end else begin
                // Memory writes
                reg [31:0] byte_addr;
                byte_addr = {addr, 2'b00};

                // P2i Lab: +mem_wrap_writes stores a write above the memory at the address a read
                // there reads (wrapped), so a program can read back what it wrote into the VGA
                // aperture (A0000h-BFFFFh lands on 20000h-3FFFFh): p2i_vgapost
                if (mem_wrap_writes && (byte_addr >= mem_lim))
                    byte_addr = byte_addr & (mem_lim - 1);

                if (mem_open && (byte_addr[31:12] == ((20'h01000 << ram_size_tb) - 20'd1))) begin          // (ramin)
                    for (int b = 0; b < 4; b++) if (be[b]) mem_top[byte_addr[11:0] + b[11:0]] <= dout[8*b +: 8];
                end
                if (byte_addr < mem_lim) begin
                    if (be[0]) mem[byte_addr+0] <= dout[7:0];
                    if (be[1]) mem[byte_addr+1] <= dout[15:8];
                    if (be[2]) mem[byte_addr+2] <= dout[23:16];
                    if (be[3]) mem[byte_addr+3] <= dout[31:24];
                end

                if ($test$plusargs("trace_mem"))
                    $display("MEM WR @%08x be=%b data=%08x uc=%03h mem_wdata=%08h src=%02h",
                             byte_addr, be, dout, dut.uc_addr, dut.mem_wdata, dut.uc_source);
            end
        end
    end
    end

    // Configuration from plusargs
    string memfile, raw_memfile;
    integer raw_mem_fd, raw_mem_bytes;
    int eip_arg;
    int cr0_arg, cr2_arg, cr3_arg;
    int code_phys_base;  // Physical address where code is loaded (for prefetch)
    int start_protected; // 1: force protected-mode entry state, 0: start in real mode
    int d_init;          // Initial default operand size flag
    bit snapshot_mode;
    bit stop_eip_valid;
    int stop_eip, stop_cs;
    int stop_occurrence, stop_match_count;
    int checksum_count;
    int checksum_start [0:3];
    int checksum_bytes [0:3];

    logic [31:0] init_eax, init_ebx, init_ecx, init_edx;
    logic [31:0] init_esi, init_edi, init_ebp, init_esp, init_eflags;
    logic [15:0] init_ldtr, init_tr;
    logic [31:0] init_gdt_base, init_idt_base;
    logic [19:0] init_gdt_limit, init_idt_limit;
    logic [31:0] ldt_base, tr_base;
    logic [19:0] ldt_limit, tr_limit;
    logic [15:0] ldt_flags, tr_flags;

    logic [15:0] x87_control_arg, x87_status_arg, x87_tag_arg;
    logic [2:0]  x87_top_arg;
    logic [79:0] x87_fpr_arg [0:7];

    // Initial visible segment selectors
    int init_cs, init_ds, init_ss, init_es, init_fs, init_gs;

    // Segment descriptor cache values from plusargs
    int cs_base, cs_limit, cs_flags;
    int ds_base, ds_limit, ds_flags;
    int ss_base, ss_limit, ss_flags;
    int es_base, es_limit, es_flags;
    int fs_base, fs_limit, fs_flags;
    int gs_base, gs_limit, gs_flags;

    // Build seg_desc_t from flags
    // flags[15:12] = type, flags[11] = S, flags[10:9] = DPL, flags[8] = P,
    // flags[7] = D_B, flags[6] = G, flags[5] = A
    function automatic z486_pkg::seg_desc_t build_seg_desc(
        input [31:0] base, input [19:0] limit, input [15:0] flags
    );
        z486_pkg::seg_desc_t desc;
        desc.base       = base;
        desc.limit      = limit;
        desc.seg_type   = flags[15:12];
        desc.S          = flags[11];
        desc.DPL        = flags[10:9];
        desc.P          = flags[8];
        desc.D_B        = flags[7];
        desc.G          = flags[6];
        desc.A          = flags[5];
        return desc;
    endfunction

    // Default protected mode descriptor flags:
    // type=0010 (data RW), S=1, DPL=0, P=1, D_B=1 (32-bit), G=1 (4K), A=1
    localparam DEFAULT_DATA_FLAGS = 16'h21E0;  // Data RW, S=1, DPL=0, P=1, D_B=1, G=1, A=1
    localparam DEFAULT_CODE_FLAGS = 16'hA1E0;  // Code RX, S=1, DPL=0, P=1, D_B=1, G=1, A=1
    // Real-mode: D_B=0 (16-bit), G=0 (byte granularity), P=1, A=0
    // flags: type[15:12] S[11] DPL[10:9] P[8] D_B[7] G[6] A[5]
    localparam RM_DATA_FLAGS = 16'h2900;       // type=0010(RW), S=1, DPL=0, P=1, D_B=0, G=0
    localparam RM_CODE_FLAGS = 16'hA900;       // type=1010(RX), S=1, DPL=0, P=1, D_B=0, G=0

    initial begin
        // Snapshot RAM is already complete, so avoid clearing a 64MB array
        // before loading it. Small instruction tests retain the hex path.
        if ($value$plusargs("raw_mem=%s", raw_memfile)) begin
            raw_mem_fd = $fopen(raw_memfile, "rb");
            if (!raw_mem_fd) begin
                $display("[TB] ERROR: Could not open raw memory %s", raw_memfile);
                $finish;
            end
            raw_mem_bytes = $fread(mem, raw_mem_fd);
            $fclose(raw_mem_fd);
            if (raw_mem_bytes != MEM_SIZE) begin
                $display("[TB] ERROR: Raw memory size %0d, expected %0d",
                         raw_mem_bytes, MEM_SIZE);
                $finish;
            end
            $display("[TB] Loaded %0d raw memory bytes from %s",
                     raw_mem_bytes, raw_memfile);
        end else if ($value$plusargs("mem=%s", memfile)) begin
            for (int i = 0; i < MEM_ARR; i++)
                mem[i] = 8'h00;
            $readmemh(memfile, mem);
            $display("[TB] Loaded memory from %s", memfile);
        end else begin
            $display("[TB] ERROR: No memory file specified (+mem= or +raw_mem=)");
            $finish;
        end

        snapshot_mode = $test$plusargs("snapshot");
        for (int i = 0; i < 2048; i++)
            x87_fop_count[i] = 0;
        for (int i = 0; i < 2048; i++)
            x87_direct_load_fop_count[i] = 0;
        for (int i = 0; i < 16; i++) begin
            x87_exec_start_count[i] = 0;
            x87_exec_busy_count[i] = 0;
        end
        for (int i = 0; i < 4096; i++) begin
            cpu_entry_count[i] = 0;
            cpu_entry_cycles[i] = 0;
            cpu_entry_mem_stall[i] = 0;
            cpu_entry_x87_stall[i] = 0;
            cpu_entry_frontend_wait[i] = 0;
            cpu_store_next_entry[i] = 0;
            for (int j = 0; j < 4; j++)
                cpu_store_next_entry_gap[i][j] = 0;
        end
        for (int i = 0; i < 256; i++) begin
            cpu_opcode_count[i] = 0;
            cpu_opcode_cycles[i] = 0;
            cpu_store_next_opcode[i] = 0;
            for (int j = 0; j < 4; j++)
                cpu_store_next_opcode_gap[i][j] = 0;
        end
        for (int i = 0; i < 2; i++) begin
            cpu_hardwired_count[i] = 0;
            cpu_hardwired_cycles[i] = 0;
        end
        for (int i = 0; i < 8; i++) begin
            cpu_commit_count[i] = 0;
            cpu_commit_cycles[i] = 0;
        end
        for (int i = 0; i < 10; i++)
            cpu_stall_cycles[i] = 0;
        for (int i = 0; i < 12; i++)
            cpu_load_chain[i] = 0;
        for (int i = 0; i < 17; i++)
            cpu_load_intervals[i] = 0;
        for (int i = 0; i < 8; i++) begin
            cpu_load_issue[i] = 0;
            cpu_load_result[i] = 0;
            cpu_branch_result[i] = 0;
            cpu_x87_wait_reason[i] = 0;
        end
        for (int i = 0; i < 2; i++)
            for (int j = 0; j < 4; j++)
                cpu_load_successor[i][j] = 0;
        for (int path = 0; path < 3; path++) begin
            for (int interval = 0; interval < 17; interval++)
                cpu_load_path_interval[path][interval] = 0;
            for (int dependency = 0; dependency < 4; dependency++) begin
                cpu_load_path_successor_count[path][dependency] = 0;
                cpu_load_path_successor_cycles[path][dependency] = 0;
            end
            for (int entry = 0; entry < 4096; entry++) begin
                cpu_load_next_entry_count[path][entry] = 0;
                cpu_load_next_entry_cycles[path][entry] = 0;
            end
            for (int addr32 = 0; addr32 < 2; addr32++)
                for (int size = 0; size < 3; size++)
                    for (int ea_class = 0; ea_class < 3; ea_class++)
                        for (int alignment = 0; alignment < 4; alignment++) begin
                            cpu_load_form_count[path][addr32][size]
                                               [ea_class][alignment] = 0;
                            cpu_load_form_cycles[path][addr32][size]
                                                [ea_class][alignment] = 0;
                        end
        end
        for (int i = 0; i < 5; i++)
            cpu_rep_elements[i] = 0;
        for (int i = 0; i < 17; i++)
            cpu_store_intervals[i] = 0;
        for (int i = 0; i < 10; i++)
            cpu_store_states[i] = 0;
        cpu_current_start = 0;
        cpu_current_entry = 0;
        cpu_current_opcode = 0;
        cpu_current_hardwired = 0;
        cpu_current_commit = 0;
        cpu_current_load_dst_mask = 0;
        cpu_current_load_direct = 0;
        cpu_current_load_path = 0;
        cpu_current_load_addr32 = 0;
        cpu_current_load_size = 0;
        cpu_current_load_ea_class = 0;
        cpu_current_load_alignment = 0;
        cpu_profile_active = 0;

        // Get max cycles
        if ($value$plusargs("cycles=%d", max_cycles))
            $display("[TB] Max cycles: %0d", max_cycles);
        void'($value$plusargs("mem_beat_gap=%d", mem_beat_gap));
        void'($value$plusargs("mem_wr_latency=%d", mem_wr_latency));
        mem_wrap_writes = $test$plusargs("mem_wrap_writes");
        mem_open = $test$plusargs("mem_open");
        if (mem_open) ram_size_tb = 2'd2;
        void'($value$plusargs("ram_size=%d", ram_size_tb));
        if ($value$plusargs("mem_latency=%d", mem_latency))
            $display("[TB] Memory latency: %0d cycles", mem_latency);
        if ($test$plusargs("continue_on_hlt"))
            stop_on_hlt = 1'b0;

        // Get initial EIP (default 0)
        if (!$value$plusargs("eip=%d", eip_arg)) eip_arg = 0;

        // Get control registers
        if (!$value$plusargs("cr0=%d", cr0_arg)) cr0_arg = 32'h80000001;  // PE=1, PG=1
        if (!$value$plusargs("cr2=%d", cr2_arg)) cr2_arg = 32'h00000000;
        if (!$value$plusargs("cr3=%d", cr3_arg)) cr3_arg = 32'h00000000;  // Page dir at 0

        // Get physical address where code is loaded (prefetch bypasses paging)
        if (!$value$plusargs("code_phys_base=%d", code_phys_base)) code_phys_base = 32'h00010000;

        // Start mode (default protected for backward compatibility)
        if (!$value$plusargs("start_protected=%d", start_protected)) start_protected = 1;

        // Get segment descriptor parameters
        // CS
        if (!$value$plusargs("cs_base=%d", cs_base)) cs_base = 32'h10000000;
        if (!$value$plusargs("cs_limit=%d", cs_limit)) cs_limit = 20'hFFFFF;
        if (!$value$plusargs("cs_flags=%d", cs_flags)) cs_flags = DEFAULT_CODE_FLAGS;
        // DS
        if (!$value$plusargs("ds_base=%d", ds_base)) ds_base = 32'h20000000;
        if (!$value$plusargs("ds_limit=%d", ds_limit)) ds_limit = 20'hFFFFF;
        if (!$value$plusargs("ds_flags=%d", ds_flags)) ds_flags = DEFAULT_DATA_FLAGS;
        // SS
        if (!$value$plusargs("ss_base=%d", ss_base)) ss_base = 32'h30000000;
        if (!$value$plusargs("ss_limit=%d", ss_limit)) ss_limit = 20'hFFFFF;
        if (!$value$plusargs("ss_flags=%d", ss_flags)) ss_flags = DEFAULT_DATA_FLAGS;
        // ES
        if (!$value$plusargs("es_base=%d", es_base)) es_base = 32'h00000000;
        if (!$value$plusargs("es_limit=%d", es_limit)) es_limit = 20'hFFFFF;
        if (!$value$plusargs("es_flags=%d", es_flags)) es_flags = DEFAULT_DATA_FLAGS;
        // FS
        if (!$value$plusargs("fs_base=%d", fs_base)) fs_base = 32'h00000000;
        if (!$value$plusargs("fs_limit=%d", fs_limit)) fs_limit = 20'hFFFFF;
        if (!$value$plusargs("fs_flags=%d", fs_flags)) fs_flags = DEFAULT_DATA_FLAGS;
        // GS
        if (!$value$plusargs("gs_base=%d", gs_base)) gs_base = 32'h00000000;
        if (!$value$plusargs("gs_limit=%d", gs_limit)) gs_limit = 20'hFFFFF;
        if (!$value$plusargs("gs_flags=%d", gs_flags)) gs_flags = DEFAULT_DATA_FLAGS;

        // Real-mode: override segment descriptors to 16-bit mode
        if (!start_protected) begin
            if (!$value$plusargs("cs_base=%d", cs_base)) cs_base = code_phys_base;
            if (!$value$plusargs("ds_base=%d", ds_base)) ds_base = 32'h00000000;
            if (!$value$plusargs("ss_base=%d", ss_base)) ss_base = 32'h00000000;
            if (!$value$plusargs("cs_limit=%d", cs_limit)) cs_limit = 20'h0FFFF;
            if (!$value$plusargs("ds_limit=%d", ds_limit)) ds_limit = 20'h0FFFF;
            if (!$value$plusargs("ss_limit=%d", ss_limit)) ss_limit = 20'h0FFFF;
            if (!$value$plusargs("es_limit=%d", es_limit)) es_limit = 20'h0FFFF;
            if (!$value$plusargs("fs_limit=%d", fs_limit)) fs_limit = 20'h0FFFF;
            if (!$value$plusargs("gs_limit=%d", gs_limit)) gs_limit = 20'h0FFFF;
            if (!$value$plusargs("cs_flags=%d", cs_flags)) cs_flags = RM_CODE_FLAGS;
            if (!$value$plusargs("ds_flags=%d", ds_flags)) ds_flags = RM_DATA_FLAGS;
            if (!$value$plusargs("ss_flags=%d", ss_flags)) ss_flags = RM_DATA_FLAGS;
            if (!$value$plusargs("es_flags=%d", es_flags)) es_flags = RM_DATA_FLAGS;
            if (!$value$plusargs("fs_flags=%d", fs_flags)) fs_flags = RM_DATA_FLAGS;
            if (!$value$plusargs("gs_flags=%d", gs_flags)) gs_flags = RM_DATA_FLAGS;
        end

        // Initial segment selectors:
        // - protected start defaults to canonical GDT selectors
        // - real-mode start defaults to CS derived from code physical address
        if (!$value$plusargs("init_cs=%d", init_cs))
            init_cs = start_protected ? 16'h0008 : ((code_phys_base >> 4) & 16'hFFFF);
        if (!$value$plusargs("init_ds=%d", init_ds))
            init_ds = start_protected ? 16'h0010 : 16'h0000;
        if (!$value$plusargs("init_ss=%d", init_ss))
            init_ss = start_protected ? 16'h0018 : 16'h0000;
        if (!$value$plusargs("init_es=%d", init_es))
            init_es = start_protected ? 16'h0020 : 16'h0000;
        if (!$value$plusargs("init_fs=%d", init_fs))
            init_fs = start_protected ? 16'h0028 : 16'h0000;
        if (!$value$plusargs("init_gs=%d", init_gs))
            init_gs = start_protected ? 16'h0030 : 16'h0000;

        // Initial default operand-size mode
        if (!$value$plusargs("d_init=%d", d_init))
            d_init = start_protected ? 1 : 0;

        init_eax = 0; init_ebx = 0; init_ecx = 0; init_edx = 0;
        init_esi = 0; init_edi = 0; init_ebp = 0; init_esp = 32'h0000ff00;
        init_eflags = 32'h00000002;
        void'($value$plusargs("init_eax=%h", init_eax));
        void'($value$plusargs("init_ebx=%h", init_ebx));
        void'($value$plusargs("init_ecx=%h", init_ecx));
        void'($value$plusargs("init_edx=%h", init_edx));
        void'($value$plusargs("init_esi=%h", init_esi));
        void'($value$plusargs("init_edi=%h", init_edi));
        void'($value$plusargs("init_ebp=%h", init_ebp));
        void'($value$plusargs("init_esp=%h", init_esp));
        void'($value$plusargs("init_eflags=%h", init_eflags));

        init_ldtr = 0; init_tr = 0;
        init_gdt_base = 0; init_gdt_limit = 20'h003ff;
        init_idt_base = 0; init_idt_limit = 20'h003ff;
        ldt_base = 0; ldt_limit = 0; ldt_flags = 0;
        tr_base = 0; tr_limit = 0; tr_flags = 0;
        void'($value$plusargs("init_ldtr=%h", init_ldtr));
        void'($value$plusargs("init_tr=%h", init_tr));
        void'($value$plusargs("gdt_base=%h", init_gdt_base));
        void'($value$plusargs("gdt_limit=%h", init_gdt_limit));
        void'($value$plusargs("idt_base=%h", init_idt_base));
        void'($value$plusargs("idt_limit=%h", init_idt_limit));
        void'($value$plusargs("ldt_base=%h", ldt_base));
        void'($value$plusargs("ldt_limit=%h", ldt_limit));
        void'($value$plusargs("ldt_flags=%h", ldt_flags));
        void'($value$plusargs("tr_base=%h", tr_base));
        void'($value$plusargs("tr_limit=%h", tr_limit));
        void'($value$plusargs("tr_flags=%h", tr_flags));

        stop_eip_valid = $value$plusargs("stop_eip=%h", stop_eip);
        if (!$value$plusargs("stop_cs=%h", stop_cs)) stop_cs = init_cs;
        if (!$value$plusargs("stop_occurrence=%d", stop_occurrence)) stop_occurrence = 1;
        if (stop_occurrence < 1) stop_occurrence = 1;
        stop_match_count = 0;
        if (!$value$plusargs("checksum_count=%d", checksum_count)) begin
            checksum_count = 1;
            if (!$value$plusargs("checksum_start=%h", checksum_start[0])) checksum_start[0] = 0;
            if (!$value$plusargs("checksum_bytes=%h", checksum_bytes[0])) checksum_bytes[0] = 0;
        end else begin
            if (checksum_count < 1) checksum_count = 1;
            if (checksum_count > 4) checksum_count = 4;
            for (int i = 0; i < 4; i++) begin
                checksum_start[i] = 0;
                checksum_bytes[i] = 0;
            end
            void'($value$plusargs("checksum0_start=%h", checksum_start[0]));
            void'($value$plusargs("checksum0_bytes=%h", checksum_bytes[0]));
            void'($value$plusargs("checksum1_start=%h", checksum_start[1]));
            void'($value$plusargs("checksum1_bytes=%h", checksum_bytes[1]));
            void'($value$plusargs("checksum2_start=%h", checksum_start[2]));
            void'($value$plusargs("checksum2_bytes=%h", checksum_bytes[2]));
            void'($value$plusargs("checksum3_start=%h", checksum_start[3]));
            void'($value$plusargs("checksum3_bytes=%h", checksum_bytes[3]));
        end

        x87_control_arg = 16'h037f; x87_status_arg = 0;
        x87_tag_arg = 16'hffff; x87_top_arg = 0;
        for (int i = 0; i < 8; i++) x87_fpr_arg[i] = 0;
        void'($value$plusargs("x87_control=%h", x87_control_arg));
        void'($value$plusargs("x87_status=%h", x87_status_arg));
        void'($value$plusargs("x87_tag=%h", x87_tag_arg));
        void'($value$plusargs("x87_top=%h", x87_top_arg));
        void'($value$plusargs("x87_fpr0=%h", x87_fpr_arg[0]));
        void'($value$plusargs("x87_fpr1=%h", x87_fpr_arg[1]));
        void'($value$plusargs("x87_fpr2=%h", x87_fpr_arg[2]));
        void'($value$plusargs("x87_fpr3=%h", x87_fpr_arg[3]));
        void'($value$plusargs("x87_fpr4=%h", x87_fpr_arg[4]));
        void'($value$plusargs("x87_fpr5=%h", x87_fpr_arg[5]));
        void'($value$plusargs("x87_fpr6=%h", x87_fpr_arg[6]));
        void'($value$plusargs("x87_fpr7=%h", x87_fpr_arg[7]));

        $display("[TB] Configuration:");
        $display("[TB]   mode=%s", start_protected ? "protected-start" : "real-start");
        $display("[TB]   EIP=0x%08X CR0=0x%08X CR3=0x%08X", eip_arg, cr0_arg, cr3_arg);
        $display("[TB]   selectors: CS=%04X DS=%04X SS=%04X ES=%04X FS=%04X GS=%04X",
                 init_cs[15:0], init_ds[15:0], init_ss[15:0], init_es[15:0], init_fs[15:0], init_gs[15:0]);
        $display("[TB]   CS: base=0x%08X limit=0x%05X flags=0x%04X", cs_base, cs_limit, cs_flags);
        $display("[TB]   DS: base=0x%08X limit=0x%05X flags=0x%04X", ds_base, ds_limit, ds_flags);
        $display("[TB]   SS: base=0x%08X limit=0x%05X flags=0x%04X", ss_base, ss_limit, ss_flags);

        // Reset sequence
        #20;
        reset_n = 0;
        #10;

        #50;
        reset_n = 1;
        #1;

        p2i_rst_state(1'b0);                                                        // P2i Lab (+reset_at, at the end)
        start_state;
        $display("[TB] CPU reset complete, starting execution");
        $display("");

        // P2i Lab (2026-12-24): +reset_at=N: N clocks behind its start the processor is reset (+reset_len=L clocks, 16; the MiSTer holds it for thousands at its Reset
        // and for 15 after a triple fault), the bench's memory and signals go back to their start, and the program runs again from its first instruction. The words
        // behind the mark 5E5E5E5E must be those of a first start, and the clocks, too. What the reset leaves is compared with what it left the first time.
        if ($value$plusargs("reset_at=%d", reset_at)) begin
            void'($value$plusargs("reset_len=%d", reset_len));
            repeat (reset_at) @(posedge clk);
            #1;
            $display("IO WR port=00e4 data=5e5e5e5e");
            $display("[TB] reset at cycle %0d, CS:EIP %04X:%08X, microcode %03X, CR0 %08X, EFLAGS %08X", cycle, dut.CS, dut.EIP, dut.uc_addr, dut.CR0, dut.EFLAGS);
            reset_n = 0;
            repeat (reset_len) @(posedge clk);
            #1;
            for (int i = 0; i < mem_lim; i++) mem[i] = 8'h00;
            $readmemh(memfile, mem);
            for (int i = 0; i < 4096; i++) mem_top[i] = 8'h00;
            if ($test$plusargs("rstx_clear")) -> clear_x87_regs;    // the x87's registers, which a reset leaves as they are
            intr = 1'b0; nmi = 1'b0; intr_request = 1'b0; nmi_request = 1'b0; intr_delay = 0; signal_delay_cycles = 50; signal_delay_instr = 0;
            intr_instr_remaining = 0; nmi_instr_remaining = 0; intr_hardwired_load_arm = 1'b0; nmi_pulse_cycles = 1; nmi_hold_count = 0;
            inta_first = 1'b0; inta_resp_pending = 1'b0; intr_vector = 8'h20;
            rd_wait_count = 0; rd_remaining = 8'd0; rd_index = 8'd0; rd_io_pending = 1'b0; wr_wait_count = 0; resp_valid = 1'b0;
            test_status = 8'h00; test_data = 32'h0; test_done = 1'b0; e4_n = 0; e4_s = 32'd0;
            cycle = 0; instruction_count = 0; prev_instruction_boundary = 1'b0; hlt_halted = 1'b0;
            vipt_ea_interlock_cycles = 0; vipt_store_wait_issues = 0; vipt_store_replays = 0; vipt_store_replay_pending = 1'b0;
            dma_valid = 1'b0; dma_wait = 0;
            @(negedge clk);
            reset_n = 1;
            #1;
            p2i_rst_state(1'b1);
            start_state;
        end
    end

    int reset_at = 0, reset_len = 16;
    logic [31:0] rst_w [0:63];
    // What the reset leaves of the program's registers, before the bench writes its own start state: kept the first time, compared the second time
    task p2i_rst_state(input bit again);
        automatic logic [31:0] w [0:63];
        for (int k = 0; k < 64; k++) w[k] = 32'd0;
        w[0] = {dut.CS, dut.DS}; w[1] = {dut.SS, dut.ES}; w[2] = {dut.FS, dut.GS}; w[3] = {dut.LDTR, dut.TR}; w[4] = dut.EIP; w[5] = dut.EFLAGS; w[6] = dut.CR0;
        w[7] = dut.CR2; w[8] = dut.CR3; w[9] = dut.DR6; w[10] = dut.DR7; for (int k = 0; k < 4; k++) w[11 + k] = dut.DR03[k];
        w[15] = dut.seg_unit.gdt_base; w[16] = {12'd0, dut.seg_unit.gdt_limit}; w[17] = dut.seg_unit.idt_base; w[18] = {12'd0, dut.seg_unit.idt_limit};
        for (int k = 0; k < 8; k++) {w[20 + 3 * k], w[21 + 3 * k], w[22 + 3 * k]} = 96'(dut.seg_unit.desc_cache[k]);
        for (int k = 0; k < 64; k++) begin
            if (!again) rst_w[k] = w[k];
            else if (rst_w[k] !== w[k]) $display("P2I RESET MISMATCH: register word %0d is %08x behind the second reset, %08x behind the first", k, w[k], rst_w[k]);
        end
    endtask

    task start_state;
        // Initialize CPU state immediately after reset release, before the next
        // clock edge. Write the compact hidden-descriptor bank directly.
        dut.CS = init_cs[15:0];
        dut.DS = init_ds[15:0];
        dut.SS = init_ss[15:0];
        dut.ES = init_es[15:0];
        dut.FS = init_fs[15:0];
        dut.GS = init_gs[15:0];
        dut.LDTR = init_ldtr;
        dut.TR = init_tr;

        dut.EIP = eip_arg;

        dut.seg_unit.desc_cache[1] = build_seg_desc(cs_base, cs_limit[19:0], cs_flags);
        dut.seg_unit.desc_cache[3] = build_seg_desc(ds_base, ds_limit[19:0], ds_flags);
        dut.seg_unit.desc_cache[2] = build_seg_desc(ss_base, ss_limit[19:0], ss_flags);
        dut.seg_unit.desc_cache[0] = build_seg_desc(es_base, es_limit[19:0], es_flags);
        dut.seg_unit.desc_cache[4] = build_seg_desc(fs_base, fs_limit[19:0], fs_flags);
        dut.seg_unit.desc_cache[5] = build_seg_desc(gs_base, gs_limit[19:0], gs_flags);
        dut.seg_unit.desc_cache[6] = build_seg_desc(tr_base, tr_limit, tr_flags);
        dut.seg_unit.desc_cache[7] = build_seg_desc(ldt_base, ldt_limit, ldt_flags);
        dut.seg_unit.gdt_base = init_gdt_base;
        dut.seg_unit.gdt_limit = init_gdt_limit;
        dut.seg_unit.idt_base = init_idt_base;
        dut.seg_unit.idt_limit = init_idt_limit;
        dut.seg_unit.desc_cache[1].D_B = d_init[0];

        // Snapshot restore supplies architectural linear state. Ordinary tests
        // retain their existing direct physical-code initialization.
        dut.prefetch_inst.pf_fetch_addr = snapshot_mode ?
                                           cs_base + eip_arg :
                                           code_phys_base + eip_arg;

        // General registers = 0
        dut.EAX = init_eax;
        dut.ECX = init_ecx;
        dut.EDX = init_edx;
        dut.EBX = init_ebx;
        dut.ESP = init_esp;
        dut.EBP = init_ebp;
        dut.ESI = init_esi;
        dut.EDI = init_edi;

        // Flags and control
        dut.EFLAGS = init_eflags;
        dut.CR0 = cr0_arg;
        dut.CR2 = cr2_arg;
        dut.CR3 = cr3_arg;

        if (snapshot_mode)
            -> load_snapshot_x87_state;
    endtask

    // Main test loop
    always @(posedge clk) begin
        if (reset_n) begin
            cycle <= cycle + 1;

            if (triple_fault_reset && $test$plusargs("expect_triple_fault")) begin
                $display("");
                $display("========================================");
                $display("  TEST PASSED! Triple-fault reset requested.");
                $display("  Total cycles: %0d", cycle);
                $display("========================================");
                #50;
                $finish;
            end

            // Count architectural issue transfers. RNI can remain asserted on
            // adjacent boundaries, so edge-counting it undercounts throughput.
            prev_instruction_boundary <= instruction_boundary;
            if (dut.i_issue)
                instruction_count <= instruction_count + 1;

            // EIP still names the matching instruction on i_issue.  Counting
            // occurrences permits stable loop/body boundaries as well as a
            // traditional first return-address stop.
            if (stop_eip_valid && dut.i_issue &&
                (dut.CS == stop_cs[15:0]) && (dut.EIP == stop_eip)) begin
                if ((stop_match_count + 1) < stop_occurrence) begin
                    stop_match_count <= stop_match_count + 1;
                end else begin
                    longint unsigned checksum [0:3];
                    // Stores still in the D-cache write path at the stop are
                    // part of the architectural state: overlay them, oldest
                    // first, so the hash does not depend on drain timing.
                    logic [7:0] pend [int unsigned];
                    begin
                        int unsigned depth, k, slot;
                        depth = $size(dut.memory_inst.cache_unit_inst.dcache_inst.storeq_valid);
                        for (k = 0; k < depth; k++) begin
                            slot = (dut.memory_inst.cache_unit_inst.dcache_inst.storeq_tail + k) % depth;
                            if (dut.memory_inst.cache_unit_inst.dcache_inst.storeq_valid[slot])
                                for (int b = 0; b < 4; b++)
                                    if (dut.memory_inst.cache_unit_inst.dcache_inst.storeq_be[slot][b])
                                        pend[{dut.memory_inst.cache_unit_inst.dcache_inst.storeq_addr[slot], 2'b00} + b] =
                                            dut.memory_inst.cache_unit_inst.dcache_inst.storeq_data[slot][8*b +: 8];
                        end
                        // An accepted store still in lookup (S_LOOKUP = 2) is younger.
                        if (dut.memory_inst.cache_unit_inst.dcache_inst.state == 3'd2 &&
                            dut.memory_inst.cache_unit_inst.dcache_inst.req_valid_r &&
                            dut.memory_inst.cache_unit_inst.dcache_inst.req_write_r &&
                            !dut.memory_inst.cache_unit_inst.dcache_inst.req_protect_write_r)
                            for (int b = 0; b < 4; b++)
                                if (dut.memory_inst.cache_unit_inst.dcache_inst.req_be_r[b])
                                    pend[{dut.memory_inst.cache_unit_inst.dcache_inst.req_addr_r[31:2], 2'b00} + b] =
                                        dut.memory_inst.cache_unit_inst.dcache_inst.req_din_r[8*b +: 8];
                        // An older instruction's store presented on this very edge is youngest.
                        if (dut.memory_inst.cache_unit_inst.dcache_cpu_req &&
                            dut.memory_inst.cache_unit_inst.dcache_cpu_write)
                            for (int b = 0; b < 4; b++)
                                if (dut.memory_inst.cache_unit_inst.dcache_cpu_be[b])
                                    pend[{dut.memory_inst.cache_unit_inst.dcache_cpu_addr[31:2], 2'b00} + b] =
                                        dut.memory_inst.cache_unit_inst.dcache_cpu_wdata[8*b +: 8];
                    end
                    for (int range_index = 0; range_index < checksum_count; range_index++) begin
                        checksum[range_index] = 64'hcbf29ce484222325;
                        for (int i = 0; i < checksum_bytes[range_index]; i++) begin
                            if ((checksum_start[range_index] + i) < mem_lim) begin
                                int unsigned a;
                                a = checksum_start[range_index] + i;
                                checksum[range_index] = checksum[range_index] ^
                                                        (pend.exists(a) ? pend[a] : mem[a]);
                                checksum[range_index] = checksum[range_index] *
                                                        64'h00000100000001b3;
                            end
                        end
                    end
                    begin
                        string dump_file;
                        int fd;
                        if ($value$plusargs("dump_low_mem=%s", dump_file)) begin
                            fd = $fopen(dump_file, "w");
                            for (int unsigned a = 0; a < 32'h000a0000; a++)
                                $fwrite(fd, "%02x\n", pend.exists(a) ? pend[a] : mem[a]);
                            $fclose(fd);
                        end
                    end
                    $display("");
                    $display("========================================");
                    $display("  SNAPSHOT COMPLETE");
                    $display("  Stop occurrence: %0d", stop_occurrence);
                    $display("  Total cycles: %0d", cycle);
                    $display("  Total instructions: %0d", instruction_count);
                    $display("  CPI: %f", instruction_count ?
                             real'(cycle) / real'(instruction_count) : 0.0);
                    $display("  x87 commands: %0d", x87_command_count);
                    $display("  x87 direct loads: %0d", x87_direct_load_count);
                    $display("  x87 control busy cycles: %0d", x87_control_busy_cycles);
                    $display("  x87 executor busy cycles: %0d", x87_executor_busy_cycles);
                    $display("  x87 WAIT stall cycles: %0d", x87_wait_stall_cycles);
                    if ($test$plusargs("profile_x87")) begin
                    for (int i = 0; i < 2048; i++) begin
                        if (x87_fop_count[i] != 0)
                            $display("X87_FOP protocol %03x %0d", i, x87_fop_count[i]);
                        if (x87_direct_load_fop_count[i] != 0)
                            $display("X87_FOP direct-load %03x %0d", i,
                                     x87_direct_load_fop_count[i]);
                    end
                    for (int i = 0; i < 16; i++) begin
                        if (x87_exec_start_count[i] != 0)
                            $display("X87_EXEC %0d %0d %0d", i,
                                     x87_exec_start_count[i],
                                     x87_exec_busy_count[i]);
                    end
                end
                    if ($test$plusargs("profile_cpu")) begin
                    for (int i = 0; i < 4096; i++) begin
                        if (cpu_entry_count[i] != 0)
                            $display("CPU_ENTRY %03x %0d %0d %0d %0d %0d", i,
                                     cpu_entry_count[i], cpu_entry_cycles[i],
                                     cpu_entry_mem_stall[i], cpu_entry_x87_stall[i],
                                     cpu_entry_frontend_wait[i]);
                    end
                    for (int i = 0; i < 256; i++) begin
                        if (cpu_opcode_count[i] != 0)
                            $display("CPU_OPCODE %02x %0d %0d", i,
                                     cpu_opcode_count[i], cpu_opcode_cycles[i]);
                    end
                    for (int i = 0; i < 2; i++)
                        $display("CPU_HARDWIRED %0d %0d %0d", i,
                                 cpu_hardwired_count[i], cpu_hardwired_cycles[i]);
                    for (int i = 0; i < 8; i++) begin
                        if (cpu_commit_count[i] != 0)
                            $display("CPU_COMMIT %0d %0d %0d", i,
                                     cpu_commit_count[i], cpu_commit_cycles[i]);
                    end
                    for (int i = 0; i < 10; i++)
                        $display("CPU_STATE %0d %0d", i, cpu_stall_cycles[i]);
                    for (int i = 0; i < 12; i++)
                        $display("CPU_LOAD_CHAIN %0d %0d", i,
                                 cpu_load_chain[i]);
                    for (int i = 0; i < 17; i++)
                        $display("CPU_LOAD_INTERVAL %0d %0d", i,
                                 cpu_load_intervals[i]);
                    for (int i = 0; i < 8; i++) begin
                        $display("CPU_LOAD_ISSUE %0d %0d", i,
                                 cpu_load_issue[i]);
                        $display("CPU_LOAD_RESULT %0d %0d", i,
                                 cpu_load_result[i]);
                        $display("CPU_BRANCH_RESULT %0d %0d", i,
                                 cpu_branch_result[i]);
                        $display("CPU_X87_WAIT_REASON %0d %0d", i,
                                 cpu_x87_wait_reason[i]);
                    end
                    for (int i = 0; i < 2; i++)
                        for (int j = 0; j < 4; j++)
                            $display("CPU_LOAD_SUCCESSOR %0d %0d %0d", i, j,
                                     cpu_load_successor[i][j]);
                    for (int path = 0; path < 3; path++) begin
                        for (int interval = 0; interval < 17; interval++) begin
                            if (cpu_load_path_interval[path][interval] != 0)
                                $display("CPU_LOAD_PATH_INTERVAL %0d %0d %0d",
                                         path, interval,
                                         cpu_load_path_interval[path][interval]);
                        end
                        for (int dependency = 0; dependency < 4; dependency++) begin
                            if (cpu_load_path_successor_count[path][dependency] != 0)
                                $display("CPU_LOAD_PATH_SUCCESSOR %0d %0d %0d %0d",
                                         path, dependency,
                                         cpu_load_path_successor_count[path][dependency],
                                         cpu_load_path_successor_cycles[path][dependency]);
                        end
                        for (int entry = 0; entry < 4096; entry++) begin
                            if (cpu_load_next_entry_count[path][entry] != 0)
                                $display("CPU_LOAD_NEXT_ENTRY %0d %03x %0d %0d",
                                         path, entry,
                                         cpu_load_next_entry_count[path][entry],
                                         cpu_load_next_entry_cycles[path][entry]);
                        end
                        for (int addr32 = 0; addr32 < 2; addr32++)
                            for (int size = 0; size < 3; size++)
                                for (int ea_class = 0; ea_class < 3; ea_class++)
                                    for (int alignment = 0; alignment < 4;
                                         alignment++) begin
                                        if (cpu_load_form_count[path][addr32][size]
                                                               [ea_class][alignment] != 0)
                                            $display("CPU_LOAD_FORM %0d %0d %0d %0d %0d %0d %0d",
                                                path, addr32, size, ea_class,
                                                alignment,
                                                cpu_load_form_count[path][addr32][size]
                                                                   [ea_class][alignment],
                                                cpu_load_form_cycles[path][addr32][size]
                                                                    [ea_class][alignment]);
                                    end
                    end
                    for (int i = 0; i < 5; i++)
                        $display("CPU_REP_ELEMENTS %0d %0d", i,
                                 cpu_rep_elements[i]);
                    for (int i = 0; i < 17; i++)
                        $display("CPU_STORE_INTERVAL %0d %0d", i,
                                 cpu_store_intervals[i]);
                    for (int i = 0; i < 10; i++)
                        $display("CPU_STORE_STATE %0d %0d", i,
                                 cpu_store_states[i]);
                    for (int i = 0; i < 4096; i++) begin
                        if (cpu_store_next_entry[i] != 0)
                            $display("CPU_STORE_NEXT_ENTRY %03x %0d %0d %0d %0d",
                                     i, cpu_store_next_entry[i],
                                     cpu_store_next_entry_gap[i][1],
                                     cpu_store_next_entry_gap[i][2],
                                     cpu_store_next_entry_gap[i][3]);
                    end
                    for (int i = 0; i < 256; i++) begin
                        if (cpu_store_next_opcode[i] != 0)
                            $display("CPU_STORE_NEXT_OPCODE %02x %0d %0d %0d %0d",
                                     i, cpu_store_next_opcode[i],
                                     cpu_store_next_opcode_gap[i][1],
                                     cpu_store_next_opcode_gap[i][2],
                                     cpu_store_next_opcode_gap[i][3]);
                    end
                end
                    for (int range_index = 0; range_index < checksum_count; range_index++)
                        $display("  FNV64[%08x+%08x]: %016x",
                                 checksum_start[range_index], checksum_bytes[range_index],
                                 checksum[range_index]);
                    $display("  CS:EIP: %04X:%08X", dut.CS, dut.EIP);
                    $display("========================================");
                    #50;
                    $finish;
                end
            end

            // Test completed
            if (test_done) begin
                if ($test$plusargs("cache_audit")) begin
                    #400;
                    cache_audit;
                end
                #50;
                $finish;
            end

            // Timeout
            if (cycle >= max_cycles) begin
                $display("");
                $display("========================================");
                $display("  TIMEOUT after %0d cycles", max_cycles);
                $display("  Test status: 0x%02X", test_status);
                $display("  Test data: 0x%08X", test_data);
                $display("  Instructions: %0d", instruction_count);
                $display("  CS:EIP: %04X:%08X", dut.CS, dut.EIP);
                $display("========================================");
                $finish;
            end

            // Fuzzing: +fuzz_irq_period=N raises INTR at random, about once
            // every N cycles while none is pending; INTA clears it as usual.
            if (fuzz_irq_period > 0 && !intr && !inta_first &&
                ($urandom % fuzz_irq_period) == 0)
                intr <= 1'b1;

            // Hardware interrupt signal generation
            // The load's first cycle, executed from the ROM or as a direct load
            // (whose ROM word does not execute).
            if (intr_hardwired_load_arm && dut.i_first && !dut.stall &&
                (dut.uc_addr == 12'h019) && dut.recipe_state.hardwired &&
                (dut.recipe_state.commit_sel == z486_pkg::RECIPE_COMMIT_MEM) &&
                dut.d2_vipt_candidate) begin
                intr_hardwired_load_arm <= 1'b0;
                intr <= 1'b1;
                if ($test$plusargs("trace_io"))
                    $display("[TB] INTR asserted during hardwired load at cycle %0d",
                             cycle);
            end

            if (intr_delay > 0) begin
                intr_delay <= intr_delay - 1;
                if (intr_delay == 1) begin
                    if (intr_request) begin
                        intr <= 1'b1;
                        intr_request <= 1'b0;
                        if ($test$plusargs("trace_io"))
                            $display("[TB] INTR asserted at cycle %0d", cycle);
                    end
                    if (nmi_request) begin
                        nmi <= 1'b1;
                        nmi_hold_count <= nmi_pulse_cycles;
                        nmi_request <= 1'b0;
                        if ($test$plusargs("trace_io"))
                            $display("[TB] NMI asserted at cycle %0d", cycle);
                    end
                end
            end

            // Deterministic trigger mode: count retired instructions.
            // This is useful for shadow-window tests (STI/MOV SS).
            if (instruction_boundary && !prev_instruction_boundary) begin
                if (intr_request && intr_instr_remaining > 0) begin
                    intr_instr_remaining <= intr_instr_remaining - 1;
                    if (intr_instr_remaining == 1) begin
                        intr <= 1'b1;
                        intr_request <= 1'b0;
                        if ($test$plusargs("trace_io"))
                            $display("[TB] INTR asserted at retired-instr=%0d (cycle %0d)",
                                     instruction_count + 1, cycle);
                    end
                end
                if (nmi_request && nmi_instr_remaining > 0) begin
                    nmi_instr_remaining <= nmi_instr_remaining - 1;
                    if (nmi_instr_remaining == 1) begin
                        nmi <= 1'b1;
                        nmi_hold_count <= nmi_pulse_cycles;
                        nmi_request <= 1'b0;
                        if ($test$plusargs("trace_io"))
                            $display("[TB] NMI asserted at retired-instr=%0d (cycle %0d)",
                                     instruction_count + 1, cycle);
                    end
                end
            end
            if (nmi_hold_count > 0) begin
                nmi_hold_count <= nmi_hold_count - 1;
                if (nmi_hold_count == 1)
                    nmi <= 1'b0;
            end

            // Check for HLT (can be disabled for HLT-wakeup interrupt tests)
            // Only an HLT that reached the halt bus cycle ends the test: one
            // above CPL 0 raises #GP instead (still F4 at its boundary).
            if (stop_on_hlt && dut.i.opcode == 8'hF4 && instruction_boundary && !prev_instruction_boundary &&
                hlt_halted) begin
                $display("");
                $display("========================================");
                $display("  HLT EXECUTED");
                $display("  Test status: 0x%02X", test_status);
                $display("  Test data: 0x%08X", test_data);
                $display("  Cycle: %0d", cycle);
                $display("  CS:EIP: %04X:%08X", dut.CS, dut.EIP);
                $display("========================================");
                #100;
                $finish;
            end

            // Optional progress
            if ($test$plusargs("progress") && (cycle % 1000000 == 0))
                $display("Progress: cycle=%0d instr=%0d", cycle, instruction_count);

            // Trace instructions
            // One line per D2 -> EX issue: cycle, EIP after the issue, ROM entry.
            if ($test$plusargs("trace_issue") && dut.i_issue && !dut.stall)
                $display("ISSUE %0d %08X %03X", cycle, dut.EIP, dut.issue_entry);
            // Architectural state as each instruction issues (reference
            // co-simulation): the data unit's capture view merges every GPR
            // write landing on this edge, eflags_fwd the pending flags.
            if ($test$plusargs("trace_state") && dut.i_issue && !dut.stall)
                $display("ST %0d %08X %08X %08X %08X %08X %08X %08X %08X %08X %08X",
                         cycle, dut.EIP,
                         dut.data_unit_inst.gpr_capture_view[0], dut.data_unit_inst.gpr_capture_view[1],
                         dut.data_unit_inst.gpr_capture_view[2], dut.data_unit_inst.gpr_capture_view[3],
                         dut.forwarded_esp,
                         dut.data_unit_inst.gpr_capture_view[5], dut.data_unit_inst.gpr_capture_view[6],
                         dut.data_unit_inst.gpr_capture_view[7], dut.eflags_fwd);
            if ($test$plusargs("trace_instr") && instruction_boundary && !prev_instruction_boundary)
                $display("INSTR[%0d]: CS:EIP=%04X:%08X IR=%02X EAX=%08X",
                         instruction_count, dut.CS, dut.EIP, dut.i.opcode, dut.EAX);

            // Trace microcode execution
            if ($test$plusargs("trace_ucode") && !dut.stall)
                $display("UCODE pc=%03h dest=%02h src=%02h bus=%02h aluop=%02h SIGMA=%08h ESP=%08h IND=%08h CS=%04h wdata=%08h cyc=%0d run=%b",
                         dut.uc_addr, dut.uc_dest, dut.uc_source, dut.uc_buscode, dut.uc_aluop,
                         dut.SIGMA, dut.ESP, dut.IND, dut.CS, dut.mem_wdata, cycle, dut.uc_exec);

            // Trace paging
            if ($test$plusargs("trace_paging") && dut.mem_req_upcoming)
                $display("PAGING: linear=%08X servicing=%0d", dut.ind_linear, dut.mem_servicing);
        end
    end

    // P2i Lab (dmafill): DMA writes beside the CPU, as the PC's DMA controller makes them (a floppy
    // read). +dma_period=N: one about every N clocks. The CPU sees the address (snoop) from the
    // request until memory takes the byte, 2 to +dma_hold=K clocks later (default 20), in a clock
    // where memory is idle or gives the last dword of a read (+dma_rude: in any clock). The address
    // is one of the last lines that the caches asked for, so that many hit a line on its way.
    // +dma_mode=1: the byte is written with the value it has (a program's results must not change).
    // +dma_mode=2: a new value, in the data at 20000h-2EFFFh or in a CCh filler of the code at
    // 10000h-1FFFFh (memrand.py's layout): the results change, +cache_audit must find nothing.
    int dma_period = 0, dma_mode = 1, dma_hold = 20, dma_wait = 0;
    bit dma_rude = 1'b0;
    logic [31:0] dma_rng = 32'h1234_5678;
    logic [31:0] dma_lines [0:7];
    longint dma_n = 0, dma_d = 0, dma_c = 0, dma_p = 0;
    initial begin
        for (int k = 0; k < 8; k++) dma_lines[k] = 32'h0002_0000;
        void'($value$plusargs("dma_period=%d", dma_period));
        void'($value$plusargs("dma_mode=%d", dma_mode));
        void'($value$plusargs("dma_hold=%d", dma_hold));
        if ($value$plusargs("dma_seed=%d", dma_rng)) dma_rng = dma_rng * 32'd2654435761 + 32'd1;
        dma_rude = $test$plusargs("dma_rude");
    end
    function automatic logic [31:0] dma_next(input logic [31:0] x);
        logic [31:0] y;
        y = x ^ (x << 13); y = y ^ (y >> 17); y = y ^ (y << 5);
        return (y == 32'd0) ? 32'd1 : y;
    endfunction
    wire dma_room = dma_rude || ((!rd_busy || ((rd_remaining == 8'd1) && (rd_wait_count == 0))) &&
                                 !(valid && ready));
    always @(posedge clk) if (reset_n && (dma_period > 0)) begin
        dma_rng <= dma_next(dma_rng);
        if (valid && ready && !rd_busy && !write && !io && (burstcount == 8'd4)) begin
            for (int k = 1; k < 8; k++) dma_lines[k] <= dma_lines[k - 1];
            dma_lines[0] <= {addr[31:4], 4'h0};
        end
        if (dma_valid) begin
            if (dut.memory_inst.cache_unit_inst.dcache_store_patch_valid) dma_p <= dma_p + 1;
            if (dma_wait != 0) dma_wait <= dma_wait - 1;
            else if (dma_room && !(valid && ready && write)) begin
                dma_valid <= 1'b0;
                dma_n <= dma_n + 1;
                if (dma_mode == 2) mem[dma_addr & (mem_lim - 1)] <= dma_rng[15:8];
                if ((dut.memory_inst.cache_unit_inst.dcache_inst.state == 3'd3) &&
                    (dut.memory_inst.cache_unit_inst.dcache_inst.req_addr_r[31:4] == dma_addr[31:4]))
                    dma_d <= dma_d + 1;
                if ((dut.memory_inst.cache_unit_inst.icache_inst.state == 3'd3) &&
                    (dut.memory_inst.cache_unit_inst.icache_inst.req_addr_r[31:4] == dma_addr[31:4]))
                    dma_c <= dma_c + 1;
            end
        end else if (!test_done && ((dma_rng[31:8] % dma_period) == 0)) begin
            automatic logic [2:0] k = (dma_rng[2:0] < dma_rng[5:3]) ? dma_rng[2:0] : dma_rng[5:3];
            automatic logic [31:0] a = dma_lines[k] + {28'd0, dma_rng[11:8]};
            automatic logic [31:0] m = a & (mem_lim - 1);
            if ((dma_mode != 2) || ((a >= 32'h0002_0000) && (a < 32'h0002_F000)) ||
                ((a > 32'h0001_0000) && (a < 32'h0001_FFFF) && (mem[m] == 8'hCC) &&
                 (mem[m - 1] == 8'hCC) && (mem[m + 1] == 8'hCC))) begin
                dma_addr <= a;
                dma_valid <= 1'b1;
                dma_wait <= (dma_rng[23:12] % (dma_hold - 1));
            end
        end
    end
    final if (dma_period > 0)
        $display("[TB] DMA writes %0d (into a data line being filled %0d, an instruction line %0d), clocks with a CPU store beside one %0d",
                 dma_n, dma_d, dma_c, dma_p);

    // +cache_audit: after the program's end (its last OUT waits until every store is in memory),
    // every valid line of both caches must hold what memory holds. (Both caches keep 27 physical
    // address bits: a tag entry is the valid bit and the bits above the set.)
    int audit_bad = 0, audit_d = 0, audit_i = 0;
    function automatic logic [31:0] audit_mem(input logic [31:0] a);
        automatic logic [31:0] m = a & (mem_lim - 1);
        return {mem[m + 3], mem[m + 2], mem[m + 1], mem[m]};
    endfunction
    task cache_audit;
        automatic int ds = $size(dut.memory_inst.cache_unit_inst.dcache_inst.tag_way0);
        automatic int is = $size(dut.memory_inst.cache_unit_inst.icache_inst.tag_way0);
        automatic int db = $clog2(ds), ib = $clog2(is);
        for (int w = 0; w < 4; w++) begin
            for (int s = 0; s < ds; s++) begin
                automatic logic [31:0] e, a, c;
                case (w)
                    0: e = 32'(dut.memory_inst.cache_unit_inst.dcache_inst.tag_way0[s]);
                    1: e = 32'(dut.memory_inst.cache_unit_inst.dcache_inst.tag_way1[s]);
                    2: e = 32'(dut.memory_inst.cache_unit_inst.dcache_inst.tag_way2[s]);
                    default: e = 32'(dut.memory_inst.cache_unit_inst.dcache_inst.tag_way3[s]);
                endcase
                a = ((e & ((32'd1 << (23 - db)) - 32'd1)) << (db + 4)) | (s << 4);
                if (e[23 - db]) begin
                    audit_d = audit_d + 1;
                    for (int d = 0; d < 4; d++) begin
                        case (w)
                            0: c = dut.memory_inst.cache_unit_inst.dcache_inst.data_way0[4 * s + d];
                            1: c = dut.memory_inst.cache_unit_inst.dcache_inst.data_way1[4 * s + d];
                            2: c = dut.memory_inst.cache_unit_inst.dcache_inst.data_way2[4 * s + d];
                            default: c = dut.memory_inst.cache_unit_inst.dcache_inst.data_way3[4 * s + d];
                        endcase
                        if (c !== audit_mem(a + 4 * d)) begin
                            audit_bad = audit_bad + 1;
                            if (audit_bad <= 8)
                                $display("P2I CACHE AUDIT: data cache %08x way %0d holds %08x, memory %08x",
                                         a + 4 * d, w, c, audit_mem(a + 4 * d));
                        end
                    end
                end
            end
            for (int s = 0; s < is; s++) begin
                automatic logic [31:0] e, a;
                automatic logic [127:0] c;
                case (w)
                    0: begin
                        e = 32'(dut.memory_inst.cache_unit_inst.icache_inst.tag_way0[s]);
                        c = dut.memory_inst.cache_unit_inst.icache_inst.data_way0[s];
                    end
                    1: begin
                        e = 32'(dut.memory_inst.cache_unit_inst.icache_inst.tag_way1[s]);
                        c = dut.memory_inst.cache_unit_inst.icache_inst.data_way1[s];
                    end
                    2: begin
                        e = 32'(dut.memory_inst.cache_unit_inst.icache_inst.tag_way2[s]);
                        c = dut.memory_inst.cache_unit_inst.icache_inst.data_way2[s];
                    end
                    default: begin
                        e = 32'(dut.memory_inst.cache_unit_inst.icache_inst.tag_way3[s]);
                        c = dut.memory_inst.cache_unit_inst.icache_inst.data_way3[s];
                    end
                endcase
                a = ((e & ((32'd1 << (23 - ib)) - 32'd1)) << (ib + 4)) | (s << 4);
                if (e[23 - ib]) begin
                    audit_i = audit_i + 1;
                    for (int d = 0; d < 4; d++)
                        if (c[32 * d +: 32] !== audit_mem(a + 4 * d)) begin
                            audit_bad = audit_bad + 1;
                            if (audit_bad <= 8)
                                $display("P2I CACHE AUDIT: instruction cache %08x way %0d holds %08x, memory %08x",
                                         a + 4 * d, w, c[32 * d +: 32], audit_mem(a + 4 * d));
                        end
                end
            end
        end
        $display("[TB] cache audit: %0d data lines, %0d instruction lines, %0d dwords that memory does not hold",
                 audit_d, audit_i, audit_bad);
    endtask

endmodule
