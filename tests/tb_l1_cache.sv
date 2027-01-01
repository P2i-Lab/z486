`timescale 1ns/1ns

module tb_l1_cache #(parameter ENABLE_SHARED_MAILBOX = 0, parameter LINE_WRAP = 0);
    reg clk = 0;
    always #5 clk = ~clk;

    reg reset = 1;
    reg cache_enable = 1;

    reg  [31:0] cpu_addr = 32'h0;
    reg  [31:0] cpu_din = 32'h0;
    wire [31:0] cpu_dout;
    reg   [3:0] cpu_be = 4'hF;
    reg         cpu_valid = 1'b0;
    reg         cpu_write = 1'b0;
    wire        cpu_ready;
    wire        cpu_wr_ready;                      // P2i Lab (sqram): a store may come behind another one
    reg         cpu_unc = 1'b0;                    // P2i Lab (sqnofw): this access is of the uncacheable class
    reg         saw_launch_merge = 1'b0;           // a store merged into an entry in the clock in which that one left
    reg  [31:0] last_store_addr = 32'h0;           // (adr27) where the last store went
    integer     clear_met = 0;                     // (tagclr) clocks in which a DMA write's clear met a fill's own tag write
    integer     clear_met_before;
    integer     clear_seen = 0;
    wire        cpu_resp_valid;
    wire        stores_drained;
    reg  [11:0] vipt_probe_offset = 12'd0;
    reg         vipt_probe_valid = 1'b0;
    wire        vipt_probe_ready;
    wire        vipt_probe_accepted;
    reg  [31:0] vipt_resolve_phys_addr = 32'd0;
    reg         vipt_resolve_valid = 1'b0;
    wire [31:0] vipt_resolve_data;
    wire        vipt_resolve_hit;
    reg         vipt_resolve_fill = 0;
    wire        vipt_fill_start;

    wire [31:0] mem_addr;
    wire [31:0] mem_din;
    reg  [31:0] mem_dout = 32'h0;
    reg [127:0] mem_line_dout = 128'h0;
    wire  [3:0] mem_be;
    wire  [7:0] mem_burstcount;
    reg         mem_ready = 1'b0;
    wire        mem_valid;
    wire        mem_write;
    reg         mem_resp_valid = 1'b0;
    reg         mem_line_resp_valid = 1'b0;
    reg         mem_stall = 1'b0;
    reg         resp_hold = 1'b0;                  // P2i Lab (fillhit): no dword for now
    reg         rd_line = 1'b0;                    //   a line read: its address wraps in the line
    reg         wide_mode = 1'b0;
    reg         wide_pending = 1'b0;
    reg  [31:0] wide_addr = 32'h0;
    integer     mem_request_count = 0;
    integer     narrow_response_count = 0;
    integer     line_response_count = 0;
    integer     mem_request_before;
    integer     narrow_response_before;
    integer     line_response_before;
    reg         check_uncached_order = 1'b0;
    reg         saw_uncached_write_104 = 1'b0;

    reg  [31:0] snoop_addr = 32'h0;
    reg         snoop_valid = 1'b0;

    l1_cache #(
        .ENABLE_SHARED_MAILBOX(ENABLE_SHARED_MAILBOX),
        .PROTECT_UMA_ROM(ENABLE_SHARED_MAILBOX),
        .SET_BITS(3),
        .LINE_WRAP(LINE_WRAP)
    ) dut (
        .clk(clk),
        .reset(reset),
        .ramin(3'b111),                            // P2i Lab (ramin): 128 MB

        .cpu_addr(cpu_addr),
        .cpu_preread_offset(cpu_addr[11:0]),
        .cpu_preread_priority(cpu_valid),
        .cpu_store_yield(1'b0),
        .cpu_din(cpu_din),
        .cpu_din_live(32'd0),                       // P2i Lab (stdat): no late data in this bench
        .cpu_din_sel(1'b0),
        .cpu_din_own(1'b0), .cpu_din_dest(32'd0), .cpu_din_rest(32'd0),   // P2i Lab (stnear)
        .cpu_din_off(2'd0),
        .cpu_dout(cpu_dout),
        .cpu_be(cpu_be),
        .cpu_valid(cpu_valid),
        .cpu_valid_nf(cpu_valid),                   // P2i Lab (fsnf)
        .cpu_write(cpu_write),
        .cpu_uncacheable((cpu_addr[31:17] == 15'h5) || cpu_unc),
        .cpu_ready(cpu_ready),
        .cpu_wr_ready(cpu_wr_ready),
        .cpu_resp_valid(cpu_resp_valid),
        .stores_drained(stores_drained),
        .vipt_probe_offset(vipt_probe_offset),
        .vipt_probe_valid(vipt_probe_valid),
        .vipt_probe_d2(1'b0),                       // P2i Lab (probesel)
        .vipt_pra_sum(vipt_probe_offset), .vipt_pra_oth(12'd0), .vipt_pra_ea(1'b1), .vipt_pra_iss(1'b0), .vipt_pra_ld(2'b00),   // P2i Lab (prad)
        .cpu_prio_st(1'b0), .cpu_prio_fs(1'b0), .cpu_prio_pg(cpu_valid),
        .vipt_probe_ready(vipt_probe_ready),
        .vipt_probe_accepted(vipt_probe_accepted),
        .vipt_probe_share_cand(),                   // P2i Lab (pshare)
        .vipt_share_eq_q(),
        .vipt_resolve_phys_addr(vipt_resolve_phys_addr),
        .vipt_resolve_phys_a(vipt_resolve_phys_addr),   // P2i Lab (tlbsel): no TLB in this bench
        .vipt_resolve_phys_b(vipt_resolve_phys_addr),
        .vipt_resolve_sel_a(1'b0),
        .vipt_resolve_valid(vipt_resolve_valid),
        .vipt_resolve_data(vipt_resolve_data),
        .vipt_resolve_hit(vipt_resolve_hit),
        .vipt_resolve_fill(vipt_resolve_fill),
        .nl_on(1'b0),                               // P2i Lab (nlm)
        .vipt_fill_start(vipt_fill_start),

        .mem_addr(mem_addr),
        .mem_din(mem_din),
        .mem_dout(mem_dout),
        .mem_line_dout(mem_line_dout),
        .mem_be(mem_be),
        .mem_burstcount(mem_burstcount),
        .mem_busy(1'b0),
        .mem_valid(mem_valid),
        .mem_write(mem_write),
        .mem_ready(mem_ready),
        .mem_resp_valid(mem_resp_valid),
        .mem_line_resp_valid(mem_line_resp_valid),

        .snoop_addr(snoop_addr),
        .snoop_valid(snoop_valid),
        .store_patch_busy(1'b0), .store_waits(), .fill_wr_open(),
        .cache_enable(cache_enable)
    );

    reg [7:0] mem [0:4095];
    reg [31:0] rd_addr = 32'h0;
    // P2i Lab (xord): the Fast core reads a line in a 486's order, dword first XOR n (l1_cache.sv); +p2i_xord_off: round the line
`ifdef P2I_CORE_FAST
    bit         xord = 1'b1;
`else
    bit         xord = 1'b0;
`endif
    initial if ($test$plusargs("p2i_xord_off")) xord = 1'b0;
    reg        rd_f0 = 1'b0;                       // bit 0 of the line's first dword
    reg [7:0] rd_left = 8'd0;

    task automatic mem_put32(input [31:0] addr, input [31:0] data);
    begin
        mem[addr + 0] = data[7:0];
        mem[addr + 1] = data[15:8];
        mem[addr + 2] = data[23:16];
        mem[addr + 3] = data[31:24];
    end
    endtask

    task automatic vipt_read(
        input [31:0] linear_addr,
        input [31:0] physical_addr,
        input        expected_hit,
        input [31:0] expected_data
    );
    begin
        do @(negedge clk); while (!vipt_probe_ready);
        vipt_probe_offset = linear_addr[11:0];
        vipt_probe_valid = 1'b1;
        @(negedge clk);
        vipt_probe_valid = 1'b0;
        vipt_resolve_phys_addr = physical_addr;
        vipt_resolve_valid = 1'b1;
        #1;
        if (ENABLE_SHARED_MAILBOX && physical_addr[31:13] == 19'h67 && vipt_fill_start)
            $fatal(1, "mailbox VIPT fill started");
        if (vipt_resolve_hit !== expected_hit) begin
            $display("L1 VIPT HIT FAIL la=%08x pa=%08x got=%0b expected=%0b",
                     linear_addr, physical_addr, vipt_resolve_hit, expected_hit);
            $fatal(1);
        end
        if (expected_hit && vipt_resolve_data !== expected_data) begin
            $display("L1 VIPT DATA FAIL pa=%08x got=%08x expected=%08x",
                     physical_addr, vipt_resolve_data, expected_data);
            $fatal(1);
        end
        @(negedge clk);
        vipt_resolve_valid = 1'b0;
    end
    endtask

    // P2i Lab (fillhit): one dword of the line read held by resp_hold; it is written into the cache at
    // the next clock edge. A probe of one dword: now (beside that write) or when the cache takes one.
    task automatic fill_step;
    begin
        @(negedge clk);
        resp_hold = 1'b0;
        @(negedge clk);
        resp_hold = 1'b1;
    end
    endtask

    task automatic vipt_peek(input [31:0] addr, input now, output hit, output [31:0] data);
    begin
        if (!now)
            do @(negedge clk); while (!vipt_probe_ready);
        vipt_probe_offset = addr[11:0];
        vipt_probe_valid = 1'b1;
        @(negedge clk);
        vipt_probe_valid = 1'b0;
        vipt_resolve_phys_addr = addr;
        vipt_resolve_valid = 1'b1;
        #1;
        hit = vipt_resolve_hit;
        data = vipt_resolve_data;
        @(negedge clk);
        vipt_resolve_valid = 1'b0;
    end
    endtask

    // the dwords of a line, the dwords that must hit, and (others) the hits among the set's four old lines
    task automatic fill_look(input integer w, input integer k, input [31:0] line, input [3:0] in,
                             input integer others);
        reg        h;
        reg [31:0] d;
        integer    n;
    begin
        for (integer m = 0; m < 4; m = m + 1) begin
            vipt_peek(line + 4 * m, 1'b0, h, d);
            if (h !== in[m] || (h && d !== mem_get32(line + 4 * m))) begin
                $display("L1 FILLHIT FAIL missing %0d after %0d dwords: dword %0d hit %0b data %08x", w, k, m, h, d);
                $fatal(1);
            end
        end
        n = 0;
        for (integer m = 0; m < 4; m = m + 1) begin
            vipt_peek(32'h350 + 32'h80 * m + 4 * ((m + k) & 3), 1'b0, h, d);
            if (h) n = n + 1;
            if (h && d !== mem_get32(32'h350 + 32'h80 * m + 4 * ((m + k) & 3))) begin
                $display("L1 FILLHIT FAIL missing %0d after %0d dwords: old line %0d data %08x", w, k, m, d);
                $fatal(1);
            end
        end
        if (n != others) begin
            $display("L1 FILLHIT FAIL missing %0d after %0d dwords: %0d old lines hit, not %0d", w, k, n, others);
            $fatal(1);
        end
    end
    endtask

    function automatic [31:0] mem_get32(input [31:0] addr);
        if (addr[31:25] == 7'b0000001) begin
            case (addr[3:2])
                2'd0: mem_get32 = 32'h1357_9BDF;
                2'd1: mem_get32 = 32'h2468_ACE0;
                2'd2: mem_get32 = 32'h55AA_00FF;
                default: mem_get32 = 32'hAA55_FF00;
            endcase
        end else begin
            mem_get32 = {mem[addr[11:0] + 3], mem[addr[11:0] + 2],
                         mem[addr[11:0] + 1], mem[addr[11:0] + 0]};
        end
    endfunction

    always_ff @(posedge clk) begin
        mem_ready <= 1'b0;
        mem_resp_valid <= 1'b0;
        mem_line_resp_valid <= 1'b0;
        mem_dout <= 32'h0;

        if (wide_pending) begin
            mem_line_dout <= {mem_get32(wide_addr + 32'd12),
                              mem_get32(wide_addr + 32'd8),
                              mem_get32(wide_addr + 32'd4),
                              mem_get32(wide_addr)};
            mem_line_resp_valid <= 1'b1;
            wide_pending <= 1'b0;
            line_response_count <= line_response_count + 1;
        end

        if (rd_left != 8'd0 && !resp_hold) begin
            mem_resp_valid <= 1'b1;
            mem_dout <= mem_get32(rd_addr);
            rd_addr <= rd_line ? {rd_addr[31:4], xord ? {rd_addr[3] ^ rd_addr[2] ^ rd_f0, ~rd_addr[2]} : rd_addr[3:2] + 2'd1, 2'b00}
                               : rd_addr + 32'd4;
            rd_left <= rd_left - 8'd1;
            narrow_response_count <= narrow_response_count + 1;
        end

        if (mem_valid && !mem_ready && rd_left == 8'd0 && !wide_pending &&
            !mem_stall) begin
            mem_ready <= 1'b1;
            mem_request_count <= mem_request_count + 1;
            if (mem_write) begin
                if (check_uncached_order && mem_addr == 32'h000A_0104)
                    saw_uncached_write_104 <= 1'b1;
                if (mem_be[0]) mem[mem_addr[11:0] + 0] <= mem_din[7:0];
                if (mem_be[1]) mem[mem_addr[11:0] + 1] <= mem_din[15:8];
                if (mem_be[2]) mem[mem_addr[11:0] + 2] <= mem_din[23:16];
                if (mem_be[3]) mem[mem_addr[11:0] + 3] <= mem_din[31:24];
            end else if (wide_mode && mem_burstcount == 8'd4) begin
                wide_addr <= {mem_addr[31:4], 4'h0};
                wide_pending <= 1'b1;
            end else begin
                if (check_uncached_order && mem_addr == 32'h000A_0108 && !saw_uncached_write_104) begin
                    $display("L1 ORDER FAIL uncached read bypassed older posted write");
                    $fatal(1);
                end
                rd_addr <= mem_addr;
                rd_line <= mem_burstcount == 8'd4;
                rd_f0 <= mem_addr[2];
                rd_left <= mem_burstcount == 8'd0 ? 8'd1 : mem_burstcount;
            end
        end
    end

    task automatic cache_read(input [31:0] addr, input [3:0] be, input [31:0] expected);
    begin
        do @(negedge clk); while (!cpu_ready);
        cpu_addr = addr;
        cpu_be = be;
        cpu_din = 32'h0;
        cpu_write = 1'b0;
        cpu_valid = 1'b1;
        @(negedge clk);
        cpu_valid = 1'b0;
        if (!cpu_resp_valid)
            do @(negedge clk); while (!cpu_resp_valid);
        if (cpu_dout !== expected) begin
            $display("L1 READ FAIL addr=%08x got=%08x expected=%08x", addr, cpu_dout, expected);
            $fatal(1);
        end
    end
    endtask

    task automatic cache_write(input [31:0] addr, input [3:0] be, input [31:0] data);
    begin
        do @(negedge clk); while (!cpu_ready);
        cpu_addr = addr;
        cpu_be = be;
        cpu_din = data;
        cpu_write = 1'b1;
        cpu_valid = 1'b1;
        @(negedge clk);
        cpu_valid = 1'b0;
        cpu_write = 1'b0;
    end
    endtask

    // P2i Lab (sqram): a store in the next clock in which the cache takes one, behind another store too
    task automatic cache_write_next(input [31:0] addr, input [3:0] be, input [31:0] data);
    begin
        while (!cpu_wr_ready) @(negedge clk);
        cpu_addr = addr;
        cpu_be = be;
        cpu_din = data;
        cpu_write = 1'b1;
        cpu_valid = 1'b1;
        @(negedge clk);
        cpu_valid = 1'b0;
        cpu_write = 1'b0;
    end
    endtask
    always @(posedge clk) begin
        if (dut.drain_issue_now && dut.drain_merge_now) saw_launch_merge <= 1'b1;
        if (mem_valid && mem_ready && mem_write) last_store_addr <= mem_addr;
        if (dut.snoop_valid_r && dut.tag_fill_write) clear_met <= clear_met + 1;
    end

    task automatic demand_over_vipt(input [31:0] addr, input [31:0] expected);
    begin
        do @(negedge clk); while (!cpu_ready || !vipt_probe_ready);
        cpu_addr = addr;
        cpu_be = 4'hF;
        cpu_write = 1'b0;
        cpu_valid = 1'b1;
        vipt_probe_offset = addr[11:0];
        vipt_probe_valid = 1'b1;
        #1;
        if (vipt_probe_accepted) begin
            $display("L1 VIPT ARB FAIL: speculative probe beat demand");
            $fatal(1);
        end
        @(negedge clk);
        cpu_valid = 1'b0;
        vipt_probe_valid = 1'b0;
        if (!cpu_resp_valid)
            do @(negedge clk); while (!cpu_resp_valid);
        if (cpu_dout !== expected) begin
            $display("L1 VIPT ARB DATA FAIL got=%08x expected=%08x",
                     cpu_dout, expected);
            $fatal(1);
        end
        vipt_read(addr, addr, 1'b1, expected);
    end
    endtask

    integer timeout_n = 0;                          // P2i Lab: Verilator 5.020 refuses a repeat's own counter inside a fork
    initial begin
        fork
            begin
                while (timeout_n < 20000) begin @(posedge clk); timeout_n = timeout_n + 1; end
                $display("L1 TIMEOUT state=%0d ready=%0b valid=%0b resp=%0b mem_valid=%0b mem_ready=%0b storeq_count=%0d",
                         dut.state, cpu_ready, cpu_valid, cpu_resp_valid,
                         mem_valid, mem_ready, dut.storeq_count);
                $fatal(1);
            end
        join_none

        for (integer i = 0; i < 4096; i = i + 1)
            mem[i] = 8'h00;

        mem_put32(32'h40, 32'h4433_2211);
        mem_put32(32'h44, 32'h8877_6655);
        mem_put32(32'h48, 32'hCCBB_AA99);
        mem_put32(32'h4C, 32'h00FF_EEDD);
        mem_put32(32'h80, 32'h0102_0304);

        repeat (5) @(posedge clk);
        reset <= 1'b0;
        repeat (20) @(posedge clk);

        cache_read(32'h40, 4'hF, 32'h4433_2211);       // miss + fill
        cache_read(32'h40, 4'hF, 32'h4433_2211);       // hit
        demand_over_vipt(32'h40, 32'h4433_2211);
        vipt_read(32'h0000_0040, 32'h0000_0040, 1'b1, 32'h4433_2211);
        vipt_read(32'h0000_0040, 32'h0100_0040, 1'b0, 32'd0);
        // Complete physical tags distinguish lines separated by 32MB.
        cache_read(32'h0200_0040, 4'hF, 32'h1357_9BDF);
        cache_read(32'h40, 4'hF, 32'h4433_2211);
        mem_stall = 1'b1;
        cache_write(32'h40, 4'hC, 32'hAAAA_5555);      // write-hit patch
        vipt_read(32'h0000_0040, 32'h0000_0040, 1'b1, 32'hAAAA_2211);
        if (dut.storeq_count == 0) begin
            $display("L1 VIPT QUEUE TEST FAIL: posted store drained before probe");
            $fatal(1);
        end
        mem_stall = 1'b0;
        cache_read(32'h40, 4'hF, 32'hAAAA_2211);

        // P2i Lab (sqnofw): a store of the uncacheable class to a line that is there (two pages may map the same memory, one of them so),
        // read back by a cacheable read and by a direct load while it waits for memory: the L1 has the store's bytes.
        mem_stall = 1'b1;
        cpu_unc = 1'b1;
        cache_write(32'h44, 4'h6, 32'h00DD_CC00);
        cpu_unc = 1'b0;
        cache_read(32'h44, 4'hF, 32'h88DD_CC55);
        vipt_read(32'h44, 32'h44, 1'b1, 32'h88DD_CC55);
        if (dut.storeq_count == 0) begin
            $display("L1 UNCACHEABLE STORE TEST FAIL: the store left before the read");
            $fatal(1);
        end
        mem_stall = 1'b0;

        // P2i Lab (sqram, sqone, sqown): a dword that waits in several entries, one of them merged, then its line is read: each byte is the youngest
        // store's, in the missing dword and in the next one, and in memory afterwards. (Nothing merges into the first store: it is at the port.)
        for (integer w = 0; w < 4; w = w + 1) begin : storeq_cases
            reg [31:0] a, b;
            a = 32'h600 + 32'h10 * w + 4 * w;
            b = 32'h600 + 32'h10 * w + 4 * ((w + 1) & 3);
            mem_put32(a, 32'hA0A1_A2A3);
            mem_put32(b, 32'hB0B1_B2B3);
            mem_stall = 1'b1;
            cache_write(a, 4'hF, 32'h1111_1111);
            cache_write(a, 4'h3, 32'h0000_2222);
            cache_write(b, 4'hC, 32'h3333_0000);
            cache_write(a, 4'h6, 32'h0044_4400);
            cache_write(a, 4'h8, 32'h5500_0000);
            if (dut.storeq_count != 4) begin
                $display("L1 STORE QUEUE TEST FAIL: %0d entries, not 4", dut.storeq_count);
                $fatal(1);
            end
            mem_stall = 1'b0;
            cache_read(a, 4'hF, 32'h5544_4422);
            cache_read(b, 4'hF, 32'h3333_B2B3);
            do @(negedge clk); while (!stores_drained);
            repeat (2) @(negedge clk);
            if (mem_get32(a) !== 32'h5544_4422 || mem_get32(b) !== 32'h3333_B2B3) begin
                $display("L1 STORE QUEUE TEST FAIL: memory %08x %08x", mem_get32(a), mem_get32(b));
                $fatal(1);
            end
        end
        // Stores without a pause into an empty queue: the first leaves in the clock in which the second merges into its entry.
        for (integer w = 0; w < 4; w = w + 1) begin
            repeat (4) @(negedge clk);
            mem_put32(32'h640 + 8 * w, 32'hA0A1_A2A3);
            mem_put32(32'h644 + 8 * w, 32'hB0B1_B2B3);
            cache_write_next(32'h640 + 8 * w, 4'h1 << w, 32'hC3C2_C1C0);
            cache_write_next(32'h640 + 8 * w, 4'h2 << w, 32'hD3D2_D1D0);
            cache_write_next(32'h644 + 8 * w, 4'hF, 32'hE3E2_E1E0);
            do @(negedge clk); while (!stores_drained);
            repeat (2) @(negedge clk);
            if (mem_get32(32'h640 + 8 * w) !== ((w == 0) ? 32'hA0A1_D1C0 : (w == 1) ? 32'hA0D2_C1A3 : (w == 2) ? 32'hD3C2_A2A3 : 32'hC3A1_A2A3) ||
                mem_get32(32'h644 + 8 * w) !== 32'hE3E2_E1E0) begin
                $display("L1 STORE QUEUE TEST FAIL: without a pause, memory %08x %08x", mem_get32(32'h640 + 8 * w), mem_get32(32'h644 + 8 * w));
                $fatal(1);
            end
        end
        if (!saw_launch_merge) begin
            $display("L1 STORE QUEUE TEST FAIL: no merge in the clock of a launch");
            $fatal(1);
        end
        // P2i Lab (sqnofw, lwsel, sqfcmp): stores to lines that are there, read back while they wait for memory: a second store while the first one waits; two
        // stores without a pause to the same dword; to the same place in another line of the set; to addresses that differ in bits 7:5 alone.
        mem_put32(32'h700, 32'h0102_0304);
        mem_put32(32'h704, 32'h0506_0708);
        mem_put32(32'h780, 32'h3132_3334);
        cache_read(32'h700, 4'hF, 32'h0102_0304);
        cache_read(32'h780, 4'hF, 32'h3132_3334);
        mem_stall = 1'b1;
        cache_write(32'h700, 4'hF, 32'h1112_1314);
        cache_write(32'h704, 4'h5, 32'h0016_0018);
        cache_read(32'h704, 4'hF, 32'h0516_0718);
        cache_write_next(32'h700, 4'h3, 32'h0000_2122);
        cache_write_next(32'h700, 4'hC, 32'h2324_0000);
        cache_read(32'h700, 4'hF, 32'h2324_2122);
        cache_write_next(32'h700, 4'hF, 32'h2526_2728);
        cache_write_next(32'h780, 4'h1, 32'h0000_0041);
        cache_read(32'h780, 4'hF, 32'h3132_3341);
        cache_read(32'h700, 4'hF, 32'h2526_2728);
        mem_stall = 1'b0;
        do @(negedge clk); while (!stores_drained);
        mem_stall = 1'b1;
        cache_write(32'h700, 4'hF, 32'h5152_5354);
        cache_write(32'h720, 4'hF, 32'h6162_6364);
        cache_write(32'h740, 4'hF, 32'h7172_7374);
        cache_write(32'h7C0, 4'hF, 32'h8182_8384);
        mem_stall = 1'b0;
        do @(negedge clk); while (!stores_drained);
        repeat (2) @(negedge clk);
        if (mem_get32(32'h700) !== 32'h5152_5354 || mem_get32(32'h704) !== 32'h0516_0718 || mem_get32(32'h780) !== 32'h3132_3341 ||
            mem_get32(32'h720) !== 32'h6162_6364 || mem_get32(32'h740) !== 32'h7172_7374 || mem_get32(32'h7C0) !== 32'h8182_8384) begin
            $display("L1 STORE QUEUE TEST FAIL: memory %08x %08x %08x %08x %08x %08x", mem_get32(32'h700), mem_get32(32'h704), mem_get32(32'h780), mem_get32(32'h720),
                     mem_get32(32'h740), mem_get32(32'h7C0));
            $fatal(1);
        end
        $display("L1 store queue PASS");

        cache_write(32'h80, 4'hF, 32'hDEAD_BEEF);      // write miss, no allocate
        cache_read(32'h80, 4'hF, 32'hDEAD_BEEF);       // fill patched from store queue

        // Uncacheable reads must wait for every older posted store.  VGA uses
        // this ordering when it restores a software cursor before saving the
        // background at the cursor's next position.
        mem_stall = 1'b1;
        check_uncached_order = 1'b1;
        saw_uncached_write_104 = 1'b0;
        mem_put32(32'h108, 32'hA55A_C33C);
        fork
            begin
                cache_write(32'h000A_0100, 4'hF, 32'h1122_3344);
                cache_write(32'h000A_0104, 4'hF, 32'h5566_7788);
                // A different-address read still observes the preceding writes:
                // planar VGA read latches make ordering global to the aperture.
                cache_read(32'h000A_0108, 4'hF, 32'hA55A_C33C);
            end
            begin
                repeat (5) @(posedge clk);
                mem_stall = 1'b0;
            end
        join
        check_uncached_order = 1'b0;

        repeat (20) @(posedge clk);
        mem_put32(32'h40, 32'hCAFE_BABE);
        @(posedge clk);
        snoop_addr <= 32'h40;
        snoop_valid <= 1'b1;
        @(posedge clk);
        snoop_valid <= 1'b0;
        cache_read(32'h40, 4'hF, 32'hCAFE_BABE);       // snoop invalidated line

        // P2i Lab (dmafill): a DMA write that memory takes after a fill read its dword, at each
        // dword of the fill: the load gets the old dword, the next one the new one.
        for (integer w = 0; w < 4; w = w + 1) begin
            repeat (4) @(negedge clk);
            mem_put32(32'h1C0 + 32'h40 * w, 32'h1C00_0000 + w);
            mem_put32(32'h1C4 + 32'h40 * w, 32'h1C00_1000 + w);
            mem_put32(32'h1C8 + 32'h40 * w, 32'h1C00_2000 + w);
            mem_put32(32'h1CC + 32'h40 * w, 32'h1C00_3000 + w);
            do @(negedge clk); while (!cpu_ready);
            cpu_addr = 32'h1C0 + 32'h40 * w;
            cpu_be = 4'hF;
            cpu_write = 1'b0;
            cpu_valid = 1'b1;
            @(negedge clk);
            cpu_valid = 1'b0;
            do @(negedge clk); while (!((dut.state == 3'd3) && (dut.fill_count == w[1:0]) &&
                                        mem_resp_valid));
            mem_put32(32'h1C0 + 32'h40 * w, 32'hD1AD_1AD0 + w);
            snoop_addr = 32'h1C0 + 32'h40 * w;
            snoop_valid = 1'b1;
            @(negedge clk);
            snoop_valid = 1'b0;
            repeat (10) @(negedge clk);
            cache_read(32'h1C0 + 32'h40 * w, 4'hF, 32'hD1AD_1AD0 + w);
            cache_read(32'h1C4 + 32'h40 * w, 4'hF, 32'h1C00_1000 + w);
        end

`ifdef P2I_CORE_FAST
        // P2i Lab (fillhit): the dwords of a line being filled hit as soon as they have come, beside their
        // own write too; the others do not, nor does the line that left; the set's other lines do.
        // Then a DMA write after the missing dword, or before the line's first one: nothing of the set may
        // hit, during the fill and after.
        for (integer w = 0; w < 4; w = w + 1) begin : fillhit_cases
            reg        h;
            reg [31:0] d, a;
            reg [3:0]  in;
            integer    j;
            for (integer dma = 0; dma < 3; dma = dma + 1) begin
                a = 32'h550 + 32'h80 * w + 32'h200 * dma;
                for (integer k = 0; k < 4; k = k + 1) begin
                    mem_put32(a + 4 * k, 32'hF111_0000 + a + 4 * k);
                    for (integer m = 0; m < 4; m = m + 1)
                        mem_put32(32'h350 + 32'h80 * m + 4 * k, 32'hF000_0000 + 32'h100 * m + 4 * k);
                end
                repeat (4) @(negedge clk);
                snoop_addr = 32'h350;                              // an empty set, then its four lines
                snoop_valid = 1'b1;
                repeat (2) @(negedge clk);
                snoop_valid = 1'b0;
                for (integer m = 0; m < 4; m = m + 1)
                    cache_read(32'h350 + 32'h80 * m, 4'hF, 32'hF000_0000 + 32'h100 * m);
                repeat (8) @(negedge clk);
                resp_hold = 1'b1;
                vipt_resolve_fill = 1'b1;
                vipt_read(a + 4 * w, a + 4 * w, 1'b0, 32'd0);      // a miss: the fill starts
                vipt_resolve_fill = 1'b0;
                in = 4'h0;
                if (dma == 2) begin
                    repeat (2) @(negedge clk);
                    mem_put32(a + 4 * w, 32'hD1AD_0000 + w);
                    snoop_addr = a;
                    snoop_valid = 1'b1;
                    repeat (2) @(negedge clk);
                    snoop_valid = 1'b0;
                end
                for (integer k = 0; k < 4; k = k + 1) begin
                    j = LINE_WRAP ? (xord ? (w ^ k) : ((w + k) & 3)) : k;
                    fill_step();
                    if (in[w]) begin                               // a probe beside the dword's write
                        vipt_peek(a + 4 * j, 1'b1, h, d);
                        if (h !== (dma == 0) || (h && d !== 32'hF111_0000 + a + 4 * j)) begin
                            $display("L1 FILLHIT FAIL missing %0d: dword %0d in its write cycle: hit %0b data %08x", w, j, h, d);
                            $fatal(1);
                        end
                    end
                    in[j] = 1'b1;
                    if (in[w] && dma == 0)
                        fill_look(w, k + 1, a, in, 3);
                    if (in[w] && dma != 0) begin
                        if (j == w && dma == 1) begin
                            mem_put32(a + 4 * w, 32'hD1AD_0000 + w);
                            snoop_addr = a;
                            snoop_valid = 1'b1;
                            repeat (2) @(negedge clk);
                            snoop_valid = 1'b0;
                        end
                        fill_look(w, k + 1, a, 4'h0, 0);
                    end
                end
                resp_hold = 1'b0;
                repeat (4) @(negedge clk);
                fill_look(w, 4, a, (dma != 0) ? 4'h0 : 4'hF, (dma != 0) ? 0 : 3);
                cache_read(a + 4 * w, 4'hF, (dma != 0) ? 32'hD1AD_0000 + w : 32'hF111_0000 + a + 4 * w);
                cache_read(a + 4 * ((w + 1) & 3), 4'hF, 32'hF111_0000 + a + 4 * ((w + 1) & 3));
            end
        end
        $display("L1 hits under a fill PASS (first dword: %s)", LINE_WRAP ? "the missing one" : "0");

        // P2i Lab (fillnext): a probe of another set that misses in the clock a line's last dword comes
        // starts its own fill there, and its request is out in the next clock (kind 0; kind 3: beside a
        // DMA write to its line). A probe of the set being filled (kind 1) or beside a CPU request
        // (kind 2) does not. Both lines are right afterwards.
        // (With the line's dword 0 first, the last one is not the missing one: until that one has come
        // the cache takes no probe.)
        for (integer w = 0; w < (LINE_WRAP ? 4 : 3); w = w + 1)
            for (integer v = 0; v < 4; v = v + 1)
                for (integer kind = 0; kind < 4; kind = kind + 1) begin : fillnext_cases
                    reg        h;
                    reg [31:0] d, a, b;
                    a = 32'hC00;
                    b = (kind == 1) ? 32'hC80 : 32'hC90;
                    for (integer k = 0; k < 4; k = k + 1) begin
                        mem_put32(a + 4 * k, 32'hA000_0000 + 32'h1_0000 * w + 32'h1000 * v + 32'h100 * kind + k);
                        mem_put32(b + 4 * k, 32'hB000_0000 + 32'h1_0000 * w + 32'h1000 * v + 32'h100 * kind + k);
                    end
                    repeat (6) @(negedge clk);
                    snoop_addr = a;                                    // both sets empty
                    snoop_valid = 1'b1;
                    repeat (2) @(negedge clk);
                    snoop_addr = b;
                    repeat (2) @(negedge clk);
                    snoop_valid = 1'b0;
                    repeat (4) @(negedge clk);
                    resp_hold = 1'b1;
                    vipt_resolve_fill = 1'b1;
                    vipt_read(a + 4 * w, a + 4 * w, 1'b0, 32'd0);      // a miss: the first fill
                    vipt_resolve_fill = 1'b0;
                    repeat (3) fill_step();
                    @(negedge clk);
                    vipt_probe_offset = b[11:0] + 4 * v;
                    vipt_probe_valid = 1'b1;
                    resp_hold = 1'b0;                                  // the last dword comes beside the resolve
                    @(negedge clk);
                    vipt_probe_valid = 1'b0;
                    resp_hold = 1'b1;
                    vipt_resolve_phys_addr = b + 4 * v;
                    vipt_resolve_valid = 1'b1;
                    vipt_resolve_fill = 1'b1;
                    if (kind == 2) begin
                        cpu_addr = 32'hD20;
                        cpu_be = 4'hF;
                        cpu_din = 32'h5707_0000 + 4 * w + v;
                        cpu_write = 1'b1;
                        cpu_valid = 1'b1;
                    end
                    if (kind == 3) begin
                        mem_put32(b + 4 * v, 32'hD1AD_0000 + 4 * w + v);
                        snoop_addr = b;
                        snoop_valid = 1'b1;
                    end
                    #1;
                    if (!mem_resp_valid || vipt_resolve_hit ||
                        vipt_fill_start !== (kind == 0 || kind == 3)) begin
                        $display("L1 FILLNEXT FAIL missing %0d then %0d, kind %0d: last dword %0b hit %0b start %0b",
                                 w, v, kind, mem_resp_valid, vipt_resolve_hit, vipt_fill_start);
                        $fatal(1);
                    end
                    @(negedge clk);
                    vipt_resolve_valid = 1'b0;
                    vipt_resolve_fill = 1'b0;
                    if (kind == 0 || kind == 3) begin
                        if (!mem_valid || mem_write || mem_addr !== (LINE_WRAP ? b + 4 * v : b)) begin
                            $display("L1 FILLNEXT FAIL missing %0d then %0d, kind %0d: request %0b write %0b at %08x",
                                     w, v, kind, mem_valid, mem_write, mem_addr);
                            $fatal(1);
                        end
                        @(negedge clk);
                        snoop_valid = 1'b0;
                        resp_hold = 1'b0;
                        while (!dut.vipt_fill_resp_valid) @(negedge clk);
                        if (dut.vipt_fill_resp_data !== mem_get32(b + 4 * v)) begin
                            $display("L1 FILLNEXT FAIL missing %0d then %0d, kind %0d: data %08x", w, v, kind,
                                     dut.vipt_fill_resp_data);
                            $fatal(1);
                        end
                    end else begin
                        resp_hold = 1'b0;
                        if (kind == 2) begin
                            while (!cpu_ready) @(negedge clk);
                            @(negedge clk);
                            cpu_valid = 1'b0;
                            cpu_write = 1'b0;
                        end
                        vipt_resolve_fill = 1'b1;
                        vipt_read(b + 4 * v, b + 4 * v, 1'b0, 32'd0);  // its fill, from S_IDLE
                        vipt_resolve_fill = 1'b0;
                    end
                    repeat (14) @(negedge clk);
                    for (integer m = 0; m < 4; m = m + 1) begin
                        vipt_peek(a + 4 * m, 1'b0, h, d);
                        if (!h || d !== mem_get32(a + 4 * m)) begin
                            $display("L1 FILLNEXT FAIL missing %0d then %0d, kind %0d: first line's dword %0d hit %0b data %08x",
                                     w, v, kind, m, h, d);
                            $fatal(1);
                        end
                        vipt_peek(b + 4 * m, 1'b0, h, d);
                        if ((!h && kind != 3) || (h && d !== mem_get32(b + 4 * m))) begin
                            $display("L1 FILLNEXT FAIL missing %0d then %0d, kind %0d: second line's dword %0d hit %0b data %08x",
                                     w, v, kind, m, h, d);
                            $fatal(1);
                        end
                    end
                    if (kind == 2 && mem_get32(32'hD20) !== 32'h5707_0000 + 4 * w + v) begin
                        $display("L1 FILLNEXT FAIL the store beside the probe: %08x", mem_get32(32'hD20));
                        $fatal(1);
                    end
                end
        $display("L1 fills back to back PASS (first dword: %s)", LINE_WRAP ? "the missing one" : "0");
`endif

        // The KV260 DDR backend returns a complete 16-byte cache line in one
        // response. No four-DWORD response sequence is required at this port.
        mem_put32(32'h180, 32'h1800_0000);
        mem_put32(32'h184, 32'h1800_0001);
        mem_put32(32'h188, 32'h1800_0002);
        mem_put32(32'h18C, 32'h1800_0003);
        wide_mode = 1'b1;
        do @(negedge clk); while (!cpu_ready);
        mem_request_before = mem_request_count;
        narrow_response_before = narrow_response_count;
        line_response_before = line_response_count;
        cache_read(32'h188, 4'hF, 32'h1800_0002);
        if (line_response_count != line_response_before + 1 ||
            narrow_response_count != narrow_response_before) begin
            $display("L1 WIDE FILL response counts line=%0d narrow=%0d",
                     line_response_count, narrow_response_count);
            $fatal(1);
        end
        cache_read(32'h180, 4'hF, 32'h1800_0000);
        if (mem_request_count != mem_request_before + 1) begin
            $display("L1 WIDE FILL was not installed after one line response");
            $fatal(1);
        end

        if (ENABLE_SHARED_MAILBOX) begin
            mem_put32(32'h100, 32'h11223344);
            mem_request_before = mem_request_count;
            cache_read(32'h000ce100, 4'hf, 32'h11223344);
            mem_put32(32'h100, 32'h55667788); // asynchronous host update
            cache_read(32'h000ce100, 4'hf, 32'h55667788);
            if (mem_request_count != mem_request_before + 2)
                $fatal(1, "mailbox reads were cached");
            vipt_resolve_fill = 1;
            vipt_read(32'h00400100, 32'h000ce100, 0, 0);
            vipt_resolve_fill = 0;
            if (vipt_fill_start) $fatal(1, "mailbox VIPT fill started");
            mem_stall = 1;
            cache_write(32'h000ce000, 4'h3, 32'ha345);
            cache_write(32'h000ce000, 4'h3, 32'h9346);
            repeat (4) @(negedge clk);
            if (dut.storeq_count != 2) $fatal(1, "mailbox activation store merged away");
            mem_stall = 0;
            cache_read(32'h000ce000, 4'hf, 32'h00009346);
            cache_write(32'h000cfffc, 4'hf, 32'hcafef00d);
            cache_read(32'h000cfffc, 4'hf, 32'hcafef00d);
            mem_put32(32'h200, 32'h12345678);
            cache_write(32'h000cd200, 4'hf, 32'hdeadbeef);
            cache_read(32'h000cd200, 4'hf, 32'h12345678);
            cache_write(32'h000d0200, 4'hf, 32'hdeadbeef);
            cache_read(32'h000d0200, 4'hf, 32'h12345678);
            cache_write(32'h040ce200, 4'hf, 32'h87654321);
            cache_read(32'h040ce200, 4'hf, 32'h87654321);
            // A critical-word response precedes completion of the wide fill;
            // a probe during installation deliberately masks the filling way.
            do @(negedge clk); while (!cpu_ready);
            vipt_read(32'h00400200, 32'h040ce200, 1, 32'h87654321);
            cache_enable = 0;
            mem_put32(32'h100, 32'hc001d00d);
            cache_read(32'h000ce100, 4'hf, 32'hc001d00d);
            cache_write(32'h000ce100, 4'hf, 32'hfedcba98);
            cache_read(32'h000ce100, 4'hf, 32'hfedcba98);
            cache_enable = 1;
            mem_put32(32'h100, 32'h1234abcd);
            cache_read(32'h000ce100, 4'hf, 32'h1234abcd);
            $display("Shared mailbox D-cache PASS: host updates, ordered stores, aliases, ROM boundaries");
        end
        // P2i Lab (adr27): a line and a store near the end of a RAM of 128 MB: every address bit that is left is used.
        wide_mode = 1'b0;
        mem_put32(32'h850, 32'h4142_4344);
        cache_read(32'h0755_5850, 4'hF, 32'h4142_4344);
        cache_read(32'h07AA_A850, 4'hF, 32'h4142_4344);
        cache_write(32'h07FF_F854, 4'hF, 32'h4546_4748);
        cache_read(32'h07FF_F854, 4'hF, 32'h4546_4748);
        do @(negedge clk); while (!stores_drained);
        if (last_store_addr !== 32'h07FF_F854) $fatal(1, "L1 ADDRESS TEST FAIL: the store went to %08x", last_store_addr);

        // P2i Lab (tagclr): a DMA write to a set with four lines, in each clock of a fill of another set: they are gone afterwards. (Announced for one clock alone, in
        // the clock of the fill's own tag write, it leaves the line in the fill's way, in the base too: on the board it lasts two clocks at least.)
        for (integer len = 1; len < 3; len = len + 1)
            for (integer k = 0; k < 14; k = k + 1) begin : tagclr_cases
                reg        h;
                reg [31:0] d;
                integer    stale;
                repeat (4) @(negedge clk);
                snoop_addr = 32'hE20;                              // both sets empty, then the one's four lines
                snoop_valid = 1'b1;
                repeat (2) @(negedge clk);
                snoop_addr = 32'hE30;
                repeat (2) @(negedge clk);
                snoop_valid = 1'b0;
                for (integer m = 0; m < 4; m = m + 1) begin
                    mem_put32(32'hE20 + 32'h80 * m, 32'hC1EA_0000 + 256 * k + m);
                    cache_read(32'hE20 + 32'h80 * m, 4'hF, 32'hC1EA_0000 + 256 * k + m);
                end
                mem_put32(32'hE30, 32'hF111_0000 + k);
                clear_met_before = clear_met;
                do @(negedge clk); while (!cpu_ready);
                cpu_addr = 32'hE30;                                // a miss in the other set
                cpu_be = 4'hF;
                cpu_write = 1'b0;
                cpu_valid = 1'b1;
                @(negedge clk);
                cpu_valid = 1'b0;
                repeat (k) @(negedge clk);
                for (integer m = 0; m < 4; m = m + 1) mem_put32(32'hE20 + 32'h80 * m, 32'hD1AD_0000 + 256 * k + m);
                snoop_addr = 32'hE20;
                snoop_valid = 1'b1;
                repeat (len) @(negedge clk);
                snoop_valid = 1'b0;
                repeat (20) @(negedge clk);
                stale = 0;
                for (integer m = 0; m < 4; m = m + 1) begin
                    vipt_peek(32'hE20 + 32'h80 * m, 1'b0, h, d);
                    if (h) stale = stale + 1;
                end
                if (stale != ((clear_met != clear_met_before && len == 1) ? 1 : 0)) begin
                    $display("L1 DMA CLEAR TEST FAIL: %0d old lines hit, %0d clocks after the miss, announced for %0d", stale, k, len);
                    $fatal(1);
                end
                if (clear_met != clear_met_before) clear_seen = clear_seen + 1;
                vipt_peek(32'hE30, 1'b0, h, d);
                if (!h || d !== 32'hF111_0000 + k) $fatal(1, "L1 DMA CLEAR TEST FAIL: the line that was filled: hit %b data %08x", h, d);
            end
        if (clear_seen < 3) $fatal(1, "L1 DMA CLEAR TEST FAIL: %0d clears met a fill's tag write, not 3", clear_seen);
        $display("L1 DMA clears beside a fill PASS");

        // P2i Lab (sqram): a store to the ROM area, which is refused, around the end of a drain: the store that waits goes out with its own bytes to its own
        // place. (This bench has the ROM protection with the mailbox.)
        if (ENABLE_SHARED_MAILBOX)
            for (integer k = 0; k < 8; k = k + 1) begin
                repeat (6) @(negedge clk);
                mem_put32(32'hD40, 32'hA0A1_A2A3);
                mem_put32(32'hD44, 32'hB0B1_B2B3);
                mem_stall = 1'b1;
                cache_write(32'hD40, 4'hF, 32'h0D40_0000 + k);     // it waits at the port
                cache_write(32'hD44, 4'h3, 32'h0000_4400 + k);     // it waits behind that one
                mem_stall = 1'b0;
                repeat (k) @(negedge clk);
                cache_write_next(32'h000D_0D44, 4'hF, 32'hBAD0_0000 + k);
                do @(negedge clk); while (!stores_drained);
                repeat (2) @(negedge clk);
                if (mem_get32(32'hD40) !== 32'h0D40_0000 + k || mem_get32(32'hD44) !== 32'hB0B1_4400 + k || last_store_addr !== 32'hD44) begin
                    $display("L1 REFUSED STORE TEST FAIL: memory %08x %08x, the last store went to %08x", mem_get32(32'hD40), mem_get32(32'hD44), last_store_addr);
                    $fatal(1);
                end
            end

        // P2i Lab (plru): four lines of a set by requests, a direct load of the oldest one, a fifth line: the oldest one stays (the Fast core); before, and
        // with +p2i_plru_off, it went. The next set: the same with the load one clock in front of a request's lookup, whose write goes first.
        begin
            automatic bit plq = 1'b0;
`ifdef P2I_CORE_FAST
            plq = !$test$plusargs("p2i_plru_off");
`endif
            for (int s = 0; s < 2; s++) begin
                automatic logic [31:0] la = 32'h800 + 32'h10 * s;
                for (int k = 0; k < 5; k++) mem_put32(la + 32'h80 * k, 32'hD1500000 + 32'h100 * s + k);
                do @(negedge clk); while (!cpu_ready);
                for (int k = 0; k < 4; k++) begin snoop_addr = la + 32'h80 * k; snoop_valid = 1'b1; @(negedge clk); snoop_valid = 1'b0; @(negedge clk); end
                repeat (4) @(negedge clk);
                for (int k = 0; k < 4; k++) cache_read(la + 32'h80 * k, 4'hF, 32'hD1500000 + 32'h100 * s + k);
                vipt_read(la, la, 1'b1, 32'hD1500000 + 32'h100 * s);
                if (s == 1) cache_read(la + 32'h80 * 3, 4'hF, 32'hD1500000 + 32'h100 * s + 3);
                repeat (2) @(negedge clk);
                cache_read(la + 32'h80 * 4, 4'hF, 32'hD1500000 + 32'h100 * s + 4);
                vipt_read(la, la, plq, 32'hD1500000 + 32'h100 * s);
                for (int k = 0; k < 5; k++) begin snoop_addr = la + 32'h80 * k; snoop_valid = 1'b1; @(negedge clk); snoop_valid = 1'b0; @(negedge clk); end
                repeat (4) @(negedge clk);
            end
            $display("L1 replacement and direct loads PASS (%s)", plq ? "their hits count" : "their hits do not count");
        end
        // P2i Lab (initset): a reset with a line in every set, and DMA writes while it walks through the sets and behind the walk: every set is empty then.
        for (integer s = 0; s < 8; s = s + 1) begin
            mem_put32(32'h900 + 16 * s, 32'h9000_0000 + s);
            cache_read(32'h900 + 16 * s, 4'hF, 32'h9000_0000 + s);
            mem_put32(32'h900 + 16 * s, 32'hA000_0000 + s);        // (behind the cache's back)
            cache_read(32'h900 + 16 * s, 4'hF, 32'h9000_0000 + s);
        end
        for (integer p = 0; p < 2; p = p + 1) begin                // the DMA writes: to the last set in every clock; to set 3 in every other one
            reset = 1'b1;
            repeat (2) @(negedge clk);
            reset = 1'b0;
            for (integer s = 0; s < 12; s = s + 1) begin
                snoop_addr = p ? 32'h930 : 32'h970;
                snoop_valid = p ? s[0] : 1'b1;
                @(negedge clk);
            end
            snoop_valid = 1'b0;
            for (integer s = 0; s < 8; s = s + 1) begin
                cache_read(32'h900 + 16 * s, 4'hF, 32'hA000_0000 + s + 256 * p);
                mem_put32(32'h900 + 16 * s, 32'hA000_0100 + s);        // (behind the cache's back again, for the second reset)
            end
        end
        $display("L1 PIPT cache unit test PASS");
        $finish;
    end
endmodule
