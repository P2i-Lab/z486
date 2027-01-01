//
// z486
// An x86 CPU core with the original 80386 microcode and 486-style pipelining
//

`include "z486_platform.svh"
module z486
    import z486_pkg::*;
#(
    parameter PROTECT_UMA_ROM = 0,
    parameter ENABLE_SHARED_MAILBOX = 0, // Uncached, writable CE000-CFFFF host mailbox.
    parameter DCACHE_SET_BITS = 7,   // dcache size: 7 = 8KB, 8 = 16KB
    // 1: D-cache fills ask for the missing dword first; memory returns the
    // line's dwords in wrapping order from the requested one.
    parameter DCACHE_LINE_WRAP = 0,
    parameter ICACHE_SET_BITS = 7,   // icache size: 7 = 8KB, 8 = 16KB
    parameter ENABLE_X87 = 0,
    parameter ENABLE_DEVICE_MMIO = 0,
    parameter DIN_MEM = 0,           // P2i Lab (dinmem): 1, the system gives the memory's own answer apart, on din_mem (ram_size must be right)
    parameter POST_BUS = 0,          // P2i Lab (vpost): 1, the system answers posted video writes in the clock in which it sees them, on post_ready
    // P2i Lab (romlow, 2026-12-23): the base of CS behind a reset. An Intel486 starts at FFFFFFF0h (base FFFF0000h), where a board shows its ROM a
    // second time. A board without that second view gives 000F0000h: the same code at the same CS:IP; the BIOS leaves it with its first
    // jump, and no program can read the base before.
    parameter [31:0] RESET_CS_BASE = 32'hFFFF_0000,
    parameter [31:0] DEVICE_MMIO_MASK = 32'hff00_0000,
    parameter [6:0] CLOCK_RATE_MHZ = 7'd85
)
(
    input              clk,
    input              reset_n,
    input              device_mmio_enable,
    input      [31:0]  device_mmio_base,
    input       [1:0]  ram_size,    // P2i Lab (ramin): the installed RAM, 0 to 3 = 16, 32, 64, 128 MB: nothing beyond it is cached

    // 32-bit bus interface (ready/valid handshake)
    output     [31:2]  addr,        // Physical address [31:2]
    output      [3:0]  be,          // Byte enables
    output      [7:0]  burstcount,  // Burst length in DWORDs
    output             line_read,   // Request is one complete cache line
    // P2i Lab (ramsel, timing): the sources addr and valid are selected from (the request registers,
    // the data cache, the instruction cache), for a memory that decodes its regions before the select.
    // req_src_v: at most one set, a memory request (not I/O, not INTA) from that source.
    output      [2:0]  req_src_v,   // {instruction cache, data cache, registers}
    output     [31:13] req_src_x,   // the registers' address
    output     [31:13] req_src_d,   // the data cache's
    output     [31:13] req_src_i,   // the instruction cache's
    // P2i Lab (bisel, timing only): bits 12:10 of the same three addresses, for a memory controller that looks at each
    // source's bank before the select. A system that does not use them leaves them open.
    output     [12:10] req_src_xl,
    output     [12:10] req_src_dl,
    output     [12:10] req_src_il,
    input      [31:0]  din,         // Data input
    input      [31:0]  din_mem,     // P2i Lab (dinmem): the same, straight from the memory, in the clocks in which a data cache line's dwords come (DIN_MEM)
    input      [127:0] line_din,    // Complete aligned cache-line response
    output     [31:0]  dout,        // Data output
    output             valid,       // Request valid (held until ready)
    input              ready,       // Handshake: transfer on valid && ready
    output             write,       // 1=write, 0=read (stable while valid)
    output             io,          // I/O vs memory (1=I/O, 0=memory)
    input              resp_valid,  // Read data valid (1-cycle pulse)
    input              line_resp_valid, // line_din valid (1-cycle pulse)
    // P2i Lab (vpost): the request is a posted write to the video memory (A0000h-BFFFFh): nothing waits for its answer. The system may take it in the clock in which it
    // sees it: post_ready ends it as ready does. Looked at with posted only, and only with POST_BUS = 1.
    output             posted,
    input              post_ready,

    // Interrupts
    input              intr,        // Maskable interrupt request
    input              nmi,         // Non-maskable interrupt
    output             inta,        // Interrupt acknowledge
    output             x87_ferr,    // FERR#: an unmasked x87 error is pending (AT: IRQ13)
    input              x87_ignne,   // IGNNE#: proceed past it with CR0.NE=0 (AT: port F0h)

    // External memory writers can invalidate matching L1 lines.
    input      [31:0]  snoop_addr,
    input              snoop_valid,

    input              a20_enable,  // A20 gate input

    // Architectural execution rate: 0=full, 1=15, 2=30, 3=56 MHz.
    input       [2:0]  cpu_speed_sel,
    // Intel486 instruction durations (pace486): 0=off, 1=486DX-33, 2=486DX2-66.
    // When on, the fixed-rate throttle is off.
    input       [1:0]  pace_sel,
    // Dev menu: run every instruction through the 386 microcode.
    input              fast_off_req,
    // Dev menu: L1 caches off (every access goes to memory).
    input              cache_off_req,
    // Dev menu: no coprocessor, as a build without the x87 (taken at reset).
    input              x87_off_req,

    // Debug/test control
    input              single_step, // Halt after each instruction (for single-step tests)

    output     [15:0]  dbg_CS,
    output     [31:0]  dbg_EIP,
    output     [31:0]  dbg_CS_base,
    output             dbg_pe,
    output             dbg_vm,
    output     [31:0]  dbg_x87_state,

    // A fault while delivering #DF shuts down the 386 and requests reset.
    output triple_fault_reset
);

//=============================================================================
// CPU state and cross-unit interconnect
//=============================================================================

// Architectural state and externally visible debug state.
wire dbg_first_done;  // Debug: first instruction finished execution
wire halted;  // Tracks when the core is halted
wire [31:0] debug_ip;  // Debug: IP at instruction completion

reg [31:0] CR0, CR2, CR3;
reg [31:0] DR6, DR7;
// DR0-3 live in the 386's descriptor cache as base fields: SELECT_DR_TR puts
// 0x70+n in COUNTR, MOV DRn,r stores through IRF with SBAS (38E) and MOV r,DRn
// reads them back with LBAS (3B2). TR6/TR7 (0x76/0x77) are not kept.
reg [31:0] DR03 [0:3];
wire [31:0] EAX, ECX, EDX, EBX, ESP, EBP, ESI, EDI;
reg [31:0] EIP = 32'h0000FFF0;      // Architectural IP (next instruction) - reset vector

// Bits: 31..22 21 20 19 18 17 16 15..14 13..12 11 10 9  8  7  6  5  4  3  2  1  0
//       Rsvd   ID VIP VIF AC VM RF Rsvd  IOPL   OF DF IF TF SF ZF 0  AF 0  PF 1  CF
wire [31:0] EFLAGS;
wire [31:0] uc_flags;               // Internal ALU flags for microcode conditionals
wire [31:0] eflags_fwd;             // Includes pending ALU/shifter retirement
wire        branch_condition_true;
wire        branch_condition_be;                     // P2i Lab (flushtwo)

// Shared internal registers. Their owning units drive these interconnects.
wire [31:0] TMPC, TMPG;
wire [31:0] PROTUN;                  // Protection register, owned by protection_unit
wire [31:0] SIGMA;                  // ALU result
wire [31:0] FLAGSB;                 // FLAGS backup for INT

wire [31:0] OPR_R;                  // Read operand register, owned by the paging unit
wire [31:0] OPR_W;                  // Bus operation data registers
wire [31:0] IND;                    // Internal address register
wire [31:0] IND_DELTA;              // Signed microcode address stride
wire        IND_DELTA_DWORD;        // P2i Lab: IND_DELTA is +4 or -4 (registered with it)
wire [31:0] ind_linear;             // Relocated linear address of IND
wire        ind_linear_valid;
wire [31:0] ea_reg;                 // Current instruction EA, owned by address_unit

// Instruction-wide size state, consumed by control, address, and data units.
reg [1:0]  op_size;                 // Runtime operand size: 0=byte, 1=word, 2=dword (modifiable by BITS8/16/32)
reg [1:0]  op_size_decode;          // Decoded operand size (saved at i_issue, restored by BITSDE)
reg [1:0]  srcreg_size;             // Same as op_size most of the time, different for MOVZX/MOVSX and etc
reg [1:0]  srcreg_size_decode;      // Decoded srcreg_size (saved at i_issue, restored by BITSDE)
`Z486_KEEP reg [1:0] op_size_src;            // Local copy for generic source mux fanout
// Further identical copies split op_size_src's fanout (several hundred): the
// data unit's operand formatting and the dword decode. Preserved registers are
// not duplicated by the fitter, so the copies are explicit.
`Z486_KEEP reg [1:0] op_size_du;             // data unit operand size
`Z486_KEEP reg [1:0] op_size_dw;             // is_dword
// P2i Lab: two more copies of op_size_du (written with it, below), each for one group of its
// loads: op_size_sh drives the shifter's op_size port (width, data_size and the shift-size GPR
// reads behind it), op_size_rd the ALU's second operand in the data unit (rs_alu_*, rl_alu_*, ar_b1 to ar_size).
`Z486_KEEP reg [1:0] op_size_sh;
`Z486_KEEP reg [1:0] op_size_sc;             // P2i Lab (shpre): the shifter's a second time
`Z486_KEEP reg [1:0] op_size_rd;
`Z486_KEEP reg [1:0] op_size_src_decode;
`Z486_KEEP reg [1:0] srcreg_size_src;
`Z486_KEEP reg [1:0] srcreg_size_src_decode;
// Width consumers read the timing-local replica of op_size.
wire       is_dword = (op_size_dw == 2'd2);

// Integer Data Unit interconnect.
wire [31:0] alu_src;                // ALU source input this cycle
wire [4:0] alu_op5;                 // ALU operation this cycle
wire [31:0] alu_src_r;              // Registered alu_src for jumps (32-bit)
wire [31:0] alu_result;

// Data Unit results consumed by control/address logic
wire [31:0] shift_result;

wire [31:0] muldiv_result;

// ALU source data for operand access
wire [31:0] source_value_live;
wire [31:0] alu_src_data;
wire [31:0] seg_sval, seg_tval;     // P2i Lab (segsrc): the operands of the words that write a descriptor, by themselves
wire [31:0] protun_write_value;
wire [15:0] cs_source_value;
wire        uc_exec;
wire        prot_is_ptovrr;
wire        ldf_commit;             // P2i Lab: a descriptor load's skipped tail commits (see ldf_ret)
wire        ldf_tail;               //   ... in either of its two carrying words
wire        ldf_w_commit;           //   ... with the write word as the carrying word (see ldf_w_ret)
reg         ldf_wslot_r;            //   that word executes next: its bus write is not issued
reg         acc_void_r;             // P2i Lab (accw): a word that would mark a descriptor Accessed executes next, and it is marked already
reg         ldf_slot_r;             //   (1) the delay slot of the test's redirect executes next
reg         ldf_end_r;              //   P2i Lab (seg1): ... and it is the instruction's last word but the delay slot (3)
reg         ldf_eslot_r;            //   P2i Lab (seg1): the word in that delay slot is in the ROM register: it writes the selector only
wire        ldf_tail_word = ldf_slot_r || ldf_wslot_r;   // the carrying word is in the ROM register
reg         ldf_w_gate_r;           //   the tail is 5DA's (a gate's target), not 5D5's
wire [11:0] uc_addr;
wire [6:0]  uc_dest;
wire [5:0]  uc_source;
wire [31:0] dest_value;
wire        uc_pref_suppress_prev;
wire        stall;
wire        decq_empty;
wire        uc_busreq;
wire        mem_req_current;
wire        uc_is_wio;
wire        uc_is_rpt;
wire        cr3_write;
wire [1:0]  pg_cpl;
wire        seg_gp_fault;
wire [31:0] issue_ind_linear;
wire [31:0] d2_moffs_lit;               // P2i Lab (mofflit): a moffs instruction's address literal
wire [1:0]  issue_ind_linear_low;
wire [31:0] issue_mem_linear;          // issuing instruction's memory address (stack, moffs, ModR/M)
wire [31:0] iml_m, iml_oth;            // P2i Lab (linsel): its pieces (address_unit.sv)
wire [15:0] iml_w;
wire        iml_c, iml_ea, iml_ea16;
wire        ea_a16;                    //   the ModR/M address in D2 has 16 bits
wire [31:0] forwarded_esp;             // ESP including a pending stack update
wire [7:0]  pend_write_mask;           // GPRs a late producer writes on this edge
// Data-access pipeline (data_access.sv) connections
// L1 data cache: probe/resolve port and direct store port
wire         dcache_wr_ready;
wire         fast_store_accepted;
wire [3:0]   fast_store_be;
wire         fast_store_valid;
wire         fast_store_yield;   // P2i Lab (spre): data_access -> cache_unit
wire         fast_store_vnf;     // P2i Lab (fsnf): the same way
wire [31:0]  fast_store_wdata;
wire [31:0]  rmw_fast_phys_r;
wire [31:4]  rmw_fast_line_r;           // P2i Lab (rmwkill): the fast RMW's linear line
wire [31:4]  rmw_st_line_r;             // P2i Lab (rmw2b): the same in the clock of its store
wire [3:0]   rmw_fast_lo_r;             // P2i Lab (xrmw): a crossing one's in-line offset (else 0)
wire [31:0]  st_phys;
wire         st_route;
wire         st_tlb_miss;                    // P2i Lab (tlbst)
wire         st_take;
wire         st_vid_ok;                 // P2i Lab (fmvid, data_access.sv, bus_unit.sv)
wire         st_pg_known;               // P2i Lab (fmvpg)
wire         fmv_vid_push;
wire         st_vid_push;            // P2i Lab (vst)
wire         fmv_vid_wr;
wire [31:2]  fmv_vid_addr;
wire         vwq_full;
// Paging unit and sidecar TLB
wire         paging_demand_idle;
wire         sidecar_bg_pre;
wire         st_tlb_pre;
wire         vipt_pre_en;               // P2i Lab (prenab, data_access.sv)
wire [1:0]   ucrd_cpl_r;
wire         ucrd_hit;
wire [31:0]  ucrd_linear_r;
wire         ucrd_phys_ok_r;
wire [31:0]  ucrd_phys_r;
wire         ucrd_route_pre;
wire [1:0]   ucrd_size_r;
wire         ucrd_slow_req_r;
wire         ucrd_slow_submit;
wire         ucrd_slow_wait_r;
wire         ucrd_take;
wire         ucrd_take_nf;           // P2i Lab (urst)
wire         ucrd_busy;                 // P2i Lab (xferlim)
wire         ucrd_x87_r;
wire         ucrd_x87_fw, ucrd_x87_v;      // P2i Lab (xdir): it waits for its line's fill; a probe is under way
hardwired_load_payload_t vipt_load_slow_r;
wire [31:0]  vipt_preread_linear;      // P2i Lab (probemux): data_access's TLB preread address
wire         vipt_slow_addr_owned;
wire         vipt_slow_phys_ok_r;
wire [31:0]  vipt_slow_phys_r;
wire         vipt_slow_submit;
// Data unit: load writeback and operands
wire         direct_wb_retire;
wire         fast_opr_commit;
wire [31:0]  fast_opr_data;
wire [31:0]  fast_opr_live;             // P2i Lab (oprone)
wire [3:0]   fast_opr_lg;
wire [31:0]  fast_opr_oth;
wire [3:0]   fast_opr_dg;               // P2i Lab (dinopr)
wire [31:0]  fast_opr_din;
wire         fast_opr_junk;
wire         vipt_load_alu_dst_capture;
wire [31:0]  vipt_load_alu_dst_capture_data;
wire         vipt_load_capx;                     // P2i Lab (wbcap)
wire         vipt_load_capw2;       // P2i Lab (capw)
wire [7:0]   vipt_load_cap_oh;      // P2i Lab (capreg)
wire [7:0]   vipt_load_cap_oh2;     // P2i Lab (ckl)
wire [31:0]  vipt_load_caps_data;
wire [3:0]   vipt_load_capk;               // P2i Lab (capmis)
wire [32:0]  vipt_load_capf;
wire [31:0]  vipt_load_capo;
wire [2:0]   vipt_load_alu_dst_capture_dst;
wire [1:0]   vipt_load_alu_dst_capture_size;
wire [4:0]   vipt_load_wb_alu_op_r;
wire         vipt_load_wb_noreg_r;      // P2i Lab (cmpd): a direct CMP / TEST (flags only)
wire         vipt_load_wb_rev_r;        //   memory is its left operand
wire         vipt_load_alu_dst_capture_imm;     //   it captures its immediate operand
wire [31:0]  vipt_load_alu_dst_capture_immval;
wire [31:0]  vipt_load_wb_data;
wire [7:0]   vipt_load_wb_dst_onehot_r;
wire [7:0]   vipt_load_wb_fwd_mask_r;
wire         vipt_load_wb_fwd_v_r;         // P2i Lab (eatwo): the same as a valid bit and a number
wire [2:0]   vipt_load_wb_fwd_ix_r;
wire [2:0]   vipt_load_wb_fwd_vc_r;        // P2i Lab (ldeq)
wire [2:0]   vipt_load_wb_dst_r;
wire [7:0]   vipt_load_wb_woh_r;       // P2i Lab (splitw)
wire         vipt_load_wb_is_alu_r;
wire [1:0]   vipt_load_wb_size_r;
wire [31:0]  vipt_load_wb_target_r;
wire         vipt_load_wb_valid_r;
// D2 instruction and issue
wire         d2_vipt_ea_hazard;
wire         d2_ea_hazard_iss, d2_ea_hazard_pb;          // P2i Lab (slowhz): the same for the issue, and for an instruction's end
wire         d2_plain_load_overlap_ready;
wire         d2_overlap_hq, vipt_ex_hit_side;               // P2i Lab (ishit)
wire         d2_vipt_candidate;
iss_class_t  d2_cls;                      // P2i Lab (d2pre): D2's issue class (decoder.sv)
wire [31:0]  d2_disp;                     // P2i Lab (eadisp): its address's displacement (decoder.sv)
wire [31:0]  d2_brd;                      // P2i Lab (brdisp): a relative branch's, for its target's sum (decoder.sv)
wire         d2_cand_sx0, d2_cand_sy0, d2_load_ok, d2_overlap_ok;
wire         vipt_x87_go, vipt_x87_any, d2_cand_ex_ok;      // P2i Lab (dl, data_access.sv): an x87 m32 form as a direct load
wire         dl_mode, dl_room;                             //   (x87_unit.sv) it may go so; the FPU's queue has a place
wire [7:0]   vipt_replay_dst_onehot;      // P2i Lab (payfree)
wire         ss16_room_esp;              // (made with the stack's other compares, below)
wire         d2_vipt_load;
wire         d2_vipt_pipe_ready;
wire         d2_vipt_pop;
wire         d2_vipt_ret;
wire         d2_vipt_rmw;
wire         d2_vipt_rmw_iss;        // P2i Lab (rmwacc): the same for the issue
wire         d2_vipt_rmw_candidate;
wire         vipt_issue_load;
// Microsequencer and core control
wire         pop_direct_r;
wire         rd_fast_finish;
wire         rd_fast_valid_r;
wire         rd_fast_ro_r;                          // P2i Lab (lods3)
wire         ret_redirect;
wire         ret_wb;                   // P2i Lab (ret1): a direct RET's target is there (EIP takes it)
wire         rmw_fallback_delay_r;
wire         rmw_fb_go_r, rmw_fb_step_r;                 // P2i Lab (rmwfb)
logic        rmwfb_brk1_sim = 1'b0;                      // (rmwfb) +p2i_rmwfb_break=1, simulation only
// synthesis translate_off
initial if ($test$plusargs("p2i_rmwfb_break=1")) rmwfb_brk1_sim = 1'b1;
// synthesis translate_on
wire         rmw_fast_active_r;
wire         rmw2_ok_r, rmw2_rni, rmw2_go, rmw2_same, rmw2_d_r, rmw2_d2ld, rmw2_d2no, rmw2_jnear;          // P2i Lab (rmw2, hardwired_control.sv, data_access.sv)
wire         rmw2_eqa;                                                                                     // P2i Lab (tim24): the instruction in D2 names the operand of the one that stood there a clock before
wire [7:0]   pf_tl_tgt;                                                            //   bits 11:4 of the target of D2's branch
wire         d2_cand_st, rmw1_wb, rmw2_jok, vipt_load_wb_kcf_r;                     // P2i Lab (rmw1, data_access.sv, hardwired_control.sv)
wire [31:0]  load_wb_st_data;
wire         stall_fast_store;
wire         stall_rmw_probe;
wire         stall_ucrd;
wire         vipt_load_ex_probed_r;
hardwired_load_token_t vipt_load_ex_r;
wire         vipt_load_exec_block;
hardwired_load_token_t vipt_load_replay_r;
wire         vipt_load_slow_busy;
wire         vipt_load_front;        // P2i Lab (clwait)
wire         ucrd_miss_o;            // P2i Lab (clwuc)
wire         vipt_load_slow_wait_r;
wire        dly_gpr_we;
wire        eff_mask_pending;
reg  [3:0]  seg_cmd;
reg  [3:0]  uc_seg_cmd;             // P2i Lab: read early by ea_inval_all
wire [5:0]  uc_seg_wc;              // P2i Lab (segcmd): the word's descriptor write, predecoded (ucode_rom.sv)
wire [6:0]  uc_seg_go;              //   and with what the word does not say: {DESC, SBRM, SAR, SLIM, SDEH, SDES, SDEL}
wire gate_detect_cond;
wire [31:0] br_target;
reg         early_redirected;

// Segmentation and protection state shared across the address pipeline.
reg [15:0] ES = 16'h0000;
reg [15:0] CS = 16'hF000;           // Reset value
reg [15:0] SS = 16'h0000;
reg [15:0] DS = 16'h0000;
reg [15:0] FS = 16'h0000;
reg [15:0] GS = 16'h0000;
reg [15:0] LDTR, TR;                // Task Register
reg        ldt_null_r = 1'b0;       // P2i Lab: LDTR holds a null selector (LLDT 0, or a task with none)
reg [31:0] SLCTR;                   // Selector temp used by protected-mode descriptor microcode (32-bit: LAR/LSL store full descriptor hi DWORD)
// Forward SLCTR from dest_value when being written in the same cycle
// P2i Lab (slfwd, timing only, 2026-12-17): whether the word executes (uc_exec: behind the holds of the loads, the x87 and the cache)
// does not choose: only the protection unit reads the value, into registers of a test that counts when its word executes
// (test_en). Check "P2I SLFWD". +p2i_slfwd_break=1 (simulation only, a broken version for it): no forwarding.
logic       slfwd_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_slfwd_break=1")) slfwd_break_sim = 1'b1;
always @(posedge clk)
    if (reset_n && protection_unit_inst.test_en &&
        (slctr_fwd !== ((uc_exec && (uc_dest == DEST_SLCTR || uc_dest == DEST_TMP_TR) && !prot_is_ptovrr) ? dest_value : SLCTR)))
        $fatal(1, "P2I SLFWD MISMATCH: selector %08x at a test, SLCTR %08x, written %08x", slctr_fwd, SLCTR, dest_value);
// synthesis translate_on
wire        slctr_fwd_en = (uc_dest == DEST_SLCTR || uc_dest == DEST_TMP_TR) && !prot_is_ptovrr && !slfwd_break_sim;
wire [31:0] slctr_fwd = slctr_fwd_en ? dest_value : SLCTR;

wire [31:0] desc_raw_hi;            // Raw descriptor high DWORD, owned by protection_unit
wire        desc_gate;              // P2i Lab (gatefl): the descriptor of the load in progress is a 386 call gate
wire        seg_cmd_valid;          // Segmentation command executes at i_issue/uc_exec

seg_desc_t desc_cache [0:7];        // ES..GS, TR, and LDTR hidden descriptors
wire        ss_room_we;             // P2i Lab (roomq, below)
wire        esp16_keep, esp16_sig, esp16_ld;
wire        ss_xds, esp32_ld;       // P2i Lab (xdown, below)
wire        esp32_ai, esp32_bp;     // P2i Lab (espold)
wire [31:0] esp_start;                            // P2i Lab (espst)
wire        esp_late;
reg         rq_k_r, rq_s_r, rq_l_r, rq_o_r;
wire        ss16_room_q = rq_k_r || rq_s_r || rq_l_r || rq_o_r;             // P2i Lab (tim25, below)
wire        ss_room_tv_r;           // P2i Lab: {L >= 16, L - 16} of desc_cache[SS] (the 16-bit
wire [15:0] ss_room_t_r;            // stack room check), registered in the segmentation unit
wire D = desc_cache[SEG_CS].D_B;    // Default operand size
wire [31:0] idt_base;
wire [19:0] idt_limit;
wire [31:0] gdt_base;
wire [19:0] gdt_limit;
wire [31:0] CS_base = desc_cache[SEG_CS].base;
// Flat segments (page-granular, 4 GB limit, not expand-down): no contained
// access can violate their limit, so direct loads skip the limit check.
// P2i Lab: both flags are registers of the segmentation unit, loaded on every edge with the flag
// of the value desc_cache[DS] / desc_cache[SS] takes on that edge (timing study 5, stk5-2), so the
// direct-load candidate no longer waits for a 24- / 21-input AND after desc_cache. The old ANDs
// remain for the check below ss_direct16 ("P2I STKSS MISMATCH (flat)").
wire ds_flat;
wire ss_flat32;
// synthesis translate_off
wire ds_flat_ref   = desc_cache[SEG_DS].G && (&desc_cache[SEG_DS].limit) &&
                     (desc_cache[SEG_DS].seg_type[3] || !desc_cache[SEG_DS].seg_type[2]);
wire ss_flat32_ref = desc_cache[SEG_SS].G && desc_cache[SEG_SS].D_B && (&desc_cache[SEG_SS].limit) &&
                     (desc_cache[SEG_SS].seg_type[3] || !desc_cache[SEG_SS].seg_type[2]);
// synthesis translate_on
// Segments a direct load may read without the microcode's segment check:
// data, or readable code (a null selector loads type 0 with S=0, which an
// access must #GP). Indexed as desc_cache: ES CS SS DS FS GS.
function automatic logic desc_readable(input seg_desc_t d);
    desc_readable = d.S && (!d.seg_type[3] || d.seg_type[1]);
endfunction
wire [5:0] seg_readable = {desc_readable(desc_cache[SEG_GS]), desc_readable(desc_cache[SEG_FS]),
                           desc_readable(desc_cache[SEG_DS]), desc_readable(desc_cache[SEG_SS]),
                           desc_readable(desc_cache[SEG_CS]), desc_readable(desc_cache[SEG_ES])};
// P2i Lab (rmw1): the segments that a read-modify-write may write without it: writable data
function automatic logic desc_writable(input seg_desc_t d);
    desc_writable = d.S && !d.seg_type[3] && d.seg_type[1];
endfunction
wire [5:0] seg_writable = {desc_writable(desc_cache[SEG_GS]), desc_writable(desc_cache[SEG_FS]),
                           desc_writable(desc_cache[SEG_DS]), desc_writable(desc_cache[SEG_SS]),
                           desc_writable(desc_cache[SEG_CS]), desc_writable(desc_cache[SEG_ES])};

wire       pe = CR0[0];             // Protected mode enable
logic      rmss_off_sim = 1'b0;     // P2i Lab (rmss, address_unit.sv): the stack's width in real mode
// synthesis translate_off
initial if ($test$plusargs("p2i_rmss_off")) rmss_off_sim = 1'b1;
// synthesis translate_on
wire       vm = EFLAGS[17];         // Virtual 8086 mode
logic      decoder_default32_r;     // D1-local mode replicas
logic      decoder_native_pe_r;

always_ff @(posedge clk) begin
    if (!reset_n) begin
        decoder_default32_r <= 1'b0;
        decoder_native_pe_r <= 1'b0;
    end else begin
        decoder_default32_r <= D;
        decoder_native_pe_r <= pe && !vm;
    end
end

assign dbg_CS  = CS;
assign dbg_EIP = EIP;
assign dbg_CS_base = CS_base;
assign dbg_pe  = pe;
assign dbg_vm  = vm;
// P2i Lab (csrpl, a correction, both cores, 2026-12-24): THE LEVEL IN CS, AND A REAL MODE CS THAT IS STILL THERE. The level (CPL) is CS[1:0]; so the MOV CR0 that
// sets PE cleared the two bits, and nothing put them back. A real mode program whose CS is no multiple of 4 (DOS puts three programs of four at such a
// paragraph) and that goes into protected mode and back without a far jump, as « unreal mode » is set up (PE on, load FS or DS, PE off), came back with a CS
// 1 to 3 paragraphs too low: its base was still right, so it ran on, until an interrupt, an INT or a far CALL pushed that CS and came back to another place.
// A real processor keeps the selector, in protected mode too, and holds the level apart. Now CS stays as it is and this flag says, from the setting of PE to
// the next write of CS, that the level is 0 whatever the bits say. nand2mario's text has the same fault. Found by a program at random grounds
// (gm_cs1). Check "P2I CSRPL" (simulation): the level is what it was before the change. +p2i_csrpl_off (simulation only): as before; +p2i_csrpl_break=1|2
// (broken versions for the check): the flag is never set; a return or a task switch does not end it.
reg         cs_rm_r = 1'b0;
logic       csrpl_off_sim = 1'b0;
logic [1:0] csrpl_break_sim = 2'd0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_csrpl_off")) csrpl_off_sim = 1'b1;
    void'($value$plusargs("p2i_csrpl_break=%d", csrpl_break_sim));
end
// synthesis translate_on
wire [1:0] cs_level = CS[1:0] & {2{!cs_rm_r}};
wire [1:0] cpl = vm ? 2'd3 : !pe ? 2'd0 : cs_level;
// P2i Lab (p5, the Fast core only, 2026-12-28): A PENTIUM FOR PROGRAMS: the Fast core tells programs what it is as fast as, and has the Pentium's
// instructions: CPUID (GenuineIntel, family 5, model 2; the features it claims are those that exist: FPU, TSC, MSR, CMPXCHG8B), RDTSC, RDMSR / WRMSR (0, 1 and 11h-13h read 0,
// 10h is the time-stamp counter), CMPXCHG8B, CR4 (its bit TSD), EFLAGS.ID (data_unit.sv). The engine is the same: one instruction at a time. The routines stand at C00-C9A
// (scripts/ucode_optimize.py). A word there that reads CR2 takes p5_val_r instead, prepared from the word's address: it stands at an odd address behind a neutral word, both
// give the same value. JBUSY asks p5_cond_r there. The counter counts the core's clocks, whatever the core does; its upper half follows the lower one by a clock.
// +p2i_p5_break=N (simulation only, broken versions for the programs): 1, CMPXCHG8B finds every operand equal; 2, a reserved bit of CR4 is not refused; 3, RDTSC does not look at
// CR4.TSD.
wire [31:0] cr2_src;
wire        p5_in;
wire        p5_cond;
`ifdef P2I_CORE_FAST
logic [2:0] p5_break_sim = 3'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_p5_break=%d", p5_break_sim)) p5_break_sim = 3'd0;
// synthesis translate_on
reg  [31:0] p5_val_r, p5_lo, p5_hi, p5_hi_r;
reg         p5_c, p5_cond_r, p5_tsd, p5_leaf0_r, p5_msr10_r, p5_we_tsc_r, p5_we_cr4_r;
assign p5_in   = (uc_addr[11:8] == 4'hC);
assign p5_cond = p5_cond_r;
assign cr2_src = p5_val_r;
wire   p5_ecx_known = (ECX[31:5] == 27'd0) && ((ECX[4:1] == 4'd0) || (ECX[4:2] == 3'b100));      // 0, 1, 10h-13h
always_ff @(posedge clk) begin
    p5_we_tsc_r <= uc_exec && (uc_addr == 12'hC45);                                              // WRMSR's word
    p5_we_cr4_r <= uc_exec && (uc_addr == 12'hC26);                                              // MOV CR4's word
    p5_msr10_r  <= (ECX == 32'h0000_0010);
    if (uc_addr[3:2] == 2'd0) p5_leaf0_r <= (EAX == 32'd0);
    {p5_c, p5_lo} <= {1'b0, p5_lo} + 33'd1;
    p5_hi <= p5_hi + {31'd0, p5_c};
    if (p5_we_tsc_r && p5_msr10_r) begin
        {p5_c, p5_lo} <= {1'b0, EAX};
        p5_hi <= EDX;
    end
    if (uc_addr[3:1] == 3'd2) p5_hi_r <= p5_hi;                                                  // the half that belongs to the one just read
    if (p5_we_cr4_r) p5_tsd <= SIGMA[2];
    case (uc_addr[7:4])
        4'h2:       p5_cond_r <= ({SIGMA[31:3], SIGMA[1:0]} != 31'd0) && (p5_break_sim != 3'd2); // MOV CR4: a bit that does not exist
        4'h4, 4'h6: p5_cond_r <= !p5_ecx_known;                                                  // WRMSR, RDMSR
        4'h5:       p5_cond_r <= p5_tsd && (cpl != 2'd0) && (p5_break_sim != 3'd3);              // RDTSC
        default:    p5_cond_r <= (SIGMA != 32'd0) && (p5_break_sim != 3'd1);                     // CMPXCHG8B
    endcase
    if (!p5_in) p5_val_r <= CR2;
    else case ({uc_addr[7:4], uc_addr[3:1]})
        {4'h0, 3'd1}: p5_val_r <= {29'd0, p5_tsd, 2'd0};
        {4'h5, 3'd2}: p5_val_r <= p5_lo;
        {4'h5, 3'd3}: p5_val_r <= p5_hi_r;
        {4'h6, 3'd2}: p5_val_r <= p5_msr10_r ? p5_lo : 32'd0;
        {4'h6, 3'd3}: p5_val_r <= p5_msr10_r ? p5_hi_r : 32'd0;
        {4'h7, 3'd2}: p5_val_r <= p5_leaf0_r ? 32'h0000_0001 : 32'h0000_0525;
        {4'h7, 3'd3}: p5_val_r <= p5_leaf0_r ? 32'h756E_6547 : 32'd0;
        {4'h7, 3'd4}: p5_val_r <= p5_leaf0_r ? 32'h6C65_746E : 32'd0;
        {4'h7, 3'd5}: p5_val_r <= p5_leaf0_r ? 32'h4965_6E69 : 32'h0000_0131;
        default:      p5_val_r <= 32'd0;
    endcase
    if (!reset_n) begin
        {p5_c, p5_lo, p5_hi} <= 65'd0;
        p5_tsd <= 1'b0;
        p5_we_tsc_r <= 1'b0;
        p5_we_cr4_r <= 1'b0;
    end
end
// synthesis translate_off
int p2i_p5_n [0:8] = '{default: 0};
always @(posedge clk) if (reset_n && uc_exec && p5_in) begin
    case (uc_addr[7:0])
        8'h03: p2i_p5_n[0]++;  8'h26: p2i_p5_n[1]++;  8'h45: p2i_p5_n[2]++;  8'h57: p2i_p5_n[3]++;  8'h67: p2i_p5_n[4]++;  8'h7B: p2i_p5_n[5]++;
        8'h91: p2i_p5_n[6]++;  8'h98: p2i_p5_n[7]++;  8'h28, 8'h4A, 8'h5A, 8'h6A: p2i_p5_n[8]++;
        default: ;
    endcase
end
final if (p2i_p5_n.sum() != 0) $display("[z486] p5 coverage: CR4 read %0d written %0d, WRMSR %0d, RDTSC %0d, RDMSR %0d, CPUID %0d, CMPXCHG8B equal %0d not %0d, refused %0d",
    p2i_p5_n[0], p2i_p5_n[1], p2i_p5_n[2], p2i_p5_n[3], p2i_p5_n[4], p2i_p5_n[5], p2i_p5_n[6], p2i_p5_n[7], p2i_p5_n[8]);
// synthesis translate_on
`else
assign p5_in   = 1'b0;
assign p5_cond = 1'b0;
assign cr2_src = CR2;
`endif
`ifdef P2I_CORE_FAST
// P2i Lab (tluser, timing only, 2026-12-17): the level for the prefetch unit's kept lines, from a register (prefetch.sv).
// +p2i_tluser_break (simulation only, a broken version for the check "P2I TLUSER"): always the other level.
logic tluser_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_tluser_break")) tluser_break_sim = 1'b1;
// synthesis translate_on
reg  tl_user_r;
always_ff @(posedge clk) tl_user_r <= (cpl == 2'd3);
`endif

// P2i Lab (pfcpl, 2026-12-23): the level that a code fetch's page is checked at is the code's. The paging unit took the data side's for
// both: level 0 while a descriptor or a TSS is read, while a gate pushes onto the inner stack, and from the entry to virtual-8086 mode to
// the end of its IRETD. A fetch that asked for its translation just then was let into a page of the system: the first instructions behind
// a RETF or an IRETD to level 3 or to virtual mode, the target of a jump decoded meanwhile, the next page behind a segment load. A real
// processor refuses it (#PF, error code 5). +p2i_pfcpl_off (simulation only): as before.
wire [1:0] pg_cpl_data;
logic pfcpl_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_pfcpl_off")) pfcpl_off_sim = 1'b1;
// synthesis translate_on
wire [1:0] pf_cpl = pfcpl_off_sim ? pg_cpl_data : cpl;

wire [2:0] latched_pf_code;  // Latched page fault error code (for LPCR microcode access)
wire [31:0] latched_pf_addr;  // Latched faulting linear address (for LPCR microcode access)

// Frontend interconnect.
wire [63:0] k1q;                 // registered raw window at the prefetcher's D1 cursor
wire [63:0] k1q_early;           // speculative next D1 window for entry ROM
wire [15:0] k1q_early_fl;        // P2i Lab: its flush view, bytes 0-1 (group ROM port B)
// P2i Lab (timing study 8, grpsrc): the no-flush view's opcode byte by source and the ModR/M
// address bits, for the decoder's group ROM ports A / A2
wire [7:0]  k1q_pre_b0_q, k1q_pre_b0_r;
wire [7:0]  k1q_rom_q, k1q_rom_r, k1q_rom_fl;     // P2i Lab (rombyt)
wire        k1q_pre_b0_f;
wire [3:0]  k1q_pre_lo_n, k1q_pre_lo_r;   // P2i Lab (romln)
wire        k1q_pre_tgt, k1q_pre_fl;
wire        k1p_one_raw, k1q_none, k1q_few;       // P2i Lab (d1stay)
wire        k1q_pfh, k1q_pfh66, k1q_blk, k1q_pfu, k1p_pfc8;       // P2i Lab (pfxh)
wire [18:0] k1q_len;                              // P2i Lab (len2g)
wire [12:0] k1p_lp;
wire  [4:0] k2p_lit;                              // P2i Lab (k2sel)
wire  [2:0] k2p_sz;
wire        k2p_two;
wire [5:0]  k1q_avail;               // bytes fetched beyond the D1 cursor
wire [3:0]  k1p_adv;                 // D1 cursor advance this cycle (a prefix, or
                                    //   the instruction rest at handoff, 0-11)
wire [3:0]  k1p_preread_adv;         // structural advance without D2 backpressure
wire        k1p_hold_req;            // P2i Lab: D1 hands off into an occupied D2 (no i_issue in it)
wire        k1p_pre_one, k1p_pre_hand;   // P2i Lab (presel): k1p_preread_adv's three cases
wire [3:0]  k1p_pre_hadv;
wire [2:0]  k1p_pre_ha, k1p_pre_hb;      // P2i Lab (advsum): its two terms
wire [31:0] k2q;                // D2 literal window at pop_cursor + k2p_off
wire [5:0]  k2q_avail;              // bytes fetched beyond that point
wire [4:0]  dec_lit_off;            // literal offset from the pop cursor
wire        dec_pop_now;            // one instruction completed D2: pop its bytes
wire [4:0]  dec_pop_len;            //   (registered length from the skeleton)
wire       pf_full;
wire       q_flush;                 // Flush queue (branch/jump) - combinational for i.immediate gating
wire       q_flush_be;              // P2i Lab (ret1): the same without ret_early, for the units behind D2
wire       ret_early;               // P2i Lab (ret1): a direct RET goes on to its predicted target (below)
wire       uc_wr_cr0;               // P2i Lab (dlm): the word writes CR0 (ucode_rom.sv)
wire       pe_mode_toggle_now;      // CR0.PE changed this cycle: re-decode next bytes in new mode
wire       uc_ctl_pref;             // Previous-cycle predecode: current uop is BUSOP_PREF
wire       uc_ctl_pref_opr;         // P2i Lab: the current uop is BUSOP_PREF_OPR (restart at CS:OPR_R)
wire       early_redirect;

// CR0.PE bit of the value being written.
// P2i Lab (petog, timing only, both cores, 2026-12-29): the words that write CR0 have three sources, SIGMA (1Eh), MDTMP (1Dh, LOADALL) and ZERO (38h, the reset): two bits of the code tell
// them apart. With uc_wr_cr0 (a register beside the word, below) the question "does PE change" is one gate. Checks: "CR0-WRITE SOURCE INVARIANT" (below) in every such word, "P2I PETOG" in every
// clock. +p2i_petog_break (simulation only, a broken version for them): ZERO counts as SIGMA.
logic petog_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_petog_break")) petog_break_sim = 1'b1;
// synthesis translate_on
wire cr0_wr_bit0 = (uc_source[1] || (petog_break_sim && !uc_source[0])) ? SIGMA[0] : (uc_source[0] && muldiv_result[0]);
assign pe_mode_toggle_now = uc_exec && uc_wr_cr0 && (cr0_wr_bit0 != CR0[0]);
// Hardware breakpoints (DR0-3, DR7; 486 PRM chapter 11). Any Ln/Gn arms them:
// as on a 486, execution then slows so data breakpoints are exact. The fast
// paths are off (every data access goes through the paging submit) and
// boundaries are decided at an idle point (dbg_boundary_point, below). The
// arming follows DR7 at a pipeline flush, which a change of it requests: the
// cycle after the DR7 write restarts the frontend at EIP (from registers only,
// off q_flush's uop-execution cone).
reg        dbg_armed_mode;                 // arming in effect since the last flush
reg        dbg_dr7_written_r;              // DR7 was written last cycle
// P2i Lab (drlate, timing only, 2026-12-22): the six debug registers took the word's value at the end of its clock, over the whole core. One
// register beside the data unit takes it (dr_val_r, whatever the word), and they are written from there a clock later. Whether DR7 arms
// breakpoints is known as early as before (dr_arm_r, and the value on its way). No word reads one of them in the clock behind its write,
// and the comparisons are looked at three idle clocks later. Checks "P2I DRLATE" (simulation: such a read; the registers against the former
// ones). +p2i_drlate_break=N (simulation only, broken versions for them): 1, the arming waits for DR7; 2, DR0-DR3 take the next word's value.
reg [31:0] dr_val_r;
logic      dr7ice_off_sim = 1'b0;               // P2i Lab (dr7ice, below; simulation)
// synthesis translate_off
initial if ($test$plusargs("p2i_dr7ice_off")) dr7ice_off_sim = 1'b1;
// synthesis translate_on
reg        dr6_we_r, dr7_we_r, dr03_we_r;
reg [1:0]  dr03_ix_r;
reg        dr_arm_r;                       // DR7 arms a breakpoint
logic [1:0] drlate_break_sim = 2'd0;
wire       dbg_armed_now = (dr7_we_r && (drlate_break_sim != 2'd1)) ? |dr_val_r[7:0] : dr_arm_r;
`ifdef P2I_CORE_FAST
// P2i Lab (p5): CPUID, WRMSR and MOV CR4 are serialising: what was fetched behind them is fetched again. One of their first words (a
// neutral one) asks for it; the clock behind it restarts the fetch at EIP as a change of the arming does, while the rest of the routine
// runs. +p2i_p5_ser_off (simulation): it does not.
logic      p5_ser_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_p5_ser_off")) p5_ser_off_sim = 1'b1;
// synthesis translate_on
reg        p5_ser_r, dbg_restart_r;
wire       p5_ser_w = reset_n && uc_exec && !p5_ser_off_sim &&
                      ((uc_addr == (UADDR_P5_CPUID | 12'h002)) || (uc_addr == (UADDR_P5_WRMSR | 12'h002)) || (uc_addr == (UADDR_P5_WCR4 | 12'h003)));
always_ff @(posedge clk) begin
    p5_ser_r      <= p5_ser_w;
    dbg_restart_r <= p5_ser_w || (reset_n && uc_exec && (uc_dest == DEST_DR7));
end
wire       dbg_mode_flush = (dbg_dr7_written_r && (dbg_armed_now != dbg_armed_mode)) || p5_ser_r;
`else
wire       dbg_restart_r = dbg_dr7_written_r;
wire       dbg_mode_flush = dbg_dr7_written_r && (dbg_armed_now != dbg_armed_mode);
`endif
always_ff @(posedge clk) begin
    dbg_dr7_written_r <= reset_n && uc_exec && (uc_dest == DEST_DR7);
    dr6_we_r  <= reset_n && uc_exec && (uc_dest == DEST_DR6);
    dr7_we_r  <= reset_n && uc_exec && (uc_dest == DEST_DR7);
    dr_val_r  <= dest_value;
    if (!reset_n)
        dr_arm_r <= 1'b0;
    else if (dr7_we_r)
        dr_arm_r <= |dr_val_r[7:0];
end
// P2i Lab (armreg, timing only, 2026-12-17): the decoded-target cache asks in a flush whether the fast paths are on
// behind it (dtc_ok). That answer stood behind an OR of eight bits of DR7, in front of the queue and of the decode ROMs'
// addresses. Here it comes from registers: the arming of the clock before, and no answer in the one clock in which DR7
// itself is new (it is written there: that flush then decodes its target as any other does). Check "P2I ARMREG"
// (simulation). +p2i_armreg_break=1 (simulation only, a broken version for it): that one clock is left out.
reg        dbg_armed_r;
logic [1:0] armreg_break_sim = 2'd0;
always_ff @(posedge clk)
    dbg_armed_r <= reset_n && dbg_armed_now;
// P2i Lab (stallast, timing only, 2026-12-17): THE STALL CHOOSES LAST. Whether the word in EX has to wait (stall: the data cache's
// state, the x87's store, a refused probe) is the latest answer of the core. It went into uc_exec, from there into the flush and
// the branch's decision, and from these into the issue, each behind the one before. But uc_exec is "this word may run"
// (uc_exec_ns, registers but for a page fault) with no stall, exactly: what uc_exec asks of the memory request is what the stall
// asks. So everything is decided as if nothing stalled, and the stall joins in the last gate of uc_exec, of the flush and of
// the issue; a taken branch (the flags' answer) joins there too. Check "P2I STALLAST" (simulation): in every clock the former
// expressions. +p2i_stallast_break=N (simulation only, broken versions for it): 1, a stale slot word runs; 2, a flush by the word
// does not hold the issue; 3, the first word of a direct POP waits.
logic [1:0] stallast_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_stallast_break=%d", stallast_break_sim)) stallast_break_sim = 2'd0;
// synthesis translate_on
wire                 stall_k;                 // stall (not kept: each reader takes its last gate with it)
// P2i Lab (stallx): its five parts: the memory request and what else holds the word, a store at the cache's own port (data_access.sv), and
// the x87's three
`Z486_KEEP_NODE wire stl_m;
`Z486_KEEP_NODE wire stl_f;
wire           [2:0] x87_stall_p;
`Z486_KEEP_NODE wire uc_exec_ns;              // uc_exec and uc_slot_live, if nothing stalls
wire                 uc_slot_ns;
`Z486_KEEP_NODE wire branch_redirect_ns;      // branch_ustep_redirect, if nothing stalls
wire branch_first;                            // P2i Lab (brsel): a branch's first word is in EX
`Z486_KEEP_NODE wire branch_redirect_be;      // P2i Lab (flushtwo): the same, for the units behind D2 (data_unit.sv)
`Z486_KEEP_NODE wire branch_redirect_pf;      // P2i Lab (pqown): the same, for the fetch unit
// P2i Lab (hubs, timing only, both cores, 2026-12-29): ONE GATE FOR EACH FAR GROUP OF ITS READERS, for what comes late and is read all over the chip. The slowest paths of seven
// compiles went through few gates in its middle and back: the branch's decision (from the data unit to the middle, 2.1 ns, and back to the decoder beside it, 2.1 ns),
// the last-but-one gates of D2's registers, what stops the issue, the stall. The same gate now stands once for each group. The decision: for the registers of D2 and the
// microcode ROM's port B, for the data cache's address, for the fetch unit (pqown), for all others. Check "P2I PQOWN" (below): all are one signal in every clock.
`Z486_KEEP_NODE wire branch_redirect_d2;
`Z486_KEEP_NODE wire branch_redirect_dc;
wire                 early_call_ns;
// P2i Lab (brt1, the Fast core, 2026-12-29): A TAKEN JUMP IN ONE CLOCK. The word of a branch turned the fetch unit in EX, and its target could issue two clocks
// behind it at the soonest. Now the target of a JMP rel, or of a Jcc whose counter is full, is looked up while the branch stands in D1 (by the adders of D2,
// which holds the instruction in front), and the front end turns to it when the branch stands in D2 (bt_turn): the target follows the branch as the next
// instruction in memory does behind a Jcc that does not jump. The branch issues with EIP = the target, ea_reg = the address behind it and the condition
// turned round: a wrong guess is a jump as before, to the address behind it. What is rare (the branch did not issue, a store near the target in this very
// clock, a 16-bit EIP that goes round) blocks the next issue (bt_blk_r) and starts the front end again at CS:EIP (bt_rp_r).
wire                 bt_pokc, bt_pokx, pb_cf_r;                       // P2i Lab (tim25, hardwired_control.sv)
`ifdef P2I_CORE_FAST
reg                  bt_x_r, bt_c_r;
wire                 bt_v_r = bt_x_r || (bt_c_r && !pb_cf_r);          // (tim25)
reg                  bt_i_r, bt_blk_r, bt_rp_r;
`else
wire                 bt_v_r = 1'b0, bt_i_r = 1'b0, bt_blk_r = 1'b0, bt_rp_r = 1'b0;
`endif
wire                 bt_page, bt_near, bt_rdy, bt_h, bt_look, bt_kill, bt_w, d1_bg, d1_bgf, d2_bg;
wire          [13:0] d1_bgd;
wire           [2:0] d1_bgl;
wire          [31:0] bt_t;
logic                brt1_off_sim = 1'b0;
logic                brtw_off_sim = 1'b0;
logic          [2:0] brt1_break_sim = 3'd0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_brt1_off")) brt1_off_sim = 1'b1;
    if ($test$plusargs("p2i_brtw_off")) brtw_off_sim = 1'b1;
    if (!$value$plusargs("p2i_brt1_break=%d", brt1_break_sim)) brt1_break_sim = 3'd0;
end
// synthesis translate_on
wire                 bt_turn    = bt_v_r && !stall_k;
wire                 q_flush_fe = q_flush || bt_turn || bt_rp_r;      // the fetch unit's, D1's and D2's; the units behind D2 do not see the turn           // early_call_redirect, if the word runs
wire                 pe_toggle_ns = uc_wr_cr0 && (cr0_wr_bit0 != CR0[0]);                  // pe_mode_toggle_now, the same (petog)
`Z486_KEEP_NODE wire flush_wd = uc_exec_ns && ((uc_ctl_pref && !uc_pref_suppress_prev && !early_redirected) || early_call_ns ||
                                               pe_toggle_ns);
`Z486_KEEP_NODE wire flush_hs = dbg_mode_flush || ret_redirect;                            // whether the word runs or not
assign q_flush_be = flush_hs || (!stall_k && (flush_wd || (branch_redirect_be && !early_redirected)));      // (flushtwo)
assign q_flush = flush_hs || ret_early || (!stall_k && (flush_wd || (branch_redirect_ns && !early_redirected)));
// synthesis translate_off
always @(posedge clk)                                               // (pqown: prefetch.sv)
    if (reset_n && ({branch_redirect_pf, branch_redirect_d2, branch_redirect_dc} !== {3{branch_redirect_ns}}))
        $fatal(1, "P2I PQOWN MISMATCH: the branch jumps %b, for the fetch unit %b, D2's registers %b, the data cache %b (the word runs %b)", branch_redirect_ns,
               branch_redirect_pf, branch_redirect_d2, branch_redirect_dc, uc_exec_ns);
// synthesis translate_on
// synthesis translate_off
always @(posedge clk)
    if (reset_n && uc_exec && (uc_dest == DEST_CR0) && (dest_value[0] !== cr0_wr_bit0))
        $fatal(1, "CR0-WRITE SOURCE INVARIANT BROKEN: uc_addr=%03x src=%02x dv0=%b fast0=%b",
               uc_addr, uc_source, dest_value[0], cr0_wr_bit0);
// P2i Lab (petog)
wire p2i_pt_old = (uc_dest == DEST_CR0) && (((uc_source == SRC_MDTMP) ? muldiv_result[0] : (uc_source == SRC_SIGMA) ? SIGMA[0] : 1'b0) != CR0[0]);
int  p2i_pt_n = 0;
always @(posedge clk) if (reset_n && uc_exec_ns) begin
    if (pe_toggle_ns !== p2i_pt_old) $fatal(1, "P2I PETOG MISMATCH: word %03x changes PE %b, before %b (source %02x)", uc_addr, pe_toggle_ns, p2i_pt_old, uc_source);
    if (pe_toggle_ns && uc_exec) p2i_pt_n <= p2i_pt_n + 1;
end
final $display("[z486] petog coverage: changes of PE %0d", p2i_pt_n);
// synthesis translate_on

wire        page_fault;             // Page fault (declared fully at paging unit instantiation)
wire        data_page_fault;
logic       dpfirst_off_sim = 1'b0, dpfirst_break_sim = 1'b0;     // P2i Lab (dpfirst, below; simulation)
wire [1:0]  prot_cpl;               // CPL for protection unit (declared fully near protection logic)

// Paging and memory interconnect.
wire        mem_servicing;          // memory request in flight
wire        mem_dly_grace;          // optimistic read: DLY may execute this (lookup) cycle
wire        mem_write_dly_grace;    // posted write in PG_MEM_TLB: next non-bus uop may execute now
wire        mem_write_wait;         // unposted demand write still fault-capable: stall all uops
wire        mem_opt_wait;           // optimistic read missed: stall all uops until fill done
wire        mem_accepted;           // memory request accepted (ready pulse)
wire        mem_complete_now;       // combinational, request completing THIS cycle
wire        mem_read_complete;      // paging-owned demand read data is valid
wire        mem_cross_event;        // P2i Lab: a memory operand crossing a dword boundary (pacer)
wire        xload_cross_event;      // P2i Lab (xload): the same for a crossing direct load (data_access)
wire        xstore_cross_event;     // P2i Lab (xstore): the same for a crossing direct store (data_access)

// Prefetch ↔ paging unit toggle signals
wire        pf_req_toggle;
wire [31:0] pf_linear_addr;
wire        pf_redirect_queued;
wire        pf_ack_toggle;
wire [127:0] pf_rdata;
wire        pf_fault;
wire [2:0]  pf_fault_code;
wire [31:0] pf_fault_addr;
wire        ifetch_page_fault;
wire [2:0]  ifetch_fault_code;
wire [31:0] ifetch_fault_addr;
wire        decoder_fetch_blocked;

// Physical cache channels connect paging, memory arbitration, and x87.
wire        dcache_req_valid;
wire [31:0] dcache_req_phys_addr_raw;
wire [11:0] dcache_req_preread_offset;
wire        dcache_req_preread_priority;
wire        dcache_req_write;
wire [3:0]  dcache_req_be;
wire [31:0] dcache_req_wdata;
wire [31:0] dcache_direct_wdata;
// P2i Lab (stdat, timing only, 2026-12-17): the word's store data go to the request registers as they are, and their bytes are
// placed behind them: the selects (registers only), the byte offset, the size
wire [31:0] mem_wdata;
wire        dcache_wd_live;             // no request of the paging unit's registers: the store's data are mem_wdata
wire        store_wd_own;               // P2i Lab (stnear): data_access -> the L1, the bus
wire [31:0] store_wd_rest;
wire [1:0]  dcache_wd_off;
wire [1:0]  dcache_wd_size;
wire        fast_store_other;           // the direct store port has an RMW's store or a crossing store's second part
wire        fast_store_own;             // P2i Lab (stown): the cache request's address is the direct store port's
wire [31:0] fast_store_phys;
wire [1:0]  fast_store_off;
wire [31:0] x87_req_wdata;
wire [3:0]  x87_req_be;                 // P2i Lab (x87be)
wire        x87_req_data_port, x87_req_write;
wire        dcache_req_is_io;
wire        dcache_req_is_inta;
wire        dcache_req_is_x87;
wire        dcache_req_is_vga_mem;
// P2i Lab (tlbway): the request by its class, what the caches and the bus can take, the registered request's acceptance and end
wire        dcache_req_c, dcache_req_v, dcache_rq_reg_c, dcache_rq_reg_v, dcache_rq_reg_wr, dcache_rq_io, dcache_rq_x87;
wire        dcache_rq_tlb;
wire [31:12] dcache_rq_tlb_frame, dcache_rq_oth_frame;
wire        dcache_rdy_rd, dcache_rdy_wr, dcache_rdy_x, dcache_rdy_xwr, dcache_req_mmio, dcache_rq_reg_acc, dcache_rq_done;
wire        dcache_rq_done_mem;                      // P2i Lab (walkend)
wire        dcache_rq_end_o;                         // P2i Lab (msend)
wire        dcache_req_accepted;
wire        dcache_req_complete;
wire        dcache_read_complete;
wire [31:0] dcache_rdata;
wire        dcache_rd_sink;             // P2i Lab: bus_unit's x87_sink, for paging's OPR_R write-back
wire [31:0] dcache_rdata_normal;        // P2i Lab: bus_unit's normal_rdata, the same
wire        dcache_rd_normal_done;      // P2i Lab (walkrd): its valid, for the page walker
wire        dcache_rd_bus;              // P2i Lab (oprlate): the bus's data, not the data cache's
wire [31:0] dcache_rd_din, dcache_rd_cache;
wire        dcache_vipt_probe_valid;
wire        dcache_vipt_probe_d2;       // P2i Lab (probesel): data_access -> l1_cache
wire [11:0] dcache_vipt_probe_offset;
wire [11:0] dcache_vipt_pra_oth;        // P2i Lab (prad): data_access -> l1_cache
wire        dcache_vipt_pra_ea;
wire [1:0]  dcache_vipt_pra_ld;
wire        dcache_vipt_probe_ready;
wire        dcache_vipt_probe_accepted;
wire        dcache_vipt_probe_direct_accepted;
wire        dcache_vipt_probe_share_cand;     // P2i Lab (pshare)
wire        dcache_vipt_share_eq_q;
wire        dcache_vipt_resolve_valid;
wire [31:0] dcache_vipt_resolve_phys_addr;
wire [31:0] dcache_vipt_resolve_phys_a;    // P2i Lab (tlbsel): the resolve address's sources and select
wire [31:0] dcache_vipt_resolve_phys_b;
wire        dcache_vipt_resolve_sel_a;
wire        dcache_vipt_resolve_hit;
wire        dcache_vipt_hit_core;       // P2i Lab: the L1 hit without resolve_valid (data_access)
wire [31:0] dcache_vipt_resolve_data;
wire [1:0]  dcache_vipt_res_lane, dcache_vipt_res_tb;     // P2i Lab (hvfold, l1_cache.sv): the place of a load's first byte, of its sign
wire [16:0] dcache_vipt_res_ba, dcache_vipt_res_bb;       //   {the sign, the second byte, the first byte}, twice
wire        dcache_vipt_resolve_fill;   // a direct-load miss may fill at once
wire        dcache_vipt_fill_start;
wire        dcache_vipt_miss_retry;    // P2i Lab (fillrp)
reg         fmv_nl_r = 1'b0;           // P2i Lab (nlm): see fmv
wire        dcache_fill_wr_open;       // P2i Lab (sthold)
wire        dcache_vipt_fill_resp_valid;
wire [31:0] dcache_vipt_fill_resp_data;
wire        dcache_fill_now;             // P2i Lab (dinmem): the three parts of dcache_vipt_fill_resp_data but for the memory's data
wire  [3:0] dcache_fill_sq_be;
wire [31:0] dcache_fill_sq_data, dcache_fill_dout_r;
wire        vipt_tlb_hit;
wire [31:0] vipt_tlb_phys_addr;
wire [31:0] vipt_tlb_pfn_addr;           // P2i Lab (tlbsel): the sidecar's PFN address, before the match
wire [31:0] vipt_tlb_linear_q;           // P2i Lab (tlbsel): the sidecar preread's linear address
wire        vipt_tlb_writable;
wire        vipt_tlb_user;
wire        vipt_tlb_dirty;
wire [3:0]  vipt_tlb_raw;                // P2i Lab (xhit): the sidecar entry's {writable, user, dirty, device page}, before the match
wire        vipt_tlb_is_vga_mem;
wire        icache_req_valid;
wire [31:0] icache_req_phys_addr_raw;
wire        icache_req_accepted;
wire        icache_req_complete;
wire        pf_vid, pf_vid_go;         // P2i Lab (vidcode): a line of the video memory was not read; the program needs it
wire [127:0] icache_rdata;
// P2i Lab: the accesses for the 486 board model (bus486) and its waits for the pacer
wire        bm_rd_v, bm_rd2_v, bm_wr_v, bm_code_v, bm_unc_v, bm_unc_wr, bm_unc_io;
wire [27:0] bm_rd_line, bm_rd2_line, bm_code_line;
wire signed [29:0] bm_chg;
wire signed [29:0] pace_debt;
wire signed [29:0] pace_pay;

wire        x87_req_selected;
wire        x87_req_accepted;
wire        x87_req_complete;
wire        x87_read_complete;
wire [31:0] x87_rdata;
wire        x87_busy_n;
wire        x87_quiet;                 // P2i Lab (wait1): x87_unit's umx_free
wire        x87_pereq;
wire        x87_error_n;
wire        x87_direct_active;
wire        x87_direct_taken;          // the issued x87 overlay went direct
wire        x87_direct_reg_taken;      // ...as a register form
wire        x87_reg_go;                // P2i Lab (x87sl): ...and it is over in this cycle
wire        x87_mem_go;                // P2i Lab (x87sl): the direct m32 form in execution is over in this cycle
wire        x87_reg_dq;                // P2i Lab (xrr): the register form's command goes into x87_control's queue now
wire        x87_reg_iss;               // P2i Lab (rgiss): the register form in D2 gives its command if it issues now
wire        x87sl_reg;                 // P2i Lab (x87sl): a one-word x87 register overlay issues (Fast setting)
wire        x87sl_mem;                 // P2i Lab (x87sl): a direct m32 load or arithmetic form issues (Fast setting)
wire        x87_store_opr_commit;      // the x87 m32 store result arrived for OPR_R
wire [31:0] x87_store_opr_data;
wire        x87_store_hold;            // the store word waits for the x87 result
wire        x87_st4_void;              // P2i Lab (st4): the bus operation of a short store's word is void in this cycle
wire        x87_st4_fwd;               // ...its write takes the x87's double word (x87_st4_data) ahead of OPR_R
wire        x87_st8_split;             // P2i Lab (st8): B41 of an m64 store whose check does not stand for its eight bytes
wire [31:0] x87_st4_data;
wire        x87_direct_mem_req;
wire        x87_iss_req;               // P2i Lab (xrd1): an x87 m32 load may read its operand at its issue,
wire        x87_iss_taken;             // ...the data unit's probe of it went,
wire        x87_direct_chk;            // ...and its segment check, in the cycle after
wire        x87_direct_wide;           // P2i Lab (m64x): ...the first read of an m64 load at B38, both dwords
wire        ucrd_x87w_hit;             // P2i Lab (m64x): both dwords read (the high one on the resolve data)
wire [31:0] ucrd_x87w_lo;              // P2i Lab (m64x): ...the low one
wire        ucrd_x87_fill;             // P2i Lab (x87fill): an x87 read's missing dword comes from its fill
wire        x87_iss_fill;              // P2i Lab (x87fill): the read at the issue waits for its fill
wire        x87_iss_wide;              // P2i Lab (m64y): an m64 load reads its low dword at its issue,
wire        x87_iss_xgo;               // ...it hit and the high one is being read,
wire        x87_wide_fast;             // ...and the two probes of such a read overlap (full speed)
wire        x87_m16_commit;            // P2i Lab (fint): an m16 integer form's command word (it records the pointers)
wire        x87_m64x_split;            // P2i Lab (m64x): the low dword came alone: B38 goes to 9F8

// Microcode and macro-instruction lifecycle interconnect.
// After a jump, the next micro-op still executes (delay slot) before jump takes effect.
wire [11:0] uaddr_next;             // Next address, launched early to the ucode ROM
wire [11:0] uaddr;                  // Address being fetched in the current ucode pipeline
wire [11:0] uc_addr_mem_r;          // Address aligned with the ROM q_mem stage
wire [50:0] uc;                     // Current microcode word + pre-computed bits (50:37)
wire [50:0] uc_next;
wire [50:0] uc_next_a;              // P2i Lab: port A's word (uc_next = pb_slot ? uc_next_b : uc_next_a)
wire [50:0] uc_next_b;              // P2i Lab: port B's word
wire [5:0]  uc_buscode;             // Bus operation code from microcode
wire [5:0]  uc_alu_src;             // ALU source / micro-jump offset field
wire [6:0]  uc_aluop;               // ALU operation / microcode jump condition
wire [2:0]  uc_opcode;              // RNI/RPT operation field
wire        uc_is_rni;
wire        alu_update_flags;
wire        uc_bus_or_dly;
wire        uc_is_mem_busop;
wire        uc_is_write;
wire        uc_is_check_write;
wire        uc_probe_byte;             // one-byte operand probe (bus 08 or 0C)
wire        uc_check_read;             // ...for reading (0C)
wire        uc_is_word_op;
wire        uc_is_dword_op;
wire        uc_jpereq_fwd;
wire        uc_p_io_rd;
wire        uc_p_io_wr;
wire        uc_p_iack;
wire        uc_p_pure_dly;
wire        uc_p_rpt;
wire        uc_p_wio;
wire [11:0] prot_jump_addr;         // Protection-unit microcode redirect
`Z486_KEEP_NODE wire gp_fault_trigger;  // Segmentation/protection #GP request (kept: P2i Lab, limlast)
wire        div_overflow;           // Data Unit divide exception request
wire        div_overflow_ns;        // P2i Lab (seqtgt): the same if the word runs

wire seq_advance;
seq_redirect_t seq_fault_redirect;
seq_redirect_t seq_boundary_redirect;
seq_redirect_t seq_boundary_nost;        // P2i Lab (bndlast): as if nothing stalled
seq_condition_t seq_conditions;

// Instruction lifecycle: D2 start -> issue into EX -> first EX -> RNI -> delay slot.
wire       i_issue;                 // D2 transfers one instruction into EX
reg        i_first;                 // First ucode execution cycle after issue
reg        i_code_limit_r;          // The issued instruction ends beyond the CS limit
// P2i Lab (firstq, timing only, both cores, 2026-12-24): THE FIRST CLOCK, WHERE IT COUNTS WITH ANOTHER FLAG. i_first has 76 readers and stood far from two of
// them (1.7 ns): the x87's command, which does not go when its instruction ends beyond the code segment's limit (behind it the x87's hold, its
// successor's right to the slot, the issue, D2's registers and the ROM's clock), and the word of a direct POP, which runs beside its load. Each product
// is a register of its own, loaded as i_first and with the other flag's rules. Check "P2I FIRSTQ". +p2i_firstq_break=N (simulation only, broken
// versions for it): 1, the first is lost when the word waits; 2, the second one stays behind the first word.
`Z486_KEEP reg i1_lim_r = 1'b0;     // i_first && i_code_limit_r
`Z486_KEEP reg i1_pop_r = 1'b0;     // i_first && pop_direct_r
logic [1:0] firstq_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_firstq_break=%d", firstq_break_sim)) firstq_break_sim = 2'd0;
// synthesis translate_on
// synthesis translate_off
reg        p2i_climx_ref = 1'b0;    // P2i Lab (climx): loaded with the issue only, as it was
// synthesis translate_on
wire       issue_code_limit;        // ...as seen in D2, at its issue
wire [31:0] issue_start;            // Offset of the first byte of the instruction in D2
wire       i_rni_raw;               // Raw RNI decode from the resident ROM word
wire       i_rni = i_rni_raw && !rmw_fallback_delay_r;
wire       i_rni_nk_raw;                     // P2i Lab (rniesp): i_rni_raw without the x87's rni_kill
wire       i_rni_own;                        // P2i Lab (rnidk): the resident word's own RNI, without it
reg [11:0] i_fb_entry_r;                     // P2i Lab (uctgt): the routine that the instruction's recipe falls back to
wire       i_rni_delay;             // RNI delay slot - RNI has been executed. this is last instruction cycle
wire       i_rni_delay_ea;          // Physically local copy for EA forwarding

// Interrupt-controller outputs used by D2 admission and execution boundaries.
wire       intr_pending;
wire       nmi_request_active;
wire       interrupt_pending;
wire       inhibit_interrupts;
wire tf_active_r;
wire tf_trap_suppress_r;

// Fault requests cross the address, data, D2, and sequencer boundaries.
`Z486_KEEP_NODE wire any_fault_issue;                                              // (limlast)
wire       any_fault;
reg        any_fault_r;

wire       d2_ready;                // D2 may transfer its instruction to EX
wire       d2_push;                 // Decoder completed the resident D2 payload
reg        d2_ea_split_done_r;      // D2a captured base + scaled index
`Z486_KEEP reg d2_split_use_r;     // P2i Lab (spluse): a copy for the address alone (see d2_split_use)
wire       d2_ea_split_wait;        // Three-term EA needs its D2a cycle
wire       d2_ea_split_conflict;    // Its base/index is written on this edge
wire       spl_dd, spl_du;          // P2i Lab (splfold): the next value of the two registers above
reg        throttle_parked_r;       // predecessor retired; successor D2 waits for rate debt
wire [11:0] issue_entry;            // Entry of the instruction issuing now
wire        pb_load;                // Skeleton loads: ROM port B reads its entry
wire        pb_load_ns;             // P2i Lab (pbok): the same if D2 issues
wire        pb_dead_ok;             // P2i Lab (sgsup): a dead slot that D2's instruction has the right to take
wire        iss_sup;                //   this clock belongs to D2's instruction, whether it issues or not
wire [11:0] pb_load_entry;
wire [11:0] pb_load_entry_h;            // P2i Lab (romhalf)
wire        pb_ce;                  // P2i Lab (dtc): D2's registers load, from D1 (pb_load) or (the Fast core) at a flush
wire        dtc_take;               // P2i Lab (dtc): this flush puts a decoded instruction into D2 (decoder.sv)
`ifdef P2I_CORE_FAST
wire [8:0]  dtc_ra;                 // P2i Lab (dtc): between the prefetch's target lines and the decoder's decoded targets
wire        dtc_rel;
wire [11:0] dtc_t;
wire        dtc_hit;
wire        dtc_clr;
wire [7:0]  dtc_clr_i;
wire        dtc_sel;
wire        dtc_sel_f;                   // P2i Lab (dtcmode): the fetch unit's
wire [2:0]  dtc_sel_p;                   // P2i Lab (dtpar): its three parts
// synthesis translate_off
// P2i Lab (dtcmode): the decoder's two registers that it compares with are up to date in the flush of every branch that owns a request, its line kept or not
// (the coverage line: the smallest number of clocks between a clock in which they were not and such a flush; 3 in p2i_dtcmode, which goes straight from each
// kind of change to a branch, 5 or more in the other programs). +p2i_dtcmode_break=2: the check sees them as they were 16 clocks before.
logic        p2i_dtl_brk = 1'b0;
initial if ($test$plusargs("p2i_dtcmode_break=2")) p2i_dtl_brk = 1'b1;
logic [31:0] p2i_dtl_h = 32'd0;          // the two registers in the 16 clocks before
wire  [1:0]  p2i_dtl_q = p2i_dtl_brk ? p2i_dtl_h[31:30] : {decoder_inst.code32_r, decoder_native_pe_r};
wire         p2i_dtl_x = p2i_dtl_q !== {D, pe && !vm};
longint      p2i_dtl_c = 1000000, p2i_dtl_m = 1000000, p2i_dtl_n = 0;
always @(posedge clk) if (reset_n) begin
    p2i_dtl_h <= {p2i_dtl_h[29:0], decoder_inst.code32_r, decoder_native_pe_r};
    p2i_dtl_c <= p2i_dtl_x ? 0 : p2i_dtl_c + 1;
    if (q_flush_fe && prefetch_inst.tl_own) begin
        if (p2i_dtl_x)
            $fatal(1, "P2I DTCMODE MISMATCH: the flush of a branch that owns a request, the decoder's copies of CS.D and PE (not VM) are %b, the mode is %b",
                   p2i_dtl_q, {D, pe && !vm});
        p2i_dtl_n <= p2i_dtl_n + 1;
        if (p2i_dtl_c < p2i_dtl_m) p2i_dtl_m <= p2i_dtl_c;
    end
end
final $display("[z486] dtcmode coverage: flushes of a branch that owns a request %0d, clocks between an old copy of the mode and one of them at least %0d",
               p2i_dtl_n, p2i_dtl_m);
// synthesis translate_on
wire [4:0]  dtc_end;
wire        dtx_x, dtx_kw, dtx_two;     // P2i Lab (dtx)
dec_entry_t dtc_entry;
`endif
wire        pb_valid;               // Port B holds the skeleton's first word
wire        pb_issue;               // Skeleton may issue into a dead RNI slot
wire        pb_slot;                // Port B supplies the next executing word
wire uc_active;  // Tracks when instruction execution has begun
wire fault_suppress_delay_slot;  // Fault handling: suppress delay slot after fault triggers
wire interrupt_entry;  // Interrupt handler is being entered
reg        stack_init_pending;      // Cycle after i_issue for a stack operation
wire       prot_test_inflight;      // Protection test is waiting for a result
wire [31:0] COUNTR;                 // Data Unit counter register
wire [8:0]  uc_ind_ctrl;
wire        lbas_dr_k;               // P2i Lab (lbdrs, below): the word reads DR0-DR3 or TR6-TR7 back into IND
// IRF index 0x70-0x77 (SELECT_DR_TR): DR0-3/TR6-7, never a GPR.
wire        irf_is_dr = COUNTR[6:3] == 4'b1110;
// P2i Lab (lbdrs, timing only, both cores, 2026-12-29): THE READBACK'S CHOICE FROM THE PREDECODED WORD. MOV r32,DRn reads "-1 -> IRF" with LBAS: seven bits of the word's destination, compared far
// from the address unit, chose all 32 bits of IND at its last gates. The destination IRF has the free class 7 of the address unit's own controls (ucode_rom.sv ind_ctrl_predecode, registered beside
// the word). The same in every clock: check "P2I LBDRS". +p2i_lbdrs_break (simulation only, a broken version for it): the class is not asked (SGDT, SIDT behind MOV r32,DRn: COUNTR is stale).
logic lbdrs_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_lbdrs_break")) lbdrs_break_sim = 1'b1;
// synthesis translate_on
always_ff @(posedge clk) begin                                        // P2i Lab (drlate, above): the word writes DR0-DR3
    dr03_we_r <= reset_n && uc_exec && (uc_dest == DEST_IRF) && irf_is_dr && !COUNTR[2] && (uc_buscode == BUSOP_SBAS);
    dr03_ix_r <= COUNTR[1:0];
end

// Hardwired common-instruction control: recipes of one to three uSteps.
recipe_state_t recipe_state;               // Current hardwired recipe state
recipe_pending_write_t recipe_mem_write;   // Deferred load commit
recipe_pending_write_t recipe_shift_write; // Deferred shift commit
wire        recipe_shift_esp;              // P2i Lab (shcesp): ...of the stack pointer
wire [31:0] recipe_shift_data;              // Deferred shift result
wire       recipe_slot_stale;               // Reclaimed RNI slot is stale
// Fast-path switch (Dev menu). Off runs every instruction through the 386
// microcode: each fast path checks hardwired_off at one eligibility point. A
// new request takes effect only on a pipeline flush, which discards D2's
// decisions, so no instruction sees both settings.
logic      fast_off_sim = 1'b0;           // simulation plusargs below
logic      ldf_off_sim = 1'b0;            // +p2i_ldf_off: the 386's descriptor load (always writes Accessed)
logic      ldf_w_off_sim = 1'b0;          // +p2i_ldf_w_off: only the shortcut of DS, ES, FS, GS loads
logic      ldf_far_off_sim = 1'b0;        // +p2i_ldf_far_off: far JMP, CALL, RETF keep the shortcut (2)
logic      call16_off_sim = 1'b0;         // +p2i_call16_off: a 16-bit CALL rel keeps its microcode flush
logic      ts_race_off_sim = 1'b0;        // +p2i_ts_race_off: the direct x87 paths read CR0 alone (x87_cr0_ok)
logic      regform_off_sim = 1'b0;        // +p2i_regform_off: (Fast) the D2 hold reads a register form's r/m as an EA
// Caches off takes effect per request: a disabled L1 still patches store hits,
// so it stays coherent and can come back on at any time.
logic      cache_off_sim = 1'b0;
// The x87 switch is taken at reset only: removing the FPU under a running
// program would only lose its state. A build without the FPU behaves as the
// switch does (a 486SX: ESC instructions do nothing, FNSTSW stores nothing).
logic      x87_off_sim = 1'b0;
logic      pace_x87_native = 1'b0;   // simulation: +pace_x87_native (the pacer section)
reg        x87_off;
assign x87_ferr = !x87_off && !x87_error_n;
always_ff @(posedge clk)
    if (!reset_n)
        x87_off <= x87_off_req || x87_off_sim || !ENABLE_X87;
reg        hardwired_off;
reg        fast_off_r;                     // P2i Lab (armreg): the request, a clock old
always_ff @(posedge clk)
    fast_off_r <= fast_off_req || fast_off_sim;
logic      thr1_off_sim = 1'b0;           // +p2i_thr1_off (simulation): the guessed jumps in the slow speeds too
// synthesis translate_off
initial if ($test$plusargs("p2i_thr1_off")) thr1_off_sim = 1'b1;
// synthesis translate_on
reg        bg_off_r;                       // P2i Lab (thr1): a guessed jump gains nothing in the slow speeds, where the next instruction is held back after each one
always_ff @(posedge clk)
    if (!reset_n || q_flush_be) begin
        hardwired_off <= (reset_n ? fast_off_r : (fast_off_req || fast_off_sim)) || dbg_armed_now;
        dbg_armed_mode <= reset_n && dbg_armed_now;
    end
wire       dtc_ok_w = !fast_off_r && !dbg_armed_r && (!dbg_restart_r || (armreg_break_sim == 2'd1));   // P2i Lab (p5): dbg_dr7_written_r

// synthesis translate_off
// +z486_fast_off starts with the fast paths off; +z486_fast_toggle=N flips the
// request at random, about once every N cycles. +z486_cache_off and
// +z486_cache_toggle=N do the same for the L1 caches.
integer fast_toggle_period = 0;
integer cache_toggle_period = 0;
initial if (!$value$plusargs("p2i_armreg_break=%d", armreg_break_sim)) armreg_break_sim = 2'd0;
always @(posedge clk)
    if (reset_n && dtc_ok_w && (fast_off_r || dbg_armed_now))
        $fatal(1, "P2I ARMREG MISMATCH: the fast paths said to be on, request %b DR7 %h", fast_off_r, DR7);
initial begin
    if ($test$plusargs("z486_hardwired_off") || $test$plusargs("z486_fast_off"))
        fast_off_sim = 1'b1;
    if ($test$plusargs("z486_cache_off"))
        cache_off_sim = 1'b1;
    if ($test$plusargs("p2i_ldf_off"))
        ldf_off_sim = 1'b1;
    if ($test$plusargs("p2i_ldf_w_off"))
        ldf_w_off_sim = 1'b1;
    if ($test$plusargs("p2i_ldf_far_off"))
        ldf_far_off_sim = 1'b1;
    if ($test$plusargs("p2i_call16_off"))
        call16_off_sim = 1'b1;
    if ($test$plusargs("p2i_ts_race_off"))
        ts_race_off_sim = 1'b1;
    if ($test$plusargs("p2i_regform_off"))
        regform_off_sim = 1'b1;
    if ($test$plusargs("z486_x87_off"))
        x87_off_sim = 1'b1;
    void'($value$plusargs("z486_fast_toggle=%d", fast_toggle_period));
    void'($value$plusargs("z486_cache_toggle=%d", cache_toggle_period));
end
always @(posedge clk) begin
    if (fast_toggle_period > 0 && ($urandom % fast_toggle_period) == 0)
        fast_off_sim <= !fast_off_sim;
    if (cache_toggle_period > 0 && ($urandom % cache_toggle_period) == 0)
        cache_off_sim <= !cache_off_sim;
end
// synthesis translate_on
wire       recipe_rni;                       // Current uStep contains RNI
wire       recipe_rni_nk;                    // P2i Lab (mwnk): the same without the x87's veto
wire       branch_ustep_redirect;     // bounded branch uStep redirects frontend
wire       branch_ustep_rni;          // synthetic RNI, independent of execution stall
wire       branch_ustep_exec;         // execute bounded branch uStep this cycle
wire       loop_go;                   // P2i Lab (loop1): the LOOP / JCXZ in D2 jumps
recipe_meta_t d2_recipe;             // D2 instruction's generated recipe class
wire       x87_direct_candidate;              // D2 entry is the direct x87 overlay
wire       flags_backup_active;     // Set at i_issue/FLGSBA, cleared on interrupt_entry - guards FLAGSB writes
wire       d2_hardwired;             // D2 entry is a bounded hardwired recipe
wire       jcc_fold_active;            // not-taken Jcc occupies reclaimed slot
// These nets feed module ports before their generating logic appears below.
// Declare them here so XSim cannot create disconnected implicit one-bit nets.
wire [31:0] spec_target_lin;
// P2i Lab (study 7, fe7-spec3): the operands of the prefetch's line compares (registers except
// spec_cmp_disp); spec_target_lin = CS_base + (ret ? rsb : (d32 ? el + disp : (el + disp)[15:0]))
wire [31:0] spec_cmp_cs, spec_cmp_el, spec_cmp_disp, spec_cmp_rsb;
wire        spec_cmp_d32, spec_cmp_ret;
wire        pf_spec_req;
reg         pf_spec_owner_r;
wire        pf_spec_store;
wire [31:0] pf_spec_store_linear;
wire        pf_spec_global_kill;
wire        invlpg_active;             // P2i Lab (spkill): an INVLPG's word runs (assigned further down)
wire        spec_owner_release;        // (tline) declared here for the prefetch's ports (assigned for both cores)
wire        paging_store_now;
`ifdef P2I_CORE_FAST
wire        pf_tl_rd;                  // P2i Lab (tline): a branch in D2 reads the target lines
wire        pf_tl_kill_all;            //   every target line ends (prefetch.sv "TARGET LINES")
wire        paging_walk_wr;            //   the page walker writes a table entry
wire [7:0]  pf_bjh_ridx;               // P2i Lab (bjh): the D1 cursor's linear bits 9:2 (prefetch.sv; bjh2)
wire [10:0] dec_skel_bjh;              //   the D2 Jcc's {index, counter} as read in D1 (decoder.sv)
wire        d2_bjh_nt;                 //   the D2 instruction is a Jcc predicted not taken
`else
wire        d2_bjh_nt = 1'b0;
`endif
wire        prot_redirect_prev;
wire        prot_redirect_prev_bus;     // P2i Lab (fptr): ...and its delay slot loses its bus operation
wire        prot_redirect_taken;

// Empty D2 may launch directly from D1. Otherwise the resident D2 skeleton
// supplies a registered entry address when the current instruction ends.
wire       d1_issue_direct;
dec_entry_t d1_issue_entry;
wire [7:0]  d1_modrm_raw;            // P2i Lab (tim23)
wire [7:0]  pb_next_modrm;           //   the same for the instruction entering D2 from D1 or from the decoded targets
wire [7:0]  d1_op_raw, pb_next_op;   // P2i Lab (tim24): the same for its opcode
wire        d1_0f_raw, pb_next_0f;
// Every D2 instruction issues its first word from ROM port B.
wire       pb_issue_b23 = pb_valid && (i_rni_delay || ~uc_active) &&
                          ~halted && !q_flush && !fault_suppress_delay_slot &&
                          !interrupt_entry && !any_fault_issue;

// D2 -> EX readiness.
wire       ss_hold_r, uc_flt_entry, uc_flt_r;            // P2i Lab (evfix, event_control.sv)
logic [12:0] evfix_off_sim = 13'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_evfix_off=%h", evfix_off_sim)) evfix_off_sim = 13'd0;
// synthesis translate_on
wire       tf_trap_pending = tf_active_r && !tf_trap_suppress_r;
// Armed breakpoints move the boundary to an idle point three cycles after the
// last word (dbg_idle_r), when EIP is final and every data access of the
// instruction has been compared; nothing issues before it.
reg  [1:0] dbg_idle_r;                       // idle cycles since the last word (saturating)
wire       dbg_data_trap;                    // enabled data breakpoint hit by the last instruction
wire       dbg_exec_fault;                   // enabled instruction breakpoint at EIP, RF clear
wire       dbg_boundary_point = dbg_armed_mode && !uc_active && (dbg_idle_r == 2'd3) &&
                                !stall && !page_fault;
wire       boundary_point = dbg_armed_mode ? dbg_boundary_point
                                           : (i_rni_delay && !stall && !page_fault);
wire       boundary_nost = (dbg_armed_mode ? (!uc_active && (dbg_idle_r == 2'd3)) : i_rni_delay) && !page_fault;   // P2i Lab (bndlast)
wire       interrupt_deliverable = tf_trap_pending || dbg_data_trap || dbg_exec_fault ||
                                   nmi_request_active ||
                                   (intr_pending && EFLAGS[9] && !inhibit_interrupts);
wire       interrupt_at_boundary = i_rni_delay && interrupt_deliverable && !single_step;
wire       dbg_issue_ok = !dbg_armed_mode ||
                          (!uc_active && (dbg_idle_r == 2'd3) && !interrupt_deliverable);

// Fixed-clock CPU throttle.
wire        throttle_hold;
wire        throttle_release_ready;
wire        throttle_full;
always_ff @(posedge clk) bg_off_r <= !reset_n || hardwired_off || (!throttle_full && !thr1_off_sim);      // P2i Lab (thr1)
// The throttle never splits a load/POP commit or a hardwired PUSH from its delay slot. (PUSH m's two words, 083 and 084, stay together where the core is parked: only in
// a clock in which the slot runs.)
wire        throttle_atomic_chain = recipe_state.hardwired && uc_active && i_rni &&
    ((recipe_state.commit_sel == RECIPE_COMMIT_MEM) ||
     ((recipe_state.commit_sel == RECIPE_COMMIT_ESP) && recipe_state.slot_has_work));
// D2 launch overlaps the predecessor's last cycle or the final repayment cycle.
wire        throttle_release_cycle = throttle_parked_r && throttle_release_ready;

// An instruction occupies D2 exactly when ROM port B holds its first word.
wire       d2_resident = pb_valid;
// A trap, NMI or interrupt taken at this boundary cancels the D2 issue.
wire       boundary_take = boundary_point &&
    (((tf_trap_pending || dbg_data_trap || dbg_exec_fault) && !single_step) ||
     (nmi_request_active && !single_step) ||
     (intr_pending && EFLAGS[9] && !single_step && !inhibit_interrupts));
wire       d2_payload_ready = d2_push && !d2_ea_split_wait;
wire       d2_ready_base = d2_payload_ready && !stall &&
                      (!throttle_hold || throttle_atomic_chain ||
                       throttle_release_cycle) && !any_fault_issue &&
                      !(i_rni && tf_trap_pending && !single_step) &&
                      !interrupt_at_boundary && !q_flush && !bt_blk_r && dbg_issue_ok &&
                      !d2_vipt_ea_hazard;
// P2i Lab (rmw1, data_access.sv): WHAT ISSUES BEHIND A READ-MODIFY-WRITE THAT IS A DIRECT LOAD. In the clock of its operand (its token in EX, vipt_load_ex_r.st), only if that has hit:
// a plain direct load (not a POP, a RET, an x87 load, nor another read-modify-write: rmw1_ngl) or an instruction that works in registers alone (d2_cls.st_ok; its word runs in the
// clock of the calculation, so it neither reads nor waits for the flags: d2_alu_slot_ok). In the clock of its end (rmw1_wb: that word runs beside the store) the same (rmw1_oko), and a jump that does
// not go to the changed line: one that stood in D2 a clock before (rmw1_j_r), or a guessed one (bt_v_r; its target is compared in this clock: rmw1_btn). All else waits for the store's clock.
wire       rmw1_ngl = d2_cls.x87m || d2_cls.y0_stk || d2_cls.st;
// P2i Lab (rmw2b, data_access.sv): in the clock of its end another one too, unless it has the same address fields (rmwf_eq, a clock before: it stood in D2 then): that one would read again
wire       rmwf_eq;
reg        rmw2b_eq_r;
logic      rmw2b_off_sim = 1'b0;
logic [2:0] rmw2b_break2_sim = 3'd0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_rmw2b_off")) rmw2b_off_sim = 1'b1;
    if (!$value$plusargs("p2i_rmw2b_break=%d", rmw2b_break2_sim)) rmw2b_break2_sim = 3'd0;
end
// synthesis translate_on
wire       rmw1_ngc = d2_cls.x87m || d2_cls.y0_stk || (d2_cls.st && ((rmw2b_eq_r && (rmw2b_break2_sim != 3'd5)) || rmw2b_off_sim));
reg        rmw1_j_r;
logic [3:0] rmw1_break2_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_rmw1_break=%d", rmw1_break2_sim)) rmw1_break2_sim = 4'd0;
// synthesis translate_on
wire       rmw1_oko = d2_cls.st_ok || rmw1_j_r || bt_v_r;
wire       rmw1_hold = rmw1_wb && (d2_vipt_candidate ? rmw1_ngc : !rmw1_oko);
assign     d2_ready = d2_ready_base && !rmw1_hold &&
                      !vipt_load_replay_r.valid && !vipt_load_slow_busy &&
                      (!d2_vipt_candidate || d2_vipt_load) &&
                      (!d2_vipt_rmw_candidate || d2_vipt_rmw) &&
                      (!vipt_load_ex_r.valid || d2_vipt_pipe_ready ||
                       d2_plain_load_overlap_ready);
// New VIPT loads: occupancy check on registered older-token state only.
// P2i Lab (d2pre, timing only, 2026-12-17): the same decision as two cases side by side, a direct load in D2 or something else,
// and which of them it is last. d2_ready above remains for the check below.
wire       i_issue_reference = (pb_issue_b23 || pb_issue) && d2_ready;
`Z486_KEEP_NODE wire d2_slot_cand = d2_load_ok && (!vipt_load_ex_r.valid || vipt_load_ex_probed_r);       // (dl) the microcode's slot, without the hit
// P2i Lab (dl): D2 holds an x87 m32 form that goes as a direct load if it issues; one issued in the clock before (its limit check)
wire       d2_dl = d2_cand_sx0 && d2_cls.x87m;
logic [2:0] dl_break_sim = 3'd0;                         // (data_access.sv)
// synthesis translate_off
initial if (!$value$plusargs("p2i_dl_break=%d", dl_break_sim)) dl_break_sim = 3'd0;
// synthesis translate_on
reg        dl_live_r;
reg        st_live_r;                  // P2i Lab (stlim): the token of a one-clock read-modify-write is in its first clock in EX: its word is no memory word, its address is checked all the same
logic      stlim_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_stlim_off")) stlim_off_sim = 1'b1;
// synthesis translate_on
`ifdef P2I_CORE_FAST
always_ff @(posedge clk) st_live_r <= reset_n && vipt_issue_load && d2_cls.st && !stlim_off_sim;
`else
assign st_live_r = 1'b0;
`endif
always_ff @(posedge clk)
    dl_live_r <= reset_n && vipt_issue_load && d2_cls.x87m && (dl_break_sim != 3'd6);
// synthesis translate_off
always @(posedge clk)
    if (reset_n && uc_exec && i_first && recipe_state.hardwired && (i.ucode_action == RECIPE_ACTION_X87_OVERLAY))
        $fatal(1, "P2I DL MISMATCH: a microcode word of an x87 form that went as a direct load ran (word %03x)", uc_addr);
// synthesis translate_on
// (stallast) decided as if nothing stalled; the stall, a fault and a taken branch last
// P2i Lab (rnidk, timing only, 2026-12-18): an RNI that an x87 word voids (rni_kill: it falls back) ends nothing, and no
// instruction issues in that clock: here it may count as an end.
wire       i_rni_iss = i_rni_nk_raw && !rmw_fallback_delay_r;
wire       iss_atomic = recipe_state.hardwired && uc_active && i_rni_iss &&
    ((recipe_state.commit_sel == RECIPE_COMMIT_MEM) || ((recipe_state.commit_sel == RECIPE_COMMIT_ESP) && recipe_state.slot_has_work));
// P2i Lab (issfold, timing only, both cores, 2026-12-24): THE ADDRESS'S WAIT BEHIND THE DECISION. An instruction waits in D2 while a register of
// its address is the destination of a load under way (iss_hz: eight registers against three loads), or while the first two terms of a
// three-term address are added up (iss_sw: one of its registers is being written). Both are late, and went through the clock's own
// conditions, then through the choice between a load and anything else and between the two places of an issue, once more through the dead slot's rule: five
// gates in front of the issue's last one, for every register that the issue loads. Now three answers stand side by side: the clock allows an issue (iss_go0),
// the instruction may go in it (iss_xn, iss_xh, iss_xt: no load in EX, one that hits, a branch that jumps), and the address does not wait; they meet in
// the gate before the last. The dead slot's rule (pb_issue_nw) comes without what the issue asks by itself: the hazard, D2's bytes, the
// loads on their way and the L1's port (d2_load_ok, iss_obr); what stays of it: an early load (d2_cls.early_load) does not go beside a load
// in EX, a read-modify-write not beside another's store. Check "VIPT ISSUE READY" below, as before. +p2i_issfold_break=N (simulation only,
// broken versions for it): 1, the hazard is not asked; 2, the wait of a three-term address is not; 3, an early load goes beside another.
logic [1:0] issfold_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_issfold_break=%d", issfold_break_sim)) issfold_break_sim = 2'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire iss_go0 = d2_push && (!throttle_hold || iss_atomic || throttle_release_cycle) &&
                               !(i_rni_iss && tf_trap_pending && !single_step) && !interrupt_at_boundary && dbg_issue_ok &&
                               !flush_hs && !ret_early && !bt_blk_r && (!flush_wd || (stallast_break_sim == 2'd2));
`Z486_KEEP_NODE wire iss_hz  = d2_ea_hazard_iss && (issfold_break_sim != 2'd1);
`Z486_KEEP_NODE wire iss_sw  = d2_ea_split_wait && (issfold_break_sim != 2'd2);
wire       iss_b23 = pb_valid && (i_rni_delay || ~uc_active) && ~halted && !fault_suppress_delay_slot && !interrupt_entry;
wire       pb_issue_ns;                                                  // (hardwired_control.sv) a dead slot's issue
// P2i Lab (issel, timing only, 2026-12-20): whether D2 holds a direct load waits, for the forms that use the stack, for the compare of
// the stack pointer with the segment's limit (ss16_room_esp), and stood six gates in front of the issue: the two decisions (a load's,
// any other instruction's) are made side by side and that question chooses last. Check "VIPT ISSUE READY" below, as before.
// +p2i_issel_break (simulation only, a broken version for it): the stack's room is not asked.
logic      issel_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_issel_break")) issel_break_sim = 1'b1;
// synthesis translate_on
wire       pb_issue_nw;                                                  // (hardwired_control.sv) pb_issue_ns without pb_load_ready and d2_push
wire       pb_lr_cand, pb_lr_none;                                       // (below) pb_load_ready in the two cases
wire       pb_sto_r;                                                     // P2i Lab (rmwh, hardwired_control.sv): D2's right to a dead slot is a direct load's alone
wire       iss_pbn;                                                      // (below, issfold) a dead slot's issue, but for what the issue asks by itself
// P2i Lab (ishit, timing only, 2026-12-20): the L1's answer for the load in EX (the tags' compares) went through four gates to the issue
// (what may issue beside that load, the two decisions, the choice between them), and on to every register that the issue loads. Both
// decisions are now split into what holds without a hit (iss_n: no load in EX, or an integer load behind a probed token) and what holds
// with one (iss_h), and the answer joins in the last gate. Beside a branch that jumps no load is in EX (the instruction that issued in
// the clock before is the branch itself): iss_tk asks only that. Check "VIPT ISSUE READY" below, as before. +p2i_ishit_break=N (simulation
// only, broken versions for it): 1, the hit is not asked; 2, only the L1's answer counts, not the page's.
logic [1:0] ishit_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_ishit_break=%d", ishit_break_sim)) ishit_break_sim = 2'd0;
// synthesis translate_on
wire       iss_sl = iss_b23 || iss_pbn;                                                                        // (issfold) one of the two places
wire       iss_se = iss_b23 || (iss_pbn && (!d2_cls.early_load || (issfold_break_sim == 2'd3)));               //   beside a load in EX
wire       iss_sln = iss_b23 || (iss_pbn && !pb_sto_r);                                                        // P2i Lab (rmwh, hardwired_control.sv): for anything but a direct load
wire       iss_sen = iss_b23 || (iss_pbn && !pb_sto_r && (!d2_cls.early_load || (issfold_break_sim == 2'd3)));
wire       iss_obr = !vipt_load_replay_r.valid && !vipt_load_slow_busy && (!d2_vipt_rmw_candidate || d2_vipt_rmw_iss);   // (rmwacc)
wire       iss_cnx = !vipt_load_ex_r.valid || (vipt_load_ex_probed_r && (!vipt_load_ex_r.is_x87 || (dl_break_sim == 3'd4)) && !vipt_load_ex_r.st);         // (rmw1)
wire       iss_sc = d2_cand_sx0 || (d2_cand_sy0 && (ss16_room_q || issel_break_sim));
// (issfold) D2 holds a direct load (iss_sc) or anything else
`Z486_KEEP_NODE wire iss_xn = iss_sc ? (d2_load_ok && iss_sl && iss_cnx && !(rmw1_wb && rmw1_ngc))                           // (rmw1)
                                     : (iss_obr && iss_sln && (!vipt_load_ex_r.valid || ((ishit_break_sim == 2'd1) && d2_overlap_hq)) && (!rmw1_wb || rmw1_oko));
`Z486_KEEP_NODE wire iss_xh = (iss_sc ? (d2_load_ok && iss_sl && (vipt_load_ex_r.is_x87 || (vipt_load_ex_r.st && !rmw1_ngl))) : (iss_obr && iss_sen && d2_overlap_hq && (!rmw1_wb || rmw1_oko))) &&
                              (vipt_ex_hit_side || ((ishit_break_sim == 2'd2) && vipt_load_ex_r.valid && vipt_load_ex_probed_r));
`Z486_KEEP_NODE wire iss_xt = iss_b23 && early_redirected && !vipt_load_ex_r.valid && (iss_sc ? d2_load_ok : iss_obr);   // one does, but its flush is over
`Z486_KEEP_NODE wire iss_n  = iss_go0 && !iss_hz && !iss_sw && iss_xn;
`Z486_KEEP_NODE wire iss_h  = iss_go0 && !iss_hz && !iss_sw && iss_xh;
`Z486_KEEP_NODE wire iss_tk = iss_go0 && !iss_hz && !iss_sw && iss_xt;
wire       iss_nt = iss_n || (iss_h && dcache_vipt_hit_core);                                                 // no branch jumps in this clock
`Z486_KEEP_NODE wire iss_flt;                                                                                // (limlast, below) any_fault_issue
`Z486_KEEP_NODE wire iss_stop = stl_m || stl_f || (|x87_stall_p) || iss_flt;                                 // (isscopy, stallx)
`Z486_KEEP_NODE wire iss_stop_du = stl_m || stl_f || (|x87_stall_p) || iss_flt;                              // (hubs) for the data unit and the x87,
`Z486_KEEP_NODE wire iss_stop_fe = stl_m || stl_f || (|x87_stall_p) || iss_flt;                              //   for the decoder and the fetch unit
assign     i_issue = !iss_stop && (branch_redirect_ns ? iss_tk : (iss_n || (iss_h && dcache_vipt_hit_core)));

// synthesis translate_off
always_ff @(posedge clk) begin
    if (reset_n && (i_issue !== i_issue_reference))
        $fatal(1, "VIPT ISSUE READY MISMATCH: direct=%b generic=%b",
               i_issue, i_issue_reference);
end
// synthesis translate_on
// P2i Lab (isscopy, timing only, 2026-12-23): THE ISSUE, ONCE FOR EACH FAR GROUP OF ITS READERS. One gate in the middle of the chip told 338
// registers and gates that an instruction starts, and the wires to them took 2 ns of a period of 9.5: whatever came late into the issue (the
// data cache's answer, the branch's, a stall) was among the slowest paths of every compile, at another reader each time. The same last gate now
// stands once for each group that lies apart: the fetch unit, the decoder, the return's stack and EIP, the address and segment unit, the data
// unit, the one-word shifts, the x87 unit, the sequencer and the units around it. The registers of the instruction itself keep the first one.
// Check "P2I ISSCOPY" (simulation): all are one signal in every clock. +p2i_isscopy_break=N (simulation only, broken versions for it): 1, the
// fetch unit's does not wait for a fault; 2, the data unit's does not ask the data cache.
logic [1:0] isscopy_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_isscopy_break=%d", isscopy_break_sim)) isscopy_break_sim = 2'd0;
// synthesis translate_on
wire                 iss_stop_pf = (isscopy_break_sim == 2'd1) ? stall_k : iss_stop_fe;                      // (hubs)
`Z486_KEEP_NODE wire iss_pf  = !iss_stop_pf && (branch_redirect_pf ? iss_tk : (iss_n || (iss_h && dcache_vipt_hit_core)));  // the fetch unit
// P2i Lab (gostop, timing only, both cores, 2026-12-24): and for the last select of D1's window (prefetch.sv, k1w_go) what stops the issue on its own, in that
// select's last gate: it went to the copy above first, then across the chip (1.2 and 1.9 ns). Check "P2I GOSTOP" there.
`Z486_KEEP_NODE wire iss_px  = branch_redirect_pf ? iss_tk : (iss_n || (iss_h && dcache_vipt_hit_core));              // (hubs)
`Z486_KEEP_NODE wire iss_py  = branch_redirect_ns ? iss_tk : (iss_n || (iss_h && dcache_vipt_hit_core));              // (hubs) the same for the operand's size and TMPeIP
`Z486_KEEP_NODE wire iss_dec = !iss_stop_fe && (branch_redirect_d2 ? iss_tk : (iss_n || (iss_h && dcache_vipt_hit_core)));     // the decoder
`Z486_KEEP_NODE wire iss_ret = !iss_stop && (branch_redirect_ns ? iss_tk : (iss_n || (iss_h && dcache_vipt_hit_core)));     // returns, EIP
`Z486_KEEP_NODE wire iss_au  = !iss_stop && (branch_redirect_ns ? iss_tk : (iss_n || (iss_h && dcache_vipt_hit_core)));     // addresses, segments
`Z486_KEEP_NODE wire iss_du  = !iss_stop_du && (branch_redirect_ns ? iss_tk : (iss_n || (iss_h && (dcache_vipt_hit_core || (isscopy_break_sim == 2'd2)))));
`Z486_KEEP_NODE wire iss_sh  = !iss_stop_du && (branch_redirect_ns ? iss_tk : (iss_n || (iss_h && dcache_vipt_hit_core)));     // one-word shifts
`Z486_KEEP_NODE wire iss_fp  = !iss_stop_du && (branch_redirect_ns ? iss_tk : (iss_n || (iss_h && dcache_vipt_hit_core)));     // the x87 unit
`Z486_KEEP_NODE wire iss_uc  = !iss_stop && (branch_redirect_ns ? iss_tk : (iss_n || (iss_h && dcache_vipt_hit_core)));     // the sequencer and beside it
// P2i Lab (issdc, timing only, both cores, 2026-12-24): and once for the data cache, whose address waits for it (the next access's preread stands in the
// place of the instruction that issues): it had the fetch unit's (1.3 ns there, 1.5 back). Check "P2I ISSDC". +p2i_issdc_break (simulation only, a
// broken version for it): the data cache's copy does not wait for a stall.
logic issdc_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_issdc_break")) issdc_break_sim = 1'b1;
// synthesis translate_on
`Z486_KEEP_NODE wire iss_dc  = !(iss_stop && !issdc_break_sim) && (branch_redirect_dc ? iss_tk : (iss_n || (iss_h && dcache_vipt_hit_core)));
// synthesis translate_off
longint p2i_idc_n [0:2] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if (iss_dc !== i_issue) $fatal(1, "P2I ISSDC MISMATCH: the issue %b, the data cache's copy %b (stopped %b)", i_issue, iss_dc, iss_stop);
    if (iss_dc) p2i_idc_n[branch_redirect_ns ? 1 : iss_n ? 0 : 2] <= p2i_idc_n[branch_redirect_ns ? 1 : iss_n ? 0 : 2] + 1;
end
final $display("[z486] issdc coverage: issues %0d, beside a taken branch %0d, by the L1's hit alone %0d", p2i_idc_n[0], p2i_idc_n[1], p2i_idc_n[2]);
// synthesis translate_on
// synthesis translate_off
always @(posedge clk)
    if (reset_n && ({iss_pf, iss_dec, iss_ret, iss_au, iss_du, iss_sh, iss_fp, iss_uc} !== {8{i_issue}}))
        $fatal(1, "P2I ISSCOPY MISMATCH: the issue %b, its copies %b (fetch, decoder, EIP, address, data, shift, x87, sequencer)", i_issue,
               {iss_pf, iss_dec, iss_ret, iss_au, iss_du, iss_sh, iss_fp, iss_uc});
// synthesis translate_on
`ifdef P2I_CORE_FAST
// P2i Lab (skelen, timing only, the Fast core, 2026-12-23): THE REGISTERS OF D2, THE LATE SIGNALS LAST. They load when D1 hands over (into an empty D2
// or behind the issue) or at a flush, which puts the target's kept instruction there: the branch's decision and the data cache's answer
// went through the issue or the flush, then through one gate for 202 registers, then to their data's select. Whether they load (skl_en) and
// from where (skl_q, the flush) are now made for each group of registers in one gate, from what holds without the late signals:
//   skl_st   a flush, whether the word runs or not
//   skl_a    or D1 hands over into an empty D2
//   skl_x1   beside a branch that jumps: a flush by it or by the word, or (its flush is over) an issue
//   skl_x0   beside none: a flush by the word, or an issue behind which D1 hands over
// Checks (simulation) "P2I SKLEN" (each is pb_load || q_flush, or q_flush, in every clock) and "P2I SKELEN" (decoder.sv: the registers against the
// former statements). +p2i_skelen_break=N (simulation only, broken versions for them): 1, a branch behind an early redirect flushes again;
// 2, the data cache is not asked; 3, an empty D2 does not take D1's; 4 (decoder.sv), one field is forgotten.
logic [2:0] skelen_break_sim = 3'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_skelen_break=%d", skelen_break_sim)) skelen_break_sim = 3'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire skl_st = flush_hs || ret_early || bt_rp_r;
`Z486_KEEP_NODE wire skl_a  = skl_st || (pb_load_ns && decq_empty && (skelen_break_sim != 3'd3));
wire                 skl_go = pb_load_ns && !any_fault_issue;
`Z486_KEEP_NODE wire skl_x1 = flush_wd || !early_redirected || (skelen_break_sim == 3'd1) || (skl_go && iss_tk);
`Z486_KEEP_NODE wire skl_x0 = flush_wd || bt_v_r || (skl_go && (iss_n || (iss_h && (dcache_vipt_hit_core || (skelen_break_sim == 3'd2)))));
// (hubs) and two more pairs: for the microcode ROM's port B (skl_en[7]: the slowest of these paths in six compiles out of seven), for the address unit ([6], skl_er)
`Z486_KEEP_NODE wire skl_x1m = flush_wd || !early_redirected || (skelen_break_sim == 3'd1) || (skl_go && iss_tk);
`Z486_KEEP_NODE wire skl_x0m = flush_wd || bt_v_r || (skl_go && (iss_n || (iss_h && (dcache_vipt_hit_core || (skelen_break_sim == 3'd2)))));
`Z486_KEEP_NODE wire skl_x1a = flush_wd || !early_redirected || (skelen_break_sim == 3'd1) || (skl_go && iss_tk);
`Z486_KEEP_NODE wire skl_x0a = flush_wd || bt_v_r || (skl_go && (iss_n || (iss_h && (dcache_vipt_hit_core || (skelen_break_sim == 3'd2)))));
localparam int SKLN = 8;                         // decoder.sv: 0 segment, 1 opcode and operands, 2 recipe, 3 lengths and literals' plan, 4 literals, 5 displacement
`Z486_KEEP_NODE wire [SKLN-1:0] skl_en;          //   6 the address unit, 7 the microcode ROM's port B
`Z486_KEEP_NODE wire [SKLN-1:0] skl_q;
genvar skl_k;
generate
    for (skl_k = 0; skl_k < SKLN; skl_k = skl_k + 1) begin : skl_g
        assign skl_en[skl_k] = skl_a || (!stall_k && (branch_redirect_d2 ? ((skl_k == 7) ? skl_x1m : (skl_k == 6) ? skl_x1a : skl_x1)
                                                                         : ((skl_k == 7) ? skl_x0m : (skl_k == 6) ? skl_x0a : skl_x0)));      // (hubs)
        assign skl_q[skl_k]  = skl_st || (!stall_k && (flush_wd || bt_v_r || (branch_redirect_d2 && !early_redirected)));
    end
endgenerate
// P2i Lab (easrst, timing only, both cores, 2026-12-24): THE RESET IN THE SAME GATE for the address's selects (address_unit.sv: 42 registers). Their reset made a
// gate of its own behind their line, with a long way in front of it and another behind it: -4.80 ns at 110 MHz behind the page's hit, -4.11 behind the
// first clock's flag. The line takes the reset in now. The same loads: check "P2I EASRST" (address_unit.sv). +p2i_easrst_break (simulation only, a
// broken version for it): the line does not wait for a stall.
logic easrst_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_easrst_break")) easrst_break_sim = 1'b1;
// synthesis translate_on
`Z486_KEEP_NODE wire skl_er = !reset_n || skl_a || ((!stall_k || easrst_break_sim) && (branch_redirect_d2 ? skl_x1a : skl_x0a));         // (hubs)
// P2i Lab (litlast, timing only, the Fast core, 2026-12-24): THE LATE WINDOW IN THE SAME GATE. The literal's and the displacement's registers also load while D2
// keeps its instruction (decoder.sv: skl_lt), and that stood in a gate of its own behind their lines: one more gate and one more way across the
// decoder for 64 registers, behind the data cache's hit and the x87's hold (-4.82 and -4.39 ns). It is in the lines' own gate now. Check "P2I LITLAST".
// +p2i_litlast_break=N (simulation only, broken versions for it): 1, the literal's late window is lost; 2, the displacement's.
logic [1:0] litlast_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_litlast_break=%d", litlast_break_sim)) litlast_break_sim = 2'd0;
// synthesis translate_on
wire [1:0]                 skl_lt;                // decoder.sv: the literal's, the displacement's late window
`Z486_KEEP_NODE wire [1:0] skl_el;
assign skl_el[0] = skl_a || (skl_lt[0] && (litlast_break_sim != 2'd1)) || (!stall_k && (branch_redirect_d2 ? skl_x1 : skl_x0));
assign skl_el[1] = skl_a || (skl_lt[1] && (litlast_break_sim != 2'd2)) || (!stall_k && (branch_redirect_d2 ? skl_x1 : skl_x0));
// synthesis translate_off
longint p2i_ltl_n [0:1] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if (skl_el !== {skl_en[5] || skl_lt[1], skl_en[4] || skl_lt[0]})
        $fatal(1, "P2I LITLAST MISMATCH: the displacement and the literal load %b, before %b (late %b)", skl_el, {skl_en[5] || skl_lt[1], skl_en[4] || skl_lt[0]}, skl_lt);
    for (int k = 0; k < 2; k++) if (skl_lt[k] && !skl_en[4 + k]) p2i_ltl_n[k] <= p2i_ltl_n[k] + 1;
end
final $display("[z486] litlast coverage: late literals %0d, late displacements %0d", p2i_ltl_n[0], p2i_ltl_n[1]);
// synthesis translate_on
// synthesis translate_off
always @(posedge clk)
    if (reset_n && ((skl_en !== {SKLN{pb_load || q_flush_fe}}) || (skl_q !== {SKLN{q_flush_fe}})))
        $fatal(1, "P2I SKLEN MISMATCH: D2 loads %b, before %b, from the target %b, before %b (stall %b branch %b issue %b empty %b)", skl_en,
               pb_load || q_flush, skl_q, q_flush, stall, branch_redirect_ns, i_issue, decq_empty);
// synthesis translate_on
`endif

// A data page fault on an older posted write redirects this cycle: the word
// waiting behind that write (a successor's) must not commit anything.
// P2i Lab (rmw1): nor may the word that is there while a read-modify-write goes to its routine. Behind one that went as a direct load it is the first word of the next instruction, which may be a store:
// uc_exec knew that clock, the memory's side did not (a program of the tests showed it: that store took place, with the read-modify-write's address). +p2i_rmw1_break=9 (simulation only): as it was.
wire       core_live = !halted && uc_active && !fault_suppress_delay_slot && !interrupt_entry &&
                       !data_page_fault && (!rmw_fallback_delay_r || (rmw1_break2_sim == 4'd9));
wire       dly_grace_now = mem_dly_grace && uc_p_pure_dly;
wire       posted_write_release = mem_write_dly_grace && !uc_busreq;    // release non-busop writes after one cycle
// A word whose bus operation the direct load suppresses (its ROM word while
// the token owns the access) does not wait for paging.
wire       uc_bus_or_dly_live = uc_bus_or_dly && !vipt_load_exec_block;
wire       mem_block_busy = (uc_bus_or_dly_live && !dly_grace_now && !posted_write_release) ||
                            mem_opt_wait || mem_write_wait; // demand op in flight
wire       mem_block_idle = (uc_busreq && !vipt_load_exec_block && !mem_accepted);  // uop wants the bus, paging not ready
wire       stall_mem = (mem_servicing ? mem_block_busy : (mem_req_current && !mem_accepted)) ||
                       stall_ucrd;
reg        wio_tf_r;                // P2i Lab (hlttf): the single step of HLT itself
always_ff @(posedge clk) wio_tf_r <= reset_n && uc_active && tf_trap_pending && !evfix_off_sim[11];
wire       stall_wio = uc_active && uc_is_wio &&
                       !interrupt_pending && !single_step && !wio_tf_r;
wire       stall_x87_direct;
wire       stall_x87_rom;                 // P2i Lab (bndlast): the part of it with which the ROM moves on
wire       stall_invlpg;
`Z486_KEEP_NODE wire rom_moves_stall = stall_x87_rom || stall_invlpg;    // the stalls that hold the word while the ROM's address loads
wire       stall_pace;              // A REP string iteration waits for the 486 pacer
wire [16:0] pace_rate;              // 486 pacer rate (0: off); the x87 durations use it too
wire [24:0] pace_fpu_credit;
wire [2:0]  pace_fpu_extra;
wire [24:0] pace_fpu_take;
wire        pace_fpu_take_v;
wire [24:0] pace_fpu_over;
wire        pace_fpu_over_v;
wire [24:0] pace_fpu_lim;           // the FPU's idle time (R14: FWAIT and status reads)
wire        pace_fpu_lim_grow;
wire        pace_fpu_ecross;        // R14: the duration of the x87 instruction ended in the cycle before
wire        pace_fpu_hold;
wire        pace_fpu_wait;
wire        pace_fpu_pend;          // R14: an x87 command presented, also behind a late FPU
wire        pace_fpu_late;          // the x87 instruction runs beyond its 486 duration
// (stallast) the memory request without the holds that are the stall's own terms
wire       mem_req_ns = core_live && !recipe_slot_stale && !throttle_parked_r && !vipt_load_exec_block && uc_busreq;
assign stl_m = (mem_servicing ? mem_block_busy : (mem_req_ns && !mem_accepted)) || stall_ucrd || stall_wio || stall_invlpg || stall_rmw_probe || stall_pace;
assign stl_f = stall_fast_store;
assign stall_k = stl_m || stl_f || (|x87_stall_p);                                                            // (stallx)
`Z486_KEEP_NODE wire stall_be = stl_m || stl_f || (|x87_stall_p);                                             // (hubs) for the data unit's registers,
`Z486_KEEP_NODE wire stall_au = stl_m || stl_f || (|x87_stall_p);                                             //   for the segment and address units
assign stall = stall_k;

// Repeat
wire       prot_result_now;
// P2i Lab (rptidle, a correction, 2026-12-18): only a word that runs repeats. Behind the end of an instruction the microcode ROM
// goes on for two words, and the second one stays in the output register until the next instruction issues. Behind ARPL (end at
// 6B4) that word is 6B7, which repeats: with a count left in COUNTR[4:0] by an older instruction (a segment register load leaves
// the register's number there) it held the ROM, so when the next instruction came two clocks late or more (its bytes still on
// their way from the memory) its first word was never read, and the processor stood still for ever on the left word. No other end
// of an instruction has such a word behind it. Check "P2I RPTIDLE". +p2i_rptidle_break (simulation only): as before.
logic rptidle_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_rptidle_break")) rptidle_break_sim = 1'b1;
// synthesis translate_on
// P2i Lab (rptflt, a correction, both cores, 2026-12-24): NOR WHEN A FAULT OR AN EVENT STARTS BEHIND IT. The end of IRETD to an outer level (6A9) has such
// a word behind it too (6AB), and one case was left open: when the instruction to go on with is not there because its page is absent, the page fault makes
// the microcode active again while the left word still stands in the output register. With a count in COUNTR[4:0] it held the ROM: the fault's first word
// never came, and the processor stood still for ever. An operating system that brings pages on demand meets it when it starts a program with IRETD (fault
// on the first instruction) or returns to a page that has gone. In the clocks behind a fault (fault_suppress_delay_slot) and in an event's first one
// (interrupt_entry) no word runs, so none repeats. (A divide error of a repeating DIV7 word is delivered at once now: the rest of the division, up to 32
// clocks, ran before.) Found by random programs whose pages come and go (tests/p2i/p2i_rptflt). Checks "P2I RPTFLT" (such a word
// never holds the ROM then) and "P2I STILL" (no word but a wait for I/O or for an interrupt repeats for 200 clocks).
// +p2i_rptflt_off (simulation): as before, without the first check; +p2i_rptflt_break (simulation only, a broken version for it): as before.
logic rptflt_off_sim = 1'b0, rptflt_break_sim = 1'b0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_rptflt_off")) rptflt_off_sim = 1'b1;
    if ($test$plusargs("p2i_rptflt_break")) rptflt_break_sim = 1'b1;
end
// synthesis translate_on
wire       rpt_left = (fault_suppress_delay_slot || interrupt_entry) && !rptflt_off_sim && !rptflt_break_sim;
wire       repeat_active = uc_is_rpt && (uc_active || rptidle_break_sim) && !rpt_left && (COUNTR[4:0] != 0 || prot_test_inflight) && !prot_result_now
                           && !(uc_is_wio && (interrupt_pending || wio_tf_r));                 // (hlttf)

// uc_exec: master enable for microcode execution
// uc_slot_live: every hold except a direct load's own ROM words.
// (stallast: the holds that are no stall here, and the stall behind them)
assign     uc_slot_ns = core_live && !throttle_parked_r && (!recipe_slot_stale || (stallast_break_sim == 2'd1)) && !rmw_fallback_delay_r;
wire       uc_slot_live = uc_slot_ns && !stall_k;
// A direct POP's first ROM word executes for its ESP write while the data
// pipeline completes the load (the word's read is suppressed).
assign uc_exec_ns = uc_slot_ns && (!vipt_load_exec_block || (i1_pop_r && (stallast_break_sim != 2'd3)));               // (firstq)
assign uc_exec = uc_exec_ns && !stl_m && !stl_f && !(|x87_stall_p);                                            // (stallx)
// P2i Lab (exccopy, timing only, both cores, 2026-12-24): THE WORD'S EXECUTION, ONCE FOR EACH FAR GROUP OF ITS READERS: one gate in the middle of the chip told
// 200 to 340 of them that the word runs, over wires of 2 ns. The same gate now stands once for the data unit, for the segment and address units and what
// waits for a register's write beside them, for the data access, and for the sequencer, the recipes and the events. Check "P2I EXCCOPY"
// (simulation): all are one signal in every clock. +p2i_exccopy_break=N (simulation only, broken versions for it): 1, the data unit's does not
// wait for an x87 store; 2, the address unit's does not wait for the memory.
logic [1:0] exccopy_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_exccopy_break=%d", exccopy_break_sim)) exccopy_break_sim = 2'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire exc_du = uc_exec_ns && !((exccopy_break_sim == 2'd1) ? (stl_m || stl_f || x87_stall_p[0] || x87_stall_p[2]) : stall_be);           // (hubs)
`Z486_KEEP_NODE wire exc_au = uc_exec_ns && !((exccopy_break_sim == 2'd2) ? (stl_f || (|x87_stall_p)) : stall_au);
`Z486_KEEP_NODE wire exc_da = uc_exec_ns && !stl_m && !stl_f && !(|x87_stall_p);
`Z486_KEEP_NODE wire exc_ms = uc_exec_ns && !stl_m && !stl_f && !(|x87_stall_p);
`Z486_KEEP_NODE wire exc_gw = uc_exec_ns && !stall_be;                                                         // P2i Lab (gwlane): for the general registers' lanes (hubs)
// synthesis translate_off
always @(posedge clk)
    if (reset_n && ({exc_du, exc_au, exc_da, exc_ms} !== {4{uc_exec}}))
        $fatal(1, "P2I EXCCOPY MISMATCH: the word %03x runs %b, by its copies %b (data, address, data access, sequencer)", uc_addr, uc_exec,
               {exc_du, exc_au, exc_da, exc_ms});
// synthesis translate_on
// synthesis translate_off
// "P2I STALLAST": the former expressions
wire       p2i_sl_stall = stall_mem || stall_wio || stall_x87_direct || stall_invlpg || stall_fast_store || stall_rmw_probe || stall_pace;
wire       p2i_sl_slot  = core_live && !(mem_servicing ? mem_block_busy : mem_block_idle) && !stall_ucrd && !stall_wio &&
                          !stall_x87_direct && !stall_invlpg && !stall_fast_store && !stall_rmw_probe && !stall_pace &&
                          !throttle_parked_r && !recipe_slot_stale && !rmw_fallback_delay_r;
wire       p2i_sl_exec  = p2i_sl_slot && (!vipt_load_exec_block || (pop_direct_r && i_first));
wire       p2i_sl_flush = (p2i_sl_exec && uc_ctl_pref && !uc_pref_suppress_prev && !early_redirected) || early_redirect ||
                          pe_mode_toggle_now || dbg_mode_flush;
longint    p2i_sl_n[4];
initial for (int k = 0; k < 4; k++) p2i_sl_n[k] = 0;
always @(posedge clk) if (reset_n) begin
    if ({stall, uc_slot_live, uc_exec, q_flush_be, q_flush} !==
        {p2i_sl_stall, p2i_sl_slot, p2i_sl_exec, p2i_sl_flush, p2i_sl_flush || ret_early})
        $fatal(1, "P2I STALLAST MISMATCH: stall %b slot %b exec %b flush %b %b, before %b %b %b %b %b (word %03x)", stall, uc_slot_live,
               uc_exec, q_flush_be, q_flush, p2i_sl_stall, p2i_sl_slot, p2i_sl_exec, p2i_sl_flush, p2i_sl_flush || ret_early, uc_addr);
    if (stall && uc_exec_ns && flush_wd) p2i_sl_n[0] <= p2i_sl_n[0] + 1;
    if (stall && branch_redirect_ns) p2i_sl_n[1] <= p2i_sl_n[1] + 1;
    if (stall && iss_nt) p2i_sl_n[2] <= p2i_sl_n[2] + 1;
    if (branch_redirect_ns && !stall && i_issue) p2i_sl_n[3] <= p2i_sl_n[3] + 1;
end
final $display("[z486] stallast coverage: stalled flushes %0d, branches %0d, issues %0d; issues beside a taken branch %0d",
               p2i_sl_n[0], p2i_sl_n[1], p2i_sl_n[2], p2i_sl_n[3]);
// synthesis translate_on
wire       uc_exec_writeback = exc_du;   // local copies for reducing fanout (exccopy)
wire       uc_exec_shift = exc_du;

assign     seg_cmd_valid = i_issue || uc_exec;

dec_entry_t i_bus;            // Instruction resident in unified D2
// P2i Lab (issown, timing only, both cores, 2026-12-24): THE ISSUE OF A Jcc FOR THE REGISTER OF ITS DISPLACEMENT. The data unit's copy of the issue went there through
// a gate of its own (is it a Jcc?), two long ways behind the data cache's hit (-4.10 ns). What D2 holds is known early: it stands in the three products
// in front of the issue's last gate, and that gate goes to the 32 registers. The mark of an SBB of one register (data_unit.sv, sbbs_ex_r) loads at the issue
// alone: the reset made a gate of its own in front of it (-4.16 ns); nothing reads the mark before a load retires, and so not before an issue. The
// numbers of the operands' registers (14 registers, behind a gate with their reset) have a line of their own too: iss_du has 28 readers (-4.64 ns at 110
// MHz). Check "P2I ISSOWN" (data_unit.sv). +p2i_issown_break=N (simulation only, broken versions for it): 1, the data cache is not asked for a Jcc; 2, the
// mark stays set; 3, the data cache is not asked for the numbers.
logic [1:0] issown_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_issown_break=%d", issown_break_sim)) issown_break_sim = 2'd0;
// synthesis translate_on
wire                 iss_jc = (i_bus.rel_branch_kind == REL_BRANCH_JCC) && !halted;
`Z486_KEEP_NODE wire iss_jn = iss_go0 && !iss_hz && !iss_sw && iss_xn && iss_jc;
`Z486_KEEP_NODE wire iss_jh = iss_go0 && !iss_hz && !iss_sw && iss_xh && iss_jc;
`Z486_KEEP_NODE wire iss_jt = iss_go0 && !iss_hz && !iss_sw && iss_xt && iss_jc;
`Z486_KEEP_NODE wire iss_jd = !iss_stop_du && (branch_redirect_ns ? iss_jt : (iss_jn || (iss_jh && (dcache_vipt_hit_core || (issown_break_sim == 2'd1)))));
`Z486_KEEP_NODE wire iss_rx = !iss_stop_du && (branch_redirect_ns ? iss_tk : (iss_n || (iss_h && (dcache_vipt_hit_core || (issown_break_sim == 2'd3)))));
// A direct load's address and byte lane: the ModR/M lane comes from the fast
// low-bit adders; a moffs lane from the relocated immediate.
wire [31:0] issue_load_linear = issue_mem_linear;
wire [1:0]  issue_load_low = (i_bus.has_moffs || i_bus.stack_op) ? issue_mem_linear[1:0]
                                                                : issue_ind_linear_low;
wire       decq_has_jmp_call; // D1/D2 holds a JMP/CALL rel (halt speculative prefetch)
dec_entry_t pb_next_instr;    // Instruction entering the D2 skeleton from D1
ea_dec_t    skel_load_ea_dec; // Its EA decode, latched by the Address Unit
ea_dec_t    d1_ea_raw;        // P2i Lab (earraw, decoder.sv): the same for the address registers, straight from D1's bytes
wire        d1_ea_on, d1_ea_cx, d1_ea_si;
dec_entry_t i;                // Current instruction (latched at i_issue; written far below)

// Hold a successor whose base/index (or ESP) is a pending direct-load destination.
// P2i Lab (regform, the Fast core): not the base / index of a hardwired recipe that uses no EA at
// its issue (uses_ea clear: a register form, ModR/M mod = 11, for which dec_ea_onehots still names
// the r/m register, or BX / SI / DI / BP with a 16-bit address size). Its registers are EX-cycle
// data operands (reads_dst / reads_src / reads_ecx), which take a load's WB value through the
// bypass, as the same recipe naming the register in its reg field already did: MOV EAX,[m] then
// TEST EAX,EAX, CMP EAX,imm or ADD EAX,EBX (01 D8) no longer lose the load's dead slot. The
// stack bit stays. The other cores keep the hold.
// (d2pre: decided as the instruction enters D2, z486_pkg.sv issue_class)
wire [7:0] d2_ea_read_mask = regform_off_sim ? (i_bus.ea_base_onehot | i_bus.ea_index_onehot | (i_bus.stack_op ? 8'h10 : 8'h00))
                                             : d2_cls.ea_rd;
// Plain-load WB data forwards into the D2 EA reader; ALU-load results do not.
wire [7:0] vipt_load_wb_alu_dst_mask =
    (vipt_load_wb_valid_r && vipt_load_wb_is_alu_r)
        ? vipt_load_wb_dst_onehot_r : 8'h00;
wire [7:0] vipt_pending_dst_mask =
    (vipt_load_ex_r.valid     ? vipt_load_ex_r.dst_onehot     : 8'h00) |
    (vipt_load_replay_r.valid ? vipt_replay_dst_onehot        : 8'h00) |      // (payfree)
    (vipt_load_slow_busy      ? vipt_load_slow_r.dst_onehot   : 8'h00) |
    vipt_load_wb_alu_dst_mask;
assign d2_vipt_ea_hazard = |(d2_ea_read_mask & vipt_pending_dst_mask);
// P2i Lab (slowhz, timing only, 2026-12-20): the same in two parts for the issue. That a load has gone to the slow path is an OR of five
// registers, which stood in front of the masks; it joins behind them, and what it waits for (the register) is known from registers.
// Each way to issue asks by itself that there is no such load, so the issue does not ask for that part at all; an instruction's end
// (pb_lr_any) does: an ALU load's successor would lose its word's place. Checks "P2I SLOWHZ" and "P2I D2PRE MISMATCH (slot)" (below).
// +p2i_slowhz_break=N (simulation only, broken versions for the first): 1, the issue does not look at the load in EX either; 2, at none.
logic [1:0] slowhz_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_slowhz_break=%d", slowhz_break_sim)) slowhz_break_sim = 2'd0;
// synthesis translate_on
wire d2_ea_hz_more = |(d2_ea_read_mask & ((vipt_load_replay_r.valid ? vipt_replay_dst_onehot : 8'h00) | vipt_load_wb_alu_dst_mask));
wire d2_ea_hz_ex   = vipt_load_ex_r.valid && |(d2_ea_read_mask & vipt_load_ex_r.dst_onehot);
wire d2_ea_hz_slow = |(d2_ea_read_mask & vipt_load_slow_r.dst_onehot);
assign d2_ea_hazard_iss = (d2_ea_hz_more && (slowhz_break_sim != 2'd2)) || (d2_ea_hz_ex && (slowhz_break_sim == 2'd0));
assign d2_ea_hazard_pb  = d2_ea_hz_more || d2_ea_hz_ex || (vipt_load_slow_busy && d2_ea_hz_slow);

// P2i Lab: +p2i_b1a_break (simulation, a broken version for the B1a check): a non-load successor
// may take the slot beside an ALU token too, so it reads the ALU load's destination a clock early.
logic b1a_break2_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_b1a_break")) b1a_break2_sim = 1'b1;
// synthesis translate_on
// P2i Lab (aluslot, the Fast core): beside a direct ALU load's token (ADD r,[m], ADC r,[m] and the
// like) a hardwired successor that neither reads nor writes flags (the MOV family, MOVZX / MOVSX,
// LEA, PUSH, JMP / CALL rel, NOP, CBW) may take the load's first word, as beside a plain load: MOV
// [EDI],AL behind ADC ESI,[m] in Quake's span loop, one clock less. Its EX cycle is the ALU load's
// write-back cycle. A reader of the load's destination still waits for the retire word
// (pbn_load_alu_conf: B1a), a D2 address on it for the register (d2_vipt_ea_hazard). A flag reader
// would read the flags before the load's M3 flags reach flag2, a flag writer would lose its flags to
// them (the load's commit has priority in flag2): both keep waiting for the retire word. A register the
// successor writes lands after the load's (data_unit writes the producers in order, byte by byte). The
// instruction after the successor sees the load's flags as behind a flag writer (alu_tok_ex, in
// hardwired_control). +p2i_aluslot_off (simulation) keeps the rule; broken versions for the check:
// +p2i_aluslot_break lets the flag users take the slot, +p2i_aluslot_notok drops alu_tok_ex. The
// other cores keep the rule.
logic aluslot_off_sim = 1'b0;
logic aluslot_break_sim = 1'b0;
logic aluslot_notok_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_aluslot_off")) aluslot_off_sim = 1'b1;
initial if ($test$plusargs("p2i_aluslot_break")) aluslot_break_sim = 1'b1;
initial if ($test$plusargs("p2i_aluslot_notok")) aluslot_notok_sim = 1'b1;
// synthesis translate_on
// P2i Lab (aluslot2, the Fast core, 2026-12-04): a register or immediate ALU FLAG WRITER that does
// not read flags may take the slot too: ADD / OR / AND / SUB / XOR / CMP (00-05, 08-0D, 20-25, 28-2D,
// 30-35, 38-3D register forms, 80 / 81 / 83 register forms but /2 /3), TEST (84 / 85 register forms,
// A8 / A9, F6 / F7 /0 register), NEG (F6 / F7 /3 register), INC / DEC (40-4F, FE / FF /0 /1
// register). Its flags all go through flag2, where they now win over the ALU load's in the cycle both
// commit (data_unit, the load's carry kept behind INC / DEC); the instruction after it sees a flag
// writer as before. A reader of the load's destination still takes the retire word (B1a), a flag
// reader (ADC, SBB, a Jcc...) still waits. ADD EAX,[m] then ADD EBX,1: one clock less.
// +p2i_aluslot2_off (simulation) keeps the aluslot rule; the broken versions are in data_unit.
// (d2pre: slot2_writer is in z486_pkg.sv now)
logic aluslot2_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_aluslot2_off")) aluslot2_off_sim = 1'b1;
// synthesis translate_on
`ifdef P2I_CORE_FAST
// P2i Lab (sbbs, 2026-12-16): SBB r,r of one register too, the only flag reader: see hardwired_control.sv
// (pbn_sbbs) and data_unit.sv (sbbs_now).
logic       sbbs_off2_sim = 1'b0;
logic [3:0] sbbs_break2_sim = 4'd0;
// synthesis translate_off
initial if ($test$plusargs("p2i_sbbs_off")) sbbs_off2_sim = 1'b1;
initial if (!$value$plusargs("p2i_sbbs_break=%d", sbbs_break2_sim)) sbbs_break2_sim = 4'd0;
// synthesis translate_on
// (d2pre: from D2's class registers; the switches and broken versions as before)
wire       d2_sbbs_brk = (sbbs_break2_sim == 4'd3) && i_bus.recipe.hardwired && !i_bus.has_0f &&
                         (i_bus.opcode[7:2] == 6'b000110) && (i_bus.modrm[7:6] == 2'b11) && !i_bus.recipe.multi_ustep;
wire       d2_alu_slot_ok = !aluslot_off_sim &&
                            (d2_cls.slot_none || (!sbbs_off2_sim && (d2_cls.slot_sbbs || d2_sbbs_brk)) ||
                             (!aluslot2_off_sim && d2_cls.slot_wr) ||
                             (aluslot_break_sim && i_bus.recipe.hardwired));
wire       alu_tok_ex = !aluslot_off_sim && !aluslot_notok_sim &&
                        vipt_load_ex_r.valid && vipt_load_ex_r.is_alu;
`else
wire       d2_alu_slot_ok = 1'b0;
wire       alu_tok_ex = 1'b0;
`endif
// A dead slot takes port B's word only when the instruction can issue now.
// P2i Lab (x87ds, the Fast core): a direct x87 instruction may (hardwired_control.sv pbn_x87d
// admits only those, at D1, and only where nothing older can still fault). The other cores, and
// +p2i_x87ds_off (simulation only), keep it out here as before.
logic      x87ds_off2_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_x87ds_off")) x87ds_off2_sim = 1'b1;
// synthesis translate_on
`ifdef P2I_CORE_FAST
wire       pb_x87_ok = !x87_direct_candidate || !x87ds_off2_sim;
`else
wire       pb_x87_ok = !x87_direct_candidate;
`endif
// P2i Lab (d2pre): decided for both cases side by side, D2 holds a direct load or something else, and that question last: for the
// stack forms it waits for the compare of the stack pointer, and the answer selects the next microcode word's source.
wire       pb_lr_any = pb_x87_ok && !d2_ea_hazard_pb &&
    (!d2_vipt_rmw_candidate ||
     (dcache_vipt_probe_ready && !vipt_load_replay_r.valid && !vipt_load_slow_busy &&
      !rmw_fast_active_r && !mem_servicing));
assign pb_lr_cand = pb_lr_any && d2_slot_cand;      // (dl; issel: declared above)
assign iss_pbn    = pb_issue_nw && pb_x87_ok && !(d2_vipt_rmw_candidate && rmw_fast_active_r);                                  // (issfold)
assign pb_lr_none = pb_lr_any && !pb_sto_r &&                                                  // (rmwh)
    (!vipt_load_ex_r.valid ||
     (vipt_load_ex_probed_r && (!vipt_load_ex_r.is_alu || b1a_break2_sim || d2_alu_slot_ok))) &&
    (!d2_cls.early_load || (!vipt_load_ex_r.valid && !vipt_load_replay_r.valid && !vipt_load_slow_busy));
wire       pb_load_ready = (d2_cand_sx0 || (d2_cand_sy0 && ss16_room_q)) ? pb_lr_cand : pb_lr_none;                // (roomq)
// synthesis translate_off
// "P2I D2PRE MISMATCH (slot)": the former expressions on the instruction's own fields
wire       p2i_lr_old = pb_x87_ok && !d2_vipt_ea_hazard &&
    (!vipt_load_ex_r.valid || d2_vipt_candidate ||
     (vipt_load_ex_probed_r && (!vipt_load_ex_r.is_alu || b1a_break2_sim || d2_alu_slot_ok))) &&
    (!d2_vipt_rmw_candidate ||
     (dcache_vipt_probe_ready && !vipt_load_replay_r.valid && !vipt_load_slow_busy &&
      !rmw_fast_active_r && !mem_servicing)) &&
    (d2_vipt_candidate || !pb_sto_r) &&                                                        // (rmwh)
    ((i_bus.recipe_early != RECIPE_EARLY_LOAD &&
      !d2_vipt_candidate) ||
     ((d2_vipt_candidate ? (d2_vipt_load &&
                            (!vipt_load_ex_r.valid || vipt_load_ex_probed_r))
                         : !vipt_load_ex_r.valid) &&
      !vipt_load_replay_r.valid && !vipt_load_slow_busy));
always @(posedge clk)
    if (reset_n && pb_valid && (pb_load_ready !== p2i_lr_old))
        $fatal(1, "P2I D2PRE MISMATCH (slot): ready %b, before %b (op %02x candidate %b)", pb_load_ready, p2i_lr_old,
               i_bus.opcode, d2_vipt_candidate);
// "P2I SLOWHZ": nothing issues with an address register that a load still brings
longint p2i_slowhz_n = 0;
always @(posedge clk) if (reset_n && d2_vipt_ea_hazard) begin
    if (!d2_ea_hazard_iss) p2i_slowhz_n <= p2i_slowhz_n + 1;
    if (i_issue)
        $fatal(1, "P2I SLOWHZ: %02x issues though its address reads a register that a load still brings (mask %02x, slow %b, word %03x)",
               i_bus.opcode, vipt_pending_dst_mask, vipt_load_slow_busy, uc_addr);
end
final $display("[z486] slowhz coverage: clocks in which a slow load alone holds such an instruction %0d", p2i_slowhz_n);
// "P2I ISSRD": no microcode or x87 read takes the probe port in a clock in which D2's instruction may take the next word
always @(posedge clk)
    if (reset_n && pb_slot && data_access_inst.ucrd_route_pre0)
        $fatal(1, "P2I ISSRD: a read of the word %03x in a clock with pb_slot (slot %b active %b op %02x)", uc_addr, i_rni_delay,
               uc_active, i_bus.opcode);
// synthesis translate_on

dec_entry_t d2_entry;         // entry completing D2 this cycle (AGU/i_entry source)
ea_dec_t    d2_agu_dec;       // EA decode for d2_entry


// A fault or an event taken at the boundary holds the ROM output register.
wire        rom_q_hold = interrupt_at_boundary || any_fault || any_fault_issue;
// A replayed RMW preread, or an RMW store in its delay slot, holds the entry word.
wire        microcode_rom_base_ce = !stall_mem && !stall_wio && !repeat_active &&
                                    !stall_rmw_probe && !x87_store_hold &&
                                    !stall_fast_store && !stall_pace;
// synthesis translate_off
// P2I RPTIDLE (2026-12-18): an instruction that issues always finds the microcode ROM free to give its first word.
int p2i_rpti_c = 0, p2i_rpti_i = 0;
always @(posedge clk)
    if (reset_n) begin
        if (uc_is_rpt && !uc_active && (COUNTR[4:0] != 0)) p2i_rpti_c <= p2i_rpti_c + 1;
        if (uc_is_rpt && !uc_active && (COUNTR[4:0] != 0) && i_issue) p2i_rpti_i <= p2i_rpti_i + 1;
        if (i_issue && (!microcode_rom_base_ce || rom_q_hold))
            $fatal(1, "P2I RPTIDLE: an instruction issues (EIP %08x) while the microcode ROM is held at %03x: repeat word %b, active %b, COUNTR %08x, held %b",
                   EIP, uc_addr, uc_is_rpt, uc_active, COUNTR, rom_q_hold);
    end
final $display("[z486] rptidle coverage: clocks with a repeat word left and a count %0d, issues there %0d", p2i_rpti_c, p2i_rpti_i);
// P2I RPTFLT, P2I STILL (2026-12-24)
int p2i_rptf_n = 0, p2i_rptf_e = 0, p2i_still_n = 0;
always @(posedge clk)
    if (reset_n) begin
        if (uc_is_rpt && uc_active && (COUNTR[4:0] != 0) && fault_suppress_delay_slot) p2i_rptf_n <= p2i_rptf_n + 1;
        if (uc_is_rpt && uc_active && (COUNTR[4:0] != 0) && interrupt_entry) p2i_rptf_e <= p2i_rptf_e + 1;
        if (repeat_active && (fault_suppress_delay_slot || interrupt_entry) && !rptflt_off_sim)
            $fatal(1, "P2I RPTFLT MISMATCH: the left word %03x holds the microcode ROM when a fault or an event starts (EIP %08x, COUNTR %08x)", uc_addr, EIP, COUNTR);
        p2i_still_n <= (uc_exec && repeat_active && !uc_is_wio) ? p2i_still_n + 1 : 0;
        if (p2i_still_n == 200)
            $fatal(1, "P2I STILL: the processor stands still on the repeating word %03x (EIP %08x, COUNTR %08x)", uc_addr, EIP, COUNTR);
    end
final if (p2i_rptf_n + p2i_rptf_e > 0)
    $display("[z486] rptflt coverage: clocks with a repeat word left and a count, behind a fault %0d, at an event's start %0d", p2i_rptf_n, p2i_rptf_e);
// synthesis translate_on
`Z486_NO_PRUNE reg [2:0] early_kind_probe_r;
wire [5:0]  uc_source_shift;
wire [3:0]  uc_shift_source_class;
wire [8:0]  uc_shift_src_oh;        // P2i Lab (shsrc): the shifter's source, one bit each (ucode_rom.sv)
wire [1:0]  uc_shift2_source;
wire        uc_is_shift2;
wire        uc_shift_captured;      // P2i Lab: the shifter's captured-source decode, registered
wire [4:0]  uc_shift_pre;           // P2i Lab (shclass): the shifter's operand terms, registered
wire        uc_shift_uc_carry;
wire [5:0]  uc_alu_src_shift;
wire [11:0] uc_shift_alu_oh;        // P2i Lab (shalu): the shifter's ALU operand, one bit each (ucode_rom.sv)
wire [6:0]  uc_aluop_shift;
wire [1:0]  uc_shift_sigma_sel;
wire [6:0]  uc_alu_op_sel;          // pre-decoded ALU op: {from IR, CMP/TEST, op}
wire [2:0]  uc_dly_source;
wire [8:0]  uc_mem_ctrl;
assign      lbas_dr_k = irf_is_dr && ((uc_ind_ctrl[7:5] == 3'd7) || lbdrs_break_sim);                  // P2i Lab (lbdrs)
// synthesis translate_off
longint p2i_lbd_n = 0, p2i_lbd_s = 0;
always @(posedge clk) if (reset_n && uc_active) begin
    if ((uc_buscode == BUSOP_LBAS) && (lbas_dr_k !== (irf_is_dr && (uc_dest == DEST_IRF))))
        $fatal(1, "P2I LBDRS MISMATCH: word %03x (destination %02x, COUNTR %02x) reads a debug register back %b", uc_addr, uc_dest, COUNTR[6:0], lbas_dr_k);
    if (uc_exec && (uc_buscode == BUSOP_LBAS) && lbas_dr_k) p2i_lbd_n <= p2i_lbd_n + 1;
    if (uc_exec && (uc_buscode == BUSOP_LBAS) && irf_is_dr && !lbas_dr_k) p2i_lbd_s <= p2i_lbd_s + 1;
end
final $display("[z486] lbdrs coverage: debug registers read back %0d, another word's readback with such a number in COUNTR %0d", p2i_lbd_n, p2i_lbd_s);
// synthesis translate_on
wire [8:0]  uc_seg_pre;             // P2i Lab (segpre): the word's segment target, predecoded (ucode_rom.sv)
wire [2:0]  uc_em_pre;              // P2i Lab (effpre): what the word says of the address size, predecoded (ucode_rom.sv)
wire [5:0]  uc_xd_pre;              // P2i Lab (xdpre): the descriptor register that the word reads, predecoded (ucode_rom.sv)
reg         seg_mrm_ss_r = 1'b0;    // P2i Lab (effpre): that segment is SS
reg  [2:0]  seg_mrm_r = 3'd3;       // P2i Lab (xdpre): the segment of the executing instruction's ModR/M address
wire [2:0]  uc_alu_src_pre;         // P2i Lab (alusrc): the word's ALU source is {OPR_R, DSTREG, SRCREG}
wire [7:0]  uc_src_pre;             // P2i Lab (srcsel): what the word's source field is (ucode_rom.sv, src_pre_predecode)
wire [2:0]  irf_ix;                 // P2i Lab (irfix): the register that COUNTR names at the next word (data_unit.sv)
wire [2:0]  uc_src_ix;              // P2i Lab (srccpy): copies of the source field for the data unit
wire [27:0] uc_src_tree;                // P2i Lab (srcoh)
wire [2:0]  uc_alu_ix;              // P2i Lab (alucpy): copies of the ALU source's field for the data unit
wire [5:0]  uc_alu_tree;
wire [1:0]  uc_wr_sel;              // P2i Lab (xraw): the data of a write are {OPR_R, the word's own source}
wire [14:0] uc_wdst;                // P2i Lab (segwt, gpdst): what the word writes, predecoded (ucode_rom.sv, wdst_predecode)
wire [3:0]  uc_cnt_seg;             // P2i Lab (segwt): the segment that COUNTR names
wire [8:0]  uc_xw;                  // P2i Lab (xwpre): what the word is to the x87 and to the segment check (ucode_rom.sv, xw_predecode)
wire        uc_eip_w;               // P2i Lab (eipword): the word writes EIP by its operand's size (ucode_rom.sv)
wire [31:0] uc_ivs;                 // P2i Lab (ivsrc): what the word adds to make an address (z486_pkg.sv, ivs_predecode);
wire [31:0] iv_a, iv_b;             //   its two operands (data_unit.sv),
wire [15:0] iv_xa, iv_xb;           //   their bits 31:16 for the linear address,
wire        iv_m16;                 //   and whether that one has a 16-bit offset (address_unit.sv)
wire        uc_fpu_f8;
wire        uc_force_word;
wire        microcode_rom_ce;
wire [2:0]  d2_kind;

// Decode the shifter source one cycle ahead (q_mem leads the executing uop).
function automatic [1:0] shift2_source_next_decode(input [5:0] source);
    case (source)
        SRC_TMPC:   shift2_source_next_decode = 2'd0;
        SRC_TMPE:   shift2_source_next_decode = 2'd1;
        SRC_SIGMA:  shift2_source_next_decode = 2'd2;
        SRC_SRCREG: shift2_source_next_decode = 2'd3;
        default:    shift2_source_next_decode = 2'd0;
    endcase
endfunction
// P2i Lab: the same decodes of each ROM port's word, pb_slot selecting after them (timing study
// esp-seg-3). uc_next = pb_slot ? uc_next_b : uc_next_a, and a decode of a 2:1 mux is the 2:1 mux
// of the decodes: the old values on every cycle, but pb_slot no longer goes through the ROM
// output mux and the decodes. The data unit selects the 2-bit source class with pb_slot, in
// front of its unchanged capture case.
wire       uc_next_a_captures = (uc_next_a[17:11] == ALUJMP_SHIFT2) ||
                                ((uc_next_a[17:11] == ALUJMP_SHIFT) &&
                                 (uc_next_a[23:18] == SRC_SRCREG));
wire       uc_next_b_captures = (uc_next_b[17:11] == ALUJMP_SHIFT2) ||
                                ((uc_next_b[17:11] == ALUJMP_SHIFT) &&
                                 (uc_next_b[23:18] == SRC_SRCREG));
// P2i Lab (sh2a, timing only, 2026-12-20): port B gives an instruction's first word only, and no first word reads a captured operand: a
// one-word shift's reads its register (sh1c), and SHIFT2's other words and the two SRCREG shifts come behind another word of their
// routine. So port A's word alone says what to capture; with port B's word the capture is dead. The slot's choice, one of the latest
// signals of the decode stage, stood in front of the operand's select. Checks "P2I SH2A", and the captured operand's own in
// shifter.sv. +p2i_sh2a_break (simulation only, a broken version for them): port B's word says it.
logic      sh2a_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_sh2a_break")) sh2a_break_sim = 1'b1;
// synthesis translate_on
wire       uc_next_captures_shift_source = sh2a_break_sim ? uc_next_b_captures : uc_next_a_captures;
wire [1:0] uc_next_a_shift2_source = shift2_source_next_decode(uc_next_a[23:18]);
wire [1:0] uc_next_b_shift2_source = shift2_source_next_decode(uc_next_b[23:18]);
// synthesis translate_off
// P2i Lab: the old decodes of the selected word (uc_next), compared every cycle with what the
// data unit uses: the capture enable at its port and the source class its capture case selects
// on, read inside it (so a crossed connection or a wrong select there is caught too). That case
// is unchanged, so the same class gives the same capture value.
wire       uc_next_is_shift2 = uc_next[17:11] == ALUJMP_SHIFT2;
wire       uc_next_is_src_shift =
    (uc_next[17:11] == ALUJMP_SHIFT) &&
    (uc_next[23:18] == SRC_SRCREG);
wire       p2i_old_next_captures = uc_next_is_shift2 ||
                                   uc_next_is_src_shift;
wire [1:0] uc_next_shift2_source = shift2_source_next_decode(uc_next[23:18]);
always @(posedge clk)
    if (reset_n) begin
        if (!pb_slot && (data_unit_inst.shift2_next_valid !== p2i_old_next_captures))                 // (sh2a: port A's word)
            $fatal(1, "P2I PBSLOT MISMATCH: capture enable %0d old %0d (pb_slot %0d uc_addr %03x)",
                   data_unit_inst.shift2_next_valid, p2i_old_next_captures, pb_slot, uc_addr);
        if (!pb_slot && (data_unit_inst.shift2_next_source !== uc_next_shift2_source))
            $fatal(1, "P2I PBSLOT MISMATCH: capture source %0d old %0d (a %0d b %0d sel_b %0d uc_addr %03x)",
                   data_unit_inst.shift2_next_source, uc_next_shift2_source,
                   data_unit_inst.shift2_next_source_a, data_unit_inst.shift2_next_source_b,
                   data_unit_inst.shift2_next_sel_b, uc_addr);
    end
// synthesis translate_on

// synthesis translate_off
// "P2I SH2A": an instruction's first word reads no captured operand
longint p2i_sh2a_n = 0;
always @(posedge clk) if (reset_n && uc_exec && i_first && ((uc_aluop == ALUJMP_SHIFT2) ||
                                                           ((uc_aluop == ALUJMP_SHIFT) && (uc_source == SRC_SRCREG)))) begin
    p2i_sh2a_n <= p2i_sh2a_n + 1;
    if ((uc_aluop != ALUJMP_SHIFT2)
`ifdef P2I_CORE_FAST
        || !sh1c_fw_r
`else
        || 1'b1
`endif
       )
        $fatal(1, "P2I SH2A: the first word %03x of %02x reads a captured operand", uc_addr, i.opcode);
end
final $display("[z486] sh2a coverage: first words that are a one-word shift's %0d", p2i_sh2a_n);
// synthesis translate_on
// synthesis translate_off
// The immutable Intel ROM has only two plain SHIFT words whose source is
// SRCREG. They are the signed bit-index scaling steps for BT and BTS/BTR/BTC.
always @(posedge clk)
    if (reset_n && uc_exec && (uc_aluop == ALUJMP_SHIFT) &&
        (uc_source == SRC_SRCREG) &&
        (uc_addr != 12'h136) && (uc_addr != 12'h14F))
        $fatal(1, "UNCAPTURED SRCREG SHIFT: uc_addr=%03x", uc_addr);
// synthesis translate_on


//=============================================================================
// Unit 1: Prefetch queue and Bus Interface
//=============================================================================
wire [31:0] pf_flush_addr;          // Prefetch flush address
wire [31:4] pf_flush_next_line;     // P2i Lab (fl16): pf_flush_addr[31:4] + 1, from its own adders

// P2i Lab (a20r, timing only, 2026-12-20): the A20 gate stands in front of the L1's comparison of the physical address, and came from the
// keyboard controller's register, over the chip. It changes only by an I/O write, and the instruction behind an OUT issues after the write's
// answer: a register here, a clock later, gives every access the gate that it had. The target lines' event (spkill_a20_r) goes with it.
`Z486_KEEP reg a20_r;
always_ff @(posedge clk) a20_r <= a20_enable;
// P2i Lab (ramin, 2026-12-23): the installed RAM's size goes to every place that tells a page's class (z486_pkg.sv is_device_page): what
// lies beyond it is never kept in the data cache. Checks "P2I RAMIN" (l1_cache.sv) and "P2I DINSRC" (below). +p2i_ramin_off (simulation):
// as before, the frame buffer alone. +p2i_ramin_break=N (simulation only, broken versions): the old class remains 1, in the cache's own
// test of a probe's address; 2, in the TLB and the paging unit; 3, in the direct stores (seen only from 128 MB up: there such a store finds
// the line of the RAM below, by its 27-bit tag, and changes it).
logic       ramin_off_sim = 1'b0;
logic [1:0] ramin_break_sim = 2'd0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_ramin_off")) ramin_off_sim = 1'b1;
    if (!$value$plusargs("p2i_ramin_break=%d", ramin_break_sim)) ramin_break_sim = 2'd0;
end
// synthesis translate_on
`Z486_KEEP reg [1:0] ram_size_r;             // (a setting of the board: a register of the core's own behind its long wires)
always @(posedge clk) ram_size_r <= ram_size;
wire  [2:0] ramin_dc = {!ramin_off_sim && (ramin_break_sim != 2'd1), ram_size_r};
logic       a20cls_off_sim = 1'b0;                // P2i Lab (a20cls): bit 3, the A20 gate is off (z486_pkg.sv is_device_page)
// synthesis translate_off
initial if ($test$plusargs("p2i_a20cls_off")) a20cls_off_sim = 1'b1;
// synthesis translate_on
wire  [3:0] ramin_pg = {!a20_r && !a20cls_off_sim, !ramin_off_sim && (ramin_break_sim != 2'd2), ram_size_r};
wire  [3:0] ramin_da = {!a20_r && !a20cls_off_sim, !ramin_off_sim && (ramin_break_sim != 2'd3), ram_size_r};
// synthesis translate_off
// "P2I DINSRC": the Fast core takes a missing dword from the memory's own output (dinmem, dinopr): it must be the system's answer
longint p2i_dsrc_n = 0, p2i_dsrc_x = 0;
always @(posedge clk) if (reset_n && (DIN_MEM != 0)) begin
    if (dcache_fill_now && dcache_vipt_fill_resp_valid && (din_mem !== din))
        $fatal(1, "P2I DINSRC MISMATCH: a line's dword comes, the system says %08x, the memory's output %08x", din, din_mem);
    if (dcache_fill_now && dcache_vipt_fill_resp_valid) p2i_dsrc_n <= p2i_dsrc_n + 1;
    if (resp_valid && (din_mem !== din)) p2i_dsrc_x <= p2i_dsrc_x + 1;
end
final if (DIN_MEM != 0)
    $display("[z486] dinsrc coverage: dwords taken from the memory's output %0d, answers of the system that are not on it %0d", p2i_dsrc_n, p2i_dsrc_x);
// synthesis translate_on
memory #(
    .PROTECT_UMA_ROM(PROTECT_UMA_ROM),
    .ENABLE_SHARED_MAILBOX(ENABLE_SHARED_MAILBOX),
    .DCACHE_SET_BITS(DCACHE_SET_BITS),
    .DCACHE_LINE_WRAP(DCACHE_LINE_WRAP),
    .ICACHE_SET_BITS(ICACHE_SET_BITS),
    .ENABLE_X87(ENABLE_X87),
    .ENABLE_DEVICE_MMIO(ENABLE_DEVICE_MMIO),
    .DEVICE_MMIO_MASK(DEVICE_MMIO_MASK)
) memory_inst (
    .clk(clk),
    .reset_n(reset_n),
    .a20_enable(a20_r),                          // P2i Lab (a20r)
    .cache_enable(!cache_off_req && !cache_off_sim),
    .x87_off(x87_off),
    .device_mmio_enable(device_mmio_enable),
    .device_mmio_base(device_mmio_base),
    .ramin(ramin_dc),                            // P2i Lab (ramin)

    .dcache_req_valid(dcache_req_valid),
    .dcache_req_phys_addr_raw(dcache_req_phys_addr_raw),
    .dcache_req_preread_offset(dcache_req_preread_offset),
    .dcache_req_preread_priority(dcache_req_preread_priority),
    .dcache_req_write(dcache_req_write),
    .dcache_req_be(dcache_req_be),
    .dcache_req_wdata(dcache_req_wdata),
    .dcache_direct_wdata(dcache_direct_wdata),
    .store_wdata_live(mem_wdata),           // P2i Lab (stdat)
    .store_wd_own(store_wd_own), .store_wd_dest(dest_value), .store_wd_rest(store_wd_rest),   // P2i Lab (stnear)
    .dcache_wd_live(dcache_wd_live),
    .dcache_wd_off(dcache_wd_off),
    .dcache_wd_size(dcache_wd_size),
    .fast_store_other(fast_store_other),
    .fast_store_off(fast_store_off),
    .dcache_req_is_io(dcache_req_is_io),
    .dcache_req_is_inta(dcache_req_is_inta),
    .dcache_req_is_x87(dcache_req_is_x87),
    .dcache_req_is_vga_mem(dcache_req_is_vga_mem),
    .dcache_req_c(dcache_req_c),   // P2i Lab (tlbway)
    .dcache_req_v(dcache_req_v),
    .dcache_rq_reg_c(dcache_rq_reg_c),
    .dcache_rq_reg_v(dcache_rq_reg_v),
    .dcache_rq_reg_wr(dcache_rq_reg_wr),
    .dcache_rq_io(dcache_rq_io),
    .dcache_rq_x87(dcache_rq_x87),
    .dcache_rq_tlb(dcache_rq_tlb),
    .dcache_rq_tlb_frame(dcache_rq_tlb_frame),
    .dcache_rq_oth_frame(dcache_rq_oth_frame),
    .dcache_rdy_rd(dcache_rdy_rd),
    .dcache_rdy_wr(dcache_rdy_wr),
    .dcache_rdy_x(dcache_rdy_x),
    .dcache_rdy_xwr(dcache_rdy_xwr),
    .dcache_req_mmio(dcache_req_mmio),
    .dcache_rq_reg_acc(dcache_rq_reg_acc),
    .dcache_rq_done(dcache_rq_done),
    .dcache_req_accepted(dcache_req_accepted),
    .dcache_req_complete(dcache_req_complete),
    .dcache_rq_done_mem(dcache_rq_done_mem),         // P2i Lab (walkend)
    .dcache_rq_end_o(dcache_rq_end_o),               // P2i Lab (msend)
    .dcache_read_complete(dcache_read_complete),
    .dcache_rdata(dcache_rdata),
    .dcache_rd_sink(dcache_rd_sink),
    .dcache_rdata_normal(dcache_rdata_normal),
    .dcache_rd_normal_done(dcache_rd_normal_done),
    .dcache_rd_bus(dcache_rd_bus),             // P2i Lab (oprlate)
    .dcache_rd_din(dcache_rd_din),
    .dcache_rd_cache(dcache_rd_cache),
    .fast_store_valid(fast_store_valid),
    .fast_store_yield(fast_store_yield),
    .fast_store_vnf(fast_store_vnf),
    .fast_store_phys_addr_raw(fast_store_phys),     // P2i Lab (stown)
    .fast_store_own(fast_store_own),
    .fast_store_be(fast_store_be),
    .fast_store_wdata(fast_store_wdata),
    .fast_store_accepted(fast_store_accepted),
    .fmv_vid_wr(fmv_vid_wr), .fmv_vid_push(fmv_vid_push), .fmv_vid_addr(fmv_vid_addr), .vwq_full(vwq_full),       // P2i Lab (fmvid)
    .st_vid_push(st_vid_push), .st_vid_own(paging_demand_idle),                                                         // P2i Lab (vst)
    .dcache_wr_ready(dcache_wr_ready),
    .dcache_vipt_probe_valid(dcache_vipt_probe_valid),
    .dcache_vipt_probe_d2(dcache_vipt_probe_d2),
    .dcache_vipt_pra_sum(iml_m[11:0]), .dcache_vipt_pra_oth(dcache_vipt_pra_oth), .dcache_vipt_pra_ea(dcache_vipt_pra_ea),   // P2i Lab (prad)
    .dcache_vipt_pra_iss(iss_dc), .dcache_vipt_pra_ld(dcache_vipt_pra_ld),      // P2i Lab (issdc)
    .dcache_vipt_probe_offset(dcache_vipt_probe_offset),
    .dcache_vipt_probe_ready(dcache_vipt_probe_ready),
    .dcache_vipt_probe_accepted(dcache_vipt_probe_accepted),
    .dcache_vipt_probe_direct_accepted(dcache_vipt_probe_direct_accepted),
    .dcache_vipt_probe_share_cand(dcache_vipt_probe_share_cand),   // P2i Lab (pshare)
    .dcache_vipt_share_eq_q(dcache_vipt_share_eq_q),
    .dcache_vipt_resolve_valid(dcache_vipt_resolve_valid),
    .dcache_vipt_resolve_phys_addr_raw(dcache_vipt_resolve_phys_addr),
    .dcache_vipt_resolve_phys_a_raw(dcache_vipt_resolve_phys_a),   // P2i Lab (tlbsel)
    .dcache_vipt_resolve_phys_b_raw(dcache_vipt_resolve_phys_b),
    .dcache_vipt_resolve_sel_a(dcache_vipt_resolve_sel_a),
    .dcache_vipt_resolve_hit(dcache_vipt_resolve_hit),
    .dcache_vipt_hit_core(dcache_vipt_hit_core),
    .dcache_vipt_resolve_data(dcache_vipt_resolve_data),
    .dcache_vipt_res_lane(dcache_vipt_res_lane),   // P2i Lab (hvfold)
    .dcache_vipt_res_tb(dcache_vipt_res_tb),
    .dcache_vipt_res_ba(dcache_vipt_res_ba),
    .dcache_vipt_res_bb(dcache_vipt_res_bb),
    .dcache_vipt_resolve_fill(dcache_vipt_resolve_fill),
    .dcache_nl_on(fmv_nl_r),                   // P2i Lab (nlm)
    .dcache_vipt_fill_start(dcache_vipt_fill_start),
    .dcache_vipt_miss_retry(dcache_vipt_miss_retry),
    .dcache_fill_wr_open(dcache_fill_wr_open),
    .dcache_vipt_fill_resp_valid(dcache_vipt_fill_resp_valid),
    .dcache_vipt_fill_resp_data(dcache_vipt_fill_resp_data),
    .dcache_fill_now(dcache_fill_now), .dcache_fill_sq_be(dcache_fill_sq_be),                    // P2i Lab (dinmem)
    .dcache_fill_sq_data(dcache_fill_sq_data), .dcache_fill_dout_r(dcache_fill_dout_r),

    .x87_req_selected(x87_req_selected),
    .x87_req_accepted(x87_req_accepted),
    .x87_req_complete(x87_req_complete),
    .x87_read_complete(x87_read_complete),
    .x87_rdata(x87_rdata),

    .icache_req_valid(icache_req_valid),
    .icache_req_phys_addr_raw(icache_req_phys_addr_raw),
    .icache_req_accepted(icache_req_accepted),
    .icache_req_complete(icache_req_complete),
    .icache_rdata(icache_rdata),
    .icache_vid_go(pf_vid_go),         // P2i Lab (vidcode, l1_icache.sv)
    .icache_vid_ref(pf_vid),

    .snoop_addr(snoop_addr),
    .snoop_valid(snoop_valid),

    .addr(addr),
    .be(be),
    .burstcount(burstcount),
    .line_read(line_read),
    .req_src_v(req_src_v),              // P2i Lab (ramsel)
    .req_src_x(req_src_x),
    .req_src_d(req_src_d),
    .req_src_i(req_src_i),
    .req_src_xl(req_src_xl),            // P2i Lab (bisel)
    .req_src_dl(req_src_dl),
    .req_src_il(req_src_il),
    .din(din),
    .line_din(line_din),
    .dout(dout),
    .valid(valid),
    .ready(ready),
    .write(write),
    .io(io),
    .resp_valid(resp_valid),
    .line_resp_valid(line_resp_valid),
    .posted(posted),                           // P2i Lab (vpost)
    .post_ready((POST_BUS != 0) && post_ready),
    .inta(inta),
    // P2i Lab: the accesses for the 486 board model (bus486, by the pacer)
    .bm_rd_v(bm_rd_v),
    .bm_rd_line(bm_rd_line),
    .bm_rd2_v(bm_rd2_v),
    .bm_rd2_line(bm_rd2_line),
    .bm_wr_v(bm_wr_v),
    .bm_code_v(bm_code_v),
    .bm_code_line(bm_code_line),
    .bm_unc_v(bm_unc_v),
    .bm_unc_wr(bm_unc_wr),
    .bm_unc_io(bm_unc_io)
);

// P2i Lab: no sequential prefetch between the issue of a CALL / JMP r/m (FF /2 near CALL, /3 far
// CALL, /4 near JMP, /5 far JMP; register and memory forms, any prefix but 0F) and its flush
// (study cj-6). Such an instruction always ends in a PREF (its own, or the handler's after a
// fault or exception, the #UD of the mod-3 far forms and of LOCK included) before anything after
// it can issue, so its fall-through is never executed; a sequential fetch launched for it is
// wasted, and one still in flight at the PREF makes the target fetch wait (a queued redirect).
// The flag is set at the issue and cleared at the flush, at a fault or an interrupt entry, and by
// the issue of any other instruction. A register: it reaches pf_can_fetch with no logic depth
// (decq_has_jmp_call does the same for JMP / CALL rel from D1 and D2).
reg        ind_xfer_r;
wire       ind_xfer_issue = !i_bus.has_0f && (i_bus.opcode == 8'hFF) &&
                            ((i_bus.modrm[5:4] == 2'b01) || (i_bus.modrm[5:4] == 2'b10));
`Z486_KEEP_NODE wire ind_xfer_end = q_flush || any_fault || interrupt_entry;       // P2i Lab (flfree): a gate of its own, near the register
always_ff @(posedge clk or negedge reset_n) begin
    if (!reset_n)                                     ind_xfer_r <= 1'b0;
    else if (ind_xfer_end)                            ind_xfer_r <= 1'b0;
    else if (i_issue)                                 ind_xfer_r <= ind_xfer_issue;
end

// Prefetch Unit: 16-byte circular buffer
prefetch #(.RESET_CS_BASE(RESET_CS_BASE)) prefetch_inst (            // P2i Lab (romlow)
    .clk(clk),
    .reset_n(reset_n),
    // Queue output to decoder
    .k1q(k1q),
    .k1q_early(k1q_early),
    .k1q_early_fl(k1q_early_fl),
    .k1q_pre_b0_q(k1q_pre_b0_q),  // P2i Lab (grpsrc)
    .k1q_pre_b0_r(k1q_pre_b0_r),
    .k1q_rom_q(k1q_rom_q), .k1q_rom_r(k1q_rom_r), .k1q_rom_fl(k1q_rom_fl),   // P2i Lab (rombyt)
    .k1q_pre_b0_f(k1q_pre_b0_f),
    .k1q_pre_lo_n(k1q_pre_lo_n),  // P2i Lab (romln)
    .k1q_pre_lo_r(k1q_pre_lo_r),
    .k1q_pre_tgt(k1q_pre_tgt),
    .k1q_pre_fl(k1q_pre_fl),
    .k1p_one_raw(k1p_one_raw), .k1q_none(k1q_none), .k1q_few(k1q_few),       // P2i Lab (d1stay)
    .k1q_len(k1q_len), .k1p_lp(k1p_lp),                                      // P2i Lab (len2g)
    .k1q_pfh(k1q_pfh), .k1q_pfh66(k1q_pfh66), .k1q_blk(k1q_blk), .k1q_pfu(k1q_pfu), .k1p_pfc8(k1p_pfc8),                   // P2i Lab (pfxh)
    .k1q_avail(k1q_avail),
    .k1p_adv(k1p_adv),
    .k1p_preread_adv(k1p_preread_adv),
    .k1p_hold_req(k1p_hold_req),  // P2i Lab
    .k1p_pre_one(k1p_pre_one),    // P2i Lab (presel)
    .k1p_pre_hand(k1p_pre_hand),
    .k1p_pre_hadv(k1p_pre_hadv),
    .k1p_pre_ha(k1p_pre_ha),      // P2i Lab (advsum)
    .k1p_pre_hb(k1p_pre_hb),
    .i_issue(iss_pf),             // P2i Lab: the last select of the D1 window (isscopy)
    .i_stop(iss_stop_fe), .i_iss_x(iss_px),    // P2i Lab (gostop): the issue in two parts (hubs)
    .k2q(k2q),
    .k2q_avail(k2q_avail),
    .k2p_off(dec_lit_off),
    .k2p_lit(k2p_lit), .k2p_sz(k2p_sz), .k2p_two(k2p_two),                   // P2i Lab (k2sel)
    .q_full(pf_full),
    .pop_now(dec_pop_now),
    .pop_len(dec_pop_len),
    // Flush
    .q_flush(q_flush_fe),
    .pf_flush_addr(pf_flush_addr),
    .fl_st(flush_hs || ret_early || bt_rp_r), .fl_stall(stall_k), .fl_wd(flush_wd || bt_v_r), .fl_br(branch_redirect_pf), .fl_brd(early_redirected),     // P2i Lab (flown): its terms (pqown)
    .pf_flush_next_line(pf_flush_next_line),   // P2i Lab (fl16)
    // Toggle interface to paging unit
    .pf_req_toggle(pf_req_toggle),
    .pf_linear_addr(pf_linear_addr),
    .pf_redirect_queued(pf_redirect_queued),
    .pf_ack_toggle(pf_ack_toggle),
    .pf_rdata(pf_rdata),
    .pf_fault(pf_fault),
    .pf_fault_code(pf_fault_code),
    .pf_fault_addr(pf_fault_addr),
    .pf_vid(pf_vid),                   // P2i Lab (vidcode)
    .pf_vid_go(pf_vid_go),
    // A retained fetch fault becomes precise once older instructions retire.
    // P2i Lab (fetchord, 2026-12-22): behind the single step, the breakpoints and the interrupt of the boundary in front of it (it
    // came with them, in the clock behind the boundary, and took their place). With breakpoints armed the boundary is an idle point.
    .fetch_blocked(decoder_fetch_blocked &&
                   (evfix_off_sim[2] ? (!uc_active || (i_rni_delay && !stall)) :
                    dbg_armed_mode ? dbg_issue_ok
                                   : (!uc_active || (i_rni_delay && !stall && !(interrupt_deliverable && !single_step)))) &&
                   !(data_page_fault && !dpfirst_off_sim && !dpfirst_break_sim)),         // P2i Lab (dpfirst, below)
    .ifetch_fault(ifetch_page_fault),
    .ifetch_fault_code(ifetch_fault_code),
    .ifetch_fault_addr(ifetch_fault_addr),
    // Control
    .pf_suspend(page_fault),
    .halt_speculative(decq_has_jmp_call),
    .halt_ind_xfer(ind_xfer_r),    // P2i Lab: CALL / JMP r/m issued, not yet flushed
    .pf_ask_again(pf_tabs_now || pf_tabs_r),   // P2i Lab (pfagain)

    // z486 speculative branch-target line
    .spec_req(pf_spec_req),
    .spec_linear(spec_target_lin),
    .spec_cmp_cs(spec_cmp_cs),
    .spec_cmp_el(spec_cmp_el),
    .spec_cmp_disp(spec_cmp_disp),
    .spec_cmp_rsb(spec_cmp_rsb),
    .spec_cmp_d32(spec_cmp_d32),
    .spec_cmp_ret(spec_cmp_ret),
    .spec_owner(pf_spec_owner_r),
    .spec_store_valid(pf_spec_store),
    .spec_store_linear(pf_spec_store_linear),
`ifdef P2I_CORE_FAST
    .tl_rd(pf_tl_rd),                  // P2i Lab (tline)
    .tl_tgt(pf_tl_tgt),                // P2i Lab (rmw2)
    .spec_nofetch(d2_bjh_nt || bt_v_r), .bt_v(bt_v_r), .bt_h(bt_h), .bt_d(d1_bgd), .bt_l((brt1_break_sim == 3'd1) ? 3'd2 : d1_bgl), .bt_page(bt_page), .bt_near(bt_near), .bt_t(bt_t),
    .spec_drop(spec_owner_release),
    .tl_user(tl_user_r ^ tluser_break_sim),                        // P2i Lab (tluser)
    .tl_user_now(cpl == 2'd3),
    .tl_puser(pf_cpl == 2'd3),                                     // P2i Lab (pfcpl)
    .tl_kill_all(pf_tl_kill_all),
    .bjh_ridx(pf_bjh_ridx),
    .dtc_ra(dtc_ra), .dtc_rel(dtc_rel), .dtc_t(dtc_t), .dtc_hit(dtc_hit),       // P2i Lab (dtc)
    .dtc_clr(dtc_clr), .dtc_clr_i(dtc_clr_i), .dtc_sel(dtc_sel_f), .dtc_sel_p(dtc_sel_p), .dtc_end(dtc_end),      // (dtcmode, dtpar)
    .dtx_x(dtx_x), .dtx_kw(dtx_kw), .dtx_two(dtx_two),                          // P2i Lab (dtx)
`endif
    .spec_global_kill(pf_spec_global_kill)
);

// synthesis translate_off
// P2i Lab (spopen): "P2I SPOPEN": what the load unit believes of the store that waits in the data cache, against the cache's state
always @(posedge clk)
    if (reset_n && (data_access_inst.spre_c1_r !== ((memory_inst.cache_unit_inst.dcache_inst.state == 3'd5) && !memory_inst.cache_unit_inst.dcache_inst.spre_def_r)))
        $fatal(1, "P2I SPOPEN MISMATCH: the load unit says %b, the data cache is in state %0d (second clock %b)", data_access_inst.spre_c1_r,
               memory_inst.cache_unit_inst.dcache_inst.state, memory_inst.cache_unit_inst.dcache_inst.spre_def_r);
// P2i Lab: SMC check (TAG SMC, "P2I SMC MISMATCH"). A branch-target line of the prefetch (the
// active copy prefetch_inst.spec_line, and the victim spec_b_line it can swap in) that seeds the
// queue must hold what memory holds: a 486 runs, after a jump, the bytes every earlier store
// left. This mirror follows each copy without the prefetch's own store compares: where it came
// from (the physical line of the I-cache request that returned it, l1_icache req_addr_r) and
// what memory holds there now (the returned line, then every CPU store to that physical line as
// the I-cache receives it, cache_unit icache_write_patch_*). An external write (snoop) makes both
// copies unknown (the prefetch drops both a cycle later). The copies move where prefetch.sv's
// register block moves spec_line and spec_b_line (the fill of an in-flight or adopted target
// fetch, the swap, the move to the victim), whatever their validity bits say: validity is what
// is checked. At every flush that seeds the queue from the buffered active line
// (spec_flush_hit without spec_data_now), the words it seeds (from spec_off) must equal the
// mirror's. The mirror is cleared while reset_n is low and written only from the core's own
// signals: the testbench's register writes after reset release do not reach it.
`ifdef P2I_CORE_FAST
// P2i Lab (tline), the Fast core: the same mirror for the target lines (prefetch.sv tl_ram0, tl_ram1),
// for the answer that the RAMs' outputs hold (read in D2, used by the flush), and for the line
// fetched for a branch (spec_line). "P2I TLINE (c)": the words a flush seeds are what memory holds.
logic [255:0] p2i_tlm_k = '0;                 // the target lines, by linear bits 11:4
logic [27:0]  p2i_tlm_l [0:255];
logic [127:0] p2i_tlm_m [0:255];
logic [1:0]        p2i_tlh_k;                 // the answer: [1] the RAM of the lines with bit 4 set
logic [1:0][27:0]  p2i_tlh_l;
logic [1:0][127:0] p2i_tlh_m;
logic         p2i_tls_k;                      // spec_line
logic [27:0]  p2i_tls_l;
logic [127:0] p2i_tls_m;
wire          p2i_smc_pv   = memory_inst.cache_unit_inst.icache_write_patch_valid;
wire [31:0]   p2i_smc_pa   = memory_inst.cache_unit_inst.icache_write_patch_addr;
wire [31:0]   p2i_smc_pd   = memory_inst.cache_unit_inst.icache_write_patch_data;
wire [3:0]    p2i_smc_pb   = memory_inst.cache_unit_inst.icache_write_patch_be;
// line m of physical line l with this clock's store
function automatic [127:0] p2i_tl_st(input [27:0] l, input [127:0] m);
    begin
        p2i_tl_st = m;
        if (p2i_smc_pv && (l == p2i_smc_pa[31:4]))
            for (int b = 0; b < 4; b++)
                if (p2i_smc_pb[b])
                    p2i_tl_st[int'(p2i_smc_pa[3:2]) * 32 + b * 8 +: 8] = p2i_smc_pd[b * 8 +: 8];
    end
endfunction
wire [27:0]   p2i_tl_fl  = memory_inst.cache_unit_inst.icache_inst.p2i_icap_addr[31:4];
wire [31:0]   p2i_tl_t   = prefetch_inst.tl_t_r;
wire [1:0][127:0] p2i_tl_q = {prefetch_inst.tl_q1[127:0], prefetch_inst.tl_q0[127:0]};
wire [1:0][7:0]   p2i_tl_ra = {{prefetch_inst.tl_ra1, 1'b1}, {prefetch_inst.tl_ra0, 1'b0}};
always @(posedge clk) begin
    if (!reset_n || snoop_valid) begin         // an external write: unknown
        p2i_tlm_k <= '0;
        p2i_tlh_k <= 2'b00;
        p2i_tls_k <= 1'b0;
    end else begin
        if (p2i_smc_pv && (p2i_tlm_l[p2i_smc_pa[11:4]] == p2i_smc_pa[31:4]))
            p2i_tlm_m[p2i_smc_pa[11:4]] <= p2i_tl_st(p2i_smc_pa[31:4], p2i_tlm_m[p2i_smc_pa[11:4]]);
        // (a fill gives way to a store's end on the same RAM's write port: the entry keeps its line)
        if (prefetch_inst.tl_fill && !(pf_linear_addr[4] ? prefetch_inst.tl_end1 : prefetch_inst.tl_end0)) begin
            p2i_tlm_k[pf_linear_addr[11:4]] <= 1'b1;
            p2i_tlm_l[pf_linear_addr[11:4]] <= p2i_tl_fl;
            p2i_tlm_m[pf_linear_addr[11:4]] <= p2i_tl_st(p2i_tl_fl, pf_rdata);
        end
        for (int h = 0; h < 2; h++)
            if (pf_tl_rd) begin
                p2i_tlh_k[h] <= p2i_tlm_k[p2i_tl_ra[h]];
                p2i_tlh_l[h] <= p2i_tlm_l[p2i_tl_ra[h]];
                p2i_tlh_m[h] <= p2i_tl_st(p2i_tlm_l[p2i_tl_ra[h]], p2i_tlm_m[p2i_tl_ra[h]]);
            end else
                p2i_tlh_m[h] <= p2i_tl_st(p2i_tlh_l[h], p2i_tlh_m[h]);
        if (prefetch_inst.pf_ack_edge && prefetch_inst.spec_inflight) begin
            p2i_tls_k <= 1'b1;
            p2i_tls_l <= p2i_tl_fl;
            p2i_tls_m <= p2i_tl_st(p2i_tl_fl, pf_rdata);
        end else
            p2i_tls_m <= p2i_tl_st(p2i_tls_l, p2i_tls_m);
    end
    if (reset_n && (q_flush || (bt_turn && !bt_kill)) && prefetch_inst.spec_line_match)
        for (int h = 0; h < 2; h++)
            for (int j = 0; j < 4; j++) begin
                if (prefetch_inst.tl_hit_t && p2i_tlh_k[h] &&
                    ((h[0] == p2i_tl_t[4]) ? (j >= int'(p2i_tl_t[3:2])) : prefetch_inst.tl_hit_n) &&
                    (p2i_tl_q[h][j * 32 +: 32] !== 32'(p2i_tl_st(p2i_tlh_l[h], p2i_tlh_m[h]) >> (j * 32))))
                    $fatal(1, "P2I TLINE (c): flush to %08x seeded from a target line that differs from memory: physical line %07x0 word %0d kept %08x memory %08x",
                           pf_flush_addr, p2i_tlh_l[h], j, p2i_tl_q[h][j * 32 +: 32],
                           32'(p2i_tl_st(p2i_tlh_l[h], p2i_tlh_m[h]) >> (j * 32)));
                if (!prefetch_inst.tl_hit_t && p2i_tls_k && (h == 0) && (j >= int'(p2i_tl_t[3:2])) &&
                    (prefetch_inst.spec_line[j * 32 +: 32] !== 32'(p2i_tl_st(p2i_tls_l, p2i_tls_m) >> (j * 32))))
                    $fatal(1, "P2I TLINE (c): flush to %08x seeded from a fetched line that differs from memory: physical line %07x0 word %0d kept %08x memory %08x",
                           pf_flush_addr, p2i_tls_l, j, prefetch_inst.spec_line[j * 32 +: 32],
                           32'(p2i_tl_st(p2i_tls_l, p2i_tls_m) >> (j * 32)));
            end
end
`else
logic         p2i_smc_a_known, p2i_smc_b_known;
logic [31:4]  p2i_smc_a_line,  p2i_smc_b_line;        // physical lines of the two copies
logic [127:0] p2i_smc_a_mem,   p2i_smc_b_mem;         // what memory holds there now
logic         p2i_smc_an_known, p2i_smc_bn_known;     // next values
logic [31:4]  p2i_smc_an_line,  p2i_smc_bn_line;
logic [127:0] p2i_smc_an_mem,   p2i_smc_bn_mem;
wire          p2i_smc_fill = (q_flush && prefetch_inst.spec_data_now) ||
                             (prefetch_inst.pf_ack_edge && !q_flush &&
                              (prefetch_inst.spec_inflight ||
                               (prefetch_inst.spec_adopted_r && !prefetch_inst.pf_drop_inflight &&
                                !pf_fault)));
wire          p2i_smc_req  = pf_spec_req && !q_flush &&
                             !(prefetch_inst.spec_match_now || prefetch_inst.spec_inflight_match);
wire          p2i_smc_swap = p2i_smc_req && prefetch_inst.spec_b_match;
wire          p2i_smc_move = p2i_smc_req && !prefetch_inst.spec_b_match &&
                             prefetch_inst.spec_valid && !prefetch_inst.spec_poison &&
                             !prefetch_inst.spec_inflight;
wire          p2i_smc_pv   = memory_inst.cache_unit_inst.icache_write_patch_valid;
wire [31:0]   p2i_smc_pa   = memory_inst.cache_unit_inst.icache_write_patch_addr;
wire [31:0]   p2i_smc_pd   = memory_inst.cache_unit_inst.icache_write_patch_data;
wire [3:0]    p2i_smc_pb   = memory_inst.cache_unit_inst.icache_write_patch_be;
function automatic [127:0] p2i_smc_store(input [127:0] line, input [1:0] word,
                                         input [31:0] data, input [3:0] be);
    begin
        p2i_smc_store = line;
        for (int b = 0; b < 4; b++)
            if (be[b])
                p2i_smc_store[int'(word) * 32 + b * 8 +: 8] = data[b * 8 +: 8];
    end
endfunction
always_comb begin
    p2i_smc_an_known = p2i_smc_a_known;
    p2i_smc_an_line  = p2i_smc_a_line;
    p2i_smc_an_mem   = p2i_smc_a_mem;
    p2i_smc_bn_known = p2i_smc_b_known;
    p2i_smc_bn_line  = p2i_smc_b_line;
    p2i_smc_bn_mem   = p2i_smc_b_mem;
    // the copies move as spec_line / spec_b_line do (the swap last, as in prefetch.sv)
    if (p2i_smc_fill) begin
        p2i_smc_an_known = 1'b1;
        // P2i Lab (icap): the accepted request's address (req_addr_r loads in every idle clock)
        p2i_smc_an_line  = memory_inst.cache_unit_inst.icache_inst.p2i_icap_addr[31:4];
        p2i_smc_an_mem   = pf_rdata;
    end
    if (p2i_smc_swap) begin
        p2i_smc_an_known = p2i_smc_b_known;
        p2i_smc_an_line  = p2i_smc_b_line;
        p2i_smc_an_mem   = p2i_smc_b_mem;
    end
    if (p2i_smc_swap || p2i_smc_move) begin
        p2i_smc_bn_known = p2i_smc_a_known;
        p2i_smc_bn_line  = p2i_smc_a_line;
        p2i_smc_bn_mem   = p2i_smc_a_mem;
    end
    // a CPU store reaching the I-cache this cycle (applied to a line returned in this very
    // cycle too: if the returned line already has it, nothing changes)
    if (p2i_smc_pv && (p2i_smc_an_line == p2i_smc_pa[31:4]))
        p2i_smc_an_mem = p2i_smc_store(p2i_smc_an_mem, p2i_smc_pa[3:2], p2i_smc_pd, p2i_smc_pb);
    if (p2i_smc_pv && (p2i_smc_bn_line == p2i_smc_pa[31:4]))
        p2i_smc_bn_mem = p2i_smc_store(p2i_smc_bn_mem, p2i_smc_pa[3:2], p2i_smc_pd, p2i_smc_pb);
    // an external write: unknown
    if (snoop_valid) begin
        p2i_smc_an_known = 1'b0;
        p2i_smc_bn_known = 1'b0;
    end
end
always @(posedge clk) begin
    if (!reset_n) begin
        p2i_smc_a_known <= 1'b0;
        p2i_smc_b_known <= 1'b0;
        p2i_smc_a_line  <= '0;
        p2i_smc_b_line  <= '0;
        p2i_smc_a_mem   <= '0;
        p2i_smc_b_mem   <= '0;
    end else begin
        if (q_flush && prefetch_inst.spec_flush_hit && !prefetch_inst.spec_data_now &&
            p2i_smc_a_known)
            for (int j = 0; j < 4; j++)
                if ((j >= int'(prefetch_inst.spec_off[3:2])) &&
                    (prefetch_inst.spec_line[j * 32 +: 32] !== p2i_smc_a_mem[j * 32 +: 32]))
                    $fatal(1, "P2I SMC MISMATCH: flush to %08x seeded from a buffered line that differs from memory: line %07x0 (physical %07x0) word %0d buffered %08x memory %08x",
                           pf_flush_addr, prefetch_inst.spec_addr, p2i_smc_a_line, j,
                           prefetch_inst.spec_line[j * 32 +: 32], p2i_smc_a_mem[j * 32 +: 32]);
        p2i_smc_a_known <= p2i_smc_an_known;
        p2i_smc_b_known <= p2i_smc_bn_known;
        p2i_smc_a_line  <= p2i_smc_an_line;
        p2i_smc_b_line  <= p2i_smc_bn_line;
        p2i_smc_a_mem   <= p2i_smc_an_mem;
        p2i_smc_b_mem   <= p2i_smc_bn_mem;
    end
end
`endif
// synthesis translate_on

// synthesis translate_off
// P2i Lab: "P2I NOPF" check of ind_xfer_r, every clock edge with reset_n high. (a) The flag is set
// only while the current instruction (i, latched at its issue) is FF /2-/5 without 0F; (e) every
// issue of one sets it; (b) the next instruction never issues with it set and (c) it is never set
// with no microcode running: the instruction ended with its flush, a fault or an interrupt entry
// (otherwise the prefetch would stay held and the next bytes might never come); (d) no
// sequential request while it is set: pf_req_toggle, the prefetch's output, does not change at an
// edge whose cycle had the flag, no flush and no target-line launch (spec_launch); (f) a flush with
// the paging port free and no suspend launches its fetch at that edge (the target fetch is never
// held). The registers below are written only from the core's own signals and cleared while
// reset_n is low; every test is a combinational or one-edge identity on registers the testbench
// does not write, so its writes one time unit after the reset release cannot upset it.
wire p2i_nopf_cur = !i.has_0f && (i.opcode == 8'hFF) &&
                    (i.modrm[5:3] >= 3'd2) && (i.modrm[5:3] <= 3'd5);
wire p2i_nopf_d2  = !i_bus.has_0f && (i_bus.opcode == 8'hFF) &&
                    (i_bus.modrm[5:3] >= 3'd2) && (i_bus.modrm[5:3] <= 3'd5);
reg  p2i_nopf_exp_r = 1'b0;     // an FF /2-/5 issued at the last edge, with no flush, fault, interrupt
reg  p2i_nopf_seq_r = 1'b0;     // the last cycle had the flag, no flush, no target-line launch
reg  p2i_nopf_flfree_r = 1'b0;  // the last cycle flushed with the port free and no suspend
reg  p2i_nopf_req_r = 1'b0;     // pf_req_toggle before the last edge
always @(posedge clk) begin
    p2i_nopf_exp_r    <= reset_n && (i_issue === 1'b1) && (p2i_nopf_d2 === 1'b1) &&
                         (q_flush === 1'b0) && (any_fault === 1'b0) && (interrupt_entry === 1'b0);
    p2i_nopf_seq_r    <= reset_n && (ind_xfer_r === 1'b1) && (q_flush === 1'b0) &&
                         (prefetch_inst.spec_launch === 1'b0);
    p2i_nopf_flfree_r <= reset_n && (q_flush === 1'b1) && (page_fault === 1'b0) &&
`ifdef P2I_CORE_FAST
                         (prefetch_inst.fl_two === 1'b0) &&   // P2i Lab (tline): two lines seeded: no room
`endif
                         (pf_req_toggle === pf_ack_toggle);
    p2i_nopf_req_r    <= pf_req_toggle;
    if (!reset_n) begin
        p2i_nopf_exp_r    <= 1'b0;
        p2i_nopf_seq_r    <= 1'b0;
        p2i_nopf_flfree_r <= 1'b0;
    end else begin
        if ((ind_xfer_r === 1'b1) && (p2i_nopf_cur !== 1'b1))
            $fatal(1, "P2I NOPF MISMATCH: (a) flag set while the instruction is %s%02x /%0d (EIP %08x uc %03x)",
                   i.has_0f ? "0F " : "", i.opcode, i.modrm[5:3], EIP, uc_addr);
        if (p2i_nopf_exp_r && (ind_xfer_r !== 1'b1))
            $fatal(1, "P2I NOPF MISMATCH: (e) FF /%0d issued without setting the flag (EIP %08x)",
                   i.modrm[5:3], EIP);
        if ((ind_xfer_r === 1'b1) && (i_issue === 1'b1))
            $fatal(1, "P2I NOPF MISMATCH: (b) %02x issues while the flag of FF /%0d is set: it ended without a flush (EIP %08x uc %03x)",
                   i_bus.opcode, i.modrm[5:3], EIP, uc_addr);
        if ((ind_xfer_r === 1'b1) && (uc_active !== 1'b1))
            $fatal(1, "P2I NOPF MISMATCH: (c) FF /%0d finished without a flush, no microcode running (EIP %08x)",
                   i.modrm[5:3], EIP);
        if (p2i_nopf_seq_r && (pf_req_toggle !== p2i_nopf_req_r))
            $fatal(1, "P2I NOPF MISMATCH: (d) sequential fetch %08x requested while FF /%0d held the prefetch (EIP %08x uc %03x)",
                   pf_linear_addr, i.modrm[5:3], EIP, uc_addr);
        if (p2i_nopf_flfree_r && (pf_req_toggle === p2i_nopf_req_r))
            $fatal(1, "P2I NOPF MISMATCH: (f) no fetch launched at a flush with the port free (EIP %08x uc %03x)",
                   EIP, uc_addr);
    end
end
// synthesis translate_on

// z486 speculative branch-target fetch
wire [31:0] spec_disp      = i_bus.branch_rel8 ? {{24{i_bus.displacement[7]}}, i_bus.displacement[7:0]}
                                          : i_bus.displacement;
// A 16-bit operand size truncates the new EIP to 16 bits.
wire [31:0] spec_target_sum = EIP + ({27'd0, i_bus.length} + spec_disp);
wire [31:0] spec_target_eip = i_bus.data32 ? spec_target_sum : {16'h0, spec_target_sum[15:0]};
// P2i Lab: the target a relative branch keeps at its issue (ea_reg). When the issue lands on
// a control transfer's final word, the EIP register is not yet the start of the issuing
// instruction (issue_start is): a 16-bit CALL that redirected early writes EIP only in its
// last word, and a relative branch issued there took its target from the caller's EIP
// (MS-DOS: a CALL to a routine that starts with JMP). Formed where issue_start is.
wire [31:0] issue_target_eip;

// Return-address stack: CALL pushes at issue; a direct-load RET predicts its
// target line and keeps it only if the prediction matches.
localparam integer RSB_DEPTH = 4;
reg  [31:0] rsb [0:RSB_DEPTH-1];
reg  [RSB_DEPTH-1:0] rsb_valid;
reg  [1:0]  rsb_top_r;
reg  [31:0] ret_pred_r;                // the issued RET's predicted target
`ifdef P2I_CORE_FAST
reg         ret_open_r;                // P2i Lab (ret1): a direct RET has issued and EIP is not its target yet
`endif
wire        d2_is_call = !i_bus.has_0f &&
                         ((i_bus.rel_branch_kind == REL_BRANCH_CALL) ||
                          ((i_bus.opcode == 8'hFF) && (i_bus.modrm[5:3] == 3'd2)));
wire [31:0] call_return_sum = issue_start + {27'd0, i_bus.length};
wire [31:0] call_return = i_bus.data32 ? call_return_sum : {16'h0, call_return_sum[15:0]};
// P2i Lab: every near RET asks for its predicted line and pops the return-address stack,
// whether it then issues as a direct load or through the microcode. Whether it is a direct
// load now also depends on the stack pointer (a 16-bit stack), which can change while the
// RET waits in D2; the prediction and its line request must not change with it.
wire        d2_ret_op = !i_bus.has_0f && ((i_bus.opcode == 8'hC3) || (i_bus.opcode == 8'hC2)) &&
                        i_bus.stack_op;
wire        d2_ret_pred = d2_ret_op && rsb_valid[rsb_top_r];
wire        ret_issue = iss_ret && d2_ret_op;                     // (isscopy)
always_ff @(posedge clk) begin
    if (!reset_n) begin
        rsb_valid <= '0;
        rsb_top_r <= 2'd0;
    end else if (iss_ret && d2_is_call) begin
        rsb_top_r <= rsb_top_r + 2'd1;
        rsb[rsb_top_r + 2'd1] <= call_return;
        rsb_valid[rsb_top_r + 2'd1] <= 1'b1;
    end else if (ret_issue) begin
        rsb_top_r <= rsb_top_r - 2'd1;
        rsb_valid[rsb_top_r] <= 1'b0;
    end
    if (ret_issue)
        ret_pred_r <= rsb[rsb_top_r];
end
`ifdef P2I_CORE_FAST
// P2i Lab (bjh): a Jcc's {index, counter} read in D1 (decoder.sv skel_bjh) is kept at its issue; at its
// branch uStep the outcome (branch_ustep_redirect, late: a D input only) is latched, and one clock later
// the saturating counter is written back (decoder.sv bjh_ctr). A B1-slot issue at the uStep clock
// overwrites bjh_iss_r only at its end, after bjh_ust_r took the Jcc's value.
reg  [10:0] bjh_iss_r;
reg        bjh_t_r, bjh_v_r;
reg  [10:0] bjh_ust_r;
reg        bjh_we_r;
reg  [7:0] bjh_widx_r;
reg  [2:0] bjh_wctr_r;
logic      bjh2_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_bjh2_off")) bjh2_off_sim = 1'b1;
// synthesis translate_on
// P2i Lab (bjh3, 2026-12-30; decoder.sv): a counter's next state, six states: taken = one up to 5, not taken = one down to 0 (6 and 7 never stand in the table).
function automatic logic [2:0] bjh_step(input logic [2:0] s, input logic t);
    case ({t, s})
        4'b0_000: bjh_step = 3'd0;
        4'b1_101: bjh_step = 3'd5;
        4'b1_110: bjh_step = 3'd5;
        4'b1_111: bjh_step = 3'd5;
        default:  bjh_step = t ? s + 3'd1 : s - 3'd1;
    endcase
endfunction
wire [2:0] bjh_step_old = bjh_t_r ? ((bjh_ust_r[2:0] == 3'd3) ? 3'd3 : bjh_ust_r[2:0] + 3'd1)              // (simulation only: +p2i_bjh2_off)
                                  : ((bjh_ust_r[2:0] == 3'd0) ? 3'd0 : bjh_ust_r[2:0] - 3'd1);
always_ff @(posedge clk) begin
    if (iss_ret) bjh_iss_r <= dec_skel_bjh;
    bjh_v_r   <= reset_n && branch_ustep_exec && (i.rel_branch_kind == REL_BRANCH_JCC);
    bjh_t_r   <= branch_ustep_redirect ^ bt_i_r;
    bjh_ust_r <= bjh_iss_r;
    bjh_we_r   <= bjh_v_r;
    bjh_widx_r <= bjh_ust_r[10:3];
    bjh_wctr_r <= bjh2_off_sim ? bjh_step_old : bjh_step(bjh_ust_r[2:0], bjh_t_r);
end
// synthesis translate_off
// P2I BJH MISMATCH (simulation), at the issue of a Jcc:
// (a) the index read in D1 is the linear bits 9:2 of its opcode byte, CS_base + its end - (1 + the
//     displacement size: rel8, or rel16 / rel32 by the operand size), or of the 0F byte before it
//     (njcc: the pair decoded in one clock); an end past FFFF from a start below 64K (a 16-bit IP
//     that may wrap) is skipped;
// (b) the hint it carries is its counter's (below 4; +p2i_bjh2_off: below 2), unless +p2i_bjh_off (+p2i_bjh_flip fails here).
// The final line counts the Jcc uSteps, those predicted not taken, and the mispredictions.
logic       bjh_off2_sim = 1'b0;
initial if ($test$plusargs("p2i_bjh_off")) bjh_off2_sim = 1'b1;
wire [31:0] p2i_bjh_end  = issue_start + {27'd0, i_bus.length};
wire [31:0] p2i_bjh_op   = CS_base + p2i_bjh_end -
                           (!i_bus.has_0f ? 32'd2 : (i_bus.data32 ? 32'd5 : 32'd3));
wire [31:0] p2i_bjh_0f   = p2i_bjh_op - 32'd1;
longint bjh_n = 0, bjh_pnt = 0, bjh_mis_t = 0, bjh_mis_nt = 0, bjh_sg = 0, bjh_sgw = 0, bjh_ng = 0;
wire    p2i_bjh_s = bjh2_off_sim ? (bjh_ust_r[2:0] == 3'd3) : (bjh_ust_r[2:0] >= 3'd4);        // (bjh3: a strong guess)
wire    p2i_bjh_n = bjh_ust_r[2:0] < (bjh2_off_sim ? 3'd2 : 3'd4);                            // (the hint "not taken")
always @(posedge clk) begin
    if (reset_n && i_issue && (i_bus.rel_branch_kind == REL_BRANCH_JCC)) begin
        if (!((issue_start[31:16] == 16'h0) && (p2i_bjh_end[31:16] != 16'h0)) &&
            (dec_skel_bjh[10:3] !== {p2i_bjh_op[9:8] & {2{!bjh2_off_sim}}, p2i_bjh_op[7:2]}) &&
            !(i_bus.has_0f && (dec_skel_bjh[10:3] === {p2i_bjh_0f[9:8] & {2{!bjh2_off_sim}}, p2i_bjh_0f[7:2]})))
            $fatal(1, "P2I BJH MISMATCH (a): Jcc at %08x (start %08x len %0d 0f %b d32 %b): index %02x, opcode bits 9:2 %02x",
                   p2i_bjh_op, issue_start, i_bus.length, i_bus.has_0f, i_bus.data32,
                   dec_skel_bjh[10:3], p2i_bjh_op[9:2]);
        if (d2_bjh_nt !== (!bjh_off2_sim && (dec_skel_bjh[2:0] < (bjh2_off_sim ? 3'd2 : 3'd4))))
            $fatal(1, "P2I BJH MISMATCH (b): Jcc at %08x: hint %b, counter %0d",
                   p2i_bjh_op, d2_bjh_nt, dec_skel_bjh[2:0]);
    end
    if (reset_n && bjh_v_r) begin
        bjh_n <= bjh_n + 1;
        if (p2i_bjh_n) bjh_pnt <= bjh_pnt + 1;
        if (p2i_bjh_n && bjh_t_r) bjh_mis_t <= bjh_mis_t + 1;
        if (!p2i_bjh_n && !bjh_t_r) bjh_mis_nt <= bjh_mis_nt + 1;
        if (p2i_bjh_s) bjh_sg <= bjh_sg + 1;
        if (p2i_bjh_s && !bjh_t_r) bjh_sgw <= bjh_sgw + 1;
        if (!p2i_bjh_s && bjh_t_r) bjh_ng <= bjh_ng + 1;
    end
end
final $display("BJH Jcc uSteps %0d, predicted not taken %0d, taken though predicted not %0d, not taken though predicted %0d",
               bjh_n, bjh_pnt, bjh_mis_t, bjh_mis_nt);
final $display("BJH2 strong guesses %0d, of them wrong %0d, taken without one %0d", bjh_sg, bjh_sgw, bjh_ng);
// synthesis translate_on
`endif
// P2i Lab (specsum, timing only, 2026-12-17): the predicted target's linear address with one addition behind the displacement, which
// leaves D2's literal alignment late. (Two stood there: EIP + length + displacement, then the segment's base behind the choice of
// the operand size and of a RET's kept address.) With a = EIP + length and b = the displacement, both cut to 16 bits for a 16-bit
// operand size, the sum base + a + b has the right low half; its high half is the base's, or that plus one, for a 16-bit size: plus
// one when the low half carries into it, not counting the carry of a + b itself, which the 16-bit EIP drops. A RET's address has
// an adder of its own. Check "P2I SPECSUM MISMATCH". +p2i_specsum_break=N (simulation only, broken versions for it): 1, the dropped
// carry is counted; 2, the displacement keeps its bits 31:16 in a 16-bit sum; 3, a RET takes the branch's sum.
logic [1:0] specsum_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_specsum_break=%d", specsum_break_sim)) specsum_break_sim = 2'd0;
// synthesis translate_on
wire [31:0] sp_el  = EIP + {27'd0, i_bus.length};
wire        sp_d32 = bt_h || bt_v_r || i_bus.data32;            // (brt1: the start of D1's branch, the address behind a guessed one: whole)
wire [31:0] sp_a   = {{16{sp_d32}} & sp_el[31:16], sp_el[15:0]};
wire [31:0] sp_b   = {(specsum_break_sim == 2'd2) ? spec_disp[31:16] : d2_brd[31:16], d2_brd[15:0]} & {32{(i_bus.rel_branch_kind != REL_BRANCH_NONE) && !bt_v_r}};       // (brdisp: cut already)
wire [31:0] sp_m  = CS_base + sp_a + sp_b;                                  // (unkeep, address_unit.sv)
`Z486_KEEP_NODE wire [16:0] sp_c  = {1'b0, sp_el[15:0]} + {1'b0, sp_b[15:0]};         // (its bit 16: the carry that a 16-bit EIP drops)
wire [31:0] sp_rl = CS_base + rsb[rsb_top_r];
`Z486_KEEP_NODE wire        sp_k  = sp_m[16] ^ CS_base[16] ^ (sp_c[16] && (specsum_break_sim != 2'd1));
`Z486_KEEP_NODE wire        sp_ret = d2_ret_pred && (specsum_break_sim != 2'd3);
`Z486_KEEP_NODE wire        sp_g32 = !sp_ret && sp_d32;
`Z486_KEEP_NODE wire [31:0] sp_es = {32{sp_ret}} & sp_rl;                              // what does not depend on the displacement
`Z486_KEEP_NODE wire [15:0] sp_h0 = {16{!sp_ret && !sp_d32}} & CS_base[31:16];
`Z486_KEEP_NODE wire [15:0] sp_h1 = {16{!sp_ret && !sp_d32}} & (CS_base[31:16] + 16'd1);
assign spec_target_lin = {({16{sp_g32}} & sp_m[31:16]) | (sp_k ? sp_h1 : sp_h0) | sp_es[31:16],
                          ({16{!sp_ret}} & sp_m[15:0]) | sp_es[15:0]};
// synthesis translate_off
wire [31:0] p2i_sps_ref = CS_base + (d2_ret_pred ? rsb[rsb_top_r] : bt_v_r ? EIP + {27'd0, i_bus.length} : spec_target_eip);
longint p2i_sps_n = 0, p2i_sps_16 = 0, p2i_sps_w = 0, p2i_sps_r = 0;
always @(posedge clk) begin
    if (reset_n && (d2_ret_pred || (d2_push && (i_bus.rel_branch_kind != REL_BRANCH_NONE))) &&              // (brdisp: a branch's or a RET's, nobody asks for others)
        !$isunknown({p2i_sps_ref, spec_target_lin}) && (spec_target_lin !== p2i_sps_ref))
        $fatal(1, "P2I SPECSUM MISMATCH: target %08x, before %08x (base %08x, EIP + length %08x, displacement %08x, 32-bit %b, RET %b)",
               spec_target_lin, p2i_sps_ref, CS_base, sp_el, spec_disp, sp_d32, d2_ret_pred);
    if (reset_n && pf_spec_req) begin
        p2i_sps_n <= p2i_sps_n + 1;
        if (d2_ret_pred) p2i_sps_r <= p2i_sps_r + 1;
        else if (!sp_d32) begin
            p2i_sps_16 <= p2i_sps_16 + 1;
            if (sp_c[16]) p2i_sps_w <= p2i_sps_w + 1;
        end
    end
end
final $display("[z486] specsum coverage: targets asked for %0d, of a RET %0d, of 16 bits %0d, with a dropped carry %0d",
               p2i_sps_n, p2i_sps_r, p2i_sps_16, p2i_sps_w);
// synthesis translate_on
// P2i Lab (study 7, fe7-spec3): spec_target_sum = EIP + (length + disp) = (EIP + length) + disp
assign spec_cmp_cs   = CS_base;
assign spec_cmp_el   = EIP + {27'd0, i_bus.length};
assign spec_cmp_disp = d2_brd;                                              // P2i Lab (brdisp)
assign spec_cmp_rsb  = rsb[rsb_top_r];
assign spec_cmp_d32  = i_bus.data32;
assign spec_cmp_ret  = d2_ret_pred;
// A relative branch in D2 requests its target line; an EIP write cancels the request.
wire        eip_write_now = branch_ustep_redirect || ret_wb ||
                            (uc_exec && ((uc_dest == DEST_EIP) || (uc_dest == DEST_eIP) ||
                                         (uc_dest == DEST_IP) ||
                                         (uc_dest == DEST_USTEP_RPTI_EIP)));
reg         d2_spec_sent_r;            // the D2 branch's target line is requested
// A hardwired branch uStep that executes not taken no longer needs its line.
assign      spec_owner_release = branch_ustep_exec && !branch_ustep_redirect;
`ifdef P2I_CORE_FAST
// P2i Lab (tline): the target lines (prefetch.sv) are read without waiting for the outcome of the
// branch in EX nor for an EIP write (the late terms): a read that the request does not follow is
// made again with it. A Jcc predicted not taken (bjh) asks too, but fetches nothing.
// (ret1: nor for a branch at the predicted target of a RET that is not over: EIP is not there yet)
wire        d2_tl_ask = d2_resident && d2_push &&
                        ((i_bus.rel_branch_kind != REL_BRANCH_NONE) || d2_ret_pred) &&
                        !hardwired_off && !d2_spec_sent_r && !ret_open_r;
// P2i Lab (tlrd, timing only, 2026-12-29): THE STALL IN ITS LAST GATE, as for the request (specst, below): the read of the targets' memories waited for the word's
// execution, two gates and two far wires behind the stall (0.47 ns over what runs on a board at 110 MHz). Check "P2I TLRD": the former expression in every clock.
// +p2i_tlrd_break (simulation only, a broken version for it): stalled, the branch in EX is taken for over.
logic       tlrd_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_tlrd_break")) tlrd_break_sim = 1'b1;
// synthesis translate_on
`Z486_KEEP_NODE wire tlr_st = ((d2_tl_ask && !bt_v_r) || bt_look) && (!pf_spec_owner_r || (tlrd_break_sim && branch_ustep_rni));
`Z486_KEEP_NODE wire tlr_go = (d2_tl_ask || bt_look) && !(pf_spec_owner_r && !(branch_ustep_rni && uc_exec_ns));
assign pf_tl_rd    = stall_k ? tlr_st : tlr_go;
// synthesis translate_off
always @(posedge clk)
    if (reset_n && (pf_tl_rd !== (((d2_tl_ask && !(bt_v_r && stall_k)) || bt_look) && !(pf_spec_owner_r && !branch_ustep_exec))))
        $fatal(1, "P2I TLRD MISMATCH: the targets are read %b, before %b (stall %b owner %b, word %03x)", pf_tl_rd, !pf_tl_rd, stall_k, pf_spec_owner_r, uc_addr);
// synthesis translate_on
`else
wire        d2_tl_ask = d2_resident && d2_push &&
                        ((i_bus.rel_branch_kind != REL_BRANCH_NONE) || d2_ret_pred) &&
                        !hardwired_off && !d2_spec_sent_r;
`endif
// P2i Lab (specst, timing only, 2026-12-23): THE REQUEST FOR A TARGET LINE, THE STALL IN ITS LAST GATE. It was d2_tl_ask && !eip_write_now &&
// !(pf_spec_owner_r && !spec_owner_release), and both of these wait for uc_exec: the stall, then two gates, then this one, then the
// prefetch unit at the other side of the chip: the slowest path of two compiles out of eight. Stalled, neither the word in EX writes EIP
// nor does a branch give up its line: what is left is spec_st; not stalled, spec_go, and no taken branch. Check "P2I SPECST" (simulation):
// the former expression in every clock. +p2i_specst_break=N (simulation only, broken versions for it): 1, a stalled word that writes EIP
// stops the request; 2, a taken branch does not.
logic [1:0] specst_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_specst_break=%d", specst_break_sim)) specst_break_sim = 2'd0;
// synthesis translate_on
wire        eip_dest_ns = uc_exec_ns && ((uc_dest == DEST_EIP) || (uc_dest == DEST_eIP) || (uc_dest == DEST_IP) || (uc_dest == DEST_USTEP_RPTI_EIP));
`Z486_KEEP_NODE wire spec_st = d2_tl_ask && !bt_v_r && !bt_w && !pf_spec_owner_r && !ret_wb && !((specst_break_sim == 2'd1) && eip_dest_ns);
`Z486_KEEP_NODE wire spec_go = d2_tl_ask && !bt_w && !ret_wb && !eip_dest_ns && !(pf_spec_owner_r && !(branch_ustep_rni && uc_exec_ns));
assign pf_spec_req = stall_k ? spec_st : (spec_go && !(branch_redirect_ns && (specst_break_sim != 2'd2)));
// synthesis translate_off
longint p2i_sst_n = 0, p2i_sst_e = 0, p2i_sst_b = 0;
wire    p2i_spec_old = d2_tl_ask && !bt_w && !(bt_v_r && stall_k) && !eip_write_now && !(pf_spec_owner_r && !spec_owner_release);
always @(posedge clk) if (reset_n) begin
    if (pf_spec_req !== p2i_spec_old)
        $fatal(1, "P2I SPECST MISMATCH: a target line asked for %b, before %b (stall %b owner %b, word %03x)", pf_spec_req, p2i_spec_old, stall_k,
               pf_spec_owner_r, uc_addr);
    if (pf_spec_req && stall_k) p2i_sst_n <= p2i_sst_n + 1;
    if (d2_tl_ask && stall_k && eip_dest_ns) p2i_sst_e <= p2i_sst_e + 1;
    if (d2_tl_ask && branch_redirect_ns) p2i_sst_b <= p2i_sst_b + 1;
end
final $display("[z486] specst coverage: lines asked for in a stall %0d, beside a stalled word that writes EIP %0d, beside a taken branch %0d",
               p2i_sst_n, p2i_sst_e, p2i_sst_b);
// synthesis translate_on
// A RET checks its prediction when its probe resolves in EX.
// P2i Lab: a 16-bit RET loads a word, in its byte lane.
wire [31:0] ret_ex_shifted = dcache_vipt_resolve_data >> {vipt_load_ex_r.lane, 3'b000};
wire [31:0] ret_ex_target = (vipt_load_ex_r.mem_size == 2'd2) ? ret_ex_shifted
                                                             : {16'h0, ret_ex_shifted[15:0]};
wire        ret_pred_wrong = vipt_load_ex_r.valid && vipt_load_ex_probed_r &&
                             vipt_load_ex_r.is_ret &&
                             (ret_ex_target != ret_pred_r);
`ifdef P2I_CORE_FAST
// P2i Lab (ret1, the Fast core, 2026-12-16): A RETURN REDIRECTS ONE CLOCK EARLIER. A direct near RET issued at t, its
// stack word resolved at t+1, and the fetch was redirected at t+2 from the word's register, though the target line
// predicted by the return stack was there at t+1: four clocks to the next issue, where a taken Jcc takes three. Now the
// fetch goes to the predicted target at t+1 (ret_early: registers only), once for each RET; at t+2, when the word has
// its register, EIP takes it as before (ret_wb), and the fetch is redirected again only if the prediction was not proved
// right at t+1 (ret_done_r: a wrong one, a miss, no entry in the return stack). Nothing issues between: behind a RET the
// next issue waits for its retire word. q_flush_be is the flush without this one, for the units that hold the RET
// itself or older instructions (the load pipe, the x87 transport, the mode registers). +p2i_ret1_off (simulation): as
// before. +p2i_ret1_break=1 (simulation, a broken version for the checks): a wrong prediction is kept.
logic       ret1_off_sim = 1'b0;
logic [3:0] ret1_break_sim = 4'd0;
// synthesis translate_off
initial if ($test$plusargs("p2i_ret1_off")) ret1_off_sim = 1'b1;
initial if (!$value$plusargs("p2i_ret1_break=%d", ret1_break_sim)) ret1_break_sim = 4'd0;
// synthesis translate_on
reg         ret_pred_v_r;              // the issued RET has a prediction
reg         ret_early_did_r;           // ...and went to it
// P2i Lab (reteq, timing only, 2026-12-22): the target's compare stood whole behind the load's data. Its two halves are registers, and
// the clock that reads them joins them, in the gate that had ret_done_r. Check "P2I RETEQ". +p2i_reteq_break=N (simulation only, broken
// versions for it): 1, the upper half is not looked at; 2, the lower one.
(* preserve *) reg ret_eqh_r = 1'b0;
(* preserve *) reg ret_eql_r = 1'b0;
logic [1:0] reteq_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_reteq_break=%d", reteq_break_sim)) reteq_break_sim = 2'd0;
// synthesis translate_on
logic       retby_break_sim = 1'b0;             // (retby)
// synthesis translate_off
initial if ($test$plusargs("p2i_retby_break")) retby_break_sim = 1'b1;
// synthesis translate_on
wire        ret_done_r = ret_eqh_r && ret_eql_r;               // ...which was right: its word retires in this clock
// synthesis translate_off
logic       p2i_ret_done_ref = 1'b0;
logic       p2i_ret_fit = 1'b1;                  // (retby) the return's word lies in one dword
always @(posedge clk) begin
    p2i_ret_fit <= !ret_early || ((vipt_load_ex_r.mem_size == 2'd2) ? (vipt_load_ex_r.lane == 2'd0) : (vipt_load_ex_r.lane != 2'd3));
    if (reset_n && ret_wb && !p2i_ret_fit)
        $fatal(1, "P2I RETEQ MISMATCH: a return's word that lies in two double words has come in one clock");
    p2i_ret_done_ref <= ret_early && (!ret_pred_wrong || (ret1_break_sim == 4'd1));
    if (reset_n && p2i_ret_fit && (ret_done_r !== p2i_ret_done_ref))
        $fatal(1, "P2I RETEQ MISMATCH: the return went to its target %b, before %b (halves %b %b)", ret_done_r, p2i_ret_done_ref, ret_eqh_r, ret_eql_r);
end
// synthesis translate_on
always_ff @(posedge clk) begin
    if (ret_issue) ret_pred_v_r <= rsb_valid[rsb_top_r] && !ret1_off_sim;
    if (!reset_n || ret_issue) ret_early_did_r <= 1'b0;
    else if (ret_early)        ret_early_did_r <= 1'b1;
    // P2i Lab (retby, timing only, 2026-12-24): the word's two lowest bytes come placed from the L1 (hvfold), and its two highest ones need no placing:
    // a dword that hits stands at a dword's address. The whole word was shifted down in front of the compare. For a word that lies in two dwords
    // the answers may differ: it does not hit, and nobody asks. +p2i_retby_break (simulation only, a broken version for the check): a 16-bit
    // return's upper half is compared like a 32-bit one's.
    ret_eqh_r <= ret_early && ((((vipt_load_ex_r.mem_size == 2'd2) || retby_break_sim) ? (dcache_vipt_resolve_data[31:16] == ret_pred_r[31:16])
                                                                                       : (ret_pred_r[31:16] == 16'd0)) || (ret1_break_sim == 4'd1) || (reteq_break_sim == 2'd1));      // (reteq)
    ret_eql_r <= ret_early && ((dcache_vipt_res_bb[15:0] == ret_pred_r[15:0]) || (ret1_break_sim == 4'd1) || (reteq_break_sim == 2'd2));
    if (!reset_n || ret_wb || q_flush_be || any_fault || interrupt_entry) ret_open_r <= 1'b0;
    else if (vipt_issue_load && d2_vipt_ret) ret_open_r <= 1'b1;
end
assign      ret_early = vipt_load_ex_r.valid && vipt_load_ex_probed_r && vipt_load_ex_r.is_ret &&
                        ret_pred_v_r && !ret_early_did_r;
assign      ret_redirect = ret_wb && !ret_done_r;
// synthesis translate_off
longint p2i_ret1_n = 0, p2i_ret1_e = 0, p2i_ret1_ok = 0;
always @(posedge clk) if (reset_n) begin
    if (ret_wb) p2i_ret1_n <= p2i_ret1_n + 1;
    if (ret_early) p2i_ret1_e <= p2i_ret1_e + 1;
    if (ret_wb && ret_done_r) p2i_ret1_ok <= p2i_ret1_ok + 1;
    if (ret_wb && ret_done_r && (vipt_load_wb_target_r !== ret_pred_r) && (ret1_break_sim == 4'd0))
        $fatal(1, "P2I RET1 (a): a return to %08x left at its predicted target %08x", vipt_load_wb_target_r, ret_pred_r);
    if (ret_open_r && i_issue)
        $fatal(1, "P2I RET1 (b): op %02x issues before the return in front of it is over", i_bus.opcode);
    if (ret_early && (q_flush_be || i_issue))
        $fatal(1, "P2I RET1 (c): another flush (%b) or an issue (%b) in the clock of an early return", q_flush_be, i_issue);
end
final $display("[z486] ret1 coverage: direct returns %0d, %0d to their prediction at once, %0d of them right", p2i_ret1_n, p2i_ret1_e, p2i_ret1_ok);
// synthesis translate_on
`else
assign      ret_early = 1'b0;
assign      ret_redirect = ret_wb;
`endif
always_ff @(posedge clk) begin
    if (!reset_n || q_flush_fe || i_issue || interrupt_entry || any_fault || eip_write_now)      // (brt1: a turn takes D2's branch away, whether it issues or not)
        d2_spec_sent_r <= 1'b0;
    else if (pf_spec_req)
        d2_spec_sent_r <= 1'b1;
end
// synthesis translate_off
logic [31:0] d2_spec_sent_lin_r;
always_ff @(posedge clk) begin
    if (pf_spec_req) d2_spec_sent_lin_r <= spec_target_lin;
    if (reset_n && i_issue && d2_spec_sent_r && !eip_write_now &&
        (d2_spec_sent_lin_r !== spec_target_lin))
        $fatal(1, "D2 SPEC TARGET STALE: sent %08x issue %08x EIP %08x op %02x uc %03x",
               d2_spec_sent_lin_r, spec_target_lin, EIP, i_bus.opcode, uc_addr);
end
// synthesis translate_on
// Spec-line ownership: held only while the requesting branch is current.
// P2i Lab (owner, timing only, 2026-12-20): a wrong prediction (ret_pred_wrong: the L1's data against 32 bits, the latest signal here)
// ends the ownership. In the Fast core it says nothing new: a RET with a prediction has flushed in this very clock (ret_early, part
// of q_flush), and one without never asked for a line. Check "P2I OWNER" (simulation): the register with the term.
// +p2i_owner_break (simulation only, a broken version for it): the early return does not end it either.
logic       owner_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_owner_break")) owner_break_sim = 1'b1;
// synthesis translate_on
`ifdef P2I_CORE_FAST
wire        owner_wrong = ret1_off_sim && ret_pred_wrong;
`else
wire        owner_wrong = ret_pred_wrong;
`endif
always_ff @(posedge clk) begin
    if (!reset_n)
        pf_spec_owner_r <= 1'b0;
    else begin
        if (spec_owner_release)
            pf_spec_owner_r <= 1'b0;
        // A RET owns its predicted line only as a direct load (a ROM-path RET
        // redirects from microcode, unchecked against the prediction).
        if (i_issue)
            pf_spec_owner_r <= ((d2_spec_sent_r && !eip_write_now) || pf_spec_req) &&
                               (!d2_ret_op || d2_vipt_load);
        // A RET whose prediction was wrong, or whose probe missed (its
        // redirect waits for paging), gives up the line.
        if ((q_flush && !(owner_break_sim && ret_early)) || interrupt_entry || any_fault || vipt_load_slow_busy || owner_wrong)
            pf_spec_owner_r <= 1'b0;
    end
end
// synthesis translate_off
// "P2I OWNER": the register with the former term
logic   p2i_own_r;
longint p2i_own_n = 0, p2i_own_w = 0;
always_ff @(posedge clk) begin
    if (!reset_n)
        p2i_own_r <= 1'b0;
    else begin
        if (spec_owner_release) p2i_own_r <= 1'b0;
        if (i_issue) p2i_own_r <= ((d2_spec_sent_r && !eip_write_now) || pf_spec_req) && (!d2_ret_op || d2_vipt_load);
        if (q_flush || interrupt_entry || any_fault || vipt_load_slow_busy || ret_pred_wrong) p2i_own_r <= 1'b0;
    end
    if (reset_n && (p2i_own_r !== pf_spec_owner_r))
        $fatal(1, "P2I OWNER MISMATCH: the line's owner %b, before %b", pf_spec_owner_r, p2i_own_r);
    if (reset_n && ret_pred_wrong) p2i_own_w <= p2i_own_w + 1;
    if (reset_n && ret_pred_wrong && pf_spec_owner_r) p2i_own_n <= p2i_own_n + 1;
end
final $display("[z486] owner coverage: wrong return predictions %0d, beside a line that a branch owns %0d", p2i_own_w, p2i_own_n);
// synthesis translate_on

// P2i Lab (pfagain, prefetch.sv): a word that loads CR0 or CR3, or an INVLPG's, stands here (it may still wait: from registers only), and the clock behind it
// (a20cls: or the A20 gate has moved, in the clock of the paging unit's pulse: the tables are read behind it)
reg         pf_a20_r;
always_ff @(posedge clk) pf_a20_r <= a20_r;
wire        pf_tabs_now = (uc_active && (uc_wr_cr0 || (uc_dest == DEST_PDBR) || (i_first && (i.ucode_action == RECIPE_ACTION_INVLPG)))) ||
                          ((pf_a20_r != a20_r) && !a20cls_off_sim);
reg         pf_tabs_r;
always_ff @(posedge clk) pf_tabs_r <= reset_n && pf_tabs_now;
// synthesis translate_off
// (Without paging no fetch can be refused by the tables: this sees a refusal of the former tables whatever way it came.)
always @(posedge clk)
    if (reset_n && ifetch_page_fault && !CR0[31] && !prefetch_inst.pfagain_off_sim && !paging_inst.walker_inst.cr3walk_off_sim)
        $fatal(1, "P2I PFAGAIN MISMATCH: a page fault for the fetch at %08x though paging is off", ifetch_fault_addr);
// synthesis translate_on

// Store invalidation is line-selective inside prefetch. External coherence or
// an address-space change invalidates the speculative line conservatively.
reg         pf_snoop_kill_r;
always_ff @(posedge clk) begin
    if (!reset_n)
        pf_snoop_kill_r <= 1'b0;
    else
        pf_snoop_kill_r <= snoop_valid;
end
// P2i Lab (spkill), 2026-12-16: three more events end the target lines, on both cores. A line fetched
// before one of them was still used after it:
//  - INVLPG, from its word's first clock to the clock paging takes it: a jump into a page whose entry
//    had just changed ran the old page's code, and a page just taken away gave no #PF;
//  - a change between CPL 3 and the other levels: a jump at CPL 3 into a supervisor line fetched at
//    CPL 0 ran it, with no #PF;
//  - a change of the A20 gate: the same linear address names another memory.
// Check p2i_tline, parts D, E and G (the bench has no A20 gate). +p2i_spkill_break=1 / 2 (simulation):
// without the INVLPG / without the level, as before.
logic [3:0] spkill_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_spkill_break=%d", spkill_break_sim)) spkill_break_sim = 4'd0;
// synthesis translate_on
reg         spkill_user_r, spkill_a20_r;
always_ff @(posedge clk) begin
    spkill_user_r <= (cpl == 2'd3);
    spkill_a20_r  <= a20_r;                      // (a20r)
end
wire        spkill_event = (invlpg_active && (spkill_break_sim != 4'd1)) ||
`ifndef P2I_CORE_FAST    // the Fast core's target lines carry the level of their fetch (prefetch.sv)
                           ((spkill_user_r != (cpl == 2'd3)) && (spkill_break_sim != 4'd2)) ||
`endif
                           (spkill_a20_r != a20_r);
assign pf_spec_global_kill = pf_snoop_kill_r || cr3_write ||
                             (uc_exec && uc_wr_cr0) || spkill_event;                      // (petog)

//=============================================================================
// Unit 2: Decode1 (structural decode)
//=============================================================================
decoder decoder_inst (
    .clk        (clk),
    .reset_n    (reset_n),
    .fast_off   (hardwired_off), .bg_off(bg_off_r),            // (thr1)

    // Prefetch queue interface (two-cursor protocol)
    .k1q     (k1q),
    .k1q_early(k1q_early),
    .k1q_early_fl(k1q_early_fl),
    .k1q_pre_b0_q(k1q_pre_b0_q),  // P2i Lab (grpsrc)
    .k1q_pre_b0_r(k1q_pre_b0_r),
    .k1q_rom_q(k1q_rom_q), .k1q_rom_r(k1q_rom_r), .k1q_rom_fl(k1q_rom_fl),   // P2i Lab (rombyt)
    .k1q_pre_b0_f(k1q_pre_b0_f),
    .k1q_pre_lo_n(k1q_pre_lo_n),  // P2i Lab (romln)
    .k1q_pre_lo_r(k1q_pre_lo_r),
    .k1q_pre_tgt(k1q_pre_tgt),
    .k1q_pre_fl(k1q_pre_fl),
    .k1p_one_raw(k1p_one_raw), .k1q_none(k1q_none), .k1q_few(k1q_few),       // P2i Lab (d1stay)
    .k1q_len(k1q_len), .k1p_lp(k1p_lp),                                      // P2i Lab (len2g)
    .k1q_pfh(k1q_pfh), .k1q_pfh66(k1q_pfh66), .k1q_blk(k1q_blk), .k1q_pfu(k1q_pfu), .k1p_pfc8(k1p_pfc8),                   // P2i Lab (pfxh)
    .k1q_avail   (k1q_avail),
    .k1p_adv     (k1p_adv),
    .k1p_preread_adv(k1p_preread_adv),
    .k1p_hold_req(k1p_hold_req),  // P2i Lab: to the prefetch's D1 window select
    .k1p_pre_one(k1p_pre_one),    // P2i Lab (presel): to the prefetch's preread position
    .k1p_pre_hand(k1p_pre_hand),
    .k1p_pre_hadv(k1p_pre_hadv),
    .k1p_pre_ha(k1p_pre_ha),      // P2i Lab (advsum)
    .k1p_pre_hb(k1p_pre_hb),
    .k2q    (k2q),
    .k2q_avail  (k2q_avail),
    .k2p_off    (dec_lit_off),
    .k2p_lit(k2p_lit), .k2p_sz(k2p_sz), .k2p_two(k2p_two),                   // P2i Lab (k2sel)
    .moffs_lit  (d2_moffs_lit),                // P2i Lab (mofflit)
    .pop_now    (dec_pop_now),
    .pop_len    (dec_pop_len),

    // Mode signals
    .D          (decoder_default32_r),
    .pe_enable  (decoder_native_pe_r), // V86 uses real-mode entry points

    // Control signals
    .q_flush    (q_flush_fe),
    .i_issue      (iss_dec),                    // P2i Lab (isscopy)
    .i_stop(iss_stop_fe), .i_br(branch_redirect_d2), .i_tk(iss_tk), .i_n(iss_n), .i_h(iss_h), .i_hit(dcache_vipt_hit_core),       // P2i Lab (handlast)

    // Decoded instruction output
    .i_bus      (i_bus),
    .d2_cls     (d2_cls),                      // P2i Lab (d2pre)
    .d2_disp    (d2_disp),                     // P2i Lab (eadisp)
    .d2_brd     (d2_brd),                      // P2i Lab (brdisp)
    .decq_empty (decq_empty),
    .decq_has_jmp_call(decq_has_jmp_call),
    .pb_load(pb_load),
    .pb_load_ns(pb_load_ns),                   // P2i Lab (pbok)
    .pb_entry(pb_load_entry),
    .pb_entry_h(pb_load_entry_h),        // P2i Lab (romhalf)

    // Unified D2 payload
    .d2_entry   (d2_entry),
    .d2_push    (d2_push),
    .d1_issue_direct(d1_issue_direct),
    .d1_issue_entry(d1_issue_entry), .d1_modrm_raw(d1_modrm_raw), .d1_op_raw(d1_op_raw), .d1_0f_raw(d1_0f_raw),
    .d1_ea_raw  (d1_ea_raw),                 // P2i Lab (earraw)
    .d1_ea_on   (d1_ea_on),
    .d1_ea_cx   (d1_ea_cx),
    .d1_ea_si   (d1_ea_si),                   // P2i Lab (lods3)
`ifdef P2I_CORE_FAST
    .bjh_ridx(pf_bjh_ridx & {{2{!bjh2_off_sim}}, 6'h3f}), .bjh_we(bjh_we_r), .bjh_widx(bjh_widx_r), .bjh_wctr(bjh_wctr_r),
    .skel_bjh(dec_skel_bjh), .skel_bjh_nt(d2_bjh_nt),
    // P2i Lab (dtc): the mode and the switches as the decoder will see them in the clock behind this one
    .dtc_ra(dtc_ra), .dtc_rd(pf_tl_rd), .dtc_rel(dtc_rel), .dtc_t(dtc_t), .dtc_hit(dtc_hit),
    .dtc_clr(dtc_clr), .dtc_clr_i(dtc_clr_i),
    .dtc_ok(dtc_ok_w), .pe_next(pe && !vm),
    .d1_bg(d1_bg), .d1_bgd(d1_bgd), .d1_bgf(d1_bgf), .d1_bgl(d1_bgl), .d2_bg(d2_bg),
    .dtc_sel(dtc_sel), .dtc_sel_f(dtc_sel_f), .dtc_sel_p(dtc_sel_p), .dtc_end(dtc_end), .dtc_entry(dtc_entry), .dtc_take(dtc_take),
    .dtx_x(dtx_x), .dtx_kw(dtx_kw), .dtx_two(dtx_two),                          // P2i Lab (dtx)
    .skl_en(skl_en), .skl_q(skl_q), .skelen_break(skelen_break_sim == 3'd4),    // P2i Lab (skelen)
    .skl_lt(skl_lt), .skl_el(skl_el),                                           // P2i Lab (litlast)
`endif
    .fetch_blocked(decoder_fetch_blocked)
);

// The local mode replicas lag architectural state by one cycle. A far
// transfer loads the new CS descriptor before its frontend flush, so D1 may
// hand off the sequential successor in that cycle, decoded in the old mode;
// the flush must discard it before anything issues.
// synthesis translate_off
logic d1_stale_mode_handoff;
always_ff @(posedge clk) begin
    if (!reset_n || q_flush)
        d1_stale_mode_handoff <= 1'b0;
    else if (d1_issue_direct &&
             ({decoder_default32_r, decoder_native_pe_r} !== {D, pe && !vm}))
        d1_stale_mode_handoff <= 1'b1;
    if (reset_n && d1_stale_mode_handoff && i_issue && !q_flush)
        $fatal(1, "D1 MODE REPLICA MISMATCH");
end
// synthesis translate_on

//=============================================================================
// Unit 3: Decode2 - literal capture and early address
//=============================================================================

// Decode an entry's precomputed EA selectors.
function automatic ea_dec_t ea_decode_of(input dec_entry_t e);
    ea_dec_t r;
    // Defaults (also the "no modrm / has moffs" case)
    r = '0;
    // base/index onehot selectors are precomputed in D1 (decq-registered)
    r.base_sel  = e.ea_base_onehot;
    r.index_sel = e.ea_index_onehot;
    r.is16      = !e.has_0f && (e.opcode[7:1] == 7'b1010110) && !e.addr32;                    // P2i Lab (lods3): LODS reads [SI]
    if (e.has_modrm && !e.has_moffs) begin
        if (e.addr32) begin
            // 32-bit addressing mode
            r.scale     = e.has_sib ? e.sib[7:6] : 2'b00;
            r.s2b       = e.has_sib && (e.sib[5:3] == 3'b100);  // No index, scale to base
        end else begin
            // 16-bit addressing mode
            r.is16      = 1'b1;
        end

        // D2 literal capture has already normalized disp8 and leaves this zero
        // for addressing forms without a displacement.
        r.disp = e.displacement;

    end
    ea_decode_of = r;
endfunction

// One-hot GPR mux used only by the speculative D2 AGU observer.
function automatic [31:0] onehot_gpr_mux(input [7:0] sel);
    case (sel)
        8'h01: onehot_gpr_mux = EAX;
        8'h02: onehot_gpr_mux = ECX;
        8'h04: onehot_gpr_mux = EDX;
        8'h08: onehot_gpr_mux = EBX;
        8'h10: onehot_gpr_mux = ESP;
        8'h20: onehot_gpr_mux = EBP;
        8'h40: onehot_gpr_mux = ESI;
        8'h80: onehot_gpr_mux = EDI;
        default: onehot_gpr_mux = 32'h0;
    endcase
endfunction

ea_dec_t ea_dec_cur;    // D2 head
assign ea_dec_cur = ea_decode_of(i_bus);


// Hardwired recipe policy: classify the D2 instruction, prove successor
// overlap safe, and replace only recipe slots known to be redundant.
// P2i Lab (pbok): +p2i_pbok_break=2 (simulation only, a broken version for the check): a taken branch does not hold the issue
logic pbok_brk2_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_pbok_break=2")) pbok_brk2_sim = 1'b1;
// synthesis translate_on
hardwired_control hardwired_control_inst (
    .clk(clk),
    .reset_n(reset_n),
    .issue_instr(i_bus),
    .exec_instr(i),
    .issue_ea(ea_dec_cur),
    .decq_empty(decq_empty),
    .d2_push(d2_payload_ready),
    .d2_kind(d2_kind),

    .i_issue(iss_uc),                          // P2i Lab (isscopy)
    .i_first(i_first),
    .uc_active(uc_active),
    .uc_exec(exc_ms),                       // P2i Lab (exccopy)
    .uc_exec_ns(uc_exec_ns),                // P2i Lab (stallast)
    .uc_slot_ns(uc_slot_ns),
    .pb_issue_ns(pb_issue_ns),
    .pb_issue_nw(pb_issue_nw),              // P2i Lab (issel, issfold)
    .branch_redirect_ns(branch_redirect_ns),
    .branch_first(branch_first),                   // P2i Lab (brsel)
    .branch_redirect_be(branch_redirect_be),
    .branch_redirect_pf(branch_redirect_pf),       // P2i Lab (pqown)
    .branch_redirect_d2(branch_redirect_d2), .branch_redirect_dc(branch_redirect_dc),       // P2i Lab (hubs)
    .i_rni(i_rni),
    .i_rni_nk(i_rni_nk_raw && !rmw_fallback_delay_r),                                       // P2i Lab (mwnk)
    .i_rni_delay(i_rni_delay),
    .uc_next_rni(uc_next[10:8] == 3'b000),
    .uc_next_rni_a(uc_next_a[10:8] == 3'b000),             // P2i Lab (pbnx)
    .uc_aluop(uc_aluop),
    .alu_write_flags((uc_exec && alu_update_flags) ||
                     (vipt_load_wb_valid_r && vipt_load_wb_is_alu_r &&
                      !any_fault)),
    .flags_live(eflags_fwd),
    .exec_condition_true(branch_condition_true),
    .exec_condition_be(branch_condition_be),
    .op_size(op_size),
    .mem_commit(recipe_mem_write),
    .shift_commit(recipe_shift_write),
    .q_flush(q_flush),
    .interrupt_entry(interrupt_entry),
    .interrupt_pending(interrupt_pending),
    .trap_active(tf_active_r),
    .single_step(single_step),
    .any_fault(any_fault),
    .any_fault_r(any_fault_r),
    .any_fault_issue(any_fault_issue),
    .throttle_hold(throttle_hold),
    .stall(stall),
    .load_pipe_issue(vipt_issue_load),
    .load_pipe_pop(vipt_issue_load && d2_vipt_pop),
    .load_pipe_ret(vipt_issue_load && d2_vipt_ret),
    .iss_ns(branch_redirect_ns ? (pbok_brk2_sim ? iss_nt : iss_tk) : iss_nt),            // P2i Lab (pbok)
    .bt_v(bt_v_r), .bt_rdy(bt_rdy), .bt_blk(bt_blk_r), .bt_pokc(bt_pokc), .bt_pokx(bt_pokx), .pb_cf_r(pb_cf_r),
    .d2_direct(d2_vipt_load), .d2_pop(d2_vipt_pop), .d2_ret(d2_vipt_ret), .d2_x87m(d2_cls.x87m),
    .flush_ns(flush_wd || (branch_redirect_ns && !early_redirected)), .flush_st(flush_hs || ret_early), .pb_load_ns(pb_load_ns),
    .load_pipe_x87(vipt_issue_load && d2_cls.x87m),      // P2i Lab (dl)
    .issue_dl(d2_dl),
    .load_wb_retire(direct_wb_retire),
    .load_probe_wait(d2_resident && d2_vipt_candidate && !d2_vipt_load),
    .pb_valid(pb_valid),
    .tf_issue(EFLAGS[8]),
    .pb_load_ready(pb_load_ready),
    .pb_dead_ok(pb_dead_ok),                // P2i Lab (sgsup)
    .alu_tok_ex(alu_tok_ex),
    .pb_load(pb_load),
    .pb_next_instr_d(pb_next_instr), .pb_next_modrm(pb_next_modrm), .pb_next_op(pb_next_op), .pb_next_0f(pb_next_0f),     // (tim23, tim24)
    .pb_next_ea(bt_v_r ? d2_kept_ea : skel_load_ea_dec),
    .issue_recipe(d2_recipe),
    .issue_hardwired(d2_hardwired),
    .x87_direct_candidate(x87_direct_candidate),
    .disabled(hardwired_off),
    .x87sl_reg(x87sl_reg),                  // P2i Lab (x87sl)
    .x87sl_mem(x87sl_mem),
    .rni_own(i_rni_own),                    // P2i Lab (rnidk)
    .rmw_fallback_delay(rmw_fallback_delay_r),
    .d2_st(d2_cand_st), .pb_sto_r(pb_sto_r), .rmw2_jok(rmw2_jok), .rmw2_d(rmw2_d_r),                                                               // P2i Lab (rmw1)
    .rmw2_probe(rd_fast_valid_r), .rmw2_go(rmw2_go), .rmw2_ok_r(rmw2_ok_r), .rmw2_rni(rmw2_rni),           // P2i Lab (rmw2)
    .rmw2_d2ld(rmw2_d2ld), .rmw2_d2no(rmw2_d2no), .rmw2_jnear(rmw2_jnear),
    .x87_reg_go(x87_reg_go),
    .x87_mem_go(x87_mem_go),
    .x87_reg_dq(x87_reg_dq),                // P2i Lab (xrr)
    .x87_reg_iss(x87_reg_iss),              // P2i Lab (rgiss)
    .loop_go(loop_go),                      // P2i Lab (loop1)
    .pb_issue(pb_issue),
    .pb_slot(pb_slot),
    .recipe_rni(recipe_rni),
    .recipe_rni_nk(recipe_rni_nk),          // P2i Lab (mwnk)
    .recipe_state(recipe_state),
    .slot_stale(recipe_slot_stale),
    .fold_active(jcc_fold_active),
    .branch_ustep_rni(branch_ustep_rni),
    .branch_ustep_exec(branch_ustep_exec),
    .branch_redirect(branch_ustep_redirect)
);

// D2 residency and throttle state.
always_ff @(posedge clk) begin
    if (!reset_n) begin
        d2_ea_split_done_r <= 1'b0;
        d2_split_use_r <= 1'b0;
        throttle_parked_r <= 1'b0;
        stack_init_pending <= 1'b0;
    end else begin
        // 0 at a flush, a fault or the issue; a partial sum whose base or index is written on the capture edge is captured again.
        d2_ea_split_done_r <= spl_dd;                                   // P2i Lab (splfold)
        d2_split_use_r     <= spl_du;                                   // (spluse): the same register, the address's copy

        // P2i Lab: boundary_take / interrupt_entry (pb_kill): a debug trap is taken at an idle
        // point after the delay slot, where interrupt_at_boundary no longer covers it; the
        // successor it kills must not stay parked.
        if (!d2_resident || i_issue || q_flush || any_fault ||
            interrupt_at_boundary || throttle_full || boundary_take || interrupt_entry)
            throttle_parked_r <= 1'b0;
        else if (d2_resident && i_rni_delay && throttle_hold &&
                 (uc_exec || recipe_slot_stale))
            // Retire the predecessor's architectural delay slot on this edge,
            // then keep the prefetched successor out of EX until release.
            throttle_parked_r <= 1'b1;

        if (i_issue) begin
            i_first <= 1'b1;
            stack_init_pending <= i_bus.stack_op;
        end
        // P2i Lab (climx, timing only, 2026-12-22): the flag is read with the instruction's first word only: loaded in every clock in which
        // that word does not wait, whether an instruction is issued or not. Check "P2I CLIMX".
        if (!(i_first && stall))
            i_code_limit_r <= issue_code_limit || i_len16;       // (len15)
        // synthesis translate_off
        if (i_issue) p2i_climx_ref <= issue_code_limit || i_len16;
        if (i_first && (i_code_limit_r !== p2i_climx_ref))
            $fatal(1, "P2I CLIMX MISMATCH: beyond the code limit %b, at the issue %b", i_code_limit_r, p2i_climx_ref);
        // synthesis translate_on


        if (!stall) begin
            if (stack_init_pending && !i_issue)
                stack_init_pending <= 1'b0;
            if (i_first && !i_issue)
                i_first <= 1'b0;
        end
        if (rmw_fallback_delay_r && !i_issue)
            i_first <= 1'b0;                                         // P2i Lab (rmw1): its routine's first word is not the instruction's
    end
end

// P2i Lab (firstq): the two products of the first clock
always_ff @(posedge clk)
    if (reset_n)
        i1_lim_r <= (i_issue && (issue_code_limit || i_len16)) || (i1_lim_r && stall && (firstq_break_sim != 2'd1));
always_ff @(posedge clk)
    if (!reset_n || q_flush || any_fault)
        i1_pop_r <= 1'b0;
    else
        i1_pop_r <= i_issue ? (d2_vipt_load && d2_vipt_pop) : (i1_pop_r && (stall || (firstq_break_sim == 2'd2)));
// synthesis translate_off
longint p2i_fsq_n [0:3] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if ((i1_lim_r !== (i_first && i_code_limit_r)) || (i1_pop_r !== (i_first && pop_direct_r)))
        $fatal(1, "P2I FIRSTQ MISMATCH: the first clock beyond the code limit %b, of a direct POP %b; before: first clock %b, limit %b, POP %b", i1_lim_r, i1_pop_r,
               i_first, i_code_limit_r, pop_direct_r);
    if (i1_lim_r) p2i_fsq_n[0] <= p2i_fsq_n[0] + 1;
    if (i1_lim_r && stall) p2i_fsq_n[1] <= p2i_fsq_n[1] + 1;
    if (i1_pop_r) p2i_fsq_n[2] <= p2i_fsq_n[2] + 1;
    if (i1_pop_r && stall) p2i_fsq_n[3] <= p2i_fsq_n[3] + 1;
end
final $display("[z486] firstq coverage: first clocks beyond the code limit %0d (stalled %0d), of a direct POP %0d (stalled %0d)", p2i_fsq_n[0], p2i_fsq_n[1],
               p2i_fsq_n[2], p2i_fsq_n[3]);
// synthesis translate_on

// P2i Lab (sh1c, the Fast core, 2026-12-05): the word in q is a one-word shift's (decoder.sv
// instr_sh1w: C0 / C1 / D0 / D1 on a register, entered at its SHIFT2 word 0FA / 106, its SHIFT1
// state loaded at the issue): set by the issue that loads the word, cleared when it executes and by
// a fault or an interrupt entry, which replace it. Not by q_flush: the issued word stays in q and
// executes. The shifter then takes its operand from the register (shifter.sv sh1c_fast).
`ifdef P2I_CORE_FAST
logic sh1c_fw_r;
// P2i Lab (divlate, timing only, 2026-12-24): any_fault_issue, without a division's overflow, the latest signal of any_fault: it comes in the words
// 193, 1CA, 1D8, 1D9 and 1DE, where nothing issues and these registers are 0 (checks "P2I DIVLATE", "P2I DIVOVF").
always_ff @(posedge clk)
    if (!reset_n || any_fault_issue || interrupt_entry)
        sh1c_fw_r <= 1'b0;
    else if (iss_sh)                                                         // (isscopy)
        sh1c_fw_r <= i_bus.sh1w;
    else if (uc_exec)
        sh1c_fw_r <= 1'b0;
// P2i Lab (shplain, timing only, 2026-12-23): what such a word asks of the shifter's packing beside the register itself, which its ALU
// operand names: a rotate has the register again in the other half (sh1c_rt_r), SAR the register's sign (sh1c_sg_r), SHL and SHR nothing
// (sh1c_np_r: never the captured operand). All of it is known at the issue: size, operation and bit 2 of the register's number. It was
// made in the word's own clock, four gates in front of the packing. Check "P2I SHPLAIN" (shifter.sv).
`Z486_KEEP logic        sh1c_np_r;
`Z486_KEEP logic [10:0] sh1c_rt_r;
`Z486_KEEP logic [6:0]  sh1c_sg_r;
wire sh1c_b = (i_bus.operand_size == 2'd0), sh1c_w = (i_bus.operand_size == 2'd1), sh1c_d = i_bus.operand_size[1];
wire sh1c_h = i_bus.dst_reg_sel[2];
wire sh1c_rol = i_bus.sh1w && (i_bus.shift_operation == ROL), sh1c_ror = i_bus.sh1w && (i_bus.shift_operation == ROR);
wire sh1c_sar = i_bus.sh1w && (i_bus.shift_operation == SAR);
// synthesis translate_off
always @(posedge clk)
    if (reset_n && div_overflow && (i_issue || iss_sh || sh1c_fw_r || sh1c_np_r || (|sh1c_rt_r) || (|sh1c_sg_r)))
        $fatal(1, "P2I DIVLATE MISMATCH: a division's overflow at %08x beside an issue %b %b or a one-word shift %b %b", EIP, i_issue, iss_sh, sh1c_fw_r, sh1c_np_r);
// synthesis translate_on
always_ff @(posedge clk)
    if (!reset_n || any_fault_issue || interrupt_entry) begin                // (divlate)
        sh1c_np_r <= 1'b0;
        sh1c_rt_r <= 11'd0;
        sh1c_sg_r <= 7'd0;
    end else if (iss_sh) begin
        sh1c_np_r <= i_bus.sh1w;
        sh1c_rt_r <= {sh1c_ror && sh1c_d && !sh1c_h, sh1c_ror && sh1c_d && sh1c_h,                                // e24, e33; e23, e31
                      sh1c_rol && sh1c_d && !sh1c_h, sh1c_ror && sh1c_w && !sh1c_h,                               // e16; e15
                      sh1c_rol && sh1c_d && sh1c_h,  sh1c_ror && sh1c_w && sh1c_h,                                // e14; e13
                      (sh1c_ror && sh1c_b && sh1c_h) || (sh1c_rol && !sh1c_b && !sh1c_h), sh1c_ror && sh1c_b && !sh1c_h,        // e8; e7
                      sh1c_rol && sh1c_b && sh1c_h, sh1c_rol && !sh1c_h, sh1c_rol && !sh1c_b && sh1c_h};          // e2; e1; e0
        sh1c_sg_r <= {sh1c_sar && sh1c_d && sh1c_h, sh1c_sar && sh1c_d && !sh1c_h,                                // a dword's: ed1; ed0
                      sh1c_sar && ((sh1c_b && sh1c_h) || (sh1c_w && !sh1c_h)),                                    // ebw
                      sh1c_sar && sh1c_w && sh1c_h, sh1c_sar && sh1c_w && !sh1c_h,                                // ew1; ew0
                      sh1c_sar && sh1c_b && sh1c_h, sh1c_sar && sh1c_b && !sh1c_h};                               // eb1; eb0
    end else if (uc_exec) begin
        sh1c_np_r <= 1'b0;
        sh1c_rt_r <= 11'd0;
        sh1c_sg_r <= 7'd0;
    end
`endif


`ifdef P2I_CORE_FAST
// P2i Lab (shfold, timing only, 2026-12-24; the whole story: shifter.sv): what a one-word shift takes from where, decoded at its issue with its
// count's upper part: shp_en = {bit 16k-1 of the barrel's former input: m_h, m_l; SAR's sign: d2_h, d2_l, d1_h, d1_l, sb_h, sb_l, sb_7, s1_h, s1_l, s0_h,
// s0_l, s0_7; the register's pieces: D_hiU, D_loU, D_hi0, D_lo0, C_hiU .. C_lo0, B_lo1, B_lo0, A_hiU, A_loU, A_hi0, A_lo1, A_lo0}. Like sh1c_fw_r above, but a
// fault does not clear them: the word that it puts in the shift's place, the first one of an exception's or an interrupt's routine, shifts nothing,
// and clears them. Check "P2I SHFOLD" (shifter.sv). +p2i_shfold_break=5 (simulation only, a broken version for it): no word clears them.
function automatic logic [28:0] shp_dec(input logic [2:0] op, input logic [1:0] sz, input logic h, input logic [4:0] raw);
    logic b, w, d, rol, ror, shl, rt, sar, z, g16, g8, z16, r4, p0b, p1b, p0w, p1w, p0l, p0u, p1l, p1u, p2l, p2u;
    begin
        b = (sz == 2'd0);  w = (sz == 2'd1);  d = sz[1];
        rol = (op == 3'd0);  ror = (op == 3'd1);  shl = op[2] && !op[0];  rt = op[2] && op[0];  sar = (op == 3'd7);
        z = (raw == 5'd0);  g16 = raw[4] && (raw[3:0] != 4'd0);  g8 = raw[4] || (raw[3] && (raw[2:0] != 3'd0));  z16 = (raw[3:0] == 4'd0);  r4 = raw[4];
        p0b = rol || ror || (rt && !r4);
        p1b = rol || ror || (shl && !g8);
        p0w = rol || ror || (rt && !r4) || (shl && z);
        p1w = (rol && !z16) || ror || (shl && !z && !g16);
        p0l = (rol && (z || g16)) || ((ror || rt) && !r4) || (shl && z);
        p0u = (rol && !z && !g16) || ((ror || rt) && r4);
        p1l = (rol && !z && !g16) || (ror && r4) || (shl && !z && !g16);
        p1u = (rol && (z || g16)) || ((ror || rt) && !r4) || (shl && z);
        p2l = (rol && g16) || (ror && !r4) || (shl && g16);
        p2u = (rol && !z && !g16) || (ror && r4) || (shl && !z && !g16);
        shp_dec = {r4 && rt && !b && h, r4 && ((sar && b && h) || (rt && !b && !h)),                                           // m_h, m_l
                   sar && d && h, sar && d && !h, sar && d && r4 && h, sar && d && r4 && !h,                                    // d2_h, d2_l, d1_h, d1_l
                   sar && w && h, sar && ((b && h) || (w && !h)), sar && b && !h,                                               // sb_h, sb_l, sb_7
                   sar && w && r4 && h, sar && ((b && h) || (w && r4 && !h)),                                                   // s1_h, s1_l (s1_7 = sb_7)
                   sar && r4 && w && h, sar && r4 && ((b && h) || (w && !h)), sar && r4 && b && !h,                             // s0_h, s0_l, s0_7
                   d && p2u && h, d && p2u && !h, d && p2l && h, d && p2l && !h,                                                // D_hiU, D_loU, D_hi0, D_lo0
                   d && p1u && h, d && p1u && !h, h && ((w && p1w) || (d && p1l)), !h && ((w && p1w) || (d && p1l)),            // C_hiU, C_loU, C_hi0, C_lo0
                   b && !h && p1b, (w && !h && p0w) || (d && !h && p0l) || (b && h && p1b),                                     // B_lo1, B_lo0
                   d && p0u && h, d && p0u && !h, h && ((w && p0w) || (d && p0l)), b && h && p0b,                               // A_hiU, A_loU, A_hi0, A_lo1
                   !h && ((b && p0b) || (w && p0w) || (d && p0l))};                                                             // A_lo0
    end
endfunction
logic shp_keep_sim = 1'b0;
// synthesis translate_off
integer p2i_shpk;
initial if ($value$plusargs("p2i_shfold_break=%d", p2i_shpk)) shp_keep_sim = (p2i_shpk == 5);
// synthesis translate_on
`Z486_KEEP logic        shp_np_r;
`Z486_KEEP logic [28:0] shp_en_r;
always_ff @(posedge clk)
    if (!reset_n)
        {shp_np_r, shp_en_r} <= 30'd0;
    else if (iss_sh)
        {shp_np_r, shp_en_r} <= {30{i_bus.sh1w}} & {1'b1, shp_dec(i_bus.shift_operation, i_bus.operand_size, i_bus.dst_reg_sel[2],
                                                                  i_bus.opcode[4] ? 5'd1 : i_bus.immediate[4:0])};
    else if (uc_exec && !shp_keep_sim)
        {shp_np_r, shp_en_r} <= 30'd0;
`endif

// synthesis translate_off
always_ff @(posedge clk) begin
    // Paging may present a cached demand while WR_FAST waits for the L1 (a
    // prefetch walk's PTE read); bus_unit holds it off until the store is
    // accepted. Both owning the L1 CPU port in one cycle would be the bug.
    if (reset_n && fast_store_accepted && dcache_req_accepted &&
        memory_inst.bus_unit_inst.normal_cache_req)
        $fatal(1, "WR_FAST collided with paging demand");
    if (reset_n && uc_exec &&
        (i.ucode_action == RECIPE_ACTION_RMW_FAST) &&
        (uc_addr == (i.entry_point + 12'd1)) && !rd_fast_finish &&
        !rmw_fast_active_r && !rd_fast_ro_r)
        $fatal(1, "RMW fast ALU executed without a qualified RD_FAST token");
end
// "P2I RMWSL": a fast read-modify-write's first word kept EFLAGS for a restart: they are the flags that its second word finds
longint p2i_rws_n = 0;
always @(posedge clk) if (reset_n && uc_exec && !stall && (i.ucode_action == RECIPE_ACTION_RMW_FAST) && (uc_addr == (i.entry_point + 12'd1)) && rmw_fast_active_r) begin
    p2i_rws_n <= p2i_rws_n + 1;
    if ({FLAGSB[11], FLAGSB[7:6], FLAGSB[4], FLAGSB[2], FLAGSB[0]} !== {EFLAGS[11], EFLAGS[7:6], EFLAGS[4], EFLAGS[2], EFLAGS[0]})
        $fatal(1, "P2I RMWSL MISMATCH: a read-modify-write at %08x kept the flags %03x, now %03x", TMPeIP, FLAGSB[11:0], EFLAGS[11:0]);
end
final $display("[z486] rmwsl coverage: fast read-modify-writes %0d", p2i_rws_n);
// synthesis translate_on

always_ff @(posedge clk) begin
    if (i_issue)
        early_kind_probe_r <= d2_kind;
end

// A PUSH's RNI word holds post-push ESP in SIGMA. A following stack
// recipe consumes this focused bypass during its own D2 address calculation.
// P2i Lab (rniesp, timing only, 2026-12-17): without rni_kill, which only voids the end of a one-word x87 instruction, never of
// one that commits ESP: the x87's answer stood in front of the next instruction's stack address. Check "P2I RNIESP";
// +p2i_rniesp_break (simulation only, a broken version for it): every word of such an instruction counts as its last.
logic rniesp_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_rniesp_break")) rniesp_break_sim = 1'b1;
// synthesis translate_on
// P2i Lab (rnib, timing only, 2026-12-20): and by the instruction's own end: the word's RNI (a PUSH) or the branch's own step (a CALL).
// The retirement of a load that waited never ends an instruction that commits ESP, but it stood in front of the stack's address.
// Same check. +p2i_rnib_break (simulation only, a broken version for it): a CALL's step is left out.
logic rnib_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_rnib_break")) rnib_break_sim = 1'b1;
// synthesis translate_on
wire        recipe_esp_fwd = recipe_state.hardwired && uc_active &&
                             (i_rni_own || (branch_ustep_rni && !rnib_break_sim) || rniesp_break_sim) && !rmw_fallback_delay_r &&
                             (recipe_state.commit_sel == RECIPE_COMMIT_ESP);
// synthesis translate_off
always @(posedge clk)
    if (reset_n && (recipe_esp_fwd !== (recipe_rni && (recipe_state.commit_sel == RECIPE_COMMIT_ESP))))
        $fatal(1, "P2I RNIESP MISMATCH: ESP forwarded %b, by the instruction's end %b (word %03x)", recipe_esp_fwd, recipe_rni, uc_addr);
// synthesis translate_on

// RNI-slot architectural GPR writes use only these four sources in the Intel
// ROM. Keep this mux narrow: it feeds the next instruction's D2 EA bypass.
function automatic [31:0] dly_fwd_mux(input [2:0] s);
    case (s)
        3'd1:    dly_fwd_mux = SIGMA;
        3'd2:    dly_fwd_mux = OPR_R;
        3'd3:    dly_fwd_mux = COUNTR;
        3'd4:    dly_fwd_mux = 32'hFFFF_FFFF;
        default:    dly_fwd_mux = 32'h0;
    endcase
endfunction
wire [31:0] dly_fwd_value = dly_fwd_mux(uc_dly_source);

// synthesis translate_off
// Re-prove the narrow mux against the full source read on every delay-slot
// GPR write (the ROM can change; a new source field must be added here).
always @(posedge clk)
    if (reset_n && dly_gpr_we && uc_exec &&
        (dly_fwd_value !== ((uc_source == SRC_IRF2) ? IND : dest_value)))
        $fatal(1, "DLY-FWD MUX MISMATCH: uc_addr=%03x src=%02x narrow=%08x full=%08x",
               uc_addr, uc_source, dly_fwd_value, dest_value);
// synthesis translate_on

// Delay-slot GPR write descriptor for early-EA forwarding (which GPR the
// delay-slot uop writes, and how)
localparam [1:0] FWD_BLO = 2'd0, FWD_BHI = 2'd1, FWD_W = 2'd2, FWD_D = 2'd3;

// {we, sel[2:0], mode[1:0]} for a delay-slot write to microcode dest `dest`
function automatic [5:0] decode_dly_gpr(input [6:0] dest);
    reg       we; reg [2:0] sel; reg [1:0] mode; reg [2:0] rs;
    begin
        we = 1'b0; sel = 3'd0; mode = FWD_D;
        case (dest)
            DEST_DSTREG, DEST_SRCREG: begin
                rs = (dest == DEST_DSTREG) ? i.dst_reg_sel : i.src_reg_sel;
                we = 1'b1;
                if (op_size == 2'd0) begin               // byte: rs[2]=high-byte, rs[1:0]=GPR
                    sel  = {1'b0, rs[1:0]};
                    mode = rs[2] ? FWD_BHI : FWD_BLO;
                end else begin
                    sel  = rs;
                    mode = (op_size == 2'd1) ? FWD_W : FWD_D;
                end
            end
            DEST_EAX, DEST_ECX, DEST_EDX, DEST_EBX,
            DEST_ESP, DEST_EBP, DEST_ESI, DEST_EDI:
                begin we = 1'b1; sel = dest[2:0]; mode = FWD_D; end
            DEST_eSP:
                begin we = 1'b1; sel = 3'd4;
                      mode = ((pe || !rmss_off_sim) && desc_cache[SEG_SS].D_B) ? FWD_D : FWD_W; end        // (rmss)
            DEST_AX, DEST_CX, DEST_DX, DEST_BX, DEST_SP, DEST_BP, DEST_SI, DEST_DI:
                begin we = 1'b1; sel = dest[2:0]; mode = FWD_W; end
            DEST_AL, DEST_CL, DEST_DL, DEST_BL:
                begin we = 1'b1; sel = {1'b0, dest[1:0]}; mode = FWD_BLO; end
            DEST_AH, DEST_CH, DEST_DH, DEST_BH:
                begin we = 1'b1; sel = {1'b0, dest[1:0]}; mode = FWD_BHI; end
            DEST_eAX_AL:
                begin we = 1'b1; sel = 3'd0;
                      mode = (op_size == 2'd0) ? FWD_BLO : (op_size == 2'd1) ? FWD_W : FWD_D; end
            DEST_eDX_AH: begin
                we = 1'b1;
                if (op_size == 2'd0) begin sel = 3'd0; mode = FWD_BHI; end  // AH
                else begin sel = 3'd2; mode = (op_size == 2'd1) ? FWD_W : FWD_D; end
            end
            DEST_eCX: begin we = 1'b1; sel = 3'd1; mode = i.addr32 ? FWD_D : FWD_W; end
            DEST_eSI: begin we = 1'b1; sel = 3'd6; mode = i.addr32 ? FWD_D : FWD_W; end
            DEST_eDI: begin we = 1'b1; sel = 3'd7; mode = i.addr32 ? FWD_D : FWD_W; end
            DEST_IRF: if (COUNTR[5:3] != 3'b100 && !irf_is_dr &&
                          !(COUNTR[2:0] == 3'd4 && !i.has_0f && i.opcode == 8'h61))
                begin we = 1'b1; sel = COUNTR[2:0]; mode = is_dword ? FWD_D : FWD_W; end
            default: ;
        endcase
        decode_dly_gpr = {we, sel, mode};
    end
endfunction

// Predecode from uc_next (the microword that becomes uc next cycle); register on
// the same enable as uc so dly_gpr_*_pre_r tracks decode_dly_gpr(uc_dest).
// P2i Lab (dlyw, timing only, 2026-12-23): FROM PORT A'S WORD ALONE. These registers count only while a delay slot runs its word
// (dly_gpr_live), and that word always comes from port A: port B gives the first word of an instruction, which takes a dead slot's place (as it
// issues: then no delay slot follows; or without an issue: then the slot is stale, recipe_slot_stale, and nobody reads these registers),
// comes behind a delay slot, or finds the sequencer idle. pb_slot, which waits for the x87 unit's
// answer to a direct load, chose between the two ports' decodes here: the slowest path of one compile. Check "P2I DLYW" (simulation): in
// every clock with a live slot, what the former choice gave. +p2i_dlyw_break (simulation only, a broken version for it): port B's word.
logic dlyw_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_dlyw_break")) dlyw_break_sim = 1'b1;
// synthesis translate_on
wire [5:0] dly_gpr_pre   = decode_dly_gpr(dlyw_break_sim ? uc_next_b[30:24] : uc_next_a[30:24]);
logic [1:0] hzmask_break_sim = 2'd0;       // +p2i_hzmask_break=2 (data_unit.sv)
// synthesis translate_off
initial if (!$value$plusargs("p2i_hzmask_break=%d", hzmask_break_sim)) hzmask_break_sim = 2'd0;
// synthesis translate_on
reg        dly_gpr_we_pre_r;
reg [2:0]  dly_gpr_sel_pre_r;
reg [1:0]  dly_gpr_mode_pre_r;
reg [3:0]  dly_gpr_w_pre_r;                // P2i Lab (eahit): what it writes: {bytes 3-2, byte 1, byte 0, byte 1 from byte 0}
reg [7:0]  dly_gpr_oh_pre_r;               // P2i Lab (hzmask, data_unit.sv): its register, one bit each; none without a write
always_ff @(posedge clk) begin
    if (!reset_n) begin
        dly_gpr_we_pre_r <= 1'b0; dly_gpr_sel_pre_r <= 3'd0;
        dly_gpr_mode_pre_r <= FWD_D;
        dly_gpr_w_pre_r <= 4'd0;
        dly_gpr_oh_pre_r <= 8'd0;
    end else if (microcode_rom_ce) begin
        dly_gpr_oh_pre_r   <= dly_gpr_pre[5] ? (8'h01 << (dly_gpr_pre[4:2] & {2'b11, hzmask_break_sim != 2'd2})) : 8'd0;         // (hzmask)
        dly_gpr_we_pre_r   <= dly_gpr_pre[5];
        dly_gpr_sel_pre_r  <= dly_gpr_pre[4:2];
        dly_gpr_mode_pre_r <= dly_gpr_pre[1:0];
        dly_gpr_w_pre_r    <= {4{dly_gpr_pre[5]}} & {dly_gpr_pre[1:0] == FWD_D, dly_gpr_pre[1:0] != FWD_BLO,
                                                     dly_gpr_pre[1:0] != FWD_BHI, dly_gpr_pre[1:0] == FWD_BHI};
    end
end
wire       dly_gpr_live = i_rni_delay_ea && !recipe_slot_stale;        // P2i Lab (eahit)
// synthesis translate_off
always @(posedge clk)
    if (reset_n && dly_gpr_live &&
        (dly_gpr_w_pre_r !== ({4{dly_gpr_we_pre_r}} & {dly_gpr_mode_pre_r == FWD_D, dly_gpr_mode_pre_r != FWD_BLO,
                                                       dly_gpr_mode_pre_r != FWD_BHI, dly_gpr_mode_pre_r == FWD_BHI})))
        $fatal(1, "P2I EAHIT MISMATCH: the delay slot writes %b, its mode %0d (write %b)", dly_gpr_w_pre_r, dly_gpr_mode_pre_r, dly_gpr_we_pre_r);
reg [5:0] p2i_dlyw_r;                    // (dlyw) the former choice
longint   p2i_dlyw_n = 0, p2i_dlyw_b = 0;
always @(posedge clk) begin
    if (!reset_n) p2i_dlyw_r <= {4'd0, FWD_D};
    else if (microcode_rom_ce) p2i_dlyw_r <= decode_dly_gpr(uc_next[30:24]);
    if (reset_n && dly_gpr_live) begin
        p2i_dlyw_n <= p2i_dlyw_n + 1;
        if ({dly_gpr_we_pre_r, dly_gpr_sel_pre_r, dly_gpr_mode_pre_r} !== p2i_dlyw_r)
            $fatal(1, "P2I DLYW MISMATCH: the delay slot's word %03x writes %b %0d %0d, before %b %0d %0d", uc_addr, dly_gpr_we_pre_r, dly_gpr_sel_pre_r,
                   dly_gpr_mode_pre_r, p2i_dlyw_r[5], p2i_dlyw_r[4:2], p2i_dlyw_r[1:0]);
    end
    if (reset_n && microcode_rom_ce && pb_slot && (decode_dly_gpr(uc_next_a[30:24]) != decode_dly_gpr(uc_next_b[30:24]))) p2i_dlyw_b <= p2i_dlyw_b + 1;
end
final $display("[z486] dlyw coverage: clocks of a live delay slot %0d, port B's word loaded with another write %0d", p2i_dlyw_n, p2i_dlyw_b);
// synthesis translate_on

// Delay-slot GPR write descriptor (a stale recipe slot word writes nothing).
assign dly_gpr_we = i_rni_delay_ea && !recipe_slot_stale &&
                    dly_gpr_we_pre_r;
wire [2:0] dly_gpr_sel  = dly_gpr_sel_pre_r;
wire [1:0] dly_gpr_mode = dly_gpr_mode_pre_r;
gpr_forward_t dly_gpr_forward;
assign dly_gpr_forward.valid = dly_gpr_we;
assign dly_gpr_forward.dst = dly_gpr_sel;
assign dly_gpr_forward.mode = dly_gpr_mode;
assign dly_gpr_forward.data = dly_fwd_value;


wire       dly_esp_fwd = dly_gpr_we && (dly_gpr_sel == 3'd4);
wire       shc_esp_fwd = recipe_shift_esp;                                         // P2i Lab (shcesp, timing only): a register
// synthesis translate_off
always @(posedge clk)
    if (reset_n && (shc_esp_fwd !== (recipe_shift_write.valid && (recipe_shift_write.dst == 3'd4) && (recipe_shift_write.size != 2'd0))))
        $fatal(1, "P2I SHCESP MISMATCH: a held shift of the stack pointer %b, before: valid %b register %0d size %0d", shc_esp_fwd,
               recipe_shift_write.valid, recipe_shift_write.dst, recipe_shift_write.size);
// synthesis translate_on
wire       vipt_esp_fwd = vipt_load_wb_valid_r &&
                          vipt_load_wb_dst_onehot_r[4];
wire [31:0] vipt_esp_value = (vipt_load_wb_size_r == 2'd1)
                           ? {ESP[31:16], vipt_load_wb_data[15:0]}
                           : vipt_load_wb_data;
// P2i Lab (stkthr, timing only, 2026-12-17): the stack pointer's sources in three kinds: SIGMA (behind an instruction that moves it), a
// value about to be written to it (the delay slot's, the held shift's, the direct load's), ESP itself. address_unit.sv adds the stack
// segment's base to each of the three and takes the kind last: which one it is, is known about as late as the values are.
// Check: "P2I STKTHR MISMATCH" (the former selection, below) and "P2I EATERM" (the address). +p2i_stkthr_break=N (simulation only,
// broken versions for them): 1, a direct load's value is not seen; 2, the carry of SIGMA's sum is not counted for a 16-bit stack;
// 3, a 16-bit write of SP clears the pointer's upper half.
logic [1:0] stkthr_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_stkthr_break=%d", stkthr_break_sim)) stkthr_break_sim = 2'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire esp_is_sig = recipe_esp_fwd || (pop_direct_r && i_first);
`Z486_KEEP_NODE wire esp_is_new = !(recipe_esp_fwd || (pop_direct_r && i_first)) &&
                                  (dly_esp_fwd || shc_esp_fwd || (vipt_esp_fwd && (stkthr_break_sim != 2'd1)));
wire [15:0] esp_w_hi = (stkthr_break_sim == 2'd3) ? 16'd0 : ESP[31:16];
// (the two that come from registers, merged with ESP's upper half before the delay slot's selection)
wire [31:0] esp_reg_fwd = shc_esp_fwd ? {(recipe_shift_write.size == 2'd1) ? esp_w_hi : recipe_shift_data[31:16], recipe_shift_data[15:0]}
                                      : {(vipt_load_wb_size_r == 2'd1) ? esp_w_hi : vipt_load_wb_data[31:16], vipt_load_wb_data[15:0]};
wire [31:0] esp_new = dly_esp_fwd ? {(dly_gpr_mode == FWD_W) ? esp_w_hi : dly_fwd_value[31:16], dly_fwd_value[15:0]} : esp_reg_fwd;
assign forwarded_esp = esp_is_sig ? SIGMA : esp_is_new ? esp_new : ESP;
// synthesis translate_off
wire [31:0] p2i_st3_ref = (recipe_esp_fwd || (pop_direct_r && i_first)) ? SIGMA :
                          dly_esp_fwd  ? (dly_gpr_mode == FWD_W ? {ESP[31:16], dly_fwd_value[15:0]} : dly_fwd_value) :
                          shc_esp_fwd  ? (recipe_shift_write.size == 2'd1 ? {ESP[31:16], recipe_shift_data[15:0]} : recipe_shift_data) :
                          vipt_esp_fwd ? vipt_esp_value : ESP;
longint p2i_st3_n = 0, p2i_st3_s = 0, p2i_st3_d = 0, p2i_st3_h = 0, p2i_st3_v = 0;
always @(posedge clk) begin
    if (reset_n && !$isunknown(p2i_st3_ref) && (forwarded_esp !== p2i_st3_ref))
        $fatal(1, "P2I STKTHR MISMATCH: stack pointer %08x, before %08x (kinds %b%b, slot %b shift %b load %b)", forwarded_esp, p2i_st3_ref,
               esp_is_sig, esp_is_new, dly_esp_fwd, shc_esp_fwd, vipt_esp_fwd);
    if (reset_n && i_issue && i_bus.stack_op) begin
        p2i_st3_n <= p2i_st3_n + 1;
        if (esp_is_sig) p2i_st3_s <= p2i_st3_s + 1;
        else if (dly_esp_fwd) p2i_st3_d <= p2i_st3_d + 1;
        else if (shc_esp_fwd) p2i_st3_h <= p2i_st3_h + 1;
        else if (vipt_esp_fwd) p2i_st3_v <= p2i_st3_v + 1;
    end
end
final $display("[z486] stkthr coverage: stack operations issued %0d, behind SIGMA %0d, a slot's write %0d, a held shift %0d, a load %0d",
               p2i_st3_n, p2i_st3_s, p2i_st3_d, p2i_st3_h, p2i_st3_v);
// synthesis translate_on

// P2i Lab: a 16-bit stack (real mode, V86, 16-bit protected mode) whose pointer is at least
// 16 bytes from both ends of the segment. A direct POP or near RET reads at most 4 bytes at
// the forwarded stack pointer, which is then the registered ESP or one push, pop or CALL
// away from it (at most 4 bytes; roomx, the Fast core: 7 bytes from the upper end): the access stays inside the limit and does not wrap, so
// it needs no limit check. An expand-down stack, and a stack pointer forwarded from any
// other write (MOV SP, ADD SP, a direct RET...), keep the microcode path and its check.
// The delay slot a hardwired PUSH retains rewrites ESP with the value its recipe has just
// committed: that forward is the registered ESP again.
wire        esp_dly_push = dly_esp_fwd && recipe_state.hardwired &&
                           (recipe_state.commit_sel == RECIPE_COMMIT_ESP);
// P2i Lab: with L = the effective limit capped at FFFFh ({limit, FFFh} when page-granular),
// "ESP[15:0] >= 16 and ESP[15:0] + 16 <= L" is "|ESP[15:4] and L >= 16 and ESP[15:0] <= L - 16"
// (17-bit arithmetic, no overflow). The segmentation unit keeps {L >= 16, L - 16} of
// desc_cache[SS] in a register written with its G / limit: no adder after ESP.
// P2i Lab: the ESP part alone (timing study 5, stk5-1): ss16_room_esp = (|ESP[15:4]) &&
// (ESP[15:0] <= ss_room_t_r), the compare written as the lexicographic order of the high and low
// bytes (for 16-bit values x <= T is hi(x) < hi(T), or hi(x) == hi(T) and lo(x) <= lo(T)).
// data_access takes it as the last input of the direct-load candidate (through d2_cand_y0, which
// needs i_bus.stack_op, as ss_direct16 does: the SSROOM start-up rule below still holds);
// ss_room16 keeps the base's value for the SSROOM check.
wire        ss16_hi_lt    = (ESP[15:8] < ss_room_t_r[15:8]);
wire        ss16_hi_eq    = (ESP[15:8] == ss_room_t_r[15:8]);
wire        ss16_lo_le    = (ESP[7:0] <= ss_room_t_r[7:0]);
assign      ss16_room_esp = (|ESP[15:4]) && (ss16_hi_lt || (ss16_hi_eq && ss16_lo_le));
wire        ss_room16 = ss_room_tv_r && ss16_room_esp;
// P2i Lab (roomq, timing only, 2026-12-20): the compare stood at the head of the longest paths of the core: the stack pointer, this
// question, whether D2 holds a direct load, the issue, and every register that the issue loads. It is asked a clock earlier: of the
// pointer as it is, of SIGMA when a push, a pop or a call writes it, of a return's value. Any other new pointer, or a new limit,
// answers "no" for one clock: a POP or a RET that issues in that very clock takes its microcode, as near the stack's ends.
// Check "P2I ROOMQ" (simulation). +p2i_roomq_break=N (simulation only, broken versions for it): 1, the pointer's old value is asked when
// SIGMA writes it; 2, the same for a return's; 3, for any other value; 4, the old limit counts when a word writes a new one.
// (roomdv, timing only, 2026-12-22: with ss_room_tv_r, "the limit is 15 or more", which stood alone at the head of the same paths:
// it changes with the limit only, and a new limit answers "no" anyway. +p2i_roomq_break=5: it is not asked.)
logic [2:0] roomq_break_sim = 3'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_roomq_break=%d", roomq_break_sim)) roomq_break_sim = 3'd0;
// synthesis translate_on
function automatic logic stk_room16(input [15:0] v, input [15:0] t);
    stk_room16 = (|v[15:4]) && ((v[15:8] < t[15:8]) || ((v[15:8] == t[15:8]) && (v[7:0] <= t[7:0])));
endfunction
wire        roomq_sig = stk_room16(SIGMA[15:0], ss_room_t_r);
wire        roomq_ld  = stk_room16(vipt_load_wb_data[15:0], ss_room_t_r);
// P2i Lab (xdown, the Fast core, 2026-12-29): THE STACK OF WINDOWS 95'S 32-BIT PROGRAMS. Its segment is an expand-down one (above a limit of some 50 KB, up to
// 4 GB), not a flat one, so every POP and every near RET in every such program took its microcode, for the limit check there: 2 clocks a POP and 8 to 10 a RET,
// instead of 1 and 3. A pointer from 2 MB up to 2 MB below 4 GB is far from both ends when the limit is below 1 MB (ss_xds, segmentation_unit.sv): they are direct
// loads there, as on a flat stack. The same register says so, asked a clock earlier like the room of a 16-bit stack (a segment has one size or the other); what
// the pointer takes on this edge is asked: itself, SIGMA (a push, a pop, a call: 32 bits), a load that writes all of it (a return). As there, a pointer
// forwarded from any other write goes by the microcode (ss_xd32_pre). Checks "P2I XDOWN" (the register, a direct load's limit).
// +p2i_xdown_off (simulation): as before. +p2i_xdown_break=N (simulation only, broken versions for the checks and the tests): 1, the pointer is not
// looked at; 2, the segment is not; 3, nor that the pointer comes from another write; 4, a load that writes SP alone counts.
logic [2:0] xdown_break_sim = 3'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_xdown_break=%d", xdown_break_sim)) xdown_break_sim = 3'd0;
// synthesis translate_on
function automatic logic stk_mid32(input [31:0] v);
    stk_mid32 = (|v[31:21]) && !(&v[31:21]);
endfunction
// P2i Lab (tim25, timing only, 2026-12-31): ONE REGISTER FOR EACH SOURCE OF THE POINTER: ESP as it is, SIGMA, a load's value, the two early ones of a stack frame. Which of them it is, by the register file's write enables, is
// the last signal of the clock; it went through the 32-bit stack's choice, the 16-bit stack's and their OR, now it is the last gate's. Check "P2I TIM25" (simulation): the former register.
wire        rq_e16 = (!ss_room_we || (roomq_break_sim == 3'd4)) && (ss_room_tv_r || (roomq_break_sim == 3'd5)) && !desc_cache[SEG_SS].D_B;
wire        rq_x32 = ss_xds || ((xdown_break_sim == 3'd2) && desc_cache[SEG_SS].D_B);
`Z486_KEEP_NODE wire rq_k = (rq_e16 && ss16_room_esp) || (rq_x32 && stk_mid32(ESP));
`Z486_KEEP_NODE wire rq_s = (rq_e16 && ((roomq_break_sim == 3'd1) ? ss16_room_esp : roomq_sig)) || (rq_x32 && stk_mid32(SIGMA));
`Z486_KEEP_NODE wire rq_l = (rq_e16 && ((roomq_break_sim == 3'd2) ? ss16_room_esp : roomq_ld)) || (rq_x32 && (esp32_ld || (xdown_break_sim == 3'd4)) && stk_mid32(vipt_load_wb_data));
`Z486_KEEP_NODE wire rq_o = (rq_x32 && ((esp32_ai && stk_mid32(ESP)) || (esp32_bp && stk_mid32(EBP)) || (xdown_break_sim == 3'd1))) || (rq_e16 && (roomq_break_sim == 3'd3) && ss16_room_esp);
always_ff @(posedge clk) begin
    rq_k_r <= reset_n && esp16_keep && rq_k;
    rq_s_r <= reset_n && esp16_sig && rq_s;
    rq_l_r <= reset_n && esp16_ld && rq_l;
    rq_o_r <= reset_n && rq_o;
end
// synthesis translate_off
wire        xd32_ptr = (esp16_keep && stk_mid32(ESP)) || (esp16_sig && stk_mid32(SIGMA)) ||
                       (esp16_ld && (esp32_ld || (xdown_break_sim == 3'd4)) && stk_mid32(vipt_load_wb_data)) ||
                       (esp32_ai && stk_mid32(ESP)) || (esp32_bp && stk_mid32(EBP));                 // (espold, data_unit.sv)
wire        xd32_d   = (ss_xds || ((xdown_break_sim == 3'd2) && desc_cache[SEG_SS].D_B)) && (xd32_ptr || (xdown_break_sim == 3'd1));
logic       p2i_rq16_old;
always @(posedge clk) if ((reset_n === 1'b1) && !$isunknown(p2i_rq16_old) && (p2i_rq16_old !== ss16_room_q))
    $fatal(1, "P2I TIM25 MISMATCH: the stack has room %b, before %b (ESP %08x, by itself %b SIGMA %b a load %b another %b)", ss16_room_q, p2i_rq16_old, ESP, rq_k_r, rq_s_r, rq_l_r, rq_o_r);
always_ff @(posedge clk)
    p2i_rq16_old <= reset_n && (((!ss_room_we || (roomq_break_sim == 3'd4)) && (ss_room_tv_r || (roomq_break_sim == 3'd5)) && !desc_cache[SEG_SS].D_B &&
                   ((esp16_keep && ss16_room_esp) || (esp16_sig && ((roomq_break_sim == 3'd1) ? ss16_room_esp : roomq_sig)) ||
                    (esp16_ld && ((roomq_break_sim == 3'd2) ? ss16_room_esp : roomq_ld)) || ((roomq_break_sim == 3'd3) && ss16_room_esp))) || xd32_d);
// P2i Lab (vplo): the data cache's own copy of the address of the read that resolves, in every clock in which anybody asks for its answer
longint     p2i_vpl_n = 0;
always @(posedge clk) if (reset_n && data_access_inst.p2i_rq_used) begin
    p2i_vpl_n <= p2i_vpl_n + 1;
    if (memory_inst.cache_unit_inst.dcache_inst.vp_lo_r !== dcache_vipt_resolve_phys_b[11:2])
        $fatal(1, "P2I VPLO MISMATCH: the data cache compares the double word %03x, the read is that of %03x", {memory_inst.cache_unit_inst.dcache_inst.vp_lo_r, 2'b00},
               dcache_vipt_resolve_phys_b[11:0]);
end
final $display("[z486] vplo coverage: clocks in which the data cache's answer is read %0d", p2i_vpl_n);
// synthesis translate_on
wire        ss_xd32_pre = pe && desc_cache[SEG_SS].D_B &&
                          (((!dly_esp_fwd || esp_dly_push) && !shc_esp_fwd && !vipt_esp_fwd) || (xdown_break_sim == 3'd3));
// synthesis translate_off
longint     p2i_xds_n [0:3] = '{default: 0};
wire        p2i_xds_seg = pe && desc_cache[SEG_SS].D_B && !desc_cache[SEG_SS].seg_type[3] && desc_cache[SEG_SS].seg_type[2];
wire [31:0] p2i_xds_lim = desc_cache[SEG_SS].G ? {desc_cache[SEG_SS].limit, 12'hFFF} : {12'd0, desc_cache[SEG_SS].limit};
logic       p2i_eo_r = 1'b0;                     // (espold) the pointer in ESP was asked of the value it comes from
logic       p2i_nf_r = 1'b0;                     // (roomnf) the clock behind a fault: the register may say anything, and nothing issues
always @(posedge clk) begin
    p2i_eo_r <= esp32_ai;
    p2i_nf_r <= any_fault_issue;
    if (reset_n && p2i_nf_r && i_issue && (d2_cls.y0_stk || d2_cls.x0_stk32)) $fatal(1, "P2I ROOMNF MISMATCH: a POP or a RET issues in the clock behind a fault");
end
wire        p2i_xds_mid = (ESP >= 32'h0020_0000 - {24'd0, p2i_eo_r, 7'd0}) && (ESP < 32'hFFE0_0000 + {24'd0, p2i_eo_r, 7'd0});
always @(posedge clk) if (reset_n) begin
    if ((p2i_rq_e >= 2) && !p2i_nf_r && ss_xd32_pre && ss16_room_q && !(p2i_xds_seg && (p2i_xds_lim < 32'h0010_0000) && p2i_xds_mid))
        $fatal(1, "P2I XDOWN MISMATCH: room on a 32-bit stack that has none (ESP %08x limit %08x type %h)", ESP, p2i_xds_lim, desc_cache[SEG_SS].seg_type);
    if (i_issue && p2i_xds_seg && d2_cls.x0_stk32) begin
        if (ss_xd32_pre && ss16_room_q) p2i_xds_n[(i_bus.opcode[7:3] == 5'b01011) ? 0 : 1] <= p2i_xds_n[(i_bus.opcode[7:3] == 5'b01011) ? 0 : 1] + 1;
        else p2i_xds_n[(p2i_xds_mid && (p2i_xds_lim < 32'h0010_0000)) ? 2 : 3] <= p2i_xds_n[(p2i_xds_mid && (p2i_xds_lim < 32'h0010_0000)) ? 2 : 3] + 1;
    end
end
final $display("[z486] xdown coverage: on an expand-down 32-bit stack direct POPs %0d, RETs %0d; by microcode for a late answer %0d, near its ends %0d", p2i_xds_n[0], p2i_xds_n[1],
               p2i_xds_n[2], p2i_xds_n[3]);
// synthesis translate_on
// synthesis translate_off
// P2i Lab: the base's compare, for the "P2I STKSS MISMATCH (room)" check at the head of the
// SSROOM block below.
wire        ss16_room_esp_ref = (|ESP[15:4]) && (ESP[15:0] <= ss_room_t_r);
// "P2I ROOMQ": the register says yes only where the compare does (from the second clock after a reset: a test bench may write the
// registers itself); and how often a POP or a RET lost its direct form by it
int     p2i_rq_e = 0;
longint p2i_rq_n = 0, p2i_rq_lost = 0, p2i_rq_sig = 0, p2i_rq_ld = 0;
logic   p2i_rq_s = 1'b0, p2i_rq_l = 1'b0;
logic [2:0] p2i_rq_k = 3'd0;                  // what the register could not know: 1 a moved value, 2 an ALU result, 3 another write of the word,
longint p2i_rq_c [0:7] = '{default: 0};       // 4 another load's value, 5 a new limit, 0 nothing
always @(posedge clk)
    p2i_rq_k <= ss_room_we ? 3'd5 : (esp16_keep || esp16_sig || esp16_ld) ? 3'd0 :
                (data_unit_inst.gw_al[4] || data_unit_inst.gw_al[12] || data_unit_inst.gw_al[20]) ? 3'd2 :
                (data_unit_inst.gl_y[4] || data_unit_inst.gl_y[12]) ? (data_unit_inst.gy_dv ? 3'd1 : 3'd3) : 3'd4;
always @(posedge clk) begin
    p2i_rq_e <= !reset_n ? 0 : (p2i_rq_e < 3) ? p2i_rq_e + 1 : p2i_rq_e;
    p2i_rq_s <= esp16_sig; p2i_rq_l <= esp16_ld;
    if (reset_n && (p2i_rq_e >= 2) && !p2i_nf_r && !desc_cache[SEG_SS].D_B && ss16_room_q && !(ss_room_tv_r && ss16_room_esp_ref))
        $fatal(1, "P2I ROOMQ MISMATCH: room in the register, none by the compare (SP=%04x T=%04x)", ESP[15:0], ss_room_t_r);
    if (reset_n && i_issue && ss_direct16_pre && d2_cls.y0_stk) begin
        if (ss16_room_q) p2i_rq_n <= p2i_rq_n + 1;
        else if (ss_room_tv_r && ss16_room_esp) begin p2i_rq_lost <= p2i_rq_lost + 1; p2i_rq_c[p2i_rq_k] <= p2i_rq_c[p2i_rq_k] + 1; end
        if (ss16_room_q && p2i_rq_s) p2i_rq_sig <= p2i_rq_sig + 1;
        if (ss16_room_q && p2i_rq_l) p2i_rq_ld <= p2i_rq_ld + 1;
    end
end
final $display("[z486] roomq coverage: POPs and RETs of a 16-bit stack direct %0d (behind a push's or a pop's pointer %0d, a return's %0d), by microcode for a late answer %0d",
               p2i_rq_n, p2i_rq_sig, p2i_rq_ld, p2i_rq_lost);
final $display("[z486] roomq late answers: behind a moved value %0d, an ALU result %0d, another write of the word %0d, another load %0d, a new limit %0d, nothing %0d",
               p2i_rq_c[1], p2i_rq_c[2], p2i_rq_c[3], p2i_rq_c[4], p2i_rq_c[5], p2i_rq_c[0]);
// synthesis translate_on
// synthesis translate_off
// The old expressions. From the second edge after reset (the protected-mode bench and the
// snapshot restore write desc_cache[SS] right after reset; the register takes it up one edge
// later) the register must equal {L >= 16, L - 16} and the room bit the old one, every cycle;
// on the first edge the room bit may differ only while i_bus.stack_op is 0 (ss_direct16
// reaches only d2_vipt_pop and d2_vipt_ret, both qualified by it; i_bus is D2's skel.entry,
// never loaded before the first reset ends).
// (the effective limit capped at FFFFh: {limit, FFFh} when page-granular)
wire [15:0] ss_lim16 = desc_cache[SEG_SS].G
                     ? ((|desc_cache[SEG_SS].limit[19:4]) ? 16'hFFFF
                                                          : {desc_cache[SEG_SS].limit[3:0], 12'hFFF})
                     : ((|desc_cache[SEG_SS].limit[19:16]) ? 16'hFFFF
                                                           : desc_cache[SEG_SS].limit[15:0]);
logic       p2i_roomx_off_chk = 1'b0;                                            // (roomx) +p2i_roomx_off: the segmentation unit reads its own copy
initial if ($test$plusargs("p2i_roomx_off")) p2i_roomx_off_chk = 1'b1;
`ifdef P2I_CORE_FAST
wire [15:0] p2i_room_k = p2i_roomx_off_chk ? 16'd16 : 16'd7;
`else
wire [15:0] p2i_room_k = 16'd16;
`endif
wire        ss_room16_old = (ESP[15:0] >= 16'd16) && (ss_lim16 >= 16'd16) &&
                            (({1'b0, ESP[15:0]} + {1'b0, p2i_room_k}) <= {1'b0, ss_lim16});
wire [16:0] ss_room_thr_old = {(ss_lim16 >= 16'd16), ss_lim16 - p2i_room_k};
longint     p2i_rmx_n = 0;                       // direct POPs and RETs in the bytes won
always @(posedge clk) if (reset_n && i_issue && ss_direct16_pre && d2_cls.y0_stk && ss16_room_q && (({1'b0, ESP[15:0]} + 17'd16) > {1'b0, ss_lim16})) p2i_rmx_n <= p2i_rmx_n + 1;
final $display("[z486] roomx coverage: POPs and RETs of a 16-bit stack direct in the last 16 bytes of the segment %0d", p2i_rmx_n);
int p2i_ssroom_n = 0;
always @(posedge clk) begin
    // P2i Lab: stk5-1's compare (timing study 5), placed first in this block so that a wrong
    // compare reports STKSS before the room check below (which sees it through ss_room16). Both
    // sides are functions of the same registers: every edge with reset_n high, no start-up rule.
    if (reset_n && (^{ESP[15:0], ss_room_t_r} !== 1'bx) && (ss16_room_esp !== ss16_room_esp_ref))
        $fatal(1, "P2I STKSS MISMATCH (room): room %0d old %0d (SP=%04x T=%04x)",
               ss16_room_esp, ss16_room_esp_ref, ESP[15:0], ss_room_t_r);
    if (!reset_n)
        p2i_ssroom_n <= 0;
    else if (p2i_ssroom_n < 2)
        p2i_ssroom_n <= p2i_ssroom_n + 1;
    if (reset_n && (seg_unit.ssr_late_s || seg_unit.ssr_late_d) && i_issue && (i_bus.stack_op || i_bus.has_moffs))
        $fatal(1, "P2I SSRLATE MISMATCH: an instruction (opcode %02x) issues in the clock behind a limit write", i_bus.opcode);
    if (reset_n && p2i_ssroom_n >= 1 && !seg_unit.ssr_late_s && ({ss_room_tv_r, ss_room_t_r} !== ss_room_thr_old))   // (ssrlate)
        $fatal(1, "P2I SSROOM MISMATCH: threshold %0d/%04x expected %0d/%04x (SS G=%0d limit=%05x)",
               ss_room_tv_r, ss_room_t_r, ss_room_thr_old[16], ss_room_thr_old[15:0],
               desc_cache[SEG_SS].G, desc_cache[SEG_SS].limit);
    if (reset_n && (p2i_ssroom_n >= 1 || i_bus.stack_op) && !seg_unit.ssr_late_s && (ss_room16 !== ss_room16_old))
        $fatal(1, "P2I SSROOM MISMATCH: room %0d old %0d (SP=%04x L=%04x threshold %0d/%04x)",
               ss_room16, ss_room16_old, ESP[15:0], ss_lim16, ss_room_tv_r, ss_room_t_r);
end
// synthesis translate_on
// P2i Lab: ss_direct16 in two parts (timing study 5, stk5-1): ss_direct16_pre holds every term
// but the ESP compare (desc_cache[SS], ss_room_tv_r and the registered forward descriptors) and
// ss16_room_esp is the compare. data_access takes both, so that the compare meets the direct-load
// candidate at its last LUT instead of three LUTs before it.
wire        ss_direct16_pre = !desc_cache[SEG_SS].D_B &&
                              (desc_cache[SEG_SS].seg_type[3] || !desc_cache[SEG_SS].seg_type[2]) &&
                              (!dly_esp_fwd || esp_dly_push) &&                       // (roomdv: ss_room_tv_r is in ss16_room_q)
                              !shc_esp_fwd && !vipt_esp_fwd;
wire        ss_direct16 = ss_direct16_pre && ss_room_tv_r && ss16_room_esp;   // the base's value (for the checks)
// synthesis translate_off
// P2i Lab: checks of stk5-1 and stk5-2 in this file (TAG STKSS; the (room) part is the first
// statement of the SSROOM block above).
// "P2I STKSS MISMATCH (direct16)", every edge with reset_n high (both sides are combinational
// functions of the same registers): ss_direct16 must equal the base's expression, verbatim.
// "P2I STKSS MISMATCH (flat)", once an edge with reset_n low has been seen: from the third edge
// after the last reset, {ss_flat32, ds_flat} (registers of the segmentation unit) must equal the
// old ANDs of desc_cache[SS] / [DS]. On the first two edges they may differ (the protected-mode
// bench releases reset on a clock edge and writes desc_cache just after it, as the snapshot
// restore does; the registers take it up one edge
// later) only while i_bus.stack_op, i_bus.has_moffs, d2_resident and i_issue are 0: ss_flat32
// reaches registers only through terms qualified by i_bus.stack_op and through d2_ret_esp (taken
// only under vipt_issue_load, i.e. i_issue), ds_flat only through d2_vipt_moffs (qualified by
// i_bus.has_moffs). i_bus is D2's skel.entry (since skelen the Fast core loads it before the first reset ends, too: skel_v stays 0);
// d2_resident = pb_valid is cleared by the reset and i_issue needs it. (A harness that writes
// desc_cache[2] / [3] in the middle of a run must also write seg_unit.ss_flat32 / ds_flat, as it
// must ss_room_tv / ss_room_t.)
wire ss_direct16_ref = !desc_cache[SEG_SS].D_B &&
                       (desc_cache[SEG_SS].seg_type[3] || !desc_cache[SEG_SS].seg_type[2]) &&
                       ((|ESP[15:4]) && ss_room_tv_r && (ESP[15:0] <= ss_room_t_r)) &&
                       (!dly_esp_fwd || esp_dly_push) &&
                       !shc_esp_fwd && !vipt_esp_fwd;
logic p2i_stk_seen = 1'b0;      // an edge with reset_n low has been seen
int   p2i_stk_n = 0;            // edges with reset_n high since the last one (counts to 2)
always @(posedge clk) begin
    if (!reset_n) begin
        p2i_stk_seen <= 1'b1;
        p2i_stk_n <= 0;
    end else if (p2i_stk_n < 2)
        p2i_stk_n <= p2i_stk_n + 1;
    if (reset_n && (^ss_direct16_ref !== 1'bx) && (ss_direct16 !== ss_direct16_ref))
        $fatal(1, "P2I STKSS MISMATCH (direct16): ss_direct16 %0d old %0d (pre %0d room %0d SP=%04x T=%04x tv=%0d D_B=%0d type=%h dly=%0d push=%0d shc=%0d vipt=%0d)",
               ss_direct16, ss_direct16_ref, ss_direct16_pre, ss16_room_esp, ESP[15:0],
               ss_room_t_r, ss_room_tv_r, desc_cache[SEG_SS].D_B, desc_cache[SEG_SS].seg_type,
               dly_esp_fwd, esp_dly_push, shc_esp_fwd, vipt_esp_fwd);
    if (reset_n && p2i_stk_seen && (^{ss_flat32_ref, ds_flat_ref} !== 1'bx) &&
        !seg_unit.ssr_late_s && !seg_unit.ssr_late_d &&                                        // (ssrlate)
        ({ss_flat32, ds_flat} !== {ss_flat32_ref, ds_flat_ref}) &&
        ((p2i_stk_n >= 2) || d2_resident || i_issue))         // (behind a second reset i_bus still holds an instruction of before it, which never issues)
        $fatal(1, "P2I STKSS MISMATCH (flat): ss_flat32 %0d old %0d, ds_flat %0d old %0d (edge %0d after reset, stack_op %0d moffs %0d resident %0d issue %0d; SS G=%0d D_B=%0d limit=%05x type=%h; DS G=%0d limit=%05x type=%h)",
               ss_flat32, ss_flat32_ref, ds_flat, ds_flat_ref, p2i_stk_n, i_bus.stack_op,
               i_bus.has_moffs, d2_resident, i_issue, desc_cache[SEG_SS].G,
               desc_cache[SEG_SS].D_B, desc_cache[SEG_SS].limit, desc_cache[SEG_SS].seg_type,
               desc_cache[SEG_DS].G, desc_cache[SEG_DS].limit, desc_cache[SEG_DS].seg_type);
end
// synthesis translate_on

// Base/index selectors latched as the instruction enters D2.
// The instruction entering the skeleton, for the port-B dead-slot decision.
`ifdef P2I_CORE_FAST
assign pb_next_instr = bt_v_r ? dtc_entry : d1_issue_entry;           // (brt1) behind a guessed branch comes its target
assign pb_next_modrm = bt_v_r ? dtc_entry.modrm : d1_modrm_raw;       // (tim23)
assign pb_next_op    = bt_v_r ? dtc_entry.opcode : d1_op_raw;         // (tim24)
assign pb_next_0f    = bt_v_r ? dtc_entry.has_0f : d1_0f_raw;
`else
assign pb_next_instr = d1_issue_entry;
assign pb_next_modrm = d1_modrm_raw;
assign pb_next_op    = d1_op_raw;
assign pb_next_0f    = d1_0f_raw;
`endif
assign skel_load_ea_dec = ea_decode_of(d1_issue_entry);
// P2i Lab (dtc, the Fast core): at a flush the registers of D2 take the decoded instruction at the target (it counts when
// dtc_take), else the instruction that D1 hands off.
// (eaidx: the choice between the two is made in address_unit.sv, behind the decode of each)
ea_dec_t d2_kept_ea;
wire     d2_kept_sel;
`ifdef P2I_CORE_FAST
assign pb_ce = pb_load || q_flush_fe;
assign d2_kept_ea = ea_decode_of(dtc_entry);
assign d2_kept_sel = q_flush_fe;
`else
assign pb_ce = pb_load;
assign dtc_take = 1'b0;
assign d2_kept_ea = '0;
assign d2_kept_sel = 1'b0;
`endif
gpr_ref_t ea_base_ref;
gpr_ref_t ea_index_ref;
wire [1:0] ea_vk;                   // P2i Lab (eavld): whether the address in D2 has {an index, a base}, once more
wire [2:0]  ea_base_cmp, ea_index_cmp;       // P2i Lab (eafold): copies of their numbers
wire [19:0] ea_sel_b;                        // P2i Lab (easel): what stands in the address's two terms (address_unit.sv)
wire [17:0] ea_sel_x;
wire [31:0] ea_base_value;
wire [31:0] ea_index_value;
wire [31:0] ea_base_sum, ea_index_sum;       // P2i Lab (eahit): the same as the address's two terms (data_unit.sv)
wire [31:0] ea_partial;                      //   a three-term address's partial sum
wire [31:0] ea_early;

`ifdef P2I_CORE_FAST
// P2i Lab (loop1, the Fast core, 2026-12-16): a LOOP or JCXZ / JECXZ on one word (decoder.sv instr_loop1) finds in D2
// whether it jumps: LOOP when its count register less one is not zero, JCXZ when it is zero; CX in 16-bit code, ECX in
// 32-bit code. The value is the one an address with that base register takes (ea_base_value: the register with the
// writes of this cycle, behind the same interlocks). hardwired_control keeps the answer at the issue for the branch
// uStep. Check "P2I LOOP1": in that uStep the register read in EX (its word's source, DSTREG) says the same.
logic [3:0] loop1_break_sim = 4'd0;
logic       loop_old_sim = 1'b0;
wire   loop_hi0 = !(|ea_base_value[15:1]) && !((i_bus.data32 || (loop1_break_sim == 4'd4)) && (|ea_base_value[31:16]));    // all but bit 0 are zero
wire   loop_d2  = i_bus.opcode[0] ? (loop_hi0 && !ea_base_value[0]) : !(loop_hi0 && ea_base_value[0]);
assign loop_go  = (loop1_break_sim == 4'd1) ? loop_old_sim : loop_d2;
// synthesis translate_off
// broken versions for the checks: +p2i_loop1_break=1, the count register as it was a clock earlier; =4, a 16-bit count tests 32 bits
initial if (!$value$plusargs("p2i_loop1_break=%d", loop1_break_sim)) loop1_break_sim = 4'd0;
always @(posedge clk) loop_old_sim <= loop_d2;
longint p2i_loop2_n = 0, p2i_loop2_w = 0, p2i_loop1_n = 0, p2i_loop1_t = 0, p2i_jcxz1_n = 0, p2i_jcxz1_t = 0;
wire [31:0] p2i_loop1_v  = i.data32 ? dest_value : {16'h0, dest_value[15:0]};
wire        p2i_loop1_go = i.opcode[0] ? (p2i_loop1_v == 32'd0) : (p2i_loop1_v != 32'd1);
logic       p2i_loop1_brk = 1'b0;
initial if ($test$plusargs("p2i_loop1_nochk")) p2i_loop1_brk = 1'b1;       // (the broken versions, seen by a program)
always @(posedge clk)
    if (reset_n && branch_ustep_exec && i.loop1) begin
        if (((branch_ustep_redirect ^ bt_i_r) !== p2i_loop1_go) && !p2i_loop1_brk)          // (loop2: guessed, it jumps when the loop ends)
            $fatal(1, "P2I LOOP1 MISMATCH: op %02x before %08x: jumps %b, count register %08x (data32 %b)",
                   i.opcode, EIP, branch_ustep_redirect, dest_value, i.data32);
        if (i.opcode[0]) begin
            p2i_jcxz1_n <= p2i_jcxz1_n + 1; if (p2i_loop1_go) p2i_jcxz1_t <= p2i_jcxz1_t + 1;
        end else begin
            p2i_loop1_n <= p2i_loop1_n + 1; if (p2i_loop1_go) p2i_loop1_t <= p2i_loop1_t + 1;
            if (bt_i_r) begin p2i_loop2_n <= p2i_loop2_n + 1; if (!p2i_loop1_go) p2i_loop2_w <= p2i_loop2_w + 1; end
        end
    end
final $display("[z486] loop1 coverage: LOOP %0d, %0d taken; JCXZ %0d, %0d taken; (loop2) LOOP guessed %0d, wrongly %0d", p2i_loop1_n, p2i_loop1_t, p2i_jcxz1_n, p2i_jcxz1_t, p2i_loop2_n, p2i_loop2_w);
// synthesis translate_on
`else
assign loop_go = 1'b0;
`endif

// D2-AGU observer
// P2i Lab (lits, decoder.sv): the displacement of a ModR/M address is no longer in the entry, only in its register (d2_disp)
dec_entry_t d2_entry_ea;
always_comb begin
    d2_entry_ea = d2_entry;
    d2_entry_ea.displacement = d2_disp;
end
assign d2_agu_dec = ea_decode_of(d2_entry_ea);
// Use the split cycle only once the incoming entry is resident.
wire d2_ea_three_term = d2_resident && d2_push &&
                        (d2_entry.ea_complex || d2_entry.ea_uses_post_pop_esp);
// P2i Lab (eahit): the second clock of a three-term address, from registers alone: the partial sum is only taken of a complete
// instruction in D2 (d2_ea_three_term), which stays until it issues or a flush clears both.
// P2i Lab (spluse, timing only, 2026-12-20): the register alone: it is only set for a three-term address (d2_ea_split_wait) and the
// instruction stays in D2 until it issues or a flush clears both; the two tests stood in front of the address's 64 selects.
wire d2_split_use = d2_split_use_r;
// synthesis translate_off
always @(posedge clk)
    if (reset_n && d2_resident && d2_push && (d2_split_use !== (d2_ea_three_term && d2_ea_split_done_r)))
        $fatal(1, "P2I EAHIT MISMATCH: the split's second clock %b, before %b", d2_split_use, d2_ea_three_term && d2_ea_split_done_r);
always @(posedge clk)
    if (reset_n && (d2_split_use_r !== (d2_ea_split_done_r && (d2_entry.ea_complex || d2_entry.ea_uses_post_pop_esp))))
        $fatal(1, "P2I EAHIT MISMATCH: the address's copy %b, the split's flag %b, three terms %b", d2_split_use_r, d2_ea_split_done_r,
               d2_entry.ea_complex || d2_entry.ea_uses_post_pop_esp);
always @(posedge clk)                                                                    // (easel)
    if (reset_n && d2_resident && d2_push && (ea_sel_b[9] !== (d2_entry.ea_complex || d2_entry.ea_uses_post_pop_esp)) && (^d2_entry.ea_complex !== 1'bx))
        $fatal(1, "P2I EASEL MISMATCH: three terms by the address's selects %b, by the instruction %b", ea_sel_b[9],
               d2_entry.ea_complex || d2_entry.ea_uses_post_pop_esp);
// synthesis translate_on
wire [31:0] d2_agu_base  = onehot_gpr_mux(d2_agu_dec.base_sel);
wire [31:0] d2_agu_index = onehot_gpr_mux(d2_agu_dec.index_sel);
wire [63:0] d2_agu_prep  = ea_scale_operands(
    d2_agu_base, d2_agu_index, d2_agu_dec.scale, d2_agu_dec.s2b);
wire [31:0] d2_agu_a = d2_agu_prep[63:32];
wire [31:0] d2_agu_b = d2_agu_prep[31:0];
wire [31:0] d2_agu_c = d2_agu_dec.disp;
wire [2:0] d2_agu_seg = d2_entry.mem_seg[2:0];
// P2i Lab (rmwf, data_access.sv): the address fields of the instruction in D2 (a literal address too) against those of the one that stood there a clock before, registers. Bits 11-2 of the
// address itself are compared too (rmw2_same_r), so the displacement needs only the others; those above bit 15 count with 32-bit addresses only.
logic [2:0] rmwf_brk2_sim = 3'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_rmwf_break=%d", rmwf_brk2_sim)) rmwf_brk2_sim = 3'd0;
// synthesis translate_on
wire [31:0] rmwf_disp = d2_entry.has_moffs ? d2_moffs_lit : d2_disp;
wire [45:0] rmwf_key  = {rmwf_disp[31:12], rmwf_disp[1:0], d2_entry.mem_seg, d2_entry.addr32, d2_agu_dec.s2b, d2_agu_dec.scale, d2_agu_dec.index_sel, d2_agu_dec.base_sel};
reg  [45:0] rmwf_key_r;
always_ff @(posedge clk) rmwf_key_r <= rmwf_key;
wire [45:0] rmwf_x    = rmwf_key ^ rmwf_key_r;
assign      rmwf_eq   = (rmwf_x[29:24] == 6'd0) && ((rmwf_x[23:20] == 4'd0) || (rmwf_brk2_sim == 3'd4)) && (rmwf_x[19:0] == 20'd0) &&
                        ((rmwf_x[45:30] == 16'd0) || !d2_entry.addr32 || (rmwf_brk2_sim == 3'd5));
reg  [11:2] rmw2b_dl_r;                                                                     // P2i Lab (rmw2b): the same operand: with the other bits of the displacement
assign      rmw2_eqa  = rmwf_eq && (rmwf_disp[11:2] == rmw2b_dl_r);                         // (tim24)
always_ff @(posedge clk) begin
    rmw2b_dl_r <= rmwf_disp[11:2];
    rmw2b_eq_r <= rmw2_eqa && d2_cls.st;                                                    // (rmwh: the one that waits, not an instruction between the two)
end
// P2i Lab (segsel): a memory operand's segment is one of the six (checked with issue_seg_base)
wire [31:0] d2_agu_segbase = d2_agu_seg[2] ? (d2_agu_seg[0] ? desc_cache[5].base : desc_cache[4].base)
                                           : desc_cache[{1'b0, d2_agu_seg[1:0]}].base;
wire [31:0] d2_agu_lin = (d2_agu_a ^ d2_agu_b ^ d2_agu_c)
                       + (((d2_agu_a & d2_agu_b) | (d2_agu_a & d2_agu_c) |
                           (d2_agu_b & d2_agu_c)) << 1)
                       + d2_agu_segbase;

// GPR-write snoop: one-hot of architectural GPRs written THIS cycle
function automatic [7:0] gpr_wr_expand(input [2:0] sel);
    gpr_wr_expand = (8'h1 << sel) | (8'h1 << {1'b0, sel[1:0]});
endfunction
// GPRs written by the current microword (zero for other destinations).
function automatic [7:0] gpr_dest_mask(input [6:0] dst);
    gpr_dest_mask = 8'h00;
    case (dst)
        DEST_EAX, DEST_AX, DEST_AL, DEST_AH, DEST_eAX_AL:
            gpr_dest_mask = 8'h01;
        DEST_ECX, DEST_CX, DEST_CL, DEST_CH, DEST_eCX:
            gpr_dest_mask = 8'h02;
        DEST_EDX, DEST_DX:
            gpr_dest_mask = 8'h04;
        DEST_eDX_AH:
            gpr_dest_mask = op_size == 2'd0 ? 8'h01 : 8'h04;
        DEST_DL, DEST_DH:
            gpr_dest_mask = 8'h04;
        DEST_EBX, DEST_BX, DEST_BL, DEST_BH:
            gpr_dest_mask = 8'h08;
        DEST_ESP, DEST_SP, DEST_eSP:
            gpr_dest_mask = 8'h10;
        DEST_EBP, DEST_BP:
            gpr_dest_mask = 8'h20;
        DEST_ESI, DEST_SI, DEST_eSI:
            gpr_dest_mask = 8'h40;
        DEST_EDI, DEST_DI, DEST_eDI:
            gpr_dest_mask = 8'h80;
        DEST_DSTREG:
            gpr_dest_mask = gpr_wr_expand(i.dst_reg_sel);
        DEST_SRCREG, DEST_USTEP_BSWAP:
            gpr_dest_mask = gpr_wr_expand(i.src_reg_sel);
        DEST_USTEP_ALU:
            gpr_dest_mask = gpr_wr_expand(i.dst_reg_sel);
        DEST_IRF:
            if (COUNTR[5:3] != 3'b100 && !irf_is_dr &&
                !(COUNTR[2:0] == 3'd4 && !i.has_0f && i.opcode == 8'h61))
                gpr_dest_mask = 8'h01 << COUNTR[2:0];
        default: ;
    endcase
endfunction
wire [7:0] d2_agu_ucmask = exc_au ? gpr_dest_mask(uc_dest) : 8'h00;                                            // (exccopy)
wire [7:0] ea_inval_gpr =
    d2_agu_ucmask |
    (recipe_shift_write.valid ? gpr_wr_expand(recipe_shift_write.dst) : 8'h0) |
    ((exc_au && recipe_mem_write.valid) ? gpr_wr_expand(recipe_mem_write.dst) : 8'h0) |
    ((exc_au && recipe_rni && !any_fault && recipe_state.commit_sel == RECIPE_COMMIT_ALU)
        ? gpr_wr_expand(i.dst_reg_sel) : 8'h0) |
    ((exc_au && recipe_rni && !any_fault && recipe_state.commit_sel == RECIPE_COMMIT_SIGSRC)
        ? gpr_wr_expand(i.src_reg_sel) : 8'h0) |
    ((exc_au && recipe_rni && !any_fault && recipe_state.commit_sel == RECIPE_COMMIT_ESP)
        ? 8'h10 : 8'h0);
// Hold D2 a cycle if a deferred producer writes a base/index on the issue edge.
wire [7:0] d2_split_commit_mask = pend_write_mask;
wire d2_ea_split_refresh = d2_ea_split_done_r &&
    (((d2_agu_dec.base_sel | d2_agu_dec.index_sel) & d2_split_commit_mask) != 8'h00);
// A capture whose base/index is written on the same edge is retried next cycle.
assign d2_ea_split_conflict = ((d2_agu_dec.base_sel | d2_agu_dec.index_sel) &
                               (ea_inval_gpr | d2_split_commit_mask)) != 8'h00;
assign d2_ea_split_wait = d2_ea_three_term &&
                          (!d2_ea_split_done_r || d2_ea_split_refresh);
// P2i Lab (splfold, timing only, 2026-12-23): THE SPLIT'S TWO FLAGS, THE STALL LAST. The issue, the flush and the conflict each held the stall, and
// all three went through the net that starts every instruction and back to these two registers. A waiting split never issues and a
// conflict or a fault clears the flags whatever else happens, so the former statements are: 0 where something else than the running word clears them
// (spl_c = 0), else 0 where the word clears them if nothing stalls (spl_k). Each register has a last gate of its own. Check "P2I SPLFOLD": the
// former statements in every clock. +p2i_splfold_break=N (simulation only, broken versions for it): 1, an issue does not clear them; 2, the running
// word's write is not seen; 3, they are cleared although the word waits.
logic [1:0] splfold_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_splfold_break=%d", splfold_break_sim)) splfold_break_sim = 2'd0;
// synthesis translate_on
wire [7:0] spl_sel = d2_agu_dec.base_sel | d2_agu_dec.index_sel;
wire [7:0] spl_wr  = (recipe_shift_write.valid ? gpr_wr_expand(recipe_shift_write.dst) : 8'h0) | d2_split_commit_mask;      // written whether the word runs or not
wire [7:0] spl_ww  = gpr_dest_mask(uc_dest) | (recipe_mem_write.valid ? gpr_wr_expand(recipe_mem_write.dst) : 8'h0) |       // written if it runs
    ((recipe_rni && (recipe_state.commit_sel == RECIPE_COMMIT_ALU))    ? gpr_wr_expand(i.dst_reg_sel) : 8'h0) |
    ((recipe_rni && (recipe_state.commit_sel == RECIPE_COMMIT_SIGSRC)) ? gpr_wr_expand(i.src_reg_sel) : 8'h0) |
    ((recipe_rni && (recipe_state.commit_sel == RECIPE_COMMIT_ESP))    ? 8'h10 : 8'h0);
`Z486_KEEP_NODE wire spl_c = !flush_hs && !ret_early && !bt_rp_r && !any_fault_issue && ((spl_sel & spl_wr) == 8'h00) && (d2_ea_split_done_r || d2_ea_three_term);
`Z486_KEEP_NODE wire spl_w = uc_exec_ns && ((((spl_sel & spl_ww) != 8'h00) && (splfold_break_sim != 2'd2)) || div_overflow_ns);
`Z486_KEEP_NODE wire spl_k = flush_wd || spl_w ||
                             (branch_redirect_ns ? (!early_redirected || iss_tk) : (iss_n || (iss_h && dcache_vipt_hit_core)) && (splfold_break_sim != 2'd1));
`Z486_KEEP_NODE wire spl_dd_k = spl_c && ((stall_k && (splfold_break_sim != 2'd3)) || !spl_k);
`Z486_KEEP_NODE wire spl_du_k = spl_c && ((stall_k && (splfold_break_sim != 2'd3)) || !spl_k);
assign spl_dd = spl_dd_k;
assign spl_du = spl_du_k;
// synthesis translate_off
wire p2i_spf_old = (q_flush || bt_rp_r || any_fault) ? 1'b0 : (d2_ea_split_wait || d2_ea_split_conflict) ? !d2_ea_split_conflict : i_issue ? 1'b0 : d2_ea_split_done_r;
longint p2i_spf_n[3];
initial for (int k = 0; k < 3; k++) p2i_spf_n[k] = 0;
always @(posedge clk) if (reset_n) begin
    if ({spl_dd, spl_du} !== {2{p2i_spf_old}})
        $fatal(1, "P2I SPLFOLD MISMATCH: the split's flags %b %b, before %b (flush %b fault %b wait %b conflict %b issue %b stall %b)", spl_dd, spl_du, p2i_spf_old,
               q_flush, any_fault, d2_ea_split_wait, d2_ea_split_conflict, i_issue, stall);
    if (d2_ea_split_wait && !d2_ea_split_conflict) p2i_spf_n[0] <= p2i_spf_n[0] + 1;
    if (d2_ea_three_term && d2_ea_split_conflict) p2i_spf_n[1] <= p2i_spf_n[1] + 1;
    if (stall && spl_c && spl_k) p2i_spf_n[2] <= p2i_spf_n[2] + 1;
end
final $display("[z486] splfold coverage: partial sums taken %0d, a register of theirs written %0d, held by a stall %0d", p2i_spf_n[0], p2i_spf_n[1], p2i_spf_n[2]);
// synthesis translate_on
// Clear-all events: segment state may change under any committed seg
// command or descriptor load; the effective-mask mode must be stable.
reg d2_agu_effmask_r;
always_ff @(posedge clk) d2_agu_effmask_r <= eff_mask_pending;
// Only cache-mutating segment commands clear the sidecars.
wire seg_cmd_mutates = (seg_cmd != SEG_CMD_NONE) &&
                       (seg_cmd != SEG_CMD_INIT_SEG) &&
                       (seg_cmd != SEG_CMD_UPDATE_SEG) &&
                       (seg_cmd != SEG_CMD_SPCR);
// P2i Lab: the command term from the microcode word's own command (INIT_SEG, the issue's, never
// mutates), so i_issue enters at the last level.
wire uc_seg_cmd_mutates = (uc_seg_cmd != SEG_CMD_NONE) &&
                          (uc_seg_cmd != SEG_CMD_INIT_SEG) &&
                          (uc_seg_cmd != SEG_CMD_UPDATE_SEG) &&
                          (uc_seg_cmd != SEG_CMD_SPCR);
wire ea_inval_all = (uc_exec && !i_issue && uc_seg_cmd_mutates) ||
                    (d2_agu_effmask_r != eff_mask_pending);
// synthesis translate_off
always @(posedge clk)
    if (reset_n && (ea_inval_all !== ((seg_cmd_valid && seg_cmd_mutates) ||
                                      (d2_agu_effmask_r != eff_mask_pending))))
        $fatal(1, "P2I EA_INVAL MISMATCH: uc_addr=%03x", uc_addr);
// synthesis translate_on

// Eligibility: 32-bit memory ModR/M EA, no moffs/stack, no same-cycle conflict.
wire d2_agu_valid = d2_push &&
                    d2_entry.has_modrm && (d2_entry.modrm[7:6] != 2'b11) &&
                    !d2_entry.has_moffs &&
                    !d2_entry.stack_op && d2_entry.addr32 &&
                    eff_mask_pending &&
                    (((d2_agu_dec.base_sel | d2_agu_dec.index_sel) & ea_inval_gpr) == 8'h00);
wire [31:0] head_ea_lin = d2_agu_lin;
wire        head_ea_v   = d2_agu_valid;

// Same-cycle conflict mask: a write committing at the CONSUMING edge
wire head_ea_usable = head_ea_v &&
    (((i_bus.ea_base_onehot | i_bus.ea_index_onehot) & ea_inval_gpr) == 8'h00) &&
    !ea_inval_all;


//=============================================================================
// Unit 4: Segmentation Unit
//=============================================================================
wire [3:0]  mem_seg_sel;
wire        mem_seg_is_io;
wire        descsw_mode;
wire        mem_is_dtable;
wire        tss_access_flag;
wire [31:0] seg_base_exec;     // microcode relocation view, excluding issue INIT_SEG
wire        eff_mask_exec;

// Segmentation unit command encoder
reg  [3:0]  seg_cmd_target;
reg  [31:0] seg_cmd_data;
reg  [3:0]  uc_seg_target;
wire [2:0]  uc_xd_ix;                  // P2i Lab (xdidx): its descriptor register
reg  [31:0] uc_seg_data;
// Decoded instruction register (all fields from decoder, latched at i_issue)
wire [3:0] modrm_resolved_seg = apply_seg_override_type(
    calc_default_seg_type(i.modrm, i.sib, i.has_sib, i.addr32), i.seg);

// The issuing instruction's segment (INIT_SEG), base and mask come straight from the decoder.
// P2i Lab (segsel, 2026-12-16): mem_seg, resolved at D1's handoff, is the segment that a second
// resolver computed here from the ModR/M and SIB bytes (its value stays as the simulation check);
// it is one of the six, so the base is a choice between six registers, not eight.
wire [3:0]  init_final_seg = i_bus.mem_seg;
wire [31:0] issue_seg_base = i_bus.mem_seg[2] ? (i_bus.mem_seg[0] ? desc_cache[5].base : desc_cache[4].base)
                                              : desc_cache[{1'b0, i_bus.mem_seg[1:0]}].base;
// synthesis translate_off
wire [3:0] p2i_init_default_seg = i_bus.stack_op ? SEG_SS :
                                  i_bus.has_moffs ? SEG_DS :
                                  i_bus.has_modrm ? calc_default_seg_type(i_bus.modrm, i_bus.sib, i_bus.has_sib, i_bus.addr32) :
                                  SEG_DS;
wire [3:0] p2i_init_final_seg = i_bus.stack_op ? p2i_init_default_seg :
                                apply_seg_override_type(p2i_init_default_seg, i_bus.seg);
always @(posedge clk)
    if (reset_n && i_issue && ((i_bus.mem_seg !== p2i_init_final_seg) || (i_bus.mem_seg > SEG_GS)))
        $fatal(1, "P2I MEMSEG MISMATCH: mem_seg %0d, resolved %0d (opcode %02x modrm %02x sib %02x prefix %0d)",
               i_bus.mem_seg, p2i_init_final_seg, i_bus.opcode, i_bus.modrm, i_bus.sib, i_bus.seg);
// synthesis translate_on
wire        issue_eff_mask = (i_bus.stack_op && (pe || !rmss_off_sim))
                           ? desc_cache[SEG_SS].D_B : i_bus.addr32;

// Access width for the limit check (source width for MOVZX/MOVSX).
// P2i Lab: a direct x87 load reads 4 bytes whatever the operand size of the code.
// P2i Lab (limx, timing only): an x87 operand that has not been read yet gives the size, whether or not the word in execution is the
// one that asks for it (x87_direct_mem_req, behind the microcode word): in the others nothing looks at the limit. Check "P2I LIMX"
// (simulation). +p2i_limx_break (simulation only, a broken version for it): also while the operand's read is on its way.
wire       x87_direct_unread;
logic      limx_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_limx_break")) limx_break_sim = 1'b1;
// synthesis translate_on
wire       gp_x87_size = x87_direct_unread || x87_direct_chk || dl_live_r || limx_break_sim;
wire [1:0] gp_access_adj = gp_x87_size ? 2'd3 : uc_probe_byte ? 2'd0 : uc_is_word_op ? 2'd1 :
                           (srcreg_size == 2'd0) ? 2'd0 : (srcreg_size == 2'd2) ? 2'd3 : 2'd1;

wire        mem_op_eligible, gp_fault_mem_op, gp_fault_wr_op, ss_segment_fault;
logic       cr0_off_sim = 1'b0;         // P2i Lab (cr0, below at DEST_CR0)
// synthesis translate_off
initial if ($test$plusargs("p2i_cr0_off")) cr0_off_sim = 1'b1;
// synthesis translate_on
// P2i Lab (dlim): the limit check of the presented word with check_en aside, and the segment
// fault of a direct load dropped past its limit (data_access), with its vector
wire        seg_limit_fault_any, vipt_seg_fault, vipt_seg_ss, vipt_seg_wait;
wire [1:0]  seg_lim_f;                  // P2i Lab (owntwo): the limit check's answer from each register of the offset
wire [3:0]  seg_lim_p;                  // P2i Lab (limx): the same in two halves each
wire        seg_rw_fault;               //   and the segment's write or read permission
wire        x87_wrap, seg_offset_top;   // P2i Lab (xwrap, below)
wire [31:0] ind_lin_iss, ind_lin_exe;   //   the two registers of ind_linear
wire        ind_lin_own;
wire        seg_room8;                  // P2i Lab (m64x): 8 bytes from the presented offset fit
wire        seg_room16;                 // P2i Lab (fmv): 16 bytes from it
wire        seg_lim_al;                 // P2i Lab (fst): the segment's limit ends a double word
// P2i Lab (fmv, the Fast core only, 2026-12-16): REP MOVS's short loop (the words B48-B4F; see "REP MOVS in two clocks a
// double word" below): its read, write and end words in EX
`ifdef P2I_CORE_FAST
localparam bit FMV = 1'b1;
`else
localparam bit FMV = 1'b0;
`endif
wire        uc_fmv_rd  = FMV && uc_active && (uc_buscode == BUSOP_RD_FMV);
wire        uc_lwr     = FMV && uc_active && uc_xw[7];                                   // (xwpre) the write of a short loop:
wire        uc_fmv_wr  = uc_lwr && !uc_buscode[4];                                       //   BUSOP_WR_FMV, REP MOVS's,
wire        uc_fst_wr  = uc_lwr && uc_buscode[4];                                        //   or BUSOP_WR_FST, REP STOS's (P2i Lab, fst: "REP STOS, a double word a clock" below)
wire        uc_fmv_ind = FMV && (uc_buscode == BUSOP_IND_FMV);
wire        uc_fmv_sub1 = (uc[7:6] == 2'b01);
wire        uc_scd_rd  = FMV && uc_active && (uc_buscode == BUSOP_RD_SCD);       // P2i Lab (scd): REP SCAS's (B58-B5A)
wire        uc_scd_t   = FMV && uc_active && (uc_buscode == BUSOP_SCD_T);
prot_transition_t prot_transition;

segmentation_unit #(.RESET_CS_BASE(RESET_CS_BASE)) seg_unit (        // P2i Lab (romlow)
    .clk              (clk),
    .reset_n          (reset_n),
    // Command interface — descriptor cache manipulation
    .seg_cmd_valid    (seg_cmd_valid),
    .stssaf_pulse     (exc_au && uc_aluop == ALUJMP_STSSAF),                // (exccopy)
    .ctssaf_pulse     (exc_au && uc_aluop == ALUJMP_CTSSAF),
    .flt_tss          (gp_fault_r && (flt_entry_r == UADDR_TSS_FAULT[5:3])),        // P2i Lab (tssflt)
    .instr_done       (i_rni_delay || ((recipe_rni || rmw2_rni) && uc_exec)),             // (rmw2)
    .seg_cmd          (seg_cmd),
    .seg_target       (seg_cmd_target),
    .exec_seg_cmd     (uc_seg_cmd),
    .exec_seg_go      (uc_seg_go),                // P2i Lab (segcmd)
    .exec_seg_upd     (uc_seg_pre[7]),            // P2i Lab (segpre)
    .exec_seg_dsw     (uc_seg_pre[8]),
    .exec_seg_target  (uc_seg_target),
    .exec_seg_own     (uc_seg_pre[3:0]),           // P2i Lab (segkind)
    .exec_seg_irf     (uc_seg_pre[6]),
    .exec_irf_own     (irf_own_r),
    .exec_xd_ix       (uc_xd_ix),                  // P2i Lab (xdidx)
    .exec_xd_sts      (uc_xd_pre[5]),              // P2i Lab (xdpre)
    .exec_em_pre      (uc_em_pre),                 // P2i Lab (effpre)
    .exec_em_ss       (uc_seg_pre[4] && seg_mrm_ss_r),
    .exec_seg_wcs     (uc_seg_wc[1:0]),
    .exec_seg_wck     (uc_seg_wc[5:2]),            // P2i Lab (segsrc)
    .exec_seg_sel     (uc_wdst[10:0]),             // P2i Lab (segwt)
    .exec_seg_sr      (i.seg_reg_sel),
    .exec_seg_cnt     (uc_cnt_seg),
    .exec_seg_sval    (seg_sval),                  // P2i Lab (segsrc)
    .exec_seg_tval    (seg_tval),
    .exec_seg_data    (uc_seg_data),
    // P2i Lab (study 7, ssrt): the two sources of uc_seg_data, so that the SS room threshold
    // and the flat flags take each command's payload from its own source
    .exec_seg_dval    (dest_value),
    .exec_seg_aval    (alu_src_data),
    .exec_stssaf      (uc_aluop == ALUJMP_STSSAF),
    .exec_ctssaf      (uc_aluop == ALUJMP_CTSSAF),
    .init_seg_target  (init_final_seg),
    .init_addr32      (i_bus.addr32),
    .init_esc         (xw_bus),                                                // P2i Lab (xwrap)
    .init_stack_op    (i_bus.stack_op),
    .clear_descsw     (uc_dest == DEST_DESSTK),
    .seg_data         (seg_cmd_data),
    // P2i Lab: in the word that carries a shortened descriptor load's tail, OPR_R is the low
    // dword (TMPC takes it only at the end of that word, or holds bytes 2-5).
    .desc_lo          (ldf_tail_word ? OPR_R : TMPC),
    .desc_hi          (desc_raw_hi),
    .slctr            (SLCTR[15:0]),
    .transition       (prot_transition),
    .desc_cache       (desc_cache),
    .ss_room_tv       (ss_room_tv_r),
    .ss_room_t        (ss_room_t_r),
    .ss_room_we       (ss_room_we),                    // P2i Lab (roomq)
    .ss_flat32        (ss_flat32),      // P2i Lab: registered flat flags (stk5-2)
    .ss_xds           (ss_xds),         // P2i Lab (xdown)
    .ds_flat          (ds_flat),
    .idt_base         (idt_base),
    .idt_limit        (idt_limit),
    .gdt_base         (gdt_base),
    .gdt_limit        (gdt_limit),
    // MOV r,DRn reads "-1 -> IRF" with LBAS; SGDT/SIDT's LBAS names its
    // descriptor in the destination and leaves COUNTR stale.
    .lbas_dr_sel      (lbas_dr_k),                                                // P2i Lab (lbdrs)
    .lbas_dr_value    (COUNTR[2] ? 32'h0 : DR03[COUNTR[1:0]]),
    // Segment state
    .seg_sel          (mem_seg_sel),
    .seg_is_io        (mem_seg_is_io),
    .is_dtable        (mem_is_dtable),
    .descsw_mode      (descsw_mode),
    .tss_access_flag  (tss_access_flag),
    // Address translation
    .pe               (pe),
    .vm               (vm),
    .cpl              (cpl),
    .offset           (IND),
    .access_size      (gp_access_adj),
    .check_en         (mem_op_eligible),
    .is_mem_op        (gp_fault_mem_op),
    .is_write         (gp_fault_wr_op),
    .is_write_wd      (uc_xw[8]),              // P2i Lab (gpflat)
    .eff_mask_pending (eff_mask_pending),
    .seg_base_exec    (seg_base_exec),
    .eff_mask_exec    (eff_mask_exec),
    .seg_fault        (seg_gp_fault),
    .is_stack_fault   (ss_segment_fault),
    .limit_fault_any  (seg_limit_fault_any),
    .lim_f            (seg_lim_f),                  // P2i Lab (owntwo)
    .lim_p            (seg_lim_p),                  // P2i Lab (limx)
    .rw_fault         (seg_rw_fault),
    .x87_wrap         (x87_wrap),                   // P2i Lab (xwrap)
    .offset_top       (seg_offset_top),
    .room8            (seg_room8),
    .room16           (seg_room16),                 // P2i Lab (fmv)
    .lim_al           (seg_lim_al),                 // P2i Lab (fst)
    // Decoder D2: issuing instruction, EA recipe, displacement and D2 segment base (ISLA/IESSEG, K2Q)
    .au_instr_issue(iss_au),                   // P2i Lab (isscopy)
    .au_instr(i_bus),
`ifdef P2I_CORE_FAST
    .au_d2_start(skl_en[6]),                   // P2i Lab (skelen)
    .au_d2_start_rst(skl_er),                  // P2i Lab (easrst)
`else
    .au_d2_start(pb_ce),
    .au_d2_start_rst(pb_ce || !reset_n),       // P2i Lab (easrst)
`endif
    .au_d2_ea(skel_load_ea_dec),
    .au_d2_ea_raw(d1_ea_raw),                  // P2i Lab (earraw)
    .au_d2_ea_on(d1_ea_on),
    .au_d2_ea_cx(d1_ea_cx),
    .au_d2_ea_si(d1_ea_si),                   // P2i Lab (lods3)
    .au_d2_ea_kept(d2_kept_ea),                // P2i Lab (eaidx)
`ifdef P2I_CORE_FAST
    .au_d2_kept(skl_q[6]),                     // P2i Lab (skelen)
`else
    .au_d2_kept(d2_kept_sel),
`endif
    .au_d2_ea3_d1(d1_issue_entry.ea_complex || d1_issue_entry.ea_uses_post_pop_esp),       // P2i Lab (easel): three terms
`ifdef P2I_CORE_FAST
    .au_d2_ea3_kept(dtc_entry.ea_complex || dtc_entry.ea_uses_post_pop_esp),
`else
    .au_d2_ea3_kept(1'b0),
`endif
    // P2i Lab (splprep, timing only, 2026-12-23): not "&& !i_issue" any more: in the clock of its issue the instruction reads the sum as it stands, and
    // the next one makes its own before it reads it. 32 registers fewer behind the issue. Checks "P2I EATERM", "P2I EAHIT" (simulation).
    .au_split_ea_prepare(d2_ea_three_term),
    .au_split_ea_use(d2_split_use),            // P2i Lab (eahit)
    .au_split_ea_adjust(d2_entry.ea_uses_post_pop_esp ? (d2_entry.data32 ? 3'd4 : 3'd2) : 3'd0),
    .au_displacement(d2_agu_dec.disp),
    .au_moffs_lit(d2_moffs_lit),               // P2i Lab (mofflit)
    .au_branch_relative(i_bus.rel_branch_kind != REL_BRANCH_NONE),
    .au_branch_target_eip(issue_target_eip),
    .au_issue_seg_base(issue_seg_base),
    .au_issue_eff_mask(issue_eff_mask),
    // Datapath: I-bus base/index reads and E-stage operands
    .au_ea_base(ea_base_ref),
    .au_ea_index(ea_index_ref),
    .au_ea_vk(ea_vk),                          // P2i Lab (eavld)
    .au_ea_base_cmp(ea_base_cmp),              // P2i Lab (eafold)
    .au_ea_index_cmp(ea_index_cmp),
    .au_ea_sel_b(ea_sel_b),                    // P2i Lab (easel)
    .au_ea_sel_x(ea_sel_x),
    .au_ea_base_value(ea_base_value),
    .au_ea_index_value(ea_index_value),
    .au_ea_base_sum(ea_base_sum),              // P2i Lab (eahit)
    .au_ea_index_sum(ea_index_sum),
    .au_ea_partial(ea_partial),
    .au_forwarded_esp(forwarded_esp),
    .au_esp_new(esp_new),                      // P2i Lab (stkthr)
    .au_esp_sig(SIGMA),
    .au_esp_reg(ESP),
    .au_esp_is_new(esp_is_new),
    .au_esp_is_sig(esp_is_sig),
    .au_source_value(dest_value),
    .au_alu_value(alu_src),
    .au_alu_value_hold(alu_src_r),
    .au_iv_a(iv_a),                            // P2i Lab (ivsrc)
    .au_iv_b(iv_b),
    .au_iv_xa(iv_xa),
    .au_iv_xb(iv_xb),
    .au_iv_m16(iv_m16),
    .au_is_dword(is_dword),
    // Microsequencer: E-stage IND control
    .au_exec(exc_au),                          // P2i Lab (exccopy)
    .au_exec_addr32(i.addr32),
    .au_alu_source(uc_alu_src),
    .au_ind_ctrl(uc_ind_ctrl),
    // Keyed on the microword, not the instruction: a late write fault of the
    // predecessor runs its delivery microcode while a Jcc is the current
    // instruction, and its IN=+ words must add their own ALU constant.
    .au_jcc_word(uc_aluop == ALUJMP_JNcond),
    // Paging and control registers: fault readback
    .au_fault_code(latched_pf_code),
    .au_fault_addr(latched_pf_addr),
    .au_cr3(CR3),
    // LA bus to paging and cache
    .au_issue_linear(issue_ind_linear),
    .au_issue_linear_low(issue_ind_linear_low),
    .au_issue_mem_linear(issue_mem_linear),
    .au_lin_m(iml_m),                          // P2i Lab (linsel)
    .au_lin_w(iml_w),
    .au_lin_c(iml_c),
    .au_lin_ea(iml_ea),
    .au_lin_ea16(iml_ea16),
    .au_lin_oth(iml_oth),
    .au_ea_a16(ea_a16),
    .au_lin_iss(ind_lin_iss),                  // P2i Lab (owntwo)
    .au_lin_exe(ind_lin_exe),
    .au_lin_own(ind_lin_own),
    .au_ind_linear(ind_linear),
    .au_ind_linear_valid(ind_linear_valid),
    // EA bus and IND to control and datapath
    .au_issue_ea(ea_early),
    .au_ea(ea_reg),
    .au_ind(IND),
    .au_ind_delta(IND_DELTA),
    .au_ind_delta_dword(IND_DELTA_DWORD)
);

// Execution-relocation view of the microcode segment command.
// P2i Lab (segpre, timing only, 2026-12-17): the target from the word's predecode (uc_seg_pre): its own, or the one that the
// address, the segment field or COUNTR names. The old form stays as the check "P2I SEGPRE" (simulation).
// P2i Lab (irfix, timing only, 2026-12-20): COUNTR as it was a clock before: no word that names a segment by it runs directly behind one
// that writes it (the words of the fast POPA do, whose destinations are registers: they name no segment). Check "P2I IRFSEG".
// (COUNTR of two clocks before gives the same in every program of tests/: a margin of one more clock.) +p2i_irfseg_break (simulation only, a
// broken version for the check): the neighbour's number.
logic       irfseg_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_irfseg_break")) irfseg_break_sim = 1'b1;
// synthesis translate_on
`Z486_KEEP reg [3:0] irf_seg_r;
`Z486_KEEP reg [2:0] irf_xi_r;
`Z486_KEEP reg       irf_own_r;                         // P2i Lab (segkind): COUNTR names a segment register
wire [3:0] uc_irf_seg = irf_seg_r;
assign uc_cnt_seg = irf_seg_r;                          // P2i Lab (segwt)
// P2i Lab (xdidx, timing only, 2026-12-17): the descriptor register of the word's target (segmentation_unit.sv, xd_idx: ES to GS 0 to
// 5, TR 6, any other 7) directly from the same four sources. The target was put together first, then compared with the segments'
// numbers, then turned into this index. Check "P2I XDIDX MISMATCH" (segmentation_unit.sv). +p2i_xdidx_break=N (simulation only,
// broken versions for it): 1, TR's descriptor is LDT's; 2, COUNTR's FS is taken for ES.
logic [1:0] xdidx_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_xdidx_break=%d", xdidx_break_sim)) xdidx_break_sim = 2'd0;
// synthesis translate_on
// P2i Lab (xdpre, timing only, 2026-12-17): the word's part from registers beside it (ucode_rom.sv xd_pre_predecode), DESCSW's CS and
// STSSAF's SS included; the segment of the instruction's address from a register written with it; one gate between them and the
// index. While the new stack's descriptor is in CS (DESCSW) a target SS was replaced by CS behind that choice: no word selects SS
// there (it would have to name it, or go through the instruction's address: the words from DESCSW to the instruction's end are
// those of a gate's pushes and of a REP's restart); nor does one that reads a descriptor name it by the instruction's segment
// field. STSSAF's index does not wait for the segment in use: where that is not SS, nothing reads the register.
// Check "P2I XDIDX MISMATCH" (segmentation_unit.sv: the index as it was, wherever it is read).
// +p2i_xdpre_break (simulation only, a broken version for it): the address's FS and GS are read as ES and CS.
logic xd_nodsw_sim = 1'b0;                              // (+p2i_segsel_break=1, segmentation_unit.sv)
logic xdpre_break_sim = 1'b0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_segsel_break=1")) xd_nodsw_sim = 1'b1;
    if ($test$plusargs("p2i_xdpre_break")) xdpre_break_sim = 1'b1;
end
// synthesis translate_on
wire [2:0] xi_own = (xd_nodsw_sim && uc_seg_pre[8]) ? 3'd2 :
                    uc_xd_pre[2:0] | {2'b00, (xdidx_break_sim == 2'd1) && (uc_xd_pre[2:0] == 3'd6)};
wire [2:0] xi_mrm = seg_mrm_r & {!xdpre_break_sim, 2'b11};
// P2i Lab (irfptr, 2026-12-22): the register named by COUNTR is a segment register or its descriptor. A word that writes the
// descriptor's attributes or limit (SAR, SLIM) does not write the selector; nor does one that only names the descriptor for the load
// in progress (SPTR: 5A7, "IRF <- NEG1", LFS and LGS in protected mode; LES, LDS and LSS name theirs by a destination that is no
// register). It wrote FFFFh to FS or GS: the good selector replaced it at the end of the load, but a load that failed (#GP, #NP, #SS,
// #PF) left it there, for the handler to save and restore. +p2i_irfptr_break (simulation only): as before.
logic      irfptr_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_irfptr_break")) irfptr_break_sim = 1'b1;
// synthesis translate_on
wire       irf_sel_we = (uc_buscode != BUSOP_SAR) && (uc_buscode != BUSOP_SLIM) && ((uc_buscode != BUSOP_SPTR) || irfptr_break_sim);
wire [5:0] irf_cnt = COUNTR[5:0] ^ {5'd0, irfseg_break_sim};                                                      // (irfix)
wire [2:0] xi_irf_c = ((irf_cnt[5:3] != 3'b100) || (irf_cnt[2:0] == 3'd1) || (irf_cnt[2:1] == 2'b11)) ? 3'd7 :
                      ((xdidx_break_sim == 2'd2) && (irf_cnt[2:0] == 3'd4)) ? 3'd0 : irf_cnt[2:0];
always_ff @(posedge clk) begin
    irf_xi_r  <= xi_irf_c;
    irf_seg_r <= resolve_seg_target(DEST_IRF, 3'd0, irf_cnt);
    irf_own_r <= (resolve_seg_target(DEST_IRF, 3'd0, irf_cnt) != SEG_NONE);
end
wire [2:0] xi_irf = irf_xi_r;
// synthesis translate_off
// P2I IRFSEG: a word that writes or reads a descriptor, or selects a segment, named by COUNTR: COUNTR's own segment
int p2i_irfseg_n = 0;
always @(posedge clk)
    if (reset_n && uc_exec && (uc_dest == DEST_IRF)) begin
        if (((uc_seg_cmd != SEG_CMD_NONE) || (uc_buscode == BUSOP_LAR) || (uc_buscode == BUSOP_LLIM) || (uc_buscode == BUSOP_LBAS)) &&
            (uc_irf_seg !== resolve_seg_target(DEST_IRF, 3'd0, COUNTR[5:0])))
            $fatal(1, "P2I IRFSEG MISMATCH: word %03x names segment %0d by COUNTR %02x, taken %0d", uc_addr,
                   resolve_seg_target(DEST_IRF, 3'd0, COUNTR[5:0]), COUNTR[5:0], uc_irf_seg);
        if (uc_seg_cmd != SEG_CMD_NONE) p2i_irfseg_n <= p2i_irfseg_n + 1;
    end
final if (p2i_irfseg_n != 0) $display("[z486] irfseg coverage: words that write the descriptor named by COUNTR %0d", p2i_irfseg_n);
// synthesis translate_on
assign uc_xd_ix = xi_own | ({3{uc_xd_pre[3]}} & xi_mrm) | ({3{uc_xd_pre[4]}} & xi_irf);
always_ff @(posedge clk) begin
    if (!reset_n)
        seg_mrm_r <= 3'd3;                              // (that of i = 0)
    else if (i_issue)
        seg_mrm_r <= 3'(apply_seg_override_type(calc_default_seg_type(i_bus.modrm, i_bus.sib, i_bus.has_sib, i_bus.addr32), i_bus.seg));
    if (!reset_n)                                       // (effpre)
        seg_mrm_ss_r <= 1'b0;
    else if (i_issue)
        seg_mrm_ss_r <= (apply_seg_override_type(calc_default_seg_type(i_bus.modrm, i_bus.sib, i_bus.has_sib, i_bus.addr32), i_bus.seg) == SEG_SS);
end
// synthesis translate_off
wire [3:0] p2i_sp_old = ldf_tail_word ? SEG_NONE :
                        ((uc_buscode == BUSOP_IND_PLUS_ALU || uc_buscode == BUSOP_IND_ALU2 ||
                          uc_buscode == BUSOP_IND_SRC || uc_buscode == BUSOP_RD_FMV || uc_buscode == BUSOP_WR_FMV ||
                          uc_buscode == BUSOP_IND_FMV) && (uc_dest == DEST_DES_OS || uc_dest == DEST_DES_SR)) ? modrm_resolved_seg :
                        resolve_seg_target(uc_dest, i.seg_reg_sel, COUNTR[5:0]);
always @(posedge clk)
    if (reset_n && (((uc_seg_target !== p2i_sp_old) && (uc_dest != DEST_IRF)) || (uc_seg_pre[7] !== (uc_seg_cmd == SEG_CMD_UPDATE_SEG)) ||      // (irfix)
                    (uc_seg_pre[8] !== (uc_seg_cmd == SEG_CMD_DESCSW))))
        $fatal(1, "P2I SEGPRE MISMATCH: word %03x target %0d, before %0d; UPDATE_SEG %b DESCSW %b, command %0d", uc_addr,
               uc_seg_target, p2i_sp_old, uc_seg_pre[7], uc_seg_pre[8], uc_seg_cmd);
// synthesis translate_on
// P2i Lab (sbrlim, a correction, both cores, 2026-12-24): firstlim's sister. A MOV to a segment register in real or virtual-8086 mode that ends beyond
// the code segment's limit, or is longer than 15 bytes, is refused in its first word's clock, but that word (009) writes the segment's base: the
// exception's handler ran with the old selector and the new base (and with SS the frame itself went elsewhere). A refused first word writes
// no base now. Check "P2I SBRLIM". +p2i_sbrlim_off (simulation): as before. +p2i_sbrlim_break (a broken version for the check): the same.
logic       sbrlim_off_sim = 1'b0, sbrlim_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_sbrlim_off")) sbrlim_off_sim = 1'b1;
initial if ($test$plusargs("p2i_sbrlim_break")) sbrlim_break_sim = 1'b1;
longint     p2i_sb_n = 0;
always @(posedge clk) begin
    if (reset_n && uc_exec && i_first && i_code_limit_r && (uc_seg_go != 7'd0) && !sbrlim_off_sim)
        $fatal(1, "P2I SBRLIM MISMATCH: the first word %03x of a refused instruction at %08x writes a segment's descriptor", uc_addr, TMPeIP);
    if (reset_n && uc_exec && sbr_refused && (uc_buscode == BUSOP_SBRM)) p2i_sb_n <= p2i_sb_n + 1;
end
final if (p2i_sb_n != 0) $display("[z486] sbrlim coverage: refused loads of a segment register %0d", p2i_sb_n);
// synthesis translate_on
wire        sbr_refused = i_first && i_code_limit_r && !sbrlim_off_sim && !sbrlim_break_sim;
// P2i Lab (len16es, a correction, both cores, 2026-12-24): behind 15 prefix bytes and the opcode 88h or 89h the row of the decode tables, read a clock before the
// 0F flag of len15, is 00A, whose first word writes the visible ES. That instruction is refused in the same clock (#GP(0)), and a refused first word writes no
// selector now. In protected mode 8Eh does the same (its row holds 00E there, the same word). No other opcode and no other register is reached that way (gm_len,
// real mode, 1,536 instructions; lvV21_a0 to a5, protected and virtual-8086 mode, 2,304). +p2i_len16es_off (simulation): as before.
logic       len16es_off_sim = 1'b0, len16es_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_len16es_off")) len16es_off_sim = 1'b1;
initial if ($test$plusargs("p2i_len16es_break")) len16es_break_sim = 1'b1;
// Check: a refused first word writes no selector (+p2i_len16es_break must stop on gm_len and lvV21_m).
logic [79:0] p2i_l16_r;
logic        p2i_l16_v = 1'b0;
int unsigned p2i_l16_n = 0;
always @(posedge clk) begin
    if (reset_n && p2i_l16_v && !len16es_off_sim && ({ES, SS, DS, FS, GS} !== p2i_l16_r))
        $fatal(1, "P2I LEN16ES MISMATCH: ES SS DS FS GS %020x behind the first word of a refused instruction, before %020x", {ES, SS, DS, FS, GS}, p2i_l16_r);
    p2i_l16_v <= reset_n && uc_exec && i_first && i_code_limit_r;
    p2i_l16_r <= {ES, SS, DS, FS, GS};
    if (reset_n && uc_exec && i_first && i_code_limit_r) p2i_l16_n <= p2i_l16_n + 1;
end
final if (p2i_l16_n != 0) $display("[z486] len16es coverage: first words of refused instructions %0d", p2i_l16_n);
// synthesis translate_on
always_comb begin
    uc_seg_cmd = SEG_CMD_NONE;
    uc_seg_data = dest_value;
    uc_seg_target = uc_seg_pre[3:0] | {4{ldf_tail_word}} | ({4{uc_seg_pre[4]}} & {1'b0, seg_mrm_r}) |       // (xdpre)
                    {1'b0, {3{uc_seg_pre[5]}} & i.seg_reg_sel} | ({4{uc_seg_pre[6]}} & uc_irf_seg);

    if (uc_dest == DEST_DESCSW) begin
        uc_seg_cmd = SEG_CMD_DESCSW;
    end else begin
        case (uc_buscode)
            BUSOP_IND_PLUS_ALU,
            BUSOP_IND_ALU2,
            BUSOP_RD_FMV,                  // P2i Lab (fmv)
            BUSOP_WR_FMV,
            BUSOP_IND_FMV,
            BUSOP_IND_SRC: begin
                uc_seg_cmd = SEG_CMD_UPDATE_SEG;
            end
            BUSOP_SBRM: begin
                if ((!pe || vm) && !sbr_refused)                                 // (sbrlim)
                    uc_seg_cmd = SEG_CMD_SBRM;
            end
            BUSOP_SAR: begin
                uc_seg_cmd = SEG_CMD_SAR;
            end
            BUSOP_SLIM: begin
                uc_seg_cmd = (uc_dest == DEST_DESPTR)
                           ? SEG_CMD_SLIM_TABLE : SEG_CMD_SLIM;
            end
            BUSOP_SBAS: begin
                if (uc_dest == DEST_DESPTR)
                    uc_seg_cmd = SEG_CMD_SBAS;
            end
            BUSOP_SDEH: begin
                if (pe && !gate_detect_cond)   // use cond, not _now (uc_exec already in valid)
                    uc_seg_cmd = SEG_CMD_SDEH;
            end
            BUSOP_SDES: begin
                if (pe && !gate_detect_cond) begin
                    uc_seg_cmd = SEG_CMD_SDES;
                    uc_seg_data = alu_src_data;
                end
            end
            BUSOP_SDEL: begin
                if (pe && !gate_detect_cond && !ldf_eslot_r) begin               // (seg1: ldf_eslot_r)
                    uc_seg_cmd = SEG_CMD_SDEL;
                    // SDEL's descriptor-low operand is encoded in the ALU source
                    // field. Most sites use TMPC, but cross-privilege CALL uses TMPD.
                    uc_seg_data = alu_src_data;
                end
            end
            BUSOP_SPCR: begin
                uc_seg_cmd = SEG_CMD_SPCR;
            end
            default: ;
        endcase
    end
    // P2i Lab: the SDEH and SDES of a descriptor load whose tail is skipped (see ldf_ret):
    // one full-descriptor write to the segment the routine was loading. The carrying word
    // has no segment command of its own.
    // (uc_seg_target above: SEG_NONE, all ones)
    if (ldf_tail_word) begin
        uc_seg_cmd = SEG_CMD_DESC;
    end
end
// P2i Lab (segcmd, timing only, 2026-12-17): the same descriptor writes from the word's predecode, for the segment unit's registers.
// Check "P2I SEGCMD". +p2i_segcmd_break=N (simulation only, broken versions for it): 1, a real mode load writes nothing; 2, a gate's
// descriptor is written too.
logic [1:0] segcmd_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_segcmd_break=%d", segcmd_break_sim)) segcmd_break_sim = 2'd0;
// synthesis translate_on
logic       wbgo_break_sim = 1'b0;                          // P2i Lab (wbgo, segmentation_unit.sv)
// synthesis translate_off
initial if ($test$plusargs("p2i_wbgo_break")) wbgo_break_sim = 1'b1;
// synthesis translate_on
assign uc_seg_go = {ldf_tail_word, {6{!ldf_tail_word}} & uc_seg_wc &
                                   {(!pe || vm) && !sbr_refused && (segcmd_break_sim != 2'd1), 2'b11,      // (sbrlim)
                                    {3{pe && (!gate_detect_cond || (segcmd_break_sim == 2'd2))}} & {2'b11, !ldf_eslot_r || wbgo_break_sim}}};      // (seg1)
// synthesis translate_off
longint p2i_sgc_n = 0;
always @(posedge clk) if (reset_n) begin
    if (!wbgo_break_sim &&
        (uc_seg_go !== {uc_seg_cmd == SEG_CMD_DESC, uc_seg_cmd == SEG_CMD_SBRM, uc_seg_cmd == SEG_CMD_SAR, uc_seg_cmd == SEG_CMD_SLIM,
                        uc_seg_cmd == SEG_CMD_SDEH, uc_seg_cmd == SEG_CMD_SDES, uc_seg_cmd == SEG_CMD_SDEL}))
        $fatal(1, "P2I SEGCMD MISMATCH: word %03x writes %b, command %0d (bus code %02x destination %02x)", uc_addr, uc_seg_go, uc_seg_cmd,
               uc_buscode, uc_dest);
    if (uc_exec && (uc_seg_go != 7'd0)) p2i_sgc_n <= p2i_sgc_n + 1;
end
final $display("[z486] segcmd coverage: descriptor writes %0d", p2i_sgc_n);
// synthesis translate_on

always_comb begin
    if (i_issue) begin
        seg_cmd = SEG_CMD_INIT_SEG;
        seg_cmd_target = init_final_seg;
        seg_cmd_data = dest_value;
    end else begin
        seg_cmd = uc_seg_cmd;
        seg_cmd_target = uc_seg_target;
        seg_cmd_data = uc_seg_data;
    end
end


//=============================================================================
// Unit 5: Paging Unit (including TLB)
//=============================================================================

// Access width: two bytes for RD W, |IND_DELTA| for WR W, else the source width.
// P2i Lab (selw, 2026-12-22): A SELECTOR IS READ AS TWO BYTES, as the 80386's word "RD W" says, and as its captures show. With a step of
// four in front (the selector behind a 32-bit offset, the slot of a 32-bit POP, a TSS) four bytes were read, two of them for nothing:
// LES, LDS, LFS, LGS and LSS r32, a far JMP or CALL through memory and POP of a segment register raised a page fault when only
// those two lay in the next page and that page was not present, which can stop a correct program. And a 32-bit PUSH of a segment
// register writes the two bytes of the register (Intel, "Selector Pushes and Pops": the Intel486 too): the upper half of its slot stays as it
// was. The other words that write a selector (the frames of an interrupt or a call, a TSS) write four, as they did.
// +p2i_selw_off (simulation): as before.
// P2i Lab: the +-4 test is made when IND_DELTA is written (address_unit), not here every cycle.
wire ind_delta_dword = IND_DELTA_DWORD;
// synthesis translate_off
always @(posedge clk)
    if (reset_n && (IND_DELTA_DWORD !== ((IND_DELTA == 32'd4) || (IND_DELTA == -32'd4))))
        $fatal(1, "P2I IND_DELTA_DWORD MISMATCH: uc_addr=%03x ind_delta=%08x flag=%0d",
               uc_addr, IND_DELTA, IND_DELTA_DWORD);
// synthesis translate_on
logic      selw_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_selw_off")) selw_off_sim = 1'b1;
// synthesis translate_on
wire [1:0] mem_eff_size = uc_probe_byte ? 2'd0 : uc_is_word_op
                          ? ((ind_delta_dword && (uc_is_write || selw_off_sim) && !uc_force_word) ? 2'd2 : 2'd1) :
                          uc_is_dword_op ? 2'd2 : srcreg_size;
// synthesis translate_off
longint p2i_selw_r = 0, p2i_selw_w = 0;
always @(posedge clk) if (reset_n && uc_exec && mem_op_eligible && uc_is_word_op && ind_delta_dword && !uc_probe_byte && !selw_off_sim) begin
    if (!uc_is_write) p2i_selw_r <= p2i_selw_r + 1;
    else if (uc_addr == 12'h09B) begin
        p2i_selw_w <= p2i_selw_w + 1;
        if (mem_eff_size != 2'd1) $fatal(1, "P2I SELW: a PUSH of a segment register writes with size %0d", mem_eff_size);
    end
end
final $display("[z486] selw coverage: selectors read behind a step of four %0d, 32-bit pushes of a segment register %0d", p2i_selw_r, p2i_selw_w);
// synthesis translate_on

// P2i Lab (xraw, timing only, 2026-12-17): the word's own source (dest_value) and the x87's result join last, in one LUT, by
// selects that come predecoded beside the word (uc_wr_sel); and the registers that keep a store's data for a later clock take
// them as they are, with their offset and size, and place the bytes behind (data_access.sv: the second part of a store across
// a double word; paging_unit.sv: the data of an OUT), as the data cache and the bus do since stdat. Before, two LUTs of this
// select and two of the placement stood behind the microcode's source tree. Checks "P2I XRAW MISMATCH" (here: the former
// select; there: the former registers) and "P2I STDAT". +p2i_xraw_break=N (simulation only, broken versions for them): 1, the
// data of a PUSH or a MOV from OPR_W; 2, an OUT's data not placed; 3, the second part of a store placed as the first.
logic [1:0] xraw_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_xraw_break=%d", xraw_break_sim)) xraw_break_sim = 2'd0;
// synthesis translate_on
// P2i Lab (wrown, space only, 2026-12-23): a WR W had a reader of its own for sixteen sources. Every such word has OPR_W as its destination,
// and its source is among those of the common tree (dest_value): it goes the same way as the other words that write their own source.
// Reading words (RD W, RD_OPR W) have no data: what stands here in their clocks is not used. Checks "P2I XRAW" (every word that is no
// read, against the former select) and "WR-W SOURCE MUX MISMATCH". +p2i_spc_break=2: a WR W writes OPR_W's old value.
wire        mw_own = uc_wr_sel[0] && (xraw_break_sim != 2'd1) && !((spc_break_sim == 4'd2) && uc_is_word_op);
wire        mw_st4 = uc_wr_sel[1] && x87_st4_fwd;                                         // P2i Lab (st4)
`Z486_KEEP_NODE wire [31:0] mw_rest = uc_wr_sel[1]  ? (x87_st4_fwd ? 32'd0 : OPR_R) :      // (st8: WR_PLUS too; fmv)
                                      mw_own        ? 32'd0 : OPR_W;                            // (wrown)
assign mem_wdata = mw_rest | ({32{mw_own}} & dest_value) | ({32{mw_st4}} & x87_st4_data);
// P2i Lab (indw, 2026-12-29): no microcode word that writes memory has IND (IRF2) as its source: the way from IND through the source tree to the registers of a store's data is
// not used, and the timing constraints leave it out (z486_mister.sdc). Check "P2I INDW" (simulation) for every word that runs.
// synthesis translate_off
always @(posedge clk)
    if (reset_n && uc_active && uc_is_write && !uc_is_check_write && mw_own && (uc_source == SRC_IRF2))
        $fatal(1, "P2I INDW MISMATCH: the word %03x writes IND to the memory", uc_addr);
// synthesis translate_on
// synthesis translate_off
wire [31:0] p2i_mw_old = (uc_buscode == BUSOP_WR_OPR || uc_buscode == BUSOP_WR_PLUS || uc_buscode == BUSOP_WR_FMV ||
                          uc_buscode == BUSOP_WR_OPR_WORD) ? (x87_st4_fwd ? x87_st4_data : OPR_R) :
                         uc_is_word_op ? data_unit_inst.p2i_wrw_old :
                         (uc_dest == DEST_OPR_W) ? (stack_init_pending ? source_value_live : dest_value) : OPR_W;
always @(posedge clk)
    if (reset_n && uc_active && (uc_buscode != BUSOP_RD_WORD) && (uc_buscode != BUSOP_RD_OPR_WORD) && (mem_wdata !== p2i_mw_old))
        $fatal(1, "P2I XRAW MISMATCH: a write's data %08x, before %08x (word %03x bus code %02x destination %02x select %b)",
               mem_wdata, p2i_mw_old, uc_addr, uc_buscode, uc_dest, uc_wr_sel);
// synthesis translate_on

// synthesis translate_off
always @(posedge clk)
    if (reset_n && uc_exec && (uc_buscode == BUSOP_WR_WORD) &&
        ((data_unit_inst.p2i_wrw_old !== source_value_live) || (uc_dest != DEST_OPR_W)))
        $fatal(1, "WR-W SOURCE MUX MISMATCH: uc_addr=%03x src=%02x dest=%02x narrow=%08x full=%08x",
               uc_addr, uc_source, uc_dest, data_unit_inst.p2i_wrw_old, source_value_live);
// synthesis translate_on

// INVLPG: decoder-registered action; its address is already in IND.
assign invlpg_active = uc_active && i_first &&
    (i.ucode_action == RECIPE_ACTION_INVLPG);
`ifdef P2I_CORE_FAST
// P2i Lab (tline): more events, with pf_spec_global_kill, that end every target line: the caches switched
// off, a page table entry written by the page walker
assign pf_tl_kill_all = cache_off_req || cache_off_sim || paging_walk_wr;
`endif
// P2i Lab (clwuc, both cores, 2026-12-24): its #GP waits for the microcode read of the instruction in front (MOV AL/eAX,moffs with a line that is not in the L1),
// whose delay slot is this very clock: else the older one's register would keep what it had.
wire invlpg_priv = invlpg_active && pe && (cpl != 2'b00);
wire invlpg_priv_fault = invlpg_priv && !ucrd_miss_o;
// P2i Lab (pgcap, timing only, 2026-12-20): without the segment check, which stood in front of the TLB's write port. (Since invseg an INVLPG makes no segment
// check at all. Through a null segment, whose base is FFFFFFFFh here, it drops the page of the address minus 1.)
wire invlpg_request = invlpg_active && !invlpg_priv;
wire invlpg_ack;
// Waiting for an older page walk does not depend on seg_fault.
assign stall_invlpg = invlpg_active && !invlpg_priv_fault && !invlpg_ack;
// RD_FAST uses the authoritative segment checker only as a qualifier. A
// rejection re-enters the original routine, which owns precise fault delivery.
// P2i Lab: the code-segment limit on the sequential flow. The branch routines check their
// target; an instruction reached by falling through must also lie within the limit, or it
// raises #GP(0) with nothing executed (in real mode: an instruction that crosses offset
// FFFFh, or that follows one ending there: the sequential EIP is not truncated to 16 bits).
// The instruction in D2 starts at EIP, or at the target when its issue lands on a control
// transfer's final word.
wire [31:0] cs_limit_eff = desc_cache[SEG_CS].G ? {desc_cache[SEG_CS].limit, 12'hFFF}
                                                : {12'h000, desc_cache[SEG_CS].limit};
// P2i Lab: "issue_start + length - 1 > limit" (33 bits: start 0 with length 0 wraps to
// 1FFFFFFFFh, beyond any limit) as one compare of issue_start against T = limit + 1 - length,
// formed from registers only (desc_cache[CS] and D2's entry): no adder after the late
// issue_start select. T, in 34 bits, lies in -30 .. 2^32: T < 0 is beyond any start; otherwise
// the instruction ends beyond the limit when start > T; the third term is the old wrap.
function automatic logic code_limit_beyond(input [31:0] s, input [4:0] l, input [31:0] m);
    logic [33:0] t;
    t = {2'b00, m} + 34'd1 - {29'd0, l};
    code_limit_beyond = t[33] || ({1'b0, s} > t[32:0]) || ((l == 5'd0) && (s == 32'd0));
endfunction
assign      issue_code_limit = code_limit_beyond(issue_start, i_bus.length, cs_limit_eff);
// P2i Lab (len15, 2026-12-22): more than 15 bytes: the same #GP(0), by the length's bit 4 (decoder.sv, len15)
logic       len15_off_sim = 1'b0;
logic       len15_brk1_sim = 1'b0;
// synthesis translate_off
int         len15_brk_v = 0;
initial if ($test$plusargs("p2i_len15_off")) len15_off_sim = 1'b1;
initial if ($value$plusargs("p2i_len15_break=%d", len15_brk_v)) len15_brk1_sim = (len15_brk_v == 1);
// synthesis translate_on
wire        i_len16 = i_bus.length[4] && !len15_off_sim && !(len15_brk1_sim && (i_bus.length[3:0] == 4'd0));
// synthesis translate_off
// P2i Lab: the old expression (33 bits), kept here only. issue_code_limit is a pure function of
// issue_start, i_bus.length and cs_limit_eff: on every edge, in or out of reset, it must equal
// the old one. At time 0 the RTL's function is compared with the old expression on edge and
// random limits, every length and the starts around the threshold.
wire [32:0] issue_last_byte = {1'b0, issue_start} + {28'd0, i_bus.length} - 33'd1;
wire        issue_code_limit_old = issue_last_byte > {1'b0, cs_limit_eff};
function automatic logic p2i_code_limit_old(input [31:0] s, input [4:0] l, input [31:0] m);
    logic [32:0] x;
    x = {1'b0, s} + {28'd0, l} - 33'd1;
    p2i_code_limit_old = x > {1'b0, m};
endfunction
// The random values come from the block's own xorshift32 (p2i_r), not $urandom: Verilator has
// one shared random stream, and drawing from it here would move the interrupts and toggles that
// the bench and z486.sv draw later (+fuzz_irq_period, +z486_fast_toggle, +z486_cache_toggle).
initial begin : p2i_codelim_selftest
    logic [31:0] p2i_m;
    logic [31:0] p2i_s;
    logic [31:0] p2i_d;
    logic [31:0] p2i_r;
    logic [4:0]  p2i_l;
    p2i_r = 32'h2545_F491;
    for (int p2i_i = 0; p2i_i < 214; p2i_i++) begin
        case (p2i_i)
            0:  p2i_m = 32'h0000_0000;
            1:  p2i_m = 32'h0000_0001;
            2:  p2i_m = 32'h0000_0002;
            3:  p2i_m = 32'h0000_000E;
            4:  p2i_m = 32'h0000_000F;
            5:  p2i_m = 32'h0000_0010;
            6:  p2i_m = 32'h0000_001E;
            7:  p2i_m = 32'h0000_001F;
            8:  p2i_m = 32'h0000_0020;
            9:  p2i_m = 32'h0000_FFFF;
            10: p2i_m = 32'h0001_0000;
            11: p2i_m = 32'h000F_FFFF;
            12: p2i_m = 32'hFFFF_FFFE;
            13: p2i_m = 32'hFFFF_FFFF;
            default: begin
                p2i_r = p2i_r ^ (p2i_r << 13);
                p2i_r = p2i_r ^ (p2i_r >> 17);
                p2i_r = p2i_r ^ (p2i_r << 5);
                p2i_m = p2i_r;
            end
        endcase
        for (int p2i_li = 0; p2i_li < 32; p2i_li++) begin
            p2i_l = p2i_li[4:0];
            for (int p2i_j = 0; p2i_j < 20; p2i_j++) begin
                case (p2i_j)
                    0: p2i_s = 32'h0000_0000;
                    1: p2i_s = 32'h0000_0001;
                    2: p2i_s = p2i_m;
                    3: p2i_s = p2i_m + 32'd1;
                    4: p2i_s = 32'hFFFF_FFFF;
                    5, 6, 7, 8, 9, 10, 11: begin
                        p2i_d = p2i_j - 8;      // d = -3 .. 3 (mod 2^32)
                        p2i_s = p2i_m - {27'd0, p2i_l} + 32'd1 + p2i_d;
                    end
                    default: begin
                        p2i_r = p2i_r ^ (p2i_r << 13);
                        p2i_r = p2i_r ^ (p2i_r >> 17);
                        p2i_r = p2i_r ^ (p2i_r << 5);
                        p2i_s = p2i_r;
                    end
                endcase
                if (code_limit_beyond(p2i_s, p2i_l, p2i_m) !== p2i_code_limit_old(p2i_s, p2i_l, p2i_m))
                    $fatal(1, "P2I CODELIM MISMATCH: self-test start %08x len %0d limit %08x new %b old %b",
                           p2i_s, p2i_l, p2i_m, code_limit_beyond(p2i_s, p2i_l, p2i_m),
                           p2i_code_limit_old(p2i_s, p2i_l, p2i_m));
            end
        end
    end
end
always @(posedge clk)
    if ((^{issue_start, i_bus.length, cs_limit_eff} !== 1'bx) &&
        (issue_code_limit !== issue_code_limit_old))
        $fatal(1, "P2I CODELIM MISMATCH: start %08x len %0d limit %08x new %b old %b",
               issue_start, i_bus.length, cs_limit_eff, issue_code_limit, issue_code_limit_old);
// synthesis translate_on
// P2i Lab (clwait, both cores, 2026-12-24): A CODE LIMIT'S FAULT WAITS FOR THE LOAD IN FRONT. A direct load issues behind an integer load that has only
// probed. If that one misses (the L1 or the TLB) and the younger one's bytes pass the limit of CS, the fault came in the younger one's first clock and
// cleared the older load on its way: its register kept the old value, in the handler and behind it, and after a TLB miss the error code was the
// selector of CS. The fault now waits (clw_r) until the older load has ended: it comes in the clock of its write-back, as beside a hit, or not at all if
// the older one faults. Nothing issues meanwhile (the younger one's token waits in a replay slot), and nothing executes but the first word of a direct POP, whose
// new ESP the fault's 898 takes back. Anything else behind a load issues with
// its hit only. Program tests/p2i/p2i_clwait. Check "P2I CLWAIT": at the fault no direct load is on its way but the instruction's own.
// +p2i_clwait_off (simulation): as before (the check is silent, P2I CLWUC is not). +p2i_clwait_break=N (simulation only, broken versions for it): 1, a load on the slow path is
// not waited for; 2, one in EX or in the replay slot is not.
logic       clwait_off_sim = 1'b0;
logic [1:0] clwait_break_sim = 2'd0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_clwait_off")) clwait_off_sim = 1'b1;
    if (!$value$plusargs("p2i_clwait_break=%d", clwait_break_sim)) clwait_break_sim = 2'd0;
end
// synthesis translate_on
reg         clw_r;
wire        clw_on = uc_active && ((i_first && i_code_limit_r) || clw_r);
wire        clw_hold = vipt_load_front && !clwait_off_sim && !((clwait_break_sim == 2'd1) && vipt_load_slow_busy) &&
                       !((clwait_break_sim == 2'd2) && !vipt_load_slow_busy);
wire        code_limit_fault = clw_on && !clw_hold;
always_ff @(posedge clk) clw_r <= reset_n && clw_on && clw_hold && !any_fault && !interrupt_entry && !q_flush;
// synthesis translate_off
logic   p2i_clw_ld = 1'b0;                  // the instruction in its first clock is a direct load
logic   p2i_clw_f = 1'b0;                   // the fault stood in the clock before, too (a stall)
logic   p2i_clw_um = 1'b0;                  // in the clock before a microcode read was on its way
longint p2i_clw_n = 0, p2i_clw_w = 0, p2i_clw_a = 0, p2i_clw_u = 0;
logic   p2i_clwuc_off = 1'b0;               // (clwuc) +p2i_clwuc_off: as before, the check silent; +p2i_clwuc_break=1: as before, for the check
initial if ($test$plusargs("p2i_clwuc_off")) p2i_clwuc_off = 1'b1;
wire [2:0] p2i_clw_t = 3'(data_access_inst.vipt_load_ex_r.valid) + 3'(data_access_inst.vipt_load_replay_r.valid) +
                       3'(data_access_inst.vipt_load_replay2_r.valid) + 3'(vipt_load_slow_busy);      // the loads on their way
always @(posedge clk) begin
    if (i_issue) p2i_clw_ld <= data_access_inst.vipt_issue_load;
    p2i_clw_f <= reset_n && code_limit_fault;
    if (reset_n && code_limit_fault) p2i_clw_n <= p2i_clw_n + 1;
    if (reset_n && code_limit_fault && clw_r) p2i_clw_w <= p2i_clw_w + 1;
    if (reset_n && clw_r && any_fault && !code_limit_fault) p2i_clw_a <= p2i_clw_a + 1;
    if (reset_n && code_limit_fault && !p2i_clw_f && !page_fault && !clwait_off_sim && (p2i_clw_t !== 3'(p2i_clw_ld)))
        $fatal(1, "P2I CLWAIT MISMATCH: the code limit's fault at %08x while %0d direct loads are on their way (the instruction is one: %b)", EIP,
               p2i_clw_t, p2i_clw_ld);
    p2i_clw_um <= data_access_inst.ucrd_miss_busy;
    // (clwuc: behind a microcode read the refused one's first word waits in EX: it ends in the clock of its fault, like every refused one's without a wait)
    if (reset_n && clw_r && (i_issue || (uc_exec && !(code_limit_fault && p2i_clw_um))))
        $fatal(1, "P2I CLWAIT MISMATCH: an issue %b or an executed word %b (%03x) while the code limit's fault waits", i_issue, uc_exec, uc_addr);
    if (reset_n && (code_limit_fault || invlpg_priv_fault) && data_access_inst.ucrd_miss_busy && !p2i_clwuc_off)
        $fatal(1, "P2I CLWUC MISMATCH: the fault of the instruction at %08x (limit %b, INVLPG %b) while a microcode read of the one in front is on its way", EIP,
               code_limit_fault, invlpg_priv_fault);
    if (reset_n && clw_on && i_first && data_access_inst.ucrd_miss_busy) p2i_clw_u <= p2i_clw_u + 1;
    if (reset_n && clw_on && i_first && vipt_load_front && xl_kept_r)      // (first clock only: a RET that itself lies beyond the limit sets xl_kept_r while it waits)
        $fatal(1, "P2I CLWAIT MISMATCH: a refused transfer behind a load on its way (%08x)", EIP);
end
final $display("[z486] clwait coverage: clocks with a code limit fault %0d, of them behind a load on its way %0d, the older load's fault came first %0d, clocks behind a microcode read that has missed %0d",
               p2i_clw_n, p2i_clw_w, p2i_clw_a, p2i_clw_u);
// synthesis translate_on
reg         xl_pf_r;                    // P2i Lab (xferlim, below): the last word restarted the prefetch beyond the code segment's limit
reg         xl_cnt_r;                   // P2i Lab (loopcx, below): the fault gives back the count of a LOOP
wire        xl_cx;                      // P2i Lab (loopcx, below): in CX
reg   [3:0] dr6_was_r;                  // P2i Lab (xlevt, below): DR6's B3-B0 at the last instruction's first word
reg         xl_out_r;                   // P2i Lab (retord, below): the target of a return to an outer level lies beyond it; SS is being tested
// P2i Lab (xlim): +p2i_xlim_break=N (simulation only, broken versions for p2i_x87_cslim): 1, the x87's command goes; 2, #SS by the operand's segment.
logic [1:0] xlim_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_xlim_break=%d", xlim_break_sim)) xlim_break_sim = 2'd0;
// synthesis translate_on
// P2i Lab (dlim): vipt_seg_fault, the segment fault of a direct load dropped past its limit
// P2i Lab (owntwo, timing only, 2026-12-17): the limit check's two answers (segmentation_unit.sv) come last: what enables them and the
// other faults are worked out beside it
// P2i Lab (gpflat, timing only, both cores, 2026-12-24): THE FAULT'S FRONT. The word came in through its destination's decode, the x87's request, the kind of
// access, this enable and the other faults: six gates and five ways in front of the signal that stops every unit, the slowest path of a compile
// (-5.07 ns). The word's part is a register now (xwpre), what registers give stands in two nodes of its own (gp_el0, gp_wd0), the enable is one gate
// behind the two late ones (the x87's request, the microcode read's stall), and the segment's write or read permission joins the limit check's halves
// (segmentation_unit.sv) instead of the other faults, chosen by a register of the word (uc_xw[8]: it writes, or checks the right to), without a fast
// read's own check, in whose clock this enable is 0: three gates. The same function. Checks "P2I GPFLAT" (below) and "P2I OWNTWO". +p2i_gpflat_break=N
// (simulation only, broken versions for them): 1, the x87's own read is not checked; 2, a word is checked while an older read holds it; 3
// (segmentation_unit.sv), a missing permission is no fault; 4 (x87_unit.sv), the middle word of an m80 load does not ask; 5 (as 3), a write is none.
logic [2:0] gpflat_break_sim = 3'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_gpflat_break=%d", gpflat_break_sim)) gpflat_break_sim = 3'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire gp_el0;                                                          // (below, with mem_op_eligible)
// P2i Lab (invseg, both cores, 2026-12-24): INVLPG makes no segment check: neither the limit nor the rights. Test: lvV4_i1. +p2i_invseg_off (simulation): as before.
logic       invseg_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_invseg_off")) invseg_off_sim = 1'b1;
// synthesis translate_on
`Z486_KEEP_NODE wire gp_wd0 = (invlpg_active && invseg_off_sim) || x87_direct_chk || dl_live_r || (uc_xw[6] && !x87_st4_void);
`Z486_KEEP_NODE wire gp_lim_en = gp_el0 && !(stall_ucrd && (gpflat_break_sim != 3'd2)) && (gp_wd0 || (x87_direct_mem_req && (gpflat_break_sim != 3'd1)));
`Z486_KEEP_NODE wire gp_others = invlpg_priv_fault || code_limit_fault || vipt_seg_fault || xl_pf_r;
assign gp_fault_trigger = (gp_lim_en && (|seg_lim_p)) || gp_others;                   // (limx: one gate behind the four halves)
// P2i Lab (rmidt, segmentation_unit.sv): a fault in this clock is that of a vector past the IDT's limit in real mode: a double fault
wire        rm_idt_fault = gp_lim_en && (mem_seg_sel == SEG_IDT) && !pe;
// synthesis translate_off
// P2I LIMX: where the size differs from the former one, no check is made: neither the word's own, nor a direct load's
wire [1:0] p2i_limx_old = (x87_direct_mem_req || x87_direct_chk || dl_live_r) ? 2'd3 : uc_probe_byte ? 2'd0 : uc_is_word_op ? 2'd1 :
                          (srcreg_size == 2'd0) ? 2'd0 : (srcreg_size == 2'd2) ? 2'd3 : 2'd1;
int        p2i_limx_n = 0;
always @(posedge clk)
    if (reset_n && (p2i_limx_old !== gp_access_adj)) begin
        p2i_limx_n <= p2i_limx_n + 1;
        if ((mem_op_eligible && gp_fault_mem_op && !mem_seg_is_io) || data_access_inst.vipt_ex_live_r || data_access_inst.vipt_rp_live_r)
            $fatal(1, "P2I LIMX MISMATCH: an access of %0d bytes less one checked as %0d (word %03x, x87 unread %b asked %b, a direct load %b %b)",
                   p2i_limx_old, gp_access_adj, uc_addr, x87_direct_unread, x87_direct_mem_req, data_access_inst.vipt_ex_live_r,
                   data_access_inst.vipt_rp_live_r);
    end
final $display("[z486] limx coverage: clocks with another size and no check %0d", p2i_limx_n);
always @(posedge clk)
    if (reset_n && (gp_fault_trigger !== ((seg_gp_fault && !rd_fast_valid_r) || invlpg_priv_fault || code_limit_fault || vipt_seg_fault || xl_pf_r)))
        $fatal(1, "P2I OWNTWO MISMATCH: a fault %b (limit %b enabled %b, others %b), before %b at %08x", gp_fault_trigger, seg_lim_f, gp_lim_en,
               gp_others, (seg_gp_fault && !rd_fast_valid_r) || invlpg_priv_fault || code_limit_fault || vipt_seg_fault, EIP);
// synthesis translate_on

// Deferred GPR commits cancel on any_fault_issue only: a divide overflow fires
// inside the routine, before its RNI, never while a load or hardwired recipe commits.
// synthesis translate_off
always @(posedge clk)
    if (reset_n && div_overflow &&
        (vipt_load_wb_valid_r || recipe_mem_write.valid || recipe_rni))
        $fatal(1, "divide overflow coincides with a deferred GPR commit");
// P2I DIVOVF (divlate): in the clock of a division's overflow nothing issues, the routine runs and its last word but one has not gone by. +p2i_divovf_break (a broken version
// of the check, to see that it reaches IDIV's last test): word 1DE counts as the delay slot.
logic   divovf_break_sim = 1'b0;
initial if ($test$plusargs("p2i_divovf_break")) divovf_break_sim = 1'b1;
longint p2i_dvo_n [0:1];
initial for (int k = 0; k < 2; k++) p2i_dvo_n[k] = 0;
always @(posedge clk) if (reset_n && div_overflow) begin
    if (i_issue || !uc_active || i_rni_delay || (divovf_break_sim && (uc_addr == 12'h1DE)))
        $fatal(1, "P2I DIVOVF MISMATCH: a division's overflow in word %03x beside an issue %b (runs %b, delay slot %b)", uc_addr, i_issue, uc_active, i_rni_delay);
    if (uc_addr == 12'h1DE) p2i_dvo_n[1] <= p2i_dvo_n[1] + 1; else p2i_dvo_n[0] <= p2i_dvo_n[0] + 1;
end
final $display("[z486] divovf coverage: overflows in IDIV's last test %0d, in the words before %0d", p2i_dvo_n[1], p2i_dvo_n[0]);
// synthesis translate_on
// div_overflow fires in the words 193 (AAM), 1CA (DIV), 1D8, 1D9 and 1DE (IDIV; 1DE is the word before its last), nowhere else
// P2i Lab (limlast, timing only, both cores, 2026-12-25): THE LIMIT CHECK LATER IN WHAT WAITS FOR IT. The segment's limit check (the microcode word, the segment, the offset's 32 bits) went through the
// general fault signals into everything that a fault stops: six families of a compile between -4.6 and -5.03 ns. Its four halves (seg_lim_p) enter each reader's own gate now, a kept node of six inputs
// with the other terms ready beside them (in front of a plain wire Quartus put one OR of the halves, and nothing was gained): the two fault signals, the issue's stop (iss_flt), the general registers'
// lanes (afi_gw), the x87's cancel (x87_cnx), the microcode's memory request (if they let it, mrq_ck; whatever they say, mrq_nc; the direct store's route, late too, goes straight into these two);
// elsewhere a direct store's take (data_access.sv, st_tk), a load's forwarding marks (fwl_*), the x87's waiting command (x87_unit.sv). An interrupt acknowledge does not wait for it: its word asks for
// no memory operand, so the check is off (gp_lim_en = 0). Check "P2I LIMLAST" (in the three files): the former signals, in every clock. +p2i_limlast_break=N (simulation only, broken versions for it):
// 1, the marks do not ask the check; 2, a fault does not clear them; 3, the issue does not see the other faults, 9, nor any_fault_issue; 4, no acknowledge goes out; 5, a request past the limit does;
// 6, the x87's waiting command goes without a fault; 7, the x87's cancel, 8, a direct store does not see the check.
logic [3:0] limlast_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_limlast_break=%d", limlast_break_sim)) limlast_break_sim = 4'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire flt_oth   = gp_others || page_fault;
`Z486_KEEP_NODE wire x87_cnx_o = gp_others || page_fault || interrupt_entry || flush_hs;
assign any_fault_issue = (gp_lim_en && (|seg_lim_p)) || (flt_oth && (limlast_break_sim != 4'd9));
assign iss_flt         = (gp_lim_en && (|seg_lim_p)) || (flt_oth && (limlast_break_sim != 4'd3));
`Z486_KEEP_NODE wire afi_gw    = (gp_lim_en && (|seg_lim_p)) || flt_oth;                                  // P2i Lab (gwlane): the same, for the general registers' lanes
`Z486_KEEP_NODE wire x87_cnx   = (gp_lim_en && (|seg_lim_p) && (limlast_break_sim != 4'd7)) || x87_cnx_o;
assign any_fault = any_fault_issue || div_overflow;
// P2i Lab: any_fault without the segment #GP (seg_gp_fault && !rd_fast_valid_r), for the direct
// load's write-back token in data_access: in every cycle in which that token can be set a load
// token holds the segment check off (vipt_load_exec_block -> mem_op_eligible = check_en = 0),
// so seg_gp_fault = 0 and any_fault = wb_fault there ("P2I WBTOK MISMATCH" in data_access).
// P2i Lab (tokwb, timing only, 2026-12-20): without a divide's overflow either (a compare of 32 bits), which comes in no clock with a
// token: DIV issues behind the older loads' hits, its DIV7 / PREDIV words come later than their write-back, and nothing younger goes
// before its end. Check "P2I TOKWB" (data_access.sv). +p2i_tokwb_break (simulation only, a broken version for it): DIV's first word counts.
wire   wb_fault = page_fault || invlpg_priv_fault || code_limit_fault || xl_pf_r ||
                  vipt_seg_wait;    // P2i Lab (dlim, ldlim): set in no token cycle of its own load
// Registered any_fault is used for deferred SIGMA/TMPeSP writes.
always_ff @(posedge clk) any_fault_r <= any_fault;
wire [2:0]  data_fault_code;
wire [31:0] data_cr2_out;
// The executing instruction is older than a blocked frontend fetch. If both
// faults arrive together, preserve the demand-side exception and CR2 value.
// A code fetch's walk can run before the instruction's privilege is
// established (an IRET to ring 3 starts prefetching before it loads CS), so
// a fetch fault takes U/S from the CPL it is raised at; a fetch is a read.
wire [2:0]  pg_fault_code = data_page_fault ? data_fault_code
                                            : {cpl == 2'd3, 1'b0, ifetch_fault_code[0]};
wire [31:0] pg_cr2_out = data_page_fault ? data_cr2_out : ifetch_fault_addr;
assign page_fault = data_page_fault || ifetch_page_fault;
// P2i Lab (dpfirst, both cores, 2026-12-24): THE OLDER INSTRUCTION'S FAULT ALONE. A store whose page is absent raises its fault in the clock in which its
// stall ends: that clock looks like the instruction's end. If the code page behind the instruction was absent too, the fetch's fault was raised one clock
// later and took the place of the store's: CR2 and EIP were those of the next instruction, and the store was lost for good (never written, never faulted).
// The fetch's fault is not raised in the clock of a data page fault now; the handler's own entry flushes the prefetch queue, and the instruction behind
// asks for its page again when its turn has come. It was so in z486 before our changes. Found by random programs whose pages come and go (tests/p2i/p2i_dpfirst).
// Check "P2I DPFIRST": no fetch's page fault in the clock behind any other fault. +p2i_dpfirst_off (simulation): as before (the check is silent);
// +p2i_dpfirst_break (simulation only, a broken version for it): the same with the check.
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_dpfirst_off")) dpfirst_off_sim = 1'b1;
    if ($test$plusargs("p2i_dpfirst_break")) dpfirst_break_sim = 1'b1;
end
longint p2i_dpf_n = 0, p2i_dpf_h = 0;
always @(posedge clk) if (reset_n) begin
    if (ifetch_page_fault) p2i_dpf_n <= p2i_dpf_n + 1;
    if (data_page_fault && decoder_fetch_blocked && i_rni_delay && !stall) p2i_dpf_h <= p2i_dpf_h + 1;
    if (ifetch_page_fault && any_fault_r && !dpfirst_off_sim)
        $fatal(1, "P2I DPFIRST MISMATCH: the fetch's page fault (%08x) behind another fault (EIP %08x, word %03x)", ifetch_fault_addr, EIP, uc_addr);
end
final if (p2i_dpf_n + p2i_dpf_h > 0)
    $display("[z486] dpfirst coverage: fetch page faults %0d, data page faults with a fetch waiting behind them %0d", p2i_dpf_n, p2i_dpf_h);
// synthesis translate_on

// CR3 write detection for TLB flush
assign cr3_write = uc_exec && uc_buscode == BUSOP_SPCR && uc_dest == DEST_PDBR;

// IO request detection
wire mem_is_io = mem_seg_is_io;     // registered in segmentation_unit alongside seg_sel
// P2i Lab (st8): the eight bytes at IND are in one page, and inside the limit of the segment
wire st8_fit = seg_room8 && !((&ind_linear[11:3]) && (|ind_linear[2:0]));
// P2i Lab (x80): the ten bytes of an m80 store the same: sixteen bytes of room (fmv's) stand for ten: nearer to the limit it goes the long way
wire st10_fit = seg_room16 && !((&ind_linear[11:4]) && (ind_linear[3:0] > 4'd6));
wire io_busop_rd = uc_p_io_rd && mem_is_io;
wire io_busop_wr = uc_p_io_wr && mem_is_io;

wire iack_busop = uc_p_iack;        // IACK bus operation (interrupt acknowledge)

// A stale slot word (a dead slot that issued nothing) starts no bus cycle.
// P2i Lab (d2pre, timing only, 2026-12-17): nor did any word behind an instruction's last one when D2 held a direct load
// (!(i_rni_delay && d2_vipt_candidate)): the question waited for D2's decode, the stack pointer and the segment's rights, in
// front of every memory request. No word of the ROM behind an RNI starts a bus cycle, nor one at the target of the jump before a
// conditional RNI; a direct load's own word that is still there is a stale slot word. Check "P2I RNIBUS" (simulation).
// +p2i_rnibus_break (simulation only, a broken version for it): a stale slot word starts its bus cycle.
logic rnibus_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_rnibus_break")) rnibus_break_sim = 1'b1;
// synthesis translate_on
assign mem_op_eligible = core_live && !mem_servicing && (!recipe_slot_stale || rnibus_break_sim) && !stall_ucrd &&
                         !throttle_parked_r && !stall_pace && !vipt_load_exec_block;
// P2i Lab (x1cross, timing only): without the two that stall by themselves (stall_ucrd, stall_pace), for a stall's own term
wire   mem_op_elig_ns  = core_live && !mem_servicing && (!recipe_slot_stale || rnibus_break_sim) && !throttle_parked_r && !vipt_load_exec_block;
assign gp_el0 = mem_op_elig_ns && !stall_pace && !mem_seg_is_io && !rd_fast_valid_r;        // P2i Lab (gpflat): the check's enable without the word and stall_ucrd
// synthesis translate_off
longint p2i_gpf_n [0:3] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if (gp_lim_en !== (mem_op_eligible && ((invlpg_active && invseg_off_sim) || x87_direct_mem_req || x87_direct_chk || dl_live_r ||
                                           (uc_is_mem_busop && (uc_buscode != BUSOP_RD_D) && !x87_st4_void)) && !mem_seg_is_io && !rd_fast_valid_r))
        $fatal(1, "P2I GPFLAT MISMATCH: the segment check's enable %b, before %b (word %03x bus %02x eligible %b, stalled by a read %b, x87 %b %b)", gp_lim_en,
               !gp_lim_en, uc_addr, uc_buscode, mem_op_eligible, stall_ucrd, x87_direct_mem_req, x87_direct_chk);
    if (uc_xw[8] !== (uc_is_write || (uc_is_check_write && !uc_check_read)))
        $fatal(1, "P2I GPFLAT MISMATCH: the word %03x writes or checks the right to %b, before %b", uc_addr, uc_xw[8], !uc_xw[8]);
    if (gp_lim_en && x87_direct_mem_req && !gp_wd0) p2i_gpf_n[0] <= p2i_gpf_n[0] + 1;
    if (gp_el0 && stall_ucrd && (gp_wd0 || x87_direct_mem_req)) p2i_gpf_n[1] <= p2i_gpf_n[1] + 1;
    if (gp_lim_en && seg_rw_fault && !(|seg_lim_f)) p2i_gpf_n[2] <= p2i_gpf_n[2] + 1;
    if (gp_lim_en && (|seg_lim_f)) p2i_gpf_n[3] <= p2i_gpf_n[3] + 1;
end
final $display("[z486] gpflat coverage: x87 reads checked %0d, checks that waited for an older read %0d, faults by the permission alone %0d, by the limit %0d",
               p2i_gpf_n[0], p2i_gpf_n[1], p2i_gpf_n[2], p2i_gpf_n[3]);
// synthesis translate_on
// synthesis translate_off
int p2i_rnibus_n = 0;
always @(posedge clk)
    if (reset_n && mem_op_eligible && i_rni_delay && (uc_busreq || x87_direct_mem_req || x87_direct_chk || gp_fault_mem_op)) begin
        p2i_rnibus_n <= p2i_rnibus_n + 1;
        if (d2_vipt_candidate)
            $fatal(1, "P2I RNIBUS: the word %03x behind an instruction's last one starts a bus cycle (bus %02x, x87 %b %b) while D2 holds a direct load",
                   uc_addr, uc_buscode, x87_direct_mem_req, x87_direct_chk);
    end
final $display("[z486] rnibus: bus words behind an instruction's last word %0d", p2i_rnibus_n);
// synthesis translate_on
// A failed protection test blocks bus operations in its delay slots.
// (P2i Lab, fptr: not the FSAVE / FRSTOR tests' redirects: protection.sv, redirect_prev_bus.)
// (P2i Lab, st4: nor the check and the write of a short x87 store that may not go yet, or falls back)
wire uc_data_busreq = !prot_redirect_prev_bus && !ldf_wslot_r && !acc_void_r && !x87_st4_void &&
                      ((uc_is_mem_busop && !mem_is_io) ||
                       io_busop_rd || io_busop_wr);
assign uc_busreq = uc_data_busreq || iack_busop;
assign mem_req_current = mem_op_eligible && uc_busreq;  // drives paging unit
// Delay prefetch on upcoming demand memory
// P2i Lab: each ROM port's memory-op predecode, pb_slot selecting last
// (uc_next[39] = pb_slot ? uc_next_b[39] : uc_next_a[39]).
wire mem_req_upcoming = (pb_slot ? uc_next_b[39] : uc_next_a[39]) &&
                        !halted && (uc_active || d2_resident);
// synthesis translate_off
always @(posedge clk)
    if (reset_n && (mem_req_upcoming !== (uc_next[39] && !halted && (uc_active || d2_resident))))
        $fatal(1, "P2I PBSLOT MISMATCH: mem_req_upcoming %0d (pb_slot %0d uc_addr %03x)",
               mem_req_upcoming, pb_slot, uc_addr);
// synthesis translate_on

// VM as the current instruction issued. An IRET to V86 sets VM before it
// reads the rest of its frame from the ring-0 stack; those reads stay
// supervisor, while everything a V86 instruction does is user (CPL 3).
reg vm_at_issue;
always_ff @(posedge clk)
    if (!reset_n)
        vm_at_issue <= 1'b0;
    else if (i_issue && !stall)
        vm_at_issue <= vm;

// Implicit supervisor access: descriptor table and TSS reads, cross-privilege
// stack writes, and an IRET's frame after it has entered V86 use CPL=0 for
// paging regardless of current CPL.
wire implicit_supervisor = mem_is_dtable || (mem_seg_sel == SEG_TR) ||
                           descsw_mode || (vm && !vm_at_issue);
assign pg_cpl = implicit_supervisor ? 2'b00 : cpl;
assign pg_cpl_data = ucrd_slow_submit ? ucrd_cpl_r : pg_cpl;   // P2i Lab (pfcpl): the data side's

// Registered fault redirect state.
reg         gp_fault_r;
wire        gp_fault_wait;              // P2i Lab (clwst): its redirect waits for the microcode ROM
reg  [2:0]  flt_entry_r;             // P2i Lab (tssflt): bits 5 to 3 of its address (was ss_fault_r)

// synthesis translate_off
// P2i Lab: check "P2I XRDCPL" (xrdcpl, 2026-12-24): an x87 operand read in its instruction's issue clock takes the level of the program (CS, one clock later), not that of the
// microcode word in EX, which may be a descriptor's read of the instruction in front. "P2I UCRD0" (data_access.sv) compares with the design's own expression only.
reg p2i_xc_r = 1'b0;
int p2i_xc_n = 0, p2i_xc_3 = 0;
always @(posedge clk) begin
    p2i_xc_r <= reset_n && x87_iss_taken;
    if (reset_n && p2i_xc_r) begin
        p2i_xc_n <= p2i_xc_n + 1;
        if (cpl == 2'd3) p2i_xc_3 <= p2i_xc_3 + 1;
        if (ucrd_cpl_r !== cpl)
            $fatal(1, "P2I XRDCPL MISMATCH: an x87 operand read at its issue takes level %0d, the program runs at level %0d (EIP %08x)", ucrd_cpl_r, cpl, EIP);
    end
end
final $display("[z486] xrdcpl coverage: x87 operands read at their issue %0d, at level 3 %0d", p2i_xc_n, p2i_xc_3);
// synthesis translate_on

`Z486_KEEP_NODE wire mrq_e  = mem_op_eligible && (uc_data_busreq || x87_direct_mem_req) && !ucrd_route_pre;               // P2i Lab (limlast)
`Z486_KEEP_NODE wire mrq_ck = mrq_e && !gp_others && !st_route && gp_lim_en;
`Z486_KEEP_NODE wire mrq_nc = (mrq_e && !gp_others && !st_route && !gp_lim_en) || vipt_slow_submit || ucrd_slow_submit;
`Z486_KEEP_NODE wire mem_req_to_paging = mrq_nc || (mrq_ck && (!(|seg_lim_p) || (limlast_break_sim == 4'd5)));
wire        mrq_pre = (mrq_e && !st_route) || vipt_slow_submit || ucrd_slow_submit;                       // the same before any fault (mem_req_precheck)

wire        iack_req_to_paging = mem_op_eligible && iack_busop && !gp_others && (limlast_break_sim != 4'd4);        // (limlast: !gp_fault_trigger)
// synthesis translate_off
longint p2i_lml_n [0:2] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if ({any_fault_issue, iss_flt, afi_gw} !== {3{gp_fault_trigger || page_fault}})
        $fatal(1, "P2I LIMLAST MISMATCH: a fault %b, for every unit %b, for the issue %b, for the registers' lanes %b (word %03x, limit check %b %b, others %b)", gp_fault_trigger || page_fault,
               any_fault_issue, iss_flt, afi_gw, uc_addr, gp_lim_en, seg_lim_p, flt_oth);
    if (x87_cnx !== (gp_fault_trigger || page_fault || interrupt_entry || flush_hs))
        $fatal(1, "P2I LIMLAST MISMATCH: the x87's cancel %b, before %b (word %03x, limit check %b %b, others %b)", x87_cnx, !x87_cnx, uc_addr, gp_lim_en, seg_lim_p, x87_cnx_o);
    if (iack_req_to_paging !== (mem_op_eligible && iack_busop && !gp_fault_trigger))
        $fatal(1, "P2I LIMLAST MISMATCH: an interrupt acknowledge asked for %b, before %b (word %03x, limit check %b %b)", iack_req_to_paging, !iack_req_to_paging, uc_addr, gp_lim_en, seg_lim_p);
    if (mem_req_to_paging !== ((mem_op_eligible && (uc_data_busreq || x87_direct_mem_req) && !gp_fault_trigger && !ucrd_route_pre && !st_route) || vipt_slow_submit || ucrd_slow_submit))
        $fatal(1, "P2I LIMLAST MISMATCH: a memory request %b, before %b (word %03x, limit check %b %b)", mem_req_to_paging, !mem_req_to_paging, uc_addr, gp_lim_en, seg_lim_p);
    if (mrq_pre !== ((mem_op_eligible && (uc_data_busreq || x87_direct_mem_req) && !ucrd_route_pre && !st_route) || vipt_slow_submit || ucrd_slow_submit))
        $fatal(1, "P2I LIMLAST MISMATCH: a memory request before the faults %b, before %b (word %03x)", mrq_pre, !mrq_pre, uc_addr);
    if (gp_lim_en && (|seg_lim_p)) p2i_lml_n[0] <= p2i_lml_n[0] + 1;
    if (flt_oth)                   p2i_lml_n[1] <= p2i_lml_n[1] + 1;
    if (iack_req_to_paging)        p2i_lml_n[2] <= p2i_lml_n[2] + 1;
end
final $display("[z486] limlast coverage: faults of the word's own check %0d, others %0d; clocks with an interrupt acknowledge asked for %0d", p2i_lml_n[0], p2i_lml_n[1], p2i_lml_n[2]);
// synthesis translate_on
// P2i Lab (reqadr): a waiting microcode read (ucrd_slow_req_r) beside a write of REP MOVS's short loop, or behind a request in
// service, asks nothing in this clock, and the write does not come here: the register alone, in place of ucrd_slow_submit
wire        mem_write_now = (x87_direct_mem_req || vipt_slow_submit || ucrd_slow_req_r) ? 1'b0 :
                            (uc_is_write || (io_busop_wr && mem_is_io));
// synthesis translate_off
always @(posedge clk) if (reset_n) begin
    if (mem_req_to_paging && (mem_write_now !== ((x87_direct_mem_req || vipt_slow_submit || ucrd_slow_submit) ? 1'b0 :
                                                 (uc_is_write || (io_busop_wr && mem_is_io)))))
        $fatal(1, "P2I REQADR MISMATCH: a request with a waiting microcode read behind it is a write (word %03x)", uc_addr);
    if (ucrd_slow_req_r && vipt_slow_addr_owned)
        $fatal(1, "P2I REQADR MISMATCH: a microcode read and a direct load wait together");
end
// synthesis translate_on
wire [1:0]  paging_mem_eff_size = vipt_slow_submit
                                ? vipt_load_slow_r.mem_size
                                : ucrd_slow_submit ? ucrd_size_r
                                : x87_direct_mem_req ? 2'd2 : mem_eff_size;
wire [31:0] paging_linear_addr = vipt_slow_addr_owned
                               ? vipt_load_slow_r.linear_addr
                               : ucrd_slow_req_r ? ucrd_linear_r : ind_linear;
// P2i Lab (crossel, timing only, 2026-12-17): the byte enables and "the access crosses a double word" for each owner of the
// request, the owner selected behind them: whether an x87 operand's read is asked now (x87_direct_mem_req, behind the
// microcode word) stood in front of the size, of these tests, of the live write and of the caches' request. A write is always
// the microcode word's own. Check "P2I CROSSEL" (simulation). +p2i_crossel_break=N (simulation only, broken versions for it):
// 1, an x87 operand never crosses; 2, its byte enables are the word's; 3, a write never crosses.
logic [1:0] crossel_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_crossel_break=%d", crossel_break_sim)) crossel_break_sim = 2'd0;
// synthesis translate_on
wire        pgs_slow     = vipt_slow_submit || ucrd_slow_submit;
wire [1:0]  pgs_slow_sz  = vipt_slow_submit ? vipt_load_slow_r.mem_size : ucrd_size_r;
wire        mem_wr_cross = access_crosses_dword(mem_eff_size, ind_linear[1:0]) && (crossel_break_sim != 2'd3);          // (ewrdev: the word's own)
wire        mem_cross_now = pgs_slow ? access_crosses_dword(pgs_slow_sz, paging_linear_addr[1:0]) :
                            x87_direct_mem_req ? ((paging_linear_addr[1:0] != 2'b00) && (crossel_break_sim != 2'd1)) :
                                                 access_crosses_dword(mem_eff_size, paging_linear_addr[1:0]);
wire [3:0]  mem_be_now = iack_busop ? 4'b1111 :
                         pgs_slow ? calc_be(pgs_slow_sz, paging_linear_addr[1:0]) :
                         (x87_direct_mem_req && (crossel_break_sim != 2'd2)) ? calc_be(2'd2, paging_linear_addr[1:0]) :
                                    calc_be(mem_eff_size, paging_linear_addr[1:0]);
// synthesis translate_off
wire        p2i_cs_cross = access_crosses_dword(paging_mem_eff_size, paging_linear_addr[1:0]);
always @(posedge clk)
    if (reset_n && ((mem_cross_now !== p2i_cs_cross) || (mem_write_now && (mem_wr_cross !== p2i_cs_cross)) ||
                    (mem_be_now !== (iack_busop ? 4'b1111 : calc_be(paging_mem_eff_size, paging_linear_addr[1:0])))))
        $fatal(1, "P2I CROSSEL MISMATCH: crossing %b write %b before %b, byte enables %b, size %0d, address %08x, x87 %b", mem_cross_now,
               mem_wr_cross, p2i_cs_cross, mem_be_now, paging_mem_eff_size, paging_linear_addr, x87_direct_mem_req);
// synthesis translate_on
// P2i Lab (rmwkill), 2026-12-05: a fast RMW store (ADD / OR / ADC / SBB / AND / SUB / XOR / INC / DEC /
// NOT / NEG [m] and the like, written through data_access.sv's direct store port in the RMW's delay
// slot: rmw_fast_active_r && i_rni_delay) never reached the prefetcher (upstream aebb001): the
// buffered branch-target line kept the old bytes and a jump into the line the RMW had just changed
// ran them, where a 486 refetches (tests/p2i/p2i_qcap run 582, ADD [ebx],dl in a backward loop to
// its own line: P2I SMC MISMATCH). The store now kills that line like the other stores, in every
// clock it waits (stall_fast_store), so a fetch launched meanwhile is poisoned too. Its address is
// the RMW's linear line (data_access.sv rmw_fast_line_r). +p2i_rmwkill_off (simulation only)
// keeps the old rule. P2i Lab (xrmw): a crossing RMW's address carries its in-line offset
// (rmw_fast_lo_r), so that the kill covers the next line too when it crosses into it; its part 2
// goes through the direct store port (st_take) and kills at paging_linear_addr (checked below).
logic rmwkill_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_rmwkill_off")) rmwkill_off_sim = 1'b1;
// synthesis translate_on
wire        rmw_store_kill = rmw_fast_active_r && ((i_rni_delay && !rmw1_wb) || rmw2_d_r) && !rmwkill_off_sim;           // (rmw2)
// P2i Lab (rmw2, hardwired_control.sv): what stands in D2 behind a fast read-modify-write
// P2i Lab (tim25, timing only, 2026-12-31): these are read in the clock of a read-modify-write's operand alone, where no word writes EIP: the instruction in D2 starts at the register EIP, not at the address chosen for an issue
// (issue_start), which came with the end of the word in execution. A compare of its own. Check "P2I TIM25".
wire        rmw2_lim  = code_limit_beyond(EIP, i_bus.length, cs_limit_eff);
assign      rmw2_d2ld = d2_vipt_candidate && !d2_cls.x87m && !d2_cls.st && !d2_vipt_pop && !d2_vipt_ret && !rmw2_same && !rmw2_lim && !i_len16;
assign      rmw2_d2no = d2_vipt_candidate || rmw2_lim || i_len16;
// synthesis translate_off
always @(posedge clk) if (reset_n && (rd_fast_valid_r || (vipt_load_ex_r.valid && vipt_load_ex_r.st)) && (rmw2_lim !== issue_code_limit))
    $fatal(1, "P2I TIM25 MISMATCH: behind a read-modify-write's operand the instruction in D2 is beyond its limit %b, by the issue's address %b (EIP %08x, %08x)", rmw2_lim, issue_code_limit, EIP, issue_start);
// synthesis translate_on
// A read-modify-write may change the code to which the branch directly behind it goes. That branch's flush would come in the clock of the store: the kept target lines, a fetch on its way and
// the instruction cache know a store of the clock before at the latest (prefetch.sv, TARGET LINES). Such a branch issues beside the store, as before (check "P2I TLINE (d)"; +p2i_rmw2_break=6: it does not).
wire [7:0]  rmw2_jd    = rmw_fast_line_r[11:4] - pf_tl_tgt;
assign      rmw2_jnear = (rmw2_jd[7:1] == 7'd0);                                     // (a crossing one has no such right: rmw2_go)
// P2i Lab (rmwj, a repair, 2026-12-31): and only a branch whose distance is complete (d2_push). One whose last bytes come with the next line stood in D2 with a distance that was not there yet: its target counted as
// far away, it went beside the end of a read-modify-write that changes the line to which it jumps, its flush came in the clock of the store, and the line kept from before the store could run. (The form rmw2 asks for
// the whole instruction in head_issue_safe.) Found by programs of all pairs of instructions (check "P2I TLINE (d)"). +p2i_rmw1_break=9 (simulation only, the broken version): as before.
always_ff @(posedge clk) rmw1_j_r <= reset_n && vipt_load_ex_r.valid && vipt_load_ex_r.st && rmw2_jok && (d2_push || (rmw1_break2_sim == 4'd9)) && !i_issue;           // P2i Lab (rmw1, above)
assign      paging_store_now = mem_req_to_paging && mem_write_now && mem_accepted;
assign pf_spec_store = paging_store_now || st_take || rmw_store_kill;                     // (vst: not a store to the video memory: no target line is kept from there)
// P2i Lab (fmv): a write of REP MOVS's short loop may run while the read ahead of it has missed (ucrd_slow_req_r):
// paging_linear_addr is then the read's. +p2i_fmv_break=6 (simulation only, a broken version): that address all the same.
logic fmv_break6_sim = 1'b0;
// synthesis translate_off
initial begin
    automatic logic [3:0] n;
    if ($value$plusargs("p2i_fmv_break=%d", n)) fmv_break6_sim = (n == 4'd6);
end
// synthesis translate_on
assign pf_spec_store_linear = rmw_store_kill ? {(rmw2b_break2_sim == 3'd4) ? rmw_fast_line_r : rmw_st_line_r, rmw_fast_lo_r} :          // (rmw2b)
                              (uc_lwr && !fmv_break6_sim) ? ind_linear : paging_linear_addr;          // (fst: REP STOS's too)
// synthesis translate_off
// P2I RMWKILL: the prefetcher takes one store address a clock
always @(posedge clk)
    if (reset_n && rmw_store_kill && (paging_store_now || st_take || st_vid_push))
        $fatal(1, "P2I RMWKILL: a fast RMW store to line %07x0 beside another store (paging %0d, direct %0d) at %08x",
               rmw_st_line_r, paging_store_now, st_take, paging_linear_addr);
// +p2i_rmw1_show: one line a clock on the tokens, the store of a read-modify-write and the word in execution (never without that switch)
logic rmw1_show = 1'b0;
initial if ($test$plusargs("p2i_rmw1_show")) rmw1_show = 1'b1;
always @(posedge clk) if (rmw1_show && reset_n)
    $display("P2I SHOW %0d w=%03x run %b iss %b ld %b op %02x | ex %b st %b hit %b | wb %b st %b ov %b | rp %b sl %b eb %b | act %b fb %b dl %b d %b acc %b | stall m%b f%b | stale %b slot %b kill %b | serv %b pst %b",
             $time / 10, uc_addr, uc_exec, i_issue, vipt_issue_load, i_bus.opcode, vipt_load_ex_r.valid, vipt_load_ex_r.st, data_access_inst.vipt_load_ex_hit, data_access_inst.vipt_load_wb_valid_r, rmw1_wb,
             data_access_inst.vipt_load_overlap_r, data_access_inst.vipt_load_replay_r.valid, data_access_inst.vipt_load_slow_busy, vipt_load_exec_block, rmw_fast_active_r, rmw_fallback_delay_r, i_rni_delay,
             rmw2_d_r, data_access_inst.rmw_store_accepted, stl_m, stl_f, recipe_slot_stale, hardwired_control_inst.pb_load_slot_r, rmw_store_kill, mem_servicing, paging_store_now);
// P2I RMWWALK (data_access.sv, rmwwalk): no direct store changes an entry of the tables that the walker keeps and will write back
logic p2i_rk_off = 1'b0;
initial if ($test$plusargs("p2i_rmwwalk_off")) p2i_rk_off = 1'b1;
always @(posedge clk)
    if (reset_n && fast_store_valid && fast_store_accepted && !p2i_rk_off &&
        ((paging_inst.walker_inst.p2i_has_pde && (fast_store_phys[31:2] == paging_inst.walker_inst.pde_addr[31:2])) ||
         (paging_inst.walker_inst.p2i_has_pte && (fast_store_phys[31:2] == paging_inst.walker_inst.pte_addr[31:2]))))
        $fatal(1, "P2I RMWWALK MISMATCH: a store to the tables' entry at %08x while the walk of page %05x keeps it", fast_store_phys, paging_inst.walker_inst.saved_linear[31:12]);
// P2I XRMW: part 2 of a crossing RMW store kills at paging_linear_addr, the RMW's operand then
always @(posedge clk)
    if (reset_n && st_take && data_access_inst.p2i_x2_rmw &&
        (paging_linear_addr != {rmw_st_line_r, rmw_fast_lo_r}))
        $fatal(1, "P2I XRMW: part 2's prefetcher kill at %08x, the RMW's operand at %07x%01x",
               paging_linear_addr, rmw_st_line_r, rmw_fast_lo_r);
// synthesis translate_on
wire        paging_owned_submit = vipt_slow_submit || ucrd_slow_submit;
wire        paging_live_valid  = paging_owned_submit ? 1'b1 : ind_linear_valid;
wire        paging_mem_rd_ind = !x87_direct_mem_req && !paging_owned_submit &&
                                (uc_buscode == BUSOP_RD_IND);
wire        paging_is_write_access = !x87_direct_mem_req && !paging_owned_submit &&
                                      (uc_is_write || (uc_is_check_write && !uc_check_read));
// P2i Lab (wrflg): the paging unit takes a microcode word's write: what its page fault restarts with is kept then (wr_restart_eip,
// wr_restart_esp, and the flags in data_unit.sv)
wire        wr_restart_take = mem_req_to_paging && (mem_write_now || paging_is_write_access) && mem_accepted;

// Breakpoint comparison (486 PRM 11.2). DRn with LENn covers 1, 2 or 4
// aligned bytes (LEN 10, undefined, as 4); R/Wn 00 is instruction execution,
// 01 data writes, 11 data reads or writes, 10 undefined (never matches). A
// data breakpoint matches when any byte of an access is in its range; the
// armed core sends every data access through the paging submit, registered
// here before the compare. An instruction breakpoint matches the first byte
// (the first prefix) of the instruction at EIP.
function automatic logic [3:0] dbg_range_be(input logic [1:0] len, input logic [1:0] low);
    case (len)
        2'b00:   return 4'b0001 << low;
        2'b01:   return low[1] ? 4'b1100 : 4'b0011;
        default: return 4'b1111;
    endcase
endfunction
reg  [31:0] dbg_lin_r;                       // CS.base + EIP: the next instruction
reg  [3:0]  dbg_exec_match_r;                // breakpoints whose condition EIP meets
reg         dbg_acc_valid_r;                 // a data access was submitted
reg  [31:0] dbg_acc_addr_r;
reg  [3:0]  dbg_acc_be_r;
reg         dbg_acc_write_r;
reg         dbg_acc2_r;                      // P2i Lab (dword2): the access goes on in the next double word, compared a clock later
reg  [3:0]  dbg_acc_be2_r;
reg  [3:0]  dbg_data_match_r;                // data matches since the instruction issued
logic [3:0] dbg_data_match_now;
logic [3:0] dbg_exec_match_next;
wire  [3:0] dbg_enabled = {DR7[7] | DR7[6], DR7[5] | DR7[4], DR7[3] | DR7[2], DR7[1] | DR7[0]};
// P2i Lab (dbmis, 2026-12-23): the byte enables of a double word are all four wherever it starts: those in front of its address do not count
// (a breakpoint on byte x stopped a MOV EAX,[x+1]). +p2i_dbmis_off (simulation only): as before. Program tests/p2i/p2i_dbmis.
logic       dbmis_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_dbmis_off")) dbmis_off_sim = 1'b1;
// synthesis translate_on
wire  [3:0] dbg_acc_from = dbmis_off_sim ? 4'b1111 : (4'b1111 << dbg_acc_addr_r[1:0]);
always_comb begin
    for (int n = 0; n < 4; n++) begin
        logic [1:0] rw, len;
        rw = DR7[16 + 4*n +: 2];
        len = DR7[18 + 4*n +: 2];
        dbg_data_match_now[n] = dbg_acc_valid_r &&
            ((rw == 2'b11) || ((rw == 2'b01) && dbg_acc_write_r)) &&
            (dbg_acc_addr_r[31:2] == DR03[n][31:2]) &&
            |(dbg_acc_be_r & dbg_acc_from & dbg_range_be(len, DR03[n][1:0]));                   // (dbmis)
        dbg_exec_match_next[n] = (rw == 2'b00) &&
            (dbg_lin_r[31:2] == DR03[n][31:2]) &&
            |(dbg_range_be(2'b00, dbg_lin_r[1:0]) & dbg_range_be(len, DR03[n][1:0]));
    end
end
// Boundaries (three idle cycles on) see every compare in dbg_data_match_r.
// A REP string's JNOINT, in the word after its write, also counts the
// compare of the access submitted last cycle, so the string stops there.
// P2i Lab (dbghit, timing only, 2026-12-23): whether a breakpoint that DR7 enables is met stood behind the eight bits of DR7 and the matches,
// two gates in front of the issue's decision, for every instruction: the slowest paths of one compile began there. Each question is now one
// register, formed from what these registers take at the same edge. Check "P2I DBGHIT" (simulation): in every clock the former answers.
// +p2i_dbghit_break=N (simulation only, broken versions for it): 1, a DR7 that is being written does not count; 2, nor does the last compare.
logic [1:0] dbghit_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_dbghit_break=%d", dbghit_break_sim)) dbghit_break_sim = 2'd0;
// synthesis translate_on
reg         dbg_dhit_r, dbg_xhit_r;           // a data breakpoint's match is kept, EIP meets an instruction breakpoint; enabled ones
wire  [3:0] dbg_enabled_n = (dr7_we_r && (dbghit_break_sim != 2'd1)) ? {dr_val_r[7] | dr_val_r[6], dr_val_r[5] | dr_val_r[4],
                                                                       dr_val_r[3] | dr_val_r[2], dr_val_r[1] | dr_val_r[0]} : dbg_enabled;
wire        dbg_dhit_n = |((dbg_data_match_r | ((dbghit_break_sim == 2'd2) ? 4'h0 : dbg_data_match_now)) & dbg_enabled_n);
wire        dbg_match_end = dbg_db_take || uc_flt_entry || (i_issue && !ss_hold_r);                       // (fltend, sshold)
always_ff @(posedge clk) begin
    dbg_dhit_r <= reset_n && !dbg_match_end && dbg_dhit_n;
    dbg_xhit_r <= reset_n && |(dbg_exec_match_next & dbg_enabled_n);
end
// synthesis translate_off
longint     p2i_dbh_n [2] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if ((dbg_dhit_r !== |(dbg_data_match_r & dbg_enabled)) || (dbg_xhit_r !== |(dbg_exec_match_r & dbg_enabled)))
        $fatal(1, "P2I DBGHIT MISMATCH: hits %b %b, matches %b %b, enabled %b", dbg_dhit_r, dbg_xhit_r, dbg_data_match_r, dbg_exec_match_r, dbg_enabled);
    p2i_dbh_n[0] <= p2i_dbh_n[0] + longint'(dbg_dhit_r);
    p2i_dbh_n[1] <= p2i_dbh_n[1] + longint'(dbg_xhit_r);
end
final $display("[z486] dbghit coverage: clocks with a data breakpoint's hit %0d, with an instruction's %0d", p2i_dbh_n[0], p2i_dbh_n[1]);
// synthesis translate_on
assign dbg_data_trap = dbg_dhit_r && !ss_hold_r;                                                        // (sshold)
wire        dbg_data_trap_now = |((dbg_data_match_r | dbg_data_match_now) & dbg_enabled);
assign dbg_exec_fault = dbg_armed_mode && dbg_xhit_r && !EFLAGS[16] && !ss_hold_r;                       // (dbghit, sshold)
// A #DB taken at a boundary loads DR6 B0-3 with every breakpoint whose
// condition holds, enabled or not (PRM 11.2.3): the data matches of the last
// instruction for a trap (with BS from the single-step microcode), the
// matches at EIP for an instruction-breakpoint fault.
// P2i Lab (dbrf, 2026-12-23): that fault pushes RF as it is, 0: hardware of our own set it. The choice follows section 9.3.3 of the Intel486
// manual (the handler has to set RF), Intel's rule for all later processors (volume 3, 17.3.1.1) and what one of them does. What a real 486
// pushes is not known: 11.3.1.1 of the same manual says both things. (The 80386's microcode sets RF itself for every other fault, 894-899 in its text, 895-897 and ABB-ABD in ours, and
// has no such word on the way of a #DB, 941-94E, 89E; but that way is one for faults and traps, so it proves little: hardware may have.) A handler that returns without RF and leaves the breakpoint on takes the same fault
// again at once, for ever, as on those processors. +p2i_dbrf_off (simulation only): RF = 1, as before.
logic       dbrf_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_dbrf_off")) dbrf_off_sim = 1'b1;
// synthesis translate_on
wire        dbg_db_take = boundary_point && !single_step &&
                          (tf_trap_pending || dbg_data_trap || dbg_exec_fault);
wire        dbg_fault_take = dbg_db_take && !tf_trap_pending && !dbg_data_trap;
wire  [3:0] dbg_dr6_set = !dbg_db_take ? 4'h0 :
                          dbg_fault_take ? dbg_exec_match_r : dbg_data_match_r;
wire        dbg_set_rf = dbg_fault_take && dbrf_off_sim;                                              // (dbrf: 0 in the core)
wire        dbg_acc_new = dbg_armed_mode && mem_req_to_paging && mem_accepted && !mem_is_io && (mem_write_now || !uc_is_check_write);
// synthesis translate_off
always @(posedge clk)
    if (reset_n && dbg_acc2_r && dbg_acc_new)
        $fatal(1, "P2I DWORD2: an access at %08x in the clock behind one over two double words at %08x", paging_linear_addr, dbg_acc_addr_r);
// synthesis translate_on
always_ff @(posedge clk) begin
    if (!reset_n) begin
        dbg_idle_r <= 2'd0;
        dbg_lin_r <= 32'h0;
        dbg_exec_match_r <= 4'h0;
        dbg_acc_valid_r <= 1'b0;
        dbg_acc_addr_r <= 32'h0;
        dbg_acc_be_r <= 4'h0;
        dbg_acc_write_r <= 1'b0;
        dbg_acc2_r <= 1'b0;
        dbg_acc_be2_r <= 4'h0;
        dbg_data_match_r <= 4'h0;
    end else begin
        if (uc_active)
            dbg_idle_r <= 2'd0;
        else if (dbg_idle_r != 2'd3)
            dbg_idle_r <= dbg_idle_r + 2'd1;
        dbg_lin_r <= CS_base + EIP;
        dbg_exec_match_r <= dbg_exec_match_next;
        // P2i Lab (dword2): an access over two double words is looked at twice (the paging unit takes no other one in between)
        dbg_acc2_r    <= dbg_acc_new && mem_cross_now && !evfix_off_sim[5];
        dbg_acc_be2_r <= (paging_mem_eff_size == 2'd1) ? 4'b0001 : (4'b0111 >> (2'd3 - paging_linear_addr[1:0]));
        dbg_acc_valid_r <= dbg_acc_new || dbg_acc2_r;
        dbg_acc_addr_r  <= dbg_acc2_r ? {dbg_acc_addr_r[31:2] + 30'd1, 2'b00} : paging_linear_addr;
        dbg_acc_be_r    <= dbg_acc2_r ? dbg_acc_be2_r : mem_be_now;
        if (!dbg_acc2_r) dbg_acc_write_r <= mem_write_now;
        if (dbg_match_end)                                                           // (dbghit)
            dbg_data_match_r <= 4'h0;
        else
            dbg_data_match_r <= dbg_data_match_r | dbg_data_match_now;
    end
end


//=============================================================================
// P2i Lab (fmv, the Fast core only, 2026-12-16): REP MOVS in two clocks a double word
//=============================================================================
// The routine's loop (201 RD, 202 IND <- ES:TMPC, 203 WR_OPR and the jump, 204 IND <- DS:TMPB) moves an element in four clocks.
// The words B48-B4F (scripts/ucode_optimize.py) read a double word ahead of the write of the one before it, so that a clock
// with a read and a clock with a write make a double word, the L1 taking a probe beside a store's lookup; bytes and words
// go by double words too. 203 enters them instead of going back to 201 (fmv_enter) when:
//   the core runs at full speed (no 486 pace, no fast path switched off, no trap flag) and upwards (DF = 0);
//   two double words of elements at least are left (four for double words, where two would gain nothing);
//   the next elements begin a double word on both sides (linear addresses);
//   on both sides the next double words are in the page and inside the segment of the last element (fmv_room: not the
//   last 16 bytes of either, no 16-bit wrap);
//   the last element's source was read through a D-cache probe with a good translation, hence not from the VGA aperture
//   (fmv_ram_r), and its write went through the direct store port (the page is present, writable, dirty and no device),
//   whose physical page the short loop writes to (fmv_page_r);
//   the destination is not the double word after the source in its page: the read ahead would come before the write it
//   depends on (any other distance is safe, whatever the pages' physical addresses).
// P2i Lab (fmvid, 2026-12-24): OR ITS WRITE WENT TO THE VIDEO MEMORY, for double words. Such a write went through the paging unit and the bus each time, the
// source's line behind it: a picture's copy (Quake: 200 rows of 80 double words) took 26 clocks a line of 16 bytes. The loop puts
// a double word into the queue of posted video writes (bus_unit.sv) in the write word's clock, and the queue goes to the bus while the
// source's line is read (vwpass). The bus sees the same writes in the same order.
// P2i Lab (fmvbw, 2026-12-29): BYTES AND WORDS TOO. They kept the routine's loop: the video memory might treat four of their writes otherwise than one
// of a double word. It does not any more: a double word is there its four bytes, one after the other from the lowest address on, in every mode
// (z486_MiSTer, main_memory.sv; the planar modes of the frame buffer were wrong: svpl). 3DBench copies its picture with REP MOVSW: 15 of 100 clocks.
// +p2i_fmvbw_off (simulation only): double words alone, as before.
// Check "P2I FMVID MISMATCH" (simulation): the page
// and the data are those that the routine's own write would have; it entered behind a write of the paging unit's to the same page.
// +p2i_fmvid_off (simulation only): as before. +p2i_fmvid_break=N (simulation only, broken versions for the checks and the tests): 1, the queue's
// room is not looked at (data_access.sv); 2, any page is taken for the video memory (data_access.sv); 4, the address
// of the double word before; 5, the A20 gate is not looked at.
// The loop goes on (fmv_go_r, for the read after the next one) while three double words are left, both sides have room as
// above and no interrupt waits. So no fault can come from its words, and it ends with every register as the routine's own
// loop leaves them.
// +p2i_fmv_off (simulation only): the routine's loop only. +p2i_fmv_break=N (simulation only, broken versions for the tests): 1, the
// data read ahead goes into OPR_R before a waiting write has taken it (data_access.sv); 2, the distance is not tested; 3, nor the
// room in the destination's page; 4, nor the source's read (VGA); 5, nor the count of the last double words; 6, the
// prefetcher is told the read's address (above); 7, nor the interrupt; 8, nor the alignment of the source.
logic       fmv_off_sim = 1'b0;
logic [3:0] fmv_break_sim = 4'd0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_fmv_off")) fmv_off_sim = 1'b1;
    if (!$value$plusargs("p2i_fmv_break=%d", fmv_break_sim)) fmv_break_sim = 4'd0;
end
// synthesis translate_on
logic       fmvid_off_sim = 1'b0;                  // P2i Lab (fmvid)
logic [2:0] fmvid_break_sim = 3'd0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_fmvid_off") || $test$plusargs("p2i_vgapost_off")) fmvid_off_sim = 1'b1;
    if (!$value$plusargs("p2i_fmvid_break=%d", fmvid_break_sim)) fmvid_break_sim = 3'd0;
end
// synthesis translate_on
logic       fmvbw_off_sim = 1'b0;                  // P2i Lab (fmvbw)
// synthesis translate_off
initial if ($test$plusargs("p2i_fmvbw_off")) fmvbw_off_sim = 1'b1;
// synthesis translate_on
localparam [11:0] UADDR_MOVS_RD1 = 12'h1FD;        // REP MOVS: the first element's read and write,
localparam [11:0] UADDR_MOVS_WR1 = 12'h1FF;
localparam [11:0] UADDR_MOVS_RD  = 12'h201;        // the loop's read,
localparam [11:0] UADDR_MOVS_ES  = 12'h202;        // the word between,
localparam [11:0] UADDR_MOVS_WR  = 12'h203;        // and its write
localparam [11:0] UADDR_STOS_WR  = 12'h267;        // P2i Lab (fst): REP STOS: an element's write,
localparam [11:0] UADDR_STOS_J   = 12'h268;        // and the jump back to the next one
reg         fmv_on_r;                  // the core's settings allow the short loop
reg         fmv_src_ok_r;              // the last read's side has room (and, in the routine's loop, the next one is aligned)
reg         fmv_dst_ok_r;              // the last write's side too (the alignment after one more element), and the distance is good
reg         fmv_rdn_r;                 // the routine's read ran in the last clock
reg         fmv_ram_r;                 // it was a probe with a good translation, not of the VGA aperture (with paging off it may be: a dword is
                                       // read once there instead of twice)
reg  [9:0]  fmv_srcw_r;                // the double word after the last read, in its page
reg  [19:0] fmv_page_r;                // the physical page of the last write
reg         fmv_vid_r;                 // P2i Lab (fmvid): it is in the video memory
reg         fmv_enter_r;
reg         fmv_go_r;
// P2i Lab (fmvpg, 2026-12-24, FOUND WITH THE LOOP OF THE VIDEO MEMORY, WRONG SINCE 2026-12-16): the loop was decided in word 202, on the write before; the
// routine's own write (203) came behind that, in the same page, and took the page's frame from the sidecar whatever the sidecar said. A sidecar that does not
// know the page gives the linear page as its frame, and whether it is the video memory from that: right without paging, wrong with it (no program with
// paging was found that meets it: a reader's sweeps of slow walks did not). Now a write whose page the sidecar does not know (st_pg_known) leaves the frame, and whether it is the video memory,
// as they are: those of the write that decided. Test: p2i_fmvpg. Check "P2I FMVPG MISMATCH" (simulation): each write of the loop goes to the page to which the
// routine's own last write went, by the direct store's port or by the paging unit. +p2i_fmvpg_break=N (simulation only, broken versions for them): 1, as
// before; 2, only the video memory's bit as before.
logic [1:0] fmvpg_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_fmvpg_break=%d", fmvpg_break_sim)) fmvpg_break_sim = 2'd0;
// synthesis translate_on
wire [31:0] fmv_left = i.addr32 ? COUNTR : {16'd0, COUNTR[15:0]};
wire        fmv_left2 = (|fmv_left[31:3]) || ((op_size != 2'd0) && fmv_left[2]);
wire        fmv_left3 = (op_size == 2'd0) ? ((|fmv_left[31:4]) || (&fmv_left[3:2]))
                      : (op_size == 2'd1) ? ((|fmv_left[31:3]) || (&fmv_left[2:1]))
                                          : ((|fmv_left[31:2]) || (&fmv_left[1:0]));
wire        fmv_room = seg_room16 && (ind_linear[11:4] != 8'hFF);
wire [1:0]  fmv_low1 = ind_linear[1:0] + {op_size == 2'd1, op_size == 2'd0};     // the next element's byte lane
wire [1:0]  fmv_low2 = ind_linear[1:0] + {op_size == 2'd0, 1'b0};                // the one after it
always_ff @(posedge clk) begin
    if (!reset_n) begin
        fmv_on_r <= 1'b0;
        fmv_src_ok_r <= 1'b0;
        fmv_dst_ok_r <= 1'b0;
        fmv_rdn_r <= 1'b0;
        fmv_ram_r <= 1'b0;
        fmv_srcw_r <= 10'd0;
        fmv_page_r <= 20'd0;
        fmv_vid_r <= 1'b0;
        fmv_enter_r <= 1'b0;
        fmv_go_r <= 1'b0;
    end else begin
        fmv_on_r <= FMV && !fmv_off_sim && !hardwired_off && (pace_rate == 17'd0) && !EFLAGS[10] && !EFLAGS[8];
        if (uc_exec && ((uc_addr == UADDR_MOVS_RD1) || (uc_addr == UADDR_MOVS_RD) || uc_fmv_rd)) begin
            fmv_src_ok_r <= fmv_room && (uc_fmv_rd || (fmv_low1 == 2'b00) || (fmv_break_sim == 4'd8));
            fmv_srcw_r <= ind_linear[11:2] + 10'd1;
        end
        fmv_rdn_r <= uc_exec && (uc_addr == UADDR_MOVS_RD);
        if (fmv_rdn_r)
            fmv_ram_r <= dcache_vipt_resolve_valid;
        if (uc_exec && ((uc_addr == UADDR_MOVS_WR1) || (uc_addr == UADDR_MOVS_WR))) begin
            fmv_dst_ok_r <= (st_take || (st_vid_ok && (op_size[1] || !fmvbw_off_sim) && !fmvid_off_sim)) &&              // (fmvid, fmvbw)
                            fmv_room && (fmv_low2 == 2'b00) && ((ind_linear[11:2] != fmv_srcw_r) || (fmv_break_sim == 4'd2));
            if (st_pg_known || (fmvpg_break_sim == 2'd1))
                fmv_page_r <= st_phys[31:12];                                                          // (fmvpg)
            if (st_pg_known || (fmvpg_break_sim != 2'd0))
                fmv_vid_r <= FMV && st_vid_ok;
        end else if (uc_exec && uc_fmv_rd)
            fmv_dst_ok_r <= 1'b0;          // for the routine's loop after the short one: from its own next write
        if (uc_exec && (uc_addr == UADDR_STOS_WR) && st_pg_known) begin                                 // P2i Lab (fst): REP STOS's own write
            fmv_page_r <= st_phys[31:12];
            fmv_vid_r <= FMV && st_vid_ok;
        end
        if (uc_addr == UADDR_MOVS_ES)
            fmv_enter_r <= fmv_on_r && fmv_src_ok_r && fmv_dst_ok_r && fmv_left2 && !interrupt_pending;
        else if (uc_addr != UADDR_MOVS_WR)
            fmv_enter_r <= 1'b0;
        // the words before a read of the loop: IND is the destination there
        if (!uc_fmv_rd)
            fmv_go_r <= (fmv_left3 || (fmv_break_sim == 4'd5)) && (fmv_room || (fmv_break_sim == 4'd3)) && fmv_src_ok_r &&
                        (!interrupt_pending || (fmv_break_sim == 4'd7));
    end
end
// P2i Lab (nlm, l1_cache.sv, 2026-12-29): in a copy to the video memory the source's next line may be asked for ahead: a word of the short loop is in EX, 32 bytes at
// least are left, no interrupt waits.
wire        fmv_left32 = (|fmv_left[31:5]) || ((op_size != 2'd0) && fmv_left[4]) || (op_size[1] && fmv_left[3]);
always_ff @(posedge clk)
    fmv_nl_r <= FMV && reset_n && (uc_fmv_rd || uc_fmv_wr) && fmv_vid_r && fmv_left32 && !interrupt_pending;
assign      fmv_vid_wr = uc_lwr && fmv_vid_r;                                                     // P2i Lab (fmvid, fst)
assign      fmv_vid_addr = {fmv_page_r[19:9], fmv_page_r[8] && (a20_r || (fmvid_break_sim == 3'd5)), fmv_page_r[7:0],
                            ind_linear[11:2] - {9'd0, fmvid_break_sim == 3'd4}};
// synthesis translate_off
// "P2I FMVID MISMATCH": what entered the queue, a clock later; the page of the paging unit's own last posted write
logic        p2i_fv_v = 1'b0, p2i_fv_lv = 1'b0;
logic        p2i_vs_v = 1'b0;                                                                          // (vst)
logic [31:2] p2i_vs_a;
logic [3:0]  p2i_vs_b;
logic [31:0] p2i_vs_d;
logic [31:0] p2i_fv_d;
logic [31:2] p2i_fv_a;
logic [19:0] p2i_fv_last;
longint      p2i_fv_n = 0, p2i_fv_ent = 0, p2i_fv_wait = 0;
wire  [19:0] p2i_fv_page = {fmv_page_r[19:9], fmv_page_r[8] && a20_r, fmv_page_r[7:0]};
wire   [1:0] p2i_fv_ix = memory_inst.bus_unit_inst.vwq_dwr_r;
logic        p2i_lw_v = 1'b0, p2i_lw_unk = 1'b0;                                                       // (fmvpg)
logic [19:0] p2i_lw_pg;
longint      p2i_lw_n [0:1] = '{default: 0};
final if (FMV) $display("[z486] fmvpg coverage: entries behind a write whose page the sidecar knew %0d, did not know %0d", p2i_lw_n[0], p2i_lw_n[1]);
always @(posedge clk) begin
    p2i_fv_v <= reset_n && fmv_vid_push;
    p2i_fv_d <= uc_fst_wr ? OPR_W : OPR_R;                                                             // (fst)
    p2i_fv_a <= {p2i_fv_page, ind_linear[11:2]};
    if (!reset_n) p2i_fv_lv <= 1'b0;
    else if (memory_inst.bus_unit_inst.vwq_push || st_vid_push) begin                                    // (vst)
        p2i_fv_lv <= 1'b1;
        p2i_fv_last <= st_vid_push ? memory_inst.bus_unit_inst.st_vid_addr[31:12] : memory_inst.bus_unit_inst.dcache_req_phys_addr[31:12];
    end
    // "P2I VST MISMATCH": what the queue holds a clock behind a store of the direct port: its double word, bytes and data; its page is the video memory's, and what the main TLB
    // says of it when it holds it
    p2i_vs_v <= reset_n && st_vid_push;
    p2i_vs_a <= {fast_store_phys[31:21], fast_store_phys[20] && a20_r, fast_store_phys[19:2]};
    p2i_vs_b <= calc_be(mem_eff_size, ind_linear[1:0]);
    p2i_vs_d <= shift_write_data(mem_wdata, mem_eff_size, ind_linear[1:0]);
    if (p2i_vs_v && ((memory_inst.bus_unit_inst.vwq_ad_r !== p2i_vs_a) || (memory_inst.bus_unit_inst.vwq_be[p2i_fv_ix] !== p2i_vs_b) ||
                     (memory_inst.bus_unit_inst.ext_direct_dout_r !== p2i_vs_d) || !memory_inst.bus_unit_inst.vwq_dpush_r))
        $fatal(1, "P2I VST MISMATCH: the queue has %08x at %08x (bytes %b), the word wrote %08x at %08x (bytes %b)", memory_inst.bus_unit_inst.ext_direct_dout_r,
               {memory_inst.bus_unit_inst.vwq_ad_r, 2'b00}, memory_inst.bus_unit_inst.vwq_be[p2i_fv_ix], p2i_vs_d, {p2i_vs_a, 2'b00}, p2i_vs_b);
    if (reset_n && st_vid_push && !is_device_page(fast_store_phys[31:12], {ramin_da[3], ramin_dc}))
        $fatal(1, "P2I VST MISMATCH: a store to %08x (linear %08x) goes to the video memory's queue", fast_store_phys, ind_linear);
    if (p2i_fv_v && ((memory_inst.bus_unit_inst.vwq_ad_r !== p2i_fv_a) || (memory_inst.bus_unit_inst.vwq_be[p2i_fv_ix] !== 4'hF) ||
                     (memory_inst.bus_unit_inst.ext_direct_dout_r !== p2i_fv_d) || !memory_inst.bus_unit_inst.vwq_dpush_r))
        $fatal(1, "P2I FMVID MISMATCH: the queue has %08x at %08x (bytes %b), the short loop wrote %08x at %08x", memory_inst.bus_unit_inst.ext_direct_dout_r,
               {memory_inst.bus_unit_inst.vwq_ad_r, 2'b00}, memory_inst.bus_unit_inst.vwq_be[p2i_fv_ix], p2i_fv_d, {p2i_fv_a, 2'b00});
    if (reset_n && fmv_vid_push && (!is_device_page(fmv_page_r, {ramin_da[3], ramin_dc}) || !p2i_fv_lv || (p2i_fv_last !== p2i_fv_page)))
        $fatal(1, "P2I FMVID MISMATCH: a double word for page %05x (device %b, size %0d), the paging unit's last posted write went to %05x (%b)", fmv_page_r,
               is_device_page(fmv_page_r, {ramin_da[3], ramin_dc}), op_size, p2i_fv_last, p2i_fv_lv);
    // "P2I FMVPG MISMATCH": the page of the routine's last write, by the port that it took (a walk's own writes of the tables apart), and whether it was a device
    if (uc_exec && ((uc_addr == UADDR_MOVS_WR1) || (uc_addr == UADDR_MOVS_WR) || (uc_addr == UADDR_STOS_WR))) begin
        p2i_lw_v <= st_take || st_vid_push;                                                            // (vst)
        p2i_lw_pg <= fast_store_phys[31:12];
        p2i_lw_unk <= !st_pg_known;
    end
    if (paging_inst.dcache_req_valid && paging_inst.dcache_req_write && paging_inst.dcache_req_accepted && !paging_inst.dcache_req_is_io &&
        !paging_inst.dcache_req_is_x87 && !paging_inst.walk_biu_pending) begin
        p2i_lw_v <= 1'b1;
        p2i_lw_pg <= paging_inst.dcache_req_phys_addr[31:12];
    end
    if (reset_n && uc_exec && uc_lwr && (!p2i_lw_v || (p2i_lw_pg !== fmv_page_r) || (fmv_vid_r !== is_device_page(fmv_page_r, {ramin_da[3], ramin_dc}))))
        $fatal(1, "P2I FMVPG MISMATCH: the short loop writes to page %05x (video memory %b, device %b), the routine's last write went to page %05x (%b)", fmv_page_r,
               fmv_vid_r, is_device_page(fmv_page_r, {ramin_da[3], ramin_dc}), p2i_lw_pg, p2i_lw_v);
    if (reset_n && uc_exec && (uc_addr == UADDR_FMV)) p2i_lw_n[p2i_lw_unk] <= p2i_lw_n[p2i_lw_unk] + 1;
    if (reset_n && fmv_vid_push) p2i_fv_n <= p2i_fv_n + 1;
    if (reset_n && fmv_vid_wr && !fmv_vid_push) p2i_fv_wait <= p2i_fv_wait + 1;
    if (reset_n && uc_exec && (uc_addr == UADDR_FMV) && fmv_vid_r) p2i_fv_ent <= p2i_fv_ent + 1;
end
final if (FMV) $display("[z486] fmvid coverage: entries for the video memory %0d, double words %0d, clocks a write waited %0d", p2i_fv_ent, p2i_fv_n, p2i_fv_wait);
// synthesis translate_on
wire        fmv_enter = fmv_enter_r && (fmv_ram_r || (fmv_break_sim == 4'd4));
wire        fmv_loop  = uc_fmv_rd && uc_fmv_sub1 && fmv_go_r;
wire        fmv_exit  = uc_fmv_wr && uc_fmv_sub1;
// synthesis translate_off
// "P2I FMV MISMATCH": the short loop's pages and its registers. Kept from the jump into it: the linear page of the last write, TMPB,
// TMPC and COUNTR. Every write is in that page; after the last one both addresses have moved by the same number of bytes, the
// elements taken off COUNTR times their size. Coverage: the entries, by size, the double words, the ends (nothing left, an
// interrupt, the end of a page or of a segment, fewer than three double words).
reg  [19:0] p2i_fmv_lin_r;
reg  [31:0] p2i_fmv_b_r, p2i_fmv_c_r, p2i_fmv_n_r;
reg         p2i_fmv_x_r = 1'b0;
longint     p2i_fmv_ent_n [0:2], p2i_fmv_end_n [0:3];
initial begin for (int k = 0; k < 3; k++) p2i_fmv_ent_n[k] = 0; for (int k = 0; k < 4; k++) p2i_fmv_end_n[k] = 0; end
wire [31:0] p2i_fmv_moved = (p2i_fmv_n_r - COUNTR) << op_size;
always @(posedge clk)
    if (reset_n) begin
        p2i_fmv_x_r <= uc_exec && fmv_exit;
        if (uc_exec && ((uc_addr == UADDR_MOVS_WR1) || (uc_addr == UADDR_MOVS_WR) || (uc_addr == UADDR_STOS_WR)))      // (fst)
            p2i_fmv_lin_r <= ind_linear[31:12];
        if (uc_exec && (uc_addr == UADDR_FMV)) begin
            p2i_fmv_b_r <= data_unit_inst.tmpb;
            p2i_fmv_c_r <= data_unit_inst.tmpc;
            p2i_fmv_n_r <= COUNTR;
            p2i_fmv_ent_n[op_size] <= p2i_fmv_ent_n[op_size] + 1;
        end
        if (uc_exec && uc_lwr && (pf_spec_store_linear !== ind_linear))
            $fatal(1, "P2I FMV MISMATCH: a write at %08x, the prefetcher told %08x", ind_linear, pf_spec_store_linear);
        if (uc_exec && uc_lwr && (ind_linear[31:12] != p2i_fmv_lin_r))
            $fatal(1, "P2I FMV MISMATCH: a write at %08x, the last one of the routine in page %05x", ind_linear, p2i_fmv_lin_r);
        if (p2i_fmv_x_r && ((data_unit_inst.tmpb - p2i_fmv_b_r != p2i_fmv_moved) || (data_unit_inst.tmpc - p2i_fmv_c_r != p2i_fmv_moved) ||
                            (p2i_fmv_moved[1:0] != 2'b00) || (p2i_fmv_moved == 32'd0) || (fmv_left > (i.addr32 ? p2i_fmv_n_r : {16'd0, p2i_fmv_n_r[15:0]}))))
            $fatal(1, "P2I FMV MISMATCH: at its end TMPB %08x -> %08x, TMPC %08x -> %08x, COUNTR %08x -> %08x (size %0d)", p2i_fmv_b_r,
                   data_unit_inst.tmpb, p2i_fmv_c_r, data_unit_inst.tmpc, p2i_fmv_n_r, COUNTR, op_size);
        if (uc_exec && fmv_exit)
            p2i_fmv_end_n[(fmv_left == 0) ? 0 : interrupt_pending ? 1 : fmv_left3 ? 2 : 3]
                <= p2i_fmv_end_n[(fmv_left == 0) ? 0 : interrupt_pending ? 1 : fmv_left3 ? 2 : 3] + 1;
    end
final $display("[z486] fmv coverage (compiled in: %0d): entries with bytes %0d, words %0d, double words %0d; ends: nothing left %0d, interrupt %0d, a page or a limit %0d, under three double words %0d",
               FMV, p2i_fmv_ent_n[0], p2i_fmv_ent_n[1], p2i_fmv_ent_n[2], p2i_fmv_end_n[0], p2i_fmv_end_n[1], p2i_fmv_end_n[2], p2i_fmv_end_n[3]);
// synthesis translate_on

//=============================================================================
// P2i Lab (fst, the Fast core only, 2026-12-29): REP STOS, a double word a clock
//=============================================================================
// The routine's loop (266 IND, 267 WR, 268 the jump, 269 EDI) takes four clocks an element, of any size: an area was filled as slowly as on a 486. 3DBench
// spends 21 of 100 clocks there. The words B53-B55 (scripts/ucode_optimize.py) write a double word of elements in every clock. B53 puts IND at the next element. B54
// and B55 each write OPR_W, which holds the element of 267 in all its places (data_unit.sv, fst_rep), as a store of the direct port, one a clock; IND += 4, EDI <- SIGMA,
// SIGMA += 4 and COUNTR less the elements of a double word go with it: every register is exact behind each of them. 268 enters them instead of going back to
// 266 (fst_enter_r) when, at 267's write:
//   the core runs at full speed (no 486 pace, no fast path switched off, no trap flag) and upwards (DF = 0);
//   two double words of elements at least are left behind the element that is written;
//   the next element begins a double word (linear address);
//   the write goes through the direct store port (the page is present, writable, dirty and no device), whose physical page the short loop writes to (fmv_page_r), or it is
//   one to the video memory (fmvid: the short loop's double words enter the queue of posted video writes);
//   the next double words are in the page and inside the segment of that element (fmv_room), whose base begins and whose limit ends a double word (fst_al: where
//   offset + 16 fits, offset + 19 does);
//   no interrupt waits.
// B54 jumps in any case, behind its slot B55: round again (fst_go_r) or to 265, which ends the instruction, or goes on with the routine's own loop for the
// elements that are left, or writes one more and takes the interrupt. fst_go_r is decided a clock before B54, beside B53 or beside the B55 of the round before: two
// double words must be left behind the two that B54 and B55 write in any case, and have room. So no fault comes from these words.
// +p2i_fst_off (simulation only): the routine's loop only. +p2i_fst_break=N (simulation only, broken versions for the check and the tests): 1, OPR_W holds
// the element once; 2, the room is not looked at behind the entry; 3, nor the count; 4, nor an interrupt; 5, the next element need not begin a double word;
// 6, the segment's limit and base may be odd; 7, the entry does not count what is left.
logic       fst_off_sim = 1'b0;
logic [3:0] fst_break_sim = 4'd0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_fst_off")) fst_off_sim = 1'b1;
    if (!$value$plusargs("p2i_fst_break=%d", fst_break_sim)) fst_break_sim = 4'd0;
end
// synthesis translate_on
reg         fst_on_r;                  // the core's settings allow the short loop
reg         fst_enter_r;               // 268's jump goes to B53
reg         fst_go_r;                  // B54's goes to B54
wire        fst_w0     = uc_fst_wr && uc_fmv_sub1;                                                   // B54
wire        fst_al     = (seg_lim_al && (IND[1:0] == ind_linear[1:0])) || (fst_break_sim == 4'd6);
wire        fst_left_e = (op_size == 2'd0) ? ((|fmv_left[31:4]) || (fmv_left[3] && (|fmv_left[2:0])))      // beside 267, its own element too: 9 bytes,
                       : (op_size == 2'd1) ? ((|fmv_left[31:3]) || (fmv_left[2] && (|fmv_left[1:0])))      //   5 words,
                                           : ((|fmv_left[31:2]) || (&fmv_left[1:0]));                      //   3 double words
wire        fst_left_4 = (op_size == 2'd0) ? (|fmv_left[31:4]) : (op_size == 2'd1) ? (|fmv_left[31:3]) : (|fmv_left[31:2]);      // beside B53: 16, 8, 4
wire        fst_left_5 = (op_size == 2'd0) ? ((|fmv_left[31:5]) || (fmv_left[4] && (|fmv_left[3:2])))      // beside B55: 20 bytes,
                       : (op_size == 2'd1) ? ((|fmv_left[31:4]) || (fmv_left[3] && (|fmv_left[2:1])))      //   10 words,
                                           : ((|fmv_left[31:3]) || (fmv_left[2] && (|fmv_left[1:0])));     //   5 double words
always_ff @(posedge clk) begin
    if (!reset_n) begin
        fst_on_r <= 1'b0;
        fst_enter_r <= 1'b0;
        fst_go_r <= 1'b0;
    end else begin
        fst_on_r <= FMV && !fst_off_sim && !hardwired_off && (pace_rate == 17'd0) && !EFLAGS[10] && !EFLAGS[8];
        if (uc_exec && (uc_addr == UADDR_STOS_WR))
            fst_enter_r <= fst_on_r && (st_take || (st_vid_ok && !fmvid_off_sim)) && st_pg_known && fmv_room && fst_al &&
                           ((fmv_low1 == 2'b00) || (fst_break_sim == 4'd5)) && (fst_left_e || (fst_break_sim == 4'd7)) && !interrupt_pending;
        else if (uc_addr != UADDR_STOS_J)
            fst_enter_r <= 1'b0;
        if (!fst_w0)
            fst_go_r <= ((uc_fst_wr ? fst_left_5 : fst_left_4) || (fst_break_sim == 4'd3)) && (fmv_room || (fst_break_sim == 4'd2)) &&
                        (!interrupt_pending || (fst_break_sim == 4'd4));
    end
end
// synthesis translate_off
// "P2I FST MISMATCH": every double word of the short loop is the accumulator's element in all its places, goes to the double word at EDI, and that many elements are
// left. (Its page, its bytes, the prefetcher and a fault: "P2I FMV", "P2I FMVPG" and "P2I FMVID", which see it as they see REP MOVS's.)
wire [31:0] p2i_fst_el = (op_size == 2'd0) ? {4{EAX[7:0]}} : (op_size == 2'd1) ? {2{EAX[15:0]}} : EAX;
wire [31:0] p2i_fst_am = i.addr32 ? 32'hFFFF_FFFF : 32'h0000_FFFF;
longint     p2i_fst_ent_n [0:2] = '{default: 0}, p2i_fst_vid_n = 0, p2i_fst_dw_n = 0, p2i_fst_wt_n = 0, p2i_fst_end_n [0:3] = '{default: 0};
reg         p2i_fst_w1_r = 1'b0;       // the last B54 did not go round again
always @(posedge clk)
    if (reset_n) begin
        if (uc_exec && uc_fst_wr && ((mem_wdata !== p2i_fst_el) || (((IND ^ EDI) & p2i_fst_am) != 32'd0) || (fmv_left < (32'd4 >> op_size)) || EFLAGS[10]))
            $fatal(1, "P2I FST MISMATCH: word %03x writes %08x (EAX %08x size %0d) at %08x (EDI %08x), %0d elements left, DF %b", uc_addr, mem_wdata, EAX, op_size, IND, EDI,
                   fmv_left, EFLAGS[10]);
        if (uc_exec && (uc_addr == UADDR_FST)) begin
            p2i_fst_ent_n[op_size] <= p2i_fst_ent_n[op_size] + 1;
            if (fmv_vid_r) p2i_fst_vid_n <= p2i_fst_vid_n + 1;
        end
        if (uc_exec && uc_fst_wr) p2i_fst_dw_n <= p2i_fst_dw_n + 1;
        if (uc_fst_wr && !uc_exec) p2i_fst_wt_n <= p2i_fst_wt_n + 1;
        if (uc_exec && fst_w0) p2i_fst_w1_r <= !fst_go_r;
        if (uc_exec && uc_fst_wr && !fst_w0 && p2i_fst_w1_r)
            p2i_fst_end_n[(fmv_left == (32'd4 >> op_size)) ? 0 : interrupt_pending ? 1 : !fmv_room ? 2 : 3]
                <= p2i_fst_end_n[(fmv_left == (32'd4 >> op_size)) ? 0 : interrupt_pending ? 1 : !fmv_room ? 2 : 3] + 1;
    end
final $display("[z486] fst coverage (compiled in: %0d): entries with bytes %0d, words %0d, double words %0d, for the video memory %0d; double words %0d, clocks one waited %0d; ends: nothing left %0d, interrupt %0d, a page or a limit %0d, the last elements %0d",
               FMV, p2i_fst_ent_n[0], p2i_fst_ent_n[1], p2i_fst_ent_n[2], p2i_fst_vid_n, p2i_fst_dw_n, p2i_fst_wt_n, p2i_fst_end_n[0], p2i_fst_end_n[1],
               p2i_fst_end_n[2], p2i_fst_end_n[3]);
// synthesis translate_on

//=============================================================================
// P2i Lab (scd, the Fast core only, 2026-12-16): REP SCAS by double words
//=============================================================================
// The routine's loop (23A RD, 23B DLY, 23C CMP, 23D EDI, 23E ECX and the jump, 23F IND) compares an element in six clocks. The words
// B58-B5A (scripts/ucode_optimize.py) read a double word of elements every two clocks and compare all of them at once with the
// accumulator. 23E enters them instead of going back to 23A (scd_enter) when:
//   the core runs at full speed (no 486 pace, no fast path switched off, no trap flag) and upwards (DF = 0);
//   more than two double words of elements are left;
//   the next elements begin a double word, as an address (linear) and as an offset (EDI);
//   the last element has 16 bytes in its page and in its segment from its address on (fmv_room);
//   it was read through a D-cache probe with a good translation, hence not from the VGA aperture (as fmv_ram_r);
//   no interrupt waits.
// The compare of a double word is made in the word after its read's DLY (B5A, the next read), from OPR_R, into registers; B59,
// the DLY of that next read, decides. The loop goes on while no element of the double word ends the scan, more elements are left
// behind it, the read ahead has room (it never leaves the page or the segment: a double word without room is the last one read
// and the one after it still lies inside both) and no interrupt waits. It ends with TMPC at the element that ends the scan, or at
// the first element that it did not take, COUNTR the elements from there on, never zero: the routine goes on at 23D (EDI <- TMPC,
// its DECNTR does nothing then: scd_nodec_r), 23E (ECX <- COUNTR, and the interrupt) and compares that element itself, which
// sets the flags. So no fault comes from these words, and every register is the routine's own.
// +p2i_scd_off (simulation only): the routine's loop only. +p2i_scd_break=N (simulation only, broken versions for the tests): 1, the
// elements left are not looked at; 2, nor the room; 3, the element that ends the scan is always the first one of its double word;
// 4, a byte's compare ignores the last lane; 5, 23D counts behind the loop; 6, the alignment is not tested; 7, nor the
// interrupt; 8, nor the VGA aperture.
logic       scd_off_sim = 1'b0;
logic [3:0] scd_break_sim = 4'd0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_scd_off")) scd_off_sim = 1'b1;
    if (!$value$plusargs("p2i_scd_break=%d", scd_break_sim)) scd_break_sim = 4'd0;
end
// synthesis translate_on
localparam [11:0] UADDR_SCAS_RD = 12'h23A;         // REP SCAS: an element's read,
localparam [11:0] UADDR_SCAS_DI = 12'h23D;         // EDI and the count,
localparam [11:0] UADDR_SCAS_J  = 12'h23E;         // ECX and the jump
reg         scd_on_r;                  // the core's settings allow the short loop
reg         scd_src_ok_r;              // the last element read has room, the next one begins a double word
reg         scd_rdn_r;                 // the routine's read ran in the last clock
reg         scd_ram_r;                 // it was a probe with a good translation, not of the VGA aperture
reg         scd_enter_r;
reg         scd_first_r;               // the loop's first decision: no double word compared yet
reg         scd_pass_r;                // the double word compared: no element ends the scan
reg  [1:0]  scd_idx_r;                 // ...or the first byte of the first one that does
reg         scd_more_r;                // elements are left behind it
reg         scd_room_r;                // the double word just read has room
reg         scd_int_r;
reg         scd_nodec_r;               // 23D runs behind the short loop
wire [31:0] scd_left = i.addr32 ? COUNTR : {16'd0, COUNTR[15:0]};
// at 23D, where COUNTR still has the element just compared: 10 bytes, 6 words or 4 double words
wire        scd_left2 = (op_size == 2'd0) ? ((|scd_left[31:4]) || (scd_left[3] && (|scd_left[2:1])))
                      : (op_size == 2'd1) ? ((|scd_left[31:3]) || (&scd_left[2:1]))
                                          : (|scd_left[31:2]);
wire        scd_more = (op_size == 2'd0) ? ((|scd_left[31:3]) || (scd_left[2] && (|scd_left[1:0])))
                     : (op_size == 2'd1) ? ((|scd_left[31:2]) || (&scd_left[1:0]))
                                         : (|scd_left[31:1]);
wire [31:0] scd_ref = (op_size == 2'd0) ? {4{EAX[7:0]}} : (op_size == 2'd1) ? {2{EAX[15:0]}} : EAX;
wire [3:0]  scd_eq = {OPR_R[31:24] == scd_ref[31:24], OPR_R[23:16] == scd_ref[23:16],
                      OPR_R[15:8] == scd_ref[15:8], OPR_R[7:0] == scd_ref[7:0]};
// an element ends the scan when its compare is not what the prefix wants (REPE: equal, REPNE: not equal)
wire [3:0]  scd_stop = (op_size == 2'd0) ? ((scd_eq ^ {4{i.rep_lock[0]}}) & {scd_break_sim != 4'd4, 3'b111})
                     : (op_size == 2'd1) ? {1'b0, (&scd_eq[3:2]) ^ i.rep_lock[0], 1'b0, (&scd_eq[1:0]) ^ i.rep_lock[0]}
                                         : {3'b000, (&scd_eq) ^ i.rep_lock[0]};
wire        scd_more_q = scd_more_r || (scd_break_sim == 4'd1);
wire        scd_ok  = uc_scd_t && !scd_first_r && scd_pass_r && scd_more_q;
wire        scd_hit = uc_scd_t && !scd_first_r && !scd_pass_r && scd_more_q;
wire        scd_go  = scd_first_r || (scd_pass_r && scd_more_q && (scd_room_r || (scd_break_sim == 4'd2)) &&
                                      (!scd_int_r || (scd_break_sim == 4'd7)));
wire [2:0]  scd_sub = scd_ok  ? {op_size == 2'd0, op_size == 2'd1, op_size[1]}
                    : scd_hit ? ((op_size == 2'd0) ? {1'b0, scd_idx_r} : {2'b00, scd_idx_r[1]}) : 3'd0;
always_ff @(posedge clk) begin
    if (!reset_n) begin
        scd_on_r <= 1'b0;
        scd_src_ok_r <= 1'b0;
        scd_rdn_r <= 1'b0;
        scd_ram_r <= 1'b0;
        scd_enter_r <= 1'b0;
        scd_first_r <= 1'b0;
        scd_pass_r <= 1'b0;
        scd_idx_r <= 2'd0;
        scd_more_r <= 1'b0;
        scd_room_r <= 1'b0;
        scd_int_r <= 1'b0;
        scd_nodec_r <= 1'b0;
    end else begin
        scd_on_r <= FMV && !scd_off_sim && !hardwired_off && (pace_rate == 17'd0) && !EFLAGS[10] && !EFLAGS[8];
        if (uc_exec && (uc_addr == UADDR_SCAS_RD))
            scd_src_ok_r <= fmv_room && ((fmv_low1 == 2'b00) || (scd_break_sim == 4'd6));
        else if (uc_scd_rd)
            scd_src_ok_r <= 1'b0;          // behind the short loop: from the routine's own next read
        scd_rdn_r <= uc_exec && (uc_addr == UADDR_SCAS_RD);
        if (scd_rdn_r)
            scd_ram_r <= dcache_vipt_resolve_valid || (scd_break_sim == 4'd8);
        if (uc_addr == UADDR_SCAS_DI)
            scd_enter_r <= scd_on_r && scd_src_ok_r && scd_ram_r && scd_left2 &&
                           ((TMPC[1:0] == 2'b00) || (scd_break_sim == 4'd6)) && !interrupt_pending;
        else if (uc_addr != UADDR_SCAS_J)
            scd_enter_r <= 1'b0;
        if (uc_exec && uc_scd_rd) begin
            scd_first_r <= (uc_addr == UADDR_SCD);
            scd_pass_r <= (scd_stop == 4'b0000);
            scd_idx_r <= (scd_break_sim == 4'd3) ? 2'd0 : scd_stop[0] ? 2'd0 : scd_stop[1] ? 2'd1 : scd_stop[2] ? 2'd2 : 2'd3;
            scd_more_r <= scd_more;
            scd_room_r <= fmv_room;
            scd_int_r <= interrupt_pending;
        end
        if (uc_exec && uc_scd_t)
            scd_nodec_r <= !scd_go && (scd_break_sim != 4'd5);
        else if (uc_exec && (uc_addr == UADDR_SCAS_DI))
            scd_nodec_r <= 1'b0;
    end
end
// synthesis translate_off
// "P2I SCD MISMATCH": each double word passed holds no element that ends the scan, the one that ends it is the first that does; the
// words run with no fault and read no VGA memory; COUNTR is never used up. The registers are the business of the checks "P2I SCAS" (REP SCAS in six
// words per element), which follow this loop. Coverage: the entries by size, the double words passed, the ends by their cause.
longint     p2i_scd_ent_n [0:2], p2i_scd_end_n [0:3], p2i_scd_dw_n = 0;
reg  [31:0] p2i_scd_d_r;                   // the double word compared
reg         p2i_scd_rdq = 1'b0;            // a read of the short loop ran in the last clock
initial begin for (int k = 0; k < 3; k++) p2i_scd_ent_n[k] = 0; for (int k = 0; k < 4; k++) p2i_scd_end_n[k] = 0; end
function automatic int p2i_scd_first(input [31:0] d);      // the byte of the first element that ends the scan, 4: none
    p2i_scd_first = 4;
    for (int b = 3; b >= 0; b--)
        if ((op_size == 2'd0) ? ((d[8*b +: 8] == EAX[7:0]) != i.rep_lock[0]) :
            (op_size == 2'd1) ? ((b[0] == 1'b0) && ((d[8*(b & 2) +: 16] == EAX[15:0]) != i.rep_lock[0])) :
                                ((b == 0) && ((d == EAX) != i.rep_lock[0]))) p2i_scd_first = b;
endfunction
always @(posedge clk)
    if (reset_n) begin
        if (uc_exec && uc_scd_rd) p2i_scd_d_r <= OPR_R;
        if (uc_exec && uc_scd_rd && (uc_addr == UADDR_SCD)) p2i_scd_ent_n[op_size] <= p2i_scd_ent_n[op_size] + 1;
        if (uc_exec && scd_ok) begin
            p2i_scd_dw_n <= p2i_scd_dw_n + 1;
            if ((p2i_scd_first(p2i_scd_d_r) != 4) || (scd_left <= {29'd0, scd_sub}))
                $fatal(1, "P2I SCD MISMATCH: %08x passed for EAX %08x, size %0d, REPE %0d, COUNTR %08x", p2i_scd_d_r, EAX, op_size,
                       i.rep_lock[0], COUNTR);
        end
        if (uc_exec && scd_hit && ((p2i_scd_first(p2i_scd_d_r) != int'(scd_idx_r)) || (scd_left <= {29'd0, scd_sub})))
            $fatal(1, "P2I SCD MISMATCH: %08x ends the scan for EAX %08x at byte %0d, size %0d, REPE %0d, COUNTR %08x", p2i_scd_d_r, EAX,
                   scd_idx_r, op_size, i.rep_lock[0], COUNTR);
        if ((uc_scd_rd || uc_scd_t) && (any_fault || hardwired_off || EFLAGS[10]))
            $fatal(1, "P2I SCD MISMATCH: word %03x with a fault %0d (hardwired off %0d), linear address %08x", uc_addr, any_fault,
                   hardwired_off, ind_linear);
        p2i_scd_rdq <= uc_exec && uc_scd_rd;
        if (p2i_scd_rdq && data_access_inst.ucrd_valid_r && data_access_inst.ucrd_translation_ok && vipt_tlb_is_vga_mem)
            $fatal(1, "P2I SCD MISMATCH: a read of the VGA aperture at %08x", data_access_inst.ucrd_linear_r);
        if (uc_exec && uc_scd_rd && (ind_linear[1:0] != 2'b00))
            $fatal(1, "P2I SCD MISMATCH: a read at %08x", ind_linear);
        if (uc_exec && uc_scd_t && !scd_go)
            p2i_scd_end_n[!scd_more_r ? 1 : !scd_pass_r ? 0 : !scd_room_r ? 2 : 3]
                <= p2i_scd_end_n[!scd_more_r ? 1 : !scd_pass_r ? 0 : !scd_room_r ? 2 : 3] + 1;
    end
final $display("[z486] scd coverage (compiled in: %0d): entries with bytes %0d, words %0d, double words %0d; double words passed %0d; ends: found %0d, the count %0d, a page or a limit %0d, an interrupt %0d",
               FMV, p2i_scd_ent_n[0], p2i_scd_ent_n[1], p2i_scd_ent_n[2], p2i_scd_dw_n, p2i_scd_end_n[0], p2i_scd_end_n[1], p2i_scd_end_n[2], p2i_scd_end_n[3]);
// synthesis translate_on

data_access data_access_inst (
    // Clock and reset
    .clk(clk),
    .reset_n(reset_n),
    // L1 data cache: probe/resolve port and direct store port
    .dcache_vipt_probe_accepted(dcache_vipt_probe_accepted),
    .dcache_vipt_probe_direct_accepted(dcache_vipt_probe_direct_accepted),
    .paging_preread_prio(dcache_req_preread_priority),                        // P2i Lab (prbq)
    .dcache_vipt_probe_share_cand(dcache_vipt_probe_share_cand),   // P2i Lab (pshare)
    .dcache_vipt_share_eq_q(dcache_vipt_share_eq_q),
    .dcache_vipt_probe_ready(dcache_vipt_probe_ready),
    .dcache_vipt_resolve_data(dcache_vipt_resolve_data),
    .dcache_vipt_res_lane(dcache_vipt_res_lane),   // P2i Lab (hvfold)
    .dcache_vipt_res_tb(dcache_vipt_res_tb),
    .dcache_vipt_res_bb(dcache_vipt_res_bb),
    .dcache_vipt_resolve_hit(dcache_vipt_resolve_hit),
    .dcache_vipt_hit_core(dcache_vipt_hit_core),
    .dcache_vipt_fill_start(dcache_vipt_fill_start),
    .dcache_vipt_miss_retry(dcache_vipt_miss_retry),
    .dcache_fill_wr_open(dcache_fill_wr_open),
    .dcache_vipt_fill_resp_valid(dcache_vipt_fill_resp_valid),
    .dcache_vipt_fill_resp_data(dcache_vipt_fill_resp_data),
    .dcache_fill_now(dcache_fill_now), .dcache_fill_sq_be(dcache_fill_sq_be),                    // P2i Lab (dinmem)
    .dcache_fill_sq_data(dcache_fill_sq_data), .dcache_fill_dout_r(dcache_fill_dout_r),
    .dcache_fill_din((DIN_MEM != 0) ? din_mem : din),
    .dcache_wr_ready(dcache_wr_ready),
    .fast_store_accepted(fast_store_accepted),
    .dcache_vipt_probe_offset(dcache_vipt_probe_offset),
    .dcache_vipt_probe_valid(dcache_vipt_probe_valid),
    .dcache_vipt_probe_d2(dcache_vipt_probe_d2),
    .dcache_vipt_pra_oth(dcache_vipt_pra_oth), .dcache_vipt_pra_ea(dcache_vipt_pra_ea), .dcache_vipt_pra_ld(dcache_vipt_pra_ld),   // P2i Lab (prad)
    .dcache_vipt_resolve_phys_addr(dcache_vipt_resolve_phys_addr),
    .dcache_vipt_resolve_phys_a(dcache_vipt_resolve_phys_a),   // P2i Lab (tlbsel)
    .dcache_vipt_resolve_phys_b(dcache_vipt_resolve_phys_b),
    .dcache_vipt_resolve_sel_a(dcache_vipt_resolve_sel_a),
    .dcache_vipt_resolve_valid(dcache_vipt_resolve_valid),
    .dcache_vipt_resolve_fill(dcache_vipt_resolve_fill),
    .fast_store_be(fast_store_be),
    .fast_store_valid(fast_store_valid),
    .fast_store_yield(fast_store_yield),
    .fast_store_vnf(fast_store_vnf),
    .fast_store_wdata(fast_store_wdata),
    .fast_store_other(fast_store_other),    // P2i Lab (stdat)
    .fast_store_own(fast_store_own),        // P2i Lab (stown)
    .fast_store_phys(fast_store_phys),
    .fast_store_off(fast_store_off),
    .rmw_fast_phys_r(rmw_fast_phys_r),
    .rmw_fast_line_r(rmw_fast_line_r),
    .rmw_st_line_r(rmw_st_line_r),
    .rmw_fast_lo_r(rmw_fast_lo_r),
    .st_phys(st_phys),
    .st_route(st_route),
    .st_tlb_miss(st_tlb_miss),                 // P2i Lab (tlbst)
    .st_take(st_take),
    .st_vid_ok(st_vid_ok),                     // P2i Lab (fmvid)
    .st_pg_known(st_pg_known),                 // P2i Lab (fmvpg)
    .fmv_vid_push(fmv_vid_push),
    .st_vid_push(st_vid_push),
    .fmv_vid(fmv_vid_r),
    .vwq_full(vwq_full),
    // Paging unit and sidecar TLB
    .CR0(CR0),
    .mem_accepted(mem_accepted),
    .mem_servicing(mem_servicing),
    .paging_demand_idle(paging_demand_idle),
    .pg_cpl(pg_cpl),
    .iss_cpl(cpl),               // P2i Lab (xrdcpl)
    .vipt_tlb_dirty(vipt_tlb_dirty),
    .vipt_tlb_raw(vipt_tlb_raw),            // P2i Lab (xhit)
    .vipt_tlb_hit(vipt_tlb_hit),
    .vipt_tlb_is_vga_mem(vipt_tlb_is_vga_mem),
    .ramin(ramin_da),                            // P2i Lab (ramin)
    .vipt_tlb_phys_addr(vipt_tlb_phys_addr),
    .vipt_tlb_pfn_addr(vipt_tlb_pfn_addr),   // P2i Lab (tlbsel)
    .vipt_tlb_linear_q(vipt_tlb_linear_q),
    .vipt_tlb_user(vipt_tlb_user),
    .vipt_tlb_writable(vipt_tlb_writable),
    .sidecar_bg_pre(sidecar_bg_pre),
    .st_tlb_pre(st_tlb_pre),
    .vipt_pre_en(vipt_pre_en),        // P2i Lab (prenab)
    .ucrd_cpl_r(ucrd_cpl_r),
    .ucrd_hit(ucrd_hit),
    .ucrd_linear_r(ucrd_linear_r),
    .ucrd_phys_ok_r(ucrd_phys_ok_r),
    .ucrd_phys_r(ucrd_phys_r),
    .ucrd_route_pre(ucrd_route_pre),
    .ucrd_size_r(ucrd_size_r),
    .ucrd_slow_req_r(ucrd_slow_req_r),
    .ucrd_slow_submit(ucrd_slow_submit),
    .ucrd_slow_wait_r(ucrd_slow_wait_r),
    .ucrd_take(ucrd_take),
    .ucrd_take_nf(ucrd_take_nf),            // P2i Lab (urst)
    .ucrd_busy_o(ucrd_busy),                // P2i Lab (xferlim)
    .ucrd_x87_r(ucrd_x87_r), .ucrd_x87_fw(ucrd_x87_fw), .ucrd_x87_v(ucrd_x87_v),       // (xdir)
    .vipt_load_slow_r(vipt_load_slow_r),
    .vipt_preread_linear(vipt_preread_linear),
    .vipt_slow_addr_owned(vipt_slow_addr_owned),
    .vipt_slow_phys_ok_r(vipt_slow_phys_ok_r),
    .vipt_slow_phys_r(vipt_slow_phys_r),
    .vipt_slow_submit(vipt_slow_submit),
    // Address and segmentation units
    .ds_flat(ds_flat),
    .ind_linear(ind_linear),
    .lin_iss(ind_lin_iss),                     // P2i Lab (owntwo)
    .lin_exe(ind_lin_exe),
    .lin_own(ind_lin_own),
    .ind_linear_valid(ind_linear_valid),
    .issue_ind_linear(issue_ind_linear),
    .issue_ind_linear_low(issue_ind_linear_low),
    .issue_load_linear(issue_load_linear),
    .issue_load_low(issue_load_low),
    .issue_mem_linear(issue_mem_linear),
    .iml_m(iml_m),                             // P2i Lab (linsel)
    .iml_w(iml_w),
    .iml_c(iml_c),
    .iml_ea(iml_ea),
    .iml_ea16(iml_ea16),
    .iml_oth(iml_oth),
    .pe(pe),
    .vm(vm),
    .seg_gp_fault(seg_gp_fault),
    .seg_limit_fault_any(seg_limit_fault_any),
    .seg_lim_f(seg_lim_f), .seg_lim_on(gp_fault_mem_op && !mem_seg_is_io),       // P2i Lab (limlast)
    .seg_room8(seg_room8),                     // P2i Lab (m64x)
    .seg_stack_fault(ss_segment_fault),
    .ss_flat32(ss_flat32),
    .ss_direct16_pre(ss_direct16_pre),   // P2i Lab: ss_direct16 in two parts (stk5-1)
    .ss16_room_esp(ss16_room_q),        // P2i Lab (roomq): a clock earlier
    .ss_xd32_pre(ss_xd32_pre),          // P2i Lab (xdown)
    .seg_readable(seg_readable),
    .seg_writable(seg_writable), .d2_cand_st(d2_cand_st), .rmw1_wb(rmw1_wb), .load_wb_st_data(load_wb_st_data), .vipt_load_wb_kcf_r(vipt_load_wb_kcf_r),       // P2i Lab (rmw1)
    // Data unit: load writeback and operands
    .forwarded_esp(forwarded_esp),
    .mem_wdata(mem_wdata),
    .mem_wd_own(mw_own), .mem_wd_dest(dest_value), .mem_wd_rest(mw_rest | ({32{mw_st4}} & x87_st4_data)),   // P2i Lab (stnear)
    .store_wd_own(store_wd_own), .store_wd_rest(store_wd_rest),
    .OPR_R(OPR_R),
    .SIGMA(SIGMA),
    .direct_wb_retire(direct_wb_retire),
    .fast_opr_commit(fast_opr_commit),
    .fast_opr_data(fast_opr_data),
    .fast_opr_live(fast_opr_live),      // P2i Lab (oprone)
    .fast_opr_lg(fast_opr_lg),
    .fast_opr_oth(fast_opr_oth),
    .fast_opr_dg(fast_opr_dg), .fast_opr_din(fast_opr_din), .fast_opr_junk(fast_opr_junk),      // P2i Lab (dinopr)
    .vipt_load_alu_dst_capture(vipt_load_alu_dst_capture),
    .vipt_load_alu_dst_capture_data(vipt_load_alu_dst_capture_data),
    .vipt_load_capx(vipt_load_capx),                        // P2i Lab (wbcap)
    .vipt_load_capw2(vipt_load_capw2),         // P2i Lab (capw)
    .vipt_load_cap_oh(vipt_load_cap_oh),       // P2i Lab (capreg)
    .vipt_load_cap_oh2(vipt_load_cap_oh2),     // P2i Lab (ckl)
    .vipt_load_caps_data(vipt_load_caps_data),
    .vipt_load_capk(vipt_load_capk),                        // P2i Lab (capmis)
    .vipt_load_capf(vipt_load_capf),
    .vipt_load_capo(vipt_load_capo),
    .vipt_load_alu_dst_capture_dst(vipt_load_alu_dst_capture_dst),
    .vipt_load_alu_dst_capture_size(vipt_load_alu_dst_capture_size),
    .vipt_load_wb_alu_op_r(vipt_load_wb_alu_op_r),
    .vipt_load_wb_noreg_r(vipt_load_wb_noreg_r),
    .vipt_load_wb_rev_r(vipt_load_wb_rev_r),
    .vipt_load_alu_dst_capture_imm(vipt_load_alu_dst_capture_imm),
    .vipt_load_alu_dst_capture_immval(vipt_load_alu_dst_capture_immval),
    .vipt_load_wb_data(vipt_load_wb_data),
    .vipt_load_wb_dst_onehot_r(vipt_load_wb_dst_onehot_r),
    .vipt_load_wb_fwd_mask_r(vipt_load_wb_fwd_mask_r),
    .vipt_load_wb_fwd_v_r(vipt_load_wb_fwd_v_r),                  // P2i Lab (eatwo)
    .vipt_load_wb_fwd_ix_r(vipt_load_wb_fwd_ix_r),
    .vipt_load_wb_fwd_vc_r(vipt_load_wb_fwd_vc_r),                // P2i Lab (ldeq)
    .vipt_load_wb_dst_r(vipt_load_wb_dst_r),
    .vipt_load_wb_woh_r(vipt_load_wb_woh_r),     // P2i Lab (splitw)
    .vipt_load_wb_is_alu_r(vipt_load_wb_is_alu_r),
    .vipt_load_wb_size_r(vipt_load_wb_size_r),
    .vipt_load_wb_target_r(vipt_load_wb_target_r),
    .vipt_load_wb_valid_r(vipt_load_wb_valid_r),
    // D2 instruction and issue
    .d2_vipt_ea_hazard(d2_vipt_ea_hazard),
    // P2i Lab: the restart address of a load whose issue lands on a control transfer's final
    // word is the target, not the EIP that word has yet to write.
    .EIP(issue_start),
    .hardwired_off(hardwired_off),
    .i_bus(i_bus),
    .d2_cls(d2_cls),                       // P2i Lab (d2pre)
    .dl_mode(dl_mode), .dl_rq(dcache_rq_x87), .dl_room(dl_room), .d2_cand_ex_ok(d2_cand_ex_ok),      // P2i Lab (dl, dlreq)
    .vipt_x87_go(vipt_x87_go), .vipt_x87_any(vipt_x87_any),
    .d2_cand_sx0(d2_cand_sx0), .d2_cand_sy0(d2_cand_sy0), .d2_load_ok(d2_load_ok), .d2_overlap_ok(d2_overlap_ok),
    .i_issue(iss_uc),                          // P2i Lab (isscopy)
    .single_step(single_step),
    .d2_plain_load_overlap_ready(d2_plain_load_overlap_ready),
    .d2_overlap_hq(d2_overlap_hq), .vipt_ex_hit_side(vipt_ex_hit_side),                              // P2i Lab (ishit)
    .d2_alu_slot_ok(d2_alu_slot_ok),
    .d2_vipt_candidate(d2_vipt_candidate),
    .d2_vipt_load(d2_vipt_load),
    .d2_vipt_pipe_ready(d2_vipt_pipe_ready),
    .d2_vipt_pop(d2_vipt_pop),
    .d2_vipt_ret(d2_vipt_ret),
    .d2_vipt_rmw(d2_vipt_rmw),
    .d2_vipt_rmw_iss(d2_vipt_rmw_iss),     // P2i Lab (rmwacc)
    .d2_vipt_rmw_candidate(d2_vipt_rmw_candidate),
    .xload_cross_event(xload_cross_event),
    .xstore_cross_event(xstore_cross_event),
    .vipt_issue_load(vipt_issue_load),
    // Microsequencer and core control
    .any_fault(any_fault),
    .any_fault_iss(any_fault_issue),        // P2i Lab (divheld)
    .gp_early(1'b0),                        // P2i Lab (xflt): a crossing store's word is held in the clock of any fault, those of the registers too
    .wb_fault(wb_fault),
    // synthesis translate_off
    .p2i_div_ovf(div_overflow),             // P2i Lab (tokwb): for its check
    // synthesis translate_on
    .gp_fault_trigger(gp_fault_trigger),
    .seg_lim_p(seg_lim_p), .gp_lim_en(gp_lim_en), .gp_others(gp_others),       // P2i Lab (limlast)
    .i_ex(i),
    .i_first(i_first),
    .i_rni_delay(i_rni_delay),
    .interrupt_entry(interrupt_entry),
    .mem_eff_size(mem_eff_size),
    .mem_is_io(mem_is_io),
    .mem_op_eligible(mem_op_eligible),
    .mem_op_elig_ns(mem_op_elig_ns),       // P2i Lab (x1cross)
    .q_flush(q_flush_be),                  // P2i Lab (ret1)
    .stall(stall),
    .stall_invlpg(stall_invlpg),
    .stall_wio(stall_wio),
    .stall_x87_direct(stall_x87_direct),
    .uc_active(uc_active),
    .uc_addr(uc_addr),
    .uc_addr_mem_r(uc_addr_mem_r),
    .uc_buscode(uc_buscode),
    .uc_busreq(uc_busreq),
    .uc_bus_or_dly(uc_bus_or_dly),
    .uc_data_busreq(uc_data_busreq),
    .uc_exec(exc_da),                          // P2i Lab (exccopy)
    .uc_is_check_write(uc_is_check_write),
    .uc_is_mem_busop(uc_is_mem_busop),
    .uc_is_write(uc_is_write),
    .uc_p_pure_dly(uc_p_pure_dly),
    .fmv_rd(uc_fmv_rd),                        // P2i Lab (fmv)
    .fmv_wr(uc_lwr),
    .fst_wr(uc_fst_wr),                        // P2i Lab (fst)
    .fmv_page(fmv_page_r),
    .x87_direct_mem_req(x87_direct_mem_req),
    .x87_direct_wide(x87_direct_wide),         // P2i Lab (m64x)
    .x87_iss_req(x87_iss_req),                 // P2i Lab (xrd1)
    .x87_iss_taken(x87_iss_taken),
    .ucrd_x87w_hit(ucrd_x87w_hit),
    .ucrd_x87w_lo(ucrd_x87w_lo),
    .ucrd_x87_fill(ucrd_x87_fill),             // P2i Lab (x87fill)
    .x87_iss_fill(x87_iss_fill),
    .x87_iss_wide(x87_iss_wide),               // P2i Lab (m64y)
    .x87_iss_xgo(x87_iss_xgo),
    .x87_wide_fast(x87_wide_fast),
    .pop_direct_r(pop_direct_r),
    .rd_fast_finish(rd_fast_finish),
    .rd_fast_valid_r(rd_fast_valid_r),
    .rd_fast_ro_r(rd_fast_ro_r),           // P2i Lab (lods3)
    .ret_redirect(ret_wb),                 // P2i Lab (ret1)
    .rmw_fallback_delay_r(rmw_fallback_delay_r),
    .rmw_fb_go_r(rmw_fb_go_r),             // P2i Lab (rmwfb)
    .rmw_fb_step_r(rmw_fb_step_r),
    .rom_moves(microcode_rom_base_ce),
    .i_fb_entry(i_fb_entry_r),             // P2i Lab (rfb)
    .rmw_fast_active_r(rmw_fast_active_r),
    .rmw2_ok_r(rmw2_ok_r), .rmw2_go(rmw2_go), .rmw2_same(rmw2_same), .rmw2_eqa(rmw2_eqa), .rmw2_d_r(rmw2_d_r), .rmwf_eq(rmwf_eq),                  // P2i Lab (rmw2, rmwf)
    .stall_fast_store(stall_fast_store),
    .stall_rmw_probe(stall_rmw_probe),
    .stall_ucrd(stall_ucrd),
    .vipt_load_ex_probed_r(vipt_load_ex_probed_r),
    .vipt_load_ex_r(vipt_load_ex_r),
    .vipt_load_exec_block(vipt_load_exec_block),
    .vipt_load_replay_r(vipt_load_replay_r), .vipt_replay_dst_onehot(vipt_replay_dst_onehot),      // (payfree)
    .vipt_load_slow_busy(vipt_load_slow_busy),
    .vipt_load_front(vipt_load_front),      // P2i Lab (clwait)
    .ucrd_miss_o(ucrd_miss_o),              // P2i Lab (clwuc)
    .vipt_load_slow_wait_r(vipt_load_slow_wait_r),
    .vipt_seg_fault(vipt_seg_fault),
    .vipt_seg_wait(vipt_seg_wait),                                                                   // P2i Lab (ldlim)
    .vipt_seg_ss(vipt_seg_ss)
);

// synthesis translate_off
// P2i Lab: check of str-p1 ("P2I STRRD MISMATCH"; data_access.sv ucrd_next_scratch, the list
// generated by scripts/ucode_optimize.py). When a word executes in the resolve cycle of a
// microcode read that let it run only by the list (the base's rule would have held it:
// data_access_inst.p2i_strrd_only_r), that word must be the read's next address, the read's ROM
// word a plain RD (bus RD, op 7, ALU NOPMOVE or DECNTR: no RNI, no jump), and the word itself
// scratch-only: op 7 (no RNI, RPT or WIO), bus none or IND_SRC, destination DES_ES, DES_OS, TMPC
// or none, ALU ADD or NOPMOVE (no jump, no EFLAGS write), no OPR_R read if it is a DLY; the read is
// not an x87 one. The words are the ones the core executes (uc), so the generated list is checked
// against the ROM image in use, independently of the generator's own rule. Every term loads only
// at a microcode read's probe, so the bench's writes after the reset edge cannot set it.
reg [36:0] p2i_strrd_rd_word_r = 37'd0;
always @(posedge clk)
    if (ucrd_take)
        p2i_strrd_rd_word_r <= uc[36:0];
function automatic logic p2i_strrd_rd_ok(input logic [36:0] w);
    p2i_strrd_rd_ok = ((w[5:0] == BUSOP_RD) && (w[10:8] == 3'b111) &&
                       ((w[17:11] == ALUJMP_NOPMOVE) || (w[17:11] == ALUJMP_DECNTR))) ||
                      ((w[5:0] == BUSOP_RD_D) && (w[10:8] == 3'b111) &&                                   // (seg1: a descriptor's high dword)
                       ((w[17:11] == ALUJMP_NOPMOVE) || (w[17:11] == ALUJMP_LCALL))) ||
                      ((w[5:0] == BUSOP_RD_FMV) && (w[10:8] == 3'b111) && (w[17:11] == ALUJMP_ADD));      // (fmv: B49)
endfunction
function automatic logic p2i_strrd_next_ok(input logic [36:0] w, input logic descr);
    if (descr)                                                    // (seg1) DLY, IND -= 4, nothing else
        p2i_strrd_next_ok = (w == {ALUSRC_CONST_NEG4, 7'h7F, 6'h3F, ALUJMP_NOPMOVE, 3'b111, 2'b00, BUSOP_IND_PLUS});
    else
    p2i_strrd_next_ok = (w[10:8] == 3'b111) &&
                        ((w[5:0] == 6'h3F) || (w[5:0] == BUSOP_IND_SRC)) &&
                        ((w[30:24] == DEST_DES_ES) || (w[30:24] == DEST_DES_OS) ||
                         (w[30:24] == DEST_TMPC) || (w[30:24] == 7'h7F)) &&
                        ((w[17:11] == ALUJMP_ADD) || (w[17:11] == ALUJMP_NOPMOVE)) &&
                        !((w[7:6] == 2'b00) &&
                          ((w[23:18] == SRC_OPR_R) || (w[36:31] == ALUSRC_OPR_R)));
endfunction
always @(posedge clk)
    if (reset_n && (data_access_inst.ucrd_valid_r === 1'b1) &&
        (data_access_inst.p2i_strrd_only_r === 1'b1) && (uc_exec === 1'b1)) begin
        if (uc_addr !== data_access_inst.p2i_strrd_rd_r + 12'd1)
            $fatal(1, "P2I STRRD MISMATCH: word %03x ran in the resolve cycle of the read at %03x, not its next word",
                   uc_addr, data_access_inst.p2i_strrd_rd_r);
        if (!p2i_strrd_rd_ok(p2i_strrd_rd_word_r))
            $fatal(1, "P2I STRRD MISMATCH: the read at %03x (%010x) is not a plain RD (bus RD, op 7, NOPMOVE or DECNTR; RD_D: NOPMOVE or LCALL)",
                   data_access_inst.p2i_strrd_rd_r, p2i_strrd_rd_word_r);
        if (!p2i_strrd_next_ok(uc[36:0], p2i_strrd_rd_word_r[5:0] == BUSOP_RD_D))
            $fatal(1, "P2I STRRD MISMATCH: word %03x (%010x, op %0d) ran in the resolve cycle of the read at %03x and is not scratch-only",
                   uc_addr, uc[36:0], uc[10:8], data_access_inst.p2i_strrd_rd_r);
        if (data_access_inst.ucrd_x87_r !== 1'b0)
            $fatal(1, "P2I STRRD MISMATCH: an x87 read at %03x let its next word run", data_access_inst.p2i_strrd_rd_r);
    end
// synthesis translate_on

// Paging unit instantiation
paging_unit paging_inst (
    .clk                (clk),
    .reset_n            (reset_n),
    .cr0                (CR0),
    .cr3                (CR3),
    .cr3_write          (cr3_write || ((spkill_a20_r != a20_r) && !a20cls_off_sim)),       // P2i Lab (a20cls): the TLB keeps the pages' class
    .invlpg_req         (invlpg_request),
    .invlpg_linear      (ind_linear),
    .invlpg_ack         (invlpg_ack),

    // Memory/IO request: current RD/WR/IACK uop is held by stall until accepted.
    .mem_req            (mem_req_to_paging),
    .mem_inta_req       (iack_req_to_paging),
    .mem_inta_addr      (IND),
    .mem_req_precheck   (mrq_pre),          // P2i Lab (limlast)
    .mem_req_upcoming   (mem_req_upcoming), // suppresses prefetch start to minimize contention
    .mem_accepted       (mem_accepted),     // ready: request accepted this cycle
    .mem_servicing      (mem_servicing),
    .demand_idle        (paging_demand_idle),
    .mem_complete_now   (mem_complete_now), // combinational: bus op completing this cycle
    .mem_read_complete  (mem_read_complete),
    .mem_cross_event    (mem_cross_event),
    .mem_dly_grace      (mem_dly_grace),
    .mem_write_dly_grace(mem_write_dly_grace),
    .mem_opt_wait       (mem_opt_wait),
    .mem_write_wait     (mem_write_wait),
    .linear_addr        (paging_linear_addr),
    .live_valid         (paging_live_valid),
    .mem_op_size        (paging_mem_eff_size),
    .mem_crossing       (mem_cross_now),    // P2i Lab (crossel)
    .mem_wr_crossing    (mem_wr_cross),
    .wr_linear          (ind_linear[31:12]),         // P2i Lab (ewrdev)
    .mem_write          (mem_write_now),
    .mem_wdata          (mem_wdata),
    .mem_rd_ind         (paging_mem_rd_ind),
    .is_write_access    (paging_is_write_access),
    .mem_check_only     (paging_owned_submit ? 1'b0 : uc_is_check_write),
    .pretrans_valid     ((ucrd_slow_submit && ucrd_phys_ok_r) ||
                         (vipt_slow_submit && vipt_slow_phys_ok_r)),
    .pretrans_phys      (ucrd_slow_submit ? ucrd_phys_r : vipt_slow_phys_r),
    .idle_req_addr      (ucrd_slow_req_r ? ucrd_phys_r : vipt_slow_addr_owned ? vipt_slow_phys_r : ind_linear),      // P2i Lab (reqadr)
    .cpl                (pg_cpl_data),
    .pf_cpl             (pf_cpl),          // P2i Lab (pfcpl)
    .mem_is_io          (paging_owned_submit ? 1'b0 : mem_is_io),
    .mem_be             (mem_be_now),
    .fast_off           (hardwired_off),
    .vipt_preread       (vipt_pre_en),  // P2i Lab (prenab): dcache_vipt_probe_valid || st_tlb_pre || sidecar_bg_pre
    // P2i Lab (probemux): st_tlb_pre ? issue_mem_linear : sidecar_bg_pre ? ind_linear : the
    // probe's address, chosen in data_access with the issue address in the last mux
    .vipt_linear_addr   (vipt_preread_linear),
    .vipt_fallback      (paging_owned_submit),
    .vipt_st_miss       (st_tlb_miss),         // P2i Lab (tlbst)
    .vipt_tlb_hit       (vipt_tlb_hit),
    .vipt_tlb_phys_addr (vipt_tlb_phys_addr),
    .vipt_tlb_pfn_addr  (vipt_tlb_pfn_addr),   // P2i Lab (tlbsel)
    .vipt_tlb_linear_q  (vipt_tlb_linear_q),
    .vipt_tlb_writable  (vipt_tlb_writable),
    .vipt_tlb_user      (vipt_tlb_user),
    .vipt_tlb_dirty     (vipt_tlb_dirty),
    .vipt_tlb_raw       (vipt_tlb_raw),        // P2i Lab (xhit)
    .vipt_tlb_is_vga_mem(vipt_tlb_is_vga_mem),
    .ramin              (ramin_pg),              // P2i Lab (ramin)
    .fast_opr_commit    (fast_opr_commit || x87_store_opr_commit),
    .fast_opr_data      (x87_store_opr_commit ? x87_store_opr_data : fast_opr_data),
    .fast_opr_live      (fast_opr_live),      // P2i Lab (oprone)
    .fast_opr_lg        (x87_store_opr_commit ? 4'd0 : fast_opr_lg),
    .fast_opr_oth       (x87_store_opr_commit ? x87_store_opr_data : fast_opr_oth),
    .fast_opr_dg        (x87_store_opr_commit ? 4'd0 : fast_opr_dg),      // P2i Lab (dinopr)
    .fast_opr_din       (fast_opr_din),
    .fast_opr_junk      (fast_opr_junk && !x87_store_opr_commit),

    // Prefetch (toggle protocol)
    .pf_req_toggle      (pf_req_toggle),
    .pf_ack_toggle      (pf_ack_toggle),
    .pf_redirect_queued (pf_redirect_queued),
    .pf_linear_addr     (pf_linear_addr),
    .pf_rdata           (pf_rdata),
    .pf_fault           (pf_fault),
    .pf_fault_code      (pf_fault_code),
    .pf_fault_addr      (pf_fault_addr),
`ifdef P2I_CORE_FAST
    .walker_wr          (paging_walk_wr),    // P2i Lab (tline)
`endif

    // Demand-side physical request interface
    .dcache_req_valid   (dcache_req_valid),
    .dcache_req_phys_addr(dcache_req_phys_addr_raw),
    .dcache_req_preread_offset(dcache_req_preread_offset),
    .dcache_req_preread_priority(dcache_req_preread_priority),
    .dcache_req_write   (dcache_req_write),
    .dcache_req_be      (dcache_req_be),
    .dcache_req_wdata   (dcache_req_wdata),
    .dcache_direct_wdata(dcache_direct_wdata),
    .dcache_wd_live     (dcache_wd_live),   // P2i Lab (stdat)
    .dcache_wd_off      (dcache_wd_off),
    .dcache_wd_size     (dcache_wd_size),
    .x87_req_wdata      (x87_req_wdata),
    .x87_req_be         (x87_req_be),                // P2i Lab (x87be)
    .x87_req_data_port  (x87_req_data_port),
    .x87_req_write      (x87_req_write),
    .dcache_req_is_io   (dcache_req_is_io),
    .dcache_req_is_inta (dcache_req_is_inta),
    .dcache_req_is_x87  (dcache_req_is_x87),
    .dcache_req_is_vga_mem(dcache_req_is_vga_mem),
    .dcache_req_c(dcache_req_c),   // P2i Lab (tlbway)
    .dcache_req_v(dcache_req_v),
    .dcache_rq_reg_c(dcache_rq_reg_c),
    .dcache_rq_reg_v(dcache_rq_reg_v),
    .dcache_rq_reg_wr(dcache_rq_reg_wr),
    .dcache_rq_io(dcache_rq_io),
    .dcache_rq_x87(dcache_rq_x87),
    .dcache_rq_tlb(dcache_rq_tlb),
    .dcache_rq_tlb_frame(dcache_rq_tlb_frame),
    .dcache_rq_oth_frame(dcache_rq_oth_frame),
    .dcache_rdy_rd(dcache_rdy_rd),
    .dcache_rdy_wr(dcache_rdy_wr),
    .dcache_rdy_x(dcache_rdy_x),
    .dcache_rdy_xwr(dcache_rdy_xwr),
    .dcache_req_mmio(dcache_req_mmio),
    .dcache_rq_reg_acc(dcache_rq_reg_acc),
    .dcache_rq_done(dcache_rq_done),
    .dcache_req_accepted(dcache_req_accepted),
    .dcache_req_complete(dcache_req_complete),
    .dcache_rq_done_mem(dcache_rq_done_mem),         // P2i Lab (walkend)
    .dcache_rq_end_o(dcache_rq_end_o),               // P2i Lab (msend)
    .dcache_read_complete(dcache_read_complete),
    .dcache_rdata       (dcache_rdata),
    .dcache_wr_ready    (dcache_wr_ready),           // P2i Lab (msend)
    .dcache_st_take     (fast_store_valid),
    // P2i Lab: dcache_rdata's pieces (the same nets bus_unit selects from), for OPR_R
    .dcache_rd_sink     (dcache_rd_sink),
    .x87_sink_en        ((ENABLE_X87 != 0) && x87_off),   // P2i Lab (sinkloc)
    .dcache_rd_x87      (x87_read_complete),
    .dcache_rdata_x87   (x87_rdata),
    .dcache_rdata_normal(dcache_rdata_normal),
    .dcache_rd_normal_done(dcache_rd_normal_done),
    .dcache_rd_bus(dcache_rd_bus),             // P2i Lab (oprlate)
    .dcache_rd_din(dcache_rd_din),
    .dcache_rd_cache(dcache_rd_cache),

    // Instruction-prefetch physical request interface
    .icache_req_valid   (icache_req_valid),
    .icache_req_phys_addr(icache_req_phys_addr_raw),
    .icache_req_accepted(icache_req_accepted),
    .icache_req_complete(icache_req_complete),
    .icache_rdata       (icache_rdata),

    // OPR_R
    .OPR_R              (OPR_R),

    // Status
    .page_fault         (data_page_fault),
    .fault_code         (data_fault_code),
    .cr2_out            (data_cr2_out)
);

// P2i Lab (tssflt, 2026-12-23): THE ERROR CODE OF A LIMIT FAULT IN THE TSS OR ON THE STACK OF AN INNER LEVEL. The 80386 enters every limit fault at
// 857, which asks the descriptor register in use: a gate whose stack pointer lies beyond the TSS is #TS(TR) (TSSAF: 602, 85E, 868), a frame that
// has no room on the new stack #SS(its selector) (DESCSW, 863). Here such faults were #GP(0) and #SS(0). They now have entries of their own,
// 853 (the selector in TR) and 84B (in TMP_TR). The I/O map is read without TSSAF: #GP(0), as before. A later processor gives the same codes
// (programs ca_st, ca_gx), for INT too, where the 486 manual writes #SS(0); no real 486 was seen here. The word whose read ends so may wait for
// the memory in that clock and never run: 853 therefore sets TSSAF (flt_tss), which that word would have set, for the RF of the frame.
// +p2i_tssflt_off (simulation): as before.
logic       tssflt_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_tssflt_off")) tssflt_off_sim = 1'b1;
// synthesis translate_on
wire        flt_own   = !((code_limit_fault || xl_pf_r || invlpg_priv_fault) && !xlim_break_sim[1]);
wire        flt_ss    = flt_own && (vipt_seg_fault ? vipt_seg_ss : ss_segment_fault);
wire        flt_inner = !vipt_seg_fault && descsw_mode && !tssflt_off_sim;
wire        flt_tss   = flt_own && !vipt_seg_fault && (mem_seg_sel == SEG_TR) && (tss_access_flag || (uc_aluop == ALUJMP_STSSAF)) && !tssflt_off_sim;

logic pfgp_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_pfgp_off")) pfgp_off_sim = 1'b1;
// synthesis translate_on
// P2i Lab (clwst, 2026-12-24): THE REDIRECT STAYS UNTIL THE MICROCODE ROM TAKES IT. With paging off the word behind a store goes on for one clock before the L1
// has taken the store; when the L1 is still filling a line, everything stalls from the next clock on. The fault of an instruction beyond the code segment's limit
// came in that one clock, its redirect in the first stalled one: the sequencer took it, the ROM's address did not, and a word left there ran in the place of 85B.
// Check "P2I FLTWORD". +p2i_clwst_off (simulation): as before.
logic clwst_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_clwst_off")) clwst_off_sim = 1'b1;
// synthesis translate_on
assign gp_fault_wait = gp_fault_r && !microcode_rom_base_ce && !clwst_off_sim;
// P2i Lab (esplim, a correction, both cores, 2026-12-25): A REFUSED TRANSFER'S STACK POINTER STAYS. A near CALL or RET whose target lies beyond the code segment's
// limit is taken back: the frame gets the address and the stack pointer of the transfer (xferlim). The fault rises in the target's first word. When everything stalls
// in that clock (a CALL's push that waits for the L1, which still fills a line), that word stays in EX, i_first stays 1, and the redirect waits (clwst): in the next
// clock the stack pointer behind the transfer was written over the one that had just come back, and the #GP(0)'s frame told ESP 4 too low. While a refused word's
// redirect waits, no instruction has its first clock. Check "P2I ESPLIM" (behind TMPeSP). +p2i_esplim_off (simulation): as before.
logic esplim_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_esplim_off")) esplim_off_sim = 1'b1;
// synthesis translate_on
wire  i_first_live = i_first && !(gp_fault_r && !esplim_off_sim);
always_ff @(posedge clk) begin
    if (!reset_n) begin
        gp_fault_r <= 1'b0;
        flt_entry_r <= UADDR_GENERAL_FAULT1[5:3];
    end else begin
        // P2i Lab (pfgp, 2026-12-22): A STORE'S PAGE FAULT GOES BEFORE THE #GP OF THE INSTRUCTION BEHIND IT. When both came in one clock
        // (the store waited for the paging unit, and the next instruction stood in EX beyond the code segment's limit, or had failed its
        // own check), the page fault took the microcode's address in that clock and the #GP in the next one: the store was reported
        // as #GP(0) at its own address. A page fault of the instruction fetch is younger than the word in EX, and does not count here.
        // Check "P2I PFGP". +p2i_pfgp_off (simulation): as before.
        gp_fault_r <= (gp_fault_trigger || gp_fault_wait) && !(data_page_fault && !pfgp_off_sim);          // (clwst)
        // P2i Lab (xlim, 2026-12-20): a fault of the instruction's own bytes or of its privilege is #GP whatever its operand's segment
        // (an instruction with a stack operand that ended beyond the code segment's limit raised #SS).
        if (!gp_fault_wait)
        flt_entry_r <= flt_ss ? (flt_inner ? UADDR_INNER_STACK[5:3] : UADDR_STACK_FAULT[5:3])                       // (tssflt)
                              : (flt_tss   ? UADDR_TSS_FAULT[5:3]   : UADDR_GENERAL_FAULT1[5:3]);
    end
end

// synthesis translate_off
longint p2i_pfgp_n = 0;
logic   p2i_pfgp_r = 1'b0, p2i_segf_r = 1'b0;
always @(posedge clk) begin
    p2i_pfgp_r <= reset_n && data_page_fault;
    p2i_segf_r <= reset_n && vipt_seg_fault;
    if (reset_n) begin
        if (gp_fault_trigger && data_page_fault) p2i_pfgp_n <= p2i_pfgp_n + 1;
        if (p2i_pfgp_r && gp_fault_r)
            $fatal(1, "P2I PFGP: a #GP takes the place of an older store's page fault (at %08x)", TMPeIP);
        if (p2i_segf_r && gp_fault_r && !microcode_rom_base_ce)
            $fatal(1, "P2I LDLIM: the limit fault of a direct load at %08x is lost (memory %b, a fast store %b, others %b)", TMPeIP,
                   stall_mem, stall_fast_store, {stall_wio, repeat_active, stall_rmw_probe, x87_store_hold, stall_pace});
    end
end
final $display("[z486] pfgp coverage: a store's page fault in the clock of a #GP behind it %0d", p2i_pfgp_n);
// P2I FLTWORD (P2i Lab, 2026-12-24): the first word that runs behind the redirect of a fault or of an interrupt is the word of its target. (The sequencer takes
// the target in any clock; the ROM's address loads only when the ROM moves. A page fault may come in a clock in which its own access still holds the ROM: 8E9, which does nothing,
// and 83F are then left out.)
longint      p2i_fw_n = 0, p2i_fw_s = 0, p2i_fw_i = 0;
logic        p2i_fw_on = 1'b0;
logic [11:0] p2i_fw_t = '0;
logic [31:0] p2i_fw_eip = '0;
logic [6:0]  p2i_fw_w = '0;
always @(posedge clk)
    if (!reset_n) p2i_fw_on <= 1'b0;
    else if (seq_fault_redirect.valid || seq_boundary_redirect.valid) begin
        p2i_fw_on  <= 1'b1;
        p2i_fw_t   <= seq_boundary_redirect.valid ? seq_boundary_redirect.target : seq_fault_redirect.target;
        p2i_fw_eip <= EIP;
        p2i_fw_w   <= {stall_mem, stall_wio, repeat_active, stall_rmw_probe, x87_store_hold, stall_fast_store, stall_pace};
        p2i_fw_n   <= p2i_fw_n + 1;
        if (!microcode_rom_base_ce) p2i_fw_s <= p2i_fw_s + 1;
        if (!microcode_rom_base_ce && ifetch_page_fault) p2i_fw_i <= p2i_fw_i + 1;
    end else if (p2i_fw_on && uc_exec) begin
        p2i_fw_on <= 1'b0;
        if ((uc_addr != p2i_fw_t) && !(((p2i_fw_t == UADDR_DOUBLE_FAULT) || (p2i_fw_t == UADDR_PAGE_FAULT)) && (uc_addr == p2i_fw_t + 12'd1)))
            $fatal(1, "P2I FLTWORD MISMATCH: behind the redirect to %03x (EIP %08x, the ROM held by %b) the word %03x runs", p2i_fw_t, p2i_fw_eip, p2i_fw_w, uc_addr);
    end
final $display("[z486] fltword coverage: redirects %0d, in a clock in which the ROM stands %0d, of them a fetch's page fault %0d", p2i_fw_n, p2i_fw_s, p2i_fw_i);
// synthesis translate_on

// synthesis translate_off
// P2I TSSFLT: the entries of the limit faults
longint p2i_tf_t = 0, p2i_tf_s = 0;
always @(posedge clk) if (reset_n && uc_exec) begin
    if (uc_addr == UADDR_TSS_FAULT) p2i_tf_t <= p2i_tf_t + 1;
    if (uc_addr == UADDR_INNER_STACK) p2i_tf_s <= p2i_tf_s + 1;
    if ((uc_addr == UADDR_TSS_FAULT + 12'd2) && ((SIGMA[15:0] !== {TR[15:2], 2'b00}) || !tss_access_flag))
        $fatal(1, "P2I TSSFLT: a limit fault in the TSS of the task %04x: error code %04x, TSSAF %b", TR, SIGMA[15:0], tss_access_flag);
end
initial if ({UADDR_GENERAL_FAULT1[11:6], UADDR_GENERAL_FAULT1[2:0]} != {UADDR_STACK_FAULT[11:6], UADDR_STACK_FAULT[2:0]} ||
            {UADDR_GENERAL_FAULT1[11:6], UADDR_GENERAL_FAULT1[2:0]} != {UADDR_TSS_FAULT[11:6], UADDR_TSS_FAULT[2:0]} ||
            {UADDR_GENERAL_FAULT1[11:6], UADDR_GENERAL_FAULT1[2:0]} != {UADDR_INNER_STACK[11:6], UADDR_INNER_STACK[2:0]})
    $fatal(1, "P2I TSSFLT: the entries of the limit faults differ in more than bits 5 to 3");
final $display("[z486] tssflt coverage: #TS from a limit %0d, #SS of an inner stack %0d", p2i_tf_t, p2i_tf_s);
// synthesis translate_on

// CR3 register update
always_ff @(posedge clk) begin
    if (!reset_n)
        CR3 <= 32'h0;
    else if (cr3_write) begin
        CR3 <= IND;
    end
end


//=============================================================================
// Unit 6: Protection Test Unit (PLA4)
//=============================================================================
wire prot_pipe_en = !stall;
wire selector_null_wire = (slctr_fwd[15:3] == 13'b0) && !slctr_fwd[2];
wire prot_jump_valid;               // Status outputs retained for debug visibility
wire prot_validation_ok;
wire prot_result_valid;
wire [15:0] selector_desc_end = {slctr_fwd[15:3], 3'b111};
// The LDT limit is page-granular when its descriptor's G is set. P2i Lab: a
// null LDT (LLDT 0, or a task without one) holds no descriptor at all.
wire selector_oob_wire = slctr_fwd[2]
    ? (ldt_null_r || (seg_effective_limit(desc_cache[7]) < {16'h0, selector_desc_end}))
    : (gdt_limit[15:0] < selector_desc_end);
// P2i Lab: at an interrupt's gate test (PTF INT_SW / INT_HW) SLCTR, written
// as TMP_TR at 8B3, holds vector * 8: its gate must lie within the IDT limit.
wire idt_gate_oob_wire = (idt_limit[15:0] < selector_desc_end);
// P2i Lab (seltest, timing only, 2026-12-17): the same three for the selector in SLCTR, which the second stage of the tests reads one
// clock later (protection.sv); the ones above only serve its check in simulation.
wire [15:0] selq_desc_end = {SLCTR[15:3], 3'b111};
wire        selq_oob = SLCTR[2]
    ? (ldt_null_r || (seg_effective_limit(desc_cache[7]) < {16'h0, selq_desc_end}))
    : (gdt_limit[15:0] < selq_desc_end);
wire        selq_idt_oob = (idt_limit[15:0] < selq_desc_end);

wire [1:0]  prot_desc_dpl;
wire        protun_write_low16_nonzero;
wire [5:0]  prot_saved_test_const;
wire        prot_result_ptovrr;

protection_unit protection_unit_inst (
    .clk(clk),
    .reset_n(reset_n),
    .pipe_en(prot_pipe_en),

    .uc_exec(exc_du),                                          // P2i Lab (exccopy)
    .uc_exec_writeback(uc_exec_writeback),
    .uc_aluop(uc_aluop),
    .uc_alu_src(uc_alu_src),
    .uc_dest(uc_dest),
    .uc_source_value(protun_write_value),
    .uc_source_low16_nonzero(protun_write_low16_nonzero),
    .opr_r(OPR_R),

    .selector_rpl(slctr_fwd[1:0]),
    .selector_ti(slctr_fwd[2]),
    .selector_null(selector_null_wire),
    .selector_oob(selector_oob_wire),
    .idt_gate_oob(idt_gate_oob_wire),
    .selector_q(SLCTR[15:0]),                // P2i Lab (seltest)
    .selector_oob_q(selq_oob),
    .idt_gate_oob_q(selq_idt_oob),
    .ret_beyond(xl_out_r),                   // P2i Lab (retord)

    .cpl(cpl),
    .transition_rpl(SLCTR[1:0]),
    .pe_mode(pe),
    .cr0_et(CR0[4]),
    .cr0_ts(CR0[3]),
    .cr0_em(CR0[2]),
    .cr0_mp(CR0[1]),
    .x87_off(x87_off),
    .cs_descriptor_dpl(desc_cache[SEG_CS].DPL),
    .cs_descriptor_exec(desc_cache[SEG_CS].seg_type[3]),
    .cs_descriptor_conforming(desc_cache[SEG_CS].seg_type[2]),
    .cs_selector_rpl(cs_level),              // P2i Lab (csrpl)

    .test_mode(1'b0),
    .test_state_vector(10'h000),

    .jump_addr(prot_jump_addr),
    .jump_valid(prot_jump_valid),
    .validation_ok(prot_validation_ok),
    .result_valid(prot_result_valid),
    .protun_value(PROTUN),
    .desc_raw_hi(desc_raw_hi),
    .desc_gate(desc_gate),
    .descriptor_dpl_live(prot_desc_dpl),
    .test_inflight(prot_test_inflight),
    .result_now(prot_result_now),
    .redirect_taken(prot_redirect_taken),
    .redirect_prev(prot_redirect_prev),
    .redirect_prev_bus(prot_redirect_prev_bus),
    .is_ptovrr(prot_is_ptovrr),
    .saved_test_const(prot_saved_test_const),
    .result_ptovrr(prot_result_ptovrr),
    .effective_cpl(prot_cpl),
    .transition(prot_transition)
);

// P2i Lab: a descriptor load without the Accessed write, as on a 486.
// LD_DESCRIPTOR (5C9) is the 80386's: when the protection test passes (PLA target 5D5) it
// always rewrites the descriptor's access byte with the Accessed bit set (5D5, 5D6), then
// fills the descriptor cache (5D7 SDEH, 5D8 SDES and RETURN, 5D9). A 486 "only updates the
// Accessed bit if it is not already set" (i486 Programmer's Reference Manual, 21.3.6), and
// loads a segment register in 9 clocks where the 386 took 18.
// So when the test (a PTOVRR) passes on a code or data descriptor whose Accessed bit is
// already set, the write is not made and the tail is shortened, in one of two ways. The
// reads, the test and every failing or unusual case stay the original microcode's.
//
// (1) DS, ES, FS, GS loaded by a segment-register instruction (MOV, POP, LDS, LES, LFS,
// LGS: class TST_DES_SIMPLE saved by a PTSAV below 600h): the test's redirect goes back to
// the caller instead of 5D5, and the word in its delay slot (5D0) carries what the five
// skipped words do besides the write: the descriptor cache fields of SDEH and SDES,
// BITSDE (the operand size back to the instruction's), TMPC <- OPR_R and SIGMA <- TMPD.
// Not reproduced: IND and its step (5D5: IND += 4) and OPR_W (5D6); these callers end
// with SDEL and RNI and read none of them.
// The verdict of the test at 5CD (or 5C8) arrives while 5CF executes; 5CE runs just before
// it on every path, with the descriptor's high dword already in desc_raw_hi.
// (1) also takes the CS of a far JMP, CALL, RETF or IRET (classes TST_DES_JMP, TST_DES_CALL,
// TST_DES_RETF, saved only by these instructions) when the routine was entered at its top
// (the test word just before is A8B or 5CD). Their words after the return (far1: BCD-BD2, BD9-BE1,
// BE9-BEE, BF7-BFC, AF1-AF6) set IND and OPR_W before they read them. So does the return to an
// outer level (far2): its CS enters at A8C (686), after its own test at 687, its SS at A8B (692).
//
// (2) Any other load (CS and SS of far transfers, interrupts and returns, the task
// switch): 5D5 executes as usual (TMPC <- SIGMA, IND += 4) and returns to the caller; 5D6,
// the write word, is its delay slot: its bus write is not issued, OPR_W is loaded as usual,
// and it carries SDEH (data TMPB), SDES (data TMPC), BITSDE and 5D9. Three words are
// skipped and every microcode register is as the original leaves it.
// The target of a gate (interrupts, call gates) passes to 5DA instead: the same tail, whose
// last word sets the operand size from MISC2 (5DE BITS32, 5DF BITS16) and leaves SIGMA.
// There 5DA returns and 5DB is the carrying word.
//
// P2i Lab (seg1, 2026-12-22): (3) MOV and POP of ES, DS, FS or GS (the callers at B60-B7F) end on the carrying word of (1): it
// writes the whole descriptor, so only the selector is left, and the word that writes it (SEGREG <- TMP_TR, SDEL, RNI: the one
// the redirect returns to) runs as the delay slot, its SDEL void (ldf_eslot_r: no word writes a descriptor in the clock of an issue,
// check "P2I SSROOM"). The next instruction may issue there: it reads the descriptor from the cache, already written, and the
// selector no earlier than in its own first word. The RNI of that word does not act in a delay slot (rnislot). A null selector and a descriptor to be marked Accessed return by a RETURN, as before: the word's own RNI, then its slot.
// Check "P2I LDFEND". +p2i_ldfend_off (simulation only): never. +p2i_ldfend_break=N (simulation only, broken versions for the tests): 1,
// LDS and LES end there too (their offset is not written yet); 2, the segment's limit is left to the word behind.
localparam [11:0] UADDR_LDD_BEFORE_VERDICT = 12'h5CE;
localparam [11:0] UADDR_LDD_PASSED         = 12'h5D5;   // PROT_TESTS_PASSED
localparam [11:0] UADDR_LDD_PASSED_GATE    = 12'h5DA;   // the same for a gate's target
wire        ldf_enabled = pe && !hardwired_off && !ldf_off_sim;
// P2i Lab (ldtwr, 2026-12-23): an LDT's descriptor has no Accessed bit, and its tail wrote back what it had read: nothing changed in the
// table, but in a page that level 0 may not write (CR0.WP = 1) LLDT raised a page fault, where a real processor writes nothing. It takes
// (2) now, and accw below when (2) is off: a system descriptor that passes to 5D5 is an LDT's (LLDT, a task switch). +p2i_ldtwr_off
// (simulation): as before.
logic       ldtwr_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_ldtwr_off")) ldtwr_off_sim = 1'b1;
// synthesis translate_on
wire        ldf_desc_accessed = desc_raw_hi[12] ? desc_raw_hi[8] : !ldtwr_off_sim;   // nothing to write: Accessed set, or an LDT's
// P2i Lab (accw, 2026-12-23): the 386's microcode writes the access rights back whether the Accessed bit was set or not; the 486 and its
// successors write only to set it (Intel's manuals, "Architecture Compatibility"). (1) and (2) leave the write out, but not the third
// tail, that of a gate to an inner level (5FC), nor 5D6 and 5DB when (2) is off (a breakpoint armed). It is seen in a page that level 0
// may not write (CR0.WP = 1): the write raised a page fault, and an interrupt taken at an outer level could not be delivered.
// +p2i_accw_off (simulation): as before. Check "P2I ACCW": no such word writes a descriptor that is marked already.
logic       accw_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_accw_off")) accw_off_sim = 1'b1;
// synthesis translate_on
always_ff @(posedge clk)
    if (!reset_n || any_fault_issue || interrupt_entry) acc_void_r <= 1'b0;
    else if (uc_exec) acc_void_r <= ((uc_addr == 12'h5D5) || (uc_addr == 12'h5DA) || (uc_addr == 12'h5FB)) && ldf_desc_accessed && !accw_off_sim;
// synthesis translate_off
longint     p2i_acw_n [0:2] = '{default: 0}, p2i_acw_v [0:2] = '{default: 0};
wire [1:0]  p2i_acw_k = (uc_addr == 12'h5D6) ? 2'd0 : (uc_addr == 12'h5DB) ? 2'd1 : (uc_addr == 12'h5FC) ? 2'd2 : 2'd3;
always @(posedge clk) if (reset_n && uc_exec && (p2i_acw_k != 2'd3) && !prot_redirect_prev_bus) begin
    if (uc_data_busreq) p2i_acw_n[p2i_acw_k] <= p2i_acw_n[p2i_acw_k] + 1; else p2i_acw_v[p2i_acw_k] <= p2i_acw_v[p2i_acw_k] + 1;
    if (!accw_off_sim && (uc_data_busreq === ldf_desc_accessed))
        $fatal(1, "P2I ACCW: word %03x, descriptor %08x, write %b", uc_addr, desc_raw_hi, uc_data_busreq);
    if (!uc_data_busreq && ((PROTUN | 32'h100) !== (desc_raw_hi | 32'h100)))
        $fatal(1, "P2I ACCW: word %03x leaves out the write of %08x, the descriptor is %08x", uc_addr, PROTUN, desc_raw_hi);
end
final $display("[z486] accw coverage (written, left out): 5D6 %0d %0d, 5DB %0d %0d, 5FC %0d %0d", p2i_acw_n[0], p2i_acw_v[0], p2i_acw_n[1], p2i_acw_v[1],
               p2i_acw_n[2], p2i_acw_v[2]);
// synthesis translate_on
reg         ldf_t_site_r;           // the class was saved by a segment-register instruction
reg         ldf_ends_r;             // P2i Lab (seg1): ... whose word behind the load is its last one (3)
logic       seg1ss_off_sim = 1'b0, ldfend_off_sim = 1'b0;
logic [1:0] ldfend_break_sim = 2'd0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_seg1ss_off")) seg1ss_off_sim = 1'b1;
    if ($test$plusargs("p2i_ldfend_off")) ldfend_off_sim = 1'b1;
    if (!$value$plusargs("p2i_ldfend_break=%d", ldfend_break_sim)) ldfend_break_sim = 2'd0;
end
// synthesis translate_on
reg         ldf_top_r;              // the word executed last is the routine's own test (5CD, A8B)
wire        ldf_far_class = (prot_saved_test_const == TST_DES_JMP) ||
                            (prot_saved_test_const == TST_DES_CALL) ||
                            (prot_saved_test_const == TST_DES_RETF) || (prot_saved_test_const == TST_DES_RTOLSS);
// P2i Lab (seg1, 2026-12-22): SS too, loaded by MOV, POP or LSS (class TST_DES_SS saved at the same sites): its callers read
// neither IND nor OPR_W after the return. +p2i_seg1ss_off (simulation only): (2) for them, as before.
wire        ldf_class_ok = ((prot_saved_test_const == TST_DES_SIMPLE) && ldf_t_site_r) ||
                           ((prot_saved_test_const == TST_DES_SS) && ldf_t_site_r && !seg1ss_off_sim) ||
                           (ldf_far_class && ldf_top_r && !ldf_far_off_sim);
reg         ldf_arm_r;              // (1) the verdict word of such a load executes next
reg         ldf_w1_r, ldf_w2_r;     // (2) the test passed to 5D5: its delay slot, then 5D5
wire        ldf_pass_to_tail = prot_redirect_taken && prot_result_ptovrr &&
                               ((prot_jump_addr == UADDR_LDD_PASSED) ||
                                (prot_jump_addr == UADDR_LDD_PASSED_GATE));
wire        ldf_ret = ldf_arm_r && prot_result_ptovrr && (prot_jump_addr == UADDR_LDD_PASSED);
wire        ldf_w_ret = ldf_w2_r &&
                        (uc_addr == (ldf_w_gate_r ? UADDR_LDD_PASSED_GATE : UADDR_LDD_PASSED));
// P2i Lab (dovst): a divide's overflow (a compare of 32 bits) is no segment load's fault: none of these registers is set then
// synthesis translate_off
always @(posedge clk)
    if (reset_n && div_overflow && (ldf_arm_r || ldf_slot_r || ldf_w1_r || ldf_w2_r || ldf_wslot_r || prot_redirect_taken || ldf_top_r))
        $fatal(1, "P2I LDFDIV: a divide's overflow in a segment load (word %03x)", uc_addr);
// synthesis translate_on
always_ff @(posedge clk) begin
    if (!reset_n || any_fault_issue || interrupt_entry) begin
        ldf_arm_r <= 1'b0;
        ldf_slot_r <= 1'b0;
        ldf_end_r <= 1'b0;
        ldf_eslot_r <= 1'b0;
        ldf_w1_r <= 1'b0;
        ldf_w2_r <= 1'b0;
        ldf_wslot_r <= 1'b0;
        ldf_w_gate_r <= 1'b0;
        ldf_top_r <= 1'b0;
    end else if (uc_exec) begin
        ldf_top_r <= (uc_addr == 12'h5CD) || (uc_addr == 12'hA8B) || (uc_addr == 12'h687);                              // (far2: 687)
        if (prot_redirect_taken)
            ldf_w_gate_r <= (prot_jump_addr == UADDR_LDD_PASSED_GATE);
        // P2i Lab: A8C is the same word in the segment-register copy LDD486 (A88-A90)
        ldf_arm_r <= ldf_enabled && ((uc_addr == UADDR_LDD_BEFORE_VERDICT) ||
                                     (uc_addr == 12'hA8C)) && ldf_class_ok &&
                     ldf_desc_accessed;
        ldf_slot_r <= prot_redirect_taken && ldf_ret;
        ldf_end_r <= prot_redirect_taken && ldf_ret && ldf_ends_r && !ldfend_off_sim;      // (seg1)
        ldf_eslot_r <= ldf_end_r;
        ldf_w1_r <= ldf_enabled && !ldf_w_off_sim && ldf_pass_to_tail && !ldf_ret &&
                    ldf_desc_accessed;
        ldf_w2_r <= ldf_w1_r;
        ldf_wslot_r <= ldf_w_ret;
    end
end
always_ff @(posedge clk) begin
    if (!reset_n)
        ldf_ends_r <= 1'b0;
    else if (uc_exec && (uc_aluop[6:3] == 4'b1100))           // (seg1)
        ldf_ends_r <= (uc_addr[11:5] == 7'h5B) || ((ldfend_break_sim == 2'd1) && (uc_addr[11:8] == 4'hB));
    if (!reset_n)
        ldf_t_site_r <= 1'b0;
    else if (uc_exec && pe && (uc_aluop[6:3] == 4'b1100))     // PTSAV (60-67)
        ldf_t_site_r <= (uc_addr[11:8] < 4'h6) || (uc_addr[11:8] == 4'hB);       // (seg1: the callers in line)
end
// P2i Lab (sgsup, timing only, 2026-12-20): which value SIGMA takes asked whether the stack instruction in D2 issues (iss_nt: the stack's
// room, the address interlock, the slow load, an interrupt...), four gates in front of SIGMA: 12 of the slow paths of four compiles.
// It now asks only whether this clock belongs to the next instruction, from registers: the delay slot, the idle sequencer, or a dead
// slot that the instruction has the right to take. A stack instruction that has to wait there puts its stack pointer into SIGMA if
// the word writes SIGMA itself (sg_we is as before); nobody reads that value: the word is its instruction's last one, a dead slot's
// instruction leaves no work behind it, and the stack instruction writes SIGMA again when it issues.
// Checks (simulation): "P2I SGSUP", an issue is always in it, and no word reads SIGMA (nor ESP from it) before it is written again;
// P2I SIGMA5 outside that case; +p2i_sigsel_junk: nonsense in it, which must change nothing. +p2i_sgsup_break=N (simulation only,
// broken versions): 1, a dead slot does not count; 2, any clock counts in which an instruction waits in D2.
logic [1:0] sgsup_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_sgsup_break=%d", sgsup_break_sim)) sgsup_break_sim = 2'd0;
// synthesis translate_on
assign iss_sup = pb_valid && (i_rni_delay || !uc_active || (pb_dead_ok && (sgsup_break_sim != 2'd1)) || (sgsup_break_sim == 2'd2));
// synthesis translate_off
logic [4095:0] p2i_sgs_seen = '0;                       // the words that wrote SIGMA beside a waiting stack instruction
`ifdef P2I_CORE_FAST
wire p2i_sgs_sh1 = sh1c_fw_r;                           // (a one-word shift's word names SIGMA and reads the register: shifter.sv sh1c_fast)
`else
wire p2i_sgs_sh1 = 1'b0;
`endif
always @(posedge clk) if (reset_n) begin
    if (i_issue && !iss_sup)
        $fatal(1, "P2I SGSUP MISMATCH: op %02x issues at word %03x, which does not belong to it", i_bus.opcode, uc_addr);
    if (data_unit_inst.sg_we && data_unit_inst.sgx_odd && !any_fault) p2i_sgs_seen[uc_addr] <= 1'b1;
    if (hardwired_control_inst.x87sl_ok_r && hardwired_control_inst.dsl_rni && !hardwired_control_inst.dsl_x87 && data_unit_inst.sg_we)
        $fatal(1, "P2I SGSUP MISMATCH: the word %03x of an x87 instruction that keeps its slot writes SIGMA", uc_addr);      // (sgx87)
    if (data_unit_inst.p2i_sigsel_dead && !any_fault &&
        ((uc_exec && (((uc_source == SRC_SIGMA) && !p2i_sgs_sh1) || ((uc_alu_src == ALUSRC_SIGMA) && (uc_aluop != ALUJMP_NOPMOVE) &&
          (uc_aluop[6:3] != 4'b1110)) || uc_fmv_rd || uc_fmv_wr)) ||       // (a long jump's target bits)
         (esp_is_sig && (i_issue || uc_exec))))
        $fatal(1, "P2I SGSUP MISMATCH: the word %03x reads SIGMA behind a stack instruction that waited (source %02x ALU source %02x ESP %b)",
               uc_addr, uc_source, uc_alu_src, esp_is_sig);
end
final begin
    $write("[z486] sgsup coverage: words that wrote SIGMA beside a waiting stack instruction:");
    for (int k = 0; k < 4096; k++) if (p2i_sgs_seen[k]) $write(" %03x", k);
    $write("\n");
end
// synthesis translate_on
// synthesis translate_off
// P2i Lab (seg1): the word behind the carrying word that ended its instruction must be one that writes the selector and the limit that the
// carrying word has written, and nothing else: SEGREG <- TMP_TR, SDEL, RNI.
// The callers in line (B60-BAA) belong to protected mode alone: they read a descriptor without asking for the mode.
longint     p2i_lde_n = 0, p2i_lde_iss_n = 0, p2i_lds_n = 0;
always @(posedge clk) if (reset_n) begin
    if (uc_exec && (uc_addr >= 12'hB60) && (uc_addr <= 12'hBAA) && !(pe && !vm))
        $fatal(1, "P2I SEG1: word %03x of a segment load in protected mode runs with PE=%b VM=%b", uc_addr, pe, vm);
    // (far1) the same for the far transfers in line; and the test of the CPL that PTGEN 0Fh makes (protection.sv set_rpl: 5FB, an inner
    // level) never says yes there: a gate's target of an inner level has left for 5FB before.
    if (uc_exec && (uc_addr >= 12'hBC7) && (uc_addr <= 12'hBFC) && !(pe && !vm))
        $fatal(1, "P2I FAR1: word %03x of a far transfer in protected mode runs with PE=%b VM=%b", uc_addr, pe, vm);
    if (prot_transition.set_rpl_redirect && uc_exec && (uc_addr[11:6] == 6'h2F))
        $fatal(1, "P2I FAR1: a far transfer to the same level leaves for an inner one at word %03x", uc_addr);
    if (prot_transition.set_rpl_redirect && uc_exec && (uc_addr[11:4] == 8'h8D))                      // (8D7: 5FB was taken at A8D before)
        $fatal(1, "P2I GPC: a delivery to the same level leaves for an inner one at word %03x", uc_addr);
    if (ldf_end_r && uc_exec) begin
        p2i_lde_n <= p2i_lde_n + 1;
        if (!ldf_slot_r || (uc_addr != 12'hA8E))
            $fatal(1, "P2I LDFEND: word %03x ends an instruction and carries no descriptor", uc_addr);
    end
    if (ldf_slot_r && uc_exec && (prot_saved_test_const == TST_DES_SS)) p2i_lds_n <= p2i_lds_n + 1;
    if (ldf_eslot_r && uc_exec) begin
        if (i_issue) p2i_lde_iss_n <= p2i_lde_iss_n + 1;
        if (!i_rni_delay || (uc_dest != DEST_SEGREG) || (uc_source != SRC_TMP_TR) || (uc_buscode != BUSOP_SDEL) || (uc_alu_src != ALUSRC_TMPC) ||
            (uc_aluop != ALUJMP_NOPMOVE))
            $fatal(1, "P2I LDFEND: the word %03x behind the end (slot %b) is not SEGREG <- TMP_TR, SDEL TMPC", uc_addr, i_rni_delay);
    end
end
final $display("[z486] seg1 coverage: segment loads that end on the descriptor's word %0d, with an instruction issued behind %0d; SS loads by (1) %0d",
               p2i_lde_n, p2i_lde_iss_n, p2i_lds_n);
// synthesis translate_on
assign ldf_commit = ldf_slot_r && uc_exec;
assign ldf_w_commit = ldf_wslot_r && uc_exec;
assign ldf_tail = ldf_commit || ldf_w_commit;


//=============================================================================
// Unit 7: Execution - microcoded and hardwired instruction control
//=============================================================================

wire double_fault_start;
wire cr2_df_r;                               // P2i Lab (dfcls)
wire gate_detect_now;
wire uc_double_now;          // P2i Lab: a fault raised by the microcode becomes #DF (event_control)
wire uc_double_ns;           // P2i Lab (seqtgt): the same if the word runs
wire instr_eip_written;
wire misc2_flag;
wire recipe_fallback_taken;
wire segs_ok;                // P2i Lab (far2): a return to an outer level empties no data segment
event_control #(.ENABLE_X87(ENABLE_X87)) event_control_inst (
    // Clock and reset
    .clk(clk),
    .reset_n(reset_n),
    .x87_off(x87_off),
    // Microsequencer and E-stage lifecycle (current microword and its enables)
    .uc_addr(uc_addr),
    .uc_aluop(uc_aluop),
    .uc_buscode(uc_buscode),
    .uc_dest(uc_dest),
    .uc_exec(uc_exec),
    .uc_flags(uc_flags),
    .uc_jpereq_fwd(uc_jpereq_fwd),
    .stall(stall),
    .repeat_active(repeat_active),
    .q_flush(q_flush),
    .d2_resident(d2_resident),
    .i_issue(iss_uc),                          // P2i Lab (isscopy)
    .i_first(i_first),
    .i_rni(i_rni),
    .i_rni_delay(i_rni_delay),
    .direct_wb_retire(direct_wb_retire),
    .rmw_fb_go_r(rmw_fb_go_r),             // P2i Lab (rmwfb)
    .rmw_fb_step_r(rmw_fb_step_r),
    .throttle_parked_r(throttle_parked_r),
    .x87_direct_taken(x87_direct_taken),
    // Decoder: D2 entry and the EX instruction register
    .i_bus(i_bus),
    .i(i),
    // Datapath and architectural state
    .COUNTR(COUNTR),
    .CS(CS),
    .EIP(EIP),
    .EFLAGS(EFLAGS),
    .eflags_fwd(eflags_fwd),
    .IND(IND),
    .alu_result(alu_result),
    .ea_reg(ea_reg),
    .is_dword(is_dword),
    .pe(pe),
    .vm(vm),
    .cpl(cpl),
    .pe_mode_toggle_now(pe_mode_toggle_now),
    .branch_ustep_redirect(branch_ustep_redirect),
    .flags_backup_active(flags_backup_active),
    // Segmentation and protection test unit
    .desc_cache(desc_cache),
    .desc_raw_hi(desc_raw_hi),
    .desc_gate(desc_gate),
    .tss_access_flag(tss_access_flag),
    .segs_ok(segs_ok),
    // Fault requests (segmentation, paging, datapath)
    .any_fault(any_fault),
    .any_fault_r(any_fault_r),
    .gp_fault_trigger(gp_fault_trigger),
    .rm_idt_fault(rm_idt_fault),
    .gp_fault_r(gp_fault_r),
    .ss_segment_fault(ss_segment_fault),
    .xl_cnt_r(xl_cnt_r),                    // P2i Lab (loopcx)
    .xl_cx(xl_cx),
    .flt_entry_r(flt_entry_r),
    .page_fault(page_fault),
    .data_page_fault(data_page_fault),
    .pg_fault_code(pg_fault_code),
    .pg_cr2_out(pg_cr2_out),
    .div_overflow(div_overflow),
    // Interrupt controller and debug traps
    .intr_pending(intr_pending),
    .nmi_request_active(nmi_request_active),
    .interrupt_pending(interrupt_pending),
    .inhibit_interrupts(inhibit_interrupts),
    .tf_trap_pending(tf_trap_pending),
    .single_step(single_step),
    .boundary_point(boundary_point),
    .boundary_nost(boundary_nost),          // P2i Lab (bndlast)
    .dbg_data_trap(dbg_data_trap),
    .dbg_data_trap_now(dbg_data_trap_now),
    .dbg_exec_fault(dbg_exec_fault),
    // FPU handshake
    .x87_pereq(x87_pereq),
    .x87_busy_n(x87_busy_n),
    .x87_error_n(x87_error_n),
    .p5_in(p5_in),                          // P2i Lab (p5)
    .p5_cond(p5_cond),
    .x87_ne(CR0[5]),
    .x87_ignne(x87_ignne),
    // To the microsequencer: conditions and redirect commands
    .seq_advance(seq_advance),
    .seq_conditions(seq_conditions),
    .seq_fault_redirect(seq_fault_redirect),
    .seq_boundary_redirect(seq_boundary_redirect),
    .seq_boundary_nost(seq_boundary_nost),
    .recipe_fallback_taken(recipe_fallback_taken),
    .gate_detect_now(gate_detect_now),
    .uc_double_now(uc_double_now),
    .uc_double_ns(uc_double_ns),
    .gate_detect_cond(gate_detect_cond),
    .double_fault_start(double_fault_start),
    .cr2_df_r(cr2_df_r),                     // P2i Lab (dfcls)
    // Macro-instruction lifecycle and delivery state
    .uc_active(uc_active),
    .halted(halted),
    .instr_eip_written(instr_eip_written),
    .interrupt_entry(interrupt_entry),
    .fault_suppress_delay_slot(fault_suppress_delay_slot),
    .tf_active_r(tf_active_r),
    .tf_trap_suppress_r(tf_trap_suppress_r),
    .ss_hold_r(ss_hold_r),                  // P2i Lab (sshold)
    .dbg_armed_mode(dbg_armed_mode),        // P2i Lab (movsbp)
    .uc_flt_entry(uc_flt_entry),            // P2i Lab (fltend)
    .uc_flt_r(uc_flt_r),
    .latched_pf_code(latched_pf_code),
    .latched_pf_addr(latched_pf_addr),
    .misc2_flag(misc2_flag),
    // Debug and board
    .dbg_first_done(dbg_first_done),
    .debug_ip(debug_ip),
    .triple_fault_reset(triple_fault_reset)
);

assign uc_alu_src       = uc[36:31];  // ABCDEF: ALU source / jump offset
assign uc_dest          = uc[30:24];  // GHIJKLM: destination
assign uc_source        = uc[23:18];  // NOPQRS: source
assign uc_aluop         = uc[17:11];  // TUVWXYZ: ALU operation / jump condition
assign uc_opcode        = uc[10:8];   // 012: opcode (RNI, RPT, etc.)
assign uc_is_rni        = (uc_opcode == 3'b000); // testbench/waveform compatibility
// subcode field uc[7:6] (DLY/UNL/WIO) is consumed via ROM predecode bits only
assign uc_buscode       = uc[5:0];    // 56789&: bus operation code
assign alu_update_flags = uc[37];     // ALU result retires architectural flags
assign uc_bus_or_dly     = uc[38];
assign uc_is_mem_busop   = uc_mem_ctrl[0];
assign uc_is_write       = uc_mem_ctrl[1];
assign uc_is_check_write = uc_mem_ctrl[2];
// The one-byte operand probes of the 387 routines (BUSOP_CWB 08, BUSOP_CRB 0C) share the
// check-only control of CW (0A); the bus code tells them apart.
assign uc_probe_byte     = uc_is_check_write && !uc_buscode[1];
assign uc_check_read     = uc_is_check_write && uc_buscode[2];
assign uc_is_word_op     = uc_mem_ctrl[3];
assign uc_is_dword_op    = uc_mem_ctrl[4];
assign uc_jpereq_fwd     = uc_mem_ctrl[5];
assign uc_p_io_rd        = uc_mem_ctrl[6];
assign uc_p_io_wr        = uc_mem_ctrl[7];
assign uc_p_iack         = uc_mem_ctrl[8];
assign uc_p_pure_dly     = uc[48];
assign uc_p_rpt          = uc[49];
assign uc_p_wio          = uc[50];
wire       uc_jump_taken_prev;          // Jump taken last cycle (for RNi: terminate only in delay slot)

reg [31:0] TMPeIP;                  // Saved EIP for RPTI (repeat instruction)
wire        tm_iss;                 // P2i Lab (tmpiss): what it takes next (below)
wire [31:0] tm_rest;
wire        tm_we;                  // P2i Lab (tmwe): something else than an issue writes it in this clock
// P2i Lab (urst, timing only, both cores, 2026-12-29): A REFUSED READ'S ADDRESS MAY BE KEPT TOO. A microcode read keeps the address and the stack pointer its late page fault goes back to; the limit check of the
// same clock, the longest way there is, was asked first. No other read is on its way in a clock in which one probes, so what stood there is no longer wanted, but for a refused transfer's
// (xferlim): its target's first word, itself beyond the limit, keeps nothing. Check "P2I URST" (below) when the kept values are read. +p2i_urst_break (simulation only, a broken version for it):
// that first word keeps its own.
logic urst_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_urst_break")) urst_break_sim = 1'b1;
// synthesis translate_on
wire        ucrd_keep = ucrd_take_nf && (!(i_first && i_code_limit_r) || urst_break_sim);
reg [31:0] wr_restart_eip;          // TMPeIP at each demand-write issue, for late write faults
reg [31:0] ucrd_restart_eip;        // TMPeIP/TMPeSP when a microcode read probes: its miss can
reg [31:0] ucrd_restart_esp;        // fault after younger instructions have issued
reg  [1:0] ucrd_restart_lp;         // P2i Lab (loopcx): what is kept there is a LOOP on one word (bit 0), its count is CX (bit 1)
reg [31:0] wr_restart_esp;          // and the writer's instruction-start ESP
reg [31:0] TMPeSP;                  // Saved ESP for fault handling

// Hardwired relative-branch target and microcode PREF restart (from IND).
wire [31:0] pf_flush_ip = IND;

wire        br_is_jcc      = i.rel_branch_kind == REL_BRANCH_JCC;
wire        br_is_jmp_rel  = i.rel_branch_kind == REL_BRANCH_JMP;
wire        br_is_call_rel = i.rel_branch_kind == REL_BRANCH_CALL;
wire [31:0] br_disp        = i.branch_rel8 ? {{24{i.displacement[7]}}, i.displacement[7:0]}
                                        : i.displacement;
assign br_target = EIP + br_disp;

// A taken Jcc's redirect (branch_ustep_redirect) is decided by forwarded flags
// late in the cycle, so its address is added on its own and selected after
// the adders; the other sources are selected before theirs. The precise CALL
// redirect is named on its own here so the flags do not reach that select.
// P2i Lab: the redirect waits for the first microcode word to execute: a flush cancels
// pending reads, and while that word is held an older instruction may still be waiting for
// its read (a POP on the microcode path whose read missed, then a CALL).
// A 16-bit CALL redirects here too, its target truncated to 16 bits. It has no branch
// uStep: its microcode pushes the return address and writes EIP in its last word, and its
// PREF no longer flushes. The instruction at the target can issue on that last word:
// issue_start, issue_target_eip and the restart address given to data_access stand for
// the EIP register there.
assign      early_call_ns = i_first && br_is_call_rel && (is_dword || !call16_off_sim) && !early_redirected;    // (stallast)
wire        early_call_redirect = early_call_ns && uc_exec;
wire [31:0] br_call_target = is_dword ? br_target : {16'h0, br_target[15:0]};
wire [31:0] pf_branch_addr = CS_base + ea_reg;
// P2i Lab: PREF_OPR (CALL r/m, JMP r/m with a memory operand) restarts at CS:OPR_R, the target
// its read returned, masked to the operand size as the DESCOD <- OPR_R word it replaces masked
// IND (address_unit.sv: INDOP_SRC with INDDEST_DESCOD). Its own adder from registers (the CS
// descriptor cache, OPR_R, op_size_dw), kept as a node, and selected by the registered
// uc_ctl_pref_opr as the lowest-priority leaf, where only microcode PREF flushes land: the
// CS_base + IND leaf and the late selects above are unchanged.
wire [31:0] pf_opr_ip   = is_dword ? OPR_R : {16'h0, OPR_R[15:0]};
wire [31:0] pf_opr_addr = CS_base + pf_opr_ip;                               // (unkeep; fladd: the simulation's checks alone read it)
// P2i Lab (fladd, space only, 2026-12-23): the offset is chosen first, by selects that are registers since fladr and brsel, and CS_base is
// added once behind the choice: seven 32-bit adders stood in front of it. The same sum in every clock. Check "P2I FLADD" (simulation)
// against the former expression, in every clock. +p2i_spc_break=1 (simulation only, a broken version for it): a RET's flush goes to IND.
logic [3:0] spc_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_spc_break=%d", spc_break_sim)) spc_break_sim = 4'd0;
// synthesis translate_on
// P2i Lab (eipsel, timing only, both cores, 2026-12-24): A WORD THAT WRITES CR0 HAS EIP CHOSEN HERE, whether the write changes PE (two more gates and a far hop,
// behind the word and the written value) or not: without that change it flushes nothing, as none of the eight words that write CR0 has a bus operation (PREF),
// and nobody reads the address. uc_wr_cr0 is a register beside the word (ucode_rom.sv). Checks "P2I FLADD" and "P2I FLADR" (simulation).
// +p2i_eipsel_break=1 (simulation only, a broken version for them): such a word restarts at IND.
logic eipsel_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_eipsel_break=1")) eipsel_break_sim = 1'b1;
// synthesis translate_on
wire        eipsel_w       = uc_wr_cr0 && !eipsel_break_sim;
wire [31:0] pf_other_ip    = (ret_redirect && (spc_break_sim != 4'd1)) ? vipt_load_wb_target_r :
`ifdef P2I_CORE_FAST
                             ret_early           ? ret_pred_r :                         // P2i Lab (ret1)
`endif
                             early_call_ns       ? br_call_target :                                // (fladr)
                             (eipsel_w || dbg_mode_flush || bt_rp_r) ? EIP :                                  // (eipsel: pe_toggle_ns)
                             uc_ctl_pref_opr     ? pf_opr_ip :
                                                   pf_flush_ip;
wire [31:0] pf_other_addr  = CS_base + pf_other_ip;
// synthesis translate_off
wire [31:0] p2i_fladd_old  = ret_redirect        ? (CS_base + vipt_load_wb_target_r) :
`ifdef P2I_CORE_FAST
                             ret_early           ? (CS_base + ret_pred_r) :
`endif
                             early_call_ns       ? (CS_base + br_call_target) :
                             (pe_toggle_ns || dbg_mode_flush || bt_rp_r) ? (CS_base + EIP) :
                             uc_ctl_pref_opr     ? pf_opr_addr :
                                                   (CS_base + pf_flush_ip);
logic p2i_fladd_go = 1'b0;                   // (from the second clock on: a bench writes CS's descriptor by hand in the first)
always @(posedge clk) p2i_fladd_go <= reset_n;
always @(posedge clk)
    if (reset_n && p2i_fladd_go && (!uc_wr_cr0 || q_flush) && (pf_other_addr !== p2i_fladd_old))              // (eipsel: a write of CR0 without a flush has no address)
        $fatal(1, "P2I FLADD MISMATCH: restart address %08x, before %08x (RET %b, CALL %b, PE %b, DR7 %b, PREF_OPR %b)", pf_other_addr, p2i_fladd_old,
               ret_redirect, early_call_ns, pe_toggle_ns, dbg_mode_flush, uc_ctl_pref_opr);
// synthesis translate_on
// P2i Lab (fladr, timing only, 2026-12-17): which address it is no longer waits for the execution of the word (uc_exec, behind
// every stall): only a flush reads it, and whether there is one is decided beside it (stallast, above). The flushes that do not
// come from the word in EX have their own place: a RET's stands first and nothing issues behind a RET; the one behind a write of
// DR7 comes while that instruction's next word is in EX, never a CALL's or a branch's. Check "P2I FLADR" (simulation): in a
// flush the former addresses. +p2i_fladr_break=1 (simulation only, a broken version for it): a change of CR0.PE restarts at IND.
// +p2i_fladr_junk (simulation only): without a flush the address is nonsense, which must change nothing.
logic fladr_break_sim = 1'b0, fladr_junk_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_fladr_break=1")) fladr_break_sim = 1'b1;
initial if ($test$plusargs("p2i_fladr_junk")) fladr_junk_sim = 1'b1;
// synthesis translate_on
// P2i Lab (brsel, timing only, 2026-12-17): the branch's address is taken while its first word stands in EX, whether it jumps or not:
// in that clock no other flush but a RET's can come (the word is the branch's own), and without a flush nobody reads the address. The
// branch's condition (the flags as they are being written) stood in front of this select, of the kept lines' compare and of the window.
// A RET's flush (ret_redirect, ret_early) comes before everything behind it, so never with a branch in EX. Checks P2I FLADR and P2I FL16,
// in every flush. +p2i_brsel_break (simulation only, a broken version for them): the branch's address is taken for every first word.
logic brsel_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_brsel_break")) brsel_break_sim = 1'b1;
// synthesis translate_on
wire brsel = branch_first || (brsel_break_sim && i_first);
assign pf_flush_addr = (fladr_junk_sim && !q_flush) ? (pf_flush_ip ^ 32'h5A5A_5A5B) :
                       (fladr_break_sim && pe_toggle_ns) ? (CS_base + pf_flush_ip) :
                       brsel ? pf_branch_addr : pf_other_addr;
// P2i Lab (fl16, 2026-12-06): the line after the flush target, pf_flush_addr[31:4] + 1, for the
// prefetcher's flush that hits its buffered target line (it then fetches on from the next line).
// The prefetcher added 16 to pf_flush_addr: a second carry chain behind the flush address's own.
// The slim build zi-s1's -6.536 ns paths ran from the microcode word through the fault check,
// early_call_redirect, the flush address adder and that increment into pf_fetch_addr (and
// pf_linear_addr). Here each leaf adds CS_base + 16 (an increment of a register, ready early)
// instead of CS_base, with the same selects, so the next line comes out of one adder beside
// pf_flush_addr's. Check "P2I FL16" (simulation, below): in every clock the next line equals
// pf_flush_addr[31:4] + 1. +p2i_fl16_break=1 / 2 (simulation only, broken versions the check
// stops): the RET leaf / the taken-Jcc leaf adds CS_base instead of CS_base + 16.
logic [3:0] fl16_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_fl16_break=%d", fl16_break_sim)) fl16_break_sim = 4'd0;
// synthesis translate_on
wire [31:0] CS_base_p16    = CS_base + 32'd16;
wire [31:0] fl16_ret_base  = (fl16_break_sim == 4'd1) ? CS_base : CS_base_p16;
wire [31:0] fl16_br_base   = (fl16_break_sim == 4'd2) ? CS_base : CS_base_p16;
wire [31:0] pf_branch_next = fl16_br_base + ea_reg;
`ifdef P2I_CORE_FAST
wire [31:0] fl16_oth_base  = (ret_redirect || ret_early) ? fl16_ret_base : CS_base_p16;    // (the same in the core: a broken version for the check)
`else
wire [31:0] fl16_oth_base  = ret_redirect ? fl16_ret_base : CS_base_p16;
`endif
wire [31:0] pf_other_next  = fl16_oth_base + pf_other_ip;                                   // (fladd: one adder behind the choice, here too)
assign pf_flush_next_line = (fladr_junk_sim && !q_flush) ? (pf_flush_addr[31:4] + 28'd1) :
                            (fladr_break_sim && pe_toggle_ns) ? (pf_flush_addr[31:4] + 28'd1) :
                            brsel ? pf_branch_next[31:4] : pf_other_next[31:4];                  // (brsel)
// synthesis translate_off
wire [31:0] p2i_fladr_old = branch_ustep_redirect ? pf_branch_addr :
                            ret_redirect        ? (CS_base + vipt_load_wb_target_r) :
`ifdef P2I_CORE_FAST
                            ret_early           ? (CS_base + ret_pred_r) :
`endif
                            early_call_redirect ? (CS_base + br_call_target) :
                            (pe_mode_toggle_now || dbg_mode_flush) ? (CS_base + EIP) :
                            uc_ctl_pref_opr     ? pf_opr_addr : (CS_base + pf_flush_ip);
longint p2i_fladr_n[3];
initial for (int k = 0; k < 3; k++) p2i_fladr_n[k] = 0;
always @(posedge clk) if (reset_n && q_flush) begin
    if ((pf_flush_addr !== p2i_fladr_old) || (pf_flush_next_line !== (p2i_fladr_old[31:4] + 28'd1)))
        $fatal(1, "P2I FLADR MISMATCH: flush to %08x (next line %07x), before %08x (runs %b branch %b call %b PE %b DR7 %b RET %b)", pf_flush_addr,
               pf_flush_next_line, p2i_fladr_old, uc_exec, branch_redirect_ns, early_call_ns, pe_toggle_ns, dbg_mode_flush, ret_redirect);
    if (!uc_exec) p2i_fladr_n[0] <= p2i_fladr_n[0] + 1;
    if (pe_mode_toggle_now) p2i_fladr_n[1] <= p2i_fladr_n[1] + 1;
    if (dbg_mode_flush) p2i_fladr_n[2] <= p2i_fladr_n[2] + 1;
end
final $display("[z486] fladr coverage: flushes without a word that runs %0d, of CR0.PE %0d, of DR7 %0d", p2i_fladr_n[0], p2i_fladr_n[1],
               p2i_fladr_n[2]);
longint p2i_eis_n [0:1] = '{default: 0};
always @(posedge clk) if (reset_n && uc_wr_cr0 && uc_exec) p2i_eis_n[q_flush] <= p2i_eis_n[q_flush] + 1;
always @(posedge clk)
    if (reset_n && uc_wr_cr0 && uc_ctl_pref) $fatal(1, "P2I EIPSEL MISMATCH: word %03x writes CR0 and restarts the fetch", uc_addr);
final $display("[z486] eipsel coverage: words that write CR0 without a flush %0d, with one %0d", p2i_eis_n[0], p2i_eis_n[1]);
// synthesis translate_on
`ifdef P2I_CORE_FAST
// synthesis translate_off
// P2I TLINE (d): no store of an older instruction is taken in the clock of a flush that its branch's kept
// target lines serve, near them: the comparison with the last stores (prefetch.sv tl_k_now) would miss it.
// A CALL's own push is taken in that clock: it is no older store, the target is read beside it.
always @(posedge clk)
    if (reset_n && q_flush && prefetch_inst.spec_line_match && prefetch_inst.tl_st_now && !br_is_call_rel)
        $fatal(1, "P2I TLINE (d): a store to %08x taken in the clock of the flush to %08x (op %02x EIP %08x)",
               pf_spec_store_linear, pf_flush_addr, i.opcode, EIP);
// synthesis translate_on
`endif
`ifdef P2I_CORE_FAST
// synthesis translate_off
// P2I DTC (b): the clock behind each flush that put a decoded instruction into D2 (dtc_take). The bytes that the queue holds
// from the pop cursor on are the ones the queue held when the entry was written, as many as the instruction has; D1 would
// decode them in the mode of the entry and with the fast paths on (the decode depends on nothing else), and port B holds
// the entry's first word. At its issue, the next one, it starts at the target (a Jcc that runs its microcode writes EIP two
// clocks behind the flush).
logic [127:0] p2i_dtc_b [0:511];                    // (dtc2) one for each half line
wire  [255:0] p2i_dtc_qf = {prefetch_inst.prefetch_queue[7], prefetch_inst.prefetch_queue[6], prefetch_inst.prefetch_queue[5],
                            prefetch_inst.prefetch_queue[4], prefetch_inst.prefetch_queue[3], prefetch_inst.prefetch_queue[2],
                            prefetch_inst.prefetch_queue[1], prefetch_inst.prefetch_queue[0]};
wire  [511:0] p2i_dtc_q2 = {p2i_dtc_qf, p2i_dtc_qf} >> {prefetch_inst.pf_rptr[2:0], prefetch_inst.pf_byte_offset, 3'b000};
wire  [127:0] p2i_dtc_win = p2i_dtc_q2[127:0];
wire  [127:0] p2i_dtc_msk = ~(128'd0) >> (8 * (16 - int'(decoder_inst.skel.entry.length)));
reg           p2i_dtc_u_r = 1'b0;
reg   [11:0]  p2i_dtc_t_r;
reg           p2i_dtc_d_r, p2i_dtc_pe_r, p2i_dtc_pbv_r;
reg   [11:0]  p2i_dtc_ep_r;
reg           p2i_dtc_w_r = 1'b0;                   // it waits in D2, its target
reg   [11:0]  p2i_dtc_tk_r;
logic [127:0] p2i_dtc_rb, p2i_dtc_ub;
wire  [31:0]  p2i_dtc_lin = CS_base + EIP;
wire  [31:0]  p2i_dtc_is  = CS_base + issue_start;
always @(posedge clk) begin
    if (decoder_inst.dtc_try && !decoder_inst.dtc_end_now)
        p2i_dtc_b[decoder_inst.dtc_wt_r[11:3]] <= p2i_dtc_win;
    p2i_dtc_u_r <= reset_n && dtc_take;
    p2i_dtc_t_r <= dtc_t;
    p2i_dtc_d_r <= decoder_inst.dtc_e.d;
    p2i_dtc_pe_r <= decoder_inst.dtc_e.pe;
    p2i_dtc_ep_r <= decoder_inst.dtc_e.entry_point;
    p2i_dtc_pbv_r <= !(boundary_take || interrupt_entry);
    if (dtc_take) p2i_dtc_tk_r <= dtc_t;
    p2i_dtc_w_r <= reset_n && (p2i_dtc_u_r || p2i_dtc_w_r) && !i_issue && !q_flush_fe;       // (brt1: a restart of the front end alone, too)
    if (pf_tl_rd) p2i_dtc_rb <= p2i_dtc_b[dtc_ra];                                          // (brt1: an entry may be written in the clock of the read: the bytes of the one read)
    if (dtc_take) p2i_dtc_ub <= p2i_dtc_rb;
    if (reset_n && (p2i_dtc_u_r || p2i_dtc_w_r) && i_issue && (p2i_dtc_is[11:0] !== p2i_dtc_tk_r))
        $fatal(1, "P2I DTC (b): issued at %08x, the target was at %03x in its page", p2i_dtc_is, p2i_dtc_tk_r);
    if (reset_n && p2i_dtc_u_r) begin
        if ((p2i_dtc_win ^ p2i_dtc_ub) & p2i_dtc_msk)
            $fatal(1, "P2I DTC (b): at %08x the queue holds %032x, the kept instruction (%0d bytes) was decoded from %032x",
                   p2i_dtc_lin, p2i_dtc_win, decoder_inst.skel.entry.length, p2i_dtc_ub);
        if ((decoder_inst.code32_r !== p2i_dtc_d_r) || (decoder_native_pe_r !== p2i_dtc_pe_r) || hardwired_off)
            $fatal(1, "P2I DTC (b): at %08x the mode is D %b pe %b off %b, the entry's D %b pe %b", p2i_dtc_lin,
                   decoder_inst.code32_r, decoder_native_pe_r, hardwired_off, p2i_dtc_d_r, p2i_dtc_pe_r);
        if (!decoder_inst.skel_v || (pb_valid !== p2i_dtc_pbv_r) || (pb_valid && (issue_entry !== p2i_dtc_ep_r)))
            $fatal(1, "P2I DTC (b): D2 holds %b, port B %b %03x, the entry is %03x", decoder_inst.skel_v, pb_valid, issue_entry, p2i_dtc_ep_r);
    end
end
// synthesis translate_on
`endif
// synthesis translate_off
integer p2i_fl16_n = 0;
integer p2i_fl16_hit = 0;
logic   p2i_fl16_on = 1'b0;             // (the test benches write the registers at the first edge behind the reset)
always @(posedge clk) begin
    p2i_fl16_on <= reset_n;
    if (reset_n && p2i_fl16_on && (pf_flush_next_line !== (pf_flush_addr[31:4] + 28'd1)))
        $fatal(1, "P2I FL16: next line %07x, flush address %08x (branch %0d ret %0d call %0d)",
               pf_flush_next_line, pf_flush_addr, branch_ustep_redirect, ret_redirect, early_call_redirect);
    if (reset_n && q_flush) begin
        p2i_fl16_n <= p2i_fl16_n + 1;
        if (prefetch_inst.spec_flush_hit) p2i_fl16_hit <= p2i_fl16_hit + 1;
    end
end
final $display("[z486] fl16 coverage: flushes %0d, flushes on the buffered target line %0d", p2i_fl16_n, p2i_fl16_hit);
// synthesis translate_on
`ifdef Z486_DEBUG_BRANCH_TARGET
// synthesis translate_off
always @(posedge clk) begin
    // Validate the microcode-PREF flush path
    if (reset_n && q_flush && !early_redirect && is_dword && (br_is_jcc || br_is_jmp_rel || br_is_call_rel) &&
        (pf_flush_ip !== (CS_base + br_target)))   // compare LINEAR vs LINEAR (pf_flush_ip is IND = CS_base+EIP+disp)
        $display("%0t: BR TARGET MISMATCH computed=%08x actual=%08x op=%02x CS:EIP=%0x:%0x",
                 $time, CS_base + br_target, pf_flush_ip, i.opcode, CS, EIP);
end
// synthesis translate_on
`endif

// Precise early CALL redirect at i_first; its branch uStep must not flush again.
assign early_redirect = (branch_ustep_redirect && !early_redirected) || ret_redirect ||
                        early_call_redirect;
// A fault or interrupt abandons the instruction that owned an early redirect.
// Clear that ownership before its handler's microcode PREF reaches q_flush.
always_ff @(posedge clk or negedge reset_n) begin
    if (!reset_n)                                  early_redirected <= 1'b0;
    else if (any_fault || interrupt_entry)         early_redirected <= 1'b0;
    else if (early_redirect)                       early_redirected <= 1'b1;
    else if (i_issue)                              early_redirected <= 1'b0;
end

assign uc_is_wio = uc_p_wio;  // WIO: wait for interrupt/IO (HLT, only with RPT)
assign uc_is_rpt = uc_p_rpt;

// GP Fault Detection — handled by segmentation_unit
assign gp_fault_mem_op = (invlpg_active && invseg_off_sim) || x87_direct_mem_req || x87_direct_chk ||    // (P2i Lab, xrd1; invseg)
                         dl_live_r ||                                                // (P2i Lab, dl)
                         st_live_r ||                                                // (P2i Lab, stlim)
                         rd_fast_valid_r ||
                         (uc_xw[6] && !x87_st4_void);      // (P2i Lab, st4; xwpre: a bus operation, not RD_D)
// synthesis translate_off
// P2i Lab (xrd1): x87_unit takes mem_read_complete as its read at the issue's: no paging read completes then
always @(posedge clk)
    if (reset_n && data_access_inst.ucrd_valid_r && data_access_inst.ucrd_iss_r && mem_read_complete)
        $display("XRD1-CHECK %0t: a paging read completed while an x87 read made at the issue resolved", $time);
// synthesis translate_on
assign gp_fault_wr_op = (rd_fast_valid_r && !rd_fast_ro_r) || uc_is_write ||                              // (lods3)
                        (uc_is_check_write && !uc_check_read);

`ifdef P2I_CORE_FAST
// P2i Lab (x87rf1, the Fast core): an x87 register form issued at its one-word overlay B30
// (decoder.sv instr_x87rf1). B30 is also its fallback point: when it falls back (no direct path at
// the issue, or R13's withdrawal in the hold) recipe_fallback_taken redirects to 4C1 and
// x87rf1_kill voids B30's RNI. Only the register path can be taken by these forms, so
// direct_reg_taken is the test. +p2i_x87rf1_break (simulation): the RNI is not voided (a fallback
// loses the instruction).
reg  x87rf1_r;
reg  x87rf1_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_x87rf1_break")) x87rf1_break_sim = 1'b1;
// synthesis translate_on
always_ff @(posedge clk) begin
    if (!reset_n)
        x87rf1_r <= 1'b0;
    else if (i_issue)
        x87rf1_r <= (issue_entry == UADDR_X87_RF1);
end
wire x87rf1_kill = i_first && x87rf1_r && !x87_direct_reg_taken && !x87rf1_break_sim;
// P2i Lab (x87sl): the x87 forms whose last word may hold their successor's issue (hardwired_control.sv), in the Fast
// setting only: the paced rates keep their cycles, and the fast paths are on.
localparam [11:0] UADDR_X87_M32 = 12'h9C5;   // the m32 overlay's first word (ucode_recipes.svh)
reg  x87sl_rate_r;
always_ff @(posedge clk)
    x87sl_rate_r <= reset_n && (pace_rate == 17'd0) && !hardwired_off;
assign x87sl_reg = x87sl_rate_r && (issue_entry == UADDR_X87_RF1);
assign x87sl_mem = x87sl_rate_r && (issue_entry == UADDR_X87_M32);
// synthesis translate_off
always @(posedge clk)
    if (reset_n && uc_exec && i_first && x87rf1_r && (x87_direct_taken != x87_direct_reg_taken))
        $fatal(1, "x87rf1: a one-word register overlay with a direct path other than the register one");
// synthesis translate_on
// P2i Lab (m64x, the Fast core, 2026-12-11): an x87 m64 load issued at its three-word overlay B38
// (decoder.sv instr_x87m64x) reads both double words in its first read (x87_unit direct_wide,
// data_access.sv ucrd_x87w_now) and retires from B39. While its direct read waits, only the
// execution stalls (stall_x87_direct is not in microcode_rom_base_ce): in the first cycle the ROM
// already moves B39 into execution, so the first word that executes is B39, or B38 when it was
// held (stall_mem in that cycle, or x87_unit store_hold for a load under umx). When the low double
// word came alone (a miss, a misaligned operand, a high dword in the next page: x87_unit
// m64x_split), that first executing word redirects to 9F8 (IND += 4) of the overlay 9F6, whose 9F9
// reads the high dword and 9FA retires: m64x_kill voids B39's RNI there (B38 has none), and the
// next word (B39 again, or B39 after B38) is the jump's delay slot, where its RNI does not act: the
// same words and cycles as the overlay 9F6 (9F7, 9F7, 9F8...). A fallback (no direct path, or the
// umx withdrawal) redirects from the same first word to 4DB (recipe_fallback_taken), its RNI
// voided the same way; the split needs the direct path (x87_unit direct_active), so the two never
// coincide. Checked below: a kill with no redirect, both redirects at once, and a split still
// waiting once the first word has executed. +p2i_m64x_nokill (simulation, a broken version for the
// check p2i_m64x): no RNI voided, as in the first m64x build (a split from B39 lost the load).
reg  x87m64x_r;
always_ff @(posedge clk) begin
    if (!reset_n)
        x87m64x_r <= 1'b0;
    else if (i_issue)
        x87m64x_r <= (issue_entry == UADDR_X87_M64X) || (issue_entry == UADDR_X87_LD10);                // (x80)
end
// P2i Lab (x80, x87_unit.sv): an m80 load that entered at D38 goes B38's way (its first word redirects to D4C, not to 9F8, when the low double word came alone), an m80 store
// that entered at D40 B40's (to D48, not to A03): which it is, for the jump's target only.
reg  x87ld10_r, x87st10_r;
always_ff @(posedge clk) if (i_issue) begin
    x87ld10_r <= (issue_entry == UADDR_X87_LD10);
    x87st10_r <= (issue_entry == UADDR_X87_ST10);
end
reg  m64x_nokill_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_m64x_nokill")) m64x_nokill_sim = 1'b1;
// synthesis translate_on
wire m64x_split_sel   = x87m64x_r && x87_m64x_split;
wire m64x_split_taken = uc_exec && i_first && m64x_split_sel;
wire m64x_kill        = i_first && x87m64x_r && (x87_m64x_split || !x87_direct_taken) && !m64x_nokill_sim;
// synthesis translate_off
reg  m64x_went_r;
always @(posedge clk) begin
    if (!reset_n || i_issue)
        m64x_went_r <= 1'b0;
    else if (m64x_split_taken)
        m64x_went_r <= 1'b1;
    if (reset_n && m64x_split_taken && recipe_fallback_taken)
        $fatal(1, "m64x: the split redirect and a fallback in one cycle");
    if (reset_n && uc_exec && m64x_kill && !m64x_split_taken && !recipe_fallback_taken)
        $fatal(1, "m64x: an RNI voided with no redirect (uc_addr %03x)", uc_addr);
    if (reset_n && uc_exec && !i_first && m64x_split_sel && !m64x_went_r && !m64x_nokill_sim)
        $fatal(1, "m64x: the low double word came alone but no word redirected (uc_addr %03x)", uc_addr);
end
// synthesis translate_on
// P2i Lab (st8, the Fast core, 2026-12-16): an x87 m64 store issued at its four-word overlay B40 (decoder.sv instr_x87st8,
// x87_unit.sv st8). B40's check for writing asks about the page of the low double word and its four bytes. It stands for the
// eight bytes when they are in one page and the segment has room for them (st8_fit, below, registered at the end of B40: the
// operand's linear address and the limit of the word presented then, B40's). Else B41 does nothing but move IND and redirect
// to A03, which checks the high double word and goes on as the overlay A00.
wire st8_split_taken = uc_exec && x87_st8_split;
wire st8_split_ns = x87_st8_split;                        // (seqtgt)
// P2i Lab (wait1, the Fast core, 2026-12-14): WAIT / FWAIT issued at its one-word overlay B32 (decoder.sv
// instr_wait1). B32 retires (6 -> 2 cycles: the 80386's routine 3BD tests CR0 with PTGEN, then BUSY# and
// ERROR# after it, and leaves through a NOP and an RNI word) when, in the cycle before, the x87 was quiet
// (x87_unit umx_free: nothing executing, queued, posted or in transfer, so no exception can come later)
// with no error (ERROR# inactive: no #MF, no freeze), and CR0 raises no #NM (MP and TS not both set);
// without an x87 (x87_off) only the CR0 test. The cycle before B32 is WAIT's issue cycle, beside the RNI
// delay slot of the instruction before: what that instruction gave the x87 up to its RNI word is in the
// quiet of that cycle, and no RNI delay slot of the ROM starts x87 work (one of the 203 has a bus
// operation, 71C's descriptor pointer); while WAIT executes no x87 command can start. Otherwise B32
// falls back: wait1_kill voids its RNI and wait1_fb redirects to 3BD (B33 is that jump's delay slot),
// which runs the routine as before (waits, takes interrupts, raises #NM or #MF, freezes). Checks
// (simulation): WAIT1-CHECK, B32 retires while BUSY# or ERROR# is active or CR0 asks for #NM;
// WAIT1-CHECK-LATE, BUSY# or ERROR# active in the next cycle or ERROR# in the one after (where the 80386
// routine tests them). +p2i_wait1_break (simulation, a broken version for the checks): B32 always
// retires (a pending exception is not reported there, a busy x87 is not waited for).
reg  wait1_r;
reg  wait1_quiet_r;
reg  wait1_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_wait1_break")) wait1_break_sim = 1'b1;
// synthesis translate_on
always_ff @(posedge clk) begin
    if (!reset_n) begin
        wait1_r       <= 1'b0;
        wait1_quiet_r <= 1'b0;
    end else begin
        if (i_issue)
            wait1_r <= (issue_entry == UADDR_WAIT1);
        wait1_quiet_r <= x87_quiet && x87_error_n;
    end
end
wire wait1_go   = (!(CR0[1] && CR0[3]) && (x87_off || wait1_quiet_r)) || wait1_break_sim;
wire wait1_kill = i_first && wait1_r && !wait1_go;
wire wait1_fb   = uc_exec && i_first && wait1_r && !wait1_go;
// synthesis translate_off
integer wait1_n_go = 0, wait1_n_fb = 0, wait1_bad = 0, wait1_late = 0;
reg     wait1_ret1 = 1'b0, wait1_ret2 = 1'b0;
always @(posedge clk) begin
    wait1_ret1 <= reset_n && uc_exec && i_first && wait1_r && wait1_go && !x87_off;
    wait1_ret2 <= reset_n && wait1_ret1;
    if (reset_n && ((wait1_ret1 && (!x87_busy_n || !x87_error_n)) || (wait1_ret2 && !x87_error_n))) begin
        wait1_late = wait1_late + 1;
        if (wait1_late <= 5)
            $display("WAIT1-CHECK-LATE %0d t=%0t: %0d cycle(s) after a B32 retirement BUSY# %0d ERROR# %0d (the 80386 routine would have waited)",
                     wait1_late, $time, wait1_ret1 ? 1 : 2, !x87_busy_n, !x87_error_n);
    end
    if (reset_n && wait1_r && recipe_fallback_taken)
        $fatal(1, "wait1: a recipe fallback while a WAIT is in execution (its target would be 3BD)");
end
always @(posedge clk)
    if (reset_n && uc_exec && i_first && wait1_r) begin
        if (wait1_go) wait1_n_go = wait1_n_go + 1; else wait1_n_fb = wait1_n_fb + 1;
        if (wait1_go && !x87_off && (!x87_busy_n || !x87_error_n || (CR0[1] && CR0[3]))) begin
            wait1_bad = wait1_bad + 1;
            if (wait1_bad <= 5)
                $display("WAIT1-CHECK %0d t=%0t: WAIT retired at B32 with BUSY# %0d ERROR# %0d MP %0d TS %0d",
                         wait1_bad, $time, !x87_busy_n, !x87_error_n, CR0[1], CR0[3]);
        end
    end
final $display("[z486] wait1 coverage: %0d retired at B32, %0d fell back to 3BD, %0d bad, %0d late", wait1_n_go, wait1_n_fb,
               wait1_bad, wait1_late);
// synthesis translate_on
`else
assign x87sl_reg = 1'b0;
assign x87sl_mem = 1'b0;
wire x87rf1_kill = 1'b0;
wire st8_split_taken = 1'b0;
wire st8_split_ns = 1'b0;
wire wait1_r = 1'b0;
wire wait1_kill = 1'b0;
wire wait1_fb = 1'b0;
wire x87m64x_r = 1'b0;
wire x87ld10_r = 1'b0;
wire x87st10_r = 1'b0;
wire m64x_split_sel = 1'b0;
wire m64x_split_taken = 1'b0;
wire m64x_kill = 1'b0;
`endif

// synthesis translate_off
// P2i Lab (cw4): the first word of FLDCW and of the m16 integer forms reads its operand when the instruction goes direct, and only then
localparam [11:0] UADDR_X87_LDCW = 12'hA20, UADDR_X87_M16 = 12'hB50;
always @(posedge clk)
    if (reset_n && uc_exec && ((uc_addr == UADDR_X87_LDCW) || (uc_addr == UADDR_X87_M16)) && (x87_direct_taken != uc_data_busreq))
        $fatal(1, "P2I CW4: the word %03x ran with its read %0d in an instruction that went direct %0d", uc_addr, uc_data_busreq, x87_direct_taken);
`ifdef P2I_CORE_FAST
wire [11:0] p2i_e8 = x87.direct_m80st_sim ? UADDR_X87_ST10 : UADDR_X87_ST8;             // (x80)
// P2i Lab (st4): the words of a short x87 store as x87_unit follows them, and a write that ran without being made
always @(posedge clk)
    if (reset_n) begin
        if (x87.st4_w1_r && !x87.st8_r && uc_active && (uc_addr != UADDR_X87_ST4))
            $fatal(1, "P2I ST4: the first word is %03x", uc_addr);
        if (x87.st4_w2_r && !x87.st8_r && uc_active && (uc_addr != UADDR_X87_ST4 + 12'd1))
            $fatal(1, "P2I ST4: the second word is %03x", uc_addr);
        if (uc_exec && (uc_addr == UADDR_X87_ST4) && !x87.st4_w1_r)
            $fatal(1, "P2I ST4: B34 runs unseen by the x87 unit");
        if (uc_exec && (uc_addr == UADDR_X87_ST4 + 12'd1) && x87_direct_taken && (x87_st4_void || !uc_data_busreq))
            $fatal(1, "P2I ST4: a store retired without its write");
        if (uc_exec && (uc_addr == UADDR_X87_ST4) && x87_direct_taken && (x87_st4_void || !uc_data_busreq))
            $fatal(1, "P2I ST4: a store went on without its check");
        // (st8) the same for an m64 store: B40, B41, B42
        // (x80) and for an m80 store: D40, D41, D42, D43; and the read of an m80 load's last word, D3A
        if ((x87.st4_w1_r && x87.st8_r) ? (uc_active && (uc_addr != p2i_e8)) : (uc_exec && ((uc_addr == UADDR_X87_ST8) || (uc_addr == UADDR_X87_ST10))))
            $fatal(1, "P2I ST8: the first word is %03x, the x87 unit's word %0d%0d%0d", uc_addr, x87.st4_w1_r, x87.st4_w2_r, x87.st8_w3_r);
        if ((x87.st4_w2_r && x87.st8_r) ? (uc_active && (uc_addr != p2i_e8 + 12'd1)) :
                                          (uc_exec && ((uc_addr == UADDR_X87_ST8 + 12'd1) || (uc_addr == UADDR_X87_ST10 + 12'd1))))
            $fatal(1, "P2I ST8: the second word is %03x, the x87 unit's word %0d%0d%0d", uc_addr, x87.st4_w1_r, x87.st4_w2_r, x87.st8_w3_r);
        if (x87.st8_w3_r ? (uc_active && (uc_addr != p2i_e8 + ((x87.direct_m80st_sim && !x87.st10_r && x87.st8_fit_r) ? 12'd3 : 12'd2))) :
                           (uc_exec && ((uc_addr == UADDR_X87_ST8 + 12'd2) || (uc_addr == UADDR_X87_ST10 + 12'd2) || (uc_addr == UADDR_X87_ST10 + 12'd3))))
            $fatal(1, "P2I ST8: the third word is %03x, the x87 unit's word %0d%0d%0d", uc_addr, x87.st4_w1_r, x87.st4_w2_r, x87.st8_w3_r);
        if (uc_exec && (uc_addr == UADDR_X87_LD10 + 12'd2) && ((x87_direct_taken && x87.direct_w3_r) != uc_data_busreq))
            $fatal(1, "P2I X80: the word D3A ran with its read %0d in a load that went direct %0d, its two double words taken %0d", uc_data_busreq, x87_direct_taken, x87.direct_w3_r);
        if (uc_exec && (uc_addr >= UADDR_X87_ST10) && (uc_addr <= UADDR_X87_ST10 + 12'd3) &&
            ((x87_direct_taken && ((uc_addr == UADDR_X87_ST10) || x87.st8_fit_r)) != (uc_data_busreq && !x87_st4_void)) && !x87.x80_break_sim)
            $fatal(1, "P2I X80: the word %03x of an m80 store ran with its bus operation %0d (void %0d): direct %0d, it fits %0d", uc_addr, uc_data_busreq, x87_st4_void,
                   x87_direct_taken, x87.st8_fit_r);
        if (uc_exec && ((uc_addr == UADDR_X87_ST8) || (((uc_addr == UADDR_X87_ST8 + 12'd1) || (uc_addr == UADDR_X87_ST8 + 12'd2)) &&
                                                      x87.st8_fit_r)) && x87_direct_taken && (x87_st4_void || !uc_data_busreq))
            $fatal(1, "P2I ST8: the word %03x ran without its bus operation", uc_addr);
        if (uc_exec && ((uc_addr == UADDR_X87_ST8 + 12'd1) || (uc_addr == UADDR_X87_ST8 + 12'd2)) &&
            !(x87_direct_taken && x87.st8_fit_r) && !x87_st4_void)
            $fatal(1, "P2I ST8: the word %03x of a store that fell back or was split writes", uc_addr);
    end
`endif
// synthesis translate_on

// The sequencer consumes the execution, fault, and instruction-boundary
// commands above and owns the microcode ROM pipeline and address arbitration.
microsequencer microsequencer_inst (
    // Clock and reset
    .clk(clk),
    .reset_n(reset_n),
    // ROM port B (D2): the D2 skeleton's first word, read when the skeleton loads (US5293592 latches 35)
    .pb_load(pb_load),
    .pb_load_entry(pb_load_entry),
    .pb_load_entry_h(pb_load_entry_h),   // P2i Lab (romhalf)
`ifdef P2I_CORE_FAST
    .pb_ce(skl_en[7]),                   // P2i Lab (dtc, skelen)
`else
    .pb_ce(pb_ce),
`endif
    .pb_dtc(dtc_take),
    .pb_kill(boundary_take || interrupt_entry),
    .pb_valid(pb_valid),
    // D2 -> EX issue: the issuing instruction's first word comes from port B (pb_slot)
    .i_issue(iss_uc),                          // P2i Lab (isscopy)
    .pb_slot(pb_slot),
    .issue_entry(issue_entry),
    .d2_kind(d2_kind),
    // ROM port A (EX): the sequencer's address and ROM pipeline
    .rom_base_ce(microcode_rom_base_ce),
    .rom_q_ce(microcode_rom_ce),
    .q_hold(rom_q_hold),
    .seq_advance(seq_advance),
    .uaddr(uaddr),
    .uaddr_next(uaddr_next),
    .uc_addr(uc_addr),
    .uc_addr_mem(uc_addr_mem_r),
    // Execution control (event control and the execution core)
    .q_flush(q_flush_fe),
    .stall(stall),
    .uc_exec(uc_exec),
    .repeat_active(repeat_active),
    .macro_active(uc_active),
    .instr_eip_written(instr_eip_written),
    .any_fault(any_fault),
    .page_fault(page_fault),
    // Micro-branch conditions and redirect sources (protection, recipes, divide, faults, boundaries)
    .conditions(seq_conditions),
    .pe(pe),
    .vm(vm),
    .cpl_nonzero(cpl != 2'b00),
    .prot_redirect_prev(prot_redirect_prev),
    .prot_redirect_valid(prot_redirect_taken),
    .prot_redirect_target(prot_jump_addr),
    .ldf_ret(ldf_ret),
    .ldf_w_ret(ldf_w_ret),
    .ldf_end(ldf_end_r),                                     // P2i Lab (seg1)
    .recipe_redirect_valid(recipe_fallback_taken || m64x_split_taken || st8_split_taken || wait1_fb),     // P2i Lab (m64x, st8, wait1)
    .recipe_redirect_target(m64x_split_sel ? (x87ld10_r ? UADDR_X87_LD10_SPLIT : UADDR_X87_M64_SPLIT) :
                            x87_st8_split ? (x87st10_r ? UADDR_X87_ST10_SPLIT : UADDR_X87_ST8_SPLIT) : wait1_r ? UADDR_WAIT :           // (x80)
                            i_fb_entry_r),                                              // (uctgt)
    .set_rpl_redirect(prot_transition.set_rpl_redirect),
    .div_redirect_valid(div_overflow),
    .div_redirect_target(double_fault_start ? UADDR_DOUBLE_FAULT : UADDR_DIVIDE_ERROR),
    .gate_redirect(gate_detect_now),
    .dbl_redirect(uc_double_now),
    .fmv_enter(fmv_enter),                                   // P2i Lab (fmv)
    .fmv_loop(fmv_loop),
    .fmv_exit(fmv_exit),
    .scd_enter(scd_enter_r),                                 // P2i Lab (scd)
    .scd_word(uc_scd_t),
    .scd_go(scd_go),
    .fst_enter(fst_enter_r),                                 // P2i Lab (fst)
    .fst_word(fst_w0),
    .fst_go(fst_go_r),
    // P2i Lab (seqtgt): the same redirects if the word runs, and what holds it
    .uc_exec_ns(uc_exec_ns),
    .rom_stall(rom_moves_stall),                              // P2i Lab (bndlast)
    .fault_slot(fault_suppress_delay_slot || (rmw_fb_step_r && !rmwfb_brk1_sim)),     // (rmwfb)
    .halted(halted),
    .rr_fallback(rmw_fb_go_r),
    .rr_recipe((i_first && (((i.ucode_action == RECIPE_ACTION_X87_OVERLAY) && !x87_direct_taken) || m64x_split_sel)) || wait1_kill ||
               st8_split_ns),
    .rr_prot(prot_result_now && prot_jump_valid),
    .rr_div(div_overflow_ns),
    .rr_gate(gate_detect_cond),
    .rr_dbl(uc_double_ns),
    .fault_redirect(seq_fault_redirect),
    .boundary_redirect(seq_boundary_redirect),
    .boundary_nost(seq_boundary_nost),
    // End of instruction: RNI, synthetic RNIs and the delay slot
    .jcc_fold_active(jcc_fold_active),
    .branch_ustep_rni(branch_ustep_rni),
    .load_wb_retire(direct_wb_retire),
    .rni_kill(x87rf1_kill || m64x_kill || wait1_kill),       // P2i Lab (m64x, wait1)
    .i_rni(i_rni_raw),
    .i_rni_nk(i_rni_nk_raw),
    .rni_own(i_rni_own),                                     // P2i Lab (rnidk)
    .i_rni_delay(i_rni_delay),
    .i_rni_delay_ea(i_rni_delay_ea),
    .jump_taken_prev(uc_jump_taken_prev),
    .pref_suppress_prev(uc_pref_suppress_prev),
    // Microinstruction to the units (port A's ROM output, predecoded)
    .uc(uc),
    .uc_next(uc_next),
    .uc_next_a(uc_next_a),
    .uc_next_b(uc_next_b),
    .uc_source_shift(uc_source_shift),
    .uc_shift_source_class(uc_shift_source_class),
    .uc_shift_src_oh(uc_shift_src_oh),
    .uc_shift2_source(uc_shift2_source),
    .uc_is_shift2(uc_is_shift2),
    .uc_shift_captured(uc_shift_captured),
    .uc_shift_pre(uc_shift_pre),
    .uc_shift_uc_carry(uc_shift_uc_carry),
    .uc_alu_src_shift(uc_alu_src_shift),
    .uc_shift_alu_oh(uc_shift_alu_oh),
    .uc_aluop_shift(uc_aluop_shift),
    .uc_shift_sigma_sel(uc_shift_sigma_sel),
    .uc_alu_op_sel(uc_alu_op_sel),
    .uc_dly_source(uc_dly_source),
    .uc_mem_ctrl(uc_mem_ctrl),
    .uc_ind_ctrl(uc_ind_ctrl),
    .uc_seg_pre(uc_seg_pre),
    .uc_seg_wc(uc_seg_wc),                     // P2i Lab (segcmd)
    .uc_em_pre(uc_em_pre),                     // P2i Lab (effpre)
    .uc_xd_pre(uc_xd_pre),                     // P2i Lab (xdpre)
    .uc_wr_cr0(uc_wr_cr0),                     // P2i Lab (dlm)
    .uc_alu_src_pre(uc_alu_src_pre),
    .uc_src_pre(uc_src_pre),
    .irf_ix(irf_ix),                           // P2i Lab (irfix)
    .uc_src_ix(uc_src_ix),
    .uc_src_tree(uc_src_tree),
    .uc_alu_ix(uc_alu_ix),                  // P2i Lab (alucpy)
    .uc_alu_tree(uc_alu_tree),
    .uc_wr_sel(uc_wr_sel),
    .uc_wdst(uc_wdst),                         // P2i Lab (segwt, gpdst)
    .uc_xw(uc_xw),                             // P2i Lab (xwpre)
    .uc_eip_w(uc_eip_w),                       // P2i Lab (eipword)
    .uc_ivs(uc_ivs),                           // P2i Lab (ivsrc)
    .uc_fpu_f8(uc_fpu_f8),
    .uc_force_word(uc_force_word),
    .uc_ctl_pref(uc_ctl_pref),
    .uc_ctl_pref_opr(uc_ctl_pref_opr)
);

// synthesis translate_off
always @(posedge clk)
    if (reset_n && pb_slot && i_issue && (issue_entry != i_bus.entry_point))
        $fatal(1, "port-B issue entry %03x differs from the D2 entry %03x",
               issue_entry, i_bus.entry_point);
// synthesis translate_on

// synthesis translate_off
// P2i Lab: check of the real / V86 LDS / LES copies ("P2I LDSLES MISMATCH"): decoder.sv
// instr_lxs_rm and the microcode at UADDR_LDS_RM / UADDR_LES_RM (0BB-0C1 / 0C2-0C8 without the
// selector read's LJMPP word). The copies are exact only where that LJMPP is not taken
// (pe && !vm clear); the 386 entries are exact in every mode (their LJMPP is evaluated live).
//  (entry) every issue: an instruction on a copy is C4 / C5 without 0F, with a memory ModR/M,
//          without LOCK, on its own copy (C5 LDS, C4 LES), with pe && !vm clear, the fast paths
//          on and no +p2i_lxs_off. One-directional: the other way is the coverage count.
//  (mode)  every executed word of the copies: pe && !vm clear; words 0-4 belong to the
//          instruction latched at issue (i; the RNI delay slot may already see its successor).
//  (opr)   word 2 (TMPD <- the offset, the selector read) and word 4 (the RNI word, DS / ES <-
//          the selector) execute with no read in flight: no microcode read token (data_access
//          ucrd_busy) and no paging request (mem_servicing). Word 2 is a bus word, which waits
//          for both; word 4 relies on word 3's DLY (a hit resolving under a plain word is held,
//          not committed).
// Every term is a core register or an issue / execute strobe: i_issue needs pb_valid, which the
// reset clears, and uc_addr resets to 000, so the bench's writes just after the reset release
// cannot reach the check.
logic        p2i_lxs_off_chk = 1'b0;   // +p2i_lxs_off (the decoder reads its own copy)
initial if ($test$plusargs("p2i_lxs_off")) p2i_lxs_off_chk = 1'b1;
wire         p2i_lxs_form = !i_bus.has_0f && ((i_bus.opcode == 8'hC4) || (i_bus.opcode == 8'hC5)) &&
                            (i_bus.modrm[7:6] != 2'b11) && (i_bus.rep_lock != PREFIX_LOCK);
wire         p2i_lxs_new = (i_bus.entry_point == UADDR_LDS_RM) ||
                           (i_bus.entry_point == UADDR_LES_RM);
wire  [11:0] p2i_lxs_own = i_bus.opcode[0] ? UADDR_LDS_RM : UADDR_LES_RM;
wire  [11:0] p2i_lxs_kd = uc_addr - UADDR_LDS_RM;     // word index in the LDS copy (mod 4096)
wire  [11:0] p2i_lxs_ke = uc_addr - UADDR_LES_RM;
wire         p2i_lxs_in_ds = (p2i_lxs_kd < 12'd6);
wire         p2i_lxs_in_es = (p2i_lxs_ke < 12'd6);
wire  [11:0] p2i_lxs_k = p2i_lxs_in_ds ? p2i_lxs_kd : p2i_lxs_ke;
int          p2i_lxs_n_ds = 0;          // coverage: LDS / LES issued on the copies
int          p2i_lxs_n_es = 0;
int          p2i_lxs_n_old = 0;         //   real / V86 C4 / C5 memory forms on the 386 entries
always @(posedge clk) begin
    if (reset_n && i_issue && !q_flush &&
        (^{i_bus.entry_point, i_bus.opcode, i_bus.modrm, i_bus.rep_lock} !== 1'bx)) begin
        if (p2i_lxs_new &&
            (!p2i_lxs_form || (i_bus.entry_point != p2i_lxs_own) || (pe && !vm) ||
             hardwired_off || p2i_lxs_off_chk))
            $fatal(1, "P2I LDSLES MISMATCH (entry): entry %03x op %02x 0f %0d modrm %02x rep_lock %0d (pe %0d vm %0d fast_off %0d lxs_off %0d)",
                   i_bus.entry_point, i_bus.opcode, i_bus.has_0f, i_bus.modrm, i_bus.rep_lock,
                   pe, vm, hardwired_off, p2i_lxs_off_chk);
        if (p2i_lxs_new && i_bus.opcode[0])
            p2i_lxs_n_ds <= p2i_lxs_n_ds + 1;
        else if (p2i_lxs_new)
            p2i_lxs_n_es <= p2i_lxs_n_es + 1;
        else if (p2i_lxs_form && !(pe && !vm) && !hardwired_off)
            p2i_lxs_n_old <= p2i_lxs_n_old + 1;
    end
    if (reset_n && uc_exec && (p2i_lxs_in_ds || p2i_lxs_in_es)) begin
        if ((pe && !vm) ||
            ((p2i_lxs_k <= 12'd4) &&
             (i.has_0f || (i.opcode != (p2i_lxs_in_ds ? 8'hC5 : 8'hC4)))))
            $fatal(1, "P2I LDSLES MISMATCH (mode): word %03x (k %0d) op %02x 0f %0d pe %0d vm %0d",
                   uc_addr, p2i_lxs_k, i.opcode, i.has_0f, pe, vm);
        if (((p2i_lxs_k == 12'd2) || (p2i_lxs_k == 12'd4)) &&
            (data_access_inst.ucrd_busy || mem_servicing))
            $fatal(1, "P2I LDSLES MISMATCH (opr): word %03x runs with a read in flight (ucrd valid %0d held %0d miss %0d, mem_servicing %0d)",
                   uc_addr, data_access_inst.ucrd_valid_r, data_access_inst.ucrd_held_r,
                   data_access_inst.ucrd_miss_busy, mem_servicing);
    end
end
final $display("[z486] LDSLES coverage: LDS %0d, LES %0d on the real / V86 copies; %0d real / V86 C4 / C5 memory forms on the 386 entries with the fast paths on",
               p2i_lxs_n_ds, p2i_lxs_n_es, p2i_lxs_n_old);
// synthesis translate_on

`ifdef P2I_CORE_FAST
// synthesis translate_off
// P2i Lab (sh1c, the Fast core, 2026-12-05): check of the one-word shifts ("P2I SH1C MISMATCH"):
// decoder.sv instr_sh1w enters ROL / ROR / SHL / SHR / SAR of a register by imm8 (C0 / C1) or by
// 1 (D0 / D1) at its SHIFT2 word (0FA / 106) as a one-uStep recipe; sh1c_fw_r marks that word.
//  (entry) every issue: an instruction marked sh1w or entering at 0FA / 106 is such a shift
//          without 0F, REP or LOCK, on its own word (106 by 1, 0FA by imm8), with the recipe of
//          0F9 / 105 as one uStep, the fast paths on and no +p2i_sh1c_off; and every such shift
//          issued with the fast paths on and no +p2i_sh1c_off is marked.
//  (word)  every word executed with sh1c_fw_r is the RNI word 0FA / 106 of the instruction latched
//          at the issue (i), a SHIFT2 word of a one-uStep SHIFT recipe, with the count the decoder
//          gave (imm8[4:0], or 1); and the first word of a marked shift never runs without it.
// shifter.sv checks the state, the barrel input, the result and the flags; data_unit.sv the
// register read. Every term is a core register or an issue / execute strobe (as LDSLES above).
logic        p2i_sh1c_off_chk = 1'b0;  // +p2i_sh1c_off (the decoder reads its own copy)
initial if ($test$plusargs("p2i_sh1c_off")) p2i_sh1c_off_chk = 1'b1;
wire         p2i_sh1c_form = !i_bus.has_0f && (i_bus.opcode[7:5] == 3'b110) &&
                             (i_bus.opcode[3:1] == 3'b000) && (i_bus.modrm[7:6] == 2'b11) &&
                             (i_bus.modrm[5:3] != 3'd2) && (i_bus.modrm[5:3] != 3'd3) &&
                             (i_bus.modrm[5:3] != 3'd6) && (i_bus.rep_lock == PREFIX_NOREPLOCK);
wire  [11:0] p2i_sh1c_own = i_bus.opcode[4] ? 12'h106 : 12'h0FA;
wire         p2i_sh1c_new = (i_bus.entry_point == 12'h0FA) || (i_bus.entry_point == 12'h106);
int          p2i_sh1c_n_imm = 0;       // coverage: one-word shifts issued, by imm8
int          p2i_sh1c_n_one = 0;       //   by 1
int          p2i_sh1c_n_word = 0;      //   their words executed
always @(posedge clk) begin
    if (reset_n && i_issue && !q_flush &&
        (^{i_bus.entry_point, i_bus.opcode, i_bus.modrm, i_bus.rep_lock, i_bus.sh1w} !== 1'bx)) begin
        if ((i_bus.sh1w || p2i_sh1c_new) &&
            (!i_bus.sh1w || !p2i_sh1c_form || (i_bus.entry_point != p2i_sh1c_own) ||
             !i_bus.recipe.hardwired || i_bus.recipe.multi_ustep ||
             (i_bus.recipe.commit_sel != RECIPE_COMMIT_SHIFT) || hardwired_off ||
             p2i_sh1c_off_chk))
            $fatal(1, "P2I SH1C MISMATCH (entry): entry %03x sh1w %0d op %02x 0f %0d modrm %02x rep_lock %0d recipe %04x (fast_off %0d sh1c_off %0d)",
                   i_bus.entry_point, i_bus.sh1w, i_bus.opcode, i_bus.has_0f, i_bus.modrm,
                   i_bus.rep_lock, i_bus.recipe, hardwired_off, p2i_sh1c_off_chk);
        if (p2i_sh1c_form && !i_bus.sh1w && !i_bus.shl1 && !hardwired_off && !p2i_sh1c_off_chk)            // (shl1)
            $fatal(1, "P2I SH1C MISMATCH (entry): op %02x modrm %02x issued on two words (entry %03x) with the fast paths on",
                   i_bus.opcode, i_bus.modrm, i_bus.entry_point);
        // P2I SHL1 (entry): SHL r,1 and RCL r,1 that run as ADD r,r and ADC r,r
        if (i_bus.shl1 && ((i_bus.entry_point != 12'h01D) || i_bus.has_0f || (i_bus.opcode[7:1] != 7'b1101000) || (i_bus.modrm[7:6] != 2'b11) ||
                           ((i_bus.modrm[5:3] != 3'd4) && (i_bus.modrm[5:3] != 3'd2)) || (i_bus.rep_lock != PREFIX_NOREPLOCK) || hardwired_off ||
                           !i_bus.recipe.hardwired || i_bus.recipe.multi_ustep || (i_bus.recipe.commit_sel != RECIPE_COMMIT_ALU) ||
                           (i_bus.recipe.reads_flags != !i_bus.modrm[5]) || (i_bus.decoded_alu_op != (i_bus.modrm[5] ? ALU_ADD : ALU_ADC)) ||
                           (i_bus.src_reg_sel != i_bus.modrm[2:0]) || (i_bus.dst_reg_sel != i_bus.modrm[2:0])))
            $fatal(1, "P2I SHL1 MISMATCH (entry): entry %03x op %02x 0f %0d modrm %02x rep_lock %0d recipe %04x alu %02x registers %0d %0d", i_bus.entry_point,
                   i_bus.opcode, i_bus.has_0f, i_bus.modrm, i_bus.rep_lock, i_bus.recipe, i_bus.decoded_alu_op, i_bus.src_reg_sel, i_bus.dst_reg_sel);
        if (i_bus.sh1w && i_bus.opcode[4])
            p2i_sh1c_n_one <= p2i_sh1c_n_one + 1;
        else if (i_bus.sh1w)
            p2i_sh1c_n_imm <= p2i_sh1c_n_imm + 1;
    end
    if (reset_n && uc_exec && sh1c_fw_r) begin
        if ((uc_addr != (i.opcode[4] ? 12'h106 : 12'h0FA)) || !i.sh1w || !uc_is_shift2 ||
            !recipe_state.hardwired || recipe_state.multi_ustep ||
            (recipe_state.commit_sel != RECIPE_COMMIT_SHIFT) || !recipe_rni ||
            (data_unit_inst.shifter_inst.count_raw_r != (i.opcode[4] ? 5'd1 : i.immediate[4:0])))
            $fatal(1, "P2I SH1C MISMATCH (word): word %03x op %02x sh1w %0d shift2 %0d hardwired %0d multi %0d commit %0d rni %0d count %0d imm %02x",
                   uc_addr, i.opcode, i.sh1w, uc_is_shift2, recipe_state.hardwired,
                   recipe_state.multi_ustep, recipe_state.commit_sel, recipe_rni,
                   data_unit_inst.shifter_inst.count_raw_r, i.immediate[7:0]);
        p2i_sh1c_n_word <= p2i_sh1c_n_word + 1;
    end
    if (reset_n && uc_exec && i_first && !sh1c_fw_r && i.sh1w &&
        ((uc_addr == 12'h0FA) || (uc_addr == 12'h106)))
        $fatal(1, "P2I SH1C MISMATCH (word): word %03x, the first of a one-word shift (op %02x), runs without sh1c_fw_r",
               uc_addr, i.opcode);
end
final $display("[z486] SH1C coverage: one-word shifts issued: %0d by imm8, %0d by 1; %0d of their words executed",
               p2i_sh1c_n_imm, p2i_sh1c_n_one, p2i_sh1c_n_word);
// synthesis translate_on
`endif

// P2i Lab (brt1): the state of a guessed branch (see bt_turn, above)
`ifdef P2I_CORE_FAST
// P2i Lab (rmw1): A GUESS BEHIND A READ-MODIFY-WRITE. The store of one that is a direct load is taken two clocks behind the clock of its operand (its token in EX). A branch that turned the front end in the
// clock between them flushes in the store's own clock if the guess was wrong: to the address behind itself, whose kept line was read a clock before and does not know that store (check "P2I TLINE (d)"). So nothing
// is guessed when the read-modify-write changes the code that follows it: its line against the registered address of the next instruction (dbg_lin_r: its own address or the one behind it) and three lines on.
wire [7:0] rmw1_fd    = rmw_fast_line_r[11:4] - dbg_lin_r[11:4];
wire       rmw1_fnear = vipt_load_ex_r.valid && vipt_load_ex_r.st && (rmw1_fd[7:2] == 6'd0) && (rmw1_break2_sim != 4'd8);
assign bt_rdy  = dtc_hit && dtc_sel;
// Not behind an ALU instruction whose operand comes straight from the memory (CMP, TEST, ADD ... register,[memory]; vipt_alu): its result and its flags are there a clock
// later, the branch waits in D2 for them (d2_alu_slot_ok), so a turn in the clock behind P's issue always came too early: the front end had to start again, six clocks instead
// of two. Found in the exact traces of the games (3DBench's inner loop, a CMP with memory in front of its JNE: +7.9 % clocks). (Such a branch could turn a clock later: BRT1.md.)
assign bt_h    = d2_resident && (i_bus.rel_branch_kind == REL_BRANCH_NONE) && !d2_ret_op && (!i_bus.vipt_alu || (brt1_break_sim == 3'd7)) && !i_bus.vipt_st;                // (rmw1)
assign bt_look = bt_h && !hardwired_off && !ret_open_r;
// (brtw) BEHIND SUCH AN ALU INSTRUCTION THE SAME TURN COMES ONE CLOCK LATER. In the clock behind its issue its load has its data, the branch waits in D2 and looks up its own target as every
// branch does (tl_t_r = T, the lines and the decoded target from their RAMs); it issues in the next clock (d2_alu_slot_ok keeps it out of this one). bt_w: it is a guessed branch (d2_bg, as D1 saw it), so
// it asks the prefetcher for nothing (spec_st, spec_go), and bt_v_r comes if the load has hit: from there all is as behind another instruction, also the look-up of the address behind the branch in the clock
// of the turn. A load that misses: the next clock is an ordinary one, the branch waits and asks as before. +p2i_brtw_off (simulation): never.
assign bt_w    = d2_tl_ask && d2_bg && !bt_v_r && vipt_load_ex_r.valid && vipt_load_ex_r.is_alu && vipt_load_ex_probed_r && !d2_alu_slot_ok &&
                 !EFLAGS[8] && !tf_active_r && !dbg_armed_mode && !brt1_off_sim && !brtw_off_sim && !rmw1_fnear;
wire   bt_wset = bt_w && tlr_go && vipt_ex_hit_side && dcache_vipt_hit_core;
wire   bt_eipw = (uc_dest == DEST_EIP) || (uc_dest == DEST_eIP) || (uc_dest == DEST_IP) || (uc_dest == DEST_USTEP_RPTI_EIP);
// P2i Lab (tim25, timing only, 2026-12-31): the branch's right to its slot in the two parts that hardwired_control.sv keeps (its reason, and what stands in the way, pb_cf_r): bt_v_r is one gate behind three registers.
// Check "P2I TIM25" (simulation): the former register.
wire   bt_set0 = (branch_redirect_ns ? iss_tk : iss_nt) && d1_bg && !d1_bgf && bt_page && bt_look && tlr_go && !bt_eipw &&
                 !EFLAGS[8] && !tf_active_r && !dbg_armed_mode && !brt1_off_sim && !rmw1_fnear;
// synthesis translate_off
wire   bt_set  = bt_set0 && hardwired_control_inst.pbh_ok1;
logic  p2i_btv_old;
always_ff @(posedge clk) begin
    if (!reset_n || flush_hs || ret_early || bt_rp_r || any_fault_issue || any_fault || interrupt_entry) p2i_btv_old <= 1'b0;
    else if (!stall_k)                                                                                   p2i_btv_old <= bt_set || bt_wset;
    if (reset_n && (p2i_btv_old !== bt_v_r)) $fatal(1, "P2I TIM25 MISMATCH: a guessed branch in D2 %b, before %b (%b %b, conflict %b), EIP %08x", bt_v_r, p2i_btv_old, bt_x_r, bt_c_r, pb_cf_r, EIP);
end
// synthesis translate_on
// P2i Lab (rmw1): the store of a read-modify-write that ends in this clock is taken in the next one
wire [7:0] rmw1_jd  = rmw_fast_line_r[11:4] - bt_t[11:4];
wire       rmw1_btn = rmw1_wb && (rmw1_jd[7:1] == 7'd0) && (rmw1_break2_sim != 4'd5);
assign bt_kill = (bt_near && (brt1_break_sim != 3'd2)) || rmw1_btn || pf_spec_global_kill || pf_tl_kill_all || (!i_bus.data32 && (|eip_seq_x[31:16]));
always_ff @(posedge clk) begin
    if (!reset_n || flush_hs || ret_early || bt_rp_r || any_fault_issue || any_fault || interrupt_entry) begin
        bt_x_r <= 1'b0;
        bt_c_r <= 1'b0;
    end else if (!stall_k) begin                                                                         // (tim25)
        bt_x_r <= (bt_set0 && bt_pokx) || bt_wset;
        bt_c_r <= bt_set0 && bt_pokc;
    end
    if (i_issue) bt_i_r <= bt_v_r;
    bt_blk_r <= reset_n && ((bt_turn && ((!i_issue && (brt1_break_sim != 3'd4)) || bt_kill)) || (bt_blk_r && !bt_rp_r));
    bt_rp_r  <= reset_n && bt_blk_r && !bt_rp_r && !stall_k;
end
`else
assign pf_tl_tgt = 8'd0;                               // (rmw2: the Fast core)
assign bt_rdy = 1'b0, bt_h = 1'b0, bt_look = 1'b0, bt_kill = 1'b0, bt_w = 1'b0;
`endif
// synthesis translate_off
`ifdef P2I_CORE_FAST
longint p2i_bt_n [0:6] = '{default: 0};
longint p2i_btw_n = 0, p2i_btw_i = 0;
reg     p2i_btw_r = 1'b0;                     // this turn is one of brtw's
always @(posedge clk) if (reset_n) begin
    if (bt_v_r && (flush_hs || ret_early || flush_wd || branch_redirect_ns))
        $fatal(1, "P2I BRT1 MISMATCH: another flush (%b %b %b %b) in the clock of a guessed turn, EIP %08x", flush_hs, ret_early, flush_wd, branch_redirect_ns, EIP);
    if (bt_turn && i_issue && !bt_kill && (bt_t !== (CS_base + eip_seq)))
        $fatal(1, "P2I BRT1 MISMATCH: the front end turned to %08x, the branch at %08x goes to %08x", bt_t, EIP, CS_base + eip_seq);
    if (bt_turn && i_issue && (i_bus.rel_branch_kind == REL_BRANCH_NONE)) $fatal(1, "P2I BRT1 MISMATCH: a turn without a branch, EIP %08x", EIP);
    if (bt_turn) p2i_bt_n[0] <= p2i_bt_n[0] + 1;
    if (bt_wset && (i_issue || bt_set)) $fatal(1, "P2I BRTW MISMATCH: the branch at %08x issues %b beside the ALU instruction in front of it (another turn %b)", EIP, i_issue, bt_set);
    if (!stall_k) p2i_btw_r <= bt_wset;
    if (bt_turn && p2i_btw_r) begin p2i_btw_n <= p2i_btw_n + 1; if (!i_issue) p2i_btw_i <= p2i_btw_i + 1; end
    if (bt_turn && !i_issue) p2i_bt_n[1] <= p2i_bt_n[1] + 1;
    if (bt_turn && i_issue && bt_kill) p2i_bt_n[2] <= p2i_bt_n[2] + 1;
    if (bt_turn && dtc_take) p2i_bt_n[3] <= p2i_bt_n[3] + 1;
    if (branch_ustep_redirect && bt_i_r) p2i_bt_n[4] <= p2i_bt_n[4] + 1;
    if (i_issue && i_first && bt_i_r) p2i_bt_n[5] <= p2i_bt_n[5] + 1;
    if (branch_ustep_redirect && !bt_i_r) p2i_bt_n[6] <= p2i_bt_n[6] + 1;
end
final if (p2i_bt_n[0] != 0) $display("[z486] brt1 coverage: turns for a guessed branch %0d (it did not issue %0d, killed %0d, the target decoded %0d); wrong guesses %0d; targets issued right behind the branch %0d; other jumps %0d",
    p2i_bt_n[0], p2i_bt_n[1], p2i_bt_n[2], p2i_bt_n[3], p2i_bt_n[4], p2i_bt_n[5], p2i_bt_n[6]);
final if (p2i_btw_n != 0) $display("[z486] brtw coverage: turns a clock later, behind an ALU instruction with a memory operand %0d (the branch did not issue %0d)", p2i_btw_n, p2i_btw_i);
`endif
// synthesis translate_on

// Instruction Signals (latched at i_issue)
always_ff @(posedge clk) begin
    if (!reset_n) begin
        i <= '0;
    end else if (i_issue) begin
        i <= i_bus;
        i.entry_point <= issue_entry;
        i.branch_condition[0] <= i_bus.branch_condition[0] ^ (bt_v_r && (brt1_break_sim != 3'd3));     // (brt1)
    end
    if (interrupt_entry)
        i.rel_branch_kind <= REL_BRANCH_NONE;
end

// P2i Lab (uctgt, timing only, 2026-12-18): the 80386 routine that a recipe falls back to, from the instruction's entry: a table of
// three gates in front of the microcode ROM's address. It is now decoded at the issue, beside the entry itself. Check "P2I UCTGT
// MISMATCH". +p2i_uctgt_break (simulation only, a broken version for it): the next entry's.
logic       uctgt_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_uctgt_break")) uctgt_break_sim = 1'b1;
// synthesis translate_on
always_ff @(posedge clk) begin
    if (!reset_n)
        i_fb_entry_r <= 12'd0;
    else if (i_issue)
        i_fb_entry_r <= recipe_fallback_entry(issue_entry) ^ {11'd0, uctgt_break_sim};
end
// synthesis translate_off
longint p2i_uct_n = 0;
always @(posedge clk) if (reset_n && uc_active && (recipe_fallback_taken || rmw_fallback_delay_r)) begin
    p2i_uct_n <= p2i_uct_n + 1;
    if (i_fb_entry_r !== recipe_fallback_entry(i.entry_point))
        $fatal(1, "P2I UCTGT MISMATCH: a recipe of entry %03x falls back to %03x, by the table %03x", i.entry_point, i_fb_entry_r,
               recipe_fallback_entry(i.entry_point));
end
final $display("[z486] uctgt coverage: clocks in which a recipe falls back %0d", p2i_uct_n);
// "P2I RMWFB": behind a direct RMW's fallback the first word that runs is its routine's first, and it runs once
longint p2i_rfb_n = 0, p2i_rfb_c = 0;
logic   p2i_rfb_v = 1'b0, p2i_rfb_v2 = 1'b0;
always @(posedge clk) begin
    if (!reset_n || q_flush || any_fault || interrupt_entry) begin
        p2i_rfb_v  <= 1'b0;
        p2i_rfb_v2 <= 1'b0;
    end else begin
        if (rmw_fallback_delay_r) p2i_rfb_c <= p2i_rfb_c + 1;
        if (rmw_fallback_delay_r) p2i_rfb_v <= 1'b1;
        else if (p2i_rfb_v && uc_exec) begin
            if (uc_addr !== i_fb_entry_r)
                $fatal(1, "P2I RMWFB: the word %03x runs behind a direct read-modify-write that falls back to %03x", uc_addr, i_fb_entry_r);
            p2i_rfb_v  <= 1'b0;
            p2i_rfb_v2 <= !data_access_inst.rmwfb_off_sim;
            p2i_rfb_n  <= p2i_rfb_n + 1;
        end
        if (p2i_rfb_v2 && uc_exec) begin
            if (uc_addr === i_fb_entry_r)
                $fatal(1, "P2I RMWFB: the word %03x, a routine's first, runs twice behind a direct read-modify-write that fell back", uc_addr);
            p2i_rfb_v2 <= 1'b0;
        end
    end
end
final $display("[z486] rmwfb coverage: direct read-modify-writes that fell back %0d, clocks of their tokens %0d", p2i_rfb_n, p2i_rfb_c);
// synthesis translate_on



//=============================================================================
// Unit 8: Same-cycle architectural commit
//=============================================================================

// EIP destinations use only these four sources in the canonical ROM. Keep the
// full microcode source mux off this architectural write path.
function automatic [31:0] eip_source_mux(input [5:0] source);
    case (source)
        SRC_SIGMA:  eip_source_mux = SIGMA;
        SRC_TMPG:   eip_source_mux = TMPG;
        SRC_TMPeIP: eip_source_mux = TMPeIP;
        SRC_OPR_R:  eip_source_mux = OPR_R;
        default:    eip_source_mux = 32'h0;
    endcase
endfunction
wire [31:0] eip_source_value = eip_source_mux(uc_source_shift);

// synthesis translate_off
always @(posedge clk)
    if (reset_n && uc_exec &&
        (uc_dest == DEST_EIP || uc_dest == DEST_eIP || uc_dest == DEST_IP ||
         uc_dest == DEST_USTEP_RPTI_EIP) &&
        (eip_source_value !== alu_result))
        $fatal(1, "EIP SOURCE MUX MISMATCH: uc_addr=%03x src=%02x narrow=%08x alu=%08x",
               uc_addr, uc_source, eip_source_value, alu_result);
// synthesis translate_on

// P2i Lab (istart, timing only, 2026-12-20): the start address is used at an issue only, and nothing issues in a stall: whether the control
// transfer's final word runs is told without the stall (uc_exec_ns), which stood in front of the start's 32 bits, of the code limit's compare
// and of the return address. Check "P2I ISTART" (simulation). +p2i_istart_break (simulation only, a broken version for it): the start
// is always the EIP register's.
logic       istart_break_sim = 1'b0;
// (tim25, 2026-12-31: by the word's own RNI. The end of an instruction, recipe_rni, may come from elsewhere too: an x87 word that is void, a folded Jcc, a branch's own step, a load's retire word; none of these writes EIP.)
wire        issue_eip_word = uc_exec_ns && recipe_state.hardwired && uc_active && i_rni_own && uc_eip_w && !istart_break_sim;           // (eipword: uc_dest == DEST_eIP)
// synthesis translate_off
initial if ($test$plusargs("p2i_istart_break")) istart_break_sim = 1'b1;
longint p2i_ist_n = 0;
always @(posedge clk)
    if (reset_n && i_issue) begin
        if (uc_exec && recipe_rni && (uc_dest == DEST_eIP)) p2i_ist_n <= p2i_ist_n + 1;
        if (issue_eip_word !== (uc_exec && recipe_rni && (uc_dest == DEST_eIP)))
            $fatal(1, "P2I ISTART MISMATCH: an issue beside word %03x, which writes EIP %b (it runs %b)", uc_addr, issue_eip_word, uc_exec);
    end
final $display("[z486] istart coverage: issues beside a control transfer's final word %0d", p2i_ist_n);
// synthesis translate_on
assign issue_start = issue_eip_word
                   ? (is_dword ? eip_source_value : {16'h0, eip_source_value[15:0]})
                   : EIP;
// P2i Lab: the relative target from the same start; the sum from the EIP register is the
// speculative line's (spec_target_sum), the other is formed beside it and selected here.
wire        issue_on_eip_word = issue_eip_word;                          // (istart)
// P2i Lab (tgtsum, space only, 2026-12-23): ... until now: four rows of adders and a select for what is one sum of three numbers behind
// issue_start's own choice. Check "P2I TGTSUM" (simulation) against the former form at every issue. +p2i_tgtsum_break (simulation only, a
// broken version for it): from the EIP register.
logic tgtsum_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_tgtsum_break")) tgtsum_break_sim = 1'b1;
// synthesis translate_on
wire [31:0] issue_target_sum = (tgtsum_break_sim ? EIP : issue_start) + {27'd0, i_bus.length} + (spec_disp & {32{!bt_v_r}});
// synthesis translate_off
wire [31:0] issue_eip_word_start = is_dword ? eip_source_value : {16'h0, eip_source_value[15:0]};
wire [31:0] issue_target_sum_b = issue_eip_word_start + ({27'd0, i_bus.length} + spec_disp);
wire [31:0] p2i_tgs_old = issue_on_eip_word ? issue_target_sum_b : spec_target_sum;
longint     p2i_tgs_n = 0;
always @(posedge clk) if (reset_n && i_issue) begin
    if ((i_bus.rel_branch_kind != REL_BRANCH_NONE) && issue_on_eip_word) p2i_tgs_n <= p2i_tgs_n + 1;
    if (issue_target_sum !== (bt_v_r ? issue_start + {27'd0, i_bus.length} : p2i_tgs_old))
        $fatal(1, "P2I TGTSUM MISMATCH: target %08x, before %08x (start %08x length %0d displacement %08x)", issue_target_sum, p2i_tgs_old,
               issue_start, i_bus.length, spec_disp);
end
final $display("[z486] tgtsum coverage: relative branches issued beside a control transfer's final word %0d", p2i_tgs_n);
// synthesis translate_on
assign issue_target_eip = (i_bus.data32 || bt_v_r) ? issue_target_sum : {16'h0, issue_target_sum[15:0]};

// EIP (Instruction Pointer)
// P2i Lab (eiplast, timing only, 2026-12-23): THE ISSUE IN THE LAST GATE OF EIP. In order of priority EIP takes a taken branch's target, a
// return's, the next instruction's start at an issue, or what a word writes. The issue is the latest signal of the clock (the answers of the
// x87 unit, of the interrupts and of the address split end in it) and stood three gates in front of the register: the slowest path of one
// compile. The two values (eip_seq at an issue, eip_oth otherwise) are now made side by side. An issue means that nothing stalls, so beside it
// a branch jumps exactly when it would if nothing stalled (branch_redirect_ns). Check "P2I EIPLAST" (simulation): the former choice in
// every clock. +p2i_eiplast_break=N (simulation only, broken versions for it): 1, a halted processor goes on; 2, a word's write is lost.
logic [1:0] eiplast_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_eiplast_break=%d", eiplast_break_sim)) eiplast_break_sim = 2'd0;
// synthesis translate_on
// An issue can land on a control transfer's final word (issue_start is the target).
// P2i Lab: the sequential EIP keeps its carry out of bit 15 in a 16-bit code segment;
// the instruction that starts beyond the limit raises #GP at its issue.
// (brt1) behind a guessed branch EIP is the target; ea_reg takes the address behind the branch (issue_target_sum)
wire [31:0] bt_dsp = {i_bus.data32 ? d2_brd[31:16] : {16{d2_brd[15]}}, d2_brd[15:0]} & {32{bt_v_r}};
`Z486_KEEP_NODE wire [31:0] eip_seq_x = issue_start + {27'b0, i_bus.length} + bt_dsp;
wire [31:0] eip_seq = {eip_seq_x[31:16] & {16{!(bt_v_r && !i_bus.data32) || (brt1_break_sim == 3'd5)}}, eip_seq_x[15:0]};
// Microcode destination write to EIP. DEST_EIP: P2i Lab (eipw, 2026-12-22): an instruction's start (TMPeIP) is whole: a 16-bit code
// segment may go on above 64 KB. DEST_IP: always 16-bit.
wire        eip_uc_we   = ((uc_dest == DEST_EIP) || (uc_dest == DEST_eIP) || (uc_dest == DEST_IP) || (uc_dest == DEST_USTEP_RPTI_EIP)) &&
                          (eiplast_break_sim != 2'd2);
wire        eip_uc_full = ((uc_dest == DEST_EIP) || (uc_dest == DEST_USTEP_RPTI_EIP)) ? (D || ((uc_source == SRC_TMPeIP) && !evfix_off_sim[8]))
                                                                                      : ((uc_dest == DEST_eIP) && is_dword);
wire [31:0] eip_uc_val  = {eip_source_value[31:16] & {16{eip_uc_full}}, eip_source_value[15:0]};
`Z486_KEEP_NODE wire [31:0] eip_oth = branch_ustep_redirect ? ea_reg : ret_wb ? vipt_load_wb_target_r : (uc_exec && eip_uc_we) ? eip_uc_val : EIP;
wire        eip_seq_no  = branch_redirect_ns || ret_wb || (halted && (eiplast_break_sim != 2'd1));
wire [31:0] eip_next    = (iss_ret && !eip_seq_no) ? eip_seq : eip_oth;                  // (isscopy)
always_ff @(posedge clk) begin
    if (!reset_n)
        EIP <= 32'h0000FFF0;  // 386 reset vector offset
    else
        EIP <= eip_next;
end
// synthesis translate_off
longint p2i_epl_n = 0, p2i_epl_x = 0;
wire [31:0] p2i_eip_old = branch_ustep_redirect ? ea_reg : ret_wb ? vipt_load_wb_target_r :
                          (i_issue && !halted) ? (bt_v_r ? eip_seq : issue_start + {27'b0, i_bus.length}) :
                          !(uc_exec && ((uc_dest == DEST_EIP) || (uc_dest == DEST_eIP) || (uc_dest == DEST_IP) || (uc_dest == DEST_USTEP_RPTI_EIP))) ? EIP :
                          (((uc_dest == DEST_EIP) || (uc_dest == DEST_USTEP_RPTI_EIP)) ? (D || ((uc_source == SRC_TMPeIP) && !evfix_off_sim[8]))
                                                                                       : ((uc_dest == DEST_eIP) && is_dword)) ? eip_source_value :
                          {16'h0, eip_source_value[15:0]};
always @(posedge clk) if (reset_n) begin
    if (eip_next !== p2i_eip_old)
        $fatal(1, "P2I EIPLAST MISMATCH: EIP takes %08x, before %08x (issue %b branch %b return %b halted %b, word %03x)", eip_next, p2i_eip_old,
               i_issue, branch_ustep_redirect, ret_wb, halted, uc_addr);
    if (i_issue) p2i_epl_n <= p2i_epl_n + 1;
    if (i_issue && eip_seq_no) p2i_epl_x <= p2i_epl_x + 1;
end
final $display("[z486] eiplast coverage: issues %0d, beside a jump, a return or a halt %0d", p2i_epl_n, p2i_epl_x);
// synthesis translate_on

// synthesis translate_off
// P2i Lab: check of callm (CALL [m] / JMP [m] restart the prefetch at CS:OPR_R, bus code
// PREF_OPR, where base7 wrote IND <- OPR_R and flushed at CS:IND), "P2I CALLM MISMATCH". Every
// edge with reset_n high; the state below is cleared by reset, and the bench's register writes
// just after reset touch none of uc, the predecode registers, OPR_R or this state:
// (1) the registered predecodes equal the executing word's bus field (they load together, on
//     rom_q_ce; checked when the word executes, so no ROM-register power-up value matters);
// (2) an executing PREF_OPR word (not in a suppressed slot, no early redirect owned) flushes,
//     no other flush source is active, the flush address is CS_base + OPR_R masked to the
//     operand size (what DESCOD <- OPR_R, INDOP_SRC, and a PREF at CS:IND gave), and the read
//     that wrote OPR_R is over (q_flush would cancel a pending one);
// (3) the instruction's next eIP word writes EIP = that offset (the prefetch restarts where
//     EIP goes) before any issue; a fault or an interrupt entry drops the expectation.
// Counters, printed by a final block where the bench's main calls final(): microcode PREF and
// PREF_OPR flushes, and how many of each queued behind an in-flight sequential fetch
// (pf_redirect_queued on the next edge: the exposure of the study's cj-6).
logic        p2i_callm_pend;
logic [31:0] p2i_callm_ofs;
logic [1:0]  p2i_callm_kind;                 // the last edge's microcode flush: 1 PREF, 2 PREF_OPR
longint      p2i_callm_n_pref = 0;
longint      p2i_callm_q_pref = 0;
longint      p2i_callm_n_opr = 0;
longint      p2i_callm_q_opr = 0;
wire         p2i_callm_bus_opr  = (uc[5:0] == BUSOP_PREF_OPR);
wire         p2i_callm_bus_pref = (uc[5:0] == BUSOP_PREF);
wire         p2i_callm_uflush   = uc_exec && uc_ctl_pref && !uc_pref_suppress_prev &&
                                  !early_redirected;
wire         p2i_callm_opr_exec = uc_exec && p2i_callm_bus_opr && !uc_pref_suppress_prev &&
                                  !early_redirected;
wire [31:0]  p2i_callm_ref_ofs  = is_dword ? OPR_R : {16'h0, OPR_R[15:0]};
wire [31:0]  p2i_callm_eip_new  = is_dword ? eip_source_value : {16'h0, eip_source_value[15:0]};
always @(posedge clk) begin
    if (!reset_n) begin
        p2i_callm_pend <= 1'b0;
        p2i_callm_ofs <= 32'd0;
        p2i_callm_kind <= 2'd0;
    end else begin
        if (uc_exec && !$isunknown(uc[5:0]) &&
            ((uc_ctl_pref_opr !== p2i_callm_bus_opr) ||
             (uc_ctl_pref !== (p2i_callm_bus_pref || p2i_callm_bus_opr))))
            $fatal(1, "P2I CALLM MISMATCH: predecode pref %b pref_opr %b, bus field %02x (uc_addr %03x)",
                   uc_ctl_pref, uc_ctl_pref_opr, uc[5:0], uc_addr);
        if (p2i_callm_opr_exec) begin
            if (!q_flush)
                $fatal(1, "P2I CALLM MISMATCH: a PREF_OPR word executed without a flush (uc_addr %03x)",
                       uc_addr);
            if (branch_ustep_redirect || ret_redirect || early_call_redirect ||
                pe_mode_toggle_now || dbg_mode_flush)
                $fatal(1, "P2I CALLM MISMATCH: another flush source beside PREF_OPR (branch %b ret %b call %b pe %b dr7 %b)",
                       branch_ustep_redirect, ret_redirect, early_call_redirect,
                       pe_mode_toggle_now, dbg_mode_flush);
            if (pf_flush_addr !== (CS_base + p2i_callm_ref_ofs))
                $fatal(1, "P2I CALLM MISMATCH: flush address %08x, CS:OPR_R %08x (CS base %08x OPR_R %08x dword %b uc_addr %03x)",
                       pf_flush_addr, CS_base + p2i_callm_ref_ofs, CS_base, OPR_R, is_dword,
                       uc_addr);
            if (data_access_inst.ucrd_valid_r || data_access_inst.ucrd_held_r ||
                data_access_inst.ucrd_fill_wait_r || ucrd_slow_req_r || ucrd_slow_wait_r)
                $fatal(1, "P2I CALLM MISMATCH: PREF_OPR while a microcode read is pending (token %b held %b fill %b slow %b/%b, uc_addr %03x)",
                       data_access_inst.ucrd_valid_r, data_access_inst.ucrd_held_r,
                       data_access_inst.ucrd_fill_wait_r, ucrd_slow_req_r, ucrd_slow_wait_r,
                       uc_addr);
        end
        if (any_fault || interrupt_entry) begin
            p2i_callm_pend <= 1'b0;
        end else if (p2i_callm_opr_exec) begin
            if (p2i_callm_pend)
                $fatal(1, "P2I CALLM MISMATCH: a second PREF_OPR before the eIP word (uc_addr %03x)",
                       uc_addr);
            p2i_callm_pend <= 1'b1;
            p2i_callm_ofs <= p2i_callm_ref_ofs;
        end else if (p2i_callm_pend && uc_exec && (uc_dest == DEST_eIP)) begin
            if (p2i_callm_eip_new !== p2i_callm_ofs)
                $fatal(1, "P2I CALLM MISMATCH: the eIP word writes %08x, the prefetch restarted at offset %08x (uc_addr %03x)",
                       p2i_callm_eip_new, p2i_callm_ofs, uc_addr);
            p2i_callm_pend <= 1'b0;
        end else if (p2i_callm_pend && i_issue) begin
            $fatal(1, "P2I CALLM MISMATCH: an issue before the eIP word of a PREF_OPR instruction (EIP %08x)",
                   EIP);
        end
        if (p2i_callm_kind == 2'd1) begin
            p2i_callm_n_pref <= p2i_callm_n_pref + 1;
            if (pf_redirect_queued)
                p2i_callm_q_pref <= p2i_callm_q_pref + 1;
        end else if (p2i_callm_kind == 2'd2) begin
            p2i_callm_n_opr <= p2i_callm_n_opr + 1;
            if (pf_redirect_queued)
                p2i_callm_q_opr <= p2i_callm_q_opr + 1;
        end
        p2i_callm_kind <= !(q_flush && p2i_callm_uflush) ? 2'd0 :
                          p2i_callm_bus_opr ? 2'd2 : 2'd1;
    end
end
final $display("[z486] callm: microcode PREF flushes %0d (%0d queued behind a fetch), PREF_OPR flushes %0d (%0d queued)",
               p2i_callm_n_pref, p2i_callm_q_pref, p2i_callm_n_opr, p2i_callm_q_opr);
// synthesis translate_on

// op_size (Operand Size) and srcreg_size
// srcreg_size differs from op_size for MOVZX/MOVSX (source smaller than dest)
// P2i Lab (opsz, timing, 2026-12-16): the width copies of the data unit, the shifter, the source
// muxes and is_dword stand by their readers, far from the logic they shared, and the issue (i_issue,
// the latest signal here: it waits for the segment check) came two LUTs and that route before them.
// The value without an issue is worked out apart (opsz_exec, ssz_exec) and each copy has its own last
// LUT, which the issue enters directly (opsz_*_d). Same values in the same cycles: the former block is
// kept below as the reference ("P2I OPSZ MISMATCH").
// +p2i_opsz_break=N (simulation only, broken versions for that check): 1, is_dword's copy misses the
// issue; 2, the shifter's copy misses a BITS operation.
logic [1:0] opsz_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_opsz_break=%d", opsz_break_sim)) opsz_break_sim = 2'd0;
// synthesis translate_on
// what a width register takes from the microcode word: BITS8 / BITS16 / BITS32, BITSDE (back to the
// decoded width), or the skipped tail of a descriptor load, which contains BITSDE (5D7) or, for a
// gate's target, BITS32 (5DE) or BITS16 (5DF) as JMISC2 chooses at 5DC
wire       opsz_gate   = ldf_wslot_r && ldf_w_gate_r;                                   // (opslast: if the word runs, as below)
wire       opsz_tail   = ldf_slot_r || ldf_wslot_r;
wire       opsz_const  = opsz_gate || (!opsz_tail && ((uc_aluop == ALUJMP_BITS8) ||
                         (uc_aluop == ALUJMP_BITS16) || (uc_aluop == ALUJMP_BITS32)));
wire [1:0] opsz_constv = opsz_gate ? (misc2_flag ? 2'd1 : 2'd2) :
                         (uc_aluop == ALUJMP_BITS8) ? 2'd0 : (uc_aluop == ALUJMP_BITS16) ? 2'd1 : 2'd2;
wire       opsz_decode = !opsz_gate && (opsz_tail || (uc_aluop == ALUJMP_BITSDE));
// P2i Lab (opslast, timing only, 2026-12-17): nothing issues and no word runs in a clock that stalls, so the registers hold then:
// their values are chosen as if nothing stalled (opsz_iss, uc_exec_ns) and the stall, the latest signal, is their enable alone.
// Check: P2I OPSZ (below). +p2i_opslast_break (simulation only, a broken version for it): the stall is not seen.
logic opslast_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_opslast_break")) opslast_break_sim = 1'b1;
// synthesis translate_on
wire opsz_iss = !any_fault_issue && iss_py && !halted;                                                     // (ishit, hubs)
wire                 opsz_ce  = !stall_k || opslast_break_sim;
`Z486_KEEP_NODE wire [1:0] opsz_exec = !uc_exec_ns ? op_size : opsz_const ? opsz_constv :
                                       opsz_decode ? op_size_src_decode : op_size;
`Z486_KEEP_NODE wire [1:0] ssz_exec  = !uc_exec_ns ? srcreg_size : opsz_const ? opsz_constv :
                                       opsz_decode ? srcreg_size_src_decode : srcreg_size;
// P2i Lab (opszk, timing only, 2026-12-23): kept nodes, and one more for op_size itself: Quartus had made one gate of the equal ones,
// beside the shifter's copy, and the issue went there and back to op_size, five nanoseconds of wire.
`Z486_KEEP_NODE wire [1:0] opsz_op_d  = opsz_iss ? i_bus.operand_size : opsz_exec;
`Z486_KEEP_NODE wire [1:0] opsz_src_d = opsz_iss ? i_bus.operand_size : opsz_exec;
`Z486_KEEP_NODE wire [1:0] opsz_du_d  = opsz_iss ? i_bus.operand_size : opsz_exec;
`Z486_KEEP_NODE wire [1:0] opsz_sh_d  = opsz_iss ? i_bus.operand_size : (opsz_break_sim == 2'd2) ? op_size : opsz_exec;
`Z486_KEEP_NODE wire [1:0] opsz_rd_d  = opsz_iss ? i_bus.operand_size : opsz_exec;
`Z486_KEEP_NODE wire [1:0] opsz_dw_d  = (opsz_iss && (opsz_break_sim != 2'd1)) ? i_bus.operand_size : opsz_exec;
// P2i Lab (ssztwo, timing only, 2026-12-23): the source's size the same way: its two registers stand far apart and had one gate between them.
`Z486_KEEP_NODE wire [1:0] ssz_op_d   = opsz_iss ? i_bus.source_size  : ssz_exec;
`Z486_KEEP_NODE wire [1:0] ssz_src_d  = opsz_iss ? i_bus.source_size  : ssz_exec;
always_ff @(posedge clk) begin
    if (!reset_n) begin
        op_size <= 2'd1;  // Default to word size (16-bit real mode)
        srcreg_size <= 2'd1;
        op_size_src <= 2'd1;
        op_size_du <= 2'd1;
        op_size_sh <= 2'd1;                 // P2i Lab: op_size_du's copies
        op_size_sc <= 2'd1;
        op_size_rd <= 2'd1;
        op_size_dw <= 2'd1;
        srcreg_size_src <= 2'd1;
    end else if (opsz_ce) begin                                    // (opslast)
        op_size <= opsz_op_d;               // (opszk)
        srcreg_size <= ssz_op_d;            // (ssztwo)
        op_size_src <= opsz_src_d;
        op_size_du <= opsz_du_d;
        op_size_sh <= opsz_sh_d;            // P2i Lab: op_size_du's copies
        op_size_sc <= opsz_sh_d;            // (shpre)
        op_size_rd <= opsz_rd_d;
        op_size_dw <= opsz_dw_d;
        srcreg_size_src <= ssz_src_d;
        if (opsz_iss) begin
            // Instruction start: widths have already been resolved in D1.
            op_size_decode <= i_bus.operand_size;
            op_size_src_decode <= i_bus.operand_size;
            srcreg_size_decode <= i_bus.source_size;
            srcreg_size_src_decode <= i_bus.source_size;
        end
    end
end

// synthesis translate_off
// P2i Lab: OPSZ check: the former block, one register for the five copies of op_size and one for the
// two of srcreg_size, followed and compared on every cycle from the first issue after a reset on (or
// after a restored simulation state, which does not hold these two).
logic [1:0] p2i_opsz_ref, p2i_ssz_ref, p2i_opsz_dref, p2i_ssz_dref;
logic       p2i_opsz_on = 1'b0;
longint     p2i_opsz_n = 0;             // BITS operations and descriptor tails that changed a width
always @(posedge clk) begin
    if (!reset_n) begin
        p2i_opsz_on <= 1'b0;
    end else if (i_issue && !halted) begin
        p2i_opsz_on <= 1'b1;
        p2i_opsz_ref <= i_bus.operand_size;
        p2i_ssz_ref <= i_bus.source_size;
        p2i_opsz_dref <= i_bus.operand_size;
        p2i_ssz_dref <= i_bus.source_size;
    end else if (uc_exec) begin
        case (uc_aluop)
            ALUJMP_BITS8:  begin p2i_opsz_ref <= 2'd0; p2i_ssz_ref <= 2'd0; end
            ALUJMP_BITS16: begin p2i_opsz_ref <= 2'd1; p2i_ssz_ref <= 2'd1; end
            ALUJMP_BITS32: begin p2i_opsz_ref <= 2'd2; p2i_ssz_ref <= 2'd2; end
            ALUJMP_BITSDE: begin p2i_opsz_ref <= p2i_opsz_dref; p2i_ssz_ref <= p2i_ssz_dref; end
            default: ;
        endcase
        if (ldf_w_commit && ldf_w_gate_r) begin
            p2i_opsz_ref <= misc2_flag ? 2'd1 : 2'd2;
            p2i_ssz_ref <= misc2_flag ? 2'd1 : 2'd2;
        end else if (ldf_tail) begin
            p2i_opsz_ref <= p2i_opsz_dref;
            p2i_ssz_ref <= p2i_ssz_dref;
        end
        if ((opsz_exec != op_size) && !stall_k)
            p2i_opsz_n <= p2i_opsz_n + 1;
    end
    if (p2i_opsz_on && reset_n &&
        ((op_size !== p2i_opsz_ref) || (op_size_src !== p2i_opsz_ref) || (op_size_du !== p2i_opsz_ref) ||
         (op_size_sh !== p2i_opsz_ref) || (op_size_rd !== p2i_opsz_ref) || (op_size_dw !== p2i_opsz_ref) ||
         (srcreg_size !== p2i_ssz_ref) || (srcreg_size_src !== p2i_ssz_ref)))
        $fatal(1, "P2I OPSZ MISMATCH: op_size %0d src %0d du %0d sh %0d rd %0d dw %0d, former %0d; srcreg_size %0d src %0d, former %0d",
               op_size, op_size_src, op_size_du, op_size_sh, op_size_rd, op_size_dw, p2i_opsz_ref,
               srcreg_size, srcreg_size_src, p2i_ssz_ref);
end
final $display("[z486] opsz coverage: widths changed by a microcode word %0d", p2i_opsz_n);
// synthesis translate_on

// synthesis translate_off
// P2i Lab: op_size_sh and op_size_rd are written above in the same branches and with the same
// right-hand sides as op_size_du, so they equal it on every cycle. Checked on every cycle from
// the second edge after a reset on (nothing outside this block writes op_size*: no testbench,
// harness or snapshot names them) ("P2I OPSH MISMATCH").
logic       p2i_opsh_rst = 1'b0;    // a reset edge has been seen
logic [1:0] p2i_opsh_n = 2'd0;      // edges since the reset release, saturating at 2
always @(posedge clk) begin
    if (!reset_n) begin
        p2i_opsh_rst <= 1'b1;
        p2i_opsh_n <= 2'd0;
    end else if (p2i_opsh_n != 2'd2)
        p2i_opsh_n <= p2i_opsh_n + 2'd1;
    if (reset_n && p2i_opsh_rst && (p2i_opsh_n != 2'd0) &&
        ((op_size_sh !== op_size_du) || (op_size_rd !== op_size_du)))
        $fatal(1, "P2I OPSH MISMATCH: op_size_du=%0d op_size_sh=%0d op_size_rd=%0d (issue=%0d exec=%0d aluop=%02x)",
               op_size_du, op_size_sh, op_size_rd, i_issue, uc_exec, uc_aluop);
end
// synthesis translate_on

// synthesis translate_off
// P2I UCFLG (2026-12-17): an instruction whose first word tests the microcode's flags (SALC 0E1, INTO 827) sees EFLAGS. The
// words whose own additions end in the clock of the next instruction's issue are listed at the end.
reg [11:0] p2i_ucf_pc_r = 12'd0;
reg [11:0] p2i_ucf_list [0:31];
int p2i_ucf_n = 0, p2i_ucf_k = 0, p2i_ucf_t = 0;
reg p2i_ucf_new;
always @(posedge clk) begin
    if (uc_exec) p2i_ucf_pc_r <= uc_addr;
    if (reset_n && i_issue && data_unit_inst.flag2_ucflags_p && !data_unit_inst.flag2_eflags_p) begin
        p2i_ucf_n <= p2i_ucf_n + 1;
        p2i_ucf_new = 1'b1;
        for (int k = 0; k < p2i_ucf_k; k = k + 1)
            if (p2i_ucf_list[k] == p2i_ucf_pc_r) p2i_ucf_new = 1'b0;
        if (p2i_ucf_new && (p2i_ucf_k < 32)) begin
            p2i_ucf_list[p2i_ucf_k] = p2i_ucf_pc_r;
            p2i_ucf_k = p2i_ucf_k + 1;
        end
    end
    if (reset_n && uc_exec && i_first &&
        ((uc_aluop == ALUJMP_JNC) || (uc_aluop == ALUJMP_JNO) || (uc_aluop == ALUJMP_JG))) begin
        p2i_ucf_t <= p2i_ucf_t + 1;
        if ({uc_flags[11], uc_flags[7:6], uc_flags[0]} !== {eflags_fwd[11], eflags_fwd[7:6], eflags_fwd[0]})
            $fatal(1, "P2I UCFLG: the word %03x tests OF SF ZF CF %b, EFLAGS have %b (EIP %08x)", uc_addr,
                   {uc_flags[11], uc_flags[7:6], uc_flags[0]}, {eflags_fwd[11], eflags_fwd[7:6], eflags_fwd[0]}, EIP);
    end
end
final begin
    $display("[z486] ucflg coverage: first words that test the microcode's flags %0d; issues in the clock of a word's own flags %0d, behind %0d words",
             p2i_ucf_t, p2i_ucf_n, p2i_ucf_k);
    for (int k = 0; k < p2i_ucf_k; k = k + 1) $display("[z486] ucflg coverage word %03x", p2i_ucf_list[k]);
end
// synthesis translate_on
// synthesis translate_off
// P2I DRLATE (drlate, above): the former debug registers beside the present ones; nobody reads one while its value is on its way
reg [31:0] p2i_dr6 = 32'd0, p2i_dr7 = 32'd0, p2i_dr03 [0:3] = '{default: 0};
integer p2i_drl_n [0:2] = '{default: 0};
initial if (!$value$plusargs("p2i_drlate_break=%d", drlate_break_sim)) drlate_break_sim = 2'd0;
always @(posedge clk) begin
    if (!reset_n) begin
        p2i_dr6 <= evfix_off_sim[7] ? 32'd0 : 32'hFFFF_0FF0;
        p2i_dr7 <= 32'd0;
        for (int k = 0; k < 4; k = k + 1) p2i_dr03[k] <= 32'd0;
    end else begin
        if (uc_exec && (uc_dest == DEST_DR6)) p2i_dr6 <= evfix_off_sim[7] ? ((uc_source == SRC_IRF2) ? IND : dest_value)
                                                       : ((((uc_source == SRC_IRF2) ? IND : dest_value) & 32'h0000_E00F) | 32'hFFFF_0FF0);
        if (uc_exec && (uc_dest == DEST_DR7)) p2i_dr7 <= ((uc_source == SRC_IRF2) ? IND : dest_value) & (dr7ice_off_sim ? 32'hFFFF_FFFF : 32'hFFFF_EFFF);   // (dr7ice)
        if (uc_exec && (uc_dest == DEST_IRF) && irf_is_dr && !COUNTR[2] && (uc_buscode == BUSOP_SBAS))
            p2i_dr03[COUNTR[1:0]] <= (uc_source == SRC_IRF2) ? IND : dest_value;
        if (dbg_dr6_set != 4'h0) p2i_dr6[3:0] <= p2i_dr6[3:0] | dbg_dr6_set;
        if (xl_undo_r) p2i_dr6[3:0] <= dr6_was_r;                                                                                    // (xlevt)
        if (dr6_we_r)  p2i_drl_n[0] <= p2i_drl_n[0] + 1;
        if (dr7_we_r)  p2i_drl_n[1] <= p2i_drl_n[1] + 1;
        if (dr03_we_r) p2i_drl_n[2] <= p2i_drl_n[2] + 1;
        if ((!dr6_we_r && (DR6 !== p2i_dr6)) || (!dr7_we_r && (DR7 !== p2i_dr7)) ||
            (!dr03_we_r && ((DR03[0] !== p2i_dr03[0]) || (DR03[1] !== p2i_dr03[1]) || (DR03[2] !== p2i_dr03[2]) || (DR03[3] !== p2i_dr03[3]))))
            $fatal(1, "P2I DRLATE MISMATCH: DR6 %08x %08x, DR7 %08x %08x, DR0 %08x %08x, DR1 %08x %08x, DR2 %08x %08x, DR3 %08x %08x", DR6, p2i_dr6,
                   DR7, p2i_dr7, DR03[0], p2i_dr03[0], DR03[1], p2i_dr03[1], DR03[2], p2i_dr03[2], DR03[3], p2i_dr03[3]);
        if (dbg_armed_now !== (|p2i_dr7[7:0]))
            $fatal(1, "P2I DRLATE MISMATCH: armed %b, DR7 as written before %08x", dbg_armed_now, p2i_dr7);
        if ((uc_exec && ((dr6_we_r && (uc_source == SRC_DR6)) || (dr7_we_r && (uc_source == SRC_DR7)) ||
                         (dr03_we_r && (uc_buscode == BUSOP_LBAS)))) || (dr6_we_r && (dbg_dr6_set != 4'h0)))
            $fatal(1, "P2I DRLATE MISMATCH: the word %03x reads a debug register written in the clock before (DR6 %b DR7 %b DR0-3 %b)", uc_addr,
                   dr6_we_r, dr7_we_r, dr03_we_r);
    end
end
final $display("[z486] drlate coverage: writes of DR6 %0d, DR7 %0d, DR0-DR3 %0d", p2i_drl_n[0], p2i_drl_n[1], p2i_drl_n[2]);
// synthesis translate_on
logic tmpeip_break_sim = 1'b0;             // (tmpeip, below)
// synthesis translate_off
initial if ($test$plusargs("p2i_tmpeip_break")) tmpeip_break_sim = 1'b1;
always @(posedge clk)
    if (reset_n && uc_exec && (uc_dest == DEST_TMPeIP) &&
        ((((uc_source == SRC_IRF2) && !tmpeip_break_sim) ? IND : EIP) !== ((uc_source == SRC_IRF2) ? IND : dest_value)))
        $fatal(1, "P2I TMPEIP MISMATCH: the word %03x (source %02x) saves %08x, before %08x", uc_addr, uc_source,
               ((uc_source == SRC_IRF2) && !tmpeip_break_sim) ? IND : EIP, (uc_source == SRC_IRF2) ? IND : dest_value);
// synthesis translate_on
// P2i Lab (xferlim, 2026-12-22): A TRANSFER TO AN OFFSET BEYOND THE CODE SEGMENT'S LIMIT FAULTS ITSELF. On the real processors (an
// 80386's captures of RET, RETF and IRET, an i5 for every form) such a JMP, Jcc, LOOP, CALL, RET, INT... raises #GP(0) with nothing
// changed: the frame holds the transfer's own address, and the stack is as it was. Here the limit was tested at the issue of each
// instruction only (i_code_limit_r): the fault came at the target, behind the transfer, with the return address popped or pushed and,
// for a far one, with the new CS. Two ways, one comparator:
// (1) a microcoded transfer restarts the prefetch at IND, where the 80386 tests it (its routines have changed nothing by then that a
//     fault's entry does not put back): one clock behind that word the fault is raised (xl_pf_r). The far ones, through gates and to
//     another level too, LOOP and JCXZ on their routines, JMP and CALL of a register;
// (2) the others (a relative branch on its uStep, a direct RET, CALL and JMP through memory) are over when their target issues. The
//     fault is raised there as before, but the frame gets back the address and the stack pointer of the transfer, kept meanwhile in
//     the two registers of a microcode read that may fault late (none is on its way then: ucrd_busy).
// What comes before the target's issue: xlevt, below. A LOOP that has counted: loopcx, below. +p2i_xferlim_off (simulation): as before.
// +p2i_xferlim_break=1 (simulation only, a broken version for "P2I XFERLIM"): nothing is kept.
logic       xferlim_off_sim = 1'b0;
logic [1:0] xferlim_break_sim = 2'd0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_xferlim_off")) xferlim_off_sim = 1'b1;
    if (!$value$plusargs("p2i_xferlim_break=%d", xferlim_break_sim)) xferlim_break_sim = 2'd0;
end
// synthesis translate_on
reg         xl_xfer_r;                  // the instruction in EX leaves its sequence, and no other has issued behind it
reg         xl_kept_r;                  // its address and stack pointer were kept at the last edge
reg         xl_undo_r;                  // the instruction that issued behind it starts beyond the limit
// P2i Lab (retord, 2026-12-23): A RETURN TO AN OUTER LEVEL tests its new stack before the target's limit, as a later Intel processor
// does and as the manuals' pseudo-code has it: with both wrong it told the limit's #GP(0) where the real one tells SS's fault. The
// prefetch starts early (68F), before SS is loaded: that word only notes that the target lies beyond the limit. A refused SS drops
// the note; when SS passes, its test's verdict leaves for B78 in place of 5D5 (protection.sv, TST_DES_RTOLSS), where the microcode
// marks SS's descriptor Accessed and raises #GP(0), with SS's register as it was. Check "P2I RETORD" (simulation): no such return ends.
// +p2i_retord_off (simulation): the fault at once, as before. +p2i_retord_break (a broken version for the check): the note is ignored.
wire        xl_out_word = uc_ctl_pref && (uc_addr == 12'h68F);
logic       retord_off_sim = 1'b0, retord_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_retord_off")) retord_off_sim = 1'b1;
initial if ($test$plusargs("p2i_retord_break")) retord_break_sim = 1'b1;
// synthesis translate_on
wire        d2_xl_xfer = d2_is_call || d2_ret_op || (!i_bus.has_0f && (i_bus.opcode == 8'hFF) && (i_bus.modrm[5:3] == 3'd4));
// P2i Lab (xlevt, 2026-12-23): WHAT COMES BETWEEN A TRANSFER OF THE SECOND KIND AND THE ISSUE AT ITS TARGET went first: the single step, a
// breakpoint, NMI, INTR and the page fault of the target's fetch were taken at an address where the real processors never arrive, with the
// stack changed. The event still begins at once, nothing waits for the test: the address that its frame is to hold, the target, comes to
// TMPeIP a few words early, is compared beside the event's first word, and beyond the limit the event becomes the transfer's #GP(0).
// Nothing of it has happened by then (no acknowledge of INTR, no BS in DR6, no CR2) but NMI's block (interrupt_controller.sv) and B0-B3 of
// DR6: they are given back. Check "P2I XLEVT" (simulation). +p2i_xlevt_off (simulation): as before. +p2i_xlevt_break (a broken version for
// the check): TMPeIP stays.
// P2i Lab (loopcx, 2026-12-23): a LOOP on one word (loop1, the Fast core) that is undone has counted (E)CX already: its fault enters at 63F
// (CX) or 65B (ECX), where the microcode gives the count back, and goes on at 85B. Check "P2I LOOPCX" (simulation). +p2i_loopcx_off
// (simulation): as before. +p2i_loopcx_break (a broken version for the check): a count in CX is given back to ECX.
// P2i Lab (firstlim, 2026-12-23): an instruction that ends beyond the limit, or is longer than 15 bytes, faults on its first word, and that
// word ran: LEA, BSWAP, SMSW, SLDT, STR and a MOV from a segment register had changed their register before the #GP(0). So did one that
// stands at the target of a refused transfer. A real processor leaves the register alone (it was found by comparing with one). The recipes
// and the x87 (xlim) were held back already. +p2i_firstlim_off (simulation): as before.
logic       xlevt_off_sim = 1'b0, xlevt_break_sim = 1'b0, loopcx_off_sim = 1'b0, loopcx_break_sim = 1'b0, firstlim_off_sim = 1'b0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_xlevt_off")) xlevt_off_sim = 1'b1;
    if ($test$plusargs("p2i_xlevt_break")) xlevt_break_sim = 1'b1;
    if ($test$plusargs("p2i_loopcx_off")) loopcx_off_sim = 1'b1;
    if ($test$plusargs("p2i_loopcx_break")) loopcx_break_sim = 1'b1;
    if ($test$plusargs("p2i_firstlim_off")) firstlim_off_sim = 1'b1;
end
// synthesis translate_on
reg         xl_evq_r;                   // an event was taken, or a fetch met a page fault, at the last edge
wire        xl_ev      = xl_evq_r && !interrupt_entry && !xlevt_off_sim;             // TMPeIP holds the address where it was taken
wire        xl_keep    = xl_xfer_r && !ucrd_busy && !(i_first && i_code_limit_r) &&  // (not a transfer that itself lies beyond the limit)
                         !interrupt_entry;                                           // (xlevt: TMPeIP is not the transfer's any more)
wire        xl_pf_word = uc_ctl_pref && !uc_pref_suppress_prev &&
                         (((uc_addr[11:7] == 5'd0) && (uc_addr[6:0] != 7'h5E)) ||       // near (05E: a LOOP that does not jump)
                          (uc_addr[11:5] == 7'h17) ||                                   // 2ED, 2F1: far, the same level
                          (uc_addr[11:6] == 6'h2F) || (uc_addr == 12'hAF3) ||           // (far1: BCF, BDE, BEB, BF9; AF3)
                          (uc_addr == 12'h635) || (uc_addr == 12'hA25) ||               // to an inner level (A25: from virtual mode)
                          (uc_addr == 12'h8D8) || (uc_addr == 12'hA92));                // INT and IRET, the same level
wire [31:0] xl_off     = (i_first || xl_evq_r) ? TMPeIP : IND;
wire        xl_beyond  = (xl_off > cs_limit_eff) && !xferlim_off_sim;
wire        xl_undo    = ((uc_active && i_first && i_code_limit_r) || xl_ev) && xl_kept_r && xl_beyond && !page_fault;
assign      xl_cx      = (xl_undo || xl_undo_r) && ucrd_restart_lp[1] && !loopcx_off_sim;             // (loopcx)
always_ff @(posedge clk) begin
    if (!reset_n || any_fault || interrupt_entry) xl_xfer_r <= 1'b0;
    else if (i_issue)                             xl_xfer_r <= d2_xl_xfer || (bt_v_r && (brt1_break_sim != 3'd6));
    else if (branch_ustep_redirect)               xl_xfer_r <= !bt_i_r;
    xl_kept_r <= reset_n && (xl_keep || (xl_kept_r && interrupt_entry));
    xl_evq_r  <= reset_n && (interrupt_entry || ifetch_page_fault);
    xl_undo_r <= reset_n && xl_undo;
    xl_cnt_r  <= reset_n && (((xl_undo || xl_undo_r) && ucrd_restart_lp[0] && !loopcx_off_sim) || (xl_cnt_r && gp_fault_wait));      // (clwst)
    xl_pf_r   <= reset_n && ((uc_exec && (xl_pf_word || (xl_out_word && retord_off_sim))) || (xl_ev && xl_kept_r)) && xl_beyond &&
                 !any_fault && !interrupt_entry;
    if (!reset_n || any_fault || interrupt_entry || i_first || prot_redirect_taken) xl_out_r <= 1'b0;
    else if (uc_exec && xl_out_word)                                                xl_out_r <= xl_beyond && !retord_off_sim && !retord_break_sim;
end
// synthesis translate_off
// P2I XFERLIM: what an undo puts back is the address and the first stack pointer of the instruction before; no instruction issues in
// the clock behind a microcoded transfer's restart that faults. The last line also counts the targets beyond the limit without an undo.
logic [31:0] p2i_xl_prev = 32'h0, p2i_xl_pesp = 32'h0, p2i_xl_cur = 32'h0, p2i_xl_end = 32'h0;
logic        p2i_xl_jump = 1'b0;
longint      p2i_xl_n = 0, p2i_xl_p = 0, p2i_xl_m = 0;
logic [31:0] p2i_xl_own = 32'h0;                          // (xlevt: no instruction has issued behind the transfer)
logic        p2i_xl_e = 1'b0;
longint      p2i_xl_en = 0, p2i_xl_nmi = 0;
always @(posedge clk) begin
    if (i_first || esp_late) p2i_xl_cur <= esp_start;         // (espst)
    p2i_xl_e <= xl_ev;
    if (i_issue) begin
        p2i_xl_own  <= issue_start;
        p2i_xl_prev <= TMPeIP;
        p2i_xl_pesp <= (i_first || esp_late) ? esp_start : p2i_xl_cur;
        p2i_xl_jump <= (issue_start != p2i_xl_end);
        p2i_xl_end  <= issue_start + {27'd0, i_bus.length};
    end
    if (reset_n && xl_undo_r) begin
        p2i_xl_n <= p2i_xl_n + 1;
        if (p2i_xl_e) p2i_xl_en <= p2i_xl_en + 1;
        if (p2i_xl_e && (uc_aluop == ALUJMP_SETNMI)) p2i_xl_nmi <= p2i_xl_nmi + 1;
        if ((ucrd_restart_eip !== (p2i_xl_e ? p2i_xl_own : p2i_xl_prev)) || (ucrd_restart_esp !== (p2i_xl_e ? p2i_xl_cur : p2i_xl_pesp)))
            $fatal(1, "P2I XFERLIM MISMATCH: a fault goes back to %08x with ESP %08x, the transfer was at %08x with %08x (event %b)", ucrd_restart_eip,
                   ucrd_restart_esp, p2i_xl_e ? p2i_xl_own : p2i_xl_prev, p2i_xl_e ? p2i_xl_cur : p2i_xl_pesp, p2i_xl_e);
    end
    if (reset_n && xl_pf_r) begin
        p2i_xl_p <= p2i_xl_p + 1;
        if (i_issue) $fatal(1, "P2I XFERLIM MISMATCH: an instruction issues beside the fault of the transfer at %08x", TMPeIP);
    end
    if (reset_n && uc_active && i_first && i_code_limit_r && (TMPeIP > cs_limit_eff) && p2i_xl_jump && !xl_kept_r) p2i_xl_m <= p2i_xl_m + 1;
end
final $display("[z486] xferlim coverage: transfers beyond the limit undone %0d, stopped in their microcode %0d, neither %0d", p2i_xl_n, p2i_xl_p, p2i_xl_m);
// P2I XLEVT: the address that was tested early is the one that the event saves (its word TMPeIP <- EIP: 82F, 838, 941)
logic [31:0] p2i_xe_a = 32'h0;
logic        p2i_xe_i = 1'b0, p2i_xe_v = 1'b0;
longint      p2i_xe_n = 0;
always @(posedge clk) begin
    p2i_xe_i <= reset_n && interrupt_entry;
    if (!reset_n || i_issue || any_fault) p2i_xe_v <= 1'b0;
    else if (xl_ev && xl_kept_r && p2i_xe_i) begin
        p2i_xe_v <= 1'b1;
        p2i_xe_a <= TMPeIP;
    end else if (uc_exec && (uc_dest == DEST_TMPeIP)) p2i_xe_v <= 1'b0;
    if (reset_n && p2i_xe_v && uc_exec && (uc_dest == DEST_TMPeIP)) begin
        p2i_xe_n <= p2i_xe_n + 1;
        if (EIP !== p2i_xe_a) $fatal(1, "P2I XLEVT MISMATCH: an event behind a transfer saves the address %08x, tested %08x", EIP, p2i_xe_a);
    end
end
final $display("[z486] xlevt coverage: events behind a transfer %0d, become its fault %0d (NMI %0d)", p2i_xe_n, p2i_xl_en, p2i_xl_nmi);
// P2I LOOPCX: a refused LOOP leaves the whole of ECX as it found it
logic [31:0] p2i_lc_o = 32'h0, p2i_lc_c = 32'h0;
logic        p2i_lc_w = 1'b0, p2i_lc_u = 1'b0, p2i_lc_d = 1'b0, p2i_lc_v = 1'b0;
longint      p2i_lc_n = 0;
always @(posedge clk) begin
    p2i_lc_u <= reset_n && uc_exec && (uc_dest == DEST_USTEP_ALU) && i.loop1 && !i.opcode[0] && !any_fault_issue;
    if (!reset_n || (uc_exec && i.loop1)) p2i_lc_v <= reset_n && !i.opcode[0];
    if (uc_exec && (uc_dest == DEST_USTEP_ALU) && i.loop1 && !any_fault_issue) begin
        p2i_lc_w <= !i.data32;
        p2i_lc_o <= dest_value;
    end
    if (p2i_lc_u) p2i_lc_c <= {p2i_lc_w ? ECX[31:16] : p2i_lc_o[31:16], p2i_lc_o[15:0]};
    p2i_lc_d <= reset_n && uc_exec && (uc_addr == 12'h645);
    if (reset_n && (xl_undo || xl_cnt_r) && ucrd_restart_lp[0] && gp_fault_trigger && (double_fault_start || page_fault))
        $fatal(1, "P2I LOOPCX MISMATCH: the fault of a refused LOOP is a double fault (%b) or meets a page fault (%b)", double_fault_start, page_fault);
    if (p2i_lc_d) begin
        p2i_lc_n <= p2i_lc_n + 1;
        if (!p2i_lc_v || ((ECX !== p2i_lc_c) && !firstlim_off_sim))
            $fatal(1, "P2I LOOPCX MISMATCH: a refused LOOP leaves ECX %08x, it found %08x (it had counted: %b)", ECX, p2i_lc_c, p2i_lc_v);
    end
end
final $display("[z486] loopcx coverage: counts given back %0d", p2i_lc_n);
// P2I RETORD: a return to an outer level writes its registers (695 and 696) only with a target inside the limit
longint     p2i_ro_n = 0, p2i_ro_f = 0;
logic       p2i_ro_r = 1'b0;
always @(posedge clk) begin
    if (!reset_n || any_fault || interrupt_entry || i_first) p2i_ro_r <= 1'b0;
    else if (uc_exec && xl_out_word)                         p2i_ro_r <= xl_beyond && !retord_off_sim;
    if (reset_n && uc_exec && xl_out_word) p2i_ro_n <= p2i_ro_n + 1;
    if (reset_n && uc_exec && (uc_addr == 12'hB78)) p2i_ro_f <= p2i_ro_f + 1;
    if (reset_n && uc_exec && p2i_ro_r && (uc_addr == 12'h695))
        $fatal(1, "P2I RETORD: a return to an outer level at %08x goes on to %08x, beyond the code segment's limit", TMPeIP, TMPG);
end
final $display("[z486] retord coverage: returns to an outer level %0d, stopped at the limit behind the tests of SS %0d", p2i_ro_n, p2i_ro_f);
// synthesis translate_on
// P2i Lab (xwrap, 2026-12-22): AN X87 OPERAND WITH A 16-BIT ADDRESS THAT GOES ON BEYOND OFFSET FFFFh does so in the segment, as on a real
// processor (an i5, every form): #GP(0), or #SS(0), with nothing changed when the segment ends there, the bytes behind 64 KB when it is
// larger. Here the routines of the 80386 cut every step to 16 bits: they look at the last byte, whose offset had gone round to the
// segment's start, and at the first one, and both were allowed: FLD, FST... of a double word pair took its second half from offset 0,
// FISTP m16 at the last byte and FBSTP faulted behind their command, with the pop done, and FNSTENV, FNSAVE, FLDENV and FRSTOR
// faulted with the x87 in the middle of its image: the next x87 instruction waited for ever. The address itself is cut at the
// instruction's issue, as before; behind it an x87 instruction has 32-bit steps (init_esc, segmentation_unit.sv), and the limit decides.
// At the end of 4 GB the offset does go round: an operand has at most 108 bytes, so when it starts in the upper half of the 4 GB, an
// offset in the lower half is beyond the end, and a fault, as any other operand's there and as in the i5 (but for its flat
// segments, which it does not check). That bit of the instruction's address is kept while its first word stands in EX.
// A fault's entry (any_fault, or 890: #MF) ends it: its accesses are not the operand's.
// Check "P2I XWRAP MISMATCH" (simulation): the whole offset less than the operand's address, in the x87's routines and only there.
// +p2i_xwrap_off (simulation): as before. +p2i_xwrap_break (simulation only, a broken version for the check): #MF's entry does not end it.
// P2i Lab (p5): CMPXCHG8B's operand does so too (an i5: #GP(0) in virtual-8086 mode at offset FFF9h and beyond).
logic       xwrap_off_sim = 1'b0, xwrap_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_xwrap_off")) xwrap_off_sim = 1'b1;
initial if ($test$plusargs("p2i_xwrap_break")) xwrap_break_sim = 1'b1;
// synthesis translate_on
`ifdef P2I_CORE_FAST
wire        xw_i   = i.has_0f ? (i.opcode == 8'hC7) : (i.opcode[7:3] == 5'b11011);              // an x87 instruction, CMPXCHG8B (p5)
wire        xw_bus = i_bus.has_0f ? (i_bus.opcode == 8'hC7) : (i_bus.opcode[7:3] == 5'b11011);
`else
wire        xw_i   = !i.has_0f && (i.opcode[7:3] == 5'b11011);
wire        xw_bus = !i_bus.has_0f && (i_bus.opcode[7:3] == 5'b11011);
`endif
reg         xw_top_r;                   // the instruction in EX is an ESC whose operand starts in the upper half
always_ff @(posedge clk) begin
    if (!reset_n || any_fault || interrupt_entry || ((uc_addr == 12'h890) && !xwrap_break_sim)) xw_top_r <= 1'b0;
    else if (i_first) xw_top_r <= uc_active && xw_i && seg_offset_top && !xwrap_off_sim;
end
assign      x87_wrap = xw_top_r && !i_first && !seg_offset_top;
// synthesis translate_off
wire [31:0] p2i_xw_off = seg_unit.eff_offset;
wire        p2i_xw_rt  = ((uc_addr >= 12'h3D8) && (uc_addr < 12'h580)) || (uc_addr == 12'h9C5) || (uc_addr == 12'h9C6) ||
                         ((uc_addr >= 12'h9D1) && (uc_addr <= 12'h9D8)) || ((uc_addr >= 12'h9F3) && (uc_addr <= 12'hA4F)) ||
                         ((uc_addr >= 12'hB30) && (uc_addr <= 12'hB47)) || (uc_addr == 12'hB50) || (uc_addr == 12'hB51) || ((uc_addr >= 12'hC80) && (uc_addr <= 12'hC9A));
logic [31:0] p2i_xw_ea = 32'h0;
longint      p2i_xw_n = 0, p2i_xw_a = 0, p2i_xw_64 = 0;
always @(posedge clk) begin
    if (i_first) p2i_xw_ea <= p2i_xw_off;
    if (reset_n && uc_active && !i_first && mem_op_eligible && gp_fault_mem_op && !mem_seg_is_io && !xwrap_off_sim) begin
        if (xw_i && p2i_xw_rt) p2i_xw_a <= p2i_xw_a + 1;
        if (x87_wrap) p2i_xw_n <= p2i_xw_n + 1;
        if (xw_i && p2i_xw_rt && !i.addr32 && (p2i_xw_off > 32'hFFFF)) p2i_xw_64 <= p2i_xw_64 + 1;
        if (x87_wrap !== (xw_i && p2i_xw_rt && (p2i_xw_off < p2i_xw_ea)))
            $fatal(1, "P2I XWRAP MISMATCH: %b at offset %08x, the operand's address %08x (word %03x, instruction %02x)", x87_wrap, p2i_xw_off,
                   p2i_xw_ea, uc_addr, i.opcode);
    end
end
final $display("[z486] xwrap coverage: later accesses of x87 operands %0d, beyond 64 KB with a 16-bit address %0d, gone round 4 GB %0d",
                p2i_xw_a, p2i_xw_64, p2i_xw_n);
// synthesis translate_on
// P2i Lab (far2, 2026-12-23): THE DATA SEGMENTS OF A RETURN TO AN OUTER LEVEL. ES, DS, FS and GS that the outer level may not use (data or
// non-conforming code whose DPL is less than the new CPL) are emptied: selector 0, descriptor 0. The 80386 looks at them one by one:
// 16 words, though there is seldom one to empty. This register asks for all four at once, one clock behind CPL and the descriptors;
// 695 reads it, many words behind both. A segment that is empty already (selector 0, not present) stays as it is. A register that
// holds a selector without its descriptor (a task switch that failed) is emptied, as before.
// Check "P2I SEGOK" (simulation). +p2i_segok_off: always one by one. +p2i_segok_break (simulation only, a broken version): GS is forgotten.
logic       segok_off_sim = 1'b0, segok_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_segok_off")) segok_off_sim = 1'b1;
initial if ($test$plusargs("p2i_segok_break")) segok_break_sim = 1'b1;
// synthesis translate_on
function automatic logic so_emptied(input seg_desc_t d, input logic [15:0] sel, input logic [1:0] level);
    so_emptied = d.P ? ((level > d.DPL) && !(d.seg_type[3] && d.seg_type[2])) : (sel != 16'd0);
endfunction
wire [3:0]  so_empty = {so_emptied(desc_cache[SEG_GS], GS, cs_level), so_emptied(desc_cache[SEG_FS], FS, cs_level),
                        so_emptied(desc_cache[SEG_DS], DS, cs_level), so_emptied(desc_cache[SEG_ES], ES, cs_level)};
// P2i Lab (tsslim, 2026-12-23): THE LIMIT OF THE NEW TSS. A task switch to a TSS of less than 104 bytes (80286: 44) is #TS(its selector), looked at
// before anything has changed: so the 486 manual, and Linux's emulator. The 80386's microcode meets the limit when it reads the new
// state: the new TSS was busy, the old task saved, TR's descriptor register loaded, and a TSS of 102 or 103 bytes passed. The words 747 and
// 669 ask the same register as 695 (JSEGOK); bit 7 of the address tells the words in front of them (746, 721, 668) from 694. TMPC and
// desc_raw_hi are the descriptor's two halves. Check "P2I TSSLIM" (simulation). +p2i_tsslim_off (simulation): as before.
logic       tsslim_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_tsslim_off")) tsslim_off_sim = 1'b1;
// synthesis translate_on
wire        tss_short = !(desc_raw_hi[23] || (|desc_raw_hi[19:16]) || (|TMPC[15:7])) && (TMPC[6:0] < (desc_raw_hi[11] ? 7'h67 : 7'h2B));
reg         segs_ok_r;
always_ff @(posedge clk)
    segs_ok_r <= uc_addr[7] ? !(|(so_empty & {!segok_break_sim, 3'b111})) && !segok_off_sim : !tss_short || tsslim_off_sim;   // (tsslim)
// synthesis translate_off
longint     p2i_tl_n = 0, p2i_tl_s = 0;
wire [31:0] p2i_tl_lim = desc_raw_hi[23] ? {desc_raw_hi[19:16], TMPC[15:0], 12'hFFF} : {12'h0, desc_raw_hi[19:16], TMPC[15:0]};
always @(posedge clk) if (reset_n && uc_exec && ((uc_addr == 12'h747) || (uc_addr == 12'h669))) begin
    p2i_tl_n <= p2i_tl_n + 1;
    if (!seq_conditions.segs_ok) p2i_tl_s <= p2i_tl_s + 1;
    if ((seq_conditions.segs_ok !== (p2i_tl_lim >= (desc_raw_hi[11] ? 32'h67 : 32'h2B))) && !tsslim_off_sim)
        $fatal(1, "P2I TSSLIM MISMATCH: a TSS of limit %08x (type %h) is long enough: %b", p2i_tl_lim, desc_raw_hi[11:8], seq_conditions.segs_ok);
end
final $display("[z486] tsslim coverage: task switches %0d, to a TSS that is too short %0d", p2i_tl_n, p2i_tl_s);
// synthesis translate_on
assign      segs_ok = segs_ok_r;
// synthesis translate_off
longint     p2i_so_n = 0, p2i_so_y = 0;
always @(posedge clk) if (reset_n && uc_exec && (uc_addr == 12'h695)) begin
    p2i_so_n <= p2i_so_n + 1;
    if (seq_conditions.segs_ok) p2i_so_y <= p2i_so_y + 1;
    if (seq_conditions.segs_ok)
        for (int k = 0; k < 4; k++) begin
            automatic seg_desc_t   d = desc_cache[(k == 0) ? SEG_ES : (k == 1) ? SEG_DS : (k == 2) ? SEG_FS : SEG_GS];
            automatic logic [15:0] v = (k == 0) ? ES : (k == 1) ? DS : (k == 2) ? FS : GS;
            if ((cs_level > d.DPL) && !(d.seg_type[3] && d.seg_type[2]) && !((v == 16'd0) && !d.P))
                $fatal(1, "P2I SEGOK MISMATCH: a return to level %0d leaves the data segment %0d (selector %04x, DPL %0d, type %h, present %b)",
                       cs_level, k, v, d.DPL, d.seg_type, d.P);
        end
end
final $display("[z486] segok coverage: returns to an outer level %0d, no data segment to empty %0d", p2i_so_n, p2i_so_y);
// synthesis translate_on
// P2i Lab (retcpl, 2026-12-22): RETF and IRET to an outer level put the new level into CPL (68C) before they test the new SS, whose
// descriptor may be refused or not present: the fault's entry (890, 891) puts CPL back from the DPL in SS's descriptor register,
// still that of the old stack. That word was taken for a change of level in progress only (prot_transition.active), and 68C had
// written the new level to SS's DPL as well: such a fault was delivered from the outer level, onto the inner stack of the TSS and
// with the outer level's RPL in the pushed CS. This flag says that a commit has changed the level and that nothing has issued
// since (the return may even be finished: cssis, below); SS's DPL is written with
// SS's descriptor only (segmentation_unit.sv). +p2i_retcpl_break (simulation only, a broken version for "P2I RETCPL"): 891 is ignored.
reg  retcpl_r;
logic retcpl_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_retcpl_break")) retcpl_break_sim = 1'b1;
// synthesis translate_on
// P2i Lab (tskcpl, a correction, both cores, 2026-12-24): THE FLAG ENDS WITH THE TASK. A delivery that has changed the level fails (a bad stack in the
// TSS), 891 puts CPL back and sets the flag, and the second fault goes through a task gate: no instruction is issued before the new task
// meets a fault of its own (its first page is absent, its LDT, SS or DS is refused). 891 then put the level of a stack that was gone, or two
// bits of the old task's CS, into the new task's CS: a frame with a CS some paragraphs off, or a handler run at level 0 on a stack that is
// not loaded. The word 76F, which loads the new CS, clears the flag. In nand2mario's text 891 did nothing in this place; the fault is ours
// (retcpl, vmcs: 22 and 23 December). Found by an independent reader. Programs lv14_tk1 to tk5 (tests/p2i/p2i_tskcpl). Check "P2I TSKCPL".
// +p2i_tskcpl_off: as before; +p2i_tskcpl_break: the same with the check (simulation only).
wire  tsk_cs_go = uc_exec && (uc_addr == 12'h76F);
logic tskcpl_off_sim = 1'b0, tskcpl_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_tskcpl_off")) tskcpl_off_sim = 1'b1;
initial if ($test$plusargs("p2i_tskcpl_break")) tskcpl_break_sim = 1'b1;
// P2I TSKCPL: 891 writes no level into a CS that a task switch has loaded since the last issue, unless a change of level has begun since
logic   p2i_tk_cs = 1'b0;
longint p2i_tk_n = 0, p2i_tk_c = 0;
always @(posedge clk) begin
    if (!reset_n || i_issue || (uc_exec && prot_transition.copy_stack_dpl && prot_transition.active)) p2i_tk_cs <= 1'b0;
    else if (uc_exec && (uc_dest == DEST_USTEP_TASK_CS)) p2i_tk_cs <= 1'b1;
    if (reset_n && uc_exec && (uc_dest == DEST_USTEP_TASK_CS)) begin
        p2i_tk_n <= p2i_tk_n + 1;
        if (retcpl_r) p2i_tk_c <= p2i_tk_c + 1;
        if (!tsk_cs_go) $fatal(1, "P2I TSKCPL MISMATCH: the word %03x loads a task's CS", uc_addr);
    end
    if (reset_n && prot_transition.copy_stack_dpl && retcpl_r && !prot_transition.active && p2i_tk_cs && !tskcpl_off_sim)
        $fatal(1, "P2I TSKCPL MISMATCH: a fault of a task that has run nothing yet gives the level %0d to its CS %04x", cs_back, CS);
end
final $display("[z486] tskcpl coverage: task switches %0d, behind a delivery that had changed the level %0d", p2i_tk_n, p2i_tk_c);
// synthesis translate_on
always_ff @(posedge clk)
    if (!reset_n || i_issue || (tsk_cs_go && !tskcpl_off_sim && !tskcpl_break_sim)) retcpl_r <= 1'b0;                 // (tskcpl)
    else if (uc_exec && prot_transition.copy_stack_dpl) retcpl_r <= prot_transition.active && !retcpl_break_sim;
// synthesis translate_off
// P2I RETCPL: at a fault's entry, behind 891, CPL is the DPL of the stack in use (not in V86 mode, nor in a task switch, which has
// emptied SS's descriptor register before it loads the new one)
longint p2i_rc_n = 0, p2i_rc_back = 0;
logic   p2i_rc_ts = 1'b0;                                   // between a new task's CS (76F) and the emptying of SS's descriptor register (7B1)
always @(posedge clk)
    if (!reset_n || i_issue || (uc_exec && (uc_addr == 12'h7B2))) p2i_rc_ts <= 1'b0;
    else if (tsk_cs_go) p2i_rc_ts <= 1'b1;
always @(posedge clk) if (reset_n && uc_exec) begin
    if ((uc_addr == 12'h894) && pe && !vm && desc_cache[SEG_SS].P && !p2i_rc_ts) begin
        p2i_rc_n <= p2i_rc_n + 1;
        if (cs_level !== desc_cache[SEG_SS].DPL)
            $fatal(1, "P2I RETCPL MISMATCH: a fault enters with CPL %0d and a stack of level %0d (CS %04x SS %04x, EIP %08x)", cs_level,
                   desc_cache[SEG_SS].DPL, CS, SS, TMPeIP);
    end
    if (prot_transition.copy_stack_dpl && retcpl_r && !prot_transition.active && (cs_level !== prot_transition.copy_dpl))
        p2i_rc_back <= p2i_rc_back + 1;
end
final $display("[z486] retcpl coverage: faults' entries in protected mode %0d, levels put back %0d", p2i_rc_n, p2i_rc_back);
// synthesis translate_on
// synthesis translate_off
// P2I V86A (v86a): the words that write several segment registers at once: ACC (SAR) and ACE (SLIM) with VM = 1, all six then hold the
// 80386's constant E200h (present, level 3, writable) and 64 KB; A27 (SAR) with VM = 0, the four data ones then not present.
logic [11:0] p2i_va_r = 12'h0;
int          p2i_va_n [0:2] = '{default: 0};
int          p2i_vs_t = 0;                                  // (vmtsk) task switches to a virtual-8086 task
logic        p2i_vs_on = 1'b0;
always @(posedge clk) begin
    p2i_va_r <= (reset_n && uc_exec && ((uc_seg_target == 4'd14) || (uc_seg_target == 4'd13))) ? uc_addr : 12'h0;
    if (reset_n && uc_exec && ((uc_seg_target == 4'd14) || (uc_seg_target == 4'd13))) begin
        if (!(pe && ((((uc_addr == 12'hACC) || (uc_addr == 12'h7A4)) && (uc_buscode == BUSOP_SAR) && vm && (uc_dest == DEST_DES_ALL)) ||      // (7A4, 7A5: vmtsk)
                     (((uc_addr == 12'hACE) || (uc_addr == 12'h7A5)) && (uc_buscode == BUSOP_SLIM) && vm && (uc_dest == DEST_DES_ALL)) ||
                     ((uc_addr == 12'hA27) && (uc_buscode == BUSOP_SAR) && !vm && (uc_dest == DEST_DATASEGS)))))
            $fatal(1, "P2I V86A MISMATCH: the word %03x (bus %02x, dest %02x) with PE %b VM %b", uc_addr, uc_buscode, uc_dest, pe, vm);
        if (uc_addr == 12'h7A5) p2i_vs_t <= p2i_vs_t + 1;
        else if (uc_addr != 12'h7A4)
            p2i_va_n[(uc_addr == 12'hACC) ? 0 : (uc_addr == 12'hACE) ? 1 : 2] <= p2i_va_n[(uc_addr == 12'hACC) ? 0 : (uc_addr == 12'hACE) ? 1 : 2] + 1;
    end
    for (int k = 0; k < 6; k++) begin
        if (reset_n && ((p2i_va_r == 12'hACC) || (p2i_va_r == 12'h7A4)) && ({desc_cache[k].P, desc_cache[k].DPL, desc_cache[k].S, desc_cache[k].seg_type, desc_cache[k].G, desc_cache[k].D_B} !== 10'h388))
            $fatal(1, "P2I V86A MISMATCH: the access rights of segment %0d behind %03x", k, p2i_va_r);
        if (reset_n && ((p2i_va_r == 12'hACE) || (p2i_va_r == 12'h7A5)) && (desc_cache[k].limit != 20'h0FFFF))
            $fatal(1, "P2I V86A MISMATCH: the limit of segment %0d behind %03x is %05x", k, p2i_va_r, desc_cache[k].limit);
        if (reset_n && (p2i_va_r == 12'hA27) && (k != 1) && (k != 2) && desc_cache[k].P)
            $fatal(1, "P2I V86A MISMATCH: segment %0d is present behind A27", k);
    end
end
final $display("[z486] v86a coverage: returns to virtual mode %0d (limits %0d), entries from there to an inner level %0d", p2i_va_n[0], p2i_va_n[1], p2i_va_n[2]);
final if (p2i_vs_t != 0) $display("[z486] vmtsk coverage: task switches to a virtual-8086 task %0d", p2i_vs_t);
// P2I V86SEG (vmtsk): in virtual-8086 mode every instruction finds the six segments with 64 KB, 16-bit and present, whatever way led there
// (from the first such entry on: a state loaded from outside may hold what an older text left; the DPL in CS is 0 behind a far transfer, 2EA, as on the 386).
always @(posedge clk) begin
    if (reset_n && uc_exec && ((uc_addr == 12'hACE) || (uc_addr == 12'h7A5))) p2i_vs_on <= 1'b1;
    if (reset_n && p2i_vs_on && pe && vm && uc_active && i_first)
        for (int k = 0; k < 6; k++)
            if ({desc_cache[k].G, desc_cache[k].D_B, desc_cache[k].P, desc_cache[k].limit} !== {2'b00, 1'b1, 20'h0FFFF})
                $fatal(1, "P2I V86SEG MISMATCH: segment %0d in virtual-8086 mode at %04x:%08x: G %b D/B %b P %b DPL %0d limit %05x", k, CS, TMPeIP, desc_cache[k].G,
                       desc_cache[k].D_B, desc_cache[k].P, desc_cache[k].DPL, desc_cache[k].limit);
end
// synthesis translate_on
// P2i Lab (vmcs, 2026-12-23): in virtual-8086 mode CS is a paragraph's number: its two low bits are no level. An event from there to an
// inner level writes the new level into them (62B); and a fault met on the way put SS's DPL there (891: 3), as it does for a selector.
// The frame of that fault, and with it the return from its handler, held a CS 1 to 3 paragraphs off. The bits are kept when a delivery
// begins (8B4) and 891 puts them back. The saved flags (VM) are looked at with 891 itself: 892 uses them up. +p2i_vmcs_off (simulation
// only): as before.
// P2i Lab (vmback, 2026-12-24): when that second delivery fails too, before its own 8B4 (the gate's page is absent), no flags are saved at the third one's
// 891: 892 has given them back, and VM itself says it. The bits became SS's DPL there. Program tests/p2i/p2i_vmback. +p2i_vmback_off (simulation only): as before.
reg  [1:0] cs_lo_r;
reg        fe_s1_r, fe_s2_r;            // 891, for a fault on the way out of virtual mode, in the protection unit's two stages
// P2i Lab (tsdpl, 2026-12-24): a new task whose LDT or SS is refused (#TS) has no stack segment yet: 7B1 has emptied SS's register, and its DPL (0) is not the
// task's level. When the delivery of that fault is refused in its turn, 891 gives back the bits that CS had at 8B4, as on the way out of virtual mode. The bit P is 0
// from 7B1 until the task has a stack: 7BA, or a load of SS in a handler of the same level; the bits of 8B4 are the task's level all that time. +p2i_tsdpl_off (simulation only): as before (P2I CSKEEP stops then).
logic      vmcs_off_sim = 1'b0, vmback_off_sim = 1'b0, tsdpl_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_vmcs_off")) vmcs_off_sim = 1'b1;
initial if ($test$plusargs("p2i_vmback_off")) vmback_off_sim = 1'b1;
initial if ($test$plusargs("p2i_tsdpl_off")) tsdpl_off_sim = 1'b1;
// synthesis translate_on
always_ff @(posedge clk) begin
    if (uc_exec && (uc_addr == 12'h8B4)) cs_lo_r <= CS[1:0];
    if (!reset_n)          {fe_s2_r, fe_s1_r} <= 2'b00;
    else if (prot_pipe_en) {fe_s2_r, fe_s1_r} <= {fe_s1_r, uc_exec && (uc_addr == 12'h891) && ((flags_backup_active ? FLAGSB[17] : (vm && !vmback_off_sim)) || (!desc_cache[SEG_SS].P && !tsdpl_off_sim))};
end
wire [1:0] cs_back = (fe_s2_r && !vmcs_off_sim) ? cs_lo_r : prot_transition.copy_dpl;
reg  [2:0] cs_rb_r;                     // P2i Lab (csrpl): cs_rm_r and CS[1:0] in front of a commit
logic      cssis_off_sim = 1'b0, cssis_break_sim = 1'b0;               // +p2i_cssis_break (simulation only, a broken version): the copy outlives the return
logic cr0res_off_sim = 1'b0;            // (cr0res) +p2i_cr0res_off (simulation): CR0's reserved bits keep what was written, as before
// synthesis translate_off
initial if ($test$plusargs("p2i_cr0res_off")) cr0res_off_sim = 1'b1;
// synthesis translate_on
logic      cskeep_break_sim = 1'b0;                                     // +p2i_cskeep_break (a broken version for P2I CSKEEP): the fault's own copy counts as a commit
// synthesis translate_off
initial if ($test$plusargs("p2i_cssis_off")) cssis_off_sim = 1'b1;
initial if ($test$plusargs("p2i_cssis_break")) cssis_break_sim = 1'b1;
initial if ($test$plusargs("p2i_cskeep_break")) cskeep_break_sim = 1'b1;
// synthesis translate_on
// synthesis translate_off
// P2I CSRPL: the level is what the text before the change made of CS[1:0]: the same writes, and 0 at the setting of PE. A bench that writes CS or CR0 by hand
// (at its start) is followed until the first of these writes.
reg [15:0] p2i_ck_cs = 16'd0;
reg        p2i_ck_l = 1'b0, p2i_ck_v = 1'b0;
longint    p2i_ck_n = 0;
always @(posedge clk) if (!reset_n) begin p2i_ck_v <= 1'b0; p2i_ck_l <= 1'b0; end
final if (p2i_ck_n > 0) $display("[z486] cskeep coverage: faults that enter with a CS looked at %0d", p2i_ck_n);
// P2I NOWAIT (event_control.sv, nowait): FLDCW, FLDENV and FRSTOR reach their first work (words 478, 500) with no pending error that has to raise interrupt 13 first
logic      p2i_nw_off = 1'b0;
longint    p2i_nw_n = 0;
initial if ($test$plusargs("p2i_nowait_off")) p2i_nw_off = 1'b1;
always @(posedge clk)
    if (reset_n && uc_exec && ((uc_addr == 12'h478) || (uc_addr == 12'h500)) && !i.has_0f && (i.opcode[7:3] == 5'b11011) && (i.modrm[7:6] != 2'b11) && i.modrm[5] && !i.modrm[4]) begin
        p2i_nw_n <= p2i_nw_n + 1;
        if (!x87_error_n && !CR0[5] && !x87_ignne && !x87_off && !p2i_nw_off)
            $fatal(1, "P2I NOWAIT MISMATCH: opcode %02x /%0d runs though an x87 error waits for interrupt 13 (EIP %08x)", i.opcode, i.modrm[5:3], EIP);
    end
final if (p2i_nw_n > 0) $display("[z486] nowait coverage: FLDCW, FLDENV, FRSTOR looked at %0d", p2i_nw_n);
reg  [1:0] p2i_cl_lo = 2'd0;
logic      p2i_cl_v = 1'b0;
longint    p2i_cl_n = 0, p2i_cl_rm = 0, p2i_cl_back = 0;
always @(posedge clk) begin
    if (!reset_n) p2i_cl_v <= 1'b0;
    else begin
        if (uc_exec) begin
            if ((uc_dest == DEST_CR0) && dest_value[0] && !CR0[0]) begin
                p2i_cl_lo <= 2'd0; p2i_cl_v <= 1'b1; p2i_cl_n <= p2i_cl_n + 1;
                if (CS[1:0] != 2'd0) p2i_cl_rm <= p2i_cl_rm + 1;
            end
            if ((uc_dest == DEST_CR0) && !dest_value[0] && CR0[0]) begin
                p2i_cl_lo <= CS[1:0]; if (cs_rm_r && (CS[1:0] != 2'd0)) p2i_cl_back <= p2i_cl_back + 1;
            end
            if ((uc_dest == DEST_CS) && !(pe && !vm)) begin p2i_cl_lo <= cs_source_value[1:0]; p2i_cl_v <= 1'b1; end
            if (uc_dest == DEST_USTEP_TASK_CS)        begin p2i_cl_lo <= cs_source_value[1:0]; p2i_cl_v <= 1'b1; end
        end
        if (uc_exec && prot_transition.copy_stack_dpl && (prot_transition.active || retcpl_r)) begin p2i_cl_lo <= cs_back; p2i_cl_v <= 1'b1; end
        if (p2i_cl_v && pe && !vm && (cpl !== p2i_cl_lo))
            $fatal(1, "P2I CSRPL MISMATCH: the level is %0d, it was %0d before the change (CS %04x, the flag %b, EIP %08x)", cpl, p2i_cl_lo, CS, cs_rm_r, EIP);
        if (cs_rm_r && !pe) $fatal(1, "P2I CSRPL MISMATCH: the flag of a real mode CS stands in real mode (CS %04x)", CS);
        // P2I CSKEEP: the word 89A (behind both ways into a fault, where the frame's CS has been chosen) finds the CS that the last transfer has loaded, with its low bits
        p2i_ck_l <= uc_exec && ((uc_dest == DEST_CS) || (uc_dest == DEST_USTEP_TASK_CS));
        if (p2i_ck_l) begin p2i_ck_cs <= CS; p2i_ck_v <= 1'b1; end
        if (p2i_ck_v && !p2i_ck_l && uc_exec && (uc_addr == 12'h89A)) begin
            p2i_ck_n <= p2i_ck_n + 1;
            if ((CS !== p2i_ck_cs) && !cssis_off_sim && !csrpl_off_sim && !vmcs_off_sim)
                $fatal(1, "P2I CSKEEP MISMATCH: a fault enters with CS %04x, the last transfer has loaded %04x (EIP %08x)", CS, p2i_ck_cs, EIP);
        end
    end
end
final $display("[z486] csrpl coverage: protected mode entered %0d, with a CS that is no multiple of 4 %0d, left again without a far jump %0d", p2i_cl_n, p2i_cl_rm, p2i_cl_back);
// synthesis translate_on
// GPR and internal registers
// P2i Lab (extdst, timing only, 2026-12-24): THE REGISTERS OUTSIDE THE DATA UNIT that take a word's value. All of them waited for one more choice, between that
// value and COUNTR's register read ahead (IND, source IRF2), at the end of the longest ways of the source tree; but the tree gives IND for that
// source by itself. CR0 is written from SIGMA, MDTMP or 0 alone (seg_sval, segsrc), and LDTR from the selector in work or OPR_R: whether it is
// null is taken from those two registers. Check "P2I EXTDST"; the sources of the whole microcode: ucode_rom.sv, wsrc_known.
// +p2i_extdst_break=N (simulation only, broken versions for it): 1, LDTR's null always from OPR_R; 2, always from the selector.
logic [1:0] extdst_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_extdst_break=%d", extdst_break_sim)) extdst_break_sim = 2'd0;
// synthesis translate_on
wire        ldtr_null = ((uc_src_pre[7] || (extdst_break_sim == 2'd1)) && (extdst_break_sim != 2'd2)) ? (OPR_R[15:2] == 14'b0) : (SLCTR[15:2] == 14'b0);
// synthesis translate_off
longint p2i_xd_n [0:2];
initial for (int k = 0; k < 3; k++) p2i_xd_n[k] = 0;
always @(posedge clk) if (reset_n && uc_exec) begin
    if ((uc_source == SRC_IRF2) && (dest_value !== IND))
        $fatal(1, "P2I EXTDST MISMATCH: word %03x (destination %02x) takes %08x, COUNTR's register read ahead is %08x", uc_addr, uc_dest, dest_value, IND);
    if ((uc_dest == DEST_CR0) && (seg_sval !== dest_value))
        $fatal(1, "P2I EXTDST MISMATCH: word %03x writes CR0 with %08x, before %08x", uc_addr, seg_sval, dest_value);
    if ((uc_dest == DEST_LDTR) && (ldtr_null !== (dest_value[15:2] == 14'b0)))
        $fatal(1, "P2I EXTDST MISMATCH: word %03x writes LDTR with %04x, null %b", uc_addr, dest_value[15:0], ldtr_null);
    if (uc_dest == DEST_CR0) p2i_xd_n[0] <= p2i_xd_n[0] + 1;
    if (uc_dest == DEST_LDTR) p2i_xd_n[1] <= p2i_xd_n[1] + 1;
    if (uc_source == SRC_IRF2) p2i_xd_n[2] <= p2i_xd_n[2] + 1;
end
final $display("[z486] extdst coverage: writes of CR0 %0d, of LDTR %0d, words that take COUNTR's register read ahead %0d", p2i_xd_n[0], p2i_xd_n[1], p2i_xd_n[2]);
// synthesis translate_on
always_ff @(posedge clk) begin
    automatic logic [31:0] external_dest_value;
    external_dest_value = dest_value;                                                            // (extdst)
    if (!reset_n) begin
        CS <= 16'hF000;
        cs_rm_r <= 1'b0;                                                                                  // P2i Lab (csrpl)
        cs_rb_r <= 3'd0;
        DS <= 16'h0000;
        ES <= 16'h0000;
        SS <= 16'h0000;
        FS <= 16'h0000;
        GS <= 16'h0000;
        LDTR <= 16'h0000;
        ldt_null_r <= 1'b0;
        TR <= 16'h0000;
        SLCTR <= 32'h0;

        // BOOTUP 9BA-9BB leaves PE/MP/EM/TS/PG clear and sets ET for 80387.
        CR0 <= 32'h0000_0010;
        CR2 <= 32'h0;
        DR6 <= evfix_off_sim[7] ? 32'h0 : 32'hFFFF_0FF0;                         // P2i Lab (dr6)
        DR7 <= 32'h0;
        for (int n = 0; n < 4; n++) DR03[n] <= 32'h0;

    end else begin
        if (uc_exec) begin
        // Only the named-GPR destinations the microcode uses are decoded.
        case (uc_dest)
            DEST_TMP_TR: begin
                SLCTR <= external_dest_value; // encoding 0x13 = SLCTR2, same register as SLCTR
            end
            // P2i Lab (tmpeip, timing only, 2026-12-17): the microcode fills TMPeIP from EIP or IND, nothing else, so it need not
            // wait behind the selection of every source. Check "P2I TMPEIP" (simulation, above). +p2i_tmpeip_break (simulation
            // only, a broken version for it): IND is not seen.
            DEST_TMPeIP: TMPeIP <= ((uc_source == SRC_IRF2) && !tmpeip_break_sim) ? IND : EIP;
            DEST_TMPeSP: TMPeSP <= external_dest_value;
            DEST_MDTMP,
            DEST_MDTMP4: ;  // Private multiply/divide registers

            DEST_CR0: begin
                // P2i Lab (cr0, 2026-12-23): ET (bit 4) is hardwired to 1 on an 80486 ("the ET bit is hardwired to 1", Intel, Architecture
                // Compatibility, Control Register Flags): a program that writes 0 reads 1 back. +p2i_cr0_off (simulation): as written.
                // MOV CR0 with NW = 1 and CD = 0 is refused by the microcode, as PG = 1 with PE = 0 is (scripts/ucode_optimize.py, 362).
                // P2i Lab (cr0res, both cores, 2026-12-24): bits 28 to 19, 17 and 15 to 6 do not exist: they read 0, whatever was written.
                CR0 <= {seg_sval[31:29], cr0res_off_sim ? seg_sval[28:19] : 10'd0, seg_sval[18], cr0res_off_sim && seg_sval[17], seg_sval[16], cr0res_off_sim ? seg_sval[15:6] : 10'd0,
                        seg_sval[5], seg_sval[4] || !cr0_off_sim, seg_sval[3:0]};                 // (extdst)
                // Entering protected mode makes CPL 0 until a later control
                // transfer establishes a different visible CS RPL. P2i Lab (csrpl): CS itself stays as it is (see cs_rm_r)
                if (csrpl_off_sim) begin
                    if (external_dest_value[0] && !CR0[0]) CS[1:0] <= 2'b00;
                end else
                    cs_rm_r <= seg_sval[0] && (cs_rm_r || !CR0[0]) && (csrpl_break_sim != 2'd1);              // (extdst)
            end
            DEST_CR2: begin
                CR2 <= external_dest_value;
            end

            DEST_DR6,
            DEST_DR7: ;                    // P2i Lab (drlate): below, a clock later

            // Paging-related destinations (NOP for now)
            DEST_PAGER5: ; // Page cache register - paging-related, NOP

            // Direct segment register destinations (LDS/LES/LFS/LGS/LSS microcode)
            DEST_CS: begin
                // Ordinary protected-mode control transfers retain CPL. Task
                // loading uses DEST_USTEP_TASK_CS to establish a new RPL.
                if (pe && !vm)
                    CS <= {cs_source_value[15:2], cs_level};                                              // P2i Lab (csrpl): cs_level is CS[1:0], or 0
                else
                    CS <= cs_source_value;
                cs_rm_r <= 1'b0;                                                                          // (csrpl)
                if (!cssis_break_sim) cs_rb_r[2] <= 1'b0;                                                 // (csrpl) the return has its CS: a fault from here on is its target's
            end
            DEST_USTEP_TASK_CS: begin
                CS <= cs_source_value;
                if (csrpl_break_sim != 2'd2) cs_rm_r <= 1'b0;                                             // (csrpl)
            end
            DEST_ES: ES <= external_dest_value[15:0];
            DEST_SS: SS <= external_dest_value[15:0];
            DEST_DS: DS <= external_dest_value[15:0];
            DEST_FS: FS <= external_dest_value[15:0];
            DEST_GS: GS <= external_dest_value[15:0];
            DEST_DATASEGS: begin                                                                 // P2i Lab (v86a)
                ES <= external_dest_value[15:0];
                DS <= external_dest_value[15:0];
                FS <= external_dest_value[15:0];
                GS <= external_dest_value[15:0];
            end
            DEST_LDTR: begin
                LDTR <= external_dest_value[15:0];
                ldt_null_r <= ldtr_null;                                                         // (extdst)
            end
            DEST_TR: TR <= external_dest_value[15:0];
            DEST_SLCTR: begin
                SLCTR <= external_dest_value;
            end

            DEST_IRF: begin                               // (irfptr: irf_sel_we)
                if (COUNTR[5:3] == 3'b100)
                case (COUNTR[5:0])
                    6'h20: if (irf_sel_we) ES <= external_dest_value[15:0];
                    6'h22: if (irf_sel_we) SS <= external_dest_value[15:0];
                    6'h23: if (irf_sel_we) DS <= external_dest_value[15:0];
                    6'h24: if (irf_sel_we) FS <= external_dest_value[15:0];
                    6'h25: if (irf_sel_we) GS <= external_dest_value[15:0];
                    default: ;
                endcase
            end

            DEST_SEGREG: begin
                // Write to actual segment register using pre-decoded seg_reg_sel
                if (!(i_first && i_code_limit_r) || len16es_off_sim || len16es_break_sim)                 // P2i Lab (len16es): see sbr_refused
                case (i.seg_reg_sel)
                    3'd0: ES <= external_dest_value[15:0];
                    3'd1: ; // CS - not writable
                    3'd2: SS <= external_dest_value[15:0];
                    3'd3: DS <= external_dest_value[15:0];
                    3'd4: FS <= external_dest_value[15:0];
                    3'd5: GS <= external_dest_value[15:0];
                    default: ;
                endcase
            end

            default: ; // No write
        endcase

        // COPY_STACK_DPL: commit the transition DPL to CS[1:0]; behind such a commit, at a fault's entry, the stack's DPL (retcpl).
        if (prot_transition.copy_stack_dpl && (prot_transition.active || retcpl_r)) begin
            // (csrpl) A return to an outer level right behind the setting of PE is refused: the fault's frame holds the real mode CS whole. Either its new CS is refused
            // (its level is on the way then, and the fault's entry puts level 0 back: that CS has it, so nothing is written), or its SS, behind the commit: CS comes back
            // as it stood before. (Found by an independent reader of csrpl; +p2i_cssis_off, simulation: as before.)
            if (!cs_rm_r || (cs_back != 2'd0) || cssis_off_sim || cskeep_break_sim) begin
                CS[1:0] <= cs_back;                                                              // (vmcs)
                if (csrpl_break_sim != 2'd2) cs_rm_r <= 1'b0;                                             // (csrpl)
            end
            if (prot_transition.active)
                cs_rb_r <= {cs_rm_r, CS[1:0]};
            else if (cs_rb_r[2] && !cssis_off_sim)
                {cs_rm_r, CS[1:0]} <= cs_rb_r;
        end

        // WRITE_RPL: write new CPL into SLCTR[1:0] from loaded CS descriptor's DPL
        if (prot_transition.write_rpl)
            SLCTR[1:0] <= desc_raw_hi[14:13];

        end

        if (cr2_df_r)                                                                                     // P2i Lab (dfcls)
            CR2 <= latched_pf_addr;
        // P2i Lab (drlate)
        if (dr6_we_r)
            DR6 <= evfix_off_sim[7] ? dr_val_r : {16'hFFFF, dr_val_r[15:13], 1'b0, 8'hFF, dr_val_r[3:0]};      // P2i Lab (dr6)
        // P2i Lab (dr7ice, a correction, both cores, 2026-12-24): BIT 12 IS NOT KEPT. It is the 386's switch for an in-circuit emulator: with it set, the
        // next debug exception (words 943-951) writes the processor's whole state to memory and hands over to a machine that is not there, and the
        // processor never comes back. A program that writes all ones into DR7 did that. The later processors ignore the bit; it reads 0 here now.
        // +p2i_dr7ice_off (simulation): as before. (tests/p2i/p2i_dr7ice)
        if (dr7_we_r)
            DR7 <= {dr_val_r[31:13], dr_val_r[12] && dr7ice_off_sim, dr_val_r[11:0]};
        if (dr03_we_r)
            DR03[dr03_ix_r] <= (drlate_break_sim == 2'd2) ? dest_value : dr_val_r;
        // Breakpoint status at a #DB boundary (no uop runs then).
        if (dbg_dr6_set != 4'h0)
            DR6[3:0] <= DR6[3:0] | dbg_dr6_set;
        // P2i Lab (xlevt): a breakpoint's event that becomes the fault of the transfer before it takes its bits back
        if (i_first)
            dr6_was_r <= DR6[3:0];
        if (xl_undo_r)
            DR6[3:0] <= dr6_was_r;
    end

    // TMPeIP/TMPeSP: save EIP/ESP at instruction start and fault entry
    if (i_issue) begin
        // P2i Lab: an issue on a control transfer's final word starts at the target.
        // (tmpeip: TMPeIP itself is loaded below, behind the faults)
    end
    if (i_first_live || esp_late)                                                           // P2i Lab (espst): a direct load has its first clock before the load in front of it is known to miss
        TMPeSP <= esp_start;  // instruction-start ESP for a restartable fault frame

    // Chained-store fault attribution: capture the restart IP at every demand WRITE issue
    // and ESP: a PUSH whose write faults restarts with the ESP it started with,
    // not that of a successor issued meanwhile. In the writer's first cycle
    // TMPeSP is still loading, so take its value directly (espst). A check-write (CW, e.g.
    // ENTER's probe of the new stack) faults with a write code too.
    if (wr_restart_take) begin
        wr_restart_eip <= TMPeIP;
        wr_restart_esp <= (i_first || esp_late) ? esp_start : TMPeSP;
    end
    if (ucrd_keep || (xl_keep && (xferlim_break_sim != 2'd1))) begin                        // (xferlim, urst)
        ucrd_restart_eip <= TMPeIP;
        ucrd_restart_esp <= (i_first || esp_late) ? esp_start : TMPeSP;
        ucrd_restart_lp  <= {i.loop1 && !i.opcode[0] && !i.data32 && !loopcx_break_sim, i.loop1 && !i.opcode[0]};     // (loopcx; not JCXZ)
    end
    if (page_fault && pg_fault_code[1]) begin
        TMPeSP <= wr_restart_esp;
    end else if ((data_page_fault && ucrd_slow_wait_r) || xl_undo_r) begin                  // (xferlim)
        TMPeSP <= ucrd_restart_esp;
    end else if (data_page_fault && vipt_load_slow_wait_r) begin
        // A direct POP has already written ESP; its fault restarts from the
        // ESP it started with, even if a younger instruction since issued.
        if (vipt_load_slow_r.restore_esp)
            TMPeSP <= vipt_load_slow_r.esp_restore;
    end else if (vipt_seg_fault) begin
        // P2i Lab (dlim): a direct load dropped past its segment's limit restarts at its own
        // EIP, even when a younger direct load issued at the end of its EX cycle (tmpeip: tm_flt)
    end
    else if (ifetch_page_fault) begin
        // A cross-page instruction can fault before i_issue captures its restart
        // state. The architectural registers still describe that boundary.
        TMPeSP <= esp_start;
    end
    TMPeIP <= tm_iss ? issue_start : tm_we ? tm_rest : TMPeIP;                              // (tmpiss, tmwe)
end
// synthesis translate_off
// P2I ESPST (P2i Lab, espst): the stack pointer kept in an instruction's first clock is what the register itself holds a clock later, when the word has not written
// ESP itself (whatever an older instruction wrote has landed then); a copy kept for a later fault is the same value. Test: tests/p2i/p2i_espst.
logic        p2i_es_v = 1'b0, p2i_es_w = 1'b0, p2i_es_u = 1'b0;
longint      p2i_es_n = 0, p2i_es_l = 0, p2i_es_f = 0, p2i_es_m = 0;
wire   [2:0] p2i_es_old = {data_unit_inst.gl_on[20], data_unit_inst.gl_on[12], data_unit_inst.gl_on[4]};
wire   [2:0] p2i_es_own = {data_unit_inst.gl_y[20] || data_unit_inst.gl_al[20], data_unit_inst.gl_y[12] || data_unit_inst.gl_al[12],
                           data_unit_inst.gl_y[4] || data_unit_inst.gl_al[4]};
wire         p2i_es_ld = (data_unit_inst.gpo_sel == 2'd0) && (p2i_es_old != 3'd0) && !ret_wb;
wire         p2i_es_k = reset_n && (i_first_live || p2i_es_ld) && !page_fault && !xl_undo_r && !(uc_exec && (uc_dest == DEST_TMPeSP));
always @(posedge clk) begin
    p2i_es_v <= p2i_es_k && (p2i_es_own == 3'd0) && !ret_wb && !data_unit_inst.espst_off_sim;
    p2i_es_w <= p2i_es_k && wr_restart_take;
    p2i_es_u <= p2i_es_k && (ucrd_take || (xl_keep && (xferlim_break_sim != 2'd1)));
    if (reset_n && p2i_es_v && !$isunknown(ESP) && (TMPeSP !== ESP))
        $fatal(1, "P2I ESPST MISMATCH: the instruction at %08x begins with ESP %08x, kept for a fault: %08x", TMPeIP, ESP, TMPeSP);
    if (reset_n && ((p2i_es_w && (wr_restart_esp !== TMPeSP)) || (p2i_es_u && (ucrd_restart_esp !== TMPeSP))))
        $fatal(1, "P2I ESPST MISMATCH: kept for a late fault of a write %08x (%b), of a read %08x (%b), of the instruction %08x", wr_restart_esp, p2i_es_w,
               ucrd_restart_esp, p2i_es_u, TMPeSP);
    if (reset_n && !i_first && p2i_es_ld) p2i_es_m <= p2i_es_m + 1;
    if (reset_n && i_first && !stall) begin
        p2i_es_n <= p2i_es_n + 1;
        if (p2i_es_old != 3'd0) p2i_es_l <= p2i_es_l + 1;
        if ((p2i_es_old != 3'd0) && any_fault) p2i_es_f <= p2i_es_f + 1;
    end
end
final $display("[z486] espst coverage: first words %0d, an older instruction writes ESP in that clock %0d, and the word faults %0d; a load writes ESP behind the first word of the instruction in EX %0d", p2i_es_n, p2i_es_l, p2i_es_f, p2i_es_m);
// synthesis translate_on
// synthesis translate_off
// P2I ESPLIM (P2i Lab, esplim): behind a refused transfer the stack pointer that came back stays until the microcode has taken the fault's redirect.
logic        p2i_el_v = 1'b0;
logic [31:0] p2i_el_sp = 32'h0;
longint      p2i_el_n = 0, p2i_el_w = 0;
always @(posedge clk) begin
    if (!reset_n || page_fault || data_page_fault || ifetch_page_fault) p2i_el_v <= 1'b0;
    else if (xl_undo_r) begin
        p2i_el_v  <= gp_fault_r;
        p2i_el_sp <= ucrd_restart_esp;
        p2i_el_n  <= p2i_el_n + 1;
        if (gp_fault_wait && i_first) p2i_el_w <= p2i_el_w + 1;
    end else if (!gp_fault_r) p2i_el_v <= 1'b0;
    if (reset_n && p2i_el_v && (TMPeSP !== p2i_el_sp))
        $fatal(1, "P2I ESPLIM MISMATCH: a refused transfer began with ESP %08x, its fault's frame gets %08x", p2i_el_sp, TMPeSP);
end
final $display("[z486] esplim coverage: refused transfers taken back %0d, their fault's redirect waited with the target's first word in EX %0d", p2i_el_n, p2i_el_w);
// synthesis translate_on
// P2i Lab (tmpiss, timing only, 2026-12-23): TMPeIP's next value, THE ISSUE LAST. The issue enabled its 32 bits by the net that starts every
// instruction, far away; it has a gate of its own here (tm_iss: i_issue's text once more). What else writes the register is chosen without it
// (tm_rest): a fault's restart address, an event behind a refused transfer, the microcode's own write. A fault forbids an issue in its clock, and so do
// the two events that tm_no names (a refused transfer's undoing, an event's entry). Check "P2I TMPISS": the former statements, in every clock. +p2i_tmpiss_break=N (simulation only,
// broken versions for it): 1, an issue wins over a refused transfer's own address; 2, a page fault's address is not taken; 3, the microcode's own
// write is lost.
logic [1:0] tmpiss_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_tmpiss_break=%d", tmpiss_break_sim)) tmpiss_break_sim = 2'd0;
// synthesis translate_on
wire tm_pf  = page_fault && pg_fault_code[1] && (tmpiss_break_sim != 2'd2);                 // a write's page fault
wire tm_uc  = (data_page_fault && ucrd_slow_wait_r) || xl_undo_r;                           // a microcode read's, or a refused transfer (xferlim)
wire tm_dl  = (data_page_fault && vipt_load_slow_wait_r) || vipt_seg_fault;                 // a direct load's
wire tm_evt = interrupt_entry && xl_kept_r && !xlevt_off_sim && !xlevt_break_sim;           // (xlevt) what the event saves there later
// (tmstl, timing only, 2026-12-29: that the word is one that writes it, and then the stall in a gate of its own: they came by way of the data unit, -5.37 ns)
`Z486_KEEP_NODE wire tm_wr_ns = reset_n && uc_exec_ns && (uc_dest == DEST_TMPeIP) && (tmpiss_break_sim != 2'd3);
`Z486_KEEP_NODE wire tm_wr    = tm_wr_ns && !stl_m && !stl_f && !(|x87_stall_p);
`Z486_KEEP_NODE wire tm_no = any_fault_issue || ((xl_undo_r || tm_evt) && (tmpiss_break_sim != 2'd1));
// P2i Lab (tmwe, timing only, both cores, 2026-12-29): WHAT IT IS, WITHOUT THE STALL. The stall (the x87's comes last) chose the value of the microcode's own write; now the value is made as if the word ran
// (tm_wr_ns), and the stall is asked once, beside the question whether anything writes the register (tm_we). Check "P2I TMPISS" (below) holds the former statements against it in every clock.
// +p2i_tmwe_break=N (simulation only, broken versions for it): 1, a stalled word writes; 2, a fetch's fault keeps the address of a stalled word.
logic [1:0] tmwe_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_tmwe_break=%d", tmwe_break_sim)) tmwe_break_sim = 2'd0;
// synthesis translate_on
wire   tm_ind  = tm_wr_ns && (uc_source == SRC_IRF2) && !tmpeip_break_sim && !((ifetch_page_fault && (tmwe_break_sim != 2'd2)) || tm_evt);
assign tm_rest = tm_pf ? wr_restart_eip : tm_uc ? ucrd_restart_eip : tm_dl ? vipt_load_slow_r.restart_eip : tm_ind ? IND : EIP;
assign tm_we   = tm_pf || tm_uc || tm_dl || ifetch_page_fault || tm_evt || ((tmwe_break_sim == 2'd1) ? tm_wr_ns : tm_wr);
`Z486_KEEP_NODE wire tm_iss_k = !stall_k && !tm_no && iss_py;                                              // (hubs)
assign tm_iss = tm_iss_k;
// synthesis translate_off
logic [31:0] p2i_tmi_ref;                                                                   // the former statements
logic        p2i_tmi_on = 1'b0;
longint      p2i_tmi_n[4];
initial for (int k = 0; k < 4; k++) p2i_tmi_n[k] = 0;
always @(posedge clk) begin
    if (reset_n) p2i_tmi_on <= 1'b1;
    p2i_tmi_ref <= p2i_tmi_on ? p2i_tmi_ref : TMPeIP;                                       // (in the first clocks, and in a state just loaded: as it stands)
    if (reset_n && uc_exec && (uc_dest == DEST_TMPeIP)) p2i_tmi_ref <= ((uc_source == SRC_IRF2) && !tmpeip_break_sim) ? IND : EIP;
    if (i_issue) p2i_tmi_ref <= issue_start;
    if (page_fault && pg_fault_code[1]) p2i_tmi_ref <= wr_restart_eip;
    else if ((data_page_fault && ucrd_slow_wait_r) || xl_undo_r) p2i_tmi_ref <= ucrd_restart_eip;
    else if (data_page_fault && vipt_load_slow_wait_r) p2i_tmi_ref <= vipt_load_slow_r.restart_eip;
    else if (vipt_seg_fault) p2i_tmi_ref <= vipt_load_slow_r.restart_eip;
    else if (ifetch_page_fault) p2i_tmi_ref <= EIP;
    else if (interrupt_entry && xl_kept_r && !xlevt_off_sim && !xlevt_break_sim) p2i_tmi_ref <= EIP;
    if (reset_n && p2i_tmi_on && (TMPeIP !== p2i_tmi_ref))
        $fatal(1, "P2I TMPISS MISMATCH: TMPeIP %08x, before %08x", TMPeIP, p2i_tmi_ref);
    if (reset_n) begin
        if (tm_pf || tm_uc || tm_dl) p2i_tmi_n[0] <= p2i_tmi_n[0] + 1;
        if (tm_wr) p2i_tmi_n[1] <= p2i_tmi_n[1] + 1;
        if (tm_evt) p2i_tmi_n[2] <= p2i_tmi_n[2] + 1;
        if (xl_undo_r) p2i_tmi_n[3] <= p2i_tmi_n[3] + 1;
    end
end
final $display("[z486] tmpiss coverage: a fault's address %0d, the microcode's %0d, an event behind a refused transfer %0d, a refused transfer's %0d", p2i_tmi_n[0],
               p2i_tmi_n[1], p2i_tmi_n[2], p2i_tmi_n[3]);
// P2I URST (P2i Lab, urst): what is read there, behind a read's page fault or a refused transfer, is what the former condition kept
logic [65:0] p2i_urs_ref = 66'd0;
longint      p2i_urs_n = 0, p2i_urs_r = 0;
always @(posedge clk) begin
    if (ucrd_take || (xl_keep && (xferlim_break_sim != 2'd1)))
        p2i_urs_ref <= {i.loop1 && !i.opcode[0] && !i.data32 && !loopcx_break_sim, i.loop1 && !i.opcode[0], TMPeIP, (i_first || esp_late) ? esp_start : TMPeSP};
    if (reset_n && (tm_uc || xl_undo) && ({ucrd_restart_lp, ucrd_restart_eip, ucrd_restart_esp} !== p2i_urs_ref))
        $fatal(1, "P2I URST MISMATCH: a fault goes back to %08x with ESP %08x (a LOOP %b), before %08x %08x %b", ucrd_restart_eip, ucrd_restart_esp, ucrd_restart_lp,
               p2i_urs_ref[63:32], p2i_urs_ref[31:0], p2i_urs_ref[65:64]);
    if (reset_n && tm_uc) p2i_urs_r <= p2i_urs_r + 1;
    if (reset_n && ucrd_keep && !ucrd_take) p2i_urs_n <= p2i_urs_n + 1;
end
final $display("[z486] urst coverage: a refused read's address kept %0d, faults that read the kept one %0d", p2i_urs_n, p2i_urs_r);
// synthesis translate_on

// synthesis translate_off
// P2i Lab: PUSHF / PUSHFD in real mode and V86 mode ("P2I PUSHF"). Their routine is 7F9 (eSP <-
// SIGMA and the IOPL test, jump to 7F4), 7FA (SIGMA = EFLAGS AND 00047FD7h, the delay slot), 7F4
// (the store of SIGMA, RNI) and 7F5 (its delay slot). When 7F4 executes for one of them: the
// image it stores is EFLAGS AND 00047FD7h of that moment (a flag write of the predecessor not
// yet in EFLAGS when 7FA read it would show here); SP has moved by the operand size from the
// instruction-start ESP (TMPeSP), the upper half of ESP unchanged in V86 mode; the IOPL test has
// passed (V86 mode needs IOPL 3). 7F4 and 7F5 run for PUSHF / PUSHFD only (any mode), and in real
// and V86 mode 7F5 only after 7F4. Only executed words are checked: nothing at reset or at the
// testbench's register writes after it.
logic p2i_pushf_st_r;               // 7F4 has executed since the last issue
always_ff @(posedge clk) begin
    if (!reset_n)
        p2i_pushf_st_r <= 1'b0;
    else if (uc_exec && (uc_addr == 12'h7F4))
        p2i_pushf_st_r <= 1'b1;
    else if (i_issue)
        p2i_pushf_st_r <= 1'b0;
    if (reset_n && uc_exec && ((uc_addr == 12'h7F4) || (uc_addr == 12'h7F5))) begin
        if ((i.opcode != 8'h9C) || i.has_0f)
            $fatal(1, "P2I PUSHF: word %03x executed for opcode %02x (0F %0d) at EIP %08x",
                   uc_addr, i.opcode, i.has_0f, EIP);
        else if (!pe || vm) begin
            if ((uc_addr == 12'h7F5) && !p2i_pushf_st_r)
                $fatal(1, "P2I PUSHF: delay slot 7F5 without the store 7F4 (EIP %08x)", EIP);
            if (uc_addr == 12'h7F4) begin
                if (SIGMA !== (EFLAGS & 32'h0024_7FD7))   // P2i Lab (p5): with ID
                    $fatal(1, "P2I PUSHF: stored image %08x, EFLAGS %08x (EIP %08x)",
                           SIGMA, EFLAGS, EIP);
                if (ESP[15:0] !== (TMPeSP[15:0] - (i.data32 ? 16'd4 : 16'd2)))
                    $fatal(1, "P2I PUSHF: SP %04x at the store, %04x at the start, data32 %0d (EIP %08x)",
                           ESP[15:0], TMPeSP[15:0], i.data32, EIP);
                if (vm && (ESP[31:16] !== TMPeSP[31:16]))
                    $fatal(1, "P2I PUSHF: V86 ESP upper half %04x, %04x at the start (EIP %08x)",
                           ESP[31:16], TMPeSP[31:16], EIP);
                if (vm && (EFLAGS[13:12] != 2'd3))
                    $fatal(1, "P2I PUSHF: V86 store at IOPL %0d (EIP %08x)", EFLAGS[13:12], EIP);
            end
        end
    end
end
// synthesis translate_on

//=============================================================================
// Unit 9: Address and integer datapath
//=============================================================================



// Derive control signals from ALU opcode
// INC=11000, DEC=11001, INC2=11100, DEC2=11101: all have op[4:3]==11 && op[1]==0
wire alu_update_carry = !(alu_op5[4:3] == 2'b11 && !alu_op5[1]);
assign alu_op5 = uc_alu_op_sel[6] ? i.decoded_alu_op :
                 uc_alu_op_sel[5] ? (i.cmptest_is_cmp ? ALU_CMP : ALU_AND) :
                                    uc_alu_op_sel[4:0];

// IMUL: F6.5, F7.5, 0FAF, 69, 6B; MUL: F6.4 and F7.4.
wire is_signed_mul = i.mul_signed;
wire clear_rf = (i_rni_delay && (!instr_eip_written || evfix_off_sim[4]) &&                              // P2i Lab (rfkeep): not behind 20F
                 i.boundary_action != BOUNDARY_ACTION_PRESERVE_RF) ||
                ((recipe_rni || rmw2_rni) && uc_exec);                                       // (rmw2)

// synthesis translate_off
// Reference: the ALU op from the raw ALU/jump field.
function automatic [4:0] map_alu_op(input [6:0] uc_op);
begin
    casez (uc_op)
        ALUJMP_ALU,
        ALUJMP_INCDEC: map_alu_op = i.decoded_alu_op;
        ALUJMP_SHIFT1: map_alu_op = ALU_PASS;
        ALUJMP_CMPTST: map_alu_op = i.cmptest_is_cmp ? ALU_CMP : ALU_AND;
        ALUJMP_SZ_EXT: map_alu_op = i.decoded_alu_op;
        ALUJMP_AND:    map_alu_op = ALU_AND;
        ALUJMP_OR:     map_alu_op = ALU_OR;
        ALUJMP_XOR:    map_alu_op = ALU_XOR;
        ALUJMP_SIGN:   map_alu_op = ALU_SIGN;
        ALUJMP_ADD:    map_alu_op = ALU_ADD;
        ALUJMP_ADC:    map_alu_op = ALU_ADC;
        ALUJMP_SUB:    map_alu_op = ALU_SUBT;
        ALUJMP_CMP:    map_alu_op = ALU_CMP;
        ALUJMP_SHIFT,
        ALUJMP_USTEP_AAD_SHIFT,
        ALUJMP_SHIFT2: map_alu_op = ALU_PASS;
        ALUJMP_PASS2:  map_alu_op = ALU_PASS2;
        ALUJMP_AAAAAS: map_alu_op = i.decoded_alu_op;
        ALUJMP_BITS16: map_alu_op = ALU_PASS;
        ALUJMP_DAADAS: map_alu_op = i.decoded_alu_op;
        ALUJMP_PASS,
        ALUJMP_JMP,
        ALUJMP_NOPMOVE: map_alu_op = ALU_PASS;
        ALUJMP_SERECO: map_alu_op = i.decoded_alu_op;
        default: map_alu_op = ALU_PASS;
    endcase
end
endfunction
always_ff @(posedge clk)
    if (reset_n && (^uc_aluop_shift !== 1'bx) && (alu_op5 !== map_alu_op(uc_aluop_shift)))
        $fatal(1, "ALU OP SELECT MISMATCH: %h vs %h", alu_op5, map_alu_op(uc_aluop_shift));
// synthesis translate_on

// P2i Lab (fptr, 2026-12-10): a direct load records the x87 pointers in its overlay's first word,
// but its transport (x87_direct_active) ends when the operand is taken, which can come while that
// word still waits on a memory stall (stall_ucrd): it then executed with x87_direct_active = 0 and
// the pointers stayed those of the instruction before (seen after FNINIT, MOV ES, MOV DI). The
// load is remembered until the next instruction issues (or a fault, interrupt or flush).
// (umx: from the cycle its operand is taken, the transport no longer stalled: a load that waits
// for the FPU and falls back to the 80386 routine, an error pending, records nothing, and the
// routine's #MF sees the faulting instruction's pointers, as on a 486; p2i_x87_fptr case 20B.)
logic x87_dload_r;
always_ff @(posedge clk)
    if (!reset_n || i_issue || gp_fault_trigger || page_fault || interrupt_entry || q_flush_be)
        x87_dload_r <= 1'b0;
    else if (x87_direct_active && !stall_x87_direct)
        x87_dload_r <= 1'b1;

// P2i Lab (slotown, timing only, both cores, 2026-12-25): THE DELAY SLOT'S MARK BESIDE THE ADDRESS'S TERMS. Whether the delay slot's word runs and is not stale (dly_gpr_live) came
// from the sequencer and from the recipes through two gates and two ways of 1.5 to 2 ns in front of the address's sum: the slowest path of a compile (-5.11 ns at 110 MHz). The sum counts
// at an issue only, and beside an issue the word in EX is a live delay slot exactly if the clock that loaded it ran an instruction's last word, port A gave the word (pb_slot: port B
// gives the next instruction's first one in a dead slot's place), and the slot has work: a register of its own, loaded with the word, beside the adder. The registers' values
// (ea_base_value) keep the old mark: a three-term address adds them up in a clock without an issue. Check "P2I SLOTOWN": the two are one at every issue beside a word that writes a
// register. +p2i_slotown_break=N (simulation only, broken versions for it): 1, port B's word counts too; 2, a slot without work.
logic [1:0] slotown_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_slotown_break=%d", slotown_break_sim)) slotown_break_sim = 2'd0;
// synthesis translate_on
(* preserve, dont_merge *) reg dly_own_r = 1'b0;
always_ff @(posedge clk)
    if (!reset_n)
        dly_own_r <= 1'b0;
    else if (microcode_rom_ce)
        dly_own_r <= uc_exec_ns && i_rni_iss && uc_active && !i_rni_delay && (!instr_eip_written || (uc_addr == UADDR_RPTI_RNI)) &&
                     !(recipe_state.hardwired && !recipe_state.slot_has_work && (slotown_break_sim != 2'd2)) && !(pb_slot && (slotown_break_sim != 2'd1));
// synthesis translate_off
longint p2i_slo_n [0:2] = '{default: 0};
always @(posedge clk) if (reset_n && (dly_gpr_w_pre_r != 4'd0)) begin
    if (i_issue && (dly_own_r !== dly_gpr_live))
        $fatal(1, "P2I SLOTOWN MISMATCH: an instruction issues beside the word %03x: a delay slot that writes register %0d, for the address's sum %b, for the registers' values %b", uc_addr,
               dly_gpr_sel_pre_r, dly_own_r, dly_gpr_live);
    if (i_issue && dly_own_r)                      p2i_slo_n[0] <= p2i_slo_n[0] + 1;
    if (i_issue && !dly_own_r)                     p2i_slo_n[1] <= p2i_slo_n[1] + 1;
    if (!i_issue && (dly_own_r !== dly_gpr_live))  p2i_slo_n[2] <= p2i_slo_n[2] + 1;
end
final $display("[z486] slotown coverage: issues beside a delay slot's write %0d, beside another word's %0d; clocks without an issue in which the marks differ %0d", p2i_slo_n[0],
               p2i_slo_n[1], p2i_slo_n[2]);
// synthesis translate_on

data_unit data_unit_inst (
    // Clock and reset
    .clk(clk),
    .reset_n(reset_n),
    // Microsequencer: current microword fields and E-stage enables
    .exec(uc_exec),
    .shift_exec(uc_exec_shift),
    .shift_exec_ns(uc_exec_ns),           // P2i Lab (shplain): the same if nothing stalls
    .pipeline_advance(!stall),
    .repeat_active(repeat_active),
    .aluop(uc_aluop),
    .alu_operation(alu_op5),
    .update_arch_flags(alu_update_flags),
    .update_carry(alu_update_carry),
    .dest(uc_dest),
    .source_field(uc_source_shift),
    .source_live(uc_source),
    .alu_source(uc_alu_src_shift),
    .alu_source_live(uc_alu_src),
    .fpu_f8(uc_fpu_f8),
    .alu_src_pre(uc_alu_src_pre),         // P2i Lab (alusrc)
    .gpd_pre(uc_wdst[14:11]),                      // P2i Lab (gpdst)
    .recipe_rni_mem(recipe_state.hardwired && uc_active && (i_rni_own || direct_wb_retire) && !rmw_fallback_delay_r),
    .src_pre(uc_src_pre),                 // P2i Lab (srcsel)
    .irf_ix(irf_ix),                      // P2i Lab (irfix)
    .src_ix(uc_src_ix),                   // P2i Lab (srccpy)
    .src_tree(uc_src_tree),
    .alu_ix(uc_alu_ix),                   // P2i Lab (alucpy)
    .alu_tree(uc_alu_tree),
    .iv_pre(uc_ivs),                      // P2i Lab (ivsrc)
    .iv_m16(iv_m16),
    .ind_delta(IND_DELTA),
    .iv_a(iv_a),
    .iv_b(iv_b),
    .iv_xa(iv_xa),
    .iv_xb(iv_xb),
    .shift_aluop(uc_aluop_shift),
    .shift_sigma_sel(uc_shift_sigma_sel),
    .shift_source_class(uc_shift_source_class),
    .shift_src_oh(uc_shift_src_oh),       // P2i Lab (shsrc)
    .shift_alu_oh(uc_shift_alu_oh),       // P2i Lab (shalu)
    .shift2_source(uc_shift2_source),
    .shift_is_shift2(uc_is_shift2),
    .shift_captured(uc_shift_captured),
    .shift_pre(uc_shift_pre),
    .shift2_capture_ce(microcode_rom_ce),
    .shift2_next_valid(uc_next_captures_shift_source),
    .shift2_next_source_a(uc_next_a_shift2_source),
    .shift2_next_source_b(uc_next_b_shift2_source),
    .shift2_next_sel_b(sh2a_break_sim),                                // P2i Lab (sh2a): 0
    .shift_next_a({uc_next_a[36:31], uc_next_a[23:11]}),               // P2i Lab (shcap)
    .recipe_rni_own(recipe_state.hardwired && uc_active && (i_rni_own || branch_ustep_rni) && !rmw_fallback_delay_r),            // P2i Lab (gprlast)
    .shift_uc_carry(uc_shift_uc_carry),
`ifdef P2I_CORE_FAST
    .sh1c_fw(sh1c_fw_r),                // P2i Lab (sh1c): the word in q is a one-word shift's
    .sh1c_np(sh1c_np_r),                // P2i Lab (shplain): and what it asks of the packing
    .sh1c_rt(sh1c_rt_r),
    .sh1c_sg(sh1c_sg_r),
    .shp_np(shp_np_r),                  // P2i Lab (shfold)
    .shp_en(shp_en_r),
`endif
    // Event control: instruction lifecycle, faults and interrupt delivery
    .instr_start(iss_du),               // P2i Lab (isscopy)
    .instr_start_jcc(iss_jd), .instr_start_rx(iss_rx),      // P2i Lab (issown)
    .instr_start_ns(iss_sup),           // P2i Lab (sigsel; sgsup)
    .uc_active(uc_active),
    .halted(halted),
    .ifetch_page_fault(ifetch_page_fault),
    .interrupt_entry(interrupt_entry),
    .any_fault(any_fault_r),
    .clear_rf(clear_rf),
    .set_rf(dbg_set_rf),
    .gate_detect(gate_detect_now),
    .gate_detect_ns(gate_detect_cond && uc_exec_ns),        // P2i Lab (sigsel)
    .flags_backup_active(flags_backup_active),
    .wr_take(wr_restart_take),
    .wr_fault(page_fault && pg_fault_code[1]),
    // Decoder: EX and D2 instruction, operand sizes, stack-operation class (ispval)
    .instr(i),
    .next_instr(i_bus),
    .op_size(op_size_du),
    .op_size_sh(op_size_sh),            // P2i Lab: op_size_du's copies (shifter, ALU-source read)
    .op_size_sc(op_size_sc),            // P2i Lab (shpre)
    .op_size_rd(op_size_rd),
    .opsz_ce(opsz_ce), .opsz_iss(opsz_iss), .opsz_exec(opsz_exec),          // P2i Lab (capsz)
    .srcreg_size(srcreg_size_src),
    .op_size_src(op_size_src),
    .srcreg_size_src(srcreg_size_src),
    .is_dword(is_dword),
    .is_signed_mul(is_signed_mul),
    .stack_op(i_bus.stack_op),
    .stack_dir(i_bus.stack_dir),
    .stack_data32(i_bus.data32),
    .stack32(desc_cache[SEG_SS].D_B),
    // Hardwired control: recipe state and deferred recipe commits
    .recipe_rni(recipe_rni),
    .recipe_rni_nk(recipe_rni_nk),          // P2i Lab (mwnk)
    .recipe_state(recipe_state),
    .recipe_commit_cancel(any_fault_issue),
    .gwl_go(exc_gw),                        // P2i Lab (gwlane): exec and recipe_commit_cancel once more
    .gwl_fx(afi_gw),
    .first_lim(i_first && i_code_limit_r && !firstlim_off_sim),      // P2i Lab (firstlim)
    .older_commit_cancel(data_page_fault),       // P2i Lab (oldc)
    .recipe_shift_write(recipe_shift_write),
    .recipe_shift_esp(recipe_shift_esp),
    .recipe_shift_data(recipe_shift_data),
    .recipe_memory_write(recipe_mem_write),
    // Load pipeline: registered VIPT load write-back into the register file
    .load_wb_valid(vipt_load_wb_valid_r),
    .load_issue(vipt_issue_load),
    .load_pipe_flush(q_flush_be || any_fault || interrupt_entry),      // P2i Lab (ret1)
    .load_wb_dst(vipt_load_wb_dst_r),
    .load_wb_woh(vipt_load_wb_woh_r),            // P2i Lab (splitw)
    .load_wb_size(vipt_load_wb_size_r),
    .load_wb_data(vipt_load_wb_data),
    .load_wb_is_alu(vipt_load_wb_is_alu_r),
    .load_wb_fwd_mask(vipt_load_wb_fwd_mask_r),
    .load_wb_fwd_v(vipt_load_wb_fwd_v_r),                         // P2i Lab (eatwo)
    .load_wb_fwd_ix(vipt_load_wb_fwd_ix_r),
    .load_wb_fwd_vc(vipt_load_wb_fwd_vc_r),                       // P2i Lab (ldeq)
    .load_wb_alu_op(vipt_load_wb_alu_op_r),
    .load_wb_noreg(vipt_load_wb_noreg_r),
    .load_wb_rev(vipt_load_wb_rev_r),
    .load_wb_kcf(vipt_load_wb_kcf_r), .load_wb_st_data(load_wb_st_data),                                  // P2i Lab (rmw1)
    .load_alu_dst_capture(vipt_load_alu_dst_capture),
    .load_alu_dst_capture_dst(vipt_load_alu_dst_capture_dst),
    .load_alu_dst_capture_size(vipt_load_alu_dst_capture_size),
    .load_alu_dst_capture_data(vipt_load_alu_dst_capture_data),
    .load_cap_ex(vipt_load_capx),                           // P2i Lab (wbcap)
    .load_cap_w2(vipt_load_capw2),             // P2i Lab (capw)
    .load_cap_oh(vipt_load_cap_oh),            // P2i Lab (capreg)
    .load_cap_oh2(vipt_load_cap_oh2),          // P2i Lab (ckl)
    .load_cap_raw(dcache_vipt_resolve_data),
    .load_cap_byt(dcache_vipt_res_ba),         // P2i Lab (hvfold)
    .load_cap_lane(vipt_load_ex_r.lane),
    .load_cap_msize(vipt_load_ex_r.mem_size),
    .load_cap_sx(vipt_load_ex_r.result_kind == LOAD_RESULT_SIGN_EXTEND),
    .load_cap_slow(vipt_load_caps_data),
    .load_cap_fk(vipt_load_capk),                           // P2i Lab (capmis)
    .load_cap_fil(vipt_load_capf),
    .load_cap_oth(vipt_load_capo),
    .load_alu_dst_capture_imm(vipt_load_alu_dst_capture_imm),
    .load_alu_dst_capture_immval(vipt_load_alu_dst_capture_immval),
    // Shorters (US5142635): bypasses around the register file
    .dly_gpr_forward(dly_gpr_forward),
    .dly_gpr_mask({8{dly_gpr_live}} & dly_gpr_oh_pre_r),             // P2i Lab (hzmask)
    .dly_src(uc_dly_source),                      // P2i Lab (eafwd)
    .eflags_fwd(eflags_fwd),
    .branch_condition_true(branch_condition_true),
    .branch_condition_be(branch_condition_be),
    // Segmentation: I-bus base/index reads and address registers
    .ea_base(ea_base_ref),
    .ea_index(ea_index_ref),
    .ea_vk(ea_vk),                             // P2i Lab (eavld)
    .ea_base_cmp(ea_base_cmp),                   // P2i Lab (eafold)
    .ea_index_cmp(ea_index_cmp),
    .ea_sel_b(ea_sel_b),                         // P2i Lab (easel)
    .ea_sel_x(ea_sel_x),
    .ea_disp(d2_disp),                           // P2i Lab (eadisp)
    .ea_base_value(ea_base_value),
    .ea_index_value(ea_index_value),
    .ea_base_sum(ea_base_sum),                   // P2i Lab (eahit)
    .ea_index_sum(ea_index_sum),
    .ea_partial(ea_partial),
    .ea_split(d2_split_use),
    .ea_a16(ea_a16),                             // P2i Lab (linsel)
    .dly_live(dly_gpr_live),
    .dly_own(dly_own_r),                         // P2i Lab (slotown)
    .dly_w(dly_gpr_w_pre_r),
    .forwarded_esp(forwarded_esp),
    .esp_k({esp_is_sig, esp_is_new}),                       // P2i Lab (sgesp)
    .esp_new(esp_new),
    .pend_write_mask(pend_write_mask),
    .ldf_commit(ldf_tail),
    .fmv_tmpb(uc_fmv_rd),                                    // P2i Lab (fmv)
    .fmv_tmpc(uc_fmv_wr),
    .fmv_count(uc_fmv_ind || (uc_fmv_rd && uc_fmv_sub1) || uc_fst_wr),                      // (fst)
    .fst_rep(fst_enter_r && (fst_break_sim != 4'd1)),        // P2i Lab (fst)
    .scd_word(uc_scd_t),                                     // P2i Lab (scd)
    .scd_ok(scd_ok),
    .scd_hit(scd_hit),
    .scd_idx(scd_idx_r),
    .scd_sub(scd_sub),
    .scd_nodec(scd_nodec_r),
    .ldf_sigma(ldf_commit || (ldf_w_commit && !ldf_w_gate_r)),
    .ldf_sigma_ns(uc_exec_ns && (ldf_slot_r || (ldf_wslot_r && !ldf_w_gate_r))),       // P2i Lab (sigsel)
    .x87_reg_commit(uc_exec && i_first && !(i_code_limit_r && !xlim_break_sim[0]) && x87_direct_reg_taken &&      // (xlim)
                    (i.ucode_action == RECIPE_ACTION_X87_OVERLAY)),
    .x87_dl_commit(vipt_x87_go && (dl_break_sim != 3'd5)),                  // P2i Lab (dl)
    // (the pointers once: not with the second double word of an m64 store)
    // P2i Lab (fptr, 2026-12-10): when the store word executes. The result's arrival
    // (x87_store_opr_commit) comes while store_hold stalls that word, and the data unit takes
    // these commits only in an executing cycle: a direct store recorded nothing.
    // (P2i Lab, st8: not by a store word that does nothing but redirect)
    .x87_store_commit(uc_exec && (uc_dest == DEST_USTEP_X87_STORE) && x87_direct_taken && !x87_st4_void),
    // (P2i Lab, fint: an m16 integer form with its command word)
    .x87_load_commit((uc_exec && i_first && (x87_direct_active || x87_dload_r) &&
                      (i.ucode_action == RECIPE_ACTION_X87_OVERLAY)) || (uc_exec && x87_m16_commit)),
    .x87_reg_ns(i_first && !(i_code_limit_r && !xlim_break_sim[0]) && x87_direct_reg_taken &&                       // P2i Lab (ptrlast): the same without uc_exec
                (i.ucode_action == RECIPE_ACTION_X87_OVERLAY)),
    .x87_mem_ns(((uc_dest == DEST_USTEP_X87_STORE) && x87_direct_taken && !x87_st4_void) ||
                (i_first && (x87_direct_active || x87_dload_r) && (i.ucode_action == RECIPE_ACTION_X87_OVERLAY)) || x87_m16_commit),
    .ind(IND),
    .ea(ea_reg),
    // Segmentation and protection: selectors, descriptor and protection sources
    .es(ES),
    .cs(CS),
    .ss(SS),
    .ds(DS),
    .fs(FS),
    .gs(GS),
    .ldtr(LDTR),
    .tr(TR),
    .seg_reg_sel(i.seg_reg_sel),
    .desc_raw_hi(desc_raw_hi),
    .slctr(SLCTR),
    .protun(PROTUN),
    .pe(pe),
    .cpl(cpl),
    .protection_source_value(protun_write_value),
    .protection_source_low16_nonzero(protun_write_low16_nonzero),
    .cs_source_value(cs_source_value),
    // Cache and bus unit: memory operand in (R bus) and write data out
    .opr_r(OPR_R),
    .opr_w(OPR_W),
    // Control registers and restart state read as microcode sources
    .eip(EIP),
    .cr0(CR0),
    .cr2(cr2_src),                          // P2i Lab (p5): CR2, or what the Pentium's routines read in its place
    .dr6(DR6),
    .dr7(DR7),
    .tmpeip(TMPeIP),
    .tmpesp(TMPeSP),
    // Register file, internal registers and flags (datapath state)
    .eax(EAX),
    .ecx(ECX),
    .edx(EDX),
    .ebx(EBX),
    .esp(ESP),
    .esp16_keep(esp16_keep), .esp16_sig(esp16_sig), .esp16_ld(esp16_ld),             // P2i Lab (roomq)
    .esp32_ld(esp32_ld),                       // P2i Lab (xdown)
    .esp32_ai(esp32_ai), .esp32_bp(esp32_bp),   // P2i Lab (espold)
    .esp_start(esp_start), .esp_late(esp_late), .load_wb_ret(ret_wb),                // P2i Lab (espst)
    .ebp(EBP),
    .esi(ESI),
    .edi(EDI),
    .tmpc(TMPC),
    .tmpg(TMPG),
    .countr(COUNTR),
    .eflags(EFLAGS),
    .uc_flags(uc_flags),
    .flags_backup(FLAGSB),
    // E-stage results
    .sigma(SIGMA),
    .alu_result(alu_result),
    .shift_result(shift_result),
    .muldiv_result(muldiv_result),
    .div_overflow(div_overflow),
    .div_overflow_ns(div_overflow_ns),
    .alu_src(alu_src),
    .alu_src_hold(alu_src_r),
    .source_value_live(source_value_live),
    .alu_source_value_live(alu_src_data),
    .seg_sval(seg_sval),                     // P2i Lab (segsrc)
    .seg_tval(seg_tval),
    .dest_value(dest_value)
);

// Debug tap (read by tb_z486 hierarchically; not used in the core).
wire use_shifter_result = (uc_aluop == ALUJMP_SHIFT2) ||
                          (uc_aluop == ALUJMP_SHIFT) ||
                          (uc_aluop == ALUJMP_USTEP_AAD_SHIFT);


//=============================================================================
// Unit 10: x87 Coprocessor
//=============================================================================

// P2i Lab: FNSTSW AX (DF E0) has its own direct path (the status word, no command).
wire x87_fnstsw_ax = !i_bus.has_0f && (i_bus.opcode == 8'hDF) && (i_bus.modrm == 8'hE0);
// FNSTCW m16 (D9 /7) and FNSTSW m16 (DD /7) take the same path and write the word;
// FLDCW m16 (D9 /5) posts its command with the word the microcode has read.
wire x87_fnst_m16  = !i_bus.has_0f && (i_bus.modrm[7:6] != 2'b11) && (i_bus.modrm[5:3] == 3'd7) &&
                     ((i_bus.opcode == 8'hD9) || (i_bus.opcode == 8'hDD));
wire x87_fldcw     = !i_bus.has_0f && (i_bus.modrm[7:6] != 2'b11) && (i_bus.modrm[5:3] == 3'd5) &&
                     (i_bus.opcode == 8'hD9);
// P2i Lab (fint, 2026-12-16): FILD m16 (DF /0) and the integer arithmetic with an m16 operand (DE /0-7) go the same way
// (x87_unit.sv direct_m16); FILD m64 (DF /5) goes as FLD m64. +p2i_fint_off (simulation): their 80386 routines, as before.
wire x87_m16int    = !i_bus.has_0f && (i_bus.modrm[7:6] != 2'b11) &&
                     ((i_bus.opcode == 8'hDE) || ((i_bus.opcode == 8'hDF) && (i_bus.modrm[5:3] == 3'd0)));
wire x87_m64int    = !i_bus.has_0f && (i_bus.modrm[7:6] != 2'b11) && (i_bus.opcode == 8'hDF) && (i_bus.modrm[5:3] == 3'd5);
logic fint_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_fint_off")) fint_off_sim = 1'b1;
longint p2i_fint_n [0:3];              // the m16 forms issued, gone direct; the FILD m64 issued, gone direct
logic   p2i_fint_m16_r = 1'b0, p2i_fint_m64_r = 1'b0;
initial for (int k = 0; k < 4; k++) p2i_fint_n[k] = 0;
always @(posedge clk)
    if (reset_n) begin
        if (i_issue) begin
            p2i_fint_m16_r <= x87_m16int;
            p2i_fint_m64_r <= x87_m64int;
            if (x87_m16int) p2i_fint_n[0] <= p2i_fint_n[0] + 1;
            if (x87_m64int) p2i_fint_n[2] <= p2i_fint_n[2] + 1;
        end else if (uc_exec && i_first) begin
            p2i_fint_m16_r <= 1'b0;
            p2i_fint_m64_r <= 1'b0;
        end
        if (uc_exec && i_first && p2i_fint_m16_r && x87_direct_taken) p2i_fint_n[1] <= p2i_fint_n[1] + 1;
        if (uc_exec && i_first && p2i_fint_m64_r && x87_direct_taken) p2i_fint_n[3] <= p2i_fint_n[3] + 1;
    end
final $display("[z486] fint coverage: m16 integer operands issued %0d, direct %0d; FILD m64 issued %0d, direct %0d",
               p2i_fint_n[0], p2i_fint_n[1], p2i_fint_n[2], p2i_fint_n[3]);
// synthesis translate_on

// P2i Lab: the direct x87 paths decide at the issue, and the issue overlaps the last word of the
// instruction before. When that word writes CR0 (LMSW, CLTS, MOV CR0, a task switch) the issue still
// sees CR0 before the write: the x87 instruction then takes its 80386 routine, whose test reads the
// new CR0 (#NM when TS or EM is set, as on a 486).
wire x87_cr0_ok    = !CR0[3] && !CR0[2] && !x87_off && (!uc_wr_cr0 || ts_race_off_sim);             // (dlm: the word's own register)
// synthesis translate_off
// P2I WRCR0 (dlm): the register beside the word against the word
always @(posedge clk)
    if (reset_n && (^uc_dest !== 1'bx) && (uc_wr_cr0 !== (uc_dest == DEST_CR0)))
        $fatal(1, "P2I WRCR0 MISMATCH: word %03x, destination %02x, its register %b", uc_addr, uc_dest, uc_wr_cr0);
// synthesis translate_on

logic       x87fill_break1_sim = 1'b0;
wire        x87_fill_sel = ucrd_x87_fill && !x87fill_break1_sim;
// synthesis translate_off
// P2i Lab (x87fill): the dword of a fill comes to a read that waits for it (+p2i_x87fill_break=1:
// x87_unit takes other data)
initial begin
    automatic logic [3:0] n;
    if ($value$plusargs("p2i_x87fill_break=%d", n)) x87fill_break1_sim = (n == 4'd1);
end
always @(posedge clk)
    if (reset_n && ucrd_x87_fill && !(x87.direct_active && x87.direct_issued_r && !x87.direct_crossing_r))
        $display("P2I X87FILL MISMATCH at %0t: the fill's dword with no read waiting (active %0d issued %0d crossing %0d)",
                 $time, x87.direct_active, x87.direct_issued_r, x87.direct_crossing_r);
// synthesis translate_on
x87_unit #(.ENABLE_X87(ENABLE_X87)) x87 (
    .clk(clk),
    .reset_n(reset_n),
    .req_valid(x87_req_selected),
    .req_rq(dcache_rq_x87),                  // P2i Lab (dlm)
    .req_data_port(x87_req_data_port),                 // P2i Lab (x87be)
    .req_write(x87_req_write),
    .req_be(x87_req_be),
    .req_wdata(x87_req_wdata),
    .req_accepted(x87_req_accepted),
    .req_complete(x87_req_complete),
    .req_read_complete(x87_read_complete),
    .req_rdata(x87_rdata),
    .direct_launch(iss_fp),             // P2i Lab (isscopy)
    .first_lim(i1_lim_r && !xlim_break_sim[0]),                               // P2i Lab (xlim, firstq)
    .direct_candidate(x87_direct_candidate && !d2_dl),                       // (dl)
    .dl_go(vipt_x87_go), .dl_any(vipt_x87_any), .dl_data(vipt_load_wb_data),      // P2i Lab (dl): an m32 form as a direct load
    .dl_flt(vipt_seg_fault), .dl_mode(dl_mode), .dl_room(dl_room),
    .direct_allowed(x87_cr0_ok && !(fint_off_sim && (x87_m16int || x87_m64int))),      // (fint_off_sim: 0 in the chip)
    .direct_fop(i.fop),
    .direct_reg((i_bus.modrm[7:6] == 2'b11) && !x87_fnstsw_ax),
    .direct_status(x87_fnstsw_ax || x87_fnst_m16),
    .status_word(uc_active && uc_xw[4]),                      // (xwpre)
    .direct_ldcw(x87_fldcw || x87_m16int),
    .direct_m16(x87_m16int),                        // P2i Lab (fint)
    .m16_commit(x87_m16_commit),
    .ldcw_word(uc_active && uc_xw[5]),                      // (xwpre)
    .ldcw_go(uc_active && uc_xw[5] && !stall_mem),                      // (xwpre)
    // (P2i Lab: with DB /7, FSTP m80; fist64, 2026-12-11: with DF /7, FISTP m64, which takes the
    // m64 store overlay: x87_unit's st_int counts it as an integer store)
    .direct_store((i_bus.modrm[7:6] != 2'b11) &&
                  ((((i_bus.opcode == 8'hD9) || (i_bus.opcode == 8'hDB) || (i_bus.opcode == 8'hDD)) &&
                    ((i_bus.modrm[5:3] == 3'd2) || (i_bus.modrm[5:3] == 3'd3))) ||
                   (((i_bus.opcode == 8'hDB) || (i_bus.opcode == 8'hDF)) && (i_bus.modrm[5:3] == 3'd7)))),
    // (the m64 and the m80 forms: their overlays need the fpu64 x87)
    .direct_store64((i_bus.modrm[7:6] != 2'b11) &&
                    (((i_bus.opcode == 8'hDD) &&
                      ((i_bus.modrm[5:3] == 3'd2) || (i_bus.modrm[5:3] == 3'd3))) ||
                     (((i_bus.opcode == 8'hDB) || (i_bus.opcode == 8'hDF)) && (i_bus.modrm[5:3] == 3'd7)))),
    .store2_word(uc_active && uc_xw[3]),                      // (xwpre)
    .store2_go(uc_active && uc_xw[3] && !stall_mem),                      // (xwpre)
    .direct_data32(i_bus.data32),
    // (the forms read in several double words: m64 (fint: DF /5 FILD m64 too), and DB /5 FLD m80)
    .direct_m64((i_bus.modrm[7:6] != 2'b11) &&
                ((i_bus.opcode == 8'hDC) || ((i_bus.opcode == 8'hDD) && (i_bus.modrm[5:3] == 3'd0)) ||
                 (((i_bus.opcode == 8'hDB) || (i_bus.opcode == 8'hDF)) && (i_bus.modrm[5:3] == 3'd5)))),
    .direct_m80((i_bus.modrm[7:6] != 2'b11) && (i_bus.opcode == 8'hDB) &&
                (i_bus.modrm[5:3] == 3'd5)),
    .load2_word(uc_active && uc_xw[0]),                      // (xwpre)
    .load3_word(uc_active && uc_xw[1]),                      // (xwpre)
    .load3_go(uc_active && uc_xw[1] && !stall_mem),                      // P2i Lab (x80)
    .store_word(uc_active && uc_xw[2]),                      // (xwpre)
    .store_go(uc_active && uc_xw[2] && !stall_mem),                      // (xwpre)
    .act_x(uc_active), .xw_x(uc_xw[5:2]),                                // P2i Lab (x87act)
    .store_opr_commit(x87_store_opr_commit),
    .store_opr_data(x87_store_opr_data),
    .store_hold(x87_store_hold),
`ifdef P2I_CORE_FAST
    .direct_st4(issue_entry == UADDR_X87_ST4),      // P2i Lab (st4): a short m32 store issues,
    .direct_st8((issue_entry == UADDR_X87_ST8) || (issue_entry == UADDR_X87_ST10)),      // P2i Lab (st8): ...or a short m64 store (x80: or m80)
    .direct_st10(issue_entry == UADDR_X87_ST10),    // P2i Lab (x80)
`else
    .direct_st4(1'b0),
    .direct_st8(1'b0),
    .direct_st10(1'b0),
`endif
    .st8_fit(st8_fit),                      // P2i Lab (st8): its eight bytes, checked by B40, are in one page and one segment
    .st10_fit(st10_fit),                    // P2i Lab (x80): its ten bytes
    .st8_split(x87_st8_split),              // P2i Lab (st8): else B41 goes on at A03
    .iss_fop(i_bus.fop),                    // ...its command,
    .st4_exec(uc_exec),                     // ...the word in execution is over,
    .st4_void(x87_st4_void),
    .st4_fwd(x87_st4_fwd),
    .st4_data(x87_st4_data),
    .direct_taken(x87_direct_taken),
    .direct_reg_taken(x87_direct_reg_taken),
    .direct_reg_go(x87_reg_go),             // P2i Lab (x87sl)
    .direct_mem_go(x87_mem_go),
    .direct_reg_dq(x87_reg_dq),             // P2i Lab (xrr)
    .direct_reg_iss(x87_reg_iss),           // P2i Lab (rgiss)
    .direct_active(x87_direct_active),
    .direct_mem_req(x87_direct_mem_req),
    .direct_iss_req(x87_iss_req),           // P2i Lab (xrd1)
    .direct_iss_take(x87_iss_taken),
    .direct_iss_fill(x87_iss_fill),         // P2i Lab (x87fill)
`ifdef P2I_CORE_FAST
    .m64x_iss((issue_entry == UADDR_X87_M64X) || (issue_entry == UADDR_X87_LD10)),       // P2i Lab (m64y; x80)
`else
    .m64x_iss(1'b0),
`endif
    .direct_iss_wide(x87_iss_wide),
    .direct_iss_xgo(x87_iss_xgo),
    .direct_wide_fast(x87_wide_fast),
    .direct_chk(x87_direct_chk),
    .direct_unread(x87_direct_unread),         // P2i Lab (limx)
    .chk_en(mem_op_eligible),               // P2i Lab (xrd1 (chk))
    .direct_stall(stall_x87_direct),
    .direct_stall_p(x87_stall_p),               // P2i Lab (stallx)
    .direct_stall_rom(stall_x87_rom),           // P2i Lab (bndlast)
    .m64x_entry(x87m64x_r),                 // P2i Lab (m64x)
    .direct_wide(x87_direct_wide),
    .wide_hit(ucrd_x87w_hit),
    .wide_lo(ucrd_x87w_lo),
    .m64x_split(x87_m64x_split),
    .mem_accepted(mem_accepted),
    .mem_addr_low(ind_linear[1:0]),
    .mem_read_complete(mem_read_complete || (ucrd_hit && ucrd_x87_r) || ucrd_x87_fill),
    .mem_servicing(mem_servicing),
    .mem_rdata(x87_fill_sel ? dcache_vipt_fill_resp_data :    // P2i Lab (x87fill)
               (ucrd_hit && ucrd_x87_r) ? dcache_vipt_resolve_data : dcache_rdata),
    .op_normal(dcache_rdata_normal),        // P2i Lab (xdir)
    .op_bus(dcache_rd_bus),                 // P2i Lab (opnrm)
    .op_din(dcache_rd_din),
    .op_cache(dcache_rd_cache),
    .op_probe(dcache_vipt_resolve_data),
    .op_fill(dcache_vipt_fill_resp_data),
    .op_sel({ucrd_x87_fw, ucrd_x87_r && ucrd_x87_v}),
    .split_rdata(OPR_R),
    .cancel(gp_fault_trigger || page_fault || interrupt_entry || q_flush_be),      // P2i Lab (ret1)
    .cancel_x(x87_cnx),                     // P2i Lab (xcanc; limlast): a fault, an interrupt or a flush, but not the one by the word in EX
    .cancel_o(x87_cnx_o),                   // P2i Lab (poplim): the same without the segment's limit check
    .abort(gp_fault_trigger || page_fault || interrupt_entry),
    .abort_lim(seg_lim_p), .abort_lim_on(gp_lim_en), .abort_oth(flt_oth || interrupt_entry),       // P2i Lab (limlast): the same in its parts
    .int_pending(interrupt_pending),
    .x87_ne(CR0[5]),                        // P2i Lab (mfx): CR0.NE for the x87's #MF cancel
`ifdef P2I_CORE_486
    // P2i Lab (t486, 2026-12-05): the 486 core's rate is never 0 (DX-33 or DX2-66: z486_mister.sv
    // pace_sel), and the FPU-off switch (a 486SX, taken at reset) leaves it as it is: no command
    // reaches fpu_core then, and the pacer reads the FPU only with fpu_on (!x87_off). Synthesis thus
    // sees an FPU rate that is never 0 and drops the FPU's paths for the Fast setting (t_rate 0:
    // R10's FXCH renaming, R19's commands taken in the last state) from the 486 core.
    .t_rate(pace_x87_native ? 17'd0 : pace_rate),
`else
    .t_rate((x87_off || pace_x87_native) ? 17'd0 : pace_rate),
`endif
    .t_credit(pace_fpu_credit),
    .t_extra(pace_fpu_extra),
    .t_take(pace_fpu_take),
    .t_take_v(pace_fpu_take_v),
    .t_over(pace_fpu_over),
    .t_over_v(pace_fpu_over_v),
    .t_lim(pace_fpu_lim),
    .t_lim_grow(pace_fpu_lim_grow),
    .t_ecross(pace_fpu_ecross),
    .t_hold(pace_fpu_hold),
    .t_wait(pace_fpu_wait),
    .t_pend(pace_fpu_pend),
    .t_late(pace_fpu_late),
    .busy_n(x87_busy_n),
    .quiet(x87_quiet),                  // P2i Lab (wait1)
    .pereq(x87_pereq),
    .error_n(x87_error_n),
    .debug_state(dbg_x87_state)
);

// synthesis translate_off
// P2i Lab (simulation, +x87_fb_stats): the ESC instructions by class, counted at their issue,
// then at their first word (the overlay's decision word) as direct or as a fallback to the
// 80386 routine, with the cause seen at the issue: pp the bridge holds a posted write, dp a
// direct register command waits for the bridge, ss the store engine is busy, er CR0.EM / TS,
// no FPU or an error pending, nq not queue-safe (an exception unmasked, or the FPU busy for a
// register form), ot none of these (a cancel between the issue and the first word, or a direct
// m32 load released before its first word ran: that word is then its RNI word 9C6). nc: no
// direct overlay at all (always the 80386 routine). Classes: reg (register forms, overlay
// 9D1), fldst (FLD ST(i)), store (FST / FSTP / FIST / FISTP m32, m64, m80), fldcw, status
// (FNSTSW AX, FNSTSW / FNSTCW m16), load (m32 / m64 / m80 loads and arithmetic), omem (other
// memory forms), oreg (other register forms). Printed when a bench program reports its end
// (OUT E0h, imm8).
generate
if (ENABLE_X87) begin : x87_fb_stats
    localparam int NCLS = 8, NCAU = 7;
    localparam int CA_PP = 0, CA_DP = 1, CA_SS = 2, CA_ER = 3, CA_NQ = 4, CA_OT = 5, CA_NC = 6;
    longint n_issue [0:NCLS-1], n_taken [0:NCLS-1], n_fb [0:NCLS-1][0:NCAU-1];
    longint n_hold = 0, n_hold_cyc = 0, n_hold_drop = 0;   // R13: register holds, cycles, withdrawn
    bit     hold_d = 1'b0;
    int     cls_r, cause_r;
    bit     on;
    wire    esc     = !i_bus.has_0f && (i_bus.opcode[7:3] == 5'b11011);
    wire    is_reg  = (i_bus.modrm[7:6] == 2'b11);
    wire    fldst   = is_reg && (i_bus.opcode == 8'hD9) && (i_bus.modrm[5:3] == 3'd0);
    wire    status  = x87_fnstsw_ax || x87_fnst_m16;
    wire    store   = !is_reg &&
                      ((((i_bus.opcode == 8'hD9) || (i_bus.opcode == 8'hDB) || (i_bus.opcode == 8'hDD)) &&
                        ((i_bus.modrm[5:3] == 3'd2) || (i_bus.modrm[5:3] == 3'd3))) ||
                       ((i_bus.opcode == 8'hDB) && (i_bus.modrm[5:3] == 3'd7)));
    wire    allowed = x87_cr0_ok;
    wire    er      = !x87_error_n;
    wire    pp      = x87.posted_pending;
    wire    dp      = x87.dcmd_pending_r;
    wire    ss      = (x87.st_state != 2'd0);
    wire    qs      = x87.queue_safe;
    int     cls, cause;
    always_comb begin
        cls = fldst ? 1 : status ? 4 : is_reg ? (x87_direct_candidate ? 0 : 7) :
              store ? 2 : x87_fldcw ? 3 : x87_direct_candidate ? 5 : 6;
        if (!x87_direct_candidate)                                    cause = CA_NC;
        else if (!allowed || (er && (cls <= 3)))                      cause = CA_ER;
        else if (((cls <= 1) && !(x87_busy_n || qs)) ||
                 ((cls == 2 || cls == 3 || cls == 5) && !qs))         cause = CA_NQ;
        else if ((cls <= 3) && pp)                                    cause = CA_PP;
        else if ((cls <= 3) && dp)                                    cause = CA_DP;
        else if ((cls == 2 || cls == 3) && ss)                        cause = CA_SS;
        else                                                          cause = CA_OT;
    end
    initial begin
        on = $test$plusargs("x87_fb_stats");
        for (int c = 0; c < NCLS; c++) begin
            n_issue[c] = 0; n_taken[c] = 0;
            for (int k = 0; k < NCAU; k++) n_fb[c][k] = 0;
        end
    end
    always @(posedge clk) begin
        if (reset_n && on) begin
            if (i_issue && esc) begin
                n_issue[cls] <= n_issue[cls] + 1;
                cls_r   <= cls;
                cause_r <= cause;
                if (!x87_direct_candidate) n_fb[cls][CA_NC] <= n_fb[cls][CA_NC] + 1;
                if ((cause == CA_OT) && $test$plusargs("x87_fb_dbg") &&
                    (gp_fault_trigger || page_fault || interrupt_entry || q_flush))
                    $display("X87FBDBG issue with a cancel: class %0d op %02x modrm %02x (gp %b pf %b ie %b qf %b)",
                             cls, i_bus.opcode, i_bus.modrm, gp_fault_trigger, page_fault,
                             interrupt_entry, q_flush);
            end
            if (uc_exec && i_first && (i.ucode_action == RECIPE_ACTION_X87_OVERLAY) &&
                (cause_r != CA_NC)) begin
                if (x87_direct_taken) n_taken[cls_r] <= n_taken[cls_r] + 1;
                else                  n_fb[cls_r][cause_r] <= n_fb[cls_r][cause_r] + 1;
                // +x87_fb_dbg: each fallback with no cause seen at the issue
                if (!x87_direct_taken && (cause_r == CA_OT) && $test$plusargs("x87_fb_dbg"))
                    $display("X87FBDBG ot class %0d op %02x modrm %02x uc_addr %03x entry %03x fop %03x qflush %b",
                             cls_r, i.opcode, i.modrm, uc_addr, i.entry_point, i.fop, q_flush);
            end
            hold_d <= x87.reg_hold;
            if (x87.reg_hold)                      n_hold_cyc  <= n_hold_cyc + 1;
            if (x87.reg_hold && !hold_d)           n_hold      <= n_hold + 1;
            if (x87.reg_hold && (interrupt_pending || !x87.direct_allowed))
                n_hold_drop <= n_hold_drop + 1;
            if (i_issue && !i_bus.has_0f && (i_bus.opcode == 8'hE6) && (i_bus.immediate[7:0] == 8'hE0))
                $display("X87HOLD holds %0d cycles %0d withdrawn %0d", n_hold, n_hold_cyc, n_hold_drop);
            if (i_issue && !i_bus.has_0f && (i_bus.opcode == 8'hE6) && (i_bus.immediate[7:0] == 8'hE0))
                for (int c = 0; c < NCLS; c++)
                    if (n_issue[c] != 0)
                        $display("X87FB %-5s issued %0d direct %0d | fallback pp %0d dp %0d ss %0d er %0d nq %0d ot %0d | nc %0d",
                                 (c == 0) ? "reg" : (c == 1) ? "fldst" : (c == 2) ? "store" :
                                 (c == 3) ? "fldcw" : (c == 4) ? "stat" : (c == 5) ? "load" :
                                 (c == 6) ? "omem" : "oreg",
                                 n_issue[c], n_taken[c], n_fb[c][CA_PP], n_fb[c][CA_DP], n_fb[c][CA_SS],
                                 n_fb[c][CA_ER], n_fb[c][CA_NQ], n_fb[c][CA_OT], n_fb[c][CA_NC]);
        end
    end
end
endgenerate
// synthesis translate_on


//=============================================================================
// Miscellaneous control modules
//=============================================================================

// P2i Lab (nmihold, 2026-12-24): only where the boundary really takes it (event_control.sv): one that met a single step or a breakpoint of the last
// instruction was cleared though the debug trap went first; with breakpoints armed that boundary comes three clocks later, and between a third and nine tenths
// of them were lost, the others served twice when the handler turned the breakpoints off. (The MiSTer's machine has no NMI.) Program tests/p2i/p2i_nmitrap.
// Check "P2I NMIACC" (simulation): an NMI is cleared in exactly the clock in which it is taken. +p2i_nmihold_off (simulation only): as before.
logic nmihold_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_nmihold_off")) nmihold_off_sim = 1'b1;
// synthesis translate_on
wire nmi_accept_boundary = nmi_request_active && !single_step &&
                           (nmihold_off_sim ? (i_rni_delay && !stall && !page_fault)
                                            : (boundary_point && !(tf_trap_pending || dbg_data_trap || dbg_exec_fault)));
// synthesis translate_off
always @(posedge clk) if (reset_n && !nmihold_off_sim && (nmi_accept_boundary !== (seq_boundary_redirect.valid && (seq_boundary_redirect.target == UADDR_NMI))))
    $fatal(1, "P2I NMIACC MISMATCH: an NMI is cleared %b, taken %b (EIP %08x)", nmi_accept_boundary, seq_boundary_redirect.valid && (seq_boundary_redirect.target == UADDR_NMI), EIP);
// synthesis translate_on

interrupt_controller interrupts (
    .clk(clk),
    .reset_n(reset_n),
    .intr(intr),
    .nmi(nmi),
    .iflag(EFLAGS[9]),
    .i_rni(i_rni),
    .ss_hold(ss_hold_r),                    // P2i Lab (sshold)
    .shadow_start(i_rni && !(uc_flt_r && !evfix_off_sim[9]) &&           // P2i Lab (ssflt)
                  ((i.boundary_action == BOUNDARY_ACTION_STI) ||
                   (i.boundary_action == BOUNDARY_ACTION_LOAD_SS))),
    .uc_exec(uc_exec),
    .uc_aluop(uc_aluop),
    .nmi_accept_boundary(nmi_accept_boundary),
    .xfer_undo(xl_undo_r),                  // P2i Lab (xlevt)
    .intr_pending(intr_pending),
    .nmi_request_active(nmi_request_active),
    .interrupt_pending(interrupt_pending),
    .inhibit_interrupts(inhibit_interrupts)
);

// synthesis translate_off
// P2I POPFINT: a request on the pin one clock ago, not yet acknowledged, IF = 1 and no shadow: this boundary takes something
logic   p2i_pin_r = 1'b0;
longint p2i_pin_n = 0, p2i_pin_new = 0;
logic   p2i_pin_if_r = 1'b0;
always @(posedge clk) begin
    p2i_pin_r    <= reset_n && intr && !interrupts.intr_latch_inhibit && !(uc_exec && (uc_aluop == ALUJMP_CINTLA));
    p2i_pin_if_r <= EFLAGS[9];
    if (reset_n && boundary_point && EFLAGS[9] && p2i_pin_r && !inhibit_interrupts && !single_step) begin
        p2i_pin_n <= p2i_pin_n + 1;
        if (!p2i_pin_if_r) p2i_pin_new <= p2i_pin_new + 1;
        if (!boundary_take)
            $fatal(1, "P2I POPFINT MISMATCH: INTR waits, IF = 1 and no shadow, but the boundary behind %03x takes nothing (IF was %b)", uc_addr, p2i_pin_if_r);
    end
end
final $display("[z486] popfint coverage: boundaries with a waiting INTR %0d, IF set in the clock before %0d", p2i_pin_n, p2i_pin_new);
// synthesis translate_on

wire throttle_active_cycle = (i_issue && !throttle_parked_r) ||
                             (uc_active && !stall &&
                              !throttle_parked_r);

//=============================================================================
// Intel486 instruction durations (P2i Lab): pace486 on the throttle's hook
//=============================================================================

// Half 486 clocks per cycle x 65536: 2 x 33.33 (or 66.67) MHz / CLOCK_RATE_MHZ, rounded.
localparam [31:0] PACE_DIV       = {25'd0, CLOCK_RATE_MHZ} * 32'd3;
localparam [31:0] PACE_RATE_DX33 = (32'd13107200 + PACE_DIV / 32'd2) / PACE_DIV;
localparam [31:0] PACE_RATE_DX2  = (32'd26214400 + PACE_DIV / 32'd2) / PACE_DIV;

// Simulation: +pace_rate=N sets any rate, +pace_observe counts without holding the CPU.
// P2i Lab: +pace_x87_native gives the x87 no 486 durations (its own speed, as at Fast) while the
// pacer counts: with +pace_observe, the statistics of the Fast setting.
logic [16:0] pace_rate_sim = 17'd0;
logic        pace_observe  = 1'b0;
// P2i Lab, simulation: +pace_sw_at=C +pace_sw_rate=R: C cycles after the start the rate becomes
// R (0: the Fast setting), as when the user changes "CPU Timing" in the menu while the
// machine runs. In synthesis pace_sw stays 0.
logic        pace_sw       = 1'b0;
logic [16:0] pace_sw_val   = 17'd0;
// synthesis translate_off
int unsigned pace_sw_at = 0, pace_sw_rate = 0, pace_sw_cyc = 0;
initial begin
    void'($value$plusargs("pace_sw_at=%d", pace_sw_at));
    void'($value$plusargs("pace_sw_rate=%d", pace_sw_rate));
end
always @(posedge clk) begin
    pace_sw_cyc <= pace_sw_cyc + 1;
    if (pace_sw_at != 0 && pace_sw_cyc == pace_sw_at) begin
        pace_sw     <= 1'b1;
        pace_sw_val <= pace_sw_rate[16:0];
        $display("[pace486] +pace_sw: rate %0d at cycle %0d", pace_sw_rate, pace_sw_cyc);
    end
end
// synthesis translate_on
// synthesis translate_off
initial begin
    int unsigned pace_rate_arg;
    if ($value$plusargs("pace_rate=%d", pace_rate_arg)) pace_rate_sim = pace_rate_arg[16:0];
    pace_observe = $test$plusargs("pace_observe");
    pace_x87_native = $test$plusargs("pace_x87_native");
end
// synthesis translate_on

assign      pace_rate = pace_sw                  ? pace_sw_val :
                        (pace_rate_sim != 17'd0) ? pace_rate_sim :
                        (pace_sel == 2'd1)       ? PACE_RATE_DX33[16:0] :
                        (pace_sel == 2'd2)       ? PACE_RATE_DX2[16:0]  : 17'd0;

wire        pace_on;
wire        pace_hold;
wire        pace_release_ready;
wire        pace_str_rep;
wire        pace_rep_hold;

// The delivery of an interrupt or exception ends (event_control's fault_delivery_done).
wire        pace_int_done = uc_exec && ((uc_aluop == ALUJMP_USTEP_FAULT_DONE) ||
                                        (uc_dest == DEST_USTEP_FAULT_DONE));
wire        pace_boundary = boundary_point && seq_boundary_redirect.valid;
wire        pace_boundary_ext = pace_boundary &&
                                ((seq_boundary_redirect.target == UADDR_HARDWARE_IRQ) ||
                                 (seq_boundary_redirect.target == UADDR_NMI));

wire        pace_is_loop = !i.has_0f && (i.opcode[7:2] == 6'b111000) && (i.opcode[1:0] != 2'b11);
// The pacer neither pays its debt down into credit nor counts time while the x87 times the
// CPU: the FPU's hold, and the CPU waiting for a busy FPU in WAIT or in an ESC instruction
// (a 486 waits there too: that time is no delay to catch up).
reg         pace_fpu_hold_r;
reg         pace_x87_wait_r;
wire        pace_x87_instr = !i.has_0f && ((i.opcode[7:3] == 5'b11011) || (i.opcode == 8'h9B));
// WAIT or an ESC instruction waits for a busy FPU from the cycle of its issue, and its own
// clocks come after the wait. pace_x87_wait_r follows the condition a cycle late at both
// ends: a waiting cycle that the pacer counted is given back in the next one (refund), and a
// cycle it left out after the wait is counted in the next one (late).
wire        pace_x87_issue = !i_bus.has_0f && ((i_bus.opcode[7:3] == 5'b11011) || (i_bus.opcode == 8'h9B));
wire        pace_x87_cond  = !x87_busy_n && !pace_fpu_late && ((uc_active && pace_x87_instr) || (i_issue && pace_x87_issue));
reg         pace_x87_refund_r;
reg         pace_x87_late_r;
wire        pace_frozen;
always_ff @(posedge clk) begin
    pace_x87_wait_r   <= reset_n && pace_x87_cond;
    pace_x87_refund_r <= reset_n && pace_x87_cond && !pace_frozen;
    // (R14: not when that cycle is frozen anyway: the FPU's hold, an x87 command that waits or
    // starts; the hold freezes the pacer whatever its debt)
    pace_x87_late_r   <= reset_n && !pace_x87_cond && pace_x87_wait_r &&
                         !pace_fpu_hold_r && !pace_fpu_wait && !pace_fpu_take_v;
end
reg         pace_fault_d;           // any_fault in the previous cycle: its first cycle starts a delivery
always_ff @(posedge clk) pace_fault_d <= reset_n && any_fault;

pace486 pace (
    .clk(clk),
    .reset_n(reset_n),
    .rate(pace_rate),
    .issue(i_issue),
    .opcode(i_bus.opcode),
    .modrm(i_bus.modrm),
    .sib(i_bus.sib),
    .has_0f(i_bus.has_0f),
    .addr32(i_bus.addr32),
    .data32(i_bus.data32),
    .has_rep(i_bus.has_rep),
    .prefix_count(i_bus.prefix_count),
    .immediate(i_bus.immediate),
    .literal2(i_bus.displacement[7:0]),
    .pe(pe),
    .vm(vm),
    .cpl(cpl),
    .iopl(EFLAGS[13:12]),
    .cond_true(branch_condition_true),
    // A jump taken redirects the fetch (a mode change or a debug re-decode is not a jump).
    // LOOP, LOOPE and LOOPNE also flush when they fall through, in another word of their
    // routine: taken is the flush of the word that decrements the count.
    // P2i Lab (loop1): on one word it flushes when taken only. (ret1): a RET counts where its target is known.
    .ev_taken((q_flush_be || ret_wb) && !pe_mode_toggle_now && !dbg_mode_flush &&
              (!pace_is_loop || (uc_aluop == ALUJMP_DECNTR) || i.loop1)),
    // CMPXCHG: the JNcond word after the compare (r,r and m,r routines).
    .ev_cmpx(uc_exec && ((uc_addr == UADDR_CMPXCHG_R + 12'd1) ||
                         (uc_addr == UADDR_CMPXCHG_M + 12'd3))),
    // MUL / IMUL: the multiplier goes to MDTMP (r/m, or the immediate of the 3-operand form).
    .ev_mul(uc_exec && (uc_dest == DEST_MDTMP)),
    .ev_mul_v(dest_value),
    .mul_size(op_size_du),
    .mul_signed(i.mul_signed),
    // BSF / BSR: the source goes to TMPB.
    .ev_tmpb(uc_exec && (uc_dest == DEST_TMPB)),
    .ev_tmpb_v(dest_value),
    // Shifts and rotates take their count with the first shift word.
    .ev_shift(uc_exec && (uc_aluop == ALUJMP_SHIFT1)),
    .ev_shift_cnt(alu_src[4:0]),
    // REP string instructions decrement COUNTR once per element.
    .ev_decntr(uc_exec && (uc_aluop == ALUJMP_DECNTR)),
    .ev_misalign(mem_cross_event || xload_cross_event || xstore_cross_event), // P2i Lab (xload, xstore): paging's split, a merge, a part 2
    // P2i Lab: the outer-level path of RETF / IRET (686) and the IRET to V86 (AC0). 63F was that IRET's too; since loopcx (2026-12-23)
    // it is a word of LOOP: the pace unit asks for the opcode CA, CB or CF beside this event, so the term counts nothing.
    .ev_outer(uc_exec && ((uc_addr == 12'h686) || (uc_addr == 12'hAC0) || (uc_addr == 12'h63F))),
    .ev_boundary(pace_boundary),
    .ev_boundary_ext(pace_boundary_ext),
    .ev_fault(any_fault && !pace_fault_d),
    .ev_pf(page_fault),
    .ev_int_done(pace_int_done),
    .fpu_on(!(x87_off || pace_x87_native)),
    .fpu_stall(pace_fpu_hold_r || pace_x87_wait_r),
    .fpu_wait(pace_x87_wait_r),
    .fpu_refund(pace_x87_refund_r),
    .fpu_late(pace_x87_late_r),
    .frozen(pace_frozen),
    .fpu_absorb(pace_fpu_wait),
    .fpu_pend(pace_fpu_pend),
    .fpu_take_v(pace_fpu_take_v),
    .fpu_take(pace_fpu_take),
    .fpu_over_v(pace_fpu_over_v),
    .fpu_over(pace_fpu_over),
    .fpu_lim(pace_fpu_lim),
    .fpu_lim_grow(pace_fpu_lim_grow),
    .fpu_ecross(pace_fpu_ecross),
    .fpu_credit(pace_fpu_credit),
    .fpu_extra(pace_fpu_extra),
    .bus_chg(bm_chg),
    .debt_o(pace_debt),
    .pay_o(pace_pay),
    .on(pace_on),
    .hold(pace_hold),
    .release_ready(pace_release_ready),
    .str_rep(pace_str_rep),
    .rep_hold(pace_rep_hold)
);

// synthesis translate_off
// P2i Lab (simulation only, +pace_why with +pace_stats=FILE): where the cycles of each instruction
// form go, from its issue to the next issue (pace486's per-form cycles, split by cause), written to
// FILE.why with the statistics: "form c0 .. c15". A cycle goes to the instruction issued last (the
// issuing one in its issue cycle) and to the first cause below that holds:
//   0 issue     the issue cycle itself
//   1 mem       stall_mem: a memory access of the microcode or of a recipe waits
//   2 x87dir    stall_x87_direct: a direct x87 load or store waits
//   3 store     stall_fast_store, stall_rmw_probe
//   4 stall     stall_wio, stall_invlpg, stall_pace
//   5 ldmiss    the direct-load pipeline replays or takes its slow path
//   6 x87wait   an x87 instruction (or WAIT) waits for the busy FPU
//   7 exec      the instruction's own words, before its RNI delay slot
//   8 deadslot  a dead slot the successor in D2 did not take
//   9 fe        no instruction in D2 (in a dead slot too)
//  10 d2        the instruction in D2 is not complete (payload, EA split)
//  11 agi       its address uses a register a direct load has not written yet
//  12 loadpipe  the direct-load pipeline is still busy with an older load
//  13 flush     a queue flush, a fault, an interrupt taken at the boundary
//  14 throttle  the throttle holds
//  15 other
logic        why_on;
string       why_fn;
longint      why_c [0:8191][0:15];
longint      why_cur [0:15];
logic [3:0]  why_k;
initial begin
    why_on = $test$plusargs("pace_why");
    if (!$value$plusargs("pace_stats=%s", why_fn)) why_fn = "pace_stats.txt";
    for (int k = 0; k < 8192; k++) for (int j = 0; j < 16; j++) why_c[k][j] = 0;
    for (int j = 0; j < 16; j++) why_cur[j] = 0;
end
always_comb begin
    if (i_issue)                                              why_k = 4'd0;
    else if (stall_mem)                                       why_k = 4'd1;
    else if (stall_x87_direct)                                why_k = 4'd2;
    else if (stall_fast_store || stall_rmw_probe)             why_k = 4'd3;
    else if (stall_wio || stall_invlpg || stall_pace)         why_k = 4'd4;
    else if (vipt_load_replay_r.valid || vipt_load_slow_busy) why_k = 4'd5;
    else if (!x87_busy_n && uc_active && pace_x87_instr)      why_k = 4'd6;
    else if (uc_active && !i_rni_delay)
        why_k = !hardwired_control_inst.pb_dead_slot ? 4'd7 : pb_valid ? 4'd8 : 4'd9;
    else if (!pb_valid)                                       why_k = 4'd9;
    else if (!d2_payload_ready)                               why_k = 4'd10;
    else if (d2_vipt_ea_hazard)                               why_k = 4'd11;
    else if (vipt_load_ex_r.valid)                            why_k = 4'd12;
    else if (q_flush || any_fault_issue || interrupt_at_boundary) why_k = 4'd13;
    else if (throttle_hold)                                   why_k = 4'd14;
    else                                                      why_k = 4'd15;
end
// The counts of an instruction join its form at the next issue, as pace486's st_c: the sums of a
// form's causes equal its cycles there.
always_ff @(posedge clk)
    if (why_on && reset_n && pace.st_on && pace.on) begin
        if (i_issue) begin
            if (pace.st_have)
                for (int j = 0; j < 16; j++)
                    why_c[pace.st_idx][j] <= why_c[pace.st_idx][j] + why_cur[j];
            for (int j = 0; j < 16; j++) why_cur[j] <= (j == 0) ? 64'd1 : 64'd0;
        end else
            why_cur[why_k] <= why_cur[why_k] + 1;
    end
always_ff @(posedge clk)
    if (why_on && pace.st_dump) begin
        int fd;
        fd = $fopen({why_fn, ".why"}, "w");
        for (int k = 0; k < 8192; k++) begin
            longint s;
            s = 0;
            for (int j = 0; j < 16; j++) s = s + why_c[k][j];
            if (s != 0) begin
                $fwrite(fd, "%04x", k);
                for (int j = 0; j < 16; j++) $fwrite(fd, " %0d", why_c[k][j]);
                $fwrite(fd, "\n");
            end
        end
        $fclose(fd);
    end
// P2i Lab (simulation only, +pace_why +pace_eip, from +eip_from=N pacer cycles on): the same
// causes per instruction address, to find the hot loops of a program (Quake's demo): the cycles
// of an instruction join its address (EIP at its issue, with the CS base) at the next issue, as
// they join its form above. Written to FILE.eip with the statistics, one line per address:
// "eip cs_base count c0 .. c15 has_0f opcode modrm sib length prefixes data32 addr32 imm disp"
// (the decoded fields, to print the instruction). A table of 2^19 entries indexed by EIP[18:0];
// an address whose entry holds another (EIP or CS base) only counts in eip_coll (first line).
localparam int EIPN = 524288;
logic         eip_on;
longint       eip_from, eip_coll;
logic         eip_used [0:EIPN-1];
logic [31:0]  eip_tag  [0:EIPN-1];
logic [31:0]  eip_tcs  [0:EIPN-1];
longint       eip_n    [0:EIPN-1];
longint       eip_c    [0:EIPN-1][0:15];
logic [111:0] eip_snap [0:EIPN-1];
logic [18:0]  eip_prev;
logic         eip_prev_v;
initial begin
    eip_on = $test$plusargs("pace_eip");
    if (!$value$plusargs("eip_from=%d", eip_from)) eip_from = 0;
    eip_coll = 0;
    eip_prev = '0;
    eip_prev_v = 1'b0;
    for (int k = 0; k < EIPN; k++) begin
        eip_used[k] = 1'b0;
        eip_n[k] = 0;
        for (int j = 0; j < 16; j++) eip_c[k][j] = 0;
    end
end
wire [18:0] eip_idx = issue_start[18:0];
always_ff @(posedge clk)
    if (eip_on && why_on && reset_n && pace.st_on && pace.on && i_issue) begin
        if (eip_prev_v) begin
            eip_n[eip_prev] <= eip_n[eip_prev] + 1;
            for (int j = 0; j < 16; j++) eip_c[eip_prev][j] <= eip_c[eip_prev][j] + why_cur[j];
        end
        eip_prev_v <= 1'b0;
        if (pace.st_cycles >= eip_from) begin
            if (!eip_used[eip_idx]) begin
                eip_used[eip_idx] <= 1'b1;
                eip_tag[eip_idx]  <= issue_start;
                eip_tcs[eip_idx]  <= CS_base;
                eip_snap[eip_idx] <= {7'd0, i_bus.has_0f, i_bus.opcode, i_bus.modrm, i_bus.sib,
                                      3'd0, i_bus.length, i_bus.prefix_count, 2'd0, i_bus.data32,
                                      i_bus.addr32, i_bus.immediate, i_bus.displacement};
                eip_prev <= eip_idx;
                eip_prev_v <= 1'b1;
            end else if (eip_tag[eip_idx] == issue_start && eip_tcs[eip_idx] == CS_base) begin
                eip_prev <= eip_idx;
                eip_prev_v <= 1'b1;
            end else
                eip_coll <= eip_coll + 1;
        end
    end
always_ff @(posedge clk)
    if (eip_on && why_on && pace.st_dump && (pace.st_cycles >= eip_from)) begin
        int fd;
        fd = $fopen({why_fn, ".eip"}, "w");
        $fwrite(fd, "# cycles %0d collisions %0d\n", pace.st_cycles, eip_coll);
        for (int k = 0; k < EIPN; k++)
            if (eip_used[k]) begin
                $fwrite(fd, "%08x %08x %0d", eip_tag[k], eip_tcs[k], eip_n[k]);
                for (int j = 0; j < 16; j++) $fwrite(fd, " %0d", eip_c[k][j]);
                $fwrite(fd, " %0d %02x %02x %02x %0d %0d %0d %0d %08x %08x\n",
                        eip_snap[k][104], eip_snap[k][103:96], eip_snap[k][95:88], eip_snap[k][87:80],
                        eip_snap[k][76:72], eip_snap[k][71:68], eip_snap[k][65], eip_snap[k][64],
                        eip_snap[k][63:32], eip_snap[k][31:0]);
            end
        $fclose(fd);
    end
// P2i Lab (simulation only, +p2i_fe_dbg +fe_from=N +fe_to=M): the front end cycle by cycle while
// pace486's cycle count is in [N, M] (bench studies of the taken-branch cost).
longint fe_from, fe_to;
logic   fe_dbg_on;
initial begin
    fe_dbg_on = $test$plusargs("p2i_fe_dbg");
    if (!$value$plusargs("fe_from=%d", fe_from)) fe_from = 0;
    if (!$value$plusargs("fe_to=%d", fe_to)) fe_to = 0;
end
always_ff @(posedge clk)
    if (fe_dbg_on && reset_n && (pace.st_cycles >= fe_from) && (pace.st_cycles <= fe_to))
        $display("P2IDBG fe %0d: flush=%b spec_req=%b k1=%0d hand=%b skel=%b win=%b k2=%0d phB=%b push=%b pb=%b pbiss=%b b23=%b rni_dly=%b uc=%b iss=%b op=%02x why=%0d",
                 pace.st_cycles, q_flush, pf_spec_req, k1q_avail, decoder_inst.d1_handoff,
                 decoder_inst.skel_v, decoder_inst.skel_window_valid_r, k2q_avail,
                 decoder_inst.d2_phaseB, d2_push, pb_valid, pb_issue, pb_issue_b23, i_rni_delay,
                 uc_active, i_issue, i_bus.opcode, why_k);
// P2i Lab (simulation only, +p2i_ld_dbg with the same window): the direct-load pipe and the store
// port cycle by cycle (bench studies of a load behind a store or behind an ALU load).
logic   ld_dbg_on;
initial ld_dbg_on = $test$plusargs("p2i_ld_dbg");
always_ff @(posedge clk)
    if (ld_dbg_on && reset_n && (pace.st_cycles >= fe_from) && (pace.st_cycles <= fe_to))
        $display("P2IDBG ld %0d: cand=%b vld=%b oldst=%b ucw=%b ucx=%b pready=%b eahz=%b ex=%b/%b/%b alu=%b rp=%b slow=%b ovl=%b wbret=%b b1ok=%b ldslot=%b aluconf=%b dslot=%b pbiss=%b stv=%b sta=%b stall=%b mem=%b",
                 pace.st_cycles, d2_vipt_candidate, d2_vipt_load, data_access_inst.d2_vipt_older_store,
                 uc_is_write, uc_exec, pb_load_ready, d2_vipt_ea_hazard,
                 vipt_load_ex_r.valid, vipt_load_ex_probed_r, data_access_inst.vipt_load_ex_hit,
                 vipt_load_ex_r.is_alu, vipt_load_replay_r.valid, vipt_load_slow_busy,
                 d2_plain_load_overlap_ready, direct_wb_retire,
                 hardwired_control_inst.pb_b1_ok_r, hardwired_control_inst.pb_load_slot_r,
                 hardwired_control_inst.pbn_load_alu_conf, hardwired_control_inst.pb_dead_slot,
                 pb_issue, fast_store_valid, fast_store_accepted, stall, stall_mem);
// synthesis translate_on

// The bus of a 486 board (P2i Lab): with the pacer on, the waits a real board adds to the
// Intel486 clock counts (bus486.sv). The core is at twice the bus at the 486DX2 rate.
bus486 board (
    .clk(clk),
    .reset_n(reset_n),
    .on(pace_on),
    .dx2(pace_rate > 17'd77000),
    .debt(pace_debt),
    .pay(pace_pay),
    .rd_v(bm_rd_v),
    .rd_line(bm_rd_line),
    .rd2_v(bm_rd2_v),
    .rd2_line(bm_rd2_line),
    .wr_v(bm_wr_v),
    .code_v(bm_code_v),
    .code_line(bm_code_line),
    .unc_v(bm_unc_v),
    .unc_wr(bm_unc_wr),
    .unc_io(bm_unc_io),
    // (simulation) its statistics when a bench program reports its end (OUT E0h, imm8)
    .st_dump(i_issue && !i_bus.has_0f && (i_bus.opcode == 8'hE6) &&
             (i_bus.immediate[7:0] == 8'hE0)),
    .chg(bm_chg)
);

// A REP string instruction waits before each element while the pacer's debt is positive, as
// a WIO word waits for an interrupt: the word that decrements COUNTR is held from its first
// cycle in the ROM output register, before it executes or starts its bus cycle. A pending
// interrupt ends the wait: the loop's own interrupt test then takes it.
reg         uc_word_fresh;          // the ROM output register loaded on the last edge
reg         pace_wait_r;
wire        pace_iter_word = uc_active && (uc_aluop == ALUJMP_DECNTR) && pace_str_rep;
assign      stall_pace = pace_on && !pace_observe && pace_iter_word && pace_rep_hold &&
                         !interrupt_pending && !single_step &&
                         (uc_word_fresh || pace_wait_r);
always_ff @(posedge clk) begin
    if (!reset_n) begin
        uc_word_fresh <= 1'b0;
        pace_wait_r   <= 1'b0;
    end else begin
        uc_word_fresh <= microcode_rom_base_ce && !rom_q_hold;
        pace_wait_r   <= stall_pace;
    end
end

// synthesis translate_off
// Pacer statistics: the 486 duration of each x87 instruction, as fpu_core ends it.
`ifdef X87_FPU64
generate
if (ENABLE_X87) begin : pace_fpu_stats
    logic fpu_busy_d;
    int   fpu_busy_n;
    logic fpu_dbg;
    initial fpu_dbg = $test$plusargs("pace_fpu_dbg");
    always_ff @(posedge clk) begin
        fpu_busy_d <= x87.gen_x87.control.core.busy;
        fpu_busy_n <= x87.gen_x87.control.core.busy ? fpu_busy_n + 1 : 0;
        if (reset_n && fpu_busy_d && !x87.gen_x87.control.core.busy &&
            x87.gen_x87.control.core.t_on)
            pace.st_fpu_add(int'(x87.gen_x87.control.core.t_dur));
        // +pace_fpu_dbg: opcode, busy cycles, 486 duration (half clocks) of each x87 instruction
        if (reset_n && fpu_dbg && fpu_busy_d && !x87.gen_x87.control.core.busy)
            $display("fpu_dbg fop=%03x busy=%0d dur=%0d", x87.gen_x87.control.core.i_fop,
                     fpu_busy_n, x87.gen_x87.control.core.t_dur);
    end
end
endgenerate
`endif
// synthesis translate_on

wire        thr_hold;
wire        thr_release_ready;
wire        thr_full;

cpu_throttle #(.CLOCK_RATE_MHZ(CLOCK_RATE_MHZ)) throttle (
    .clk(clk),
    .reset_n(reset_n),
    .speed_sel(pace_on ? 3'd0 : cpu_speed_sel),
    .active_cycle(throttle_active_cycle),
    .hold(thr_hold),
    .release_cycle(thr_release_ready),
    .full_speed(thr_full)
);

// The x87 holds the next instruction for the part of its 486 duration that a 486 does not
// run concurrently with integer instructions (fpu_core hold), through a register: the hook
// takes no combinational path. The cycle it adds at the end comes back as pacer credit.
always_ff @(posedge clk) pace_fpu_hold_r <= reset_n && pace_fpu_hold;
assign throttle_hold          = pace_on ? ((pace_hold || pace_fpu_hold_r) && !pace_observe) : thr_hold;
assign throttle_release_ready = pace_on ? (pace_release_ready && !pace_observe) : thr_release_ready;
assign throttle_full          = pace_on ? pace_observe : thr_full;

// synthesis translate_off
// P2i Lab: check of edit_r1_scas (study 6, str-p3), "P2I SCAS". 235-243 run REP SCAS in six
// words per element: 23A TMPC <- SIGMA, RD ES:[EDI]; 23B DLY; 23C CMP eAX/AL - OPR_R; 23D eDI <-
// TMPC, DECNTR; 23E eCX <- COUNTR, JREPNI -> 23A; 23F IND <- ES:EDI (slot); exit by 240 LOOPnE
// (-> 239 when done) or 242 RPTI. The reference is the instruction's state taken at its second
// word (236; 235 may execute in a direct load's write-back cycle, before the register holds
// it), again at each restart: ECX and EDI must move by exactly one element per compare, in the
// address size, the upper halves kept with a 16-bit address. At each element read (23A): ECX /
// EDI agree, COUNTR = ECX != 0, the read address is ES.base + the index. At 23C: the expected ZF
// = the accumulator vs OPR_R. At 23E: EFLAGS.ZF is that ZF and EDI has moved; the word after
// 23F's slot must be 23A exactly when the count is not exhausted, ZF is what the prefix wants
// and no interrupt or data breakpoint is pending, else 240, where ECX / EDI agree. At a #PF or
// #GP of an element read, ECX and EDI have not moved for that element and CR2 lies inside it.
// (P2i Lab, scd: the short loop B58-B5A may follow 23F's slot instead of 23A; it goes back to 23D.)
// JREPNI executes only at 23E, 23A-243 only inside a REP SCAS, 244-246 never. Nothing is
// compared before a 235 executes after reset (the bench writes registers just after the reset
// edge); the reference is dropped at the next issue.
logic        p2i_scas_on   = 1'b0;     // a REP SCAS executes (from its 235)
logic        p2i_scas_cap  = 1'b0;     // 235 executed: the reference is taken at 236
logic        p2i_scas_rd   = 1'b0;     // an element read is out: 23A executed, 23C not yet
logic        p2i_scas_slot = 1'b0;     // 23F executed: the next word is 23A or 240
logic        p2i_scas_cont = 1'b0;     // 23E's expected decision: the next element
logic        p2i_scas_ent  = 1'b0;     // P2i Lab (scd): ...by the short loop
logic        p2i_scas_zf   = 1'b0;     // ZF of the element just compared
logic [31:0] p2i_scas_ecx0 = 32'd0;    // ECX / EDI at 236
logic [31:0] p2i_scas_edi0 = 32'd0;
logic [31:0] p2i_scas_ecx_e = 32'd0;   // their expected values (after the elements compared)
logic [31:0] p2i_scas_edi_e = 32'd0;
logic [31:0] p2i_scas_step = 32'd0;    // + or - the element size
logic [31:0] p2i_scas_size = 32'd0;    // the element size
logic [31:0] p2i_scas_am = 32'd0;      // address-size mask
logic [31:0] p2i_scas_dm = 32'd0;      // operand-size mask
wire         p2i_scas_instr = !i.has_0f && (i.opcode[7:1] == 7'b1010111) && i.has_rep;
wire  [31:0] p2i_scas_esize = !i.opcode[0] ? 32'd1 : (i.data32 ? 32'd4 : 32'd2);
wire         p2i_scas_ecx_ok = ((ECX & p2i_scas_am) == (p2i_scas_ecx_e & p2i_scas_am)) &&
                               ((ECX & ~p2i_scas_am) == (p2i_scas_ecx0 & ~p2i_scas_am));
wire         p2i_scas_edi_ok = ((EDI & p2i_scas_am) == (p2i_scas_edi_e & p2i_scas_am)) &&
                               ((EDI & ~p2i_scas_am) == (p2i_scas_edi0 & ~p2i_scas_am));
wire  [31:0] p2i_scas_lin = desc_cache[SEG_ES].base + (EDI & p2i_scas_am);
wire  [31:0] p2i_scas_cr2_off = data_cr2_out - p2i_scas_lin;
always @(posedge clk) begin
    if (!reset_n) begin
        p2i_scas_on   <= 1'b0;
        p2i_scas_cap  <= 1'b0;
        p2i_scas_rd   <= 1'b0;
        p2i_scas_slot <= 1'b0;
    end else begin
        if (uc_exec && (uc_aluop == ALUJMP_JREPNI) && (uc_addr != 12'h23E))
            $fatal(1, "P2I SCAS: JREPNI executes at %03x", uc_addr);
        if (uc_exec && (uc_addr >= 12'h244) && (uc_addr <= 12'h246))
            $fatal(1, "P2I SCAS: the unreachable word %03x executes", uc_addr);
        if (uc_exec && (uc_addr >= 12'h23A) && (uc_addr <= 12'h243) && !p2i_scas_on)
            $fatal(1, "P2I SCAS: word %03x executes outside a REP SCAS (opcode %02x)",
                   uc_addr, i.opcode);
        // A fault of an element read: nothing of that element done, CR2 inside it.
        if (p2i_scas_on && !p2i_scas_cap &&
            ((data_page_fault && p2i_scas_rd) ||
             (gp_fault_trigger && (p2i_scas_rd || (uc_active && (uc_addr == 12'h23A)))))) begin
            if (!p2i_scas_ecx_ok || !p2i_scas_edi_ok)
                $fatal(1, "P2I SCAS: fault of an element read (pf %b gp %b) with ECX %08x EDI %08x, expected %08x %08x (am %08x)",
                       data_page_fault, gp_fault_trigger, ECX, EDI, p2i_scas_ecx_e,
                       p2i_scas_edi_e, p2i_scas_am);
            if (data_page_fault && (p2i_scas_cr2_off >= p2i_scas_size))
                $fatal(1, "P2I SCAS: #PF at CR2 %08x outside the element %08x (size %0d, EDI %08x)",
                       data_cr2_out, p2i_scas_lin, p2i_scas_size, EDI);
        end
        // The word after 23F's slot.
        if (uc_exec && p2i_scas_slot) begin
            if (uc_addr !== (p2i_scas_cont ? (p2i_scas_ent ? UADDR_SCD : 12'h23A) : 12'h240))      // (scd)
                $fatal(1, "P2I SCAS: next word %03x after 23F, expected %03x (ECX %08x ZF %b prefix %b no_interrupt then)",
                       uc_addr, p2i_scas_cont ? (p2i_scas_ent ? UADDR_SCD : 12'h23A) : 12'h240, p2i_scas_ecx_e,
                       p2i_scas_zf, i.rep_lock[0]);
            p2i_scas_slot <= 1'b0;
        end
        if (uc_exec && p2i_scas_on && !p2i_scas_cap) begin
            case (uc_addr)
                12'h23A: begin
                    if (!p2i_scas_ecx_ok || !p2i_scas_edi_ok)
                        $fatal(1, "P2I SCAS: element read with ECX %08x EDI %08x, expected %08x %08x (am %08x)",
                               ECX, EDI, p2i_scas_ecx_e, p2i_scas_edi_e, p2i_scas_am);
                    if (((COUNTR & p2i_scas_am) != (ECX & p2i_scas_am)) ||
                        ((ECX & p2i_scas_am) == 32'd0))
                        $fatal(1, "P2I SCAS: element read with COUNTR %08x ECX %08x (am %08x)",
                               COUNTR, ECX, p2i_scas_am);
                    if (ind_linear !== p2i_scas_lin)
                        $fatal(1, "P2I SCAS: element read at %08x, ES:EDI is %08x",
                               ind_linear, p2i_scas_lin);
                    p2i_scas_rd <= 1'b1;
                end
                12'h23C: begin
                    p2i_scas_zf    <= ((EAX & p2i_scas_dm) == (OPR_R & p2i_scas_dm));
                    p2i_scas_ecx_e <= p2i_scas_ecx_e - 32'd1;
                    p2i_scas_edi_e <= p2i_scas_edi_e + p2i_scas_step;
                    p2i_scas_rd    <= 1'b0;
                end
                12'h23E: begin
                    if (EFLAGS[6] !== p2i_scas_zf)
                        $fatal(1, "P2I SCAS: ZF %b at 23E, the compare of %08x with %08x gives %b",
                               EFLAGS[6], EAX & p2i_scas_dm, OPR_R & p2i_scas_dm, p2i_scas_zf);
                    if (!p2i_scas_edi_ok)
                        $fatal(1, "P2I SCAS: EDI %08x at 23E, expected %08x", EDI, p2i_scas_edi_e);
                    p2i_scas_ent  <= scd_enter_r;                                                   // (scd)
                    p2i_scas_cont <= ((p2i_scas_ecx_e & p2i_scas_am) != 32'd0) &&
                                     (p2i_scas_zf == i.rep_lock[0]) &&
                                     seq_conditions.no_interrupt;
                end
                12'h23F: p2i_scas_slot <= 1'b1;
                // P2i Lab (scd): the short loop begins at ES:EDI, with the registers of the routine's next element...
                UADDR_SCD:
                    if (!p2i_scas_ecx_ok || !p2i_scas_edi_ok || (ind_linear !== p2i_scas_lin) ||
                        ((COUNTR & p2i_scas_am) != (ECX & p2i_scas_am)))
                        $fatal(1, "P2I SCAS: the short loop begins at %08x with ECX %08x EDI %08x COUNTR %08x, expected %08x %08x",
                               ind_linear, ECX, EDI, COUNTR, p2i_scas_ecx_e, p2i_scas_edi_e);
                // ...and passes the elements of a double word, or those before the one that ends the scan
                UADDR_SCD_LOOP: begin
                    p2i_scas_ecx_e <= p2i_scas_ecx_e - ((scd_ok ? 32'd4 : scd_hit ? {30'd0, scd_idx_r} : 32'd0) / p2i_scas_size);
                    p2i_scas_edi_e <= p2i_scas_edi_e + (scd_ok ? 32'd4 : scd_hit ? {30'd0, scd_idx_r} : 32'd0);
                end
                12'h240: begin
                    if (!p2i_scas_ecx_ok || !p2i_scas_edi_ok)
                        $fatal(1, "P2I SCAS: exit with ECX %08x EDI %08x, expected %08x %08x",
                               ECX, EDI, p2i_scas_ecx_e, p2i_scas_edi_e);
                end
                default: ;
            endcase
        end
        // A fault ends the element read (after the case: a #GP raised by 23A's own word wins).
        if (p2i_scas_on && (data_page_fault || gp_fault_trigger))
            p2i_scas_rd <= 1'b0;
        if (uc_exec && p2i_scas_cap && (uc_addr == 12'h236)) begin
            p2i_scas_ecx0  <= ECX;
            p2i_scas_edi0  <= EDI;
            p2i_scas_ecx_e <= ECX;
            p2i_scas_edi_e <= EDI;
            p2i_scas_size  <= p2i_scas_esize;
            p2i_scas_step  <= EFLAGS[10] ? (32'd0 - p2i_scas_esize) : p2i_scas_esize;
            p2i_scas_am    <= i.addr32 ? 32'hFFFF_FFFF : 32'h0000_FFFF;
            p2i_scas_dm    <= !i.opcode[0] ? 32'h0000_00FF :
                              (i.data32 ? 32'hFFFF_FFFF : 32'h0000_FFFF);
            p2i_scas_cap   <= 1'b0;
        end
        if (i_issue) begin
            p2i_scas_on   <= 1'b0;
            p2i_scas_cap  <= 1'b0;
            p2i_scas_rd   <= 1'b0;
            p2i_scas_slot <= 1'b0;
        end
        if (uc_exec && (uc_addr == 12'h235)) begin
            if (!p2i_scas_instr)
                $fatal(1, "P2I SCAS: 235 executes for opcode %02x (0F %b, REP %b)",
                       i.opcode, i.has_0f, i.has_rep);
            p2i_scas_on   <= 1'b1;
            p2i_scas_cap  <= 1'b1;
            p2i_scas_rd   <= 1'b0;
            p2i_scas_slot <= 1'b0;
        end
    end
end
// synthesis translate_on

// synthesis translate_off
// Memory write watch: +watch_lo=<hex> +watch_hi=<hex> logs every external
// memory write in [lo, hi) with the CS:EIP executing when it reaches the bus.
// +watch2_lo/+watch2_hi add a second range.
reg [31:0] watch_lo, watch_hi, watch2_lo, watch2_hi;
reg        watch_en = 1'b0, watch2_en = 1'b0;
initial begin
    if ($value$plusargs("watch_lo=%h", watch_lo) &&
        $value$plusargs("watch_hi=%h", watch_hi)) watch_en = 1'b1;
    if ($value$plusargs("watch2_lo=%h", watch2_lo) &&
        $value$plusargs("watch2_hi=%h", watch2_hi)) watch2_en = 1'b1;
end
always @(posedge clk)
    if (valid && ready && write && !io &&
        ((watch_en && ({addr, 2'b00} >= watch_lo) && ({addr, 2'b00} < watch_hi)) ||
         (watch2_en && ({addr, 2'b00} >= watch2_lo) && ({addr, 2'b00} < watch2_hi))))
        $display("%0t: WATCH wr %08h be=%b data=%08h CS:EIP=%04h:%08h vm=%b",
                 $time, {addr, 2'b00}, be, dout, CS, EIP, EFLAGS[17]);
// synthesis translate_on

// synthesis translate_off
//=============================================================================
// P2i Lab: check of the private #GP(vector*8+2) prologue (study ip-1), "P2I V86INT"
//=============================================================================
// A software INT n / INT 3 / INTO whose gate check fails (8C1's TST_DES_INT_SW matches no term)
// goes from 8C0 to the private words AA0-AB7 (scripts/ucode_optimize.py) instead of 8BA-8BC,
// 8BD-8A3 and 8B0. Simulation only; every message starts with "P2I V86INT".
//  (lar)   Every PTGEN 2Eh (copy_stack_dpl) word with PROTUN <- IRF2 (891, 92B, AAE) executes
//          right after a LAR word (890, 92A, AAD): copy_stack_dpl must take the access rights
//          the LAR has just put in IND (the defect of the earlier swint-3 draft).
//  (flow)  AA0 executes right after 8C1; AA1, AA2 and AA4-AB7 right after the word before them;
//          AA3 right after AA2 when AA1's protection verdict did not redirect, and never when it
//          did; 8B1 right after AB7: no fault, interrupt or other redirect inside the block.
//  (pre)   The conditions that made the dropped words inert: at AA3 a software INT
//          (interrupt_hw = 0: 878's JEXTFT), TMP_TR[1:0] = 0 (865's AND -4), no_fault_flag =
//          rep_fault_flag = 0 (874's JNOFLT, 899's JREP), every operand-size copy 32-bit (877's
//          and 8A1's BITS32, 89A's BITSDE), PE = 1; at AAD flags_backup_active (890's JNFLGB);
//          at AAF tss_access_flag = 0 (JTSSAF not taken: its taken case leaves another SIGMA).
//  (state) At 8B1 after AB7, what 8BD-8A3 and 8B0 leave there: TMPE = (TMP_TR AND -4) OR 2,
//          TMPF = {TMPE[15:0], TMPF[15:0] of AA3}, TMPB = TMPC = TMPD = SIGMA = 13, EFLAGS =
//          (FLAGSB of AAF AND 77FD5h) OR 10002h, EIP = TMPeIP (its low word when CS.D = 0),
//          ESP = TMPeSP, PROTUN = IND of AAE, no CPL transition pending, error_code_flag,
//          interrupt_hw and fault_combine_active set, tss_access_flag clear, every operand-size
//          copy 32-bit.
// Its registers load on executed words only (uc_exec) and clear on the reset, and it compares
// only on words of the block, on 8B1 right after AB7 and on PTGEN 2Eh words, none of which runs
// in the first cycles: the testbench's register writes just after the reset (one time unit after
// the releasing edge) cannot reach a compare.
localparam logic [11:0] P2I_V86INT_P0  = 12'hAA0;
localparam logic [11:0] P2I_V86INT_P1  = 12'hAA1;
localparam logic [11:0] P2I_V86INT_P2  = 12'hAA2;
localparam logic [11:0] P2I_V86INT_Q1  = 12'hAA3;
localparam logic [11:0] P2I_V86INT_Q11 = 12'hAAD;
localparam logic [11:0] P2I_V86INT_Q12 = 12'hAAE;
localparam logic [11:0] P2I_V86INT_Q13 = 12'hAAF;
localparam logic [11:0] P2I_V86INT_Q20 = 12'hAB6;
localparam logic [11:0] P2I_V86INT_Q21 = 12'hAB7;
reg        p2i_v86int_last_v;           // a word has executed since the reset
reg [11:0] p2i_v86int_last;             // the address of the last executed word
reg        p2i_v86int_last_lar;         // that word's bus field was LAR
reg        p2i_v86int_redir;            // AA1's protection verdict redirected
reg [31:0] p2i_v86int_tr, p2i_v86int_tmpf, p2i_v86int_fb, p2i_v86int_ind;
wire       p2i_v86int_sz32 = (op_size == 2'd2) && (srcreg_size == 2'd2) &&
                             (op_size_src == 2'd2) && (op_size_du == 2'd2) &&
                             (op_size_dw == 2'd2) && (srcreg_size_src == 2'd2) &&
                             (op_size_sh == 2'd2) && (op_size_rd == 2'd2);
wire [31:0] p2i_v86int_err = (p2i_v86int_tr & 32'hFFFF_FFFC) | 32'h0000_0002;
wire [31:0] p2i_v86int_efl = (p2i_v86int_fb & 32'h0027_7FD5) | 32'h0001_0002;   // P2i Lab (p5): with ID
wire [31:0] p2i_v86int_eip = (D || !evfix_off_sim[8]) ? TMPeIP : {16'h0, TMPeIP[15:0]};         // (eipw)
wire        p2i_v86int_after = p2i_v86int_last_v && (p2i_v86int_last == P2I_V86INT_Q21);
always @(posedge clk) begin
    if (!reset_n) begin
        p2i_v86int_last_v   <= 1'b0;
        p2i_v86int_last     <= 12'h000;
        p2i_v86int_last_lar <= 1'b0;
        p2i_v86int_redir    <= 1'b0;
    end else if (uc_exec) begin
        // (lar)
        if ((uc_aluop == ALUJMP_PTGEN) && (uc_alu_src == 6'h2E) && (uc_source == SRC_IRF2) &&
            (uc_dest == DEST_PROTUN) && !(p2i_v86int_last_v && p2i_v86int_last_lar))
            $fatal(1, "P2I V86INT LAR: the PTGEN 2Eh word at %03x does not follow a LAR word (last word %03x)",
                   uc_addr, p2i_v86int_last);
        // (flow)
        if ((uc_addr == P2I_V86INT_P0) && !(p2i_v86int_last_v && (p2i_v86int_last == 12'h8C1)))
            $fatal(1, "P2I V86INT FLOW: aa0 after %03x, not after 8c1", p2i_v86int_last);
        if ((uc_addr > P2I_V86INT_P0) && (uc_addr <= P2I_V86INT_Q21) && (uc_addr != P2I_V86INT_Q1) &&
            !(p2i_v86int_last_v && (p2i_v86int_last == uc_addr - 12'd1)))
            $fatal(1, "P2I V86INT FLOW: %03x after %03x", uc_addr, p2i_v86int_last);
        if ((uc_addr == P2I_V86INT_Q1) &&
            !(p2i_v86int_last_v && (p2i_v86int_last == P2I_V86INT_P2) && !p2i_v86int_redir))
            $fatal(1, "P2I V86INT FLOW: aa3 after %03x (aa1's verdict redirected: %b)",
                   p2i_v86int_last, p2i_v86int_redir);
        if (p2i_v86int_last_v && (p2i_v86int_last == P2I_V86INT_P2) && !p2i_v86int_redir &&
            (uc_addr != P2I_V86INT_Q1))
            $fatal(1, "P2I V86INT FLOW: %03x after aa2 without a verdict", uc_addr);
        if (p2i_v86int_last_v && (p2i_v86int_last >= P2I_V86INT_P0) &&
            (p2i_v86int_last <= P2I_V86INT_Q20) && (p2i_v86int_last != P2I_V86INT_P2) &&
            (uc_addr != p2i_v86int_last + 12'd1))
            $fatal(1, "P2I V86INT FLOW: %03x after %03x", uc_addr, p2i_v86int_last);
        if (p2i_v86int_after && (uc_addr != 12'h8B1))
            $fatal(1, "P2I V86INT FLOW: %03x after ab7, not 8b1", uc_addr);
        // (pre)
        if (uc_addr == P2I_V86INT_Q1) begin
            if (event_control_inst.interrupt_hw || event_control_inst.no_fault_flag ||
                event_control_inst.rep_fault_flag || (SLCTR[1:0] != 2'b00) ||
                !p2i_v86int_sz32 || !pe)
                $fatal(1, "P2I V86INT PRE: at aa3 interrupt_hw %b no_fault %b rep_fault %b TMP_TR %08x 32-bit sizes %b PE %b",
                       event_control_inst.interrupt_hw, event_control_inst.no_fault_flag,
                       event_control_inst.rep_fault_flag, SLCTR, p2i_v86int_sz32, pe);
            p2i_v86int_tr   <= SLCTR;
            p2i_v86int_tmpf <= data_unit_inst.tmpf;
        end
        if ((uc_addr == P2I_V86INT_Q11) && !flags_backup_active)
            $fatal(1, "P2I V86INT PRE: at aad the flags backup is not active (890's JNFLGB would jump)");
        if (uc_addr == P2I_V86INT_Q12)
            p2i_v86int_ind <= IND;
        if (uc_addr == P2I_V86INT_Q13) begin
            if (tss_access_flag)
                $fatal(1, "P2I V86INT PRE: at aaf the TSS access flag is set (JTSSAF taken)");
            p2i_v86int_fb <= data_unit_inst.flags_backup;
        end
        if (uc_addr == P2I_V86INT_P1)
            p2i_v86int_redir <= prot_redirect_taken;
        // (state)
        if (p2i_v86int_after && (uc_addr == 12'h8B1) &&
            ((data_unit_inst.tmpe !== p2i_v86int_err) ||
             (data_unit_inst.tmpf !== {p2i_v86int_err[15:0], p2i_v86int_tmpf[15:0]}) ||
             (data_unit_inst.tmpb !== 32'd13) || (data_unit_inst.tmpc !== 32'd13) ||
             (data_unit_inst.tmpd !== 32'd13) || (SIGMA !== 32'd13)))
            $fatal(1, "P2I V86INT STATE: at 8b1 TMPE %08x (%08x) TMPF %08x (%08x) TMPB %08x TMPC %08x TMPD %08x SIGMA %08x (13)",
                   data_unit_inst.tmpe, p2i_v86int_err, data_unit_inst.tmpf,
                   {p2i_v86int_err[15:0], p2i_v86int_tmpf[15:0]}, data_unit_inst.tmpb,
                   data_unit_inst.tmpc, data_unit_inst.tmpd, SIGMA);
        if (p2i_v86int_after && (uc_addr == 12'h8B1) &&
            ((EFLAGS !== p2i_v86int_efl) || (EIP !== p2i_v86int_eip) || (ESP !== TMPeSP) ||
             (PROTUN !== p2i_v86int_ind) || prot_transition.active))
            $fatal(1, "P2I V86INT STATE: at 8b1 EFLAGS %08x (%08x) EIP %08x (%08x) ESP %08x (%08x) PROTUN %08x (%08x) transition %b",
                   EFLAGS, p2i_v86int_efl, EIP, p2i_v86int_eip, ESP, TMPeSP, PROTUN,
                   p2i_v86int_ind, prot_transition.active);
        if (p2i_v86int_after && (uc_addr == 12'h8B1) &&
            (!event_control_inst.error_code_flag || !event_control_inst.interrupt_hw ||
             !event_control_inst.fault_combine_active || tss_access_flag || !p2i_v86int_sz32))
            $fatal(1, "P2I V86INT STATE: at 8b1 error_code_flag %b interrupt_hw %b fault_combine %b tss_access %b 32-bit sizes %b",
                   event_control_inst.error_code_flag, event_control_inst.interrupt_hw,
                   event_control_inst.fault_combine_active, tss_access_flag, p2i_v86int_sz32);
        p2i_v86int_last     <= uc_addr;
        p2i_v86int_last_v   <= 1'b1;
        p2i_v86int_last_lar <= (uc_buscode == BUSOP_LAR);
    end
end
// synthesis translate_on

// synthesis translate_off
//=============================================================================
// P2i Lab: check of the short #GP(0) prologue (gp0, 2026-12-23), "P2I GP0"
//=============================================================================
// An instruction that is refused with #GP(0) by itself (INT n, CLI, STI, PUSHF, POPF, IRET, a privileged one, a port) goes through AB8-ABF
// (scripts/ucode_optimize.py) instead of 85D-861, 874-881, 890-89F, 8A0-8B1.
//  (flow)  AB8 only behind one of its five ways in (A9A, 7FE, 802, 846, AD7); AB9-ABF, then 8B2 (or C2A), each behind the one before.
//  (pre)   At AB8, what made the words left out inert: PE = 1, the flags' copy active (890's JNFLGB), no TSS access (85E, 893), no mark of
//          a probe or of a restarted string (874, 899), no level pending (891), no #DF under way.
//  (state) Behind ABF what 8B1 left there: SIGMA = 68h, EFLAGS = (the copy AND 77FD5h) OR 10002h, EIP = TMPeIP, ESP = TMPeSP, the error
//          code 0, error_code_flag, interrupt_hw and fault_combine_active set, the event contributory, 32-bit operand sizes.
logic [11:0] p2i_gp0_last = 12'h0;
logic [31:0] p2i_gp0_fb = 32'h0;
longint      p2i_gp0_n [0:4] = '{default: 0};
wire  [2:0]  p2i_gp0_way = (p2i_gp0_last == 12'hA9A) ? 3'd0 : (p2i_gp0_last == 12'h7FE) ? 3'd1 : (p2i_gp0_last == 12'h802) ? 3'd2 :
                           (p2i_gp0_last == 12'h846) ? 3'd3 : (p2i_gp0_last == 12'hAD7) ? 3'd4 : 3'd7;
wire [31:0]  p2i_gp0_efl = (p2i_gp0_fb & 32'h0027_7FD5) | 32'h0001_0002;   // P2i Lab (p5): with ID
wire         p2i_gp0_in  = (p2i_gp0_last >= 12'hAB8) && (p2i_gp0_last < 12'hABF);
always @(posedge clk)
    if (!reset_n) p2i_gp0_last <= 12'h0;
    else if (uc_exec) begin
        p2i_gp0_last <= uc_addr;
        if (((uc_addr == 12'hAB8) && (p2i_gp0_way == 3'd7)) || ((uc_addr > 12'hAB8) && (uc_addr <= 12'hABF) && !p2i_gp0_in) ||
            (p2i_gp0_in && (uc_addr != p2i_gp0_last + 12'd1)) ||
            ((p2i_gp0_last == 12'hABF) && (uc_addr != 12'h8B2) && (uc_addr != 12'hC2A)))
            $fatal(1, "P2I GP0 FLOW: %03x behind %03x", uc_addr, p2i_gp0_last);
        if ((uc_addr == 12'hAB8) && (p2i_gp0_way != 3'd7)) begin
            p2i_gp0_n[p2i_gp0_way] <= p2i_gp0_n[p2i_gp0_way] + 1;
            if (!pe || !flags_backup_active || tss_access_flag || event_control_inst.no_fault_flag || event_control_inst.rep_fault_flag ||
                prot_transition.active || retcpl_r || (event_control_inst.deliv_class_r == 2'd2))
                $fatal(1, "P2I GP0 PRE: way %0d: PE %b copy %b TSS %b no_fault %b rep_fault %b transition %b %b class %0d", p2i_gp0_way, pe,
                       flags_backup_active, tss_access_flag, event_control_inst.no_fault_flag, event_control_inst.rep_fault_flag,
                       prot_transition.active, retcpl_r, event_control_inst.deliv_class_r);
        end
        if (uc_addr == 12'hABC) p2i_gp0_fb <= data_unit_inst.flags_backup;
        if ((p2i_gp0_last == 12'hABF) &&
            ((SIGMA !== 32'h68) || (EFLAGS !== p2i_gp0_efl) || (EIP !== p2i_v86int_eip) || (ESP !== TMPeSP) ||
             (data_unit_inst.tmpf[31:16] !== 16'h0) || !event_control_inst.error_code_flag || !event_control_inst.interrupt_hw ||
             !event_control_inst.fault_combine_active || (event_control_inst.deliv_class_r == 2'd0) || tss_access_flag ||
             prot_transition.active || !p2i_v86int_sz32))
            $fatal(1, "P2I GP0 STATE: at %03x SIGMA %08x EFLAGS %08x (%08x) EIP %08x (%08x) ESP %08x (%08x) TMPF %08x code %b hw %b combine %b class %0d TSS %b sizes %b",
                   uc_addr, SIGMA, EFLAGS, p2i_gp0_efl, EIP, p2i_v86int_eip, ESP, TMPeSP, data_unit_inst.tmpf, event_control_inst.error_code_flag,
                   event_control_inst.interrupt_hw, event_control_inst.fault_combine_active, event_control_inst.deliv_class_r, tss_access_flag,
                   p2i_v86int_sz32);
    end
final $display("[z486] gp0 coverage: INT n %0d, CLI STI PUSHF POPF %0d, IRET %0d, privileged %0d, ports %0d", p2i_gp0_n[0], p2i_gp0_n[1],
               p2i_gp0_n[2], p2i_gp0_n[3], p2i_gp0_n[4]);
// synthesis translate_on

// synthesis translate_off
// P2I HLDFL (data_access.sv): no word may read OPR_R while data that a flush had handed over, by the former rule, still wait
always @(posedge clk)
    if (reset_n && data_access_inst.p2i_hfl_r && uc_exec && ((uc_source == SRC_OPR_R) || (uc_alu_src == ALUSRC_OPR_R)))
        $fatal(1, "P2I HLDFL: word %03x reads OPR_R, whose data wait since a flush", uc_addr);
// synthesis translate_on

endmodule
