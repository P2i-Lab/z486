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
        .cpu_din_off(2'd0),
        .cpu_dout(cpu_dout),
        .cpu_be(cpu_be),
        .cpu_valid(cpu_valid),
        .cpu_valid_nf(cpu_valid),                   // P2i Lab (fsnf)
        .cpu_write(cpu_write),
        .cpu_uncacheable(cpu_addr[31:17] == 15'h5),
        .cpu_ready(cpu_ready),
        .cpu_wr_ready(),
        .cpu_resp_valid(cpu_resp_valid),
        .stores_drained(stores_drained),
        .vipt_probe_offset(vipt_probe_offset),
        .vipt_probe_valid(vipt_probe_valid),
        .vipt_probe_d2(1'b0),                       // P2i Lab (probesel)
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
        .store_patch_busy(1'b0),
        .cache_enable(cache_enable)
    );

    reg [7:0] mem [0:4095];
    reg [31:0] rd_addr = 32'h0;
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
            rd_addr <= rd_line ? {rd_addr[31:4], rd_addr[3:2] + 2'd1, 2'b00} : rd_addr + 32'd4;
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
                    j = LINE_WRAP ? ((w + k) & 3) : k;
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
        $display("L1 PIPT cache unit test PASS");
        $finish;
    end
endmodule
