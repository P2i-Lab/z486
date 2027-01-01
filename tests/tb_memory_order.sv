`timescale 1ns/1ns

module tb_memory_order;
    reg clk = 1'b0;
    always #5 clk = ~clk;

    reg reset_n = 1'b0;

    reg         dcache_req_valid = 1'b0;
    reg  [31:0] dcache_req_phys_addr_raw = 32'h0;
    reg         dcache_req_write = 1'b0;
    reg   [3:0] dcache_req_be = 4'hF;
    reg  [31:0] dcache_req_wdata = 32'h0;
    reg         dcache_req_is_io = 1'b0;
    reg         dcache_req_is_vga_mem = 1'b0;
    wire        dcache_req_accepted;
    wire        dcache_req_complete;
    wire        dcache_read_complete;
    wire [31:0] dcache_rdata;

    wire [31:2] addr;
    wire  [3:0] be;
    wire  [7:0] burstcount;
    reg  [31:0] din = 32'h0;
    wire [31:0] dout;
    wire        valid;
    reg         ready = 1'b0;
    wire        write;
    wire        io;
    reg         resp_valid = 1'b0;
    wire        inta;
    reg         cache_on = 1'b0;                // P2i Lab (snoopq): these, for the last case
    reg         icache_req_valid = 1'b0;
    reg  [31:0] icache_req_phys_addr_raw = 32'h0;
    wire        icache_req_accepted;
    wire        icache_req_complete;
    wire [127:0] icache_rdata;
    reg  [31:0] snoop_addr = 32'h0;
    reg         snoop_valid = 1'b0;
    reg         serve = 1'b0;                   // the bench answers the bus by itself
    reg  [31:0] line_mem [0:3];                 // the line at 300h
    integer     beats = 0;
    integer     code_reads = 0;
    reg         acc = 1'b0, acc_write = 1'b0;   // taken by memory at the last rising edge
    reg  [31:2] acc_addr = 30'h0;
    reg  [31:0] acc_data = 32'h0;
    always @(posedge clk) begin
        acc = serve && valid && ready;
        acc_write = write;
        acc_addr = addr;
        acc_data = dout;
    end
    always @(negedge clk) if (serve) begin
        resp_valid = 1'b0;
        if (beats != 0) begin
            resp_valid = 1'b1;
            din = line_mem[4 - beats];
            beats = beats - 1;
        end
        if (acc && acc_write && (acc_addr[31:4] == 28'h30)) line_mem[acc_addr[3:2]] = acc_data;
        if (acc && !acc_write) begin
            beats = 4;
            code_reads = code_reads + 1;
        end
        ready = (beats == 0);
    end
    // P2i Lab (icst): in the z586 (P2I_CORE_FAST), a store to a line that the instruction cache holds writes its
    // bytes into that line; in the 486 core, the line is dropped and read from memory again.
`ifdef P2I_CORE_FAST
    localparam integer STORE_KEEPS = 1;
`else
    localparam integer STORE_KEEPS = 0;
`endif
    task fetch_300(input [127:0] expected, input integer reads);
        @(negedge clk);
        icache_req_phys_addr_raw = 32'h300;
        icache_req_valid = 1'b1;
        do @(posedge clk); while (!icache_req_accepted);
        @(negedge clk);
        icache_req_valid = 1'b0;
        while (!icache_req_complete) @(negedge clk);
        if ((icache_rdata !== expected) || (code_reads != reads)) begin
            $display("MEMORY ORDER FAIL instruction line: %032x expected %032x, %0d lines read from memory, expected %0d",
                     icache_rdata, expected, code_reads, reads);
            $fatal(1);
        end
    endtask

    memory #(
        .DCACHE_SET_BITS(3),
        .ICACHE_SET_BITS(3),
        .ENABLE_DEVICE_MMIO(1'b1),
        .DEVICE_MMIO_MASK(32'hff00_0000)
    ) dut (
        .clk(clk),
        .reset_n(reset_n),
        .a20_enable(1'b1),
        .cache_enable(cache_on),
        .ramin(3'b111),                            // P2i Lab (ramin): 128 MB
        .device_mmio_enable(1'b1),
        .device_mmio_base(32'hd000_0000),

        .dcache_req_valid(dcache_req_valid),
        .dcache_req_phys_addr_raw(dcache_req_phys_addr_raw),
        .dcache_req_preread_offset(12'h000),
        .dcache_req_preread_priority(1'b0),
        .dcache_req_write(dcache_req_write),
        .dcache_req_be(dcache_req_be),
        .dcache_req_wdata(dcache_req_wdata),
        .dcache_direct_wdata(dcache_req_wdata),
        .store_wdata_live(32'd0),                   // P2i Lab (stdat): no late data in this bench
        .store_wd_own(1'b0), .store_wd_dest(32'd0), .store_wd_rest(32'd0),   // P2i Lab (stnear)
        .dcache_wd_live(1'b0),
        .dcache_wd_off(2'd0),
        .dcache_wd_size(2'd0),
        .dcache_req_is_io(dcache_req_is_io),
        .dcache_req_is_inta(1'b0),
        .dcache_req_is_x87(1'b0),
        .dcache_req_is_vga_mem(dcache_req_is_vga_mem),
        // P2i Lab (tlbway, acklast): the request by its class, as the paging unit gives it; every request of this bench comes from
        // registers, with its frame known (no TLB)
        .dcache_req_c(dcache_req_valid && !dcache_req_is_io && !dcache_req_is_vga_mem),
        .dcache_req_v(dcache_req_valid && !dcache_req_is_io && dcache_req_is_vga_mem),
        .dcache_rq_reg_c(dcache_req_valid && !dcache_req_is_io && !dcache_req_is_vga_mem),
        .dcache_rq_reg_v(dcache_req_valid && !dcache_req_is_io && dcache_req_is_vga_mem),
        .dcache_rq_reg_wr(dcache_req_write),
        .dcache_rq_io(dcache_req_valid && dcache_req_is_io),
        .dcache_rq_x87(1'b0),
        .dcache_rq_tlb(1'b0),
        .dcache_rq_tlb_frame(20'd0),
        .dcache_rq_oth_frame(dcache_req_phys_addr_raw[31:12]),
        .dcache_rdy_rd(), .dcache_rdy_wr(), .dcache_rdy_x(), .dcache_rdy_xwr(), .dcache_req_mmio(), .dcache_rq_reg_acc(), .dcache_rq_done(),
        .dcache_fill_now(), .dcache_fill_sq_be(), .dcache_fill_sq_data(), .dcache_fill_dout_r(),    // P2i Lab (dinmem)
        .dcache_req_accepted(dcache_req_accepted),
        .dcache_req_complete(dcache_req_complete),
        .dcache_read_complete(dcache_read_complete),
        .dcache_rd_normal_done(),                   // P2i Lab (walkrd)
        .dcache_rd_bus(),                           // P2i Lab (oprlate)
        .dcache_rd_din(),
        .dcache_rd_cache(),
        .dcache_rdata(dcache_rdata),

        .fast_store_valid(1'b0),
        .fast_store_vnf(1'b0),                      // P2i Lab (fsnf)
        .fast_store_yield(1'b0),
        .fast_store_phys_addr_raw(32'd0),
        .fast_store_be(4'd0),
        .fast_store_wdata(32'd0),
        .fast_store_other(1'b0),                    // P2i Lab (stdat): no direct store in this bench
        .fast_store_off(2'd0),
        .fast_store_own(1'b0),                      // P2i Lab (stown): no direct store in this bench
        .fmv_vid_wr(1'b0), .fmv_vid_push(1'b0), .fmv_vid_addr(30'd0), .vwq_full(),       // P2i Lab (fmvid)
        .fast_store_accepted(),

        .dcache_vipt_probe_valid(1'b0),
        .dcache_vipt_probe_d2(1'b0),                // P2i Lab (probesel)
        .dcache_vipt_pra_sum(12'd0), .dcache_vipt_pra_oth(12'd0), .dcache_vipt_pra_ea(1'b0), .dcache_vipt_pra_iss(1'b0), .dcache_vipt_pra_ld(2'b00),   // P2i Lab (prad)
        .dcache_vipt_probe_offset(12'h000),
        .dcache_vipt_probe_ready(),
        .dcache_vipt_probe_accepted(),
        .dcache_vipt_probe_direct_accepted(),
        .dcache_vipt_probe_share_cand(),            // P2i Lab (pshare)
        .dcache_vipt_share_eq_q(),
        .dcache_vipt_resolve_valid(1'b0),
        .dcache_vipt_resolve_phys_addr_raw(32'h0),
        .dcache_vipt_resolve_hit(),
        .dcache_vipt_resolve_data(),

        .x87_req_selected(),
        .x87_req_accepted(1'b0),
        .x87_req_complete(1'b0),
        .x87_read_complete(1'b0),
        .x87_rdata(32'h0),

        .icache_req_valid(icache_req_valid),
        .icache_req_phys_addr_raw(icache_req_phys_addr_raw),
        .icache_req_accepted(icache_req_accepted),
        .icache_req_complete(icache_req_complete),
        .icache_rdata(icache_rdata),
        .icache_vid_go(1'b1), .icache_vid_ref(),    // P2i Lab (vidcode)

        .snoop_addr(snoop_addr),
        .snoop_valid(snoop_valid),

        .addr(addr),
        .be(be),
        .burstcount(burstcount),
        .line_read(),
        .din(din),
        .line_din(128'd0),
        .dout(dout),
        .valid(valid),
        .ready(ready),
        .write(write),
        .io(io),
        .resp_valid(resp_valid),
        .line_resp_valid(1'b0),
        .inta(inta)
    );

    integer timeout_n = 0;                          // P2i Lab: Verilator 5.020 refuses a repeat's own counter inside a fork
    initial begin
        fork
            begin
                while (timeout_n < 3000) begin @(posedge clk); timeout_n = timeout_n + 1; end
                $display("MEMORY ORDER TIMEOUT");
                $fatal(1);
            end
        join_none

        repeat (5) @(posedge clk);
        reset_n = 1'b1;
        repeat (20) @(posedge clk);

        // Post a normal memory store while the external bus is stalled.
        // Present the following Sound Blaster-style port write as soon as the
        // CPU-side store is accepted, before it has reached external memory.
        @(negedge clk);
        dcache_req_phys_addr_raw = 32'h0000_1000;
        dcache_req_wdata = 32'hCAFE_BABE;
        dcache_req_write = 1'b1;
        dcache_req_is_io = 1'b0;
        dcache_req_valid = 1'b1;
        do @(negedge clk); while (!dcache_req_accepted);

        dcache_req_phys_addr_raw = 32'h0000_0220;
        dcache_req_wdata = 32'h0000_0014;
        dcache_req_write = 1'b1;
        dcache_req_is_io = 1'b1;

        do @(negedge clk); while (!valid);
        if (io || !write || addr !== 30'h0000_0400 ||
            dout !== 32'hCAFE_BABE) begin
            $display("MEMORY ORDER FAIL first external request: io=%0b write=%0b addr=%08x data=%08x",
                     io, write, {addr, 2'b00}, dout);
            $fatal(1);
        end

        // Accept the older store.  Only then may the port transaction appear.
        ready = 1'b1;
        @(negedge clk);
        ready = 1'b0;
        do @(negedge clk); while (!valid);
        if (!io || !write || addr !== 30'h0000_0088 ||
            dout !== 32'h0000_0014) begin
            $display("MEMORY ORDER FAIL second external request: io=%0b write=%0b addr=%08x data=%08x",
                     io, write, {addr, 2'b00}, dout);
            $fatal(1);
        end

        ready = 1'b1;
        @(negedge clk);
        dcache_req_valid = 1'b0;
        dcache_req_write = 1'b0;
        dcache_req_is_io = 1'b0;
        ready = 1'b0;

        // Reset the queue, then verify that a direct VGA-memory request can
        // win arbitration against an unrelated posted RAM-store drain.  VGA
        // transactions all use this direct path, so their mutual ordering is
        // still preserved.
        reset_n = 1'b0;
        repeat (5) @(posedge clk);
        reset_n = 1'b1;
        repeat (20) @(posedge clk);

        @(negedge clk);
        dcache_req_phys_addr_raw = 32'h0000_2000;
        dcache_req_wdata = 32'h1234_5678;
        dcache_req_write = 1'b1;
        dcache_req_is_io = 1'b0;
        dcache_req_is_vga_mem = 1'b0;
        dcache_req_valid = 1'b1;
        do @(negedge clk); while (!dcache_req_accepted);

        dcache_req_phys_addr_raw = 32'h000B_8000;
        dcache_req_write = 1'b0;
        dcache_req_is_vga_mem = 1'b1;

        do @(negedge clk); while (!valid);
        if (io || write || addr !== 30'h0002_E000) begin
            $display("MEMORY ORDER FAIL VGA bypass: io=%0b write=%0b addr=%08x",
                     io, write, {addr, 2'b00});
            $fatal(1);
        end

        // Complete the VGA read before starting the device-aperture test.
        ready = 1'b1;
        @(negedge clk);
        ready = 1'b0;
        resp_valid = 1'b1;
        @(negedge clk);
        resp_valid = 1'b0;
        dcache_req_valid = 1'b0;
        dcache_req_is_vga_mem = 1'b0;

        // A Voodoo-style memory BAR also bypasses L1, but unlike VGA it is
        // ordered after older posted normal-memory stores.
        reset_n = 1'b0;
        repeat (5) @(posedge clk);
        reset_n = 1'b1;
        repeat (20) @(posedge clk);

        @(negedge clk);
        dcache_req_phys_addr_raw = 32'h0000_3000;
        dcache_req_wdata = 32'h7654_3210;
        dcache_req_write = 1'b1;
        dcache_req_valid = 1'b1;
        do @(negedge clk); while (!dcache_req_accepted);

        dcache_req_phys_addr_raw = 32'hd000_0040;
        dcache_req_write = 1'b0;
        do @(negedge clk); while (!valid);
        if (io || !write || addr !== 30'h0000_0c00) begin
            $display("MEMORY ORDER FAIL older store before device MMIO: io=%0b write=%0b addr=%08x",
                     io, write, {addr, 2'b00});
            $fatal(1);
        end

        ready = 1'b1;
        @(negedge clk);
        ready = 1'b0;
        do @(negedge clk); while (!valid);
        if (io || write || addr !== 30'h3400_0010 ||
            burstcount !== 8'd1) begin
            $display("MEMORY ORDER FAIL uncached device MMIO: io=%0b write=%0b addr=%08x burst=%0d",
                     io, write, {addr, 2'b00}, burstcount);
            $fatal(1);
        end

        ready = 1'b1;
        @(negedge clk);
        ready = 1'b0;
        resp_valid = 1'b1;
        @(negedge clk);
        resp_valid = 1'b0;
        dcache_req_valid = 1'b0;

        // P2i Lab (snoopq): two CPU stores while a DMA write (to another line) waits for memory, the
        // first one to a line of the instruction cache: the next fetch of that line gets the new
        // bytes. Then a DMA write to the line itself, its address shown in the clock of a store only.
        for (integer n = 0; n < 6; n = n + 1) begin
            reset_n = 1'b0;
            cache_on = 1'b1;
            repeat (5) @(posedge clk);
            reset_n = 1'b1;
            repeat (20) @(posedge clk);
            line_mem[0] = 32'h3000_0000;
            line_mem[1] = 32'h3000_0001;
            line_mem[2] = 32'h3000_0002;
            line_mem[3] = 32'h3000_0003;
            code_reads = 0;
            beats = 0;
            serve = 1'b1;
            fetch_300(128'h3000_0003_3000_0002_3000_0001_3000_0000, 1);
            fetch_300(128'h3000_0003_3000_0002_3000_0001_3000_0000, 1);
            repeat (4) @(negedge clk);
            snoop_addr = 32'h0000_5010;
            snoop_valid = 1'b1;
            repeat (n) @(negedge clk);
            dcache_req_phys_addr_raw = 32'h0000_0304;
            dcache_req_wdata = 32'hC0DE_C0DE;
            dcache_req_write = 1'b1;
            dcache_req_is_io = 1'b0;
            dcache_req_is_vga_mem = 1'b0;
            dcache_req_valid = 1'b1;
            do @(negedge clk); while (!dcache_req_accepted);
            dcache_req_phys_addr_raw = 32'h0000_0728;
            dcache_req_wdata = 32'h7777_7777;
            do @(negedge clk); while (!dcache_req_accepted);
            dcache_req_valid = 1'b0;
            dcache_req_write = 1'b0;
            repeat (6) @(negedge clk);
            snoop_valid = 1'b0;
            repeat (20) @(negedge clk);
            fetch_300(128'h3000_0003_3000_0002_C0DE_C0DE_3000_0000, 2 - STORE_KEEPS);

            repeat (4) @(negedge clk);
            dcache_req_phys_addr_raw = 32'h0000_0728;
            dcache_req_wdata = 32'h8888_8888;
            dcache_req_write = 1'b1;
            dcache_req_valid = 1'b1;
            do @(posedge clk); while (!dcache_req_accepted);
            @(negedge clk);
            dcache_req_valid = 1'b0;
            dcache_req_write = 1'b0;
            while (!dut.cache_unit_inst.dcache_store_patch_valid) @(negedge clk);
            line_mem[2] = 32'hD1AD_1AD0;
            snoop_addr = 32'h0000_0308;
            snoop_valid = 1'b1;
            @(negedge clk);
            snoop_valid = 1'b0;
            repeat (20) @(negedge clk);
            fetch_300(128'h3000_0003_D1AD_1AD0_C0DE_C0DE_3000_0000, 3 - STORE_KEEPS);
            repeat (4) @(negedge clk);
            serve = 1'b0;
            ready = 1'b0;
            resp_valid = 1'b0;
        end

        $display("Memory device-ordering unit test PASS");
        $finish;
    end
endmodule
