//
// Data Access Pipeline
// Direct loads, microcode reads, RMW and direct stores through the L1 probe port and sidecar TLB
//
`include "z486_platform.svh"
`default_nettype none
module data_access
    import z486_pkg::*;
(
    // Clock and reset
    input  logic                    clk,
    input  logic                    reset_n,
    // L1 data cache: probe/resolve port and direct store port
    input  logic                    dcache_vipt_probe_accepted,
    input  logic                    dcache_vipt_probe_direct_accepted,
    input  logic                    paging_preread_prio,            // P2i Lab (prbq): a request of the paging unit holds the L1's read port
    input  logic                    dcache_vipt_probe_share_cand,   // P2i Lab (pshare): the sharing arm, address-free
    input  logic                    dcache_vipt_share_eq_q,         // its set/word equality, one clock later
    input  logic                    dcache_vipt_probe_ready,
    input  logic [31:0]             dcache_vipt_resolve_data,
    output logic [1:0]              dcache_vipt_res_lane,        // P2i Lab (hvfold, l1_cache.sv): where the load's first byte stands, and the byte of its sign
    output logic [1:0]              dcache_vipt_res_tb,
    input  logic [16:0]             dcache_vipt_res_bb,          //   {the sign, the second byte, the first byte}
    input  logic                    dcache_vipt_resolve_hit,
    input  logic                    dcache_vipt_hit_core,        // P2i Lab: the hit without resolve_valid
    input  logic                    dcache_vipt_fill_start,      // the miss's fill started
    input  logic                    dcache_vipt_miss_retry,      // P2i Lab (fillrp): the miss may be tried again
    input  logic                    dcache_fill_wr_open,         // P2i Lab (sthold): the L1 fills a line and holds the store that comes now
    input  logic                    dcache_vipt_fill_resp_valid, // its missing dword
    input  logic [31:0]             dcache_vipt_fill_resp_data,
    input  logic                    dcache_fill_now,             // P2i Lab (dinmem): its parts (l1_cache.sv)
    input  logic [3:0]              dcache_fill_sq_be,
    input  logic [31:0]             dcache_fill_sq_data,
    input  logic [31:0]             dcache_fill_dout_r,
    input  logic [31:0]             dcache_fill_din,             //   and the memory's own output
    input  logic                    dcache_wr_ready,
    input  logic                    fast_store_accepted,
    output logic [11:0]             dcache_vipt_probe_offset,
    output logic                    dcache_vipt_probe_valid,
    output logic                    dcache_vipt_probe_d2,         // P2i Lab (probesel): it is a direct load's at its issue
    output logic [11:0]             dcache_vipt_pra_oth,          // P2i Lab (prad, l1_cache.sv): the probe's page offset but for the address adder's sum,
    output logic                    dcache_vipt_pra_ea,           //   whether that sum is in it,
    output logic [1:0]              dcache_vipt_pra_ld,           //   and {the store in EX would give way to it, D2 holds a direct load}
    output logic [31:0]             dcache_vipt_resolve_phys_addr,
    output logic [31:0]             dcache_vipt_resolve_phys_a,   // P2i Lab (tlbsel): the sidecar's PFN address
    output logic [31:0]             dcache_vipt_resolve_phys_b,   // P2i Lab (tlbsel): the address without a match
    output logic                    dcache_vipt_resolve_sel_a,    // P2i Lab (tlbsel): paging on and the sidecar hit
    output logic                    dcache_vipt_resolve_valid,
    output logic                    dcache_vipt_resolve_fill,    // a miss may fill at once
    output logic [3:0]              fast_store_be,
    output logic                    fast_store_valid,
    output logic                    fast_store_vnf,     // P2i Lab (fsnf): the same before its own segment check
    output logic                    fast_store_yield,   // P2i Lab (spre): the next load's probe is beside it
    output logic [31:0]             fast_store_wdata,   // P2i Lab (stdat): an RMW's result (SIGMA) or a crossing store's
                                                        // second part; a direct store's data are mem_wdata
    output logic                    fast_store_other,   // P2i Lab (stdat): the port takes one of those two (registers)
    output logic [1:0]              fast_store_off,     // P2i Lab (stdat): the byte offset at which the data are placed
    output logic                    fast_store_own,     // P2i Lab (stown): the cache request's address is this port's, taken or not
    output logic [31:0]             fast_store_phys,    //   and that address
    output logic [31:0]             rmw_fast_phys_r,
    output logic [31:4]             rmw_fast_line_r,    // P2i Lab (rmwkill): its linear line
    output logic [3:0]              rmw_fast_lo_r,      // P2i Lab (xrmw): its in-line offset
    output logic [31:0]             st_phys,
    output logic                    st_route,
    output logic                    st_vid_ok,       // P2i Lab (fmvid): the word's operand lies in the video memory (the sidecar's page)
    output logic                    st_pg_known,     // P2i Lab (fmvpg): the sidecar knows the physical page of the word's operand in this clock
    output logic                    fmv_vid_push,    //   the short loop's double word goes to the posted video writes' queue
    output logic                    st_take,
    // Paging unit and sidecar TLB
    input  logic [31:0]             CR0,
    input  logic                    mem_accepted,
    input  logic                    mem_servicing,
    input  logic                    paging_demand_idle,
    input  logic [1:0]              pg_cpl,
    input  logic [1:0]              iss_cpl,              // P2i Lab (xrdcpl): the level of the instruction in D2
    input  logic                    vipt_tlb_dirty,
    input  logic [3:0]              vipt_tlb_raw,         // P2i Lab (xhit): {writable, user, dirty, device page}, without the hit
    input  logic                    vipt_tlb_hit,
    input  logic                    vipt_tlb_is_vga_mem,
    input  logic [3:0]              ramin,                        // P2i Lab (ramin, a20cls): the installed RAM, the A20 gate (z486_pkg.sv)
    input  logic [31:0]             vipt_tlb_phys_addr,
    input  logic [31:0]             vipt_tlb_pfn_addr,            // P2i Lab (tlbsel): the sidecar's PFN address
    input  logic [31:0]             vipt_tlb_linear_q,            // P2i Lab (tlbsel): the sidecar preread's linear address
    input  logic                    vipt_tlb_user,
    input  logic                    vipt_tlb_writable,
    output logic                    sidecar_bg_pre,
    output logic                    st_tlb_pre,
    output logic                    vipt_pre_en,          // P2i Lab (prenab): the TLB's preread is made in this clock
    output logic [1:0]              ucrd_cpl_r,
    output logic                    ucrd_hit,
    output logic [31:0]             ucrd_linear_r,
    output logic                    ucrd_phys_ok_r,
    output logic [31:0]             ucrd_phys_r,
    output logic                    ucrd_route_pre,
    output logic [1:0]              ucrd_size_r,
    output logic                    ucrd_slow_req_r,
    output logic                    ucrd_slow_submit,
    output logic                    ucrd_slow_wait_r,     // missed: in paging
    output logic                    ucrd_take,            // a microcode read probes now
    output logic                    ucrd_busy_o,          // P2i Lab (xferlim): one is on its way
    output logic                    ucrd_x87_r,
    output logic                    ucrd_x87_fw,         // P2i Lab (xdir): that read waits for its line's fill,
    output logic                    ucrd_x87_v,          //   or a probe of a microcode or x87 read is under way
    output hardwired_load_payload_t vipt_load_slow_r,
    output logic [31:0]             vipt_preread_linear,  // P2i Lab (probemux): paging's TLB preread address
    output logic                    vipt_slow_addr_owned,
    output logic                    vipt_slow_phys_ok_r,
    output logic [31:0]             vipt_slow_phys_r,
    output logic                    vipt_slow_submit,
    // Address and segmentation units
    input  logic                    ds_flat,
    input  logic [31:0]             ind_linear,
    input  logic [31:0]             lin_iss,             // P2i Lab (owntwo): its two registers, and which of them it is
    input  logic [31:0]             lin_exe,
    input  logic                    lin_own,
    input  logic                    ind_linear_valid,
    input  logic [31:0]             issue_ind_linear,
    input  logic [1:0]              issue_ind_linear_low,
    input  logic [31:0]             issue_load_linear,
    input  logic [1:0]              issue_load_low,
    input  logic [31:0]             issue_mem_linear,
    input  logic [31:0]             iml_m,                // P2i Lab (linsel): its pieces: base and terms; the same 64 KB below,
    input  logic [15:0]             iml_w,                //   bits 31:16; a 16-bit offset wraps; a ModR/M address; one of 16
    input  logic                    iml_c,                //   bits; the address of the other kinds, else 0 (address_unit.sv)
    input  logic                    iml_ea,
    input  logic                    iml_ea16,
    input  logic [31:0]             iml_oth,
    input  logic                    pe,
    input  logic                    vm,
    input  logic                    seg_gp_fault,
    input  logic                    seg_limit_fault_any, // P2i Lab: the presented word's limit check
    input  logic [1:0]              seg_lim_f,           // P2i Lab (limlast): its answer from each register of the offset,
    input  logic                    seg_lim_on,          //   and whether it counts: the word asks for memory
    input  logic                    seg_room8,           // P2i Lab (m64x): 8 bytes from its offset fit
    input  logic                    seg_stack_fault,     //   and its segment is SS
    input  logic                    ss_flat32,
    // P2i Lab: 16-bit stack, pointer away from its ends (z486.sv's ss_direct16), in two parts:
    // every term but the ESP compare, and the compare (the candidate takes it at its last LUT)
    input  logic                    ss_direct16_pre,
    input  logic                    ss16_room_esp,
    input  logic [5:0]              seg_readable,     // per segment: a read needs no microcode check
    // Data unit: load writeback and operands
    input  logic [31:0]             forwarded_esp,
    input  logic [31:0]             mem_wdata,
    input  logic                    mem_wd_own,         // P2i Lab (stnear): mem_wdata by its parts: the word's own source counts,
    input  logic [31:0]             mem_wd_dest,        //   that source (dest_value, the latest of them),
    input  logic [31:0]             mem_wd_rest,        //   and everything else that it may be
    output logic                    store_wd_own,       //   the first and the last of them for the L1's and the bus's registers
    output logic [31:0]             store_wd_rest,
    input  logic [31:0]             OPR_R,
    input  logic [31:0]             SIGMA,
    output logic                    direct_wb_retire,
    output logic                    fast_opr_commit,
    output logic [31:0]             fast_opr_data,
    output logic [31:0]             fast_opr_live,           // P2i Lab (oprone): the resolving dword's bytes in OPR_R's places
    output logic [3:0]              fast_opr_lg,             //   the bytes that take it
    output logic [31:0]             fast_opr_oth,            //   the other bytes, 0 where it is taken
    output logic [3:0]              fast_opr_dg,             // P2i Lab (dinopr): the bytes that take the dword that the memory gives in this clock
    output logic [31:0]             fast_opr_din,            //   its bytes in OPR_R's places
    output logic                    fast_opr_junk,           //   (simulation) nothing comes in this clock
    output logic                    vipt_load_alu_dst_capture,
    output logic [31:0]             vipt_load_alu_dst_capture_data,
    output logic                    vipt_load_capx,          // P2i Lab (wbcap): the capture is the EX token's (its dword: the L1's)
    output logic                    vipt_load_capw2,         // P2i Lab (capw): the upper bit of the captured register's number
    output logic [7:0]              vipt_load_cap_oh,        // P2i Lab (capreg, below): the captured register, one bit each
    output logic [31:0]             vipt_load_caps_data,     //   else this dword, formatted
    output logic [3:0]              vipt_load_capk,          // P2i Lab (capmis): {a load waits for its line; its operand is a double word, a byte; sign-extended},
    output logic [32:0]             vipt_load_capf,          //   that line's double word: {bits 31:16, the operand's sign, its second byte, its first one},
    output logic [31:0]             vipt_load_capo,          //   and the other two sources' operand, formatted
    output logic [2:0]              vipt_load_alu_dst_capture_dst,
    output logic [1:0]              vipt_load_alu_dst_capture_size,
    output logic                    vipt_load_alu_dst_capture_imm,    // P2i Lab (cmpd): an immediate
    output logic [31:0]             vipt_load_alu_dst_capture_immval, //   operand, captured instead
    output logic [4:0]              vipt_load_wb_alu_op_r,
    output logic                    vipt_load_wb_noreg_r,             // P2i Lab (cmpd): flags only
    output logic                    vipt_load_wb_rev_r,               //   memory is the left operand
    output logic [31:0]             vipt_load_wb_data,
    output logic [7:0]              vipt_load_wb_dst_onehot_r,
    output logic [7:0]              vipt_load_wb_fwd_mask_r,   // forwarded GPR (not an M3 ALU load)
    output logic                    vipt_load_wb_fwd_v_r,      // P2i Lab (eatwo): the same as a valid bit and a number
    output logic [2:0]              vipt_load_wb_fwd_ix_r,
    output logic [2:0]              vipt_load_wb_fwd_vc_r,     // P2i Lab (ldeq): the valid bit for the readers of {the shifter, SRCREG, DSTREG}
    output logic [2:0]              vipt_load_wb_dst_r,
    output logic [7:0]              vipt_load_wb_woh_r,        // P2i Lab (splitw): the register it names (a byte's own), one bit each
    output logic                    vipt_load_wb_is_alu_r,
    output logic [1:0]              vipt_load_wb_size_r,
    output logic [31:0]             vipt_load_wb_target_r,
    output logic                    vipt_load_wb_valid_r,
    // D2 instruction and issue
    input  logic                    d2_vipt_ea_hazard,
    input  logic [31:0]             EIP,
    input  logic                    hardwired_off,
    input  dec_entry_t              i_bus,
    input  iss_class_t              d2_cls,           // P2i Lab (d2pre): its issue class, registered
    input  logic                    dl_mode,          // P2i Lab (dl): an x87 m32 form may go as a direct load,
    input  logic                    dl_rq,            //   P2i Lab (dlreq): but not while a request to the x87's port stands (paging_unit.sv);
    input  logic                    dl_room,          //   the FPU's queue has a place for its command
    output logic                    d2_cand_ex_ok,    //   a direct load may issue beside the token in EX
    output logic                    vipt_x87_go,      //   such a load ends in this clock: its command goes to the queue
    output logic                    vipt_x87_any,     //   ...one is on its way (in EX or on the slow path)
    input  logic                    i_issue,
    input  logic                    single_step,
    output logic                    d2_plain_load_overlap_ready,
    input  logic                    d2_alu_slot_ok,   // P2i Lab (aluslot): the D2 successor may overlap an ALU load
    output logic                    d2_vipt_candidate,
    output logic                    d2_cand_sx0,      // P2i Lab (d2pre): ...is sx0, or sy0 with room on a 16-bit stack;
    output logic                    d2_cand_sy0,
    output logic                    d2_load_ok,       //   the conditions of d2_vipt_load beside it;
    output logic                    d2_overlap_ok,    //   d2_plain_load_overlap_ready but for what D2 holds
    output logic                    d2_overlap_hq,    // P2i Lab (ishit): d2_overlap_ok if the token in EX hits; and that hit but for
    output logic                    vipt_ex_hit_side, //   the L1's answer (dcache_vipt_hit_core)
    output logic                    d2_vipt_load,
    output logic                    d2_vipt_pipe_ready,
    output logic                    d2_vipt_pop,
    output logic                    d2_vipt_ret,
    output logic                    d2_vipt_rmw,
    output logic                    d2_vipt_rmw_iss,      // P2i Lab (rmwacc): the same for the issue
    output logic                    d2_vipt_rmw_candidate,
    output logic                    vipt_issue_load,
    output logic                    xload_cross_event,  // P2i Lab (xload): a crossing load's merge cycle (pacer)
    output logic                    xstore_cross_event, // P2i Lab (xstore): a crossing direct store's part 2 (pacer)
    // Microsequencer and core control
    input  logic                    any_fault,
    input  logic                    any_fault_iss,    // P2i Lab (divheld): any_fault without a divide's overflow
    input  logic                    wb_fault,         // P2i Lab: any_fault without the segment #GP, nor a divide's overflow (tokwb)
    // synthesis translate_off
    input  logic                    p2i_div_ovf,
    // synthesis translate_on
    input  logic                    gp_fault_trigger,
    input  logic [3:0]              seg_lim_p,           // P2i Lab (limlast): the same in its parts: the limit check's four halves,
    input  logic                    gp_lim_en,           //   whether they count,
    input  logic                    gp_others,           //   the other causes
    input  logic                    gp_early,            // P2i Lab (xflt): its part that no segment check is in (registers only)
    input  dec_entry_t              i_ex,
    input  logic                    i_first,
    input  logic                    i_rni_delay,
    input  logic                    interrupt_entry,
    input  logic [1:0]              mem_eff_size,
    input  logic                    mem_is_io,
    input  logic                    mem_op_eligible,
    input  logic                    mem_op_elig_ns,       // P2i Lab (x1cross): the same without the holds that stall by themselves
    input  logic                    q_flush,
    input  logic                    stall,
    input  logic                    stall_invlpg,
    input  logic                    stall_wio,
    input  logic                    stall_x87_direct,
    input  logic                    uc_active,
    input  logic [11:0]             uc_addr,
    input  logic [11:0]             uc_addr_mem_r,
    input  logic [5:0]              uc_buscode,
    input  logic                    uc_busreq,
    input  logic                    uc_bus_or_dly,
    input  logic                    uc_data_busreq,
    input  logic                    uc_exec,
    input  logic                    uc_is_check_write,
    input  logic                    uc_is_mem_busop,
    input  logic                    uc_is_write,
    input  logic                    uc_p_pure_dly,
    input  logic                    fmv_rd,               // P2i Lab (fmv): a read word of REP MOVS's short loop is in EX
    input  logic                    fmv_wr,               // P2i Lab (fmv): ...a write word
    input  logic [19:0]             fmv_page,             // P2i Lab (fmv): the physical page it writes
    input  logic                    fmv_vid,              // P2i Lab (fmvid): it is in the video memory
    input  logic                    vwq_full,             //   whose queue (bus_unit.sv) has no room
    input  logic                    x87_direct_mem_req,
    input  logic                    x87_direct_wide,      // P2i Lab (m64x): ...an m64 load's, for both dwords
    input  logic                    x87_iss_req,          // P2i Lab (xrd1): an x87 m32 load may read its operand at its issue
    output logic                    x87_iss_taken,        // ...the L1 took that probe
    input  logic                    x87_iss_wide,         // P2i Lab (m64y): ...an m64 load its low dword,
    output logic                    x87_iss_xgo,          // ...which hit: the high one is being read,
    input  logic                    x87_wide_fast,        // ...and both probes of a two-dword read overlap
    output logic                    ucrd_x87w_hit,        // P2i Lab (m64x): both dwords read (high: resolve data)
    output logic [31:0]             ucrd_x87w_lo,         // P2i Lab (m64x): ...the low one
    output logic                    ucrd_x87_fill,        // P2i Lab (x87fill): an x87 read's missing dword is here
    output logic                    x87_iss_fill,         // P2i Lab (x87fill): the read at the issue missed and waits for it
    output logic                    pop_direct_r,
    output logic                    rd_fast_finish,
    output logic                    rd_fast_valid_r,
    output logic                    ret_redirect,
    output logic                    rmw_fallback_delay_r,
    output logic                    rmw_fb_go_r,      // P2i Lab (rmwfb): ...its first step: the ROM is sent to the instruction's routine
    output logic                    rmw_fb_step_r,    // P2i Lab (rmwfb): ...its second: the ROM goes on to that routine's next word
    input  logic                    rom_moves,        // P2i Lab (rmwfb): the microcode ROM moves in this clock
    input  logic [11:0]             i_fb_entry,       // P2i Lab (rfb): recipe_fallback_entry of the instruction, a register (z486.sv, uctgt)
    output logic                    rmw_fast_active_r,
    output logic                    stall_fast_store,
    output logic                    stall_rmw_probe,
    output logic                    stall_ucrd,
    output logic                    vipt_load_ex_probed_r,
    output hardwired_load_token_t   vipt_load_ex_r,
    output logic                    vipt_load_exec_block,
    output hardwired_load_token_t   vipt_load_replay_r,
    output logic [7:0]              vipt_replay_dst_onehot,   // P2i Lab (payfree): its destination, also before the slot holds it
    output logic                    vipt_load_slow_busy,
    output logic                    vipt_load_front,      // P2i Lab (clwait): a direct load waits behind an older one that has not ended
    output logic                    ucrd_miss_o,          // P2i Lab (clwuc): a microcode read has missed and its double word is on its way
    output logic                    vipt_load_slow_wait_r,
    output logic                    vipt_seg_fault,      // P2i Lab: a dropped direct load's #GP / #SS
    output logic                    vipt_seg_wait,       // P2i Lab (ldlim): it waits for the store in front, or is raised
    output logic                    vipt_seg_ss          //   on SS
);

wire        vipt_load_ex_hit;
wire       vipt_load_wb_ret_r;         // the retiring load is a RET
wire [31:0] d2_ret_esp;                // the RET's ESP after its pop (and imm16)
// P2i Lab (space, 2026-12-23): +p2i_dasp_break=N (simulation only): broken versions for the checks of this file's space changes, which
// say which number is theirs
logic [3:0] dasp_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_dasp_break=%d", dasp_break_sim)) dasp_break_sim = 4'd0;
// synthesis translate_on
wire       d2_vipt_alu;                // ALU register,memory via registered VIPT data
wire       d2_vipt_older_store;         // Current EX uop must enter paging before a younger load
wire [2:0] d2_vipt_dst;
wire [7:0] d2_vipt_dst_onehot;
// P2i Lab (cmpd): a direct CMP / TEST (the Fast core): its token's operation (CMP = SUB, TEST = AND:
// decoded_alu_op names neither), its immediate (carried in esp_restore, a POP's field: an ALU token
// is never a POP), and whether the write-back token's operand was that immediate (checks only).
wire [4:0] d2_vipt_alu_op;
wire [31:0] d2_vipt_esp_restore;
wire       vipt_load_wb_imm_r;
wire [1:0] d2_vipt_mem_size;
wire [1:0] d2_vipt_write_size;
hardwired_load_result_t d2_vipt_result_kind;
reg        vipt_load_slow_req_r;
// A direct-load miss whose line fill the L1 started from the probe itself
// waits for the missing dword there instead of entering paging.
reg        vipt_load_fill_wait_r;
`Z486_KEEP logic [2:0] wb_fwd_vc_k;                   // P2i Lab (ldeq): copies of vipt_load_wb_fwd_v_r, one for each group of readers
assign vipt_load_wb_fwd_vc_r = wb_fwd_vc_k;
wire       vipt_load_fill_done = vipt_load_fill_wait_r && dcache_vipt_fill_resp_valid;
assign     ret_redirect = vipt_load_wb_valid_r && vipt_load_wb_ret_r;
reg [31:0] vipt_load_wb_data_r;
reg        vipt_load_overlap_r;        // Plain-load successor owns EX while load completes
// P2i Lab: vipt_seg_fault_r, the cycle in which the segment fault of a direct load dropped past
// its limit is raised (vipt_ex_limit_fault below), keeps the slow path's interlock.
reg        vipt_seg_fault_r;
// P2i Lab (ldlim, 2026-12-22): THE LIMIT FAULT OF A DIRECT LOAD WAITS FOR THE STORE IN FRONT OF IT. It was raised in the clock behind the
// load's EX cycle, and the microcode's address took it in the next one: when a store in front was still with the paging unit (its page
// not in the TLB, its second part on its way), that address stood still, and the fault was lost: "push eax / mov edx, [ebx]" went on
// with EDX unchanged, and an ADD or a MOVZX from memory raised #GP with another error code. vipt_sf_r now holds the slow path's
// interlock from that clock on, as a miss does, and the fault is raised when nothing in front is on its way; a page fault of that
// store, older, comes before it and ends both. Check "P2I LDLIM" (z486.sv). +p2i_ldlim_off (simulation): as before.
reg        vipt_sf_r;                  // a load dropped past its limit waits, or its fault is raised
logic      ldlim_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_ldlim_off")) ldlim_off_sim = 1'b1;
// synthesis translate_on
reg        vipt_seg_ss_r;
// P2i Lab (xload): a direct load whose operand crosses a dword boundary inside its page (a dword at
// offsets 1 to 3, a word at offset 3) reads its two dwords through the probe port instead of
// paging's split access (about 9 cycles more than an aligned load on the Fast core; the i486 adds 3
// clocks, appendix E assumption 2). Phase A: the token's own EX cycle resolves the first dword; on a
// hit it is kept (vipt_xa_r) and the token stays in EX unprobed with vipt_ex_xb_r set, so that
// ex_reprobe (or the replay slot) probes the next dword; phase B: that dword resolves as a contained
// load (vipt_xbd_r), and in the next cycle (vipt_xm_r, a slow-busy state like a fill's wait) the
// write-back is set from the two, as a fill's dword sets it. A miss of either dword takes paging's
// path as before (paging reads both halves again; a probe has no side effect). RET tokens, an
// operand whose second dword is in the next page, and an EX token with a younger token in the replay
// slot keep paging's path. No younger load issues beside the token (d2_vipt_pipe_ready) and no
// successor overlaps its second dword (d2_plain_load_overlap_ready). The pacer's misaligned-access
// clocks (ev_misalign) come from paging's split; xload_cross_event pulses in the merge cycle
// instead. +p2i_xload_off (simulation only): the former rule, every crossing operand through paging.
reg        vipt_ex_xb_r;     // the oldest token reads its second dword (in EX or in the replay slot)
// synthesis translate_off
reg [31:0] vipt_xa_r;        // its first dword   (xpair: the former registers, for the check)
reg [31:0] vipt_xbd_r;       // its second dword
// synthesis translate_on
// P2i Lab (xpair, space only, 2026-12-23): ONE PAIR OF DOUBLE WORDS FOR EVERY OPERAND THAT CROSSES TWO (a direct load, a fast RMW, a microcode
// or x87 read), and for a read's data that wait beside OPR_R. Each had registers and a shifter of its own. Never two of them are on their
// way at a time: a crossing load or RMW holds back the issue, a microcode read waits for the loads in front of it, and nothing issues or
// reads while such a read or its data wait. The first double word is taken with the operand's lane in every clock in which the pair is
// free, from the L1 or a fill, and kept once the second is asked for (or the data wait); the second one likewise. One shifter places
// both (xp_m). Checks "P2I XPAIR" (the former registers at each use), "P2I OPRONE", "P2I WBTOK". +p2i_dasp_break=N (simulation only, broken
// versions for them): 5, the data that wait beside OPR_R are not kept; 6, the lane is always a direct load's.
reg [31:0] xp_a_r;           // the first double word, or the only one of data that wait
reg [31:0] xp_b_r;           // the second
reg [1:0]  xp_lane_r;        // the operand's offset in the first
reg        vipt_xm_r;        // the merge cycle: the write-back is set from the two dwords
wire       vipt_ex_xpend;    // the EX token is a crossing load that may take phase A
assign vipt_load_slow_busy = vipt_load_slow_req_r || vipt_load_slow_wait_r ||
                             vipt_load_fill_wait_r || vipt_sf_r || vipt_xm_r;                  // (ldlim)
wire       vipt_load_busy = vipt_load_ex_r.valid || vipt_load_replay_r.valid ||
                            vipt_load_slow_busy || vipt_load_wb_valid_r;
wire       vipt_load_retire;

// Microcode reads on the probe/resolve pipeline: the set is preread in the RD
// cycle and translation and tag finalize the next (the L1 contract), so no
// live TLB lookup sits in the RD cycle. A miss goes to paging's registered
// path.
reg        ucrd_valid_r;               // probed last cycle; resolves now
// A bus read updates OPR_R no earlier than the routine's next bus or DLY
// uop, and the microcode relies on it: LD_DESCRIPTOR reads the second
// descriptor dword while the uops before its DLY still use the first. A hit
// resolving under any other uop holds its data and commits at that next bus
// or DLY uop (or at the end of the instruction); a bus uop that finds it held
// waits one cycle, as it would wait for the slow path's read.
reg        ucrd_held_r;
// synthesis translate_off
reg [31:0] ucrd_held_data_r;           // (xpair: the former register, for the check)
// synthesis translate_on
// A first-uStep or x87 read stops every uop after a miss (its DLY may fold
// the RNI), as does a read whose DLY passed the resolve cycle. Otherwise a
// missed read in a routine is a bus read in flight: only bus and DLY uops,
// and the instruction's delay slot, wait for OPR_R.
reg        ucrd_strict_r;
// A microcode-read miss whose line fill the L1 started from the probe waits
// for the missing dword there instead of entering paging.
reg        ucrd_fill_wait_r;
wire       ucrd_fill_done = ucrd_fill_wait_r && dcache_vipt_fill_resp_valid;
wire       ucrd_miss_busy = ucrd_slow_req_r || ucrd_slow_wait_r || ucrd_fill_wait_r;
// In the resolve cycle a uop runs only when the read's translation was
// already known good in the RD cycle (the sidecar held its page), so no
// fault can follow, or when the read is one whose next word writes only
// scratch state (P2i Lab, timing study 6, str-p1: the MOVS and CMPS reads,
// ucrd_next_scratch below); a bus operation always waits, keeping memory
// order behind a possible miss. After a miss the uops wait as
// ucrd_strict_r and stall_ucrd's last term say.
reg        ucrd_tlbok_r;               // the resolve-cycle word may run
reg        ucrd_iss_r;                 // P2i Lab (xrd1): the read is an x87 operand's, probed at its issue
logic      xrd1_break_sim = 1'b0;      // P2i Lab (xrd1): +p2i_xrd1_break (simulation)
// synthesis translate_off
initial if ($test$plusargs("p2i_xrd1_break")) xrd1_break_sim = 1'b1;
// synthesis translate_on
wire       x87_iss_take;               // P2i Lab (xrd1): see ucrd_take
// P2i Lab (x87fill, the Fast core only, 2026-12-15): an x87 operand read of one dword that misses
// starts its line fill from its probe, as an integer load and a microcode read do, and takes the
// missing dword in the cycle it comes. It used to go through paging and the cache's port (three
// cycles more), and the read made at the issue (xrd1) was dropped on a miss and made again by the
// overlay: that one now waits for its dword too (x87_iss_fill keeps x87_unit's read outstanding). A
// read without a translation, a VGA address, or an m64 load's two dwords (ucrd_x_r) go as before.
// +p2i_x87fill_off (simulation): as before; +p2i_x87fill_noiss: only the read at the issue as
// before. +p2i_x87fill_break=N (simulation only, broken versions for the tests): 1, x87_unit takes
// the probe's data instead of the fill's; 2, an m64 load's two dwords start a fill too.
`ifdef P2I_CORE_FAST
localparam bit X87FILL = 1'b1;
`else
localparam bit X87FILL = 1'b0;
`endif
logic       x87fill_off_sim = 1'b0, x87fill_noiss_sim = 1'b0;
logic [3:0] x87fill_break_sim = 4'd0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_x87fill_off")) x87fill_off_sim = 1'b1;
    if ($test$plusargs("p2i_x87fill_noiss")) x87fill_noiss_sim = 1'b1;
    if (!$value$plusargs("p2i_x87fill_break=%d", x87fill_break_sim)) x87fill_break_sim = 4'd0;
end
// synthesis translate_on
wire       x87fill_now = X87FILL && !x87fill_off_sim && !(x87fill_noiss_sim && ucrd_iss_r);
assign     ucrd_x87_fill = X87FILL && ucrd_fill_done && ucrd_x87_r;
assign     ucrd_x87_fw = ucrd_fill_wait_r && ucrd_x87_r;                    // P2i Lab (xdir)
assign     ucrd_x87_v  = ucrd_valid_r;
assign     x87_iss_fill = X87FILL && ucrd_valid_r && ucrd_iss_r && dcache_vipt_fill_start;
// A pure DLY may pass the resolve cycle only on that rule: otherwise, after a
// TLB miss, a DLY that folds its instruction's RNI (MOV r,m) would retire and
// the delay slot copy a stale OPR_R before the slow path returns or faults.
// A listed read's DLY has no RNI and reads no OPR_R; when the read misses,
// the uops after it wait (ucrd_strict_r), and a fault that follows finds only
// scratch state written (IND with its segment, SIGMA and the microcode flags,
// TMPC), which every fault entry sets up again before reading it.
// P2i Lab (xucrd): a microcode read whose operand crosses a dword boundary inside its page (a dword
// at offsets 1 to 3, a word at offset 3; not an x87 read, not at its page's last dword,
// [11:2] = 3FFh) took paging's split access (PUSH [m] at offset 1: 6 cycles more than aligned).
// It now probes its two dwords on the probe/resolve pipeline: phase A, the take probes its first
// dword and resolves it as before (ucrd_valid_r with ucrd_x_r); on a hit the dword is kept
// (ucrd_xa_r) and phase B (ucrd_xb_r) probes the next dword (ucrd_xb_lin_r) when the probe port
// is free (ucrd_xprobe), resolving it in the next cycle as a read whose translation is known good
// (ucrd_tlbok_r: same page); its hit is the operand from both dwords (xload_merge), committed as
// any hit (or held to the next bus or DLY uop). Every uop waits from A's resolve until B probes
// (ucrd_xstall). A miss of either dword (TLB, permission, VGA aperture, cache) enters paging
// from the token without a pretranslated address, so that paging splits the access as before;
// the L1 starts no fill from such a probe. The pacer counts the misaligned access in B's hit
// (xload_cross_event). +p2i_xucrd_off (simulation only): the old rule. +p2i_xucrd_break=N
// (simulation only, broken versions for the check p2i_xucrd): 1, the dwords merged the wrong way
// round; 2, the uops run while phase B waits; 3, phase B probes the first dword again; 4, a phase
// B that waits for the port loses the first dword.
// +p2i_xucrd_wait=N (simulation only): phase B waits N more clocks before it may probe, as if the
// port were busy (ucrd_xwait_sim; the waiting path, which the check's own runs never take; the
// results must not change).
logic       xucrd_off_sim = 1'b0;
logic [3:0] xucrd_break_sim = 4'd0;
logic       ucrd_xwait_sim = 1'b0;
// synthesis translate_off
logic [3:0] xucrd_wait_sim = 4'd0;
initial if ($test$plusargs("p2i_xucrd_off")) xucrd_off_sim = 1'b1;
initial if (!$value$plusargs("p2i_xucrd_break=%d", xucrd_break_sim)) xucrd_break_sim = 4'd0;
initial if (!$value$plusargs("p2i_xucrd_wait=%d", xucrd_wait_sim)) xucrd_wait_sim = 4'd0;
// synthesis translate_on
reg        ucrd_x_r;                   // the token's operand crosses a dword (phase A or B)
reg        ucrd_xb_r;                  // phase B: the first dword hit; the next one probes / resolves
// synthesis translate_off
reg [31:0] ucrd_xa_r;                  // the first dword (xpair: the former register, for the check)
// synthesis translate_on
// synthesis translate_off
reg [31:0] ucrd_xb_lin_r;              // the next dword's linear address (xblin: the former register, for the checks)
// synthesis translate_on
// P2i Lab (m64y, the Fast core at its full speed, 2026-12-16): the two probes of an x87 m64 read overlap. Phase B's probe
// goes in phase A's resolve cycle (ucrd_xw_r: the token is in its phase A and its next dword, ucrd_xc_linear, is in the
// page), so that the high dword resolves in the cycle after the low one. A miss of the low one drops it (ucrd_valid_r
// cleared: no fill can come from such a token, ucrd_x_r). A port that is taken in that cycle leaves phase B to the ones
// after, as before. And the low dword may be read at the load's issue (x87_iss_wide, as an m32 operand: xrd1): the token
// goes on to its phase B (x87_iss_xgo) only when the low dword hit and the operand, presented in that cycle, has its eight
// bytes in the page and in the segment (ucrd_iss_xok); else it is dropped and x87_unit's overlay reads the operand from
// the next cycle. 6 -> 4 cycles for FLD m64 or FMUL m64 in the L1.
// +p2i_m64y_off (simulation, x87_unit): as before. +p2i_m64y_break=N (simulation, broken versions for the checks): 1, a
// miss of the low dword at the issue goes on; 2, the eight bytes are not looked at; 3, phase B probes the low dword again.
// +p2i_m64y_late (simulation): the port is always taken in phase A's resolve cycle (the results must not change).
logic [3:0] m64y_break_sim = 4'd0;
logic       m64y_late_sim = 1'b0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_m64y_break=%d", m64y_break_sim)) m64y_break_sim = 4'd0;
initial if ($test$plusargs("p2i_m64y_late")) m64y_late_sim = 1'b1;
// synthesis translate_on
reg        ucrd_xw_r;                  // phase A of an x87 read of two dwords whose phase B probes in the same cycle
// P2i Lab (xblin, space only, 2026-12-23): the next dword's address is counted from the token's own (ucrd_linear_r, kept while the token is in
// flight) also for a phase B that waits for the port, not only for the one in phase A's cycle: it had a register and an adder of its own.
// Check "P2I XBLIN" (simulation: the former register). +p2i_dasp_break=10 (simulation only, a broken version for it): a phase B that
// waits probes the first dword again.
wire        ucrd_xc_same = ((m64y_break_sim == 4'd3) && ucrd_x87_r) || ((xucrd_break_sim == 4'd3) && !ucrd_x87_r) ||
                           ((dasp_break_sim == 4'd10) && ucrd_xb_r);              // (broken versions; 0 in synthesis)
// P2i Lab (isslin, timing only, 2026-12-23): ONE REGISTER TAKES THE ISSUING INSTRUCTION'S LINEAR ADDRESS FROM ITS ADDERS: address_unit.sv's (lin_iss).
// Four others took bits 31:16 of it in the same clock, each behind its own gate and its own way from the adders: this token's (an x87 operand
// read at its issue), the direct load's in EX, that of the second replay place, the fast RMW's. In the clock behind the issue they are
// lin_iss's, which holds just that address then; a mark says so, and the register beside it takes them over in that clock and keeps them.
// Bits 15:0, whose sum is ready earlier, are loaded as before. Checks: "P2I ISSLIN" (simulation: the former registers, whenever a token is there),
// and as before "P2I UCRD0", "P2I PAYFREE", "P2I RDCOPY". +p2i_isslin_break=N (simulation only, broken versions for them): 1, an x87 operand's
// token does not look at lin_iss; 2, nor does it keep it; 3, 4, the same for the load in EX; 5, 6, for the second place; 7, 8, for the RMW.
logic [3:0] isslin_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_isslin_break=%d", isslin_break_sim)) isslin_break_sim = 4'd0;
// synthesis translate_on
reg  [15:0] ucl_lo_r;                  // the token's address, bits 15:0; its bits 31:16, but for the clock behind an x87 operand's issue
reg  [15:0] ucl_hi_r;
assign      ucrd_linear_r = {(ucrd_iss_r && (isslin_break_sim != 4'd1)) ? lin_iss[31:16] : ucl_hi_r, ucl_lo_r};
wire [31:0] ucrd_xc_linear = {ucrd_linear_r[31:12], ucrd_linear_r[11:2] + {9'd0, !ucrd_xc_same}, 2'b00};
wire       ucrd_xstall = (ucrd_valid_r && ucrd_x_r && !ucrd_xb_r && !ucrd_iss_r) ||      // (m64y: a read at the issue holds no word)
                         (ucrd_xb_r && !ucrd_valid_r && (xucrd_break_sim != 4'd2));
// (P2i Lab, xrd1 (chk): a read at the issue does not hold its resolve-cycle word for its translation: that word is
// x87_unit's, held by direct_stall until the load's release, and presents the operand's segment check, which needs
// mem_op_eligible (no stall_ucrd); a miss or a translation that fails is dropped and read again by the overlay)
// P2i Lab (fmv, the Fast core, 2026-12-16): REP MOVS's short loop (z486.sv) reads a double word (fmv_rd) and, in that read's
// resolve cycle, writes the one before it (fmv_wr), still in OPR_R. Both words keep to the two fast ports of the L1:
//   the read waits until it can probe, and never enters paging itself (its miss does, or starts its fill, as any
//   microcode read's: the read after it waits for the data);
//   the write never waits for the read: it takes the direct store port as soon as the L1 and paging can, at its own offset
//   in the physical page that the routine's last write went to (fmv_page, z486.sv), which holds the loop's whole burst;
//   the read's data stays out of OPR_R until the write has taken it (ucrd_hit_hold, ucrd_held_commit below), and a
//   missed read is not given to paging before that (ucrd_slow_submit).
// No fault can come from either word: z486.sv enters and goes on only where the next double words of both sides are in
// their pages and inside their segments (checks "P2I FMV MISMATCH" there and below).
wire       fmv_rd_ready;
wire       fmv_wr_ready;
wire       fmv_wr_take;
assign stall_ucrd = !fmv_wr &&
                       ((ucrd_valid_r && ((!ucrd_tlbok_r && !ucrd_iss_r) || (!uc_p_pure_dly && uc_busreq))) ||
                        (ucrd_held_r && uc_bus_or_dly && !uc_p_pure_dly) ||
                        (ucrd_miss_busy && (ucrd_strict_r || uc_bus_or_dly || i_rni_delay)) ||
                        ucrd_xstall);
wire       ucrd_busy = ucrd_valid_r || ucrd_held_r || ucrd_miss_busy || ucrd_xb_r;
assign     ucrd_busy_o = ucrd_busy;
// P2i Lab (pshare, 2026-12-07): RMW_FAST's rd_fast_probed_r and the EX token's vipt_load_ex_probed_r ("the D2
// probe was accepted") are each kept in two registers: the direct arm (vipt_probe_fire) and every other
// statement that sets or clears the flag in *_probed_q, and the L1's sharing arm without its set/word
// equality in *_pshare_r (set by the D2 issue only, for one clock); the flag is
// *_probed_q || (*_pshare_r && dcache_vipt_share_eq_q), the equality registered in the L1 (l1_cache.sv,
// pshare). rd_fast_probed_r holds between statements, so a clock without one keeps the whole flag
// (rd_fast_probed_q <= rd_fast_probed_r); the EX token's flag is cleared by default in every clock.
// Check "P2I PSHARE" (simulation, after the RMW_FAST block): both flags equal the former registers (kept
// beside them in simulation, loaded with dcache_vipt_probe_accepted as before) in every clock.
// +p2i_pshare_break=2 / 3 (simulation only, broken versions for that check): the EX token's sharing arm
// lasts longer than one clock / a clock without a statement keeps only rd_fast_probed_q.
// P2i Lab (flfree, timing only, 2026-12-22): the two sharing arms no longer look at the flush: a flush, a fault or an interrupt ends
// the token (or the RMW_FAST) itself, and nobody reads its flag then. The segment check of a write, through any_fault, ended in them.
// The check P2I PSHARE compares the flags of what is live.
logic [3:0] pshare_break_da_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_pshare_break=%d", pshare_break_da_sim)) pshare_break_da_sim = 4'd0;
logic      p2i_rd_probed_old;           // the former rd_fast_probed_r (check only)
logic      p2i_ex_probed_old;           // the former vipt_load_ex_probed_r (check only)
// synthesis translate_on
reg        rd_fast_probed_q;            // D2 preread was accepted: direct arm, later statements (pshare)
reg        rd_fast_pshare_r;            // the RMW issue's sharing arm, address-free (pshare)
wire       rd_fast_probed_r = rd_fast_probed_q || (rd_fast_pshare_r && dcache_vipt_share_eq_q);
logic      vipt_load_ex_probed_q;       // the EX token's flag: direct arm, later statements (pshare)
logic      vipt_load_ex_pshare_r;       // the D2 issue's sharing arm, address-free (pshare)
assign vipt_load_ex_probed_r = vipt_load_ex_probed_q || (vipt_load_ex_pshare_r && dcache_vipt_share_eq_q);
reg [15:0] rdl_lo_r;                    // (isslin: bits 15:0; bits 31:16, but for the clock behind the issue)
reg [15:0] rdl_hi_r;
reg        rdl_new_r;                   // the RMW issued with the last edge
wire [31:0] rd_fast_linear_r = {rdl_new_r ? lin_iss[31:16] : rdl_hi_r, rdl_lo_r};
// P2i Lab (rdcopy, timing only, 2026-12-06): a copy of rd_fast_linear_r for the L1 resolve address
// (vipt_resolve_linear), loaded by the same statements (reset, the issue load, the crossing step)
// and kept apart by synthesis (preserve, dont_merge), so that the fitter can place it by the cache's
// tag compare: rd_fast_linear_r has other readers (the probe address, the RMW line), and zt-s1's
// sigma and pacing-debt paths began with a 3.3 ns route from it to the resolve address select
// (rd_fast_linear_r[12] -> vipt_resolve_linear -> vipt_hit_vec_b -> vipt_resolve_hit -> ...). Check
// RDCOPY (end of the module): the copy equals rd_fast_linear_r every clock out of reset.
// +p2i_rdcopy_break=1 / 2 (simulation only, broken versions for that check): the copy misses the
// crossing step / the issue load.
// P2i Lab (rslvp, 2026-12-23: no longer needed, a register of the simulation's)
// synthesis translate_off
reg [31:0] rd_fast_lin_res_r;
// synthesis translate_on
logic [3:0] rdcopy_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_rdcopy_break=%d", rdcopy_break_sim)) rdcopy_break_sim = 4'd0;
// synthesis translate_on
reg [1:0]  rd_fast_size_r;
reg [1:0]  rd_fast_lane_r;
wire [1:0] rmw_fast_size_r;             // (rmwreg, below)
wire [1:0] rmw_fast_lane_r;
// P2i Lab (xrmw): an RMW_FAST operand that crosses a dword inside its page (rd_fast_x_r, set at
// issue) stays on the fast path, read in phases while its entry word holds (stall_rmw_probe), each
// probe resolving in the next cycle as before: phase A, its first dword resolves (rd_fast_xa_r) and
// rd_fast_linear_r steps to the next dword (rd_fast_xb_r); phase B, that dword probes (again if the
// L1 refused it) and resolves (rd_fast_xbd_r); then the entry word runs with the two merged
// (rd_fast_xm_r). A dword that misses, a page that does not allow the write or the VGA aperture sends
// it to the original routine as before (rd_fast_xfail_r). rd_fast_alo_r keeps the operand's in-page
// bits. The store writes the first dword's bytes (rmw_fast_be_r: calc_be_first, since calc_be keeps
// 1111 for a dword at any lane; the shifted SIGMA) and gives the next dword's to the crossing-store
// port (st_x2_r, xstore), which writes them in the next clock.
reg        rd_fast_x_r;
reg        rd_fast_xb_r;
reg        rd_fast_xm_r;
reg        rd_fast_xfail_r;
// synthesis translate_off
reg [31:0] rd_fast_xa_r;               // (xpair: the former registers, for the check)
reg [31:0] rd_fast_xbd_r;
// synthesis translate_on
reg [11:0] rd_fast_alo_r;
wire       rmw_fast_x_r;
reg [3:0]  rmw_fast_be_r;      // the store's (first part's) byte enables
// P2i Lab (rmwreg, space only, 2026-12-23): THE STORE OF A FAST RMW TAKES THE OPERAND'S OFFSET, SIZE AND LINE FROM ITS READ: the read's registers
// keep them until the next RMW issues, whose issue comes at the earliest in the clock in which this store is taken. Only the page (the
// translation is known when the read ends) and the byte enables have registers of the store's. Check "P2I RMWREG" (simulation: the
// former registers, while a store waits or goes). +p2i_dasp_break=9 (simulation only, a broken version for it): the offset is 0.
reg [19:0] rmw_page_r;
assign rmw_fast_phys_r = {rmw_page_r, rd_fast_alo_r};
assign rmw_fast_line_r = {rd_fast_linear_r[31:12], rd_fast_alo_r[11:4]};          // (rmwkill)
// a crossing one's in-line offset: its first part's kill then covers the next line too when the operand crosses into it (prefetch.sv,
// offsets 13-15)
assign rmw_fast_lo_r   = (rd_fast_x_r && (xrmw_break_sim != 4'd5)) ? rd_fast_alo_r[3:0] : 4'd0;
assign rmw_fast_x_r    = rd_fast_x_r;
assign rmw_fast_size_r = rd_fast_size_r;
assign rmw_fast_lane_r = (dasp_break_sim == 4'd9) ? 2'd0 : rd_fast_lane_r;
// synthesis translate_off
reg [68:0] p2i_rmr_ref = '0;
wire [68:0] p2i_rmr_now = {rmw_fast_line_r, rmw_fast_lo_r, rmw_fast_x_r, rmw_fast_size_r, rmw_fast_lane_r, rmw_fast_phys_r};
longint p2i_rmr_n = 0;
always @(posedge clk) begin
    if (rd_fast_finish && rd_fast_hit)
        p2i_rmr_ref <= {rd_fast_linear_r[31:12], rd_fast_alo_r[11:4], (rd_fast_x_r && (xrmw_break_sim != 4'd5)) ? rd_fast_alo_r[3:0] : 4'd0,
                        rd_fast_x_r, rd_fast_size_r, rd_fast_lane_r, vipt_resolve_phys[31:12], rd_fast_alo_r};
    if (reset_n && rmw_fast_active_r && (p2i_rmr_now !== p2i_rmr_ref))
        $fatal(1, "P2I RMWREG MISMATCH: an RMW's store %018x, before %018x", p2i_rmr_now, p2i_rmr_ref);
    if (reset_n && rmw_fast_active_r && rd_fast_issue) p2i_rmr_n <= p2i_rmr_n + 1;
end
final $display("[data_access] rmwreg coverage: an RMW issues in the clock of the former one's store %0d", p2i_rmr_n);
// synthesis translate_on
// Direct store port into the L1, shared by WR_FAST and first-uStep stores
// translated in D2 (the sidecar TLB prereads the store's address at issue, so
// the WR cycle has a registered translation and needs no paging cycle).
reg        sidecar_valid_r;            // the sidecar holds a translation for
reg [19:0] sidecar_page_r;             //   this linear page
wire [3:0] st_be;
// P2i Lab (rmwwalk, a correction, both cores, 2026-12-24): NO FAST READ-MODIFY-WRITE'S STORE BESIDE A PAGE WALK. The walker reads an entry of the tables, keeps it
// and writes it back whole with its Accessed bit; a 486 does both in one locked cycle. While the walk of a CODE page was under way the store of an ADD, OR, INC
// ... [m] went to the L1 all the same (every other direct store asks paging_demand_idle): one that changed that very entry was lost. It waits now, as in a
// clock in which the L1 takes no store. Programs: tests/p2i/p2i_rmwwalk1, 2. Check "P2I RMWWALK" (z486.sv): no direct store of any kind changes an entry that
// the walker keeps and will write. +p2i_rmwwalk_off (simulation): as before (the check is silent). +p2i_rmwwalk_break (simulation only, a broken version): the
// store does not wait.
logic      rmwwalk_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_rmwwalk_off") || $test$plusargs("p2i_rmwwalk_break")) rmwwalk_off_sim = 1'b1;
longint p2i_rk_n = 0;
always @(posedge clk) if (reset_n && rmw_store_due && !paging_demand_idle) p2i_rk_n <= p2i_rk_n + 1;
final if (p2i_rk_n > 0) $display("[data_access] rmwwalk coverage: clocks of a fast RMW's store beside a busy paging unit %0d", p2i_rk_n);
// synthesis translate_on
wire       rmw_store_due   = rmw_fast_active_r && i_rni_delay;
wire       rmw_store_valid = rmw_store_due && (paging_demand_idle || rmwwalk_off_sim);
wire       rmw_store_accepted = rmw_store_valid && fast_store_accepted;
// P2i Lab (xrmw): +p2i_xrmw_off (simulation only): crossing operands take the original routine as
// before. +p2i_xrmw_break=N (simulation only, broken versions for the check): 1, part 2 writes no
// byte; 2, part 2 writes the first part's bytes; 3, the two dwords merged the wrong way round; 4, a
// dword that misses is used all the same; 5, the prefetcher's kill covers the first line only.
logic [3:0] xrmw_break_sim = 4'd0;
logic       xrmw_off_sim = 1'b0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_xrmw_break=%d", xrmw_break_sim)) xrmw_break_sim = 4'd0;
initial if ($test$plusargs("p2i_xrmw_off")) xrmw_off_sim = 1'b1;
// synthesis translate_on
// A crossing RMW's first part: its delay slot holds, and its next dword goes to st_x2_r (below).
wire       rmw_x_go = rmw_store_accepted && rmw_fast_x_r;
assign fast_store_valid = rmw_store_valid || st_take;
// P2i Lab (fsnf, timing only, 2026-12-20): the segment check's answer for a direct store (gp_fault_trigger) stood in front of the cache's
// port and with it of what becomes of the probes: whether a load's probe is taken, whether its miss starts a line's fill, where its
// token goes. In the clock of such a fault nothing issues, no older load still looks for its operand (the word after it waits for it)
// and the cache takes no store. So the probes' side sees the store as it is before the check (fast_store_vnf, st_take_nf); the
// store's own acceptance keeps the check. Checks "P2I FSNF" (here and in l1_cache.sv).
// +p2i_fsnf_break (simulation only, a broken version for them): the probes' side does not see a direct store.
wire       st_take_nf;
logic      fsnf_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_fsnf_break")) fsnf_break_sim = 1'b1;
// synthesis translate_on
assign fast_store_vnf = rmw_store_valid || (st_take_nf && !fsnf_break_sim);
// P2i Lab (stown, timing only, 2026-12-17): whose address and byte enables the data cache's request has. It was the port's when a direct
// store is taken (fast_store_valid: behind the page's match, the segment's limit, every stall and the FPU's release), in front of the
// cache's 90 address registers. An address that nobody takes may be any: the port owns it whenever the paging unit, idle and
// without a waiting read (registers), has no request but this word's own write without paging, at the same address. A
// write of REP MOVS's short loop goes beside a waiting read, at its own page.
// Checks "P2I REQCLS" and "P2I STOWN" (cache_unit.sv). +p2i_stown_break=N (simulation only, broken versions for them): 1, the port
// owns the address of a waiting read too; 2, a write of the short loop does not own it; 3, an RMW's store has the word's byte enables.
logic [1:0] stown_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_stown_break=%d", stown_break_sim)) stown_break_sim = 2'd0;
// synthesis translate_on
assign fast_store_be   = (rmw_store_valid && (stown_break_sim != 2'd3)) ? rmw_fast_be_r : st_be;
assign fast_store_phys = rmw_store_valid ? rmw_fast_phys_r : st_phys;
assign fast_store_own  = fast_store_other ||
                         (paging_demand_idle && ((fmv_wr && (stown_break_sim != 2'd2)) ||
                                                 ((!ucrd_slow_req_r && !vipt_load_slow_req_r) || (stown_break_sim == 2'd1))));
// P2i Lab (stdat, timing only, 2026-12-17): the data without the placing of their bytes, and a direct store's not at all: the
// cache registers mem_wdata, selected by fast_store_other (registers), and places the bytes behind the register. An RMW's store
// and a crossing store's second part never stand beside another store (P2I XSTORE); a second part that waits for the paging
// unit (the walk of a code page may write its Accessed bit meanwhile) leaves the cache's data to it.
// Check "P2I STDAT" (simulation). +p2i_stdat_break=1 (simulation only, a broken version for it): a direct store without its offset.
logic [3:0] stdat_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_stdat_break=%d", stdat_break_sim)) stdat_break_sim = 4'd0;
// synthesis translate_on
// P2i Lab (xstore): part 2 of a crossing direct store is pending (st_x2_r); part 1 holds its word, as
// does a part 2 the L1 or paging cannot take yet (st_x_stall; see st_route_pre below)
reg        st_x2_r;
wire       st_x_wait, st_x1_go;           // (xhit: st_x_stall in two parts: a part 2 that waits; a part 1)
// P2i Lab (x1cross): an RMW's store is taken when the cache can take one (fast_store_accepted with fast_store_valid, its own)
`Z486_KEEP_NODE wire st_f_oth;             // P2i Lab (xhit): every term but the crossing store's first part, whose gate is the stall's
assign st_f_oth = (rmw_store_due && !(dcache_wr_ready && (paging_demand_idle || rmwwalk_off_sim) && !rmw_fast_x_r)) || st_x_wait ||      // (rmwwalk)
                  (fmv_wr && !fmv_wr_ready) || (fmv_rd && !fmv_rd_ready);              // P2i Lab (fmv)
assign stall_fast_store = st_f_oth || st_x1_go;
// A qualified RMW whose D2 preread was denied (for example by an older store
// still in L1 lookup in the same set) holds its overlay entry uStep and
// replays the preread from the registered linear address, instead of taking
// the full original-routine fallback. The select terms are registered.
// P2i Lab (xrmw): a crossing operand's entry word holds until both dwords hit (rd_fast_xm_r) or one
// does not (rd_fast_xfail_r); it probes when it is not probed (rmw_replay_try), and each probe
// resolves in the next cycle.
// P2i Lab (armrmw): with the fast paths off (hardwired_off: a breakpoint is armed, and every access must pass where it is compared) the
// decoder still gives the overlay's entry, and the replay carried the instruction through in its fast form: a data breakpoint on the
// operand of ADD, INC, NOT ... m was lost. Such a token holds nothing and probes nothing (rd_fast_hold_r is 0): its entry word goes to the
// original routine. Check "P2I HWOFF". +p2i_armrmw_off (simulation only): as before.
reg        rd_fast_hold_r;             // rd_fast_valid_r of an instruction that issued with the fast paths on
logic      armrmw_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_armrmw_off")) armrmw_off_sim = 1'b1;
// synthesis translate_on
logic       rmwfb_off_sim = 1'b0;          // P2i Lab (rmwfb), below
logic [1:0] rmwfb_break_sim = 2'd0;
// synthesis translate_off
initial if ($test$plusargs("p2i_rmwfb_off")) rmwfb_off_sim = 1'b1;
initial if (!$value$plusargs("p2i_rmwfb_break=%d", rmwfb_break_sim)) rmwfb_break_sim = 2'd0;
// synthesis translate_on
assign stall_rmw_probe = rd_fast_hold_r && i_first &&
                         (rd_fast_x_r ? !(rd_fast_xm_r || rd_fast_xfail_r) : !rd_fast_probed_r);
assign direct_wb_retire = vipt_load_retire;

function automatic [31:0] format_hardwired_load(
    input [31:0] raw,
    input [1:0] lane,
    input [1:0] mem_size,
    input hardwired_load_result_t result_kind
);
    logic [31:0] shifted;
    begin
        shifted = raw >> {lane, 3'b000};
        case (mem_size)
            2'd0: begin
                case (result_kind)
                    LOAD_RESULT_SIGN_EXTEND:
                        format_hardwired_load = {{24{shifted[7]}}, shifted[7:0]};
                    default:
                        format_hardwired_load = {24'd0, shifted[7:0]};
                endcase
            end
            2'd1: begin
                case (result_kind)
                    LOAD_RESULT_SIGN_EXTEND:
                        format_hardwired_load = {{16{shifted[15]}}, shifted[15:0]};
                    default:
                        format_hardwired_load = {16'd0, shifted[15:0]};
                endcase
            end
            default: format_hardwired_load = shifted;
        endcase
    end
endfunction

// P2i Lab (xload): the operand of a crossing load from its two dwords (lo: the first, at lane)
function automatic [31:0] xload_merge(
    input [31:0] hi,
    input [31:0] lo,
    input [1:0] lane
);
    logic [63:0] both;
    begin
        both = {hi, lo} >> {lane, 3'b000};
        xload_merge = both[31:0];
    end
endfunction
// +p2i_xload_break=N (simulation only, broken versions for the check p2i_xload): 1, the two dwords
// merged the wrong way round; 2, a younger direct load may issue beside a crossing token; 3, no
// capture in the merge cycle (an ALU load keeps its second dword's partial capture).
logic [3:0] xload_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_xload_break=%d", xload_break_sim)) xload_break_sim = 4'd0;
// synthesis translate_on
wire [31:0] xp_m = xload_merge(xp_b_r, xp_a_r, xp_lane_r);                      // P2i Lab (xpair)
wire [31:0] vipt_xm_data = (xload_break_sim == 4'd1) ? xload_merge(xp_a_r, xp_b_r, xp_lane_r) : xp_m;
// The pacer's misaligned-access clocks for a crossing load that paging did not split
// P2i Lab (xrmw): and a crossing RMW's read, done on the fast path (its write is counted as a crossing
// store's part 2, xstore_cross_event)
// P2i Lab (xucrd): and a crossing microcode read's, at its second dword's hit
assign xload_cross_event = vipt_xm_r || (rd_fast_finish && rd_fast_x_r && rd_fast_hit) ||
                           (ucrd_hit && ucrd_xb_r && !ucrd_x87_r);    // (m64x: not an x87 m64 read)

assign vipt_load_wb_data = vipt_load_wb_data_r;

// P2i Lab (dl, the Fast core, the Fast setting, 2026-12-20): an x87 form with an m32 operand (FLD, FADD... m32, FILD, FIADD... m32int: a third
// of Quake's x87 instructions) goes through this pipeline as a direct load that writes no register (is_x87, noreg): one clock when its
// double word is in the cache, as an integer load, where its overlay 9C5 took two. x87_control's queue takes its command at the end of
// the clock in which the double word comes (vipt_x87_go), the double word itself from the write-back's register a clock later. The
// load's own rules do the rest: the limit check in the clock after the issue, paging, a miss, an operand across two double words.
// - It is a direct load only when nothing can stop its command then: the Fast setting, CR0 allows the x87, every exception masked,
//   no error pending, no change of the control word queued or under way, nothing of the x87 in the bridge (dl_mode, x87_unit.sv);
//   else it takes its overlay as before. It waits in D2 until the queue has a place for it beside what is on its way (dl_room).
// - A register form's command goes to the same queue in the clock after its issue, so nothing issues behind this load until it hits:
//   an integer load waits for that too (d2_cand_ex_ok).
// - The pointers FIP, FCS, FOP, FDP, FDS are recorded in that same clock (data_unit.sv x87_dl_commit): a fault leaves them as they were.
// Checks "P2I DL MISMATCH" here, in x87_unit.sv and in x87_control_fpu64.sv. +p2i_dl_off (simulation): as before. +p2i_dl_break=N
// (simulation only, broken versions for them): 1, the queue's place is not kept for a command on its way (x87_control); 2, a register
// form's command goes though the load before it is past its segment's limit (x87_unit); 3, the FPU takes the command with what
// the queue's register held (x87_control); 4, a direct load issues beside one that missed (here); 5, the pointers are not recorded;
// 6, the limit is not checked (z486.sv).
logic [2:0] dl_break_sim = 3'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_dl_break=%d", dl_break_sim)) dl_break_sim = 3'd0;
// synthesis translate_on
// An occupied EX stage may accept only another direct load. If the older load
// misses, the accepted younger token moves to the replay slot on this edge.
// P2i Lab (xload): not beside a crossing token that may read its second dword (vipt_ex_xpend).
assign d2_vipt_pipe_ready = d2_vipt_candidate &&
                                dcache_vipt_probe_ready &&
                                vipt_load_ex_probed_r &&
                                (!vipt_load_ex_r.is_x87 || vipt_load_ex_hit || (dl_break_sim == 3'd4)) &&      // P2i Lab (dl)
                                (!vipt_ex_xpend || (xload_break_sim == 4'd2)) &&
                                !vipt_load_replay_r.valid &&
                                !vipt_load_slow_busy && !single_step;
// P2i Lab: +p2i_b1a_break (simulation, a broken version for the B1a check): a successor may enter
// EX beside an ALU token too, so it reads the ALU load's destination a clock early.
logic b1a_break3_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_b1a_break")) b1a_break3_sim = 1'b1;
// synthesis translate_on
// Once a plain load has finalized as a hit, its successor may enter EX on the
// same edge. Data operands consume the following WB value through forwarding;
// an EA dependency is held by d2_vipt_ea_hazard for exactly one hit cycle.
// Misses retain the precise slow-path interlock.
// P2i Lab (aluslot, the Fast core): an ALU load's too, for a hardwired successor that neither reads
// nor writes flags and does not read the load's destination (d2_alu_slot_ok, in z486.sv).
// P2i Lab (xload): not beside a crossing token's second dword (its write-back comes a cycle later).
// P2i Lab (d2pre): what does not look at D2's instruction but for d2_alu_slot_ok, for the issue (z486.sv d2_go_other)
assign d2_overlap_ok = vipt_load_ex_probed_r && vipt_load_ex_hit && !vipt_ex_xb_r &&
                       (!vipt_load_ex_r.is_alu || b1a_break3_sim || d2_alu_slot_ok) && !vipt_load_ex_r.is_ret && !single_step;
assign d2_overlap_hq = !vipt_ex_xb_r && (!vipt_load_ex_r.is_alu || b1a_break3_sim || d2_alu_slot_ok) && !vipt_load_ex_r.is_ret && !single_step;   // (ishit)
assign d2_plain_load_overlap_ready = vipt_load_ex_r.valid &&
                                vipt_load_ex_probed_r &&
                                vipt_load_ex_hit && !vipt_ex_xb_r &&
                                (!vipt_load_ex_r.is_alu || b1a_break3_sim || d2_alu_slot_ok) && !vipt_load_ex_r.is_ret &&
                                !d2_vipt_candidate &&
                                !d2_vipt_ea_hazard &&
                                !vipt_load_replay_r.valid &&
                                !vipt_load_slow_busy && !single_step;

// P2i Lab (splitw, timing only, 2026-12-17): the register that a load's write-back names, one bit each, is worked out as the load
// enters that stage. Its size and number stood in front of a split address's wait (z486.sv, d2_ea_split_wait), so of the issue.
// Check "P2I SPLITW MISMATCH" (data_unit.sv). +p2i_splitw_break (simulation only, a broken version for it): AH..BH name ESP..EDI.
logic splitw_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_splitw_break")) splitw_break_sim = 1'b1;
// synthesis translate_on
function automatic logic [7:0] named_reg_onehot(input logic [2:0] dst, input logic [1:0] size, input logic brk);
    named_reg_onehot = 8'h01 << {dst[2] && ((size != 2'd0) || brk), dst[1:0]};
endfunction
// synthesis translate_off
wire [2:0] vipt_load_wb_norm_dst = (vipt_load_wb_size_r == 2'd0)
                                  ? {1'b0, vipt_load_wb_dst_r[1:0]}
                                  : vipt_load_wb_dst_r;
// synthesis translate_on

wire       vipt_load_overlap_wb = vipt_load_overlap_r &&
                     vipt_load_wb_valid_r && !vipt_load_ex_r.valid &&
                     !vipt_load_replay_r.valid && !vipt_load_slow_busy;
assign vipt_load_exec_block = vipt_load_busy && !vipt_load_overlap_wb;

// The direct load pipeline admits a younger D2 probe while the older token
// resolves in EX. A miss transfers the older token to normal paging and saves
// the already-consumed younger token in one replay slot.
wire vipt_page_enabled = CR0[31];
wire vipt_user_ok = (pg_cpl != 2'd3) || vipt_tlb_user;
wire vipt_translation_ok = !vipt_page_enabled ||
                           (vipt_tlb_hit && vipt_user_ok);
// P2i Lab (xload): the next dword of the EX token's and of the replay slot's operand (same page)
// (isslin: EX's address: its field in the token has bits 15:0 alone)
reg         exl_new_r;                 // the token in EX came from D2 with the last edge
reg  [15:0] exl_hi_r;
wire [31:0] vipt_ex_lin = {exl_new_r ? lin_iss[31:16] : exl_hi_r, vipt_load_ex_r.linear_addr[15:0]};
wire [31:0] vipt_ex_b_linear = {vipt_ex_lin[31:12],
                                vipt_ex_lin[11:2] + 10'd1, 2'b00};
wire [31:0] vipt_rp_b_linear = {vipt_load_replay_r.linear_addr[31:12],
                                vipt_load_replay_r.linear_addr[11:2] + 10'd1, 2'b00};
// synthesis translate_off
wire [31:0] vipt_resolve_linear = rd_fast_valid_r                // (rslvp: the former select, for the checks)
                                ? rd_fast_lin_res_r    // P2i Lab (rdcopy): rd_fast_linear_r's copy
                                : ucrd_valid_r
                                ? (ucrd_xb_r ? ucrd_xb_lin_r : ucrd_linear_r)    // P2i Lab (xucrd)
                                : vipt_ex_xb_r
                                ? vipt_ex_b_linear
                                : vipt_ex_lin;
// synthesis translate_on
// P2i Lab (rslvp, space only, 2026-12-23): THE RESOLVING ADDRESS HAS THE TWO SOURCES THAT THE L1 COMPARES WITH (tlbsel, resolvq below): the page that
// the sidecar gives, or the address that the sidecar was asked for, which is the resolving token's own in every clock in which anybody looks
// (a preread goes with every probe). The addresses kept from it (a fill's, the paging unit's, an RMW's store page) and the device test
// chose among the tokens' own addresses with paging off: five of them and a copy (rdcopy). In a clock without a resolve the L1 may load another
// address into its registers, with no request beside it. Checks "P2I RSLVP" and "P2I RESOLVQ". +p2i_dasp_break=7 (simulation only, a
// broken version for the first): the next double word's address.
wire [31:0] vipt_resolve_phys = (dcache_vipt_resolve_sel_a ? dcache_vipt_resolve_phys_a : vipt_tlb_linear_q) ^      // (pgsel)
                                {29'd0, dasp_break_sim == 4'd7, 2'b00};
// P2i Lab (onephys, space only, 2026-12-23): ONE REGISTER FOR THE ADDRESS THAT A MISSED READ TAKES TO THE PAGING UNIT, a direct load's or a microcode
// read's: the two never wait together (a read asks for no load on the slow path, a load for no read in flight), and nothing resolves while one waits.
// Check "P2I ONEPHYS" (simulation: the two former registers). +p2i_dasp_break=8 (simulation only, a broken version for it): it follows
// the resolving address in every clock.
reg [31:0] miss_phys_r;
always_ff @(posedge clk)
    if (vipt_load_ex_r.valid || ucrd_valid_r || (dasp_break_sim == 4'd8)) miss_phys_r <= vipt_resolve_phys;
assign vipt_slow_phys_r = miss_phys_r;
assign ucrd_phys_r      = miss_phys_r;
// synthesis translate_off
reg [31:0] p2i_op_ex, p2i_op_uc;
longint p2i_op_n [0:1];
initial begin p2i_op_n[0] = 0; p2i_op_n[1] = 0; end
always @(posedge clk) if (reset_n) begin
    if ((vipt_load_slow_req_r && (miss_phys_r !== p2i_op_ex)) || (ucrd_slow_req_r && (miss_phys_r !== p2i_op_uc)) ||
        (vipt_load_slow_req_r && ucrd_slow_req_r))
        $fatal(1, "P2I ONEPHYS MISMATCH: a missed read's address %08x, before %08x (a load waits: %b) %08x (a microcode read waits: %b)",
               miss_phys_r, p2i_op_ex, vipt_load_slow_req_r, p2i_op_uc, ucrd_slow_req_r);
    if (vipt_load_slow_req_r && mem_servicing) p2i_op_n[0] <= p2i_op_n[0] + 1;
    if (ucrd_slow_req_r && mem_servicing) p2i_op_n[1] <= p2i_op_n[1] + 1;
end
final $display("[data_access] onephys coverage: clocks in which a missed read waits for the paging unit: loads %0d, microcode reads %0d",
               p2i_op_n[0], p2i_op_n[1]);
// synthesis translate_on
// The operand lies in one dword (vipt_load_ex_fits); in phase B the token resolves the next dword
// as a contained load (vipt_load_ex_contained). Fills and paging's pre-translated address keep to
// the first rule.
wire vipt_load_ex_fits =
    (vipt_load_ex_r.mem_size == 2'd0) ||
    ((vipt_load_ex_r.mem_size == 2'd1) &&
     (vipt_load_ex_r.lane != 2'd3)) ||
    ((vipt_load_ex_r.mem_size == 2'd2) &&
     (vipt_load_ex_r.lane == 2'd0));
wire vipt_load_ex_contained = vipt_load_ex_fits || vipt_ex_xb_r;
logic xload_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_xload_off")) xload_off_sim = 1'b1;
// synthesis translate_on
assign vipt_ex_xpend = vipt_load_ex_r.valid && !vipt_load_ex_fits && !vipt_load_ex_r.is_ret &&
                       (vipt_load_ex_r.linear_addr[11:2] != 10'h3FF) && !xload_off_sim;
// Phase A: the first dword hits (the EX hit's terms, the operand crossing), no younger token waits
// in the replay slot (phase B uses it when ex_reprobe cannot probe at once)
wire vipt_ex_xa_hit = vipt_ex_xpend && vipt_load_ex_probed_r && !vipt_ex_xb_r &&
                      !vipt_load_replay_r.valid &&
                      vipt_translation_ok && !vipt_tlb_is_vga_mem && dcache_vipt_hit_core;
// P2i Lab: the EX hit without the segment-fault cone. With vipt_load_ex_r.valid the token holds
// the segment check off (vipt_load_exec_block -> mem_op_eligible, the check's enable, is 0), so
// seg_gp_fault is 0, and the EX term of dcache_vipt_resolve_valid (probed, translation_ok, !VGA)
// is already in this AND: dcache_vipt_resolve_hit equals the L1's hit core (the same AND
// without resolve_valid). Checked in simulation below ("P2I WBTOK MISMATCH").
assign vipt_ex_hit_side = vipt_load_ex_r.valid && vipt_load_ex_probed_r &&                                        // P2i Lab (ishit)
                          vipt_load_ex_contained &&
                          vipt_translation_ok &&
                          !vipt_tlb_is_vga_mem;
assign vipt_load_ex_hit = vipt_ex_hit_side && dcache_vipt_hit_core;
// P2i Lab: a direct load past its segment's limit. Its token holds the segment check off
// (vipt_load_exec_block -> mem_op_eligible, the check's enable, is 0) and no other cycle made
// it, so z486 read past the limit without a fault: a word or dword across FFFFh in real or V86
// mode, any access past a protected-mode segment's limit (p2i_dlim_rm, p2i_dlim_pm). In the
// cycle after a token's issue no younger instruction has issued yet (one issues at the end of
// that cycle at the earliest, and none while a token waits in the replay slot), so the
// segmentation unit is presented the instruction's own blocked read word with the load's offset
// (IND), size, segment and limit, all loaded at its issue: seg_limit_fault_any is the check the
// microcode path makes for that word. That cycle is the token's EX cycle (vipt_ex_live_r) or,
// when the older token in EX missed, its first cycle in the replay slot (vipt_rp_live_r): there
// the check is captured (vipt_rp_lflt_r, and vipt_rp_lss_r: its segment is SS) and carried into
// EX with the token (vipt_ex_lflt_r, vipt_ex_lss_r), whose EX cycle comes when the instruction's
// later words are presented (P2i Lab, dlim2: so z486 read past the limit behind a direct load
// that missed, with the L1 off or a line not in the cache: p2i_dlim_rm_off, p2i_dlim_pm_off,
// p2i_dlim_cold). A token re-probed from EX, or moved from EX to the replay slot, passed its
// check in its first EX cycle. On a violation the token is dropped (no write-back, no slow
// request, no fill, no replay), and vipt_seg_fault_r raises the fault in the next cycle as the
// slow path's page fault does: z486.sv takes the restart EIP from vipt_load_slow_r (captured
// from the token at the end of its EX cycle) and the vector from vipt_seg_ss_r, and the
// slow-path interlock holds the instruction's word and any younger direct load issued at the end
// of the EX cycle until the fault flushes them. A token from the replay slot faults once the
// older load has written its register, as the instruction order wants. A POP or a RET reads
// inside its stack's limit by construction. Check "P2I DLIM2" below.
reg        vipt_ex_live_r;             // the EX token was issued on the last edge
reg        vipt_ex_lflt_r;             // else its limit check, captured in that cycle
reg        vipt_ex_lss_r;              //   and that its segment is SS
reg        vipt_rp_live_r;             // the replay token was issued on the last edge
reg        vipt_rp_lflt_r;             // its limit check, captured in its first cycle
reg        vipt_rp_lss_r;
// P2i Lab (spre3): the second replay place (spre_r2_take below), with the same limit-check capture
// in its token's first cycle. It holds a token only while the replay slot holds the older one, so
// everything that waits for an empty replay slot waits for it too ("P2I SPRE3").
hardwired_load_token_t vipt_load_replay2_r;
// P2i Lab (clwait, z486.sv): a direct load that issued behind one that missed stands in the replay slot while the older one is on the slow path or, probing
// again, in EX; in the second place while the older one is in the replay slot.
// P2i Lab (clwuc, both cores, 2026-12-24): or a MICROCODE read that has missed (MOV r,m and MOV AL/eAX,moffs by word 019, POP r and POP ESP by 09F; no others have
// their last word in the wait behind the read). A read in the paging unit (the L1 was not free in its clock) needs no wait: mem_opt_wait holds the pipeline, and the
// fault stands as a level until the data has come. Its last word may run
// in the clock behind the read when the page is known, so the younger instruction's first clock is its delay slot, which waits (stall_ucrd) for the
// missing dword; the code limit's fault did not wait and the register kept what it had. The younger word cannot have a read of its own in its
// first clock. +p2i_clwuc_off (simulation): as before. Program tests/p2i/p2i_clwuc.
logic clwuc_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_clwuc_off") || $test$plusargs("p2i_clwuc_break")) clwuc_off_sim = 1'b1;
// synthesis translate_on
assign ucrd_miss_o = ucrd_miss_busy && !clwuc_off_sim;
assign vipt_load_front = vipt_load_slow_busy || vipt_load_replay2_r.valid || (vipt_load_replay_r.valid && vipt_load_ex_r.valid) ||
                         ucrd_miss_o;
reg         rpl2_new_r;                // (isslin) the second place took D2's fields with the last edge
reg  [15:0] rpl2_hi_r;
wire [31:0] vipt_rp2_lin = {rpl2_new_r ? lin_iss[31:16] : rpl2_hi_r, vipt_load_replay2_r.linear_addr[15:0]};
// P2i Lab (payfree, timing only, 2026-12-17): the fields of the three tokens (EX, the replay slot, the second place) are loaded
// in every clock in which their place holds none, or one that leaves it, whatever is decided in that clock; only the valid
// bits wait for the decisions (the hit, the probe's acceptance, the issue), which were the clock enables of some 450 registers.
//   EX: kept while its token waits for its probe or for its second dword (vipt_ex_hold); else the replay slot's token if it
//   tries again, else D2's.
//   The second place: D2's token, until it holds one.
//   The replay slot: EX's token while it is empty. D2's token, and the second place's that moves up, come a clock later from
//   the second place's registers (vipt_rp_up_r): EX or the slow path is busy in that clock, so the slot does not try.
// Check "P2I PAYFREE MISMATCH": the former loads, compared in every clock. +p2i_payfree_break=N (simulation only, broken
// versions for it): 1, EX is not kept while its token waits for its probe; 2, D2's token does not come to the replay slot.
reg        vipt_rp_up_r;               // the replay slot's token is still in the second place's registers
logic [1:0] payfree_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_payfree_break=%d", payfree_break_sim)) payfree_break_sim = 2'd0;
// synthesis translate_on
assign vipt_replay_dst_onehot = vipt_rp_up_r ? vipt_load_replay2_r.dst_onehot : vipt_load_replay_r.dst_onehot;
reg        vipt_rp2_live_r;
reg        vipt_rp2_lflt_r;
reg        vipt_rp2_lss_r;
wire vipt_ex_limit_fault = vipt_load_ex_r.valid && !vipt_load_ex_r.is_ret &&
                           !vipt_load_ex_r.restore_esp &&
                           (vipt_ex_live_r ? seg_limit_fault_any : vipt_ex_lflt_r);
assign vipt_seg_fault = vipt_seg_fault_r;
wire   vipt_sf_new = vipt_ex_limit_fault || vipt_sf_r;                                         // P2i Lab (ldlim)
wire   vipt_sf_front = (mem_servicing || stall_fast_store) && !ldlim_off_sim;                 //   a store in front is not done yet
assign vipt_seg_wait = vipt_sf_r;
// synthesis translate_off
longint p2i_ldlim_n = 0, p2i_ldlim_w = 0;
always @(posedge clk) if (reset_n) begin
    if (vipt_seg_fault_r) p2i_ldlim_n <= p2i_ldlim_n + 1;
    if (vipt_ex_limit_fault && !vipt_sf_r && vipt_sf_front) p2i_ldlim_w <= p2i_ldlim_w + 1;
end
final $display("[data_access] ldlim coverage: limit faults of direct loads %0d, behind a store on its way %0d", p2i_ldlim_n, p2i_ldlim_w);
// synthesis translate_on
assign vipt_seg_ss = vipt_seg_ss_r;
// Capture the destination operand from every registered EX token,
// independently of translation, segmentation, and cache outcome. Plain loads
// use it for byte/word merge forwarding; M3 uses it as the private ALU
// destination. This speculative state has no architectural side effect;
// fault/miss handling gates the later valid/commit token.
wire vipt_load_alu_dst_capture_fast = vipt_load_ex_r.valid &&
                                      vipt_load_ex_probed_r;
wire vipt_load_alu_dst_capture_slow = vipt_load_slow_wait_r &&
                                      !mem_servicing;
// P2i Lab (xload): a crossing load captures in its merge cycle (vipt_xm_r; EX is empty then), after
// the partial captures of its two EX cycles.
assign vipt_load_alu_dst_capture = vipt_load_alu_dst_capture_fast ||
                                 vipt_load_alu_dst_capture_slow ||
                                 vipt_load_fill_done || (vipt_xm_r && (xload_break_sim != 4'd3));
// P2i Lab (capsel, timing only, 2026-12-17): the fields are those of the token in EX when there is one, whether or not its probe
// was taken (vipt_load_ex_probed_r, late: the L1's sharing arm): a token without its probe captures nothing, and no older
// load ends (slow_wait, fill_done, xm) while a token is in EX. Check "P2I CAPSEL" below: in every clock with a capture the
// same fields and data as with the former select. +p2i_capsel_break=1 (simulation only): always the older load's fields.
logic      capsel_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_capsel_break")) capsel_break_sim = 1'b1;
// synthesis translate_on
wire vipt_load_cap_ex = vipt_load_ex_r.valid && !capsel_break_sim;
// P2i Lab (capdst, timing only, 2026-12-20): the register's number and its size are always those of EX's fields: a load that left EX for
// the slow path puts its own back there (no token enters EX while the slow path works, and it ends in its second clock at the earliest; a
// crossing load's second dword keeps them for its merge cycle). The choice between the two tokens, its wire over the register file and
// the read of the register were the longest way of three compiles in a row. Checks "P2I CAPDST", "P2I RSHARE", "P2I WBCAP".
// +p2i_capdst_break=N (simulation only, broken versions for them): 1, the slow path does not put them back; 2, not kept for the merge.
assign vipt_load_alu_dst_capture_dst  = vipt_load_ex_r.dst;
assign vipt_load_alu_dst_capture_size = vipt_load_ex_r.write_size;
logic [1:0] capdst_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_capdst_break=%d", capdst_break_sim)) capdst_break_sim = 2'd0;
longint p2i_cpd_n [0:3];
initial begin p2i_cpd_n[0] = 0; p2i_cpd_n[1] = 0; p2i_cpd_n[2] = 0; p2i_cpd_n[3] = 0; end
always @(posedge clk)
    if (reset_n && vipt_load_alu_dst_capture) begin
        if (vipt_load_cap_ex) p2i_cpd_n[0] <= p2i_cpd_n[0] + 1;
        else if (vipt_xm_r) p2i_cpd_n[1] <= p2i_cpd_n[1] + 1;
        else if (vipt_load_fill_done) p2i_cpd_n[2] <= p2i_cpd_n[2] + 1;
        else p2i_cpd_n[3] <= p2i_cpd_n[3] + 1;
        if (!vipt_load_ex_r.valid && ({vipt_load_ex_r.dst, vipt_load_ex_r.write_size} !== {vipt_load_slow_r.dst, vipt_load_slow_r.write_size}))
            $fatal(1, "P2I CAPDST MISMATCH: a load's register %0d size %0d, before %0d %0d (wait %b fill %b crossing %b)", vipt_load_ex_r.dst,
                   vipt_load_ex_r.write_size, vipt_load_slow_r.dst, vipt_load_slow_r.write_size, vipt_load_slow_wait_r, vipt_load_fill_done, vipt_xm_r);
    end
final $display("[data_access] capdst coverage: captures of a load in EX %0d, of a crossing one's merge %0d, of a missing dword %0d, of the slow path %0d",
               p2i_cpd_n[0], p2i_cpd_n[1], p2i_cpd_n[2], p2i_cpd_n[3]);
// synthesis translate_on
// P2i Lab (cmpd): a CMP / TEST with an immediate captures the immediate as its other operand.
assign vipt_load_alu_dst_capture_imm =
    vipt_load_cap_ex ? vipt_load_ex_r.use_imm
                     : vipt_load_slow_r.use_imm;
assign vipt_load_alu_dst_capture_immval =
    vipt_load_cap_ex ? vipt_load_ex_r.esp_restore
                     : vipt_load_slow_r.esp_restore;
// synthesis translate_off
always @(posedge clk)
    if (reset_n && vipt_load_alu_dst_capture && (vipt_load_cap_ex !== vipt_load_alu_dst_capture_fast))
        $fatal(1, "P2I CAPSEL MISMATCH: a capture with a token in EX %b (its probe taken %b), slow %b, fill %b, crossing %b",
               vipt_load_ex_r.valid, vipt_load_ex_probed_r, vipt_load_alu_dst_capture_slow, vipt_load_fill_done, vipt_xm_r);
// synthesis translate_on
// P2i Lab (dinmem, timing only, 2026-12-17): a missing dword on its way to the register that the next instruction reads: the same
// as dcache_vipt_fill_resp_data, put together here from the memory's own output. Check "P2I DINMEM MISMATCH". +p2i_dinmem_break=N
// (simulation only, broken versions for it): 1, without the store queue's bytes; 2, the kept dword is never taken.
logic [1:0] dinmem_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_dinmem_break=%d", dinmem_break_sim)) dinmem_break_sim = 2'd0;
// synthesis translate_on
logic [31:0] fill_cap_data;
always_comb
    for (int b = 0; b < 4; b++)
        fill_cap_data[8*b +: 8] = (!dcache_fill_now && (dinmem_break_sim != 2'd2)) ? dcache_fill_dout_r[8*b +: 8] :
                                  (dcache_fill_sq_be[b] && (dinmem_break_sim != 2'd1)) ? dcache_fill_sq_data[8*b +: 8]
                                                                                       : dcache_fill_din[8*b +: 8];
// synthesis translate_off
longint p2i_dinm_n = 0, p2i_dinm_k = 0, p2i_dinm_s = 0;
always @(posedge clk)
    if (reset_n && vipt_load_fill_done) begin
        p2i_dinm_n <= p2i_dinm_n + 1;
        if (!dcache_fill_now) p2i_dinm_k <= p2i_dinm_k + 1;
        else if (dcache_fill_sq_be != 4'd0) p2i_dinm_s <= p2i_dinm_s + 1;
        if (fill_cap_data !== dcache_vipt_fill_resp_data)
            $fatal(1, "P2I DINMEM MISMATCH: %08x, by the system's way %08x (from memory now %b, the queue's bytes %b)", fill_cap_data,
                   dcache_vipt_fill_resp_data, dcache_fill_now, dcache_fill_sq_be);
    end
final $display("[data_access] dinmem coverage: missing dwords %0d, kept ones %0d, with the store queue's bytes %0d", p2i_dinm_n, p2i_dinm_k, p2i_dinm_s);
// synthesis translate_on
// P2i Lab (wbcap, timing only, 2026-12-18): the EX token's capture is formatted and merged in data_unit straight from the L1's
// dword (see there); the other three come from here, chosen by registers (the fill's dword when no other one is there).
assign vipt_load_capx = vipt_load_cap_ex;
// P2i Lab (capw, timing only, 2026-12-20): the number of the register that the capture reads, its upper bit (0 for a byte register: AH..BH
// are in EAX..EBX): for each of the two tokens first, the choice between them last. It was worked out behind the choice, in front of the
// read of the register: the longest way of a whole compile. Check "P2I CAPW" (data_unit.sv). +p2i_capw_break (simulation only, a
// broken version for it): a byte register is not asked.
logic      capw_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_capw_break")) capw_break_sim = 1'b1;
// synthesis translate_on
`Z486_KEEP_NODE wire capw2_ex = vipt_load_ex_r.dst[2] && ((vipt_load_ex_r.write_size != 2'd0) || capw_break_sim);
assign vipt_load_capw2 = capw2_ex;                                           // (capdst)
// P2i Lab (capreg, timing only, 2026-12-23): THE REGISTER'S OWN BYTES BESIDE A LOAD. The captured register's number went across to the register file, through the
// read of eight registers, then the load, OPR_R, the shift and the delay slot that write it late, one behind the other, then the merge: eight gates,
// the worst way of two compiles. The number is now a register with one bit for each register, loaded with the token (vipt_cap_oh_r), and what
// writes late is found beside the read (data_unit.sv): four gates, five for bits 15-8. The slow path's dword is chosen by registers alone: a load that waits for a fill has
// that path to itself (nothing enters EX meanwhile), so its waiting bit tells as much as the dword's arrival, which still opens the registers.
// Check "P2I CAPREG" (here and in data_unit.sv: the former values). +p2i_capreg_break=N (simulation only, broken versions for it): 1, the slow path's load
// does not put its register's bit back; 2, a delay slot's AH..BH is taken from bits 15-8; 3, a shift of AH..BH writes the low byte; 4, a fill's dword is
// not placed; 5, the load in front is not seen; 6, a load that issues beside a miss enters EX, not the replay slot; 7, a load that starts a fill asks paging too.
logic [2:0] capreg_break_sim = 3'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_capreg_break=%d", capreg_break_sim)) capreg_break_sim = 3'd0;
// synthesis translate_on
wire        capreg_brk6 = (capreg_break_sim == 3'd6) && dcache_vipt_fill_start;
// P2i Lab (capmis, timing only, both cores, 2026-12-24): A MISSING DOUBLE WORD ON ITS WAY TO THE REGISTER THAT THE NEXT INSTRUCTION READS. It is one of the last
// signals of its clock (the memory's data, with the store queue's bytes on them), and it went through the choice among three sources, the shift to the
// operand's first byte, the extension and the bytes that the register keeps: eight gates. As for a load that hits (wbcap), each byte goes to its place alone: its operand's
// first and second byte are picked here (cm_b0, cm_b1), the sign a gate later, and they enter the register's last gate (data_unit.sv lc_f*). The other
// two sources, a crossing load's double word and paging's, from registers, come formatted as before. A double word that waits for a line never crosses
// one. Checks "P2I CAPMIS", "P2I CAPREG", "P2I WBCAP" (the former values). +p2i_capmis_break=N (simulation only, broken versions for them): 1, a
// missing byte's sign is the second byte's; 2, AH..BH miss it; 3, a missing double word's upper half is lost.
logic [1:0] capmis_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_capmis_break=%d", capmis_break_sim)) capmis_break_sim = 2'd0;
// synthesis translate_on
wire [1:0]  cm_ln = (capreg_break_sim != 3'd4) ? vipt_load_slow_r.lane : 2'd0;
`Z486_KEEP_NODE wire [7:0] cm_b0 = cm_ln[1] ? (cm_ln[0] ? fill_cap_data[31:24] : fill_cap_data[23:16]) : (cm_ln[0] ? fill_cap_data[15:8]  : fill_cap_data[7:0]);
`Z486_KEEP_NODE wire [7:0] cm_b1 = cm_ln[1] ? (cm_ln[0] ? 8'd0                 : fill_cap_data[31:24]) : (cm_ln[0] ? fill_cap_data[23:16] : fill_cap_data[15:8]);
wire        cm_by = (vipt_load_slow_r.mem_size == 2'd0);
wire        cm_dw = vipt_load_slow_r.mem_size[1];
wire        cm_sx = (vipt_load_slow_r.result_kind == LOAD_RESULT_SIGN_EXTEND);
`Z486_KEEP_NODE wire cm_sg = (cm_by && (capmis_break_sim != 2'd1)) ? cm_b0[7] : cm_b1[7];
assign vipt_load_capk = {vipt_load_fill_wait_r, cm_dw, cm_by, cm_sx};
assign vipt_load_capf = {fill_cap_data[31:16], cm_sg, cm_b1, cm_b0};
assign vipt_load_capo = format_hardwired_load(vipt_xm_r ? vipt_xm_data : OPR_R, 2'd0, vipt_load_slow_r.mem_size, vipt_load_slow_r.result_kind);
assign vipt_load_caps_data = vipt_load_fill_wait_r ? {cm_dw ? fill_cap_data[31:16] : {16{cm_sg && cm_sx}}, cm_by ? {8{cm_sg && cm_sx}} : cm_b1, cm_b0} : vipt_load_capo;
// synthesis translate_off
longint p2i_cmi_n [0:3] = '{default: 0};
always @(posedge clk) if (reset_n && vipt_load_fill_wait_r) begin
    if (vipt_load_slow_r.mem_size[1] && (vipt_load_slow_r.lane != 2'd0))
        $fatal(1, "P2I CAPMIS MISMATCH: a double word that starts at byte %0d waits for a line", vipt_load_slow_r.lane);
    if (vipt_load_fill_done) begin
        p2i_cmi_n[cm_dw ? 2 : cm_by ? 0 : 1] <= p2i_cmi_n[cm_dw ? 2 : cm_by ? 0 : 1] + 1;
        if (cm_sx && cm_sg && !cm_dw) p2i_cmi_n[3] <= p2i_cmi_n[3] + 1;
    end
end
final $display("[data_access] capmis coverage: loads that waited for a line: bytes %0d, words %0d, double words %0d, with a sign to extend %0d", p2i_cmi_n[0],
               p2i_cmi_n[1], p2i_cmi_n[2], p2i_cmi_n[3]);
// synthesis translate_on
// synthesis translate_off
wire [31:0] p2i_caps_old = format_hardwired_load(vipt_load_fill_done ? fill_cap_data : vipt_xm_r ? vipt_xm_data : OPR_R,
                                                 vipt_load_fill_done ? vipt_load_slow_r.lane : 2'd0, vipt_load_slow_r.mem_size, vipt_load_slow_r.result_kind);
always @(posedge clk) if (reset_n) begin
    if (vipt_load_fill_wait_r && (vipt_xm_r || vipt_load_slow_wait_r || vipt_load_slow_req_r || vipt_load_ex_r.valid))
        $fatal(1, "P2I CAPREG MISMATCH: a load waits for a fill beside another one (crossing %b slow path %b %b EX %b)", vipt_xm_r,
               vipt_load_slow_wait_r, vipt_load_slow_req_r, vipt_load_ex_r.valid);
    if ((vipt_load_fill_done || vipt_xm_r || vipt_load_slow_wait_r) && (vipt_load_caps_data !== p2i_caps_old))
        $fatal(1, "P2I CAPREG MISMATCH: the slow path's dword %08x, before %08x (fill %b crossing %b waiting %b)", vipt_load_caps_data, p2i_caps_old,
               vipt_load_fill_done, vipt_xm_r, vipt_load_slow_wait_r);
end
// synthesis translate_on
// synthesis translate_off
always @(posedge clk)
    if (reset_n && vipt_load_alu_dst_capture && !vipt_load_cap_ex && (vipt_load_caps_data !== vipt_load_alu_dst_capture_data))
        $fatal(1, "P2I WBCAP MISMATCH: a slow load's dword %08x, before %08x (fill %b crossing %b waiting %b)", vipt_load_caps_data,
               vipt_load_alu_dst_capture_data, vipt_load_fill_done, vipt_xm_r, vipt_load_slow_wait_r);
// synthesis translate_on
assign vipt_load_alu_dst_capture_data =
    vipt_load_cap_ex
        ? format_hardwired_load(dcache_vipt_resolve_data,
                               vipt_load_ex_r.lane,
                               vipt_load_ex_r.mem_size,
                               vipt_load_ex_r.result_kind)
        : vipt_load_fill_done
        ? format_hardwired_load(fill_cap_data,                           // (dinmem)
                               vipt_load_slow_r.lane,
                               vipt_load_slow_r.mem_size,
                               vipt_load_slow_r.result_kind)
        : vipt_xm_r
        ? format_hardwired_load(vipt_xm_data, 2'd0,
                               vipt_load_slow_r.mem_size,
                               vipt_load_slow_r.result_kind)
        : format_hardwired_load(OPR_R, 2'd0,
                               vipt_load_slow_r.mem_size,
                               vipt_load_slow_r.result_kind);
// P2i Lab (spre2): the L1's first S_SPRE cycle (the cycle after a yielding store took the direct
// port with the load's probe beside it, as vipt_ex_spre_r below). The L1 takes one more probe
// there (vipt_probe_ready): only a D2 load's, the next one's (d2_vipt_load); the other probe
// sources (EX re-probe, replays, RMW, microcode reads) keep out of it as before, when S_SPRE took
// no probe at all.
// P2i Lab (spopen, the Fast core, l1_cache.sv): the store waits there for the first clock without such a probe, and spre_c1_r stays with
// it: it says "the L1 is in S_SPRE". The same function as vipt_ex_spre_r below. Check "P2I SPOPEN" (z486.sv).
reg  spre_c1_r;
logic       spopen_off_da = 1'b0;
logic [2:0] spopen_break_da = 3'd0;
// synthesis translate_off
initial if ($test$plusargs("p2i_spopen_off")) spopen_off_da = 1'b1;
initial if (!$value$plusargs("p2i_spopen_break=%d", spopen_break_da)) spopen_break_da = 3'd0;
// synthesis translate_on
`ifdef P2I_CORE_FAST
wire spopen_da = !spopen_off_da && (spopen_break_da != 3'd2);
`else
wire spopen_da = 1'b0;
`endif
// A token whose D2 probe was rejected (an older store owned the RAM read
// port that cycle) probes again from EX at once, instead of through the
// replay slot a cycle later. No younger load is in D2 issue beside an
// unprobed EX token, so it has the probe port.
wire ex_reprobe = vipt_load_ex_r.valid && !vipt_load_ex_probed_r &&
                  !vipt_load_replay_r.valid && !vipt_load_slow_busy &&
                  !mem_servicing && dcache_vipt_probe_ready && !spre_c1_r;
wire vipt_replay_try = vipt_load_replay_r.valid &&
                       !vipt_load_ex_r.valid && !vipt_load_slow_busy &&
                       !mem_servicing &&
                       dcache_vipt_probe_ready && !spre_c1_r &&
                       !vipt_rp2_live_r;       // P2i Lab (fillrp): the second place's limit check comes first
assign vipt_issue_load = i_issue && d2_vipt_load;
// P2i Lab (dl): see "P2i Lab (dl" above. The replay places need no word in vipt_x87_any: nothing issues while they hold a token, and a
// token ends from EX or from the slow path only.
assign d2_cand_ex_ok = !vipt_load_ex_r.valid ||
                       (vipt_load_ex_probed_r && (!vipt_load_ex_r.is_x87 || vipt_load_ex_hit || (dl_break_sim == 3'd4)));
assign vipt_x87_any = (vipt_load_ex_r.valid && vipt_load_ex_r.is_x87) || (vipt_load_slow_busy && vipt_load_slow_r.is_x87);
wire   vipt_x87_end = (vipt_load_ex_r.is_x87 && vipt_load_ex_hit && !vipt_ex_xb_r && !vipt_ex_limit_fault) ||
                      (vipt_load_slow_r.is_x87 && (vipt_xm_r || vipt_load_fill_done || (vipt_load_slow_wait_r && !mem_servicing)));
assign vipt_x87_go = vipt_x87_end && !(q_flush || wb_fault || interrupt_entry);
// synthesis translate_off
// "P2I TOKWB": no token and no unfinished load in the clock of a divide's overflow
logic   p2i_tokwb_brk = 1'b0;
initial if ($test$plusargs("p2i_tokwb_break")) p2i_tokwb_brk = 1'b1;
longint p2i_tokwb_n = 0;
always @(posedge clk) if (reset_n && (p2i_div_ovf || (p2i_tokwb_brk && i_first && !i_ex.has_0f && (i_ex.opcode[7:1] == 7'h7B)))) begin
    p2i_tokwb_n <= p2i_tokwb_n + 1;
    if (vipt_load_busy || vipt_load_replay2_r.valid || vipt_seg_fault_r || rd_fast_valid_r || rmw_fast_active_r || vipt_x87_end)
        $fatal(1, "P2I TOKWB: a load's token (%b %b %b %b, fault %b, RMW %b %b) in the clock of a divide's overflow", vipt_load_ex_r.valid,
               vipt_load_replay_r.valid, vipt_load_slow_busy, vipt_load_wb_valid_r, vipt_seg_fault_r, rd_fast_valid_r, rmw_fast_active_r);
end
final $display("[data_access] tokwb coverage: divide overflows %0d", p2i_tokwb_n);
// synthesis translate_on
// synthesis translate_off
// "P2I DL MISMATCH" (here): a command goes exactly in the clock before such a load's write-back; the token has no other property
logic   p2i_dl_go_r = 1'b0;
longint p2i_dl_n = 0, p2i_dl_hit = 0, p2i_dl_fill = 0, p2i_dl_x = 0, p2i_dl_slow = 0, p2i_dl_iss = 0, p2i_dl_lim = 0;
always @(posedge clk) begin
    p2i_dl_go_r <= reset_n && vipt_x87_go;
    if (reset_n) begin
        if (p2i_dl_go_r !== (vipt_load_wb_valid_r && vipt_load_wb_noreg_r && !vipt_load_wb_is_alu_r))
            $fatal(1, "P2I DL MISMATCH: a command went %b, an x87 operand's write-back %b", p2i_dl_go_r,
                   vipt_load_wb_valid_r && vipt_load_wb_noreg_r && !vipt_load_wb_is_alu_r);
        if (vipt_issue_load && d2_cls.x87m) begin
            p2i_dl_iss <= p2i_dl_iss + 1;
            if (d2_vipt_alu || i_bus.vipt_cmpf || i_bus.vipt_imm || d2_vipt_movx || d2_vipt_pop || d2_vipt_ret || d2_vipt_rmw_candidate ||
                i_bus.has_moffs || i_bus.stack_op || (d2_vipt_result_kind != LOAD_RESULT_COPY) || !d2_cand_ex_ok)
                $fatal(1, "P2I DL MISMATCH: the operand of an x87 form (opcode %02x modrm %02x) as another kind of load", i_bus.opcode, i_bus.modrm);
        end
        if (vipt_x87_go) begin
            p2i_dl_n <= p2i_dl_n + 1;
            if (vipt_xm_r) p2i_dl_x <= p2i_dl_x + 1;
            else if (vipt_load_fill_done) p2i_dl_fill <= p2i_dl_fill + 1;
            else if (vipt_load_slow_wait_r) p2i_dl_slow <= p2i_dl_slow + 1;
            else p2i_dl_hit <= p2i_dl_hit + 1;
        end
        if (vipt_ex_limit_fault && vipt_load_ex_r.is_x87) p2i_dl_lim <= p2i_dl_lim + 1;
    end
end
final $display("[data_access] dl coverage: x87 operands issued as direct loads %0d, ended %0d (hits %0d, fills %0d, across two double words %0d, paging's path %0d), past a limit %0d",
               p2i_dl_iss, p2i_dl_n, p2i_dl_hit, p2i_dl_fill, p2i_dl_x, p2i_dl_slow, p2i_dl_lim);
// synthesis translate_on
always_ff @(posedge clk) begin
    if (!reset_n || q_flush || any_fault)
        pop_direct_r <= 1'b0;
    else if (i_issue)
        pop_direct_r <= d2_vipt_load && d2_vipt_pop;
end
wire rd_fast_issue = i_issue &&
                     (i_bus.ucode_action == RECIPE_ACTION_RMW_FAST);
wire vipt_issue_rmw = rd_fast_issue && d2_vipt_rmw_iss;                         // (rmwacc)
wire vipt_issue_store_wait = vipt_issue_load && d2_vipt_older_store;
// P2i Lab (spre): a direct load issues beside an older write uop (d2_vipt_load no longer waits for
// it in D2). When that write takes the direct store port this cycle (st_take), it yields the L1's
// RAM read port to the load's probe (fast_store_yield; cache_unit lowers only its own preread
// priority) and the L1 reads the store's dword on the next cycle (S_SPRE); a probe of the same
// dword takes the store's bytes there. When the write goes to paging instead (no sidecar page,
// not dirty, VGA, crossing, L1 busy), the probe ran ahead of it: it is dropped
// (vipt_load_ex_probed_r below) and the token probes again from EX once paging is idle
// (ex_reprobe), as for a probe the L1 refused. A probe that resolves in S_SPRE and misses cannot
// start its fill there (the L1 fills from S_IDLE only): it goes to the replay slot (spre_miss_replay
// below) and probes again in the store's S_LOOKUP, so that its miss starts the fill from the probe
// as before rather than taking paging's path. +p2i_spre_off (simulation only): the former rule (the
// load waits in D2 while the write is in EX). +p2i_spre_noreplay (simulation only): without the
// replay of a miss resolving in S_SPRE. +p2i_spre_break=2 (simulation only, a broken version for
// the check): the probe beside a write that goes to paging is kept.
logic       spre_off_sim = 1'b0;
logic       spre_noreplay_sim = 1'b0;
logic [3:0] spre_break_da_sim = 4'd0;
// synthesis translate_off
initial if ($test$plusargs("p2i_spre_off")) spre_off_sim = 1'b1;
initial if ($test$plusargs("p2i_spre_noreplay")) spre_noreplay_sim = 1'b1;
initial if (!$value$plusargs("p2i_spre_break=%d", spre_break_da_sim)) spre_break_da_sim = 4'd0;
// synthesis translate_on
assign fast_store_yield = vipt_issue_store_wait;
wire vipt_issue_store_slow = vipt_issue_store_wait && !st_take_nf && (spre_break_da_sim != 4'd2);        // (fsnf: an issue has no fault)
// The token in EX probed beside a yielding store that took the direct port (the L1 entered S_SPRE:
// st_take is its accept, the direct acceptance its probe fire), so it resolves in S_SPRE; spre2: or
// it is the D2 load whose probe the L1 took in S_SPRE's first cycle (spre_c1_r), and it resolves in
// the second. spre3: a miss of the first one while that D2 load issues takes the replay slot too,
// and the D2 load the second replay place (spre_r2_take, vipt_load_replay2_r), which moves up to
// the slot when the older token leaves it for EX. +p2i_spre3_off (simulation only): the former
// rule, where the older token took paging's path (the two could not share the slot).
// +p2i_spre_break=4 (simulation only, a broken version for the check): the D2 load takes the
// replay slot over the older token.
logic spre3_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_spre3_off")) spre3_off_sim = 1'b1;
// synthesis translate_on
// P2i Lab (prbq, timing only, 2026-12-20): THE PROBE OF AN ISSUING LOAD. Whether the L1 takes it was asked there and came back: the issue, the
// end of the processor's longest ways, lowered the priority of the store beside it in front of the L1's answer, and the answer crossed
// the chip again to its registers here. With an issue the L1 can take a probe (d2_load_ok asks it: dcache_vipt_probe_ready), so the answer is
// known here: no request of the paging unit holds the read port, and the store in EX either yields to the load and takes the direct port
// (d2_vipt_older_store), or there is none. The issue is only the registers' enable. Check "P2I PRBQ MISMATCH" (with x87_iss_taken, below).
// +p2i_prbq_break=N (simulation only, broken versions for it): 1, the store in EX is not looked at; 2, the paging unit's request is not.
logic [1:0] prbq_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_prbq_break=%d", prbq_break_sim)) prbq_break_sim = 2'd0;
// synthesis translate_on
wire prbq_pf  = !paging_preread_prio || (prbq_break_sim == 2'd2);
`Z486_KEEP_NODE wire prbq_st = (d2_vipt_older_store ? (st_take_nf || (spre_break_da_sim == 4'd2)) : !fast_store_vnf) || (prbq_break_sim == 2'd1);
wire prbq_ok  = prbq_st && prbq_pf;                                              // a direct load's
wire prbq_nst = (!fast_store_vnf || (prbq_break_sim == 2'd1)) && prbq_pf;        // an RMW's, an x87 operand's: no store yields to them
// (sthold: a store that the L1 takes while it fills a line does not go to S_SPRE: the load beside it is one of a fill like any other)
wire spre_go_da = vipt_issue_store_wait && st_take_nf && prbq_ok && !dcache_fill_wr_open;
always_ff @(posedge clk)
    spre_c1_r <= reset_n && (spre_go_da || (spopen_da && spre_c1_r && vipt_issue_load && prbq_ok));       // (spopen)
// P2i Lab (wbfmt, timing only, 2026-12-20): a load's dword from the L1 is put in place and extended for two registers, the capture in the
// register's view (data_unit.sv, lc_b0 and lc_b1) and the write-back data here. The fitter made the bytes once, beside the first, and
// the second waited for the way across. Each has its own now. Check "P2I WBTOK" (the payload), as before.
// +p2i_wbfmt_break (simulation only, a broken version for it): a signed byte is not extended.
logic wbfmt_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_wbfmt_break")) wbfmt_break_sim = 1'b1;
// synthesis translate_on
wire        wbf_b  = (vipt_load_ex_r.mem_size == 2'd0);
wire        wbf_w  = (vipt_load_ex_r.mem_size == 2'd1);
wire        wbf_sx = (vipt_load_ex_r.result_kind == LOAD_RESULT_SIGN_EXTEND);
// (hvfold: the bytes and the sign come from the L1 in their place)
assign dcache_vipt_res_lane = vipt_load_ex_r.lane;
assign dcache_vipt_res_tb   = {vipt_load_ex_r.lane[1] || (wbf_w && vipt_load_ex_r.lane[0]),
                               wbf_w ? (vipt_load_ex_r.lane[1] || !vipt_load_ex_r.lane[0]) : vipt_load_ex_r.lane[0]};
wire [7:0] wbf_b0 = dcache_vipt_res_bb[7:0];
wire [7:0] wbf_b1 = dcache_vipt_res_bb[15:8];
wire       wbf_sg = dcache_vipt_res_bb[16];
wire       wbf_dw = !wbf_b && !wbf_w;
wire       wbf_x1 = wbf_sx && wbf_b && !wbfmt_break_sim;                          // the sign stands in byte 1 ...
wire       wbf_x2 = wbf_x1 || (wbf_sx && wbf_w);                                  //   ... in bytes 2 and 3
reg  vipt_ex_spre_r;
// P2i Lab (spref): +p2i_spref_break (simulation only, a broken version for its check): also over a token that probes again in EX
logic spref_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_spref_break")) spref_break_sim = 1'b1;
// synthesis translate_on
// P2i Lab (fillrp, the Fast core only, 2026-12-15; l1_cache.sv): the same for a direct load's miss
// while the cache is filling a line: its token probes again from the replay slot, every other cycle,
// until its dword has come or its own line fill starts; a D2 load that issues beside it waits in the
// second place. Not with a younger token already in the slot (a second try): paging's path then.
// +p2i_fillrp_break=N (simulation only, broken versions for the tests): 1, the token tried again is
// the younger one; 2, the second place's token is lost.
logic [3:0] fillrp_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_fillrp_break=%d", fillrp_break_sim)) fillrp_break_sim = 4'd0;
// synthesis translate_on
// P2i Lab (tokwb): the replay of a load acts with its token in EX only, when the segment's check is off: so without that check.
// Check "P2I RPLNF" (below).
wire rpl_resolve = ((vipt_load_ex_r.valid && vipt_load_ex_probed_r) && vipt_translation_ok && !vipt_tlb_is_vga_mem) ||
                   (ucrd_valid_r && (!vipt_page_enabled || (vipt_tlb_hit && ((ucrd_cpl_r != 2'd3) || vipt_tlb_user))) &&
                    !vipt_tlb_is_vga_mem);                 // (ucrd_translation_ok, declared below)
// synthesis translate_off
always @(posedge clk)
    if (reset_n && vipt_load_ex_r.valid && vipt_load_ex_probed_r && (rpl_resolve !== dcache_vipt_resolve_valid))
        $fatal(1, "P2I RPLNF MISMATCH: a load in EX resolves %b, before %b", rpl_resolve, dcache_vipt_resolve_valid);
// synthesis translate_on
wire fill_miss_replay = dcache_vipt_miss_retry && !vipt_ex_spre_r && !ucrd_valid_r &&
                        rpl_resolve && dcache_vipt_resolve_fill &&
                        !vipt_load_replay_r.valid;
wire spre_miss_replay = fill_miss_replay ||
                        (vipt_ex_spre_r && rpl_resolve && dcache_vipt_resolve_fill &&
                         !spre_noreplay_sim &&
                         !(vipt_issue_load && spre3_off_sim && (spre_break_da_sim != 4'd4)));
// The older token goes to the replay slot below (the EX token's miss branch, spre_miss_replay)
// while a D2 load issues: that load goes to the second place.
wire spre_ex_replays = vipt_load_ex_r.valid && vipt_load_ex_probed_r && !vipt_ex_limit_fault &&
                       !vipt_load_ex_hit && !wb_fault && !(dcache_vipt_fill_start && !ucrd_valid_r) &&
                       spre_miss_replay;
wire spre_r2_take = spre_ex_replays && vipt_issue_load &&
                    (fill_miss_replay || (!spre3_off_sim && (spre_break_da_sim != 4'd4)));
// The older load replay has priority; neither replay can coincide with a D2
// issue probe because the replaying instruction still owns EX.
wire rmw_replay_try = stall_rmw_probe && !rd_fast_probed_r && !vipt_replay_try &&
                      !vipt_load_ex_r.valid && !vipt_load_slow_busy &&
                      !mem_servicing && dcache_vipt_probe_ready && !spre_c1_r;
// P2i Lab (xucrd): phase B's probe of a crossing microcode read, when no other token needs the
// port (the uops wait, so no instruction issues; an older direct load's token goes first)
// (P2i Lab, m64y: or in phase A's resolve cycle, ucrd_xw_r)
wire ucrd_xprobe = ((ucrd_xb_r && !ucrd_valid_r) || (ucrd_xw_r && !m64y_late_sim)) && !vipt_replay_try && !stall_rmw_probe &&
                   !vipt_load_ex_r.valid && !vipt_load_slow_busy &&
                   !mem_servicing && dcache_vipt_probe_ready && !spre_c1_r && !ucrd_xwait_sim;
// it takes the microcode read's place in the address select (no take while ucrd_xb_r)
wire [31:0] ucrd_probe_linear = (ucrd_xw_r || ucrd_xb_r) ? ucrd_xc_linear : ind_linear;   // (m64y, xblin)
// P2i Lab (xload): in phase B the token probes its next dword, from EX or from the replay slot
// P2i Lab (probemux, timing only, 2026-12-06): the D2 issue address (issue_load_linear =
// issue_mem_linear, the EA adder's sum: the latest input) enters the probe address and the
// preread address (sidecar and TLB, below) in their last 2:1 mux; the other sources and the
// selects are combined first. keep: synthesis must not fold them back into one tree (two LUT
// levels after the adder on the paths to the L1's probe acceptance, the sidecar and the TLB).
// Same priority as before: EX reprobe, replay, RMW probe, microcode read, then the D2 issue.
// Simulation checks every clock against the former expressions ("P2I PROBEMUX" below).
// +p2i_probemux_break=N (simulation only, broken versions for that check): 1, a microcode
// read's phase-B probe is left out of the select; 2, a background preread takes the issue
// address.
logic [3:0] probemux_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_probemux_break=%d", probemux_break_sim)) probemux_break_sim = 4'd0;
// synthesis translate_on
logic [31:0] vipt_probe_linear;
(* keep *) wire        probe_not_issue;
(* keep *) wire [31:0] probe_linear_other;
(* keep *) wire        preread_from_issue;
(* keep *) wire [31:0] preread_linear_other;
assign probe_not_issue = ex_reprobe || vipt_replay_try || stall_rmw_probe || ucrd_route_pre ||
                         (ucrd_xprobe && (probemux_break_sim != 4'd1));
assign probe_linear_other = ex_reprobe
                              ? (vipt_ex_xb_r ? vipt_ex_b_linear : vipt_ex_lin)
                              : vipt_replay_try
                              ? (vipt_ex_xb_r ? vipt_rp_b_linear : vipt_load_replay_r.linear_addr)
                              : stall_rmw_probe
                              ? rd_fast_linear_r
                              : ucrd_probe_linear;
// P2i Lab (linsel, timing only, 2026-12-17): the D2 issue address enters by its pieces (address_unit.sv): this 2:1 stands in front of
// their last gate, so that nothing is behind it. The same below for the preread address and for the EX token's.
logic linsel3_break_sim = 1'b0;             // +p2i_linsel_break=3 (address_unit.sv)
// synthesis translate_off
integer p2i_lsb;
initial if ($value$plusargs("p2i_linsel_break=%d", p2i_lsb)) linsel3_break_sim = (p2i_lsb == 3);
// synthesis translate_on
(* keep *) wire        pb_ea  = !probe_not_issue && iml_ea;
(* keep *) wire        pb_16  = !probe_not_issue && iml_ea16;
(* keep *) wire [31:0] pb_oth = probe_not_issue ? probe_linear_other : iml_oth;
assign vipt_probe_linear = {({16{pb_ea && !(pb_16 && iml_c)}} & iml_m[31:16]) | ({16{pb_16 && iml_c}} & iml_w) | pb_oth[31:16],
                            ({16{pb_ea}} & iml_m[15:0]) | pb_oth[15:0]};

// (P2i Lab, xrd1: x87_iss_take probes with the issue address, as a D2 load: probe_not_issue is 0 with it)
assign dcache_vipt_probe_valid = vipt_issue_load || vipt_issue_rmw || ex_reprobe ||
                                 vipt_replay_try || rmw_replay_try || ucrd_take || ucrd_xprobe ||
                                 x87_iss_take;
assign dcache_vipt_probe_d2 = vipt_issue_load;       // P2i Lab (probesel)
assign dcache_vipt_probe_offset = vipt_probe_linear[11:0];
assign dcache_vipt_pra_oth = pb_oth[11:0];           // P2i Lab (prad)
assign dcache_vipt_pra_ea  = pb_ea;
assign dcache_vipt_pra_ld  = {d2_vipt_candidate && d2_vipt_older_store, d2_vipt_candidate};
// The sidecar TLB translates the next access in advance, as the i486 TLB
// translates in the access's own clock: an EA instruction that does not
// probe at issue prereads its first address; any other free cycle prereads
// the page of the current ind_linear (not while RD_FAST still needs its own
// translation). A write whose page the sidecar holds can post in its own
// cycle.
assign st_tlb_pre = i_issue && i_bus.ind_is_ea && !d2_vipt_load && !vipt_issue_rmw &&
                    !ex_reprobe && !vipt_replay_try && !rmw_replay_try && !ucrd_take;
assign sidecar_bg_pre = !dcache_vipt_probe_valid && !st_tlb_pre && !rd_fast_valid_r;
// P2i Lab (prenab, timing only, 2026-12-23): THE ENABLE OF THE TLB'S PREREAD (its address register, its memory and sidecar_valid_r) was a probe, or one
// of the two above: behind the issue and, by an x87 operand's probe at its issue, behind the sum of the address (the longest path of the compile
// fast244c). It holds in every clock but one in which a RD_FAST waits and no probe goes out: its own translation stays. And beside a RD_FAST nothing
// issues and no microcode word or x87 operand reads: its first word stands in EX from the clock behind its issue to the edge that ends the RD_FAST
// (rd_fast_finish), a word without an RNI and without a bus operation. Check "P2I PRENAB" (simulation: the former expression, in every clock).
// +p2i_prenab_break=N (simulation only, broken versions for it): 1, the probe that a RD_FAST makes behind its issue is left out; 2, a RD_FAST that
// waits does not keep its translation.
logic [1:0] prenab_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_prenab_break=%d", prenab_break_sim)) prenab_break_sim = 2'd0;
// synthesis translate_on
assign vipt_pre_en = !rd_fast_valid_r || (prenab_break_sim == 2'd2) || ex_reprobe || vipt_replay_try ||
                     (rmw_replay_try && (prenab_break_sim != 2'd1)) || ucrd_xprobe;
// synthesis translate_off
longint p2i_pn_n [0:3] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if (vipt_pre_en !== (dcache_vipt_probe_valid || st_tlb_pre || sidecar_bg_pre))
        $fatal(1, "P2I PRENAB MISMATCH: the TLB's preread %b, before %b (a probe %b, an issue's %b, the background's %b; RD_FAST %b, x87 operand %b)",
               vipt_pre_en, dcache_vipt_probe_valid || st_tlb_pre || sidecar_bg_pre, dcache_vipt_probe_valid, st_tlb_pre, sidecar_bg_pre,
               rd_fast_valid_r, x87_iss_take);
    if (rd_fast_valid_r && (i_issue || ucrd_route_pre))
        $fatal(1, "P2I PRENAB MISMATCH: beside a RD_FAST: an issue %b, a microcode or x87 read %b", i_issue, ucrd_route_pre);
    if (x87_iss_take)                    p2i_pn_n[0] <= p2i_pn_n[0] + 1;
    if (rd_fast_valid_r)                 p2i_pn_n[1] <= p2i_pn_n[1] + 1;
    if (rd_fast_valid_r && vipt_pre_en)  p2i_pn_n[2] <= p2i_pn_n[2] + 1;
    if (!vipt_pre_en)                    p2i_pn_n[3] <= p2i_pn_n[3] + 1;
end
final $display("[data_access] prenab coverage: x87 operands' probes at their issue %0d; clocks with a RD_FAST %0d, of these a probe %0d, its translation kept %0d",
               p2i_pn_n[0], p2i_pn_n[1], p2i_pn_n[2], p2i_pn_n[3]);
// synthesis translate_on
// P2i Lab (probemux): the preread address (the sidecar's page and paging's TLB preread, which
// z486.sv chose as st_tlb_pre ? issue_mem_linear : sidecar_bg_pre ? ind_linear :
// vipt_probe_linear): the D2 issue address comes in last. sidecar_bg_pre excludes a probe and
// st_tlb_pre, so in a preread clock this is the sidecar's former order too (st_tlb_pre, then a
// probe's address, then ind_linear).
// P2i Lab (wsc, the Fast core only, 2026-12-16): REP MOVS's destination page in the sidecar. The sidecar
// holds one page. In the REP MOVS loop (201 RD DS:[TMPB]; 202 IND <- ES:TMPC; 203 WR_OPR; 204 IND <-
// DS:TMPB) the read's probe at 201 loads it with the source page, and the free clock of 202 prereads
// ind_linear, which is still the source address: the write at 203 found the source page and entered
// paging, one PG_MEM_TLB clock an element with paging on (paging_unit mem_write_wait). In 202's clock the
// background preread now takes the page of the last microcode write (wsc_page_r: the previous element's
// destination) with ind_linear's offset. The write at 203 then posts through the direct store port when
// its page is that one (1024 dwords a page) and st_postable allows it; otherwise it enters paging as
// before. The first element (1FE, 1FF) keeps the former rule. Only the page the sidecar holds changes:
// st_route_pre and ucrd_tlbok_r compare it with their own, and a probe's resolve reads the page its own
// probe loaded the clock before (no background preread in a probe clock), so a foreign page costs only
// the former path. Without paging a write already posts in its own clock (paging_unit live_store_posts),
// but only a write through the direct store port lets the short loop begin (z486.sv, fmv): so the rule
// is on there too (P2i Lab, wscnp, 2026-12-24; +p2i_wscnp_off, simulation only: paging on only, as before).
// The select is from registers (uc_addr, CR0.PG); the mux is on the preread's non-issue side
// (preread_linear_other), away from the EA adder's last mux.
// +p2i_wsc_off (simulation only): the former preread (HEAD's cycles exactly).
// +p2i_wsc_break (simulation only, broken on purpose): a write in the clock after a wsc preread posts
// without the page compare (check "P2I WSC MISMATCH (b)" below; test p2i_wsc, part 1 first).
`ifdef P2I_CORE_FAST
localparam bit WSC_ON = 1'b1;
`else
localparam bit WSC_ON = 1'b0;
`endif
localparam logic [11:0] WSC_UADDR = 12'h202;   // REP MOVS: IND <- ES:TMPC, before 203's WR_OPR
logic wsc_off_sim = 1'b0;
logic wsc_break_sim = 1'b0;
logic wscnp_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_wscnp_off")) wscnp_off_sim = 1'b1;
initial if ($test$plusargs("p2i_wsc_off")) wsc_off_sim = 1'b1;
initial if ($test$plusargs("p2i_wsc_break")) wsc_break_sim = 1'b1;
// synthesis translate_on
reg  [19:0] wsc_page_r;              // the page of the last microcode memory write
reg         wsc_pre_r;               // the last clock's background preread was a wsc one
wire        wsc_wr_now = uc_data_busreq && uc_is_mem_busop && uc_is_write && !uc_is_check_write &&
                         !mem_is_io;
wire        wsc_pre = WSC_ON && !wsc_off_sim && (vipt_page_enabled || !wscnp_off_sim) && (uc_addr == WSC_UADDR);
wire [31:0] wsc_bg_linear = wsc_pre ? {wsc_page_r, ind_linear[11:0]} : ind_linear;
wire        wsc_trust = wsc_break_sim && wsc_pre_r;   // simulation only (0 in synthesis)
always_ff @(posedge clk) begin
    if (!reset_n) begin
        wsc_page_r <= 20'd0;
        wsc_pre_r <= 1'b0;
    end else begin
        if (wsc_wr_now)
            wsc_page_r <= ind_linear[31:12];
        wsc_pre_r <= wsc_pre && sidecar_bg_pre;
    end
end
// P2i Lab (presel, timing only, 2026-12-20): which address it is asked for st_tlb_pre and sidecar_bg_pre, that is for the kind of the
// instruction in D2 (a direct load, an RMW), and the issue decision stood five gates in front of the register (the worst paths into
// paging_tlb's vipt_linear_r). In every clock in which the address is used it is the issue's when an instruction with an address issues
// and no older access has the probe (probe_not_issue); else that older access's, else the background's (a microcode read that waits
// asks the same address as the background, ind_linear). So the kinds do not matter, and the issue decision enters in the last gate but
// one. Check "P2I PROBEMUX", as before. +p2i_presel_break=N (simulation only, broken versions for it): 1, the issue's address beside an
// older access's probe; 2, the address of an instruction that only waits in D2.
logic [1:0] presel_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_presel_break=%d", presel_break_sim)) presel_break_sim = 2'd0;
// synthesis translate_on
wire                   pr_iss = i_issue || (presel_break_sim == 2'd2);
(* keep *) wire        pr_d2  = i_bus.ind_is_ea && (!probe_not_issue || (presel_break_sim == 2'd1));
(* keep *) wire        pr_dea = pr_d2 && iml_ea;                                    // (linsel)
(* keep *) wire        pr_d16 = pr_d2 && iml_ea16 && !linsel3_break_sim;
assign preread_from_issue = (pr_iss && pr_d2) || ((probemux_break_sim == 4'd2) && !probe_not_issue);
assign preread_linear_other = probe_not_issue ? probe_linear_other : wsc_bg_linear;  // P2i Lab (wsc)
(* keep *) wire        pr_lo  = pr_iss && pr_dea;
// P2i Lab (prlast, timing only, 2026-12-23): THE TLB'S ADDRESS WITH ITS LATEST INPUTS IN THE LAST GATE. The wrap of a 16-bit offset (a carry) went through
// two selects of sixteen readers each, a gate and a way of their own behind the adders; it chooses between the two sums in the last gate itself
// now. In bits 15:0, which have one sum, the issue chooses the other address there too. The same function: a 16-bit address is a ModR/M address
// (pr_d16 implies pr_dea). Checks "P2I PRLAST" (simulation: the former gates, in every clock) and "P2I PROBEMUX". +p2i_prlast_break=N (simulation
// only, broken versions for them): 1, the wrap is not looked at; 2, bits 15:0 are the issue's also when no instruction issues.
logic [1:0] prlast_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_prlast_break=%d", prlast_break_sim)) prlast_break_sim = 2'd0;
// synthesis translate_on
(* keep *) wire [15:0] pr_oth = preread_from_issue ? iml_oth[31:16] : preread_linear_other[31:16];
assign vipt_preread_linear = {({16{pr_lo}} & ((pr_d16 && iml_c && (prlast_break_sim != 2'd1)) ? iml_w : iml_m[31:16])) | pr_oth,
                              ({16{pr_lo}} & iml_m[15:0]) | ((preread_from_issue || (prlast_break_sim == 2'd2)) ? iml_oth[15:0] : preread_linear_other[15:0])};
// synthesis translate_off
wire        p2i_pl_hi  = pr_iss && pr_dea && !(pr_d16 && iml_c);
wire        p2i_pl_hw  = pr_iss && pr_d16 && iml_c;
wire [31:0] p2i_pl_oth = preread_from_issue ? iml_oth : preread_linear_other;
wire [31:0] p2i_pl_old = {({16{p2i_pl_hi}} & iml_m[31:16]) | ({16{p2i_pl_hw}} & iml_w) | p2i_pl_oth[31:16], ({16{pr_lo}} & iml_m[15:0]) | p2i_pl_oth[15:0]};
longint p2i_pl_n [0:2] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if (vipt_preread_linear !== p2i_pl_old)
        $fatal(1, "P2I PRLAST MISMATCH: the TLB is asked for %08x, before %08x (the issue's %b, 16 bits %b, wrap %b)", vipt_preread_linear, p2i_pl_old,
               preread_from_issue, pr_d16, iml_c);
    if (pr_lo && !pr_d16)            p2i_pl_n[0] <= p2i_pl_n[0] + 1;
    if (pr_lo && pr_d16 && iml_c)    p2i_pl_n[1] <= p2i_pl_n[1] + 1;
    if (!preread_from_issue && (dcache_vipt_probe_valid || sidecar_bg_pre)) p2i_pl_n[2] <= p2i_pl_n[2] + 1;
end
final $display("[data_access] prlast coverage: ModR/M addresses of 32 bits %0d, of 16 bits with a wrap %0d; addresses that are not the issue's %0d",
               p2i_pl_n[0], p2i_pl_n[1], p2i_pl_n[2]);
// synthesis translate_on
// synthesis translate_off
longint p2i_prs_n = 0;                                                               // what broken version 1 changes
always @(posedge clk) if (reset_n && i_issue && i_bus.ind_is_ea && probe_not_issue) p2i_prs_n <= p2i_prs_n + 1;
final $display("[data_access] presel coverage: an address issued beside an older access's probe %0d", p2i_prs_n);
// synthesis translate_on
always_ff @(posedge clk) begin
    if (!reset_n) begin
        sidecar_valid_r <= 1'b0;
        sidecar_page_r <= 20'd0;
    end else if (vipt_pre_en) begin            // (prenab: st_tlb_pre || dcache_vipt_probe_valid || sidecar_bg_pre)
        // st_tlb_pre: the D2 issue address. Every probe request prereads the sidecar TLB,
        // accepted by the L1 or not: a rejected probe's translation is still correct for its
        // page, and the L1's acceptance (an address compare) stays off this enable. Else the
        // page of ind_linear. (P2i Lab probemux: vipt_preread_linear makes that choice.)
        sidecar_valid_r <= 1'b1;
        sidecar_page_r <= vipt_preread_linear[31:12];
    end
end
// P2i Lab (sidemerge, timing only, 2026-12-06): the sidecar's page is paging_tlb's vipt_linear_r
// (vipt_tlb_linear_q[31:12]): z486.sv prereads the TLB with the same enable (dcache_vipt_probe_valid
// || st_tlb_pre || sidecar_bg_pre) and the same address (vipt_preread_linear), so the two registers
// hold the same page whenever sidecar_valid_r is set (reset clears sidecar_valid_r, and the first
// preread after it loads both). The compares below read that register; sidecar_page_r keeps its
// loads for the simulation checks only and has no other reader, so synthesis removes it, and with
// it its long D input from the EA adder (fam_to_sidecar, -6.1 ns on zp-s2). Simulation checks every
// clock out of reset that sidecar_valid_r implies sidecar_page == sidecar_page_r ("P2I SIDEMERGE",
// block before endmodule). +p2i_sidemerge_break=1 (simulation only, a broken version for that
// check): the compares read this clock's preread address instead of the register.
logic [3:0] sidemerge_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_sidemerge_break=%d", sidemerge_break_sim)) sidemerge_break_sim = 4'd0;
// synthesis translate_on
wire [19:0] sidecar_page = (sidemerge_break_sim == 4'd1) ? vipt_preread_linear[31:12]
                                                         : vipt_tlb_linear_q[31:12];
// synthesis translate_off
// P2i Lab (probemux): the former expressions, compared every clock
wire [31:0] p2i_pm_old_probe = ex_reprobe
                              ? (vipt_ex_xb_r ? vipt_ex_b_linear : vipt_ex_lin)
                              : vipt_replay_try
                              ? (vipt_ex_xb_r ? vipt_rp_b_linear : vipt_load_replay_r.linear_addr)
                              : stall_rmw_probe
                              ? rd_fast_linear_r
                              : (ucrd_route_pre || ucrd_xprobe)
                              ? ucrd_probe_linear
                              : issue_load_linear;
wire [31:0] p2i_pm_old_preread = st_tlb_pre ? issue_mem_linear :
                                 sidecar_bg_pre ? wsc_bg_linear : p2i_pm_old_probe;   // P2i Lab (wsc)
reg  [19:0] p2i_pm_old_sidecar;
integer     p2i_pm_issue_n = 0, p2i_pm_other_n = 0, p2i_pm_tlbpre_n = 0, p2i_pm_bg_n = 0;
always @(posedge clk) begin
    if (!reset_n) p2i_pm_old_sidecar <= 20'd0;
    else if (st_tlb_pre) p2i_pm_old_sidecar <= issue_mem_linear[31:12];
    else if (dcache_vipt_probe_valid) p2i_pm_old_sidecar <= p2i_pm_old_probe[31:12];
    else if (sidecar_bg_pre) p2i_pm_old_sidecar <= wsc_bg_linear[31:12];   // P2i Lab (wsc)
    if (reset_n) begin
        if (vipt_probe_linear != p2i_pm_old_probe)
            $fatal(1, "P2I PROBEMUX: probe address %08x, former expression %08x", vipt_probe_linear,
                   p2i_pm_old_probe);
        if ((dcache_vipt_probe_valid || st_tlb_pre || sidecar_bg_pre) &&
            (vipt_preread_linear != p2i_pm_old_preread))
            $fatal(1, "P2I PROBEMUX: preread address %08x, former expression %08x",
                   vipt_preread_linear, p2i_pm_old_preread);
        if (sidecar_page_r != p2i_pm_old_sidecar)
            $fatal(1, "P2I PROBEMUX: sidecar page %05x, former rule %05x", sidecar_page_r,
                   p2i_pm_old_sidecar);
        if (dcache_vipt_probe_valid && !probe_not_issue) p2i_pm_issue_n <= p2i_pm_issue_n + 1;
        if (dcache_vipt_probe_valid && probe_not_issue) p2i_pm_other_n <= p2i_pm_other_n + 1;
        if (st_tlb_pre) p2i_pm_tlbpre_n <= p2i_pm_tlbpre_n + 1;
        if (sidecar_bg_pre) p2i_pm_bg_n <= p2i_pm_bg_n + 1;
    end
end
final $display("[data_access] probemux coverage: probes from the D2 issue %0d, from another source %0d, issue prereads %0d, background prereads %0d",
               p2i_pm_issue_n, p2i_pm_other_n, p2i_pm_tlbpre_n, p2i_pm_bg_n);
// synthesis translate_on
// The microcode read's privilege is the one registered with it.
wire ucrd_translation_ok = !vipt_page_enabled ||
                           (vipt_tlb_hit && ((ucrd_cpl_r != 2'd3) || vipt_tlb_user));
assign dcache_vipt_resolve_valid = (((vipt_load_ex_r.valid &&
                                      vipt_load_ex_probed_r) ||
                                     (rd_fast_valid_r &&
                                      rd_fast_probed_r)) &&
                                    vipt_translation_ok &&
                                    !vipt_tlb_is_vga_mem && !seg_gp_fault) ||
                                   (ucrd_valid_r && ucrd_translation_ok &&
                                    !vipt_tlb_is_vga_mem);
// P2i Lab (xucrd): a crossing read's first dword resolving (phase A) is no data yet
// (oprsel: the L1's hit core; resolve_valid holds whenever the three others do)
wire ucrd_hit_raw = ucrd_valid_r && ucrd_translation_ok && !vipt_tlb_is_vga_mem &&
                    dcache_vipt_hit_core;
wire ucrd_xa_res = ucrd_valid_r && ucrd_x_r && !ucrd_xb_r;
// P2i Lab (xrd1): an x87 operand read at its issue is the instruction's only at a dword's address (the probe reads
// that dword); +p2i_xrd1_break (a broken version): also when it missed
wire ucrd_iss_ok = !ucrd_iss_r || (ucrd_linear_r[1:0] == 2'b00);
assign ucrd_hit = (ucrd_hit_raw && !ucrd_xa_res && ucrd_iss_ok) || (xrd1_break_sim && ucrd_valid_r && ucrd_iss_r);
assign dcache_vipt_resolve_phys_addr = vipt_resolve_phys;
// P2i Lab (tlbsel, timing only, 2026-12-06): the resolve address's two sources and their select, for the
// L1's late select of the sidecar's match. paging_tlb's vipt_tlb_phys_addr is vipt_tlb_hit ?
// vipt_tlb_pfn_addr : vipt_tlb_linear_q, so dcache_vipt_resolve_phys_addr = sel_a ? phys_a : phys_b
// (checked every clock below, "P2I TLBSEL"). The L1 compares its tags with both and selects the match
// result last, so the sidecar's epoch / VPN compare no longer stands in front of the tag compares.
// P2i Lab (resolvq, timing only, 2026-12-07): B is paging_tlb's vipt_linear_r (vipt_tlb_linear_q) with
// paging off too. It was vipt_resolve_linear there, the select of the resolving token's address (RMW_FAST's
// copy, the microcode read or its phase B, the EX token's phase B, the EX token), whose register selects
// (rd_fast_valid_r, ucrd_valid_r, ucrd_xb_r, vipt_ex_xb_r) put ~3.9 ns before the L1's tag compares on the
// worst paths of four of the six pshare builds (ucrd_valid_r / ucrd_xb_r -> load_wb_forward_data_r, OPR_R,
// pf_spec_owner_r, sigma). The TLB prereads in every probe clock with the probe's own address
// (vipt_preread_linear, probemux), and a resolve is read only in the clock after its own probe (the EX and
// RMW_FAST probed flags last one clock; ucrd_valid_r follows a take or a phase-B probe), so in every clock
// in which anything reads the L1's resolve outputs (dcache_vipt_resolve_valid; the EX token or RMW_FAST
// probed; a microcode read resolving) vipt_linear_r is that token's address and B keeps its former value
// (checked every clock out of reset below, "P2I RESOLVQ"). In other clocks B may differ, and no one reads
// the L1's hit core or resolve data then. dcache_vipt_resolve_phys_addr (the L1's registered fill and store
// addresses, cache_unit's device test) keeps the former select. +p2i_resolvq_break=N (simulation only,
// broken versions for that check): 1, a microcode read's phase B resolves with its first dword's address;
// 2, the EX token's phase B resolves with its first dword's address.
logic [3:0] resolvq_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_resolvq_break=%d", resolvq_break_sim)) resolvq_break_sim = 4'd0;
// synthesis translate_on
assign dcache_vipt_resolve_phys_a = vipt_tlb_pfn_addr;
// P2i Lab (pgsel, timing only, 2026-12-24): THE PAGING BIT CHOOSES THE ADDRESS THAT THE L1 COMPARES ITS TAGS WITH, not the sidecar's match. The match (the
// sidecar's memory, two gates) chose between the tags' answers for the two addresses, inside the L1, in the middle of every load's way to its
// registers. With paging on, nobody asks for the L1's answer without a match (each of its takers has it among its own terms: vipt_translation_ok,
// ucrd_translation_ok, rd_fast_page_write_ok): the page that the sidecar's entry names may stand there in every clock. So B is the resolving
// address whenever it is used, chosen in front of the compare by a register, and the L1 looks at B alone. The address kept for a fill or for the
// paging unit is chosen as before (vipt_resolve_phys). Check "P2I PGSEL" (simulation, below). +p2i_pgsel_break=N (simulation only, broken versions
// for it): 1, the linear address with paging too; 2, the entry's page without paging.
logic [1:0] pgsel_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_pgsel_break=%d", pgsel_break_sim)) pgsel_break_sim = 2'd0;
// synthesis translate_on
wire [31:0] vipt_lin_b = ((resolvq_break_sim == 4'd1) && ucrd_valid_r && ucrd_xb_r) ? ucrd_linear_r
                                  : ((resolvq_break_sim == 4'd2) && vipt_ex_xb_r) ? vipt_ex_lin
                                  : vipt_tlb_linear_q;
`Z486_KEEP_NODE wire [31:0] vipt_pg_lin = ((vipt_page_enabled && (pgsel_break_sim != 2'd1)) || (pgsel_break_sim == 2'd2)) ? vipt_tlb_pfn_addr : vipt_lin_b;
assign dcache_vipt_resolve_phys_b = vipt_pg_lin;
assign dcache_vipt_resolve_sel_a = vipt_page_enabled && vipt_tlb_hit;
// synthesis translate_off
// P2i Lab (resolvq): the former B; the clocks in which the L1's resolve outputs are read
wire [31:0] p2i_rq_old_b = vipt_page_enabled ? vipt_tlb_linear_q : vipt_resolve_linear;
wire        p2i_rq_used = dcache_vipt_resolve_valid || (vipt_load_ex_r.valid && vipt_load_ex_probed_r) ||
                          (rd_fast_valid_r && rd_fast_probed_r) || ucrd_valid_r;
integer p2i_rq_used_n = 0, p2i_rq_diff_n = 0, p2i_rq_uxb_n = 0, p2i_rq_exb_n = 0, p2i_rq_rd_n = 0, p2i_rs_xm_n = 0;
wire [31:0] p2i_rs_old = vipt_page_enabled ? vipt_tlb_phys_addr : vipt_resolve_linear;       // (rslvp) the former address
always @(posedge clk)
    if (reset_n) begin
        if ((dcache_vipt_resolve_sel_a ? dcache_vipt_resolve_phys_a : p2i_rq_old_b) != p2i_rs_old)
            $fatal(1, "P2I TLBSEL: data_access phys_a %08x phys_b %08x sel_a %0d, resolve address %08x",
                   dcache_vipt_resolve_phys_a, p2i_rq_old_b, dcache_vipt_resolve_sel_a, p2i_rs_old);
        // (rslvp) the address as it was chosen before: in the clocks in which it is read, and its page in the one in which a crossing RMW's
        // double words are both there (its store's page is taken then)
        if ((p2i_rq_used && (dcache_vipt_resolve_phys_addr != p2i_rs_old)) ||
            (rd_fast_finish && rd_fast_hit && (dcache_vipt_resolve_phys_addr[31:12] != p2i_rs_old[31:12])))
            $fatal(1, "P2I RSLVP MISMATCH: the resolving address %08x, before %08x (paging %b; EX %b RMW %b finish %b microcode read %b)",
                   dcache_vipt_resolve_phys_addr, p2i_rs_old, vipt_page_enabled, vipt_load_ex_r.valid, rd_fast_valid_r, rd_fast_finish,
                   ucrd_valid_r);
        if (!vipt_page_enabled && rd_fast_finish && rd_fast_hit && rd_fast_xm_r) p2i_rs_xm_n <= p2i_rs_xm_n + 1;
        if (p2i_rq_used && (vipt_lin_b != p2i_rq_old_b))                                  // (pgsel)
            $fatal(1, "P2I RESOLVQ: B %08x, former %08x (paging %0d; EX %0d probed %0d xb %0d; RMW_FAST %0d probed %0d; microcode read %0d xb %0d; resolve_valid %0d)",
                   vipt_lin_b, p2i_rq_old_b, vipt_page_enabled, vipt_load_ex_r.valid,
                   vipt_load_ex_probed_r, vipt_ex_xb_r, rd_fast_valid_r, rd_fast_probed_r, ucrd_valid_r,
                   ucrd_xb_r, dcache_vipt_resolve_valid);
        if (p2i_rq_used && !vipt_page_enabled) p2i_rq_used_n <= p2i_rq_used_n + 1;
        if (vipt_lin_b != p2i_rq_old_b) p2i_rq_diff_n <= p2i_rq_diff_n + 1;
        if (!vipt_page_enabled && ucrd_valid_r && ucrd_xb_r) p2i_rq_uxb_n <= p2i_rq_uxb_n + 1;
        if (!vipt_page_enabled && vipt_load_ex_r.valid && vipt_load_ex_probed_r && vipt_ex_xb_r)
            p2i_rq_exb_n <= p2i_rq_exb_n + 1;
        if (!vipt_page_enabled && rd_fast_valid_r && rd_fast_probed_r) p2i_rq_rd_n <= p2i_rq_rd_n + 1;
    end
final $display("[data_access] rslvp coverage: crossing RMWs finished without paging %0d", p2i_rs_xm_n);
final $display("[data_access] resolvq coverage: reads without paging %0d (microcode phase B %0d, EX phase B %0d, RMW_FAST %0d), unread clocks where B moved %0d",
               p2i_rq_used_n, p2i_rq_uxb_n, p2i_rq_exb_n, p2i_rq_rd_n, p2i_rq_diff_n);
// synthesis translate_on
// A plain or ALU direct load, or a microcode read, may fill straight from its
// probe on a miss; RET and RMW reads keep the paging path (and x87 reads, but for x87fill above).
// P2i Lab (xload): a crossing
// load's second dword does not (vipt_load_ex_fits): that miss takes paging's path.
// P2i Lab (xucrd): nor either dword of a crossing microcode read.
assign dcache_vipt_resolve_fill = !vipt_load_slow_busy && !vipt_ex_limit_fault &&
    ((vipt_load_ex_r.valid && vipt_load_ex_probed_r &&
      vipt_load_ex_fits && !vipt_load_ex_r.is_ret &&
      !rd_fast_valid_r && !ucrd_valid_r) ||
     (ucrd_valid_r && (!ucrd_x87_r || x87fill_now) &&                 // (x87fill)
      (!ucrd_x_r || (ucrd_x87_r && (x87fill_break_sim == 4'd2)))));

// A synthetic RNI is required only when the direct pipeline drains. Interior
// load boundaries are represented by their D2 issue and WB commit tokens.
assign vipt_load_retire = vipt_load_wb_valid_r && !vipt_load_overlap_r &&
                          !vipt_load_ex_r.valid &&
                          !vipt_load_replay_r.valid &&
                          !vipt_load_slow_busy;

// P2i Lab (lanelo, timing only, 2026-12-23): A LOAD'S TWO LOWEST ADDRESS BITS come from the small sum made for them (issue_ind_linear_low) if it has a
// ModR/M address, else from the other kinds' address (iml_oth, 0 for a ModR/M address). issue_load_low (z486.sv) took the other kinds' from the whole
// address, behind the wide adder and its far gate. The same bits: check "P2I LANELO" (simulation), in every clock. +p2i_lanelo_break=N (simulation
// only, broken versions for it): 1, the other kinds' are left out; 2, the small sum is taken for them too.
logic [1:0] lanelo_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_lanelo_break=%d", lanelo_break_sim)) lanelo_break_sim = 2'd0;
// synthesis translate_on
wire [1:0] ild_low = ({2{iml_ea || (lanelo_break_sim == 2'd2)}} & issue_ind_linear_low) | (iml_oth[1:0] & {2{lanelo_break_sim != 2'd1}});
// synthesis translate_off
longint p2i_ll_n [0:1] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if (ild_low !== issue_load_low)
        $fatal(1, "P2I LANELO MISMATCH: a load's low address bits %b, before %b (ModR/M %b)", ild_low, issue_load_low, iml_ea);
    if (vipt_issue_load && iml_ea && (ild_low != 2'b00))  p2i_ll_n[0] <= p2i_ll_n[0] + 1;
    if (vipt_issue_load && !iml_ea && (ild_low != 2'b00)) p2i_ll_n[1] <= p2i_ll_n[1] + 1;
end
final $display("[data_access] lanelo coverage: loads that do not begin at a double word's first byte: at a ModR/M address %0d, at another %0d", p2i_ll_n[0], p2i_ll_n[1]);
// synthesis translate_on
hardwired_load_token_t d2_tok;          // P2i Lab (payfree): D2's direct load as a token
always_comb begin
    d2_tok.valid = 1'b1;
    d2_tok.linear_addr = issue_load_linear;
    d2_tok.restart_eip = EIP;
    d2_tok.dst = d2_vipt_dst;
    d2_tok.dst_onehot = d2_vipt_dst_onehot;
    d2_tok.mem_size = d2_vipt_mem_size;
    d2_tok.lane = ild_low;                      // (lanelo)
    d2_tok.write_size = d2_vipt_write_size;
    d2_tok.result_kind = d2_vipt_result_kind;
    d2_tok.is_alu = d2_vipt_alu;
    d2_tok.alu_op = d2_vipt_alu_op;
    d2_tok.noreg = i_bus.vipt_cmpf || d2_cls.x87m;            // (dl)
    d2_tok.is_x87 = d2_cls.x87m;                              // P2i Lab (dl)
    d2_tok.rev = i_bus.vipt_rev;
    d2_tok.use_imm = i_bus.vipt_imm;
    d2_tok.restore_esp = d2t_pop;              // (dretk)
    d2_tok.esp_restore = d2_vipt_esp_restore;
    d2_tok.is_ret = d2t_ret;                   // (dretk)
    d2_tok.ret_esp = 32'd0;                    // (retesp)
    // synthesis translate_off
    d2_tok.ret_esp = d2_ret_esp;
    // synthesis translate_on
end
// P2i Lab (retesp, space only, 2026-12-23): ONE RETURN AT A TIME IS ON ITS WAY, so the ESP it leaves needs one register, not one in each of a
// load's four places (EX, the replay slot, the second place, the slow path). It takes D2's value in every clock without a return in
// them, so in the one in which a return issues, and keeps it until that return's write-back is loaded. Check "P2I RETESP MISMATCH"
// (simulation: the four places' own copies). +p2i_dasp_break=1 (simulation only, a broken version for it): it is not kept.
reg  [31:0] ret_esp_r;
wire        ret_fly = (vipt_load_ex_r.valid && vipt_load_ex_r.is_ret) ||
                      (vipt_load_replay_r.valid && (vipt_rp_up_r ? vipt_load_replay2_r.is_ret : vipt_load_replay_r.is_ret)) ||
                      (vipt_load_replay2_r.valid && vipt_load_replay2_r.is_ret) || (vipt_load_slow_busy && vipt_load_slow_r.is_ret);
always_ff @(posedge clk)
    if (!ret_fly || (dasp_break_sim == 4'd1)) ret_esp_r <= d2_ret_esp;
// synthesis translate_off
longint p2i_rte_n = 0;
always @(posedge clk) if (reset_n) begin
    if ((vipt_load_ex_r.valid && vipt_load_ex_r.is_ret && (vipt_load_ex_r.ret_esp !== ret_esp_r)) ||
        (vipt_load_slow_busy && vipt_load_slow_r.is_ret && (vipt_load_slow_r.ret_esp !== ret_esp_r)))
        $fatal(1, "P2I RETESP MISMATCH: a return leaves ESP at %08x, its own copy says %08x (EX) %08x (slow path)", ret_esp_r,
               vipt_load_ex_r.ret_esp, vipt_load_slow_r.ret_esp);
    if (vipt_issue_load && d2_vipt_ret && ret_fly)
        $fatal(1, "P2I RETESP MISMATCH: a return issues while another one is on its way");
    if (vipt_issue_load && d2_vipt_ret) p2i_rte_n <= p2i_rte_n + 1;
end
final $display("[data_access] retesp coverage: direct returns issued %0d", p2i_rte_n);
// synthesis translate_on
// P2i Lab (eatwo): the number of a one-hot register select
function automatic logic [2:0] onehot8_ix(input logic [7:0] s);
    onehot8_ix = {s[4] | s[5] | s[6] | s[7], s[2] | s[3] | s[6] | s[7], s[1] | s[3] | s[5] | s[7]};
endfunction
wire capdst_keep = vipt_load_ex_r.valid && vipt_ex_xb_r && (capdst_break_sim != 2'd2);      // P2i Lab (capdst): the second dword of a crossing load
wire vipt_ex_hold = vipt_load_ex_r.valid &&
                    ((!vipt_load_ex_probed_r && (payfree_break_sim != 2'd1)) || vipt_ex_xpend);
// P2i Lab (capreg, above): the register that EX's fields name (AH..BH: EAX..EBX), one bit each, loaded with these fields, by the same choice
`Z486_KEEP reg [7:0] vipt_cap_oh_r;
assign vipt_load_cap_oh = vipt_cap_oh_r;
always_ff @(posedge clk)
    if (!reset_n)
        vipt_cap_oh_r <= 8'h01;
    else if (!vipt_ex_hold && !capdst_keep)
        vipt_cap_oh_r <= (vipt_load_slow_busy && (capdst_break_sim != 2'd1) && (capreg_break_sim != 3'd1))
                                         ? named_reg_onehot(vipt_load_slow_r.dst, vipt_load_slow_r.write_size, 1'b0) :
                         vipt_replay_try ? named_reg_onehot(vipt_load_replay_r.dst, vipt_load_replay_r.write_size, 1'b0)
                                         : named_reg_onehot(d2_vipt_dst, d2_vipt_write_size, 1'b0);
// synthesis translate_off
always @(posedge clk)
    if (reset_n && (vipt_cap_oh_r !== named_reg_onehot(vipt_load_ex_r.dst, vipt_load_ex_r.write_size, 1'b0)))
        $fatal(1, "P2I CAPREG MISMATCH: the captured register %b, by EX's fields %0d size %0d (EX %b slow path %b)", vipt_cap_oh_r, vipt_load_ex_r.dst,
               vipt_load_ex_r.write_size, vipt_load_ex_r.valid, vipt_load_slow_busy);
// synthesis translate_on
(* keep *) wire        vt_ea  = !vipt_replay_try && iml_ea;                         // (linsel)
(* keep *) wire [15:0] vt_oth = vipt_replay_try ? vipt_load_replay_r.linear_addr[15:0] : iml_oth[15:0];
wire [15:0] vt_linear = ({16{vt_ea}} & iml_m[15:0]) | vt_oth;                    // (isslin: bits 15:0; the others below)
always_ff @(posedge clk)
    if (!reset_n) begin
        exl_new_r  <= 1'b0;
        exl_hi_r   <= 16'd0;
        rpl2_new_r <= 1'b0;
        rpl2_hi_r  <= 16'd0;
    end else begin
        // EX: D2's token (the issue's address, next clock) or the replay slot's, unless it keeps its own
        exl_new_r  <= !vipt_ex_hold && !vipt_replay_try && (isslin_break_sim != 4'd3);
        exl_hi_r   <= !vipt_ex_hold ? vipt_load_replay_r.linear_addr[31:16] : (isslin_break_sim == 4'd4) ? exl_hi_r : vipt_ex_lin[31:16];
        // the second place: D2's token, until it holds one
        rpl2_new_r <= !vipt_load_replay2_r.valid && (isslin_break_sim != 4'd5);
        rpl2_hi_r  <= (isslin_break_sim == 4'd6) ? rpl2_hi_r : vipt_rp2_lin[31:16];
    end
// P2i Lab (wbone, space only, 2026-12-23): THE WRITE-BACK TOKEN HAS TWO SOURCES: the load in EX, or the slow path's data (a fill's dword, a
// crossing load's merge, the end of paging's path: formatted, what the register's view captures, vipt_load_caps_data), never both in one
// clock. The data, a return's target and the register's number are loaded in every clock: nobody looks at them without the token. The other
// fields need no register: in the write-back's clock the slow path's register holds the very token that is written back (it takes EX's in
// every clock with one, and keeps it while that path works), and EX's fields have its register's number and size again (capdst). Checks
// "P2I WBTOK" (the four former arms), "P2I WBONE", "P2I SPLITW", "P2I EATWO". +p2i_dasp_break=N (simulation only, broken versions for them):
// 3, a load from the slow path takes the L1's double word; 4, the fields are EX's.
wire        wbo_slow = vipt_load_fill_done || vipt_xm_r || (vipt_load_slow_wait_r && !mem_servicing);
wire        wbo_ex   = vipt_load_ex_r.valid || (dasp_break_sim == 4'd3);
wire        wbo_ret  = wbo_ex ? vipt_load_ex_r.is_ret : vipt_load_slow_r.is_ret;
wire        wbo_x87  = wbo_ex ? vipt_load_ex_r.is_x87 : vipt_load_slow_r.is_x87;
wire        wbo_alu  = wbo_ex ? vipt_load_ex_r.is_alu : vipt_load_slow_r.is_alu;
wire [7:0]  wbo_oh   = wbo_x87 ? 8'd0 : named_reg_onehot(vipt_load_ex_r.dst, vipt_load_ex_r.write_size, splitw_break_sim);      // (splitw, dl)
wire [7:0]  wbo_fm   = wbo_alu ? 8'd0 : wbo_oh;                                  // forwarded: not an ALU load's
wire        wbo_fv   = !wbo_alu && !wbo_x87;                                     // (eatwo, dl)
wire [31:0] wbo_rest = wbo_ret ? ret_esp_r : wbo_ex ? 32'd0 : vipt_load_caps_data;      // a RET writes its new ESP through the load port...
// (hvfold: one gate a bit behind the L1's bytes, sign and upper half)
`Z486_KEEP_NODE wire       wbo_g0 = wbo_ex && !wbo_ret;
`Z486_KEEP_NODE wire [3:0] wbo_g  = {4{wbo_ex && !wbo_ret}} & {wbf_dw, wbf_x2, !wbf_b, wbf_x1};
`Z486_KEEP_NODE wire [3:0] wbo_t  = {4{wbo_ex}} & {wbf_dw, wbf_x2, !wbf_b, wbf_x1};
wire [31:0] wbo_data = {({16{wbo_g[3]}} & dcache_vipt_resolve_data[31:16]) | ({16{wbo_g[2]}} & {16{wbf_sg}}),
                        ({8{wbo_g[1]}} & wbf_b1) | ({8{wbo_g[0]}} & {8{wbf_sg}}), {8{wbo_g0}} & wbf_b0} | wbo_rest;
wire [31:0] wbo_tgt  = {({16{wbo_t[3]}} & dcache_vipt_resolve_data[31:16]) | ({16{wbo_t[2]}} & {16{wbf_sg}}),
                        ({8{wbo_t[1]}} & wbf_b1) | ({8{wbo_t[0]}} & {8{wbf_sg}}), {8{wbo_ex}} & wbf_b0} |
                       ({32{!wbo_ex}} & vipt_load_caps_data);                     // ...and keeps the loaded target for the redirect
always_ff @(posedge clk) begin
    vipt_load_wb_data_r   <= wbo_data;
    vipt_load_wb_target_r <= wbo_tgt;
    vipt_load_wb_woh_r    <= wbo_oh;
    vipt_load_wb_fwd_ix_r <= {capw2_ex, vipt_load_ex_r.dst[1:0]};                 // (eatwo: read with vipt_load_wb_fwd_v_r)
end
assign vipt_load_wb_ret_r        = vipt_load_slow_r.is_ret;
assign vipt_load_wb_dst_r        = (dasp_break_sim == 4'd4) ? vipt_load_ex_r.dst : vipt_load_slow_r.dst;
assign vipt_load_wb_dst_onehot_r = vipt_load_slow_r.dst_onehot;
assign vipt_load_wb_size_r       = vipt_load_slow_r.write_size;
assign vipt_load_wb_is_alu_r     = vipt_load_slow_r.is_alu;
assign vipt_load_wb_alu_op_r     = vipt_load_slow_r.alu_op;
assign vipt_load_wb_noreg_r      = vipt_load_slow_r.noreg;                       // (cmpd)
assign vipt_load_wb_rev_r        = vipt_load_slow_r.rev;
assign vipt_load_wb_imm_r        = vipt_load_slow_r.use_imm;
// synthesis translate_off
logic [2:0] p2i_wbx_ref = 3'd0;
always @(posedge clk) begin
    p2i_wbx_ref <= vipt_load_ex_r.valid ? {vipt_load_ex_r.noreg, vipt_load_ex_r.rev, vipt_load_ex_r.use_imm}
                                        : {vipt_load_slow_r.noreg, vipt_load_slow_r.rev, vipt_load_slow_r.use_imm};
    if (reset_n && wbo_slow && vipt_load_ex_r.valid && !wb_fault && !q_flush && !interrupt_entry)
        $fatal(1, "P2I WBONE MISMATCH: a load ends on the slow path (fill %b crossing %b) while another one is in EX", vipt_load_fill_done, vipt_xm_r);
    if (reset_n && vipt_load_wb_valid_r && ({vipt_load_wb_noreg_r, vipt_load_wb_rev_r, vipt_load_wb_imm_r} !== p2i_wbx_ref))
        $fatal(1, "P2I WBONE MISMATCH: a write-back's token %b%b%b, before %b", vipt_load_wb_noreg_r, vipt_load_wb_rev_r, vipt_load_wb_imm_r,
               p2i_wbx_ref);
end
// synthesis translate_on
always_ff @(posedge clk) begin
    if (!reset_n) begin
        vipt_load_ex_r <= '0;
        vipt_load_replay_r <= '0;
        vipt_load_slow_r <= '0;
        vipt_load_slow_req_r <= 1'b0;
        vipt_load_slow_wait_r <= 1'b0;
        vipt_load_fill_wait_r <= 1'b0;
        vipt_slow_phys_ok_r <= 1'b0;
        // synthesis translate_off
        p2i_op_ex <= 32'd0;                    // (onephys)
        // synthesis translate_on
        vipt_load_wb_valid_r <= 1'b0;
        vipt_load_ex_probed_q <= 1'b0;
        vipt_load_ex_pshare_r <= 1'b0;         // P2i Lab (pshare)
        // synthesis translate_off
        p2i_ex_probed_old <= 1'b0;
        // synthesis translate_on
        vipt_ex_xb_r <= 1'b0;                  // P2i Lab (xload)
        // synthesis translate_off
        vipt_xa_r <= 32'd0;                    // (xpair)
        vipt_xbd_r <= 32'd0;
        // synthesis translate_on
        vipt_xm_r <= 1'b0;
        vipt_ex_spre_r <= 1'b0;                // P2i Lab (spre)
        vipt_load_overlap_r <= 1'b0;
        vipt_seg_fault_r <= 1'b0;
        vipt_sf_r <= 1'b0;                     // P2i Lab (ldlim)
        vipt_seg_ss_r <= 1'b0;
        vipt_ex_live_r <= 1'b0;                // P2i Lab (dlim2)
        vipt_ex_lflt_r <= 1'b0;
        vipt_ex_lss_r <= 1'b0;
        vipt_rp_live_r <= 1'b0;
        vipt_rp_lflt_r <= 1'b0;
        vipt_rp_lss_r <= 1'b0;
        vipt_load_replay2_r <= '0;             // P2i Lab (spre3)
        vipt_rp_up_r <= 1'b0;                  // P2i Lab (payfree)
        vipt_rp2_live_r <= 1'b0;
        vipt_rp2_lflt_r <= 1'b0;
        vipt_rp2_lss_r <= 1'b0;
    end else begin
        // P2i Lab (payfree): the tokens' fields; their valid bits are set and cleared below
        if (!vipt_ex_hold) begin
            vipt_load_ex_r <= vipt_replay_try ? vipt_load_replay_r : d2_tok;
            vipt_load_ex_r.linear_addr <= {16'd0, vt_linear};                        // (linsel: the same address; isslin: vipt_ex_lin has bits 31:16)
            vipt_load_ex_r.ret_esp <= 32'd0;                                         // (retesp)
            // synthesis translate_off
            vipt_load_ex_r.ret_esp <= vipt_replay_try ? vipt_load_replay_r.ret_esp : d2_tok.ret_esp;
            // synthesis translate_on
            // P2i Lab (capdst): see vipt_load_alu_dst_capture_dst
            if (capdst_keep) begin
                vipt_load_ex_r.dst        <= vipt_load_ex_r.dst;
                vipt_load_ex_r.write_size <= vipt_load_ex_r.write_size;
            end else if (vipt_load_slow_busy && (capdst_break_sim != 2'd1)) begin
                vipt_load_ex_r.dst        <= vipt_load_slow_r.dst;
                vipt_load_ex_r.write_size <= vipt_load_slow_r.write_size;
            end
        end
        if (vipt_rp_up_r || !vipt_load_replay_r.valid) begin
            vipt_load_replay_r <= vipt_rp_up_r ? vipt_load_replay2_r : vipt_load_ex_r;
            vipt_load_replay_r.valid <= vipt_load_replay_r.valid;
            vipt_load_replay_r.linear_addr <= vipt_rp_up_r ? vipt_rp2_lin : vipt_ex_lin;             // (isslin)
            vipt_load_replay_r.ret_esp <= 32'd0;                                     // (retesp)
            // synthesis translate_off
            vipt_load_replay_r.ret_esp <= vipt_rp_up_r ? vipt_load_replay2_r.ret_esp : vipt_load_ex_r.ret_esp;
            // synthesis translate_on
        end
        if (!vipt_load_replay2_r.valid) begin
            vipt_load_replay2_r <= d2_tok;
            vipt_load_replay2_r.valid <= 1'b0;
            vipt_load_replay2_r.linear_addr <= {16'd0, issue_load_linear[15:0]};     // (isslin: vipt_rp2_lin has bits 31:16)
        end
        vipt_rp_up_r <= 1'b0;
        vipt_load_wb_valid_r <= 1'b0;          // (limlast: its forwarding marks: below this block)
        // P2i Lab: the fault of a token dropped in its EX cycle, raised in the next one (and then
        // cleared with the flush below)
        // (ldlim: or behind the store in front; both are cleared below with any fault)
        vipt_sf_r <= vipt_sf_new;
        vipt_seg_fault_r <= vipt_sf_new && !vipt_sf_front;
        vipt_seg_ss_r <= vipt_sf_r ? vipt_seg_ss_r : vipt_ex_live_r ? seg_stack_fault : vipt_ex_lss_r;
        // P2i Lab (dlim2): the cycle after a token's issue (set below), and the check of a token
        // issued into the replay slot, captured in it
        vipt_ex_live_r <= 1'b0;
        vipt_rp_live_r <= 1'b0;
        if (vipt_rp_live_r) begin
            vipt_rp_lflt_r <= seg_limit_fault_any;
            vipt_rp_lss_r <= seg_stack_fault;
        end
        vipt_rp2_live_r <= 1'b0;               // P2i Lab (spre3): the same for the second place
        if (vipt_rp2_live_r) begin
            vipt_rp2_lflt_r <= seg_limit_fault_any;
            vipt_rp2_lss_r <= seg_stack_fault;
        end

        if (vipt_load_wb_valid_r)
            vipt_load_overlap_r <= 1'b0;
        if (i_issue && d2_plain_load_overlap_ready)
            vipt_load_overlap_r <= 1'b1;

        // The miss's payload and translation are consumed only with a slow
        // request; captured whenever a token resolves (no slow request is
        // pending then) so the fault cone does not reach their enables.
        if (vipt_load_ex_r.valid && !vipt_load_slow_busy) begin
            vipt_load_slow_r.linear_addr <= vipt_ex_lin;         // (isslin)
            vipt_load_slow_r.restart_eip <= vipt_load_ex_r.restart_eip;
            vipt_load_slow_r.dst <= vipt_load_ex_r.dst;
            vipt_load_slow_r.dst_onehot <= vipt_load_ex_r.dst_onehot;
            vipt_load_slow_r.mem_size <= vipt_load_ex_r.mem_size;
            vipt_load_slow_r.lane <= vipt_load_ex_r.lane;
            vipt_load_slow_r.write_size <= vipt_load_ex_r.write_size;
            vipt_load_slow_r.result_kind <= vipt_load_ex_r.result_kind;
            vipt_load_slow_r.is_alu <= vipt_load_ex_r.is_alu;
            vipt_load_slow_r.alu_op <= vipt_load_ex_r.alu_op;
            vipt_load_slow_r.noreg <= vipt_load_ex_r.noreg;      // P2i Lab (cmpd)
            vipt_load_slow_r.is_x87 <= vipt_load_ex_r.is_x87;    // P2i Lab (dl)
            vipt_load_slow_r.rev <= vipt_load_ex_r.rev;
            vipt_load_slow_r.use_imm <= vipt_load_ex_r.use_imm;
            vipt_load_slow_r.restore_esp <= vipt_load_ex_r.restore_esp;
            vipt_load_slow_r.esp_restore <= vipt_load_ex_r.esp_restore;
            vipt_load_slow_r.is_ret <= vipt_load_ex_r.is_ret;
            vipt_load_slow_r.ret_esp <= vipt_load_ex_r.ret_esp;
        end
        if (vipt_load_ex_r.valid) begin
            vipt_slow_phys_ok_r <= vipt_load_ex_probed_r && vipt_load_ex_fits &&
                                   vipt_translation_ok && !vipt_tlb_is_vga_mem &&
                                   !seg_gp_fault;
            // synthesis translate_off
            p2i_op_ex <= vipt_resolve_phys;    // (onephys)
            // synthesis translate_on
        end

        // The EX slot normally advances or empties every cycle.
        vipt_load_ex_r.valid <= 1'b0;
        vipt_load_ex_probed_q <= 1'b0;
        vipt_load_ex_pshare_r <= vipt_load_ex_pshare_r && (pshare_break_da_sim == 4'd2);         // P2i Lab (pshare): set below with a D2 issue only
        // synthesis translate_off
        p2i_ex_probed_old <= 1'b0;
        // synthesis translate_on
        // P2i Lab (spref, timing only, 2026-12-20): set with a D2 issue, whatever place its token goes to: in the replay slot and in the
        // second place nobody asks this mark of the token in EX. The choice of the place waits for the L1's hit and for the faults
        // (a division's overflow). Not over a token that probes again in EX. Check "P2I SPREF" (below, with P2I PAYFREE).
        vipt_ex_spre_r <= vipt_issue_load && (!ex_reprobe || spref_break_sim) &&
                          prbq_ok && ((d2_vipt_older_store && st_take_nf && !dcache_fill_wr_open) || spre_c1_r);     // P2i Lab (spre, spre2; prbq; sthold)

        if (vipt_replay_try && dcache_vipt_probe_direct_accepted) begin
            vipt_load_ex_r.valid <= 1'b1;          // (payfree)
            vipt_load_ex_probed_q <= 1'b1;
            // synthesis translate_off
            p2i_ex_probed_old <= 1'b1;
            // synthesis translate_on
            vipt_load_replay_r.valid <= 1'b0;
            vipt_ex_lflt_r <= vipt_rp_lflt_r;      // P2i Lab (dlim2)
            vipt_ex_lss_r <= vipt_rp_lss_r;
            // P2i Lab (spre3): the second place's token moves up to the slot, with its check
            // (+p2i_spre_break=6, simulation only, a broken version for the check: without it)
            if (vipt_load_replay2_r.valid) begin
                vipt_load_replay_r.valid <= 1'b1;
                vipt_rp_up_r <= 1'b1;              // (payfree: its fields in the next clock)
                vipt_rp_lflt_r <= vipt_rp2_lflt_r && (spre_break_da_sim != 4'd6);
                vipt_rp_lss_r <= vipt_rp2_lss_r;
                vipt_load_replay2_r.valid <= 1'b0;
            end
        end

        // P2i Lab: a token past its segment's limit is dropped (vipt_ex_limit_fault)
        if (vipt_load_ex_r.valid && !vipt_ex_limit_fault) begin
            if (!vipt_load_ex_probed_r) begin
                // P2i Lab (dlim2): the token passed its limit check in this, its first, cycle
                if (ex_reprobe && dcache_vipt_probe_direct_accepted) begin
                    vipt_load_ex_r.valid <= 1'b1;
                    vipt_load_ex_probed_q <= 1'b1;
                    // synthesis translate_off
                    p2i_ex_probed_old <= 1'b1;
                    // synthesis translate_on
                    vipt_ex_lflt_r <= 1'b0;
                end else begin
                    vipt_load_replay_r.valid <= 1'b1;      // (payfree)
                    vipt_rp_lflt_r <= 1'b0;
                end
            end else if (vipt_ex_xa_hit && !wb_fault) begin
                // P2i Lab (xload): phase A, the first dword hit. The token stays in EX unprobed
                // (ex_reprobe, or the replay slot, probes its next dword); it passed its limit check.
                vipt_load_ex_r.valid <= 1'b1;
                vipt_ex_lflt_r <= 1'b0;
                vipt_ex_xb_r <= 1'b1;
                // synthesis translate_off
                vipt_xa_r <= dcache_vipt_resolve_data;
                // synthesis translate_on
            end else if (vipt_load_ex_hit && vipt_ex_xb_r && !wb_fault) begin
                // P2i Lab (xload): phase B, the next dword hit; the write-back is set from both in
                // the next cycle (vipt_xm_r below), from vipt_load_slow_r captured above
                vipt_ex_xb_r <= 1'b0;
                // synthesis translate_off
                vipt_xbd_r <= dcache_vipt_resolve_data;
                // synthesis translate_on
                vipt_xm_r <= 1'b1;
            end else if (vipt_load_ex_hit && !wb_fault) begin  // P2i Lab: = !any_fault here
                vipt_load_wb_valid_r <= 1'b1;
            end else if (!wb_fault) begin  // P2i Lab: any_fault clears both below
                vipt_ex_xb_r <= 1'b0;              // P2i Lab (xload): a second dword's miss
                if (dcache_vipt_fill_start && !ucrd_valid_r) begin
                    vipt_load_fill_wait_r <= 1'b1;
                    if (capreg_break_sim == 3'd7) vipt_load_slow_req_r <= 1'b1;          // (capreg)
                end else if (spre_miss_replay) begin
                    // P2i Lab (spre): a miss resolved in S_SPRE probes again from the replay slot
                    // (it passed its limit check here, as an unprobed token above)
                    vipt_load_replay_r.valid <= 1'b1;      // (payfree)
                    vipt_rp_lflt_r <= 1'b0;
                    // synthesis translate_off
                    if (fill_miss_replay && (fillrp_break_sim == 4'd1) && vipt_issue_load)
                        vipt_rp_up_r <= 1'b1;
                    // synthesis translate_on
                end else
                    vipt_load_slow_req_r <= 1'b1;
            end
        end

        if (vipt_issue_load) begin
            // (payfree: the fields of the three tokens are loaded at the top of this block)
            if (spre_r2_take) begin
                // P2i Lab (spre3): the older token takes the replay slot above (spre_miss_replay);
                // this one waits behind it in the second place
                vipt_load_replay2_r.valid <= !(fill_miss_replay && (fillrp_break_sim == 4'd2));
                vipt_rp2_live_r <= !(fill_miss_replay && (fillrp_break_sim == 4'd2));
            end else if (vipt_load_ex_r.valid && !vipt_load_ex_hit && !capreg_brk6) begin
                vipt_load_replay_r.valid <= 1'b1;
                vipt_rp_live_r <= 1'b1;            // P2i Lab (dlim2)
                vipt_rp_up_r <= (payfree_break_sim != 2'd2);
            end else begin
                vipt_load_ex_r.valid <= 1'b1;
                vipt_ex_live_r <= 1'b1;            // P2i Lab (dlim2)
                // P2i Lab (pshare): the direct arm now, the sharing arm's address-free part beside it
                vipt_load_ex_probed_q <= prbq_ok;                   // P2i Lab (spre; prbq: not if the store goes to paging)
                vipt_load_ex_pshare_r <= dcache_vipt_probe_share_cand && !vipt_issue_store_slow;
                // synthesis translate_off
                p2i_ex_probed_old <= dcache_vipt_probe_accepted && !vipt_issue_store_slow;
                // synthesis translate_on
            end
        end

        // Each requester owns only the acceptance of the request it submitted.
        if (vipt_slow_submit && mem_accepted) begin
            vipt_load_slow_req_r <= 1'b0;
            vipt_load_slow_wait_r <= 1'b1;
        end
        // A fill started from the probe returns its missing dword raw, as a hit does. P2i Lab (xload): a crossing load's two dwords are
        // merged as a fill's dword is written back. Paging assembles crossing reads in OPR_R: its reads end when its ownership drops,
        // not with the first fragment. (wbone: the three ends of a load that left EX set the same token.)
        if (vipt_load_fill_done) vipt_load_fill_wait_r <= 1'b0;
        if (vipt_xm_r) vipt_xm_r <= 1'b0;
        if (vipt_load_slow_wait_r && !mem_servicing) vipt_load_slow_wait_r <= 1'b0;
        if (wbo_slow) begin
            vipt_load_wb_valid_r <= 1'b1;
        end

        if (q_flush || any_fault || interrupt_entry) begin
            vipt_load_ex_r.valid <= 1'b0;
            vipt_load_replay_r.valid <= 1'b0;
            vipt_load_replay2_r.valid <= 1'b0;     // P2i Lab (spre3)
            vipt_rp_up_r <= 1'b0;                  // P2i Lab (payfree)
            vipt_seg_fault_r <= 1'b0;
            vipt_sf_r <= 1'b0;                     // P2i Lab (ldlim)
            vipt_load_slow_req_r <= 1'b0;
            vipt_load_slow_wait_r <= 1'b0;
            vipt_load_fill_wait_r <= 1'b0;
            vipt_load_ex_probed_q <= 1'b0;         // (its sharing arm: flfree)
            // synthesis translate_off
            p2i_ex_probed_old <= 1'b0;
            // synthesis translate_on
            vipt_load_overlap_r <= 1'b0;
            vipt_ex_xb_r <= 1'b0;                  // P2i Lab (xload)
            vipt_xm_r <= 1'b0;
        end
        // P2i Lab: the write-back token (valid and forwarding mask) is cleared without the segment
        // #GP. It is set only in a cycle with vipt_load_ex_r.valid, vipt_load_fill_wait_r,
        // vipt_load_slow_wait_r or vipt_xm_r (xload), each of which holds the segment check off
        // (seg_gp_fault = 0, so any_fault = wb_fault), and it is 0 by default in every other cycle.
        if (q_flush || wb_fault || interrupt_entry) begin
            vipt_load_wb_valid_r <= 1'b0;
        end
    end
end

// P2i Lab (limlast, timing only, both cores, 2026-12-25; z486.sv): A LOAD'S FORWARDING MARKS, THE LIMIT CHECK LAST. The marks (the register that the write-back's data replace, vipt_load_wb_fwd_*) were
// set and cleared beside vipt_load_wb_valid_r, behind its whole decision. They have their own gates: the slow path's end (wbo_slow), or the token in EX hits and ends (not a crossing load's second
// dword; a first one never counts as a hit here) and is not past its limit: by the check kept from its first clock (fwl_ex), or by the one of this clock (fwl_lm).
logic [3:0] limlast_break_sim = 4'd0;       // (z486.sv)
// synthesis translate_off
initial if (!$value$plusargs("p2i_limlast_break=%d", limlast_break_sim)) limlast_break_sim = 4'd0;
// synthesis translate_on
wire                 fwl_own = !vipt_load_ex_r.is_ret && !vipt_load_ex_r.restore_esp;                    // the token has a check (vipt_ex_limit_fault)
`Z486_KEEP_NODE wire fwl_ck  = fwl_own && vipt_ex_live_r && seg_lim_on && (limlast_break_sim != 4'd1);
`Z486_KEEP_NODE wire fwl_lm  = fwl_ck && (|seg_lim_f);
`Z486_KEEP_NODE wire fwl_ex  = vipt_load_ex_hit && !vipt_ex_xb_r && !(fwl_own && !vipt_ex_live_r && vipt_ex_lflt_r);
always_ff @(posedge clk)
    if (!reset_n || q_flush || (wb_fault && (limlast_break_sim != 4'd2)) || interrupt_entry) begin
        vipt_load_wb_fwd_mask_r <= 8'd0;
        {vipt_load_wb_fwd_v_r, wb_fwd_vc_k} <= 4'd0;
    end else begin
        vipt_load_wb_fwd_mask_r <= {8{wbo_slow || (fwl_ex && !fwl_lm)}} & wbo_fm;
        {vipt_load_wb_fwd_v_r, wb_fwd_vc_k} <= {4{(wbo_slow || (fwl_ex && !fwl_lm)) && wbo_fv}};
    end
// synthesis translate_off
logic [8:0] p2i_fwl_r = 9'd0;                                                    // the marks as they stood beside vipt_load_wb_valid_r
longint     p2i_fwl_n [0:2] = '{default: 0};
always @(posedge clk) begin
    p2i_fwl_r <= {wbo_fv, wbo_fm};
    if (reset_n) begin
        if ({vipt_load_wb_fwd_v_r, wb_fwd_vc_k, vipt_load_wb_fwd_mask_r} !== ({12{vipt_load_wb_valid_r}} & {{4{p2i_fwl_r[8]}}, p2i_fwl_r[7:0]}))
            $fatal(1, "P2I LIMLAST MISMATCH: a load's write-back %b, its marks %b %b %02x, before %b %02x", vipt_load_wb_valid_r, vipt_load_wb_fwd_v_r, wb_fwd_vc_k, vipt_load_wb_fwd_mask_r,
                   vipt_load_wb_valid_r && p2i_fwl_r[8], {8{vipt_load_wb_valid_r}} & p2i_fwl_r[7:0]);
        if (fwl_ex && fwl_ck && !fwl_lm)                                          p2i_fwl_n[0] <= p2i_fwl_n[0] + 1;
        if (fwl_ex && fwl_lm)                                                     p2i_fwl_n[1] <= p2i_fwl_n[1] + 1;
        if (vipt_load_ex_hit && fwl_own && !vipt_ex_live_r && vipt_ex_lflt_r)     p2i_fwl_n[2] <= p2i_fwl_n[2] + 1;
    end
end
final $display("[data_access] limlast coverage: loads that hit in the clock of their limit check %0d, past the limit %0d; past it by a check kept from an earlier clock %0d", p2i_fwl_n[0],
               p2i_fwl_n[1], p2i_fwl_n[2]);
// synthesis translate_on

// synthesis translate_off
// P2I SPREF: the mark as the former statements set it, compared whenever a token is in EX
logic   p2i_spref_ref;
longint p2i_spref_n = 0;
always @(posedge clk) begin
    p2i_spref_ref <= reset_n && vipt_issue_load && !spre_r2_take && !(vipt_load_ex_r.valid && !vipt_load_ex_hit) &&
                     (spre_go_da || (spre_c1_r && dcache_vipt_probe_direct_accepted));
    if (reset_n && vipt_load_ex_r.valid) begin
        if (p2i_spref_ref !== vipt_ex_spre_r)
            $fatal(1, "P2I SPREF MISMATCH: the token in EX resolved in S_SPRE %b, before %b", vipt_ex_spre_r, p2i_spref_ref);
        if (vipt_ex_spre_r) p2i_spref_n <= p2i_spref_n + 1;
    end
end
final $display("[data_access] spref coverage: tokens resolved in S_SPRE %0d", p2i_spref_n);
// P2i Lab (payfree): "P2I PAYFREE MISMATCH": the tokens as the former statements loaded them, with the decisions
function automatic hardwired_load_token_t p2i_tok1(input hardwired_load_token_t t);
    p2i_tok1 = t;
    p2i_tok1.valid = 1'b1;
endfunction
hardwired_load_token_t p2i_tk_ex, p2i_tk_rp, p2i_tk_rp2;
hardwired_load_token_t p2i_ex_w, p2i_rp2_w;                                      // (isslin: with their whole addresses)
always_comb begin
    p2i_ex_w = vipt_load_ex_r;
    p2i_ex_w.linear_addr = vipt_ex_lin;
    p2i_rp2_w = vipt_load_replay2_r;
    p2i_rp2_w.linear_addr = vipt_rp2_lin;
end
int p2i_up_n = 0, p2i_up2_n = 0, p2i_tkrp_n = 0;
always @(posedge clk) begin
    if (!reset_n) begin
        p2i_tk_ex <= '0; p2i_tk_rp <= '0; p2i_tk_rp2 <= '0;
    end else begin
        if (vipt_load_ex_r.valid && (p2i_tok1(p2i_ex_w) !== p2i_tok1(p2i_tk_ex)))
            $fatal(1, "P2I PAYFREE MISMATCH: the EX token %h, before %h", p2i_ex_w, p2i_tk_ex);
        if (vipt_load_replay_r.valid && (p2i_tok1(vipt_rp_up_r ? p2i_rp2_w : vipt_load_replay_r) !== p2i_tok1(p2i_tk_rp)))
            $fatal(1, "P2I PAYFREE MISMATCH: the replay token %h (up %b), before %h", vipt_load_replay_r, vipt_rp_up_r, p2i_tk_rp);
        if (vipt_load_replay2_r.valid && (p2i_tok1(p2i_rp2_w) !== p2i_tok1(p2i_tk_rp2)))
            $fatal(1, "P2I PAYFREE MISMATCH: the second place's token %h, before %h", p2i_rp2_w, p2i_tk_rp2);
        if (vipt_rp_up_r && (vipt_replay_try || !vipt_load_replay_r.valid || vipt_load_replay2_r.valid))
            $fatal(1, "P2I PAYFREE MISMATCH: the replay slot waits for its fields with a try %b, its token %b, the second place's %b",
                   vipt_replay_try, vipt_load_replay_r.valid, vipt_load_replay2_r.valid);
        if (vipt_replay_try && dcache_vipt_probe_direct_accepted) begin
            p2i_tk_ex <= p2i_tk_rp;
            if (vipt_load_replay2_r.valid) begin
                p2i_tk_rp <= p2i_tk_rp2;
                p2i_up2_n <= p2i_up2_n + 1;
            end
        end
        if (vipt_load_ex_r.valid && !vipt_ex_limit_fault) begin
            if (!vipt_load_ex_probed_r) begin
                if (!(ex_reprobe && dcache_vipt_probe_direct_accepted)) begin
                    p2i_tk_rp <= p2i_tk_ex;
                    p2i_tkrp_n <= p2i_tkrp_n + 1;
                end
            end else if (!(vipt_ex_xa_hit && !wb_fault) && spre_ex_replays) begin
                p2i_tk_rp <= p2i_tk_ex;
                p2i_tkrp_n <= p2i_tkrp_n + 1;
            end
        end
        if (vipt_issue_load) begin
            if (spre_r2_take) p2i_tk_rp2 <= d2_tok;
            else if (vipt_load_ex_r.valid && !vipt_load_ex_hit && !capreg_brk6) begin
                p2i_tk_rp <= d2_tok;
                p2i_up_n <= p2i_up_n + 1;
            end else p2i_tk_ex <= d2_tok;
        end
    end
end
final $display("[data_access] payfree coverage: replay tokens from EX %0d, from D2 %0d, from the second place %0d",
               p2i_tkrp_n, p2i_up_n, p2i_up2_n);
// synthesis translate_on

// synthesis translate_off
// P2i Lab (fillrp) coverage: misses during a fill tried again, of them with a younger load beside,
// misses during a fill that took paging's path all the same
longint p2i_frp_n = 0, p2i_frp_r2_n = 0, p2i_frp_slow_n = 0;
always @(posedge clk)
    if (reset_n && vipt_load_ex_r.valid && vipt_load_ex_probed_r && !vipt_ex_limit_fault && !vipt_load_ex_hit &&
        !wb_fault && dcache_vipt_miss_retry && !dcache_vipt_fill_start) begin      // (fillnext: it started)
        if (fill_miss_replay) p2i_frp_n <= p2i_frp_n + 1;
        else p2i_frp_slow_n <= p2i_frp_slow_n + 1;
        if (fill_miss_replay && vipt_issue_load) p2i_frp_r2_n <= p2i_frp_r2_n + 1;
    end
final $display("[data_access] fillrp coverage: misses during a fill tried again %0d (a younger load beside %0d), by paging's path %0d",
               p2i_frp_n, p2i_frp_r2_n, p2i_frp_slow_n);
// P2i Lab (spre): a miss resolving in S_SPRE takes the replay slot: it is empty then; it may not
// come with a fill started from the probe either (S_SPRE is not S_IDLE), nor with an RMW issue.
// spre2: in the first S_SPRE cycle (spre_c1_r) the L1 may take a D2 load's probe (spre3: that
// load then waits in the second replay place behind a miss); in the second, no D2 load issues and
// the L1 takes no probe. (spopen: every S_SPRE cycle is like the first one.)
always @(posedge clk)
    if (reset_n && vipt_load_ex_r.valid && vipt_load_ex_probed_r && vipt_ex_spre_r &&
        ((!vipt_load_ex_hit && vipt_load_replay_r.valid) || (vipt_issue_load && !spre_c1_r) ||
         vipt_issue_rmw || dcache_vipt_fill_start || (dcache_vipt_probe_ready && !spre_c1_r)))
        $fatal(1, "P2I SPRE: a token resolving in S_SPRE with replay %0d issue %0d/%0d fill %0d probe-ready %0d",
               vipt_load_replay_r.valid, vipt_issue_load, vipt_issue_rmw, dcache_vipt_fill_start,
               dcache_vipt_probe_ready);
// P2i Lab (spre3): the second replay place holds a token only behind one in the replay slot; it
// takes one only with the slot taken on the same edge (both empty before); in its token's first
// cycle (the limit check's) nothing replays and EX is empty; its token moves up only after that.
always @(posedge clk)
    if (reset_n) begin
        if (vipt_load_replay2_r.valid && !vipt_load_replay_r.valid)
            $fatal(1, "P2I SPRE3: a token in the second replay place with the slot empty");
        if (spre_r2_take && (vipt_load_replay2_r.valid || vipt_load_replay_r.valid ||
                             !(spre_c1_r || fill_miss_replay)))        // (P2i Lab, fillrp)
            $fatal(1, "P2I SPRE3: second place taken with place %0d slot %0d first S_SPRE cycle %0d",
                   vipt_load_replay2_r.valid, vipt_load_replay_r.valid, spre_c1_r);
        if (vipt_rp2_live_r && (vipt_replay_try || vipt_load_ex_r.valid || !vipt_load_replay2_r.valid))
            $fatal(1, "P2I SPRE3: the second place's first cycle has replay try %0d, EX token %0d, token %0d",
                   vipt_replay_try, vipt_load_ex_r.valid, vipt_load_replay2_r.valid);
    end
always_ff @(posedge clk) begin
    if (reset_n && ex_reprobe && (vipt_issue_load || vipt_issue_rmw))
        $fatal(1, "D2 issue probe beside an EX re-probe");
    if (reset_n && i_issue && d2_vipt_load && !dcache_vipt_probe_ready)
        $fatal(1, "VIPT load issued without an accepted D2 preread");
    if (reset_n && vipt_issue_load && vipt_load_ex_r.valid &&
        !vipt_load_ex_hit && vipt_load_replay_r.valid)
        $fatal(1, "VIPT replay token overflow");
    // P2i Lab (dlim2): a token's limit check is the one made in the cycle after its issue: a token
    // issued into the replay slot is alone there in that cycle (the older token's miss holds the
    // slow path, so it cannot replay yet, and the EX slot is empty), and an EX token that has not
    // probed is in that cycle ("P2I DLIM2")
    if (reset_n && vipt_rp_live_r && vipt_load_replay_r.valid &&
        (vipt_replay_try || vipt_load_ex_r.valid))
        $fatal(1, "P2I DLIM2: a replay token's first cycle has replay try %0d, EX token %0d",
               vipt_replay_try, vipt_load_ex_r.valid);
    // P2i Lab (xload): but a crossing load's, kept in EX after its first dword hit (vipt_ex_xb_r)
    if (reset_n && vipt_load_ex_r.valid && !vipt_load_ex_probed_r && !vipt_ex_live_r &&
        !vipt_ex_xb_r)
        $fatal(1, "P2I DLIM2: an unprobed EX token past the cycle after its issue");
    if (reset_n && vipt_load_wb_valid_r &&
        (vipt_load_wb_dst_onehot_r !== ((vipt_load_wb_imm_r || (vipt_load_wb_noreg_r && !vipt_load_wb_is_alu_r)) ? 8'h00   // P2i Lab (cmpd, dl)
                                                           : (8'h01 << vipt_load_wb_norm_dst))))
        $fatal(1, "VIPT WB destination mask mismatch");
end
// synthesis translate_on

// synthesis translate_off
// P2i Lab: check of the load write-back token and of the EX hit without the segment-fault cone
// ("P2I WBTOK MISMATCH"), every edge with reset_n high from the first reset on:
// (1) whenever vipt_load_ex_r.valid, vipt_load_fill_wait_r, vipt_load_slow_wait_r or vipt_xm_r is
//     set, seg_gp_fault is 0 and any_fault equals wb_fault (the invariant the change rests on), and
//     wb_fault implies any_fault in every cycle;
// (2) vipt_load_ex_hit equals the old expression (!seg_gp_fault, dcache_vipt_resolve_hit), and
//     dcache_vipt_resolve_hit equals dcache_vipt_resolve_valid && dcache_vipt_hit_core;
// (3) {vipt_load_wb_valid_r, vipt_load_wb_fwd_mask_r} equal reference registers driven by the
//     old statements only (0 by default; set at the old EX hit with !any_fault, at the fill's
//     dword and at the slow load's end, and (xload) at a crossing load's merge cycle, its second
//     dword's EX hit setting nothing; cleared by q_flush || any_fault || interrupt_entry);
//     their next value does not depend on their own state;
// (4) the WB payload equals the old next-state function evaluated on its real current value
//     (hold, then the four set sites): a one-step check, whenever the token is valid (wbone), a RET's target with a RET.
// The references are reset with the token, so writes made elsewhere by a testbench and values
// before a register's first load do not matter.
wire p2i_wbtok_hit_old = vipt_load_ex_r.valid && vipt_load_ex_probed_r &&
                         vipt_load_ex_contained && vipt_translation_ok &&
                         !vipt_tlb_is_vga_mem && !seg_gp_fault && dcache_vipt_resolve_hit;
// P2i Lab (dlim): a token dropped past its segment's limit sets no write-back token
// P2i Lab (xload): nor a crossing load's second dword (its write-back is set in the merge cycle)
wire p2i_wbtok_ex_set_old = p2i_wbtok_hit_old && !any_fault && !vipt_ex_limit_fault && !vipt_sf_r &&   // the old line 544 (ldlim)
                            !vipt_ex_xb_r;
wire p2i_wbtok_slow_set = vipt_load_slow_wait_r && !mem_servicing;
logic        p2i_wbtok_on = 1'b0;
logic        p2i_wbv_ref = 1'b0;
logic  [7:0] p2i_wbm_ref = 8'd0;
logic [31:0] p2i_wbd_ref = 32'd0;
logic        p2i_wbr_ref = 1'b0;
logic [31:0] p2i_wbt_ref = 32'd0;
logic  [2:0] p2i_wbdst_ref = 3'd0;
logic  [7:0] p2i_wbo_ref = 8'd0;
logic  [1:0] p2i_wbs_ref = 2'd2;
logic        p2i_wba_ref = 1'b0;
logic  [4:0] p2i_wbop_ref = 5'd0;
always @(posedge clk) begin
    if (!reset_n) begin
        p2i_wbtok_on <= 1'b1;
        p2i_wbv_ref <= 1'b0;
        p2i_wbm_ref <= 8'd0;
        p2i_wbd_ref <= 32'd0;
        p2i_wbr_ref <= 1'b0;
        p2i_wbt_ref <= 32'd0;
        p2i_wbdst_ref <= 3'd0;
        p2i_wbo_ref <= 8'd0;
        p2i_wbs_ref <= 2'd2;
        p2i_wba_ref <= 1'b0;
        p2i_wbop_ref <= 5'd0;
    end else begin
        p2i_wbv_ref <= 1'b0;
        p2i_wbm_ref <= 8'd0;
        p2i_wbd_ref <= vipt_load_wb_data_r;
        p2i_wbr_ref <= vipt_load_wb_ret_r;
        p2i_wbt_ref <= vipt_load_wb_target_r;
        p2i_wbdst_ref <= vipt_load_wb_dst_r;
        p2i_wbo_ref <= vipt_load_wb_dst_onehot_r;
        p2i_wbs_ref <= vipt_load_wb_size_r;
        p2i_wba_ref <= vipt_load_wb_is_alu_r;
        p2i_wbop_ref <= vipt_load_wb_alu_op_r;
        if (p2i_wbtok_ex_set_old) begin
            p2i_wbv_ref <= 1'b1;
            p2i_wbd_ref <= vipt_load_ex_r.is_ret ? vipt_load_ex_r.ret_esp
                         : format_hardwired_load(
                dcache_vipt_resolve_data, vipt_load_ex_r.lane,
                vipt_load_ex_r.mem_size, vipt_load_ex_r.result_kind);
            p2i_wbr_ref <= vipt_load_ex_r.is_ret;
            p2i_wbt_ref <= format_hardwired_load(
                dcache_vipt_resolve_data, vipt_load_ex_r.lane,
                vipt_load_ex_r.mem_size, LOAD_RESULT_COPY);
            p2i_wbdst_ref <= vipt_load_ex_r.dst;
            p2i_wbo_ref <= vipt_load_ex_r.dst_onehot;
            p2i_wbm_ref <= vipt_load_ex_r.is_alu ? 8'd0 : vipt_load_ex_r.dst_onehot;
            p2i_wbs_ref <= vipt_load_ex_r.write_size;
            p2i_wba_ref <= vipt_load_ex_r.is_alu;
            p2i_wbop_ref <= vipt_load_ex_r.alu_op;
        end
        if (vipt_load_fill_done) begin
            p2i_wbv_ref <= 1'b1;
            p2i_wbd_ref <= format_hardwired_load(
                dcache_vipt_fill_resp_data, vipt_load_slow_r.lane,
                vipt_load_slow_r.mem_size, vipt_load_slow_r.result_kind);
            p2i_wbr_ref <= 1'b0;
            p2i_wbt_ref <= dcache_vipt_fill_resp_data;
            p2i_wbdst_ref <= vipt_load_slow_r.dst;
            p2i_wbo_ref <= vipt_load_slow_r.dst_onehot;
            p2i_wbm_ref <= vipt_load_slow_r.is_alu ? 8'd0 : vipt_load_slow_r.dst_onehot;
            p2i_wbs_ref <= vipt_load_slow_r.write_size;
            p2i_wba_ref <= vipt_load_slow_r.is_alu;
            p2i_wbop_ref <= vipt_load_slow_r.alu_op;
        end
        // P2i Lab (xload): the merge cycle. The merged value (vipt_xm_data) is the program's check
        // (p2i_xload, which +p2i_xload_break=1 fails), not this one's.
        if (vipt_xm_r) begin
            p2i_wbv_ref <= 1'b1;
            p2i_wbd_ref <= format_hardwired_load(vipt_xm_data, 2'd0,
                vipt_load_slow_r.mem_size, vipt_load_slow_r.result_kind);
            p2i_wbr_ref <= 1'b0;
            p2i_wbt_ref <= vipt_xm_data;
            p2i_wbdst_ref <= vipt_load_slow_r.dst;
            p2i_wbo_ref <= vipt_load_slow_r.dst_onehot;
            p2i_wbm_ref <= vipt_load_slow_r.is_alu ? 8'd0 : vipt_load_slow_r.dst_onehot;
            p2i_wbs_ref <= vipt_load_slow_r.write_size;
            p2i_wba_ref <= vipt_load_slow_r.is_alu;
            p2i_wbop_ref <= vipt_load_slow_r.alu_op;
        end
        if (p2i_wbtok_slow_set) begin
            p2i_wbv_ref <= 1'b1;
            p2i_wbd_ref <= vipt_load_slow_r.is_ret ? vipt_load_slow_r.ret_esp
                         : format_hardwired_load(
                OPR_R, 2'd0, vipt_load_slow_r.mem_size,
                vipt_load_slow_r.result_kind);
            p2i_wbr_ref <= vipt_load_slow_r.is_ret;
            p2i_wbt_ref <= format_hardwired_load(
                OPR_R, 2'd0, vipt_load_slow_r.mem_size, LOAD_RESULT_COPY);
            p2i_wbdst_ref <= vipt_load_slow_r.dst;
            p2i_wbo_ref <= vipt_load_slow_r.dst_onehot;
            p2i_wbm_ref <= vipt_load_slow_r.is_alu ? 8'd0 : vipt_load_slow_r.dst_onehot;
            p2i_wbs_ref <= vipt_load_slow_r.write_size;
            p2i_wba_ref <= vipt_load_slow_r.is_alu;
            p2i_wbop_ref <= vipt_load_slow_r.alu_op;
        end
        if (q_flush || any_fault || interrupt_entry || vipt_sf_r) begin
            p2i_wbv_ref <= 1'b0;
            p2i_wbm_ref <= 8'd0;
        end
    end
end
always @(posedge clk) begin
    if (reset_n && p2i_wbtok_on) begin
        if ((vipt_load_ex_r.valid || vipt_load_fill_wait_r || vipt_load_slow_wait_r || vipt_xm_r) &&
            (seg_gp_fault || ((any_fault !== (wb_fault || p2i_div_ovf)) && !vipt_sf_r)))                   // (ldlim)
            $fatal(1, "P2I WBTOK MISMATCH: implication: ex %0d fill_wait %0d slow_wait %0d xm %0d seg_gp_fault %0d any_fault %0d wb_fault %0d",
                   vipt_load_ex_r.valid, vipt_load_fill_wait_r, vipt_load_slow_wait_r, vipt_xm_r,
                   seg_gp_fault, any_fault, wb_fault);
        if (wb_fault && !any_fault && !vipt_sf_r)
            $fatal(1, "P2I WBTOK MISMATCH: wb_fault without any_fault");
        if (vipt_load_ex_hit !== p2i_wbtok_hit_old)
            $fatal(1, "P2I WBTOK MISMATCH: EX hit %0d old %0d (probed %0d contained %0d translation %0d vga %0d seg_gp_fault %0d hit core %0d resolve hit %0d)",
                   vipt_load_ex_hit, p2i_wbtok_hit_old, vipt_load_ex_probed_r,
                   vipt_load_ex_contained, vipt_translation_ok, vipt_tlb_is_vga_mem,
                   seg_gp_fault, dcache_vipt_hit_core, dcache_vipt_resolve_hit);
        if (dcache_vipt_resolve_hit !== (dcache_vipt_resolve_valid && dcache_vipt_hit_core))
            $fatal(1, "P2I WBTOK MISMATCH: resolve hit %0d, resolve_valid %0d hit core %0d",
                   dcache_vipt_resolve_hit, dcache_vipt_resolve_valid, dcache_vipt_hit_core);
        if ({vipt_load_wb_valid_r, vipt_load_wb_fwd_mask_r} !== {p2i_wbv_ref, p2i_wbm_ref})
            $fatal(1, "P2I WBTOK MISMATCH: token valid %0d mask %02x, old %0d %02x",
                   vipt_load_wb_valid_r, vipt_load_wb_fwd_mask_r, p2i_wbv_ref, p2i_wbm_ref);
        if (p2i_wbv_ref &&
            ({vipt_load_wb_data_r, vipt_load_wb_ret_r, p2i_wbr_ref ? vipt_load_wb_target_r : p2i_wbt_ref, vipt_load_wb_dst_r,
              vipt_load_wb_dst_onehot_r, vipt_load_wb_size_r, vipt_load_wb_is_alu_r,
              vipt_load_wb_alu_op_r} !==
             {p2i_wbd_ref, p2i_wbr_ref, p2i_wbt_ref, p2i_wbdst_ref, p2i_wbo_ref, p2i_wbs_ref,
              p2i_wba_ref, p2i_wbop_ref}))
            $fatal(1, "P2I WBTOK MISMATCH: WB payload data %08x ret %0d target %08x dst %0d onehot %02x size %0d alu %0d op %0d, old %08x %0d %08x %0d %02x %0d %0d %0d",
                   vipt_load_wb_data_r, vipt_load_wb_ret_r, vipt_load_wb_target_r,
                   vipt_load_wb_dst_r, vipt_load_wb_dst_onehot_r, vipt_load_wb_size_r,
                   vipt_load_wb_is_alu_r, vipt_load_wb_alu_op_r,
                   p2i_wbd_ref, p2i_wbr_ref, p2i_wbt_ref, p2i_wbdst_ref, p2i_wbo_ref,
                   p2i_wbs_ref, p2i_wba_ref, p2i_wbop_ref);
    end
end
// synthesis translate_on

// RD_FAST finalizes the D2 preread in the overlay entry uStep. A hit commits
// the formatted operand to normal OPR_R and retains only the write-qualified
// physical identity. A reject has no architectural side effect and redirects
// to the untouched original routine.
wire rd_fast_contained =
    (rd_fast_size_r == 2'd0) ||
    ((rd_fast_size_r == 2'd1) && (rd_fast_lane_r != 2'd3)) ||
    ((rd_fast_size_r == 2'd2) && (rd_fast_lane_r == 2'd0));
wire rd_fast_page_write_ok = !vipt_page_enabled ||
    (vipt_tlb_hit && vipt_user_ok && vipt_tlb_dirty &&
     (vipt_tlb_writable || ((pg_cpl != 2'd3) && !CR0[16])));
// P2i Lab (xrmw): a crossing operand hit when both its dwords did (rd_fast_xm_r).
wire rd_fast_hit = rd_fast_valid_r && rd_fast_page_write_ok &&
                   !vipt_tlb_is_vga_mem && !seg_gp_fault &&
                   (rd_fast_x_r ? rd_fast_xm_r
                                : (rd_fast_probed_r && rd_fast_contained && dcache_vipt_hit_core));          // (oprsel)
assign rd_fast_finish = rd_fast_valid_r && i_first && uc_exec;
// synthesis translate_off
// P2I PGSEL: the address in front of the L1's tags is the resolving one in every clock in which a token resolves and its page is known; and nobody takes
// the L1's answer while it is not
longint p2i_pgs_n [0:3] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if (p2i_rq_used && (!vipt_page_enabled || vipt_tlb_hit) && (dcache_vipt_resolve_phys_b !== p2i_rs_old))
        $fatal(1, "P2I PGSEL MISMATCH: the L1 compares its tags with %08x, the resolving address is %08x (paging %b, linear %08x)", dcache_vipt_resolve_phys_b,
               p2i_rs_old, vipt_page_enabled, vipt_tlb_linear_q);
    if (vipt_page_enabled && !vipt_tlb_hit && (dcache_vipt_resolve_valid || vipt_ex_hit_side || vipt_ex_xa_hit || rd_fast_hit || ucrd_hit_raw))
        $fatal(1, "P2I PGSEL MISMATCH: the L1's answer is taken without the page (resolve %b; EX %b, crossing %b; RMW %b; microcode read %b)",
               dcache_vipt_resolve_valid, vipt_ex_hit_side, vipt_ex_xa_hit, rd_fast_hit, ucrd_hit_raw);
    if (p2i_rq_used) p2i_pgs_n[!vipt_page_enabled ? 0 : !vipt_tlb_hit ? 1 : (vipt_tlb_pfn_addr[31:12] == vipt_tlb_linear_q[31:12]) ? 2 : 3] <=
                         p2i_pgs_n[!vipt_page_enabled ? 0 : !vipt_tlb_hit ? 1 : (vipt_tlb_pfn_addr[31:12] == vipt_tlb_linear_q[31:12]) ? 2 : 3] + 1;
end
final $display("[data_access] pgsel coverage: resolves without paging %0d, without a match %0d, in a page at its own address %0d, at another %0d", p2i_pgs_n[0],
               p2i_pgs_n[1], p2i_pgs_n[2], p2i_pgs_n[3]);
// synthesis translate_on
// A microcode read hit writes OPR_R as paging does for a single access: the
// operand shifted down from its byte lane and zero-extended from its size.
// P2i Lab (xucrd): in phase B the operand from the first dword (ucrd_xa_r) and the resolving one
// synthesis translate_off
wire [31:0] ucrd_hit_data = ucrd_xb_r                                 // (xpair: for the checks)
    ? format_hardwired_load(
          (xucrd_break_sim == 4'd1) ? xload_merge(ucrd_xa_r, dcache_vipt_resolve_data, ucrd_linear_r[1:0])
                                    : xload_merge(dcache_vipt_resolve_data, ucrd_xa_r, ucrd_linear_r[1:0]),
          2'b00, ucrd_size_r, LOAD_RESULT_COPY)
    : format_hardwired_load(
          ucrd_fill_wait_r ? dcache_vipt_fill_resp_data : dcache_vipt_resolve_data,
          ucrd_linear_r[1:0], ucrd_size_r, LOAD_RESULT_COPY);
// synthesis translate_on
// The missing dword of a fill arrives like a hit, unless every uop waits.
wire        ucrd_data_now = ucrd_hit || ucrd_fill_done;
// P2i Lab (fmv): behind a write of REP MOVS's short loop, until that write has taken OPR_R.
// +p2i_fmv_break=1 (simulation only, a broken version for the tests): at once.
logic       fmv_break1_sim = 1'b0;
// synthesis translate_off
initial begin
    automatic logic [3:0] n;
    if ($value$plusargs("p2i_fmv_break=%d", n)) fmv_break1_sim = (n == 4'd1);
end
// synthesis translate_on
wire        ucrd_hold_c = !ucrd_x87_r &&                                         // (oprsel: the old value is still wanted)
                          (fmv_wr ? (!fmv_wr_take && !fmv_break1_sim)
                                  : (!uc_bus_or_dly && !i_rni_delay && !(ucrd_fill_wait_r && ucrd_strict_r)));
wire        ucrd_hit_hold = ucrd_data_now && ucrd_hold_c;
wire        ucrd_held_commit = ucrd_held_r &&
    (fmv_wr ? fmv_wr_take : (uc_bus_or_dly || i_rni_delay || !uc_active || (q_flush && hldfl_old_sim) || any_fault_iss || interrupt_entry));
// P2i Lab (hldfl, timing only, 2026-12-20): a flush handed them over too, and a taken branch's flush, behind the flags and the stall, selected
// OPR_R's 32 new bits. A flush ends no instruction: the word that hands the data over (a bus word, a wait, the slot behind the last word) still
// comes, and takes them then, as without a flush. Check "P2I HLDFL" (simulation). +p2i_hldfl_old (simulation only): as before.
logic       hldfl_old_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_hldfl_old")) hldfl_old_sim = 1'b1;
longint     p2i_hfl_n = 0;
logic       p2i_hfl_r = 1'b0;                  // data that the former rule had handed over still wait
always @(posedge clk) begin
    p2i_hfl_r <= reset_n && ucrd_held_r && !ucrd_held_commit && (p2i_hfl_r || q_flush) && !fmv_wr;
    if (reset_n && ucrd_held_r && !ucrd_held_commit && q_flush && !fmv_wr) p2i_hfl_n <= p2i_hfl_n + 1;
end
final $display("[data_access] hldfl coverage: flushes while a read's data wait beside OPR_R %0d", p2i_hfl_n);
// synthesis translate_on
// P2i Lab (divheld, timing only, 2026-12-20): a fault hands over the data of a read that waits beside OPR_R; a divide's overflow (a compare
// of 32 bits, then every way to a fault) stood there too, though a divide starts only once its operand has been taken out of OPR_R.
// Check "P2I DIVHELD" (simulation). +p2i_divheld_break (simulation only, a broken version for it): any divide's first word counts.
// synthesis translate_off
logic       p2i_divheld_brk = 1'b0;
initial if ($test$plusargs("p2i_divheld_break")) p2i_divheld_brk = 1'b1;
longint     p2i_dvh_n = 0;
always @(posedge clk) begin
    if (reset_n && any_fault && !any_fault_iss) p2i_dvh_n <= p2i_dvh_n + 1;
    if (reset_n && any_fault && !any_fault_iss && (ucrd_held_r || p2i_divheld_brk))
        $fatal(1, "P2I DIVHELD: a divide's overflow while a read's data wait beside OPR_R (word %03x)", uc_addr);
end
final $display("[data_access] divheld coverage: divide overflows %0d", p2i_dvh_n);
// synthesis translate_on
wire   fast_opr_real   = (rd_fast_finish && rd_fast_hit) || (ucrd_data_now && !ucrd_hit_hold) ||
                         ucrd_held_commit;
`ifdef P2I_CORE_FAST
// P2i Lab (oprsel, timing only, 2026-12-20): OPR_R, the most frequent end of the core's slow paths: the data cache's compare, or a fault's,
// then this word, which selects OPR_R's 32 new bits. A hit may come in any clock of a read's answer, and whoever still wants the old value
// holds the read back by registers (ucrd_hold_c). So OPR_R takes what comes in each of these clocks, a hit's data or anything: a read
// that missed writes it again before it is used, and one that faulted is never used. For the same reason data held back are not handed
// over by a fault. Checks "P2I OPRSEL" (below), and +p2i_oprsel_junk (simulation only): nonsense in every clock where the former
// rule kept OPR_R; it must change nothing. +p2i_oprsel_break=N (simulation only, broken versions for the tests, with +p2i_oprsel_junk):
// 1, the old value is not held; 2, OPR_R is taken in the clock after the answer too.
logic [1:0] oprsel_break_sim = 2'd0;
logic       oprsel_after = 1'b0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_oprsel_break=%d", oprsel_break_sim)) oprsel_break_sim = 2'd0;
always @(posedge clk) oprsel_after <= (oprsel_break_sim == 2'd2) && (ucrd_valid_r || rd_fast_finish);
// synthesis translate_on
assign fast_opr_commit = rd_fast_finish || ((ucrd_valid_r || ucrd_fill_wait_r) && (!ucrd_hold_c || (oprsel_break_sim == 2'd1))) ||
                         (ucrd_held_r && (fmv_wr ? fmv_wr_take : (uc_bus_or_dly || i_rni_delay || !uc_active || (q_flush && hldfl_old_sim) ||
                                                                  interrupt_entry))) ||               // (hldfl)
                         oprsel_after;
`else
assign fast_opr_commit = fast_opr_real;
`endif
// P2i Lab (xrmw): a crossing operand from its two dwords (registers)
// synthesis translate_off
wire [31:0] rd_fast_xop = format_hardwired_load(                      // (xpair: this and the next, the former word, for the checks)
    (xrmw_break_sim == 4'd3) ? xload_merge(rd_fast_xa_r, rd_fast_xbd_r, rd_fast_lane_r)
                             : xload_merge(rd_fast_xbd_r, rd_fast_xa_r, rd_fast_lane_r),
    2'b00, rd_fast_size_r, LOAD_RESULT_COPY);
wire [31:0] fast_opr_data0 = ucrd_held_r ? ucrd_held_data_r
                     : (ucrd_valid_r || ucrd_fill_wait_r) ? ucrd_hit_data
                     : rd_fast_xm_r ? rd_fast_xop
                     : format_hardwired_load(dcache_vipt_resolve_data, rd_fast_lane_r,
                                             rd_fast_size_r, LOAD_RESULT_COPY);
// synthesis translate_on
`ifdef P2I_CORE_FAST
// synthesis translate_off
logic        oprsel_junk_sim = 1'b0;
logic [31:0] p2i_osj = 32'h6B8B4567;
initial if ($test$plusargs("p2i_oprsel_junk")) oprsel_junk_sim = 1'b1;
always @(posedge clk) p2i_osj <= {p2i_osj[30:0], p2i_osj[31] ^ p2i_osj[21] ^ p2i_osj[1] ^ p2i_osj[0]};
// "P2I OPRSEL": what the former rule wrote is written still, but for data held back when a fault comes
longint p2i_os_miss = 0, p2i_os_flt = 0, p2i_os_hold = 0;
always @(posedge clk) if (reset_n) begin
    if (fast_opr_real && !fast_opr_commit) begin
        p2i_os_hold <= p2i_os_hold + 1;
        if (!(ucrd_held_r && any_fault_iss)) $fatal(1, "P2I OPRSEL: a read's data are not taken (word %03x)", uc_addr);
    end
    if (fast_opr_commit && !fast_opr_real) begin
        if (any_fault_iss) p2i_os_flt <= p2i_os_flt + 1; else p2i_os_miss <= p2i_os_miss + 1;
    end
end
final $display("[data_access] oprsel coverage: OPR_R taken without a hit %0d, in a fault's clock %0d, held data dropped by a fault %0d",
               p2i_os_miss, p2i_os_flt, p2i_os_hold);
// synthesis translate_on
assign fast_opr_data = 32'd0                                          // (xpair) read by the checks only
// synthesis translate_off
                       | (fast_opr_data0 ^ ((oprsel_junk_sim && !fast_opr_real) ? p2i_osj : 32'd0))
// synthesis translate_on
                       ;
`else
assign fast_opr_data = 32'd0
// synthesis translate_off
                       | fast_opr_data0
// synthesis translate_on
                       ;
`endif
// P2i Lab (oprone, timing only, 2026-12-22): OPR_R'S BYTES FROM THE L1 IN TWO GATES. A read hit's dword went through the operand's placing
// (a microcode read and an RMW's, each with its lane and size), the choice between them and OPR_R's own select: four gates behind the
// way select. Whatever the case, the byte of the resolving dword that OPR_R's byte k may take is k + lane: fast_opr_live is that choice,
// on the lane's registers alone; fast_opr_lg says which bytes take it, fast_opr_oth is all the rest (the held word, a fill's dword, the
// first dword of a crossing read, a crossing RMW's word), and paging_unit's last gate joins them. fast_opr_data above is the former word,
// for the check "P2I OPRONE" there. +p2i_oprone_break=N (simulation only, broken versions for it): 1, the other kind of read's lane;
// 2, a crossing read's bytes all from its second dword; 3, the size not applied to the live bytes.
logic [1:0] oprone_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_oprone_break=%d", oprone_break_sim)) oprone_break_sim = 2'd0;
// synthesis translate_on
wire        oo_uc   = ucrd_valid_r || ucrd_fill_wait_r;                               // a microcode read's word, else an RMW's
`Z486_KEEP_NODE wire [1:0] oo_lane = (oo_uc ^ (oprone_break_sim == 2'd1)) ? ucrd_linear_r[1:0] : rd_fast_lane_r;
wire [1:0]  oo_size = oo_uc ? ucrd_size_r : rd_fast_size_r;
wire [3:0]  oo_szm  = (oprone_break_sim == 2'd3) ? 4'b1111 : (oo_size == 2'd0) ? 4'b0001 : (oo_size == 2'd1) ? 4'b0011 : 4'b1111;
wire [3:0]  oo_lo   = 4'b1111 >> oo_lane;                                             // byte k + lane is in the (first) dword
wire        oo_x    = oo_uc && ucrd_xb_r;                                             // the resolving dword is a crossing read's second one
wire        oo_live = !ucrd_held_r && (oo_uc ? (ucrd_xb_r || !ucrd_fill_wait_r) : !rd_fast_xm_r);
wire [3:0]  oo_g    = {4{oo_live}} & oo_szm & (oo_x ? (~oo_lo | {4{oprone_break_sim == 2'd2}}) : oo_lo);
function automatic logic [7:0] oo_byte(input [31:0] w, input [1:0] n);
    oo_byte = n[1] ? (n[0] ? w[31:24] : w[23:16]) : (n[0] ? w[15:8] : w[7:0]);
endfunction
wire [1:0]  oo_n1 = oo_lane + 2'd1;
wire [1:0]  oo_n3 = oo_lane + 2'd3;
assign      fast_opr_live = {oo_byte(dcache_vipt_resolve_data, oo_n3), oo_byte(dcache_vipt_resolve_data, {!oo_lane[1], oo_lane[0]}),
                             oo_byte(dcache_vipt_resolve_data, oo_n1), oo_byte(dcache_vipt_resolve_data, oo_lane)};
// P2i Lab (dinopr, timing only, 2026-12-23): OPR_R'S BYTES FROM A MISSING DWORD IN THE CLOCK IN WHICH THE MEMORY GIVES IT. They came through
// the system's selects, the store queue's bytes, the choice between this dword and a kept one, the operand's placing and the choices of
// fast_opr_oth: nine gates behind the memory chip's register, which stands at the chip's edge: of all paths the one most often among the
// slowest (four compiles of seven). Now, as for dinmem, the memory's own output has one gate that places it (fast_opr_din: byte k + lane,
// on the lane's registers) and one that joins it (paging_unit.sv), for the bytes of fast_opr_dg; fast_opr_oth keeps the rest of
// such a read: the store queue's bytes, or the kept dword. Check: "P2I OPRONE" in the clocks in which the dword comes. +p2i_dinopr_break=N
// (simulation only, broken versions for it): 1, the store queue's bytes are not looked at; 2, the memory's output beside a kept dword too.
logic [1:0] dinopr_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_dinopr_break=%d", dinopr_break_sim)) dinopr_break_sim = 2'd0;
// synthesis translate_on
wire        of_wait = oo_uc && !ucrd_held_r && !ucrd_xb_r && ucrd_fill_wait_r;         // the word is a fill's dword
wire        of_now  = of_wait && (dcache_fill_now || (dinopr_break_sim == 2'd2));      // ...which the memory gives in this clock
wire [1:0]  of_n0   = ucrd_linear_r[1:0];
wire [1:0]  of_n1   = ucrd_linear_r[1:0] + 2'd1;
wire [1:0]  of_n2   = {!ucrd_linear_r[1], ucrd_linear_r[0]};
wire [1:0]  of_n3   = ucrd_linear_r[1:0] + 2'd3;
wire [3:0]  of_szm  = (ucrd_size_r == 2'd0) ? 4'b0001 : (ucrd_size_r == 2'd1) ? 4'b0011 : 4'b1111;
wire [3:0]  of_sq   = {dcache_fill_sq_be[of_n3], dcache_fill_sq_be[of_n2], dcache_fill_sq_be[of_n1], dcache_fill_sq_be[of_n0]};
`Z486_KEEP_NODE wire [31:0] of_din = {oo_byte(dcache_fill_din, of_n3), oo_byte(dcache_fill_din, of_n2),
                                      oo_byte(dcache_fill_din, of_n1), oo_byte(dcache_fill_din, of_n0)};
assign      fast_opr_din  = of_din;
wire [31:0] of_keep = !dcache_fill_now ? dcache_fill_dout_r :
                      dcache_fill_sq_data & {{8{dcache_fill_sq_be[3]}}, {8{dcache_fill_sq_be[2]}}, {8{dcache_fill_sq_be[1]}}, {8{dcache_fill_sq_be[0]}}};
wire [31:0] oo_fill = format_hardwired_load(of_keep, ucrd_linear_r[1:0], ucrd_size_r, LOAD_RESULT_COPY);
// synthesis translate_off
longint p2i_dno_n = 0, p2i_dno_k = 0, p2i_dno_s = 0;
always @(posedge clk) if (reset_n && of_wait && dcache_vipt_fill_resp_valid && fast_opr_commit) begin
    p2i_dno_n <= p2i_dno_n + 1;
    if (!dcache_fill_now) p2i_dno_k <= p2i_dno_k + 1; else if (dcache_fill_sq_be != 4'd0) p2i_dno_s <= p2i_dno_s + 1;
end
final $display("[data_access] dinopr coverage: missing dwords into OPR_R %0d, kept ones %0d, with the store queue's bytes %0d", p2i_dno_n, p2i_dno_k, p2i_dno_s);
// synthesis translate_on
// P2i Lab (xpair): the pair's bytes: data that wait, a crossing RMW's operand, or what a crossing microcode read has in its first double word
wire        oo_rm   = !oo_uc && !ucrd_held_r;                                         // neither a microcode read nor its data that wait
wire [1:0]  oo_ps   = oo_rm ? rd_fast_size_r : ucrd_size_r;
wire [3:0]  oo_pg   = ((oo_ps == 2'd0) ? 4'b0001 : (oo_ps == 2'd1) ? 4'b0011 : 4'b1111) &
                      ({4{ucrd_held_r || (oo_rm && rd_fast_xm_r)}} | ({4{oo_uc && ucrd_xb_r}} & oo_lo));
wire [31:0] oo_pm   = (oo_rm && (xrmw_break_sim == 4'd3)) ? xload_merge(xp_a_r, xp_b_r, xp_lane_r) : xp_m;
wire [31:0] oo_rest = ({{8{oo_pg[3]}}, {8{oo_pg[2]}}, {8{oo_pg[1]}}, {8{oo_pg[0]}}} & oo_pm) | ({32{of_wait}} & oo_fill);
wire        xp_hold_a = vipt_ex_xb_r || (rd_fast_valid_r && rd_fast_xb_r) || ucrd_xb_r || (ucrd_held_r && (dasp_break_sim != 4'd5));
wire        xp_hold_b = (rd_fast_valid_r && rd_fast_xm_r) || (ucrd_held_r && (dasp_break_sim != 4'd5));
always_ff @(posedge clk) begin
    if (!xp_hold_a) begin
        xp_a_r    <= ucrd_fill_wait_r ? fill_cap_data : dcache_vipt_resolve_data;       // (dinmem)
        xp_lane_r <= (vipt_load_ex_r.valid || (dasp_break_sim == 4'd6)) ? vipt_load_ex_r.lane : oo_lane;
    end
    if (!xp_hold_b) xp_b_r <= dcache_vipt_resolve_data;
    if ((xucrd_break_sim == 4'd4) && ucrd_xb_r && !ucrd_valid_r && !ucrd_xprobe) xp_a_r <= 32'd0;       // (a broken version, simulation only)
end
// synthesis translate_off
longint p2i_xp_n [0:4];
initial for (int k = 0; k < 5; k++) p2i_xp_n[k] = 0;
always @(posedge clk) if (reset_n) begin
    if (vipt_xm_r && ({xp_b_r, xp_a_r, xp_lane_r} !== {vipt_xbd_r, vipt_xa_r, vipt_load_slow_r.lane}))
        $fatal(1, "P2I XPAIR MISMATCH: a crossing load's double words %08x %08x at %0d, before %08x %08x at %0d", xp_a_r, xp_b_r, xp_lane_r,
               vipt_xa_r, vipt_xbd_r, vipt_load_slow_r.lane);
    if (rd_fast_valid_r && rd_fast_xm_r && ({xp_b_r, xp_a_r, xp_lane_r} !== {rd_fast_xbd_r, rd_fast_xa_r, rd_fast_lane_r}))
        $fatal(1, "P2I XPAIR MISMATCH: a crossing RMW's double words %08x %08x at %0d, before %08x %08x at %0d", xp_a_r, xp_b_r, xp_lane_r,
               rd_fast_xa_r, rd_fast_xbd_r, rd_fast_lane_r);
    if (ucrd_xb_r && ({xp_a_r, xp_lane_r} !== {ucrd_xa_r, ucrd_linear_r[1:0]}))
        $fatal(1, "P2I XPAIR MISMATCH: a crossing read's first double word %08x at %0d, before %08x at %0d", xp_a_r, xp_lane_r, ucrd_xa_r,
               ucrd_linear_r[1:0]);
    if (ucrd_held_r && (xucrd_break_sim != 4'd1) && (format_hardwired_load(xp_m, 2'd0, ucrd_size_r, LOAD_RESULT_COPY) !== ucrd_held_data_r))
        $fatal(1, "P2I XPAIR MISMATCH: a read's data that wait beside OPR_R %08x (size %0d), before %08x", xp_m, ucrd_size_r, ucrd_held_data_r);
    if ($countones({vipt_ex_xb_r, rd_fast_valid_r && rd_fast_xb_r, ucrd_xb_r, ucrd_held_r}) > 1)
        $fatal(1, "P2I XPAIR MISMATCH: two operands want the pair (a load %b, an RMW %b, a read %b, data that wait %b)", vipt_ex_xb_r,
               rd_fast_valid_r && rd_fast_xb_r, ucrd_xb_r, ucrd_held_r);
    if (vipt_xm_r) p2i_xp_n[0] <= p2i_xp_n[0] + 1;
    if (rd_fast_finish && rd_fast_xm_r) p2i_xp_n[1] <= p2i_xp_n[1] + 1;
    if (ucrd_hit && ucrd_xb_r) p2i_xp_n[2] <= p2i_xp_n[2] + 1;
    if (ucrd_held_commit) p2i_xp_n[3] <= p2i_xp_n[3] + 1;
    if (rd_fast_valid_r && rd_fast_xm_r && !rd_fast_finish) p2i_xp_n[4] <= p2i_xp_n[4] + 1;
end
final $display("[data_access] xpair coverage: crossing loads %0d, RMWs %0d (clocks in which their pair waits %0d), microcode and x87 reads %0d, data that waited beside OPR_R %0d",
               p2i_xp_n[0], p2i_xp_n[1], p2i_xp_n[4], p2i_xp_n[2], p2i_xp_n[3]);
// synthesis translate_on
logic       oo_old;                                                                   // simulation only: broken versions of the former word
always_comb begin
    oo_old = 1'b0;
    // synthesis translate_off
    if (xucrd_break_sim == 4'd1) oo_old = 1'b1;
`ifdef P2I_CORE_FAST
    if (oprsel_junk_sim && !fast_opr_real) oo_old = 1'b1;
`endif
    // synthesis translate_on
end
assign fast_opr_lg  = oo_old ? 4'd0 : oo_g;
assign fast_opr_oth = oo_old ? fast_opr_data : oo_rest;
assign fast_opr_dg  = oo_old ? 4'd0 : ({4{of_now}} & of_szm & (4'b1111 >> ucrd_linear_r[1:0]) & ~(of_sq & {4{dinopr_break_sim != 2'd1}}));      // (dinopr)
assign fast_opr_junk = of_wait && !dcache_vipt_fill_resp_valid;
always_ff @(posedge clk) begin
    if (!reset_n) begin
        rd_fast_hold_r <= 1'b0;
        rd_fast_valid_r <= 1'b0;
        rd_fast_probed_q <= 1'b0;
        rd_fast_pshare_r <= 1'b0;              // P2i Lab (pshare)
        // synthesis translate_off
        p2i_rd_probed_old <= 1'b0;
        // synthesis translate_on
        rdl_lo_r <= 16'd0;                     // (isslin)
        rdl_hi_r <= 16'd0;
        rdl_new_r <= 1'b0;
        // synthesis translate_off
        rd_fast_lin_res_r <= 32'd0;    // P2i Lab (rdcopy)
        // synthesis translate_on
        rd_fast_size_r <= 2'd0;
        rd_fast_lane_r <= 2'd0;
        rmw_fast_active_r <= 1'b0;
        rmw_page_r <= 20'd0;                   // (rmwreg)
        rmw_fast_be_r <= 4'd0;
        rd_fast_x_r <= 1'b0;
        rd_fast_xb_r <= 1'b0;
        rd_fast_xm_r <= 1'b0;
        rd_fast_xfail_r <= 1'b0;
        rd_fast_alo_r <= 12'd0;
        rmw_fallback_delay_r <= 1'b0;
        rmw_fb_go_r <= 1'b0;
        rmw_fb_step_r <= 1'b0;
    end else begin
        rdl_new_r <= rd_fast_issue && (isslin_break_sim != 4'd7);                    // (isslin)
        if (isslin_break_sim != 4'd8)
            rdl_hi_r <= rd_fast_linear_r[31:16];
        // P2i Lab (pshare): a clock without a statement keeps the whole flag (its sharing arm lasts one clock)
        rd_fast_probed_q <= (pshare_break_da_sim == 4'd3) ? rd_fast_probed_q : rd_fast_probed_r;
        rd_fast_pshare_r <= 1'b0;
        if (rd_fast_issue) begin
            rd_fast_valid_r <= 1'b1;
            rd_fast_hold_r <= !hardwired_off || armrmw_off_sim;                          // P2i Lab (armrmw)
            rd_fast_probed_q <= d2_vipt_rmw_iss && prbq_nst;                             // P2i Lab (pshare; prbq)
            rd_fast_pshare_r <= d2_vipt_rmw_iss && dcache_vipt_probe_share_cand;     // (rmwacc)
            // synthesis translate_off
            p2i_rd_probed_old <= d2_vipt_rmw && dcache_vipt_probe_accepted;
            // synthesis translate_on
            rdl_lo_r <= issue_ind_linear[15:0];                                      // (isslin)
            // synthesis translate_off
            if (rdcopy_break_sim != 4'd2)
                rd_fast_lin_res_r <= issue_ind_linear;    // P2i Lab (rdcopy)
            // synthesis translate_on
            rd_fast_size_r <= i_bus.operand_size;
            rd_fast_lane_r <= issue_ind_linear_low;
            // P2i Lab (xrmw): a crossing operand, not at its page's last dword
            rd_fast_x_r <= access_crosses_dword(i_bus.operand_size, issue_ind_linear_low) &&
                           (issue_ind_linear[11:2] != 10'h3FF) && !xrmw_off_sim;
            rd_fast_xb_r <= 1'b0;
            rd_fast_xm_r <= 1'b0;
            rd_fast_xfail_r <= 1'b0;
            rd_fast_alo_r <= issue_ind_linear[11:0];
        end
        if (rmw_replay_try && dcache_vipt_probe_direct_accepted) begin
            rd_fast_probed_q <= 1'b1;
            // synthesis translate_off
            p2i_rd_probed_old <= 1'b1;
            // synthesis translate_on
        end
        // P2i Lab (xrmw): a crossing operand's dword resolves (no probe goes out in this cycle,
        // rmw_replay_try). Phase A keeps it and steps to the next dword; phase B keeps that one.
        if (rd_fast_valid_r && rd_fast_x_r && rd_fast_probed_r) begin
            rd_fast_probed_q <= 1'b0;
            rd_fast_pshare_r <= 1'b0;          // P2i Lab (pshare)
            // synthesis translate_off
            p2i_rd_probed_old <= 1'b0;
            // synthesis translate_on
            if (!rd_fast_xb_r) begin
                // synthesis translate_off
                rd_fast_xa_r <= dcache_vipt_resolve_data;              // (xpair)
                // synthesis translate_on
                rd_fast_xb_r <= 1'b1;
                rd_fast_xfail_r <= !dcache_vipt_resolve_hit && (xrmw_break_sim != 4'd4);
                rdl_lo_r[11:0] <= {rdl_lo_r[11:2] + 10'd1, 2'b00};
                // synthesis translate_off
                if (rdcopy_break_sim != 4'd1)
                    rd_fast_lin_res_r[11:0] <= {rd_fast_lin_res_r[11:2] + 10'd1, 2'b00};    // P2i Lab (rdcopy)
                // synthesis translate_on
            end else begin
                // synthesis translate_off
                rd_fast_xbd_r <= dcache_vipt_resolve_data;             // (xpair)
                // synthesis translate_on
                rd_fast_xm_r <= dcache_vipt_resolve_hit || (xrmw_break_sim == 4'd4);
                rd_fast_xfail_r <= !dcache_vipt_resolve_hit && (xrmw_break_sim != 4'd4);
            end
        end

        if (rd_fast_finish) begin
            rd_fast_valid_r <= 1'b0;
            rd_fast_hold_r <= 1'b0;
            rd_fast_probed_q <= 1'b0;
            rd_fast_pshare_r <= 1'b0;          // P2i Lab (pshare)
            // synthesis translate_off
            p2i_rd_probed_old <= 1'b0;
            // synthesis translate_on
            if (rd_fast_hit) begin
                rmw_fast_active_r <= 1'b1;
                // P2i Lab (xrmw): the in-page bits are the operand's own (a crossing one's linear and the
                // translation's offset are its next dword's by now): rd_fast_alo_r (rmwreg)
                rmw_page_r <= vipt_resolve_phys[31:12];
                // calc_be keeps a dword's four bytes: a crossing one's first part has its own
                rmw_fast_be_r <= rd_fast_x_r ? calc_be_first(rd_fast_size_r, rd_fast_lane_r)
                                             : calc_be(rd_fast_size_r, rd_fast_lane_r);
            end else begin
                rmw_fallback_delay_r <= 1'b1;
                rmw_fb_go_r <= 1'b1;
            end
        end

        // Keep the overlay inert while its registered rejection redirects the
        // two-stage ROM pipeline.
        // P2i Lab (rmwfb, 2026-12-23): THE ROUTINE'S FIRST WORD RUNS ONCE. The token stayed until that word (its [RD]) stood in both stages of
        // the ROM: the word read the operand in the clock in which it was still held, then ran twice, each time with its read. Three reads at a
        // direct page (the VGA's memory: a read-modify-write there took twice the time it needs), and behind a miss in the RAM three clocks
        // too many. Now the token takes two steps, a clock each when nothing stalls, for the two words of the overlay that are in the ROM's
        // stages: rmw_fb_go_r sends the ROM to the routine, rmw_fb_step_r lets it go on to the routine's second word (as behind a fault's
        // delay slot). Then the first word stands in EX and runs. Check "P2I RMWFB" (z486.sv).
        // +p2i_rmwfb_off (simulation only): as before. +p2i_rmwfb_break=N (simulation only, broken versions for the check): 1, the second
        // step does not go on (the word runs twice); 2, the token ends with the first step (a word of the overlay runs).
        if (rmwfb_off_sim) begin
            if (rmw_fallback_delay_r && (uc_addr == i_fb_entry) && (uc_addr_mem_r == i_fb_entry)) begin
                rmw_fallback_delay_r <= 1'b0;
                rmw_fb_go_r <= 1'b0;
            end
        end else if (rom_moves) begin
            if (rmw_fb_go_r) begin
                rmw_fb_go_r <= 1'b0;
                rmw_fb_step_r <= 1'b1;
                if (rmwfb_break_sim == 2'd2) begin
                    rmw_fb_step_r <= 1'b0;
                    rmw_fallback_delay_r <= 1'b0;
                end
            end
            if (rmw_fb_step_r) begin
                rmw_fb_step_r <= 1'b0;
                rmw_fallback_delay_r <= 1'b0;
            end
        end

        if (rmw_store_accepted)
            rmw_fast_active_r <= 1'b0;

        if (q_flush || any_fault || interrupt_entry) begin
            rd_fast_valid_r <= 1'b0;
            rd_fast_hold_r <= 1'b0;
            rd_fast_probed_q <= 1'b0;          // (its sharing arm: flfree)
            // synthesis translate_off
            p2i_rd_probed_old <= 1'b0;
            // synthesis translate_on
            rmw_fast_active_r <= 1'b0;
            rmw_fallback_delay_r <= 1'b0;
            rmw_fb_go_r <= 1'b0;
            rmw_fb_step_r <= 1'b0;
        end
    end
end

// P2i Lab (pshare): check "P2I PSHARE": in every clock out of reset, both D2 probed flags (direct arm ||
// sharing arm && the L1's registered set/word equality) equal the former registers, kept in simulation and
// loaded by the same statements with dcache_vipt_probe_accepted (fire || share in the issue clock). Coverage,
// printed at the end: the clocks after a D2 issue (EX token / RMW_FAST) with the sharing arm's address-free
// conditions, shared (the set/word were equal) or not.
// synthesis translate_off
longint p2i_pshare_n [0:3];
initial for (int i = 0; i < 4; i++) p2i_pshare_n[i] = 0;
always @(posedge clk)
    if (reset_n) begin
        if ((vipt_load_ex_r.valid && (vipt_load_ex_probed_r !== p2i_ex_probed_old)) || (rd_fast_valid_r && (rd_fast_probed_r !== p2i_rd_probed_old)))      // (flfree)
            $fatal(1, "P2I PSHARE: EX probed %0d (direct %0d, sharing arm %0d, equal %0d) former %0d; RMW probed %0d (direct %0d, sharing arm %0d) former %0d",
                   vipt_load_ex_probed_r, vipt_load_ex_probed_q, vipt_load_ex_pshare_r, dcache_vipt_share_eq_q,
                   p2i_ex_probed_old, rd_fast_probed_r, rd_fast_probed_q, rd_fast_pshare_r, p2i_rd_probed_old);
        if (vipt_load_ex_pshare_r && dcache_vipt_share_eq_q)  p2i_pshare_n[0] <= p2i_pshare_n[0] + 1;
        if (vipt_load_ex_pshare_r && !dcache_vipt_share_eq_q) p2i_pshare_n[1] <= p2i_pshare_n[1] + 1;
        if (rd_fast_pshare_r && dcache_vipt_share_eq_q)       p2i_pshare_n[2] <= p2i_pshare_n[2] + 1;
        if (rd_fast_pshare_r && !dcache_vipt_share_eq_q)      p2i_pshare_n[3] <= p2i_pshare_n[3] + 1;
    end
final $display("[data_access] pshare coverage: D2 issues with the sharing arm: EX token shared %0d, not shared %0d; RMW_FAST shared %0d, not shared %0d",
               p2i_pshare_n[0], p2i_pshare_n[1], p2i_pshare_n[2], p2i_pshare_n[3]);
// synthesis translate_on

// A pending microcode-read miss is always older than a pending direct-load
// miss (a microcode read does not start behind one), so it enters paging
// first: their OPR_R results must arrive in program order.
assign      vipt_slow_submit = vipt_load_slow_req_r && !mem_servicing && !ucrd_slow_req_r;
// A fallback token owns stable registered address metadata as soon as it is
// pending.  Present that address to the live TLB while an older request drains;
// submission remains idle-gated above.  This keeps mem_servicing out of the
// live-TLB/cache-address cone without changing request ordering.
assign vipt_slow_addr_owned = vipt_load_slow_req_r;
// A cacheable, non-crossing microcode read (or x87 direct operand read) with
// paging idle probes the cache instead of entering paging; a missed one enters
// paging from its token. Paging would read the same registered ind_linear.
wire        ucrd_uc_read = uc_data_busreq && uc_is_mem_busop &&
    !uc_is_write && !uc_is_check_write && !mem_is_io &&
    (uc_buscode != BUSOP_RD_IND) && !x87_direct_mem_req;
wire [1:0]  ucrd_size_now = x87_direct_mem_req ? 2'd2 : mem_eff_size;
// P2i Lab (spre2): not in the L1's first S_SPRE cycle (spre_c1_r), where such a read goes to
// paging as when S_SPRE took no probe; a D2 load or RMW still waits behind it there
// (ucrd_route_pre0 below).
// P2i Lab (xucrd): a crossing read (not x87, not at its page's last dword) takes phase A
wire ucrd_cross_now = access_crosses_dword(ucrd_size_now, ind_linear[1:0]);
wire ucrd_xok_now = !x87_direct_mem_req && (ind_linear[11:2] != 10'h3FF) && !xucrd_off_sim;
// P2i Lab (m64x, the Fast core, 2026-12-11): the first read of an x87 m64 load entered at B38
// (x87_direct_wide, x87_unit.sv) at an aligned address whose next dword is in the same page takes
// both dwords as a crossing read: phase A probes the low dword (ucrd_xa_r on a hit), phase B the
// high one (ucrd_xb_lin_r, the address + 4); B's hit gives both to x87_unit (ucrd_x87w_hit: the
// high dword on the resolve data, the low one on ucrd_x87w_lo) in one completion. A miss of either
// dword enters paging as any x87 read does, for the low dword alone (ucrd_linear_r, a dword; no
// pretranslated address: ucrd_x_r), and x87_unit reads the high one as before (z486.sv redirects
// the load's first executing word to the overlay 9F6's second read). The pacer counts no
// misaligned access for it. The token is an x87 one (ucrd_x87_r): no fill from its probes, no OPR_R
// hold; x87_unit holds the microcode.
// Only when the segment has room for the 8 bytes (seg_room8, segmentation_unit.sv): the high dword
// gets no limit check of its own here, and the second read would have faulted. A miss enters paging
// with no pretranslated address (ucrd_x_r), as a crossing read's: B's translation is not A's address.
wire ucrd_x87w_now = x87_direct_mem_req && x87_direct_wide && seg_room8 &&
                     (ind_linear[1:0] == 2'b00) && (ind_linear[11:2] != 10'h3FF);
assign ucrd_x87w_hit = ucrd_hit && ucrd_x87_r && ucrd_xb_r;
assign ucrd_x87w_lo  = xp_a_r;                               // (xpair)
wire ucrd_route_pre0 = !hardwired_off && mem_op_eligible && (ucrd_uc_read || x87_direct_mem_req) &&
    ind_linear_valid && !vipt_load_slow_req_r && !ucrd_valid_r && !ucrd_held_r &&
    !ucrd_miss_busy && paging_demand_idle &&
    (!ucrd_cross_now || ucrd_xok_now) && !ucrd_xb_r &&
    dcache_vipt_probe_ready && !ex_reprobe;
assign ucrd_route_pre = ucrd_route_pre0 && !spre_c1_r;
// P2i Lab (fmv): what ucrd_route_pre asks beyond the word itself (checked below: the word runs only with its probe)
assign fmv_rd_ready = dcache_vipt_probe_ready && paging_demand_idle && !ucrd_busy && !vipt_load_slow_req_r &&
                      !ex_reprobe && !spre_c1_r;
// A held microcode uop must not probe twice; an x87 direct read is issued
// while x87 holds the pipeline and marks itself issued on acceptance.
assign ucrd_take = ucrd_route_pre && !gp_fault_trigger && (x87_direct_mem_req || !stall);
// P2i Lab (xrd1, the Fast core, 2026-12-14): an x87 m32 load's operand read in its issue cycle (x87_unit direct_iss_req,
// asked in the Fast core only). It probes with the D2 address as an integer D2 load does (probe_not_issue is 0: none of its
// terms can be set with this one), when the L1 can take a probe, paging has no demand, no older read is in flight anywhere
// (microcode read, EX token, the replay places, the slow path, RMW_FAST), no older write uop is presented
// (d2_vipt_older_store) and the L1 is not in its first S_SPRE cycle, for an operand at a dword's address only
// (issue_load_low: one that is not would be read again a cycle later). Taken by the L1 on its direct arm (not the sharing arm, not behind
// a demand request's priority: x87_iss_taken), it is a microcode read token marked ucrd_iss_r (x87, a dword, no
// pretranslated address: ucrd_tlbok_r stays 0), resolved in the next cycle: a hit at a dword's address is the operand
// (x87_unit's mem_read_complete, and OPR_R as for any x87 read); anything else is dropped (no fill, no slow request) and
// x87_unit's overlay reads the operand again from the cycle after (a cycle later than without the read at the issue).
// P2i Lab (ucrd0, timing only, 2026-12-17): x87_iss_take0 is that without the address's two low bits, the end of the EA
// adder; the token's address, size and level are loaded with it (below): no token is in flight then (ucrd_busy), and the
// registers say nothing until ucrd_valid_r, which takes the exact acceptance.
logic xrdiss_break_sim = 1'b0;               // P2i Lab (xrdiss, x87_unit.sv): the issue joins here
// synthesis translate_off
initial if ($test$plusargs("p2i_xrdiss_break")) xrdiss_break_sim = 1'b1;
// synthesis translate_on
wire   x87_iss_take0 = (i_issue || xrdiss_break_sim) && x87_iss_req && !hardwired_off && dcache_vipt_probe_ready && paging_demand_idle &&
                      !ucrd_busy && !vipt_load_slow_req_r && !vipt_load_slow_busy &&               // (d2pre: no ucrd_route_pre0)
                      !vipt_load_ex_r.valid && !vipt_load_replay_r.valid && !vipt_load_replay2_r.valid &&
                      !rmw_fast_active_r && !rd_fast_valid_r && !ex_reprobe && !vipt_replay_try &&
                      !rmw_replay_try && !stall_rmw_probe && !ucrd_xprobe && !spre_c1_r && !d2_vipt_older_store;
// P2i Lab (spred2): the two low bits of the ModR/M sum alone: an x87 operand is never on the stack nor at a moffs address
assign x87_iss_take = x87_iss_take0 && (issue_ind_linear_low == 2'b00);
// synthesis translate_off
always @(posedge clk)
    if (reset_n && x87_iss_take0 && (issue_ind_linear_low !== issue_load_low))
        $fatal(1, "P2I SPRED2 MISMATCH: an x87 operand's low address bits %b, the load's %b", issue_ind_linear_low, issue_load_low);
// synthesis translate_on
assign x87_iss_taken = x87_iss_take && prbq_nst;                                 // (prbq)
// synthesis translate_off
// P2I PRBQ: the three answers against the L1's own, in every clock in which they are asked
longint p2i_prbq_n [0:4];
initial begin p2i_prbq_n[0] = 0; p2i_prbq_n[1] = 0; p2i_prbq_n[2] = 0; p2i_prbq_n[3] = 0; p2i_prbq_n[4] = 0; end
always @(posedge clk)
    if (reset_n) begin
        if (vipt_issue_load && (prbq_ok !== (dcache_vipt_probe_direct_accepted && !vipt_issue_store_slow)))
            $fatal(1, "P2I PRBQ MISMATCH: an issuing load's probe taken %b, by the L1 %b (older store %b taken %b, a store %b, paging %b, ready %b)",
                   prbq_ok, dcache_vipt_probe_direct_accepted, d2_vipt_older_store, st_take_nf, fast_store_vnf, paging_preread_prio, dcache_vipt_probe_ready);
        if ((vipt_issue_rmw || x87_iss_take) && (prbq_nst !== dcache_vipt_probe_direct_accepted))
            $fatal(1, "P2I PRBQ MISMATCH: an issuing operand's probe taken %b, by the L1 %b (RMW %b x87 %b, a store %b, paging %b, ready %b)",
                   prbq_nst, dcache_vipt_probe_direct_accepted, vipt_issue_rmw, x87_iss_take, fast_store_vnf, paging_preread_prio, dcache_vipt_probe_ready);
        if (vipt_issue_load && d2_vipt_older_store && prbq_ok)  p2i_prbq_n[0] <= p2i_prbq_n[0] + 1;
        if (vipt_issue_load && d2_vipt_older_store && !prbq_ok) p2i_prbq_n[1] <= p2i_prbq_n[1] + 1;
        if (vipt_issue_load && paging_preread_prio)             p2i_prbq_n[2] <= p2i_prbq_n[2] + 1;
        if (vipt_issue_load && !d2_vipt_older_store && fast_store_vnf) p2i_prbq_n[3] <= p2i_prbq_n[3] + 1;
        if ((vipt_issue_rmw || x87_iss_take) && !prbq_nst)      p2i_prbq_n[4] <= p2i_prbq_n[4] + 1;
    end
final $display("[data_access] prbq coverage: loads issued beside a store that yields %0d, that goes to paging %0d, beside paging's request %0d, beside another store %0d; operands refused %0d",
               p2i_prbq_n[0], p2i_prbq_n[1], p2i_prbq_n[2], p2i_prbq_n[3], p2i_prbq_n[4]);
// synthesis translate_on
// +p2i_ucrd0_break=1 (simulation only, a broken version for the check): the D2 address is loaded over a read that misses
logic [3:0] ucrd0_break_sim = 4'd0;
logic       xrdcpl_off_sim = 1'b0;          // +p2i_xrdcpl_off (simulation only): an x87 operand read at its issue takes the level of the word in EX, as before 24 December 2026
// synthesis translate_off
initial if (!$value$plusargs("p2i_ucrd0_break=%d", ucrd0_break_sim)) ucrd0_break_sim = 4'd0;
initial xrdcpl_off_sim = $test$plusargs("p2i_xrdcpl_off");
// "P2I UCRD0": the registers as the exact acceptance loads them, compared while a token is in flight
reg  [37:0] p2i_u0_ref;
longint     p2i_u0_n = 0;
always @(posedge clk)
    if (!reset_n) p2i_u0_ref <= 38'd0;
    else begin
        if (ucrd_take) p2i_u0_ref <= {ind_linear, ucrd_size_now, pg_cpl, x87_direct_mem_req, i_first || x87_direct_mem_req};
        if (x87_iss_taken) p2i_u0_ref <= {issue_load_linear[31:2], issue_load_low, 2'd2, xrdcpl_off_sim ? pg_cpl : iss_cpl, 1'b1, 1'b1};      // (xrdcpl)
        if (ucrd_valid_r && !ucrd_hit_raw && (!ucrd_iss_r || (X87FILL && dcache_vipt_fill_start)) && uc_bus_or_dly)
            p2i_u0_ref[0] <= 1'b1;
        if (ucrd_busy && ({ucrd_linear_r, ucrd_size_r, ucrd_cpl_r, ucrd_x87_r, ucrd_strict_r} !== p2i_u0_ref))
            $fatal(1, "P2I UCRD0 MISMATCH: token %h, the exact acceptance's %h (valid %b held %b)",
                   {ucrd_linear_r, ucrd_size_r, ucrd_cpl_r, ucrd_x87_r, ucrd_strict_r}, p2i_u0_ref, ucrd_valid_r, ucrd_held_r);
        if (x87_iss_take0 && !x87_iss_taken) p2i_u0_n <= p2i_u0_n + 1;
    end
final $display("[data_access] ucrd0 coverage: x87 addresses loaded without a token %0d", p2i_u0_n);
// synthesis translate_on
// P2i Lab (m64y): an m64 load's read at its issue goes on to its high dword (see ucrd_xw_r)
wire   ucrd_iss_xok = (seg_room8 && ind_linear_valid && (ucrd_linear_r[11:2] != 10'h3FF)) || (m64y_break_sim == 4'd2);
assign x87_iss_xgo = ucrd_xa_res && ucrd_iss_r && (ucrd_hit_raw || (m64y_break_sim == 4'd1)) && ucrd_iss_xok;
// synthesis translate_off
longint    p2i_xrd1_fill_n = 0, p2i_x87fill_n = 0;       // (x87fill)
longint    p2i_m64y_iss_n = 0, p2i_m64y_both_n = 0, p2i_m64y_late_n = 0;       // (m64y)
always @(posedge clk)
    if (reset_n && ucrd_xw_r) begin
        if (!ucrd_valid_r || !ucrd_x_r || ucrd_xb_r || !ucrd_x87_r)
            $display("P2I M64Y MISMATCH at %0t: the overlapped probe with no x87 read in its phase A", $time);
        if (ucrd_xprobe && dcache_vipt_probe_direct_accepted) p2i_m64y_both_n <= p2i_m64y_both_n + 1;
        else p2i_m64y_late_n <= p2i_m64y_late_n + 1;
    end
final $display("[data_access] m64y coverage: m64 operands begun at their issue and gone on %0d, overlapped probes %0d, port taken %0d",
               p2i_m64y_iss_n, p2i_m64y_both_n, p2i_m64y_late_n);
longint    p2i_xrd1_take_n = 0, p2i_xrd1_na_n = 0, p2i_xrd1_hit_n = 0, p2i_xrd1_drop_n = 0, p2i_xrd1_noaddr_n = 0;
always @(posedge clk) begin
    if (reset_n && x87_iss_take) p2i_xrd1_take_n <= p2i_xrd1_take_n + 1;
    if (reset_n && x87_iss_take && !dcache_vipt_probe_direct_accepted) p2i_xrd1_na_n <= p2i_xrd1_na_n + 1;
    if (reset_n && x87_iss_take && probe_not_issue)
        $display("XRD1-CHECK %0t: an x87 read at the issue whose probe address is not the issue's", $time);
    if (reset_n && ucrd_valid_r && ucrd_iss_r) begin
        if (ucrd_hit) p2i_xrd1_hit_n <= p2i_xrd1_hit_n + 1;
        else if (x87_iss_fill) p2i_xrd1_fill_n <= p2i_xrd1_fill_n + 1;
        else if (x87_iss_xgo) p2i_m64y_iss_n <= p2i_m64y_iss_n + 1;                 // (m64y)
        else p2i_xrd1_drop_n <= p2i_xrd1_drop_n + 1;
        if (ucrd_hit && !(ucrd_hit_raw && (ucrd_linear_r[1:0] == 2'b00)))
            $display("XRD1-CHECK %0t: an x87 operand read at the issue used without a hit at %08x", $time, ucrd_linear_r);
        if (ucrd_hit && !ind_linear_valid) p2i_xrd1_noaddr_n <= p2i_xrd1_noaddr_n + 1;
        if (ucrd_hit && ind_linear_valid && (ucrd_linear_r != ind_linear))
            $display("XRD1-CHECK %0t: an x87 operand read at the issue at %08x, the overlay's operand is at %08x",
                     $time, ucrd_linear_r, ind_linear);
        if (x87_iss_xgo && ((ucrd_linear_r != ind_linear) || (ucrd_linear_r[1:0] != 2'b00)))      // (m64y)
            $display("P2I M64Y MISMATCH at %0t: an m64 operand read at the issue at %08x, the overlay's operand is at %08x",
                     $time, ucrd_linear_r, ind_linear);
    end
end
// P2i Lab (x87fill): the dword of a fill started by an x87 read goes to the read that waits for it
always @(posedge clk) begin
    if (reset_n && ucrd_x87_fill) p2i_x87fill_n <= p2i_x87fill_n + 1;
    if (reset_n && ucrd_fill_wait_r && ucrd_x87_r && !X87FILL)
        $display("P2I X87FILL MISMATCH at %0t: an x87 read waits for a fill in a core without x87fill", $time);
    if (reset_n && ucrd_valid_r && ucrd_x87_r && ucrd_x_r && dcache_vipt_fill_start)
        $display("P2I X87FILL MISMATCH at %0t: a fill started by a read of two dwords", $time);
end
final $display("[data_access] x87fill coverage: x87 operands from a fill %0d, of reads at the issue %0d",
               p2i_x87fill_n, p2i_xrd1_fill_n);
final $display("[data_access] xrd1 coverage: x87 reads at the issue %0d (probe not taken by the L1 %0d), used %0d, dropped %0d, used with no address to compare %0d",
               p2i_xrd1_take_n, p2i_xrd1_na_n, p2i_xrd1_hit_n, p2i_xrd1_drop_n, p2i_xrd1_noaddr_n);
// synthesis translate_on
// P2i Lab (timing study 6, str-p1, with its review's fixes): the string reads of MOVS and CMPS
// (REP MOVS 1FD / 201, MOVS 212, REP CMPS 220 / 222, CMPS 22C / 22E) let their next word run in
// the resolve cycle also when the sidecar did not hold the read's page. That word (1FE, 202, 213,
// 221, 22D: IND <- EDI / TMPC / ESI with ES or the source segment, SIGMA = IND + INCREM, DLYs;
// 223, 22F: TMPC <- OPR_R, which reads the older value, the hit being held until 224 / 230)
// writes only IND, SIGMA (and the microcode flags) or TMPC, has no RNI, bus operation or jump,
// and every fault entry sets that state up again before reading it (#PF: SIGMA cleared by
// any_fault and rewritten at 8EB, TMPC at 8ED, IND for the IDT read at 8A5 / 8B2; REP MOVS's
// SREPF fix-up 882-88C reads COUNTR, ECX, ESI and EDI only). The read keeps its probe, resolve,
// slow path, faults and frames and the order of its accesses: after a miss every later DLY and
// bus word still waits for OPR_R. The list is ucrd_resolve_scratch() of ucode_recipes.svh,
// generated by scripts/ucode_optimize.py from RESOLVE_SCRATCH_READS and checked there against
// the ROM (z486.sv checks the executed words: "P2I STRRD MISMATCH"). +p2i_strrd_off (simulation
// only) keeps the base's rule, for A/B runs on one build.
logic       strrd_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_strrd_off")) strrd_off_sim = 1'b1;
// synthesis translate_on
wire        ucrd_next_scratch = !hardwired_off && !x87_direct_mem_req && !strrd_off_sim &&
                                ucrd_resolve_scratch(uc_addr);
// A write whose page the sidecar holds posts through the direct store port
// when that translation permits it (present, writable at this privilege,
// dirty, not the VGA aperture) and the L1 takes a store now; otherwise it
// enters paging.
// P2i Lab (xstore): a write across a dword boundary (a dword at offsets 1 to 3, a word at offset 3)
// whose second dword is in the same page ([11:2] != 3FFh) takes the direct store port in two
// clocks: its first dword's bytes (calc_be_first, split_write_first) while its word holds
// (stall_fast_store), then the next dword's from registers (st_x2_r: calc_be_second,
// split_write_second) as the word completes. The L1 takes one store a clock (lookup_wr_open), as
// the i486's write buffer; paging's split path took 4 to 5 clocks. Part 2 needs only the L1's
// store port and paging idle (so that the word is accepted, mem_accepted): the page, the
// translation and the segment check are part 1's. While part 2 waits, the word stays on the
// direct port (st_route) and does not enter paging. +p2i_xstore_off (simulation only): the old
// rule. +p2i_xstore_break=N (simulation only, broken versions for the check p2i_xstore): 1, part 2
// writes no byte; 2, part 2 writes part 1's data; 3, part 1 does not hold its word (the next
// instruction may issue beside part 1).
logic       xstore_off_sim = 1'b0;
logic [3:0] xstore_break_sim = 4'd0;
reg         st_x2_rmw_r;               // P2i Lab (xraw): the second part is an RMW's
// synthesis translate_off
initial if ($test$plusargs("p2i_xstore_off")) xstore_off_sim = 1'b1;
initial if (!$value$plusargs("p2i_xstore_break=%d", xstore_break_sim)) xstore_break_sim = 4'd0;
// synthesis translate_on
wire        st_cross = access_crosses_dword(mem_eff_size, ind_linear[1:0]);
// P2i Lab (owntwo, timing only, 2026-12-17): a store's page, its device window and the end of its page are compared on both registers
// that can hold its address, and the choice between them comes behind the compares (it stood in front of all). Check "P2I OWNTWO".
logic [1:0] owntwo_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_owntwo_break=%d", owntwo_break_sim)) owntwo_break_sim = 2'd0;
// synthesis translate_on
wire        st_own = (owntwo_break_sim == 2'd3) ? !lin_own : lin_own;
`Z486_KEEP_NODE wire st_pg_iss = (sidecar_page == lin_iss[31:12]) && st_own;
`Z486_KEEP_NODE wire st_pg_exe = (sidecar_page == lin_exe[31:12]) && !st_own;
`Z486_KEEP_NODE wire st_dev_iss = is_device_page(lin_iss[31:12], ramin) && st_own;
`Z486_KEEP_NODE wire st_dev_exe = is_device_page(lin_exe[31:12], ramin) && !st_own;
`Z486_KEEP_NODE wire st_end_iss = (&lin_iss[11:2]) && st_own;
`Z486_KEEP_NODE wire st_end_exe = (&lin_exe[11:2]) && !st_own;
// synthesis translate_off
always @(posedge clk)
    if (reset_n && (^{ind_linear, lin_iss, lin_exe, lin_own, sidecar_page} !== 1'bx) &&
        ({st_pg_iss || st_pg_exe, st_dev_iss || st_dev_exe, st_end_iss || st_end_exe} !==
         {sidecar_page == ind_linear[31:12], is_device_page(ind_linear[31:12], ramin), &ind_linear[11:2]}))
        $fatal(1, "P2I OWNTWO MISMATCH: a store's page %b%b device %b%b end %b%b at %08x (kept page %05x)", st_pg_iss, st_pg_exe, st_dev_iss,
               st_dev_exe, st_end_iss, st_end_exe, ind_linear, sidecar_page);
// synthesis translate_on
wire        st_xok = !(st_end_iss || st_end_exe) && !xstore_off_sim;
reg  [31:0] st_x2_phys_r;              // part 2's dword (part 1's + 4)
reg  [3:0]  st_x2_be_r;
reg  [31:0] st_x2_raw_r;               // P2i Lab (xraw): the store's data as they came, their offset and size: placed behind
reg  [1:0]  st_x2_off_r, st_x2_size_r;
logic [1:0] xraw_break_sim = 2'd0;      // +p2i_xraw_break=3 (z486.sv)
// synthesis translate_off
initial if (!$value$plusargs("p2i_xraw_break=%d", xraw_break_sim)) xraw_break_sim = 2'd0;
// synthesis translate_on
wire [31:0] st_x2_wdata = ((xraw_break_sim == 2'd3) || (st_x2_rmw_r ? (xrmw_break_sim == 4'd2) : (xstore_break_sim == 4'd2)))
                        ? split_write_first(st_x2_raw_r, st_x2_off_r, st_x2_size_r)
                        : split_write_second(st_x2_raw_r, st_x2_off_r, st_x2_size_r);
// P2i Lab (cwfast, the Fast core, 2026-12-16): a word that only checks its operand's page for writing
// (BUSOP_CW, CWB: the x87 stores before their command, ENTER) asks what a write asks: the same test, on the
// translation the sidecar already holds (the page of the operand, preread at the issue or from ind_linear),
// answers it in the word's own clock. Nothing is written and nothing enters paging (st_route); a page not in the
// sidecar, without the permission or not dirty, an operand in two pages, or the VGA aperture enters paging as
// before: it walks, sets the Dirty bit, or faults. The segment check is the word's own, as before. Paging's
// check took two clocks more, the next DLY word waiting for it.
// +p2i_cwfast_off (simulation): as before. +p2i_cwfast_break (simulation only, a broken version for the
// check): a page without the write permission, or not dirty, passes too.
logic       cwfast_off_sim = 1'b0;
logic       cwfast_break_sim = 1'b0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_cwfast_off")) cwfast_off_sim = 1'b1;
    if ($test$plusargs("p2i_cwfast_break")) cwfast_break_sim = 1'b1;
end
// synthesis translate_on
wire        st_wr_word = uc_is_write && !uc_is_check_write;
`ifdef P2I_CORE_FAST
wire        st_cw_word = uc_is_check_write && !uc_buscode[2] && !cwfast_off_sim;
`else
wire        st_cw_word = 1'b0;
`endif
// P2i Lab (x1last, timing only, 2026-12-18): the page compares (st_pg_iss, st_pg_exe: the sidecar's page, which is
// paging_tlb's vipt_linear_r, against the store's) came four LUTs before st_x1, which stalls the whole processor for a
// crossing store's first part: 100 MHz missed by 0.4 ns there. They now choose last in st_x1 between its two answers
// (st_x1_pg, st_x1_npg); st_route_pre is the same as before. Check "P2I X1LAST". +p2i_x1last_break=1 (simulation only, a
// broken version for it): a crossing store taken on the page compares gives no stall.
wire        st_pg_any = st_pg_iss || st_pg_exe || wsc_trust;
wire        st_rp_rest = !hardwired_off && mem_op_eligible && uc_data_busreq && uc_is_mem_busop &&
    (st_wr_word || st_cw_word) && !mem_is_io &&
    sidecar_valid_r && ind_linear_valid &&
    (!st_cross || st_xok) &&
    paging_demand_idle && !ucrd_busy && !vipt_load_slow_req_r &&
    !rmw_store_valid && dcache_wr_ready;
wire        st_route_pre = st_rp_rest && st_pg_any;
wire        st_user = (pg_cpl == 2'd3);
// P2i Lab (stpost, timing only, 2026-12-20): the privilege level (CS's, or the tables' reads of a segment load) came first, in front of
// the page's bits, and the answer decides whether a crossing store holds the whole processor: the two answers are ready side by side,
// the level chooses last. Check "P2I STPOST". +p2i_stpost_break (simulation only, a broken version for it): a program's store too is
// allowed by the system's rights.
logic       stpost_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_stpost_break")) stpost_break_sim = 1'b1;
// synthesis translate_on
// P2i Lab (sthit, timing only, both cores, 2026-12-24): THE PAGE'S HIT LAST IN A DIRECT STORE'S ROUTE AND IN ITS TAKING TOO (the stall: xhit, below). It went
// through the page's rights in front of the paging unit's request, the bus unit's registers and the cache's address (-4.74 and -4.40 ns at 110 MHz).
// The rights stand beside it now, from the memory's bits without the hit (vipt_tlb_raw), the level choosing last: for the route (0) and for the
// taking (1) by themselves, so that the hit enters the last gate of each. The same function: check "P2I STPOST" (both). +p2i_sthit_break=N
// (simulation only, broken versions for it): 1, the page's Dirty bit is not looked at; 2, a page that a program may not touch, in the store's taking.
logic [1:0] sthit_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_sthit_break=%d", sthit_break_sim)) sthit_break_sim = 2'd0;
// synthesis translate_on
wire        st_cwb = st_cw_word && cwfast_break_sim;                                                       // (0 but in a broken version of cwfast)
wire        st_pa0 = vipt_page_enabled && !vipt_tlb_raw[0] && (vipt_tlb_raw[1] || st_cwb || (sthit_break_sim == 2'd1));
`Z486_KEEP_NODE wire st_pa_u = st_pa0 && vipt_tlb_raw[2] && (vipt_tlb_raw[3] || st_cwb);                   // a program's store
`Z486_KEEP_NODE wire st_pa_s = st_pa0 && (vipt_tlb_raw[3] || !CR0[16] || st_cwb);                          // the system's
`Z486_KEEP_NODE wire [1:0] st_po_a;                                                                        // paging on, if the entry is that page's
`Z486_KEEP_NODE wire [1:0] st_po_b;                                                                        // paging off
assign st_po_a[0] = (st_user && !stpost_break_sim) ? st_pa_u : st_pa_s;
assign st_po_a[1] = (st_user && !stpost_break_sim && (sthit_break_sim != 2'd2)) ? st_pa_u : st_pa_s;
assign st_po_b    = {2{!vipt_page_enabled && !(st_dev_iss || st_dev_exe)}};
wire        st_postable = st_po_b[0] || (st_po_a[0] && vipt_tlb_hit);
// synthesis translate_off
wire        st_post_pg = vipt_tlb_hit && !vipt_tlb_is_vga_mem && (vipt_tlb_dirty || (st_cw_word && cwfast_break_sim));
wire        st_post_u = vipt_page_enabled ? (st_post_pg && vipt_tlb_user && (vipt_tlb_writable || (st_cw_word && cwfast_break_sim))) : !(st_dev_iss || st_dev_exe);
wire        st_post_s = vipt_page_enabled ? (st_post_pg && (vipt_tlb_writable || !CR0[16] || (st_cw_word && cwfast_break_sim))) : !(st_dev_iss || st_dev_exe);
always @(posedge clk) if (reset_n && ((st_po_b[1] || (st_po_a[1] && vipt_tlb_hit)) !== st_postable))
    $fatal(1, "P2I STPOST MISMATCH: a direct store is allowed for its taking %b, for its route %b (program's %b system's %b, level %0d, page hit %b)",
           st_po_b[1] || (st_po_a[1] && vipt_tlb_hit), st_postable, st_post_u, st_post_s, pg_cpl, vipt_tlb_hit);
int p2i_stpost_n [0:3] = '{default: 0};
always @(posedge clk)
    if (reset_n) begin
        if (st_postable !== (vipt_page_enabled
                ? (vipt_tlb_hit && !vipt_tlb_is_vga_mem && (!st_user || vipt_tlb_user) &&
                   (vipt_tlb_dirty || (st_cw_word && cwfast_break_sim)) &&
                   (vipt_tlb_writable || (!st_user && !CR0[16]) || (st_cw_word && cwfast_break_sim)))
                : !(st_dev_iss || st_dev_exe)))
            $fatal(1, "P2I STPOST MISMATCH: %b (program's %b system's %b, level %0d, paging %b, page hit %b writable %b user %b dirty %b)", st_postable,
                   st_post_u, st_post_s, pg_cpl, vipt_page_enabled, vipt_tlb_hit, vipt_tlb_writable, vipt_tlb_user, vipt_tlb_dirty);
        if (st_route_pre && uc_exec) p2i_stpost_n[{st_user, st_postable}] <= p2i_stpost_n[{st_user, st_postable}] + 1;
    end
final if (p2i_stpost_n[2] + p2i_stpost_n[3] != 0)
    $display("[z486] stpost coverage: direct stores of the system %0d, refused %0d; of a program %0d, refused %0d", p2i_stpost_n[1], p2i_stpost_n[0],
             p2i_stpost_n[3], p2i_stpost_n[2]);
// synthesis translate_on
// P2i Lab (fmv): a write of REP MOVS's short loop: the page and its permission are those of the routine's last write
// P2i Lab (fmvid, the Fast core only, 2026-12-24): a double word for the video memory goes to the posted writes' queue of bus_unit.sv in the write word's
// own clock: it needs room there, not the L1. The routine's last write went to the same page through the paging unit, which has looked at the
// right to write and has set the page's Dirty bit; it is over when the paging unit is idle. +p2i_fmvid_break=1 (simulation only, a broken
// version for the check "P2I FMVID"): the queue's room is not looked at.
logic [2:0] fmvid_break_sim = 3'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_fmvid_break=%d", fmvid_break_sim)) fmvid_break_sim = 3'd0;
// synthesis translate_on
assign      fmv_wr_ready = (fmv_vid ? (!vwq_full || (fmvid_break_sim == 3'd1)) : dcache_wr_ready) &&
                           paging_demand_idle && !vipt_load_slow_req_r && !rmw_store_valid;
wire        fmv_wr_nf = fmv_wr && mem_op_eligible && uc_data_busreq && fmv_wr_ready;                              // (fsnf)
// P2i Lab (fmvnf, timing only, 2026-12-24): THE FAULT IN FRONT OF OPR_R. This take decides whether a read's data that waited behind the write go into OPR_R:
// the only way from the segment check to the select of its 32 new bits, the end of the slowest path of a compile (-5.07 ns). No fault comes from the
// loop's words: the routine enters it and goes on only where the next double words of both sides are in their pages and segments (as for fmv_vid_push).
// Check "P2I FMV" (below): any fault beside such a word stops the simulation, and the take is the store's, which looks at the fault.
// +p2i_fmvnf_break (simulation only, a broken version for it): nor does it ask whether the L1 can take the write.
logic       fmvnf_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_fmvnf_break")) fmvnf_break_sim = 1'b1;
// synthesis translate_on
assign      fmv_wr_take = fmv_wr_nf || (fmvnf_break_sim && fmv_wr);
assign st_route = st_x2_r || (st_route_pre && st_postable) || fmv_wr || fmv_rd;
assign      fmv_vid_push = fmv_wr_nf && fmv_vid && !(stall_wio || stall_x87_direct || stall_invlpg || stall_rmw_probe);       // (fmvid; no fault comes from the loop's words)
assign      st_vid_ok = !hardwired_off && sidecar_valid_r && ind_linear_valid && !mem_is_io && st_pg_any &&
                        (vipt_page_enabled ? (vipt_tlb_hit && (vipt_tlb_is_vga_mem || (fmvid_break_sim == 3'd2))) : (st_dev_iss || st_dev_exe));
// P2i Lab (fmvpg): the sidecar holds this page, its entry was there and nothing wrote the table since it was asked
assign      st_pg_known = sidecar_valid_r && ind_linear_valid && (st_pg_iss || st_pg_exe) && (!vipt_page_enabled || vipt_tlb_hit);
`Z486_KEEP_NODE wire st_t1_r = st_route_pre && st_wr_word;                                                 // (sthit: one gate behind the hit)
`Z486_KEEP_NODE wire st_t1_f = fmv_wr_nf && !fmv_vid;
`Z486_KEEP_NODE wire st_t1_s = stall_wio || stall_x87_direct || stall_invlpg || stall_rmw_probe || stall_ucrd;
`Z486_KEEP_NODE wire st_take1_nf = (st_t1_f || (st_t1_r && (st_po_b[1] || (st_po_a[1] && vipt_tlb_hit)))) && !st_t1_s;      // (fsnf)
// synthesis translate_off
always @(posedge clk) if (reset_n && (st_take1_nf !== (((st_route_pre && st_postable && st_wr_word) || (fmv_wr_nf && !fmv_vid)) &&
                                                       !(stall_wio || stall_x87_direct || stall_invlpg || stall_rmw_probe || stall_ucrd))))
    $fatal(1, "P2I STHIT MISMATCH: a direct store is taken %b, before %b (route %b allowed %b, REP MOVS %b, stalled %b)", st_take1_nf, !st_take1_nf, st_route_pre,
           st_postable, st_t1_f, st_t1_s);
// synthesis translate_on
// P2i Lab (limlast, timing only, both cores, 2026-12-25; z486.sv): whether the word's own store may go (st_tk) takes the limit check's halves itself, beside the other causes (st_tk_o): the caches'
// write and the kill of the prefetched line wait for it. The same function: check "P2I LIMLAST" (below). +p2i_limlast_break=8 (simulation only, a broken version for it): it does not ask the check.
`Z486_KEEP_NODE wire st_tk_o = !st_x2_r && !gp_others;
`Z486_KEEP_NODE wire st_tk   = st_tk_o && !(gp_lim_en && (|seg_lim_p) && (limlast_break_sim != 4'd8));
wire        st_x2_take = st_x2_r && dcache_wr_ready && paging_demand_idle;
assign st_take = st_x2_take || (st_take1_nf && st_tk);
assign st_take_nf = st_x2_r ? st_x2_take : st_take1_nf;
// synthesis translate_off
// P2I FSNF: the two differ only in the clock of the store's own fault, and never when an instruction issues
int p2i_fsnf_n = 0;
always @(posedge clk)
    if (reset_n && (st_take_nf !== st_take)) begin
        p2i_fsnf_n <= p2i_fsnf_n + 1;
        if (!gp_fault_trigger || !st_take_nf || i_issue)
            $fatal(1, "P2I FSNF MISMATCH: a direct store before its check %b, after it %b (fault %b, issue %b)", st_take_nf, st_take, gp_fault_trigger, i_issue);
    end
final $display("[data_access] fsnf coverage: direct stores refused by their segment check %0d", p2i_fsnf_n);
// synthesis translate_on
// P2i Lab (x1cross, timing only, 2026-12-20): st_x1, part 1 taken, stalls the whole processor. The other stalls' own terms stood in it
// (stall_x87_direct, stall_ucrd and so on, directly and in mem_op_eligible) and so did the short loop's write, which never crosses:
// they are out of the stall's copy, st_x1_s, where another stall holds the word all the same; the crossing (behind the size of the
// word's access), the pages and the segment fault come last. Two of three compiles at 100 MHz failed on this term. st_x1 loads the
// second part's registers, as before. Check "P2I X1LAST": the two differ only beside another stall.
wire        st_x1 = st_take1_nf && st_tk && st_cross;                                                                // (limlast)
// synthesis translate_off
wire        st_take1 = st_take1_nf && !gp_fault_trigger;                                                            // (limlast) the former gates
always @(posedge clk)
    if (reset_n && ({st_take, st_x1} !== {st_x2_r ? st_x2_take : st_take1, st_take1 && st_cross && !st_x2_r}))
        $fatal(1, "P2I LIMLAST MISMATCH: a direct store goes %b, before %b, its first part of two %b, before %b (second part %b, limit check %b %b, others %b)", st_take,
               st_x2_r ? st_x2_take : st_take1, st_x1, st_take1 && st_cross && !st_x2_r, st_x2_r, gp_lim_en, seg_lim_p, gp_others);
// synthesis translate_on
// P2i Lab (xhit, timing only, both cores, 2026-12-24): THE PAGE'S HIT LAST IN THE STALL OF A CROSSING STORE. Whether the sidecar TLB holds the page went through
// the page's rights, the store's other terms and the stall's OR, three gates, in front of whatever waits when the processor stalls: -4.33 ns (the
// general registers, the prefetch queue, the exception's registers). The rights come as the memory's bits now, without the hit (vipt_tlb_raw); what
// stalls if the entry is that page's (st_x1_a) and what stalls without paging (st_x1_b) are ready beside it, and the hit enters the stall's own gate.
// The same function: check "P2I XHIT" (below). +p2i_xhit_break=N (simulation only, broken versions for it): 1, the page's Dirty bit is not looked at;
// 2, nor the hit; 3, a device's page without paging is not.
logic [1:0] xhit_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_xhit_break=%d", xhit_break_sim)) xhit_break_sim = 2'd0;
// synthesis translate_on
// P2i Lab (x1late, timing only, both cores, 2026-12-25): THE CACHE'S AND THE WORD'S OWN TERMS LAST BUT ONE THERE. Whether the cache takes a write (dcache_wr_ready, behind a snoop's), and whether the
// word may ask for one (uc_data_busreq, mem_op_elig_ns: a failed protection test, a stale slot), went through the long AND of the store's other terms, one or two gates in front of st_x1_a and
// st_x1_b, and from there to all that waits when the processor stalls: 460 and 420 paths of two compiles (-4.71 ns at 110 MHz). They enter these two gates now; the store's other terms (st_x1_e)
// and the page's rights (st_x1_pa) stand beside them. The same function: check "P2I XHIT" (below; the former AND, st_x1_r0, is its reference), in every clock. +p2i_x1late_break (simulation
// only, a broken version for it): the cache is not asked.
logic x1late_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_x1late_break")) x1late_break_sim = 1'b1;
// synthesis translate_on
`Z486_KEEP_NODE wire st_x1_e  = !hardwired_off && uc_is_mem_busop && st_wr_word && !mem_is_io && sidecar_valid_r && ind_linear_valid && st_xok && paging_demand_idle && !ucrd_busy &&
                                !vipt_load_slow_req_r && !rmw_store_valid && !st_x2_r;
`Z486_KEEP_NODE wire st_x1_pa = vipt_page_enabled && !vipt_tlb_raw[0] && (vipt_tlb_raw[1] || (xhit_break_sim == 2'd1)) &&
                                ((st_user && !stpost_break_sim) ? (vipt_tlb_raw[3] && vipt_tlb_raw[2]) : (vipt_tlb_raw[3] || !CR0[16]));
`Z486_KEEP_NODE wire st_x1_a  = st_x1_e && st_x1_pa && mem_op_elig_ns && uc_data_busreq && (dcache_wr_ready || x1late_break_sim);
`Z486_KEEP_NODE wire st_x1_b  = st_x1_e && !vipt_page_enabled && !((st_dev_iss || st_dev_exe) && (xhit_break_sim != 2'd3)) && mem_op_elig_ns && uc_data_busreq && (dcache_wr_ready || x1late_break_sim);
// synthesis translate_off
wire        st_x1_r0 = !hardwired_off && mem_op_elig_ns && uc_data_busreq && uc_is_mem_busop && st_wr_word && !mem_is_io &&
                       sidecar_valid_r && ind_linear_valid && st_xok && paging_demand_idle && !ucrd_busy &&
                       !vipt_load_slow_req_r && !rmw_store_valid && dcache_wr_ready && !st_x2_r;
wire        st_x1_rest = st_x1_r0 && st_postable;
// synthesis translate_on
logic [1:0] x1last_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_x1last_break=%d", x1last_break_sim)) x1last_break_sim = 2'd0;
// synthesis translate_on
// P2i Lab (xflt, timing, 2026-12-20): nor the fault of the store itself: the segment check's answer, the latest signal of the clock, stood
// in front of the whole processor's stall by this term alone. A crossing store that faults now holds its word in the fault's clock, as
// one that a page fault stops does: the word does not run, its second part is not loaded (st_x1), and the fault's routine comes as
// before. (gp_early, the faults that registers alone give, is 0 in z486.sv: they hold the word too.) Check "P2I X1LAST". Tests: p2i_oldflt, p2i_xstore.
logic       xflt_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_xflt_break")) xflt_break_sim = 1'b1;       // (a broken version for the check: no fault is looked at)
// synthesis translate_on
wire        st_x1_s = st_cross && st_pg_any && (x1last_break_sim != 2'd1) && (st_x1_b || (st_x1_a && (vipt_tlb_hit || (xhit_break_sim == 2'd2)))) &&
                      !(gp_early && !xflt_break_sim);                                                     // (xhit: st_x1_rest)
// synthesis translate_off
longint     p2i_xht_n [0:2] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if ((st_x1_b || (st_x1_a && (vipt_tlb_hit || (xhit_break_sim == 2'd2)))) !== st_x1_rest)
        $fatal(1, "P2I XHIT MISMATCH: a crossing store's first part goes by the page %b, before %b (paging %b hit %b bits %b, level %0d, device page %b%b)",
               !st_x1_rest, st_x1_rest, vipt_page_enabled, vipt_tlb_hit, vipt_tlb_raw, pg_cpl, st_dev_iss, st_dev_exe);
    if (st_x1_a && vipt_tlb_hit) p2i_xht_n[0] <= p2i_xht_n[0] + 1;
    if (st_x1_a && !vipt_tlb_hit) p2i_xht_n[1] <= p2i_xht_n[1] + 1;
    if (st_x1_b) p2i_xht_n[2] <= p2i_xht_n[2] + 1;
end
final $display("[data_access] xhit coverage: writes that the page allows %0d, not the entry's page %0d, without paging %0d", p2i_xht_n[0], p2i_xht_n[1], p2i_xht_n[2]);
// P2I X1LAST (2026-12-18; x1cross 2026-12-20): the stall's copy is st_x1 in every clock without another stall
wire        p2i_x1_other = stall_wio || stall_x87_direct || stall_invlpg || stall_rmw_probe || stall_ucrd || (mem_op_elig_ns && !mem_op_eligible);
int         p2i_x1l_n = 0, p2i_x1l_o = 0, p2i_x1l_f = 0, p2i_x1l_e = 0;
always @(posedge clk)
    if (reset_n && (^{st_x1, st_x1_s, p2i_x1_other} !== 1'bx)) begin
        if (st_x1) p2i_x1l_n <= p2i_x1l_n + 1;
        if (st_x1_s && !st_x1) p2i_x1l_o <= p2i_x1l_o + 1;
        if (st_x1_s && gp_fault_trigger && !gp_early) p2i_x1l_f <= p2i_x1l_f + 1;                                       // (xflt)
        if (st_cross && st_pg_any && st_x1_rest && gp_early) p2i_x1l_e <= p2i_x1l_e + 1;
        if ((st_x1 !== st_x1_s) && ((!p2i_x1_other && !(st_x1_s && gp_fault_trigger && !gp_early)) || st_x1))
            $fatal(1, "P2I X1LAST MISMATCH: st_x1 %b, the stall's copy %b (pages %b%b, sidecar trusted %b, REP MOVS write %b) without another stall",
                   st_x1, st_x1_s, st_pg_iss, st_pg_exe, wsc_trust, fmv_wr_take);
        if ((rmw_store_valid && !(fast_store_accepted && !rmw_fast_x_r)) !== (rmw_store_valid && !(dcache_wr_ready && !rmw_fast_x_r)))
            $fatal(1, "P2I X1LAST MISMATCH: an RMW's store taken %b, the cache ready %b", fast_store_accepted, dcache_wr_ready);
    end
final $display("[data_access] x1last coverage: crossing stores' first parts %0d, the stall's copy beside another stall %0d, crossing stores held in their fault's clock %0d, with a fault that registers give %0d",
               p2i_x1l_n, p2i_x1l_o, p2i_x1l_f, p2i_x1l_e);
// synthesis translate_on
assign st_x1_go  = st_x1_s && (xstore_break_sim != 4'd3);
assign st_x_wait = st_x2_r && !st_x2_take;
// The pacer's misaligned-access clocks for a crossing store that paging did not split
assign xstore_cross_event = st_x2_take;
// synthesis translate_off
// P2i Lab (spre): the probe beside a yielding store is the load's D2 issue probe
// (dcache_vipt_probe_offset from issue_load_linear): no other probe source is active then.
always @(posedge clk)
    if (reset_n && fast_store_yield &&
        (ex_reprobe || vipt_replay_try || rmw_replay_try || ucrd_take || vipt_issue_rmw || ucrd_xprobe))
        $fatal(1, "P2I SPRE: a yielding store beside another probe (reprobe %0d replay %0d rmw %0d/%0d ucrd %0d)",
               ex_reprobe, vipt_replay_try, rmw_replay_try, vipt_issue_rmw, ucrd_take);
// synthesis translate_on
wire [31:0] st_phys1 = fmv_wr ? {fmv_page, ind_linear[11:0]}                                // P2i Lab (fmv)
                     : vipt_page_enabled ? {vipt_tlb_phys_addr[31:12], ind_linear[11:0]} : ind_linear;
assign st_phys = st_x2_r ? st_x2_phys_r : st_phys1;
// A crossing word at offset 3 has the same first part as before (calc_be and shift_write_data give
// byte 3 and the low byte there); a crossing dword's first part is its bytes up to the dword's end.
assign st_be = st_x2_r ? st_x2_be_r
             : st_cross ? calc_be_first(mem_eff_size, ind_linear[1:0])
             : calc_be(mem_eff_size, ind_linear[1:0]);
// P2i Lab (stdat): the RMW's result or the crossing store's second part (a direct store's data: mem_wdata)
assign fast_store_other = rmw_store_valid || (st_x2_r && paging_demand_idle);
assign fast_store_wdata = st_x2_r ? st_x2_wdata : SIGMA;
assign fast_store_off = st_x2_r ? 2'd0 : rmw_store_valid ? rmw_fast_lane_r :
                        (stdat_break_sim == 4'd1) ? 2'd0 : ind_linear[1:0];
// synthesis translate_off
// P2I STDAT: the data of a store at this port as they were placed before, against those that the cache places now.
wire [31:0] p2i_sd_old = !st_take ? (SIGMA << {rmw_fast_lane_r, 3'b000})
                       : st_x2_r ? st_x2_wdata
                       : st_cross ? split_write_first(mem_wdata, ind_linear[1:0], mem_eff_size)
                       : shift_write_data(mem_wdata, mem_eff_size, ind_linear[1:0]);
wire [31:0] p2i_sd_new = (fast_store_other ? fast_store_wdata : mem_wdata) << {fast_store_off, 3'b000};
wire [31:0] p2i_sd_m = {{8{fast_store_be[3]}}, {8{fast_store_be[2]}}, {8{fast_store_be[1]}}, {8{fast_store_be[0]}}};
always @(posedge clk)
    if (reset_n && fast_store_valid && ((p2i_sd_old & p2i_sd_m) !== (p2i_sd_new & p2i_sd_m)))
        $fatal(1, "P2I STDAT MISMATCH: direct store at %03x: %08x bytes %b, before %08x (take %b second part %b RMW %b offset %0d)",
               uc_addr, p2i_sd_new, fast_store_be, p2i_sd_old, st_take, st_x2_r, rmw_store_valid, fast_store_off);
// synthesis translate_on
always_ff @(posedge clk) begin
    if (!reset_n || q_flush || any_fault || interrupt_entry)
        st_x2_r <= 1'b0;
    else if (st_x2_r)
        st_x2_r <= !st_x2_take;
    else if (rmw_x_go) begin
        // P2i Lab (xrmw): a crossing RMW's first part is in; its next dword's bytes follow
        st_x2_r <= 1'b1;
    end
    else if (st_x1) begin
        st_x2_r <= 1'b1;
    end
end
// P2i Lab (x2free, timing only, 2026-12-20): the second part's dword and bytes too are taken in every clock without a second part, as its
// data are (xraw): they waited for "no fault, no flush", which st_x2_r alone has to know. Check "P2I X2FREE" below.
// +p2i_x2free_break (simulation only, a broken version for it): an RMW's second part takes the direct store's address.
logic x2free_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_x2free_break")) x2free_break_sim = 1'b1;
// synthesis translate_on
// P2i Lab (x2add, space only, 2026-12-23): the next double word is counted from the address at the port (an RMW's store or a direct one's,
// without a second part): one adder for both. Check "P2I X2FREE". +p2i_dasp_break=11 (simulation only, a broken version for it): a direct
// store's second part follows the last RMW's address.
wire [31:0] st_x2_src = x2free_break_sim ? st_phys1 : (dasp_break_sim == 4'd11) ? rmw_fast_phys_r : fast_store_phys;
always_ff @(posedge clk)
    if (!st_x2_r) begin
        st_x2_phys_r <= {st_x2_src[31:12], st_x2_src[11:2] + 10'd1, 2'b00};       // (x2add)
        st_x2_be_r <= rmw_store_valid ? ((xrmw_break_sim == 4'd1) ? 4'b0000 : calc_be_second(rmw_fast_size_r, rmw_fast_lane_r))
                                      : ((xstore_break_sim == 4'd1) ? 4'b0000 : calc_be_second(mem_eff_size, ind_linear[1:0]));
    end
// P2i Lab (stnear, timing only, 2026-12-23): A STORE'S DATA IN THE LAST GATE OF THE REGISTERS THAT TAKE THEM. The word's own source (dest_value, the
// end of the operand trees) went across the core into one gate (z486.sv mem_wdata), and from there to the L1's register, the bus's and this one,
// each with a gate of its own. What that gate adds (OPR_W, OPR_R, an x87's double word: all of them earlier) is put together first (stn_rest), and
// dest_value enters the registers' own gate: one gate and one way across less, the same value in every bit. Check "P2I STNEAR" (l1_cache.sv,
// bus_unit.sv and here: the former value in every clock). +p2i_stnear_break=N (simulation only, broken versions for it): 1, the L1 misses the word's
// own source; 2, the bus takes that source always; 3, a crossing store's second part misses the rest.
logic [1:0] stnear_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_stnear_break=%d", stnear_break_sim)) stnear_break_sim = 2'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire [31:0] stn_rest = mem_wd_rest;
assign store_wd_own  = mem_wd_own;
assign store_wd_rest = stn_rest;
`Z486_KEEP_NODE wire [31:0] stn_x2 = rmw_store_valid ? SIGMA : ((stn_rest & {32{stnear_break_sim != 2'd3}}) | ({32{mem_wd_own}} & mem_wd_dest));
// synthesis translate_off
longint p2i_stn_n [0:1] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if (stn_x2 !== (rmw_store_valid ? SIGMA : mem_wdata))
        $fatal(1, "P2I STNEAR MISMATCH: a crossing store's second part %08x, before %08x (an RMW's %b, the word's own source %b)", stn_x2,
               rmw_store_valid ? SIGMA : mem_wdata, rmw_store_valid, mem_wd_own);
    if (!st_x2_r && st_x1 && mem_wd_own)  p2i_stn_n[0] <= p2i_stn_n[0] + 1;
    if (!st_x2_r && st_x1 && !mem_wd_own) p2i_stn_n[1] <= p2i_stn_n[1] + 1;
end
final $display("[data_access] stnear coverage: crossing stores of the word's own source %0d, of another %0d", p2i_stn_n[0], p2i_stn_n[1]);
// synthesis translate_on
// P2i Lab (xraw): taken in every clock without a second part, the RMW's result in its store's clock (st_route_pre is 0 there)
always_ff @(posedge clk)
    if (!st_x2_r) begin
        st_x2_raw_r  <= stn_x2;                                                                  // (stnear)
        st_x2_off_r  <= rmw_store_valid ? rmw_fast_lane_r : ind_linear[1:0];
        st_x2_size_r <= rmw_store_valid ? rmw_fast_size_r : mem_eff_size;
        st_x2_rmw_r  <= rmw_store_valid;
    end
// synthesis translate_off
// P2I XRAW: the second part's data as the former register held them
logic [31:0] p2i_x2_ref;
logic [31:0] p2i_x2p_ref;
logic [3:0]  p2i_x2b_ref;
always @(posedge clk) begin
    if (!st_x2_r && rmw_x_go) p2i_x2_ref <= split_write_second(SIGMA, rmw_fast_lane_r, rmw_fast_size_r);
    else if (!st_x2_r && st_x1) p2i_x2_ref <= split_write_second(mem_wdata, ind_linear[1:0], mem_eff_size);
    // P2I X2FREE: the second part's dword and bytes as the former registers held them
    if (!st_x2_r && rmw_x_go) begin
        p2i_x2p_ref <= {rmw_fast_phys_r[31:12], rmw_fast_phys_r[11:2] + 10'd1, 2'b00};
        p2i_x2b_ref <= (xrmw_break_sim == 4'd1) ? 4'b0000 : calc_be_second(rmw_fast_size_r, rmw_fast_lane_r);
    end else if (!st_x2_r && st_x1) begin
        p2i_x2p_ref <= {st_phys1[31:12], st_phys1[11:2] + 10'd1, 2'b00};
        p2i_x2b_ref <= (xstore_break_sim == 4'd1) ? 4'b0000 : calc_be_second(mem_eff_size, ind_linear[1:0]);
    end
    if (reset_n && st_x2_r && ({st_x2_phys_r, st_x2_be_r} !== {p2i_x2p_ref, p2i_x2b_ref}))
        $fatal(1, "P2I X2FREE MISMATCH: the second part of a store at %08x bytes %b, before %08x %b (RMW %b)", st_x2_phys_r, st_x2_be_r,
               p2i_x2p_ref, p2i_x2b_ref, st_x2_rmw_r);
    if (reset_n && st_x2_r && (xstore_break_sim != 4'd2) && (xrmw_break_sim != 4'd2) && (st_x2_wdata !== p2i_x2_ref))
        $fatal(1, "P2I XRAW MISMATCH: the second part of a store: %08x, before %08x (RMW %b)", st_x2_wdata, p2i_x2_ref, st_x2_rmw_r);
end
// synthesis translate_on
// synthesis translate_off
// P2I XSTORE: part 2 follows part 1 of the same word: no other word presents a write meanwhile (the
// word holds), and nothing else takes the store port (an RMW's store, st_route_pre's !rmw_store_valid).
// Once part 1 is written the store is done for the program: no flush, fault or interrupt can come
// before part 2 (the word holds: uc_exec is 0, so no PREF, early CALL redirect or boundary; part 1
// needed paging idle and no slow load, and part 2 is in part 1's page). Part 2 taken in the clock of
// a flush is the word's own completion (a CALL's push, its early redirect).
always @(posedge clk)
    if (reset_n && st_x2_r && rmw_store_valid)
        $fatal(1, "P2I XSTORE: a fast RMW store while part 2 of a crossing store waits");
always @(posedge clk)
    if (reset_n && st_x2_r && !st_x2_take && (q_flush || any_fault || interrupt_entry))
        $fatal(1, "P2I XSTORE: part 2 of a crossing store dropped (flush %0d fault %0d interrupt %0d) at %08x",
               q_flush, any_fault, interrupt_entry, st_x2_phys_r);
int p2i_xs_n = 0, p2i_xs_wait = 0, p2i_xs_flush = 0, p2i_xs_line = 0;
always @(posedge clk)
    if (reset_n) begin
        if (st_x1) p2i_xs_n <= p2i_xs_n + 1;
        if (st_x1 && (ind_linear[3:2] == 2'b11)) p2i_xs_line <= p2i_xs_line + 1;
        if (st_x2_r && !st_x2_take) p2i_xs_wait <= p2i_xs_wait + 1;
        if (st_x2_r && st_x2_take && (q_flush || any_fault || interrupt_entry)) p2i_xs_flush <= p2i_xs_flush + 1;
    end
final $display("[data_access] xstore coverage: crossing direct stores %0d (%0d across a line), part-2 wait clocks %0d, part 2 beside a flush %0d",
               p2i_xs_n, p2i_xs_line, p2i_xs_wait, p2i_xs_flush);
// P2I XRMW: a crossing RMW's first part comes with the crossing-store port free, in a clock its delay
// slot holds (no boundary, flush or fault: its part 2 is then written as a crossing store's, P2I XSTORE).
always @(posedge clk)
    if (reset_n && rmw_x_go && (st_x2_r || q_flush || any_fault || interrupt_entry))
        $fatal(1, "P2I XRMW: part 1 of a crossing RMW store with part 2 pending %0d, flush %0d fault %0d interrupt %0d",
               st_x2_r, q_flush, any_fault, interrupt_entry);
// Its entry word runs once both dwords hit, or one did not.
always @(posedge clk)
    if (reset_n && rd_fast_finish && rd_fast_x_r && rd_fast_hold_r && !rd_fast_xm_r && !rd_fast_xfail_r)      // (armrmw)
        $fatal(1, "P2I XRMW: a crossing RMW's entry word ran before its dwords resolved (phase B %0d)",
               rd_fast_xb_r);
// p2i_x2_rmw: the pending part 2 is a crossing RMW's (z486.sv checks the prefetcher kill's address).
reg p2i_x2_rmw = 1'b0;
always @(posedge clk)
    p2i_x2_rmw <= reset_n && (rmw_x_go || (p2i_x2_rmw && st_x2_r && !st_x2_take));
int p2i_xr_n = 0, p2i_xr_fast = 0, p2i_xr_line = 0, p2i_xr_miss = 0, p2i_xr_other = 0, p2i_xr_reb = 0;
always @(posedge clk)
    if (reset_n) begin
        if (rd_fast_finish && rd_fast_x_r) p2i_xr_n <= p2i_xr_n + 1;
        if (rd_fast_finish && rd_fast_x_r && rd_fast_hit) p2i_xr_fast <= p2i_xr_fast + 1;
        if (rd_fast_finish && rd_fast_x_r && rd_fast_hit && (rd_fast_alo_r[3:2] == 2'b11))
            p2i_xr_line <= p2i_xr_line + 1;
        if (rd_fast_finish && rd_fast_x_r && rd_fast_xfail_r) p2i_xr_miss <= p2i_xr_miss + 1;
        if (rd_fast_finish && rd_fast_x_r && rd_fast_xm_r && !rd_fast_hit) p2i_xr_other <= p2i_xr_other + 1;
        if (rd_fast_valid_r && rd_fast_x_r && rd_fast_xb_r && !rd_fast_probed_r && i_first &&
            !rd_fast_xm_r && !rd_fast_xfail_r)
            p2i_xr_reb <= p2i_xr_reb + 1;
    end
final $display("[data_access] xrmw coverage: crossing RMW operands %0d, fast %0d (%0d across a line), a dword missed %0d, other fallbacks %0d, phase-B probe clocks %0d",
               p2i_xr_n, p2i_xr_fast, p2i_xr_line, p2i_xr_miss, p2i_xr_other, p2i_xr_reb);
// P2i Lab (xucrd) checks ("P2I XUCRD"): phase B's probe has the port to itself and no instruction
// issues beside it; no uop runs while the read waits (ucrd_xstall); phase B probes the first
// dword's next dword in its page; phase B resolves only for a crossing token; the pacer's
// misaligned-access pulse has one source a cycle.
always @(posedge clk)
    if (reset_n) begin
        if (ucrd_xprobe && (vipt_issue_load || vipt_issue_rmw || ex_reprobe || vipt_replay_try ||
                            rmw_replay_try || ucrd_take || i_issue))
            $fatal(1, "P2I XUCRD: phase B's probe beside another probe or an issue (load %0d rmw %0d reprobe %0d replay %0d rmwre %0d take %0d issue %0d)",
                   vipt_issue_load, vipt_issue_rmw, ex_reprobe, vipt_replay_try, rmw_replay_try,
                   ucrd_take, i_issue);
        if ((ucrd_xa_res || (ucrd_xb_r && !ucrd_valid_r)) && uc_exec)
            $fatal(1, "P2I XUCRD: a uop ran while a crossing read waits (valid %0d xb %0d)",
                   ucrd_valid_r, ucrd_xb_r);
        if (ucrd_xb_r && !ucrd_x87_r && (ucrd_xc_linear !== ucrd_xb_lin_r))
            $fatal(1, "P2I XBLIN MISMATCH: phase B at %08x, before %08x", ucrd_xc_linear, ucrd_xb_lin_r);
        if (ucrd_xb_r && ucrd_x87_r && (m64y_break_sim != 4'd3) && (ucrd_xc_linear !== ucrd_xb_lin_r))
            $fatal(1, "P2I XBLIN MISMATCH: phase B of an x87 operand at %08x, before %08x", ucrd_xc_linear, ucrd_xb_lin_r);
        if (ucrd_xb_r && (xucrd_break_sim != 4'd3) &&
            (ucrd_xb_lin_r != {ucrd_linear_r[31:12], ucrd_linear_r[11:2] + 10'd1, 2'b00}))
            $fatal(1, "P2I XUCRD: phase B at %08x for the read at %08x", ucrd_xb_lin_r, ucrd_linear_r);
        // (m64x: an x87 token in two phases is an aligned dword read)
        if ((ucrd_xb_r || ucrd_x_r) &&
            ((ucrd_x87_r ? ((ucrd_linear_r[1:0] != 2'b00) || (ucrd_size_r != 2'd2))
                         : !access_crosses_dword(ucrd_size_r, ucrd_linear_r[1:0])) ||
             ((ucrd_linear_r[11:2] == 10'h3FF) && !ucrd_iss_r)))      // (m64y: a read at the issue is dropped there)
            $fatal(1, "P2I XUCRD: a crossing token for the read at %08x size %0d x87 %0d",
                   ucrd_linear_r, ucrd_size_r, ucrd_x87_r);
        if ((ucrd_hit && ucrd_xb_r && !ucrd_x87_r) + vipt_xm_r + (rd_fast_finish && rd_fast_x_r && rd_fast_hit) > 1)
            $fatal(1, "P2I XUCRD: two misaligned-access pulses in one cycle");
    end
// coverage: crossing microcode reads taken, fast (both dwords hit; across a line), a first dword
// missed, a second dword missed, phase-B clocks without a probe
longint p2i_xu_n = 0, p2i_xu_fast = 0, p2i_xu_line = 0, p2i_xu_amiss = 0, p2i_xu_bmiss = 0, p2i_xu_wait = 0;
always @(posedge clk)
    if (reset_n) begin
        if (ucrd_take && ucrd_cross_now) p2i_xu_n <= p2i_xu_n + 1;
        if (ucrd_hit && ucrd_xb_r && !ucrd_x87_r) p2i_xu_fast <= p2i_xu_fast + 1;
        if (ucrd_hit && ucrd_xb_r && !ucrd_x87_r && (ucrd_linear_r[3:2] == 2'b11)) p2i_xu_line <= p2i_xu_line + 1;
        if (ucrd_xa_res && !ucrd_hit_raw && !ucrd_x87_r) p2i_xu_amiss <= p2i_xu_amiss + 1;
        if (ucrd_valid_r && ucrd_xb_r && !ucrd_hit_raw && !ucrd_x87_r) p2i_xu_bmiss <= p2i_xu_bmiss + 1;
        if (ucrd_xb_r && !ucrd_valid_r && !(ucrd_xprobe && dcache_vipt_probe_direct_accepted))
            p2i_xu_wait <= p2i_xu_wait + 1;
    end
final $display("[data_access] xucrd coverage: crossing microcode reads %0d, fast %0d (%0d across a line), first dword missed %0d, second dword missed %0d, phase-B clocks without a probe %0d",
               p2i_xu_n, p2i_xu_fast, p2i_xu_line, p2i_xu_amiss, p2i_xu_bmiss, p2i_xu_wait);
// P2i Lab (m64x) coverage: x87 m64 first reads taken in two phases, both dwords hit (the high one in
// the next line), the low dword missed, the high dword missed
longint p2i_mx_n = 0, p2i_mx_fast = 0, p2i_mx_line = 0, p2i_mx_amiss = 0, p2i_mx_bmiss = 0;
always @(posedge clk)
    if (reset_n) begin
        if (ucrd_take && ucrd_x87w_now) p2i_mx_n <= p2i_mx_n + 1;
        if (ucrd_x87w_hit) p2i_mx_fast <= p2i_mx_fast + 1;
        if (ucrd_x87w_hit && (ucrd_linear_r[3:2] == 2'b11)) p2i_mx_line <= p2i_mx_line + 1;
        if (ucrd_xa_res && !ucrd_hit_raw && ucrd_x87_r) p2i_mx_amiss <= p2i_mx_amiss + 1;
        if (ucrd_valid_r && ucrd_xb_r && !ucrd_hit_raw && ucrd_x87_r) p2i_mx_bmiss <= p2i_mx_bmiss + 1;
    end
final $display("[data_access] m64x coverage: x87 m64 reads in two phases %0d, both hit %0d (%0d across a line), low dword missed %0d, high dword missed %0d",
               p2i_mx_n, p2i_mx_fast, p2i_mx_line, p2i_mx_amiss, p2i_mx_bmiss);
// +p2i_xucrd_wait=N: from phase A's hit, phase B's probe waits N clocks (ucrd_xwait_sim)
logic [3:0] ucrd_xw_cnt = 4'd0;
always @(posedge clk)
    if (ucrd_xa_res && ucrd_hit_raw) begin
        ucrd_xw_cnt <= xucrd_wait_sim;
        ucrd_xwait_sim <= (xucrd_wait_sim != 4'd0);
    end else if (ucrd_xw_cnt != 4'd0) begin
        ucrd_xw_cnt <= ucrd_xw_cnt - 4'd1;
        ucrd_xwait_sim <= (ucrd_xw_cnt != 4'd1);
    end
// synthesis translate_on
assign ucrd_slow_submit = ucrd_slow_req_r && !mem_servicing && !fmv_wr;      // P2i Lab (fmv)


// P2i Lab (ucfree): the address that the token's registers take, the word's (a microcode read, an x87 operand's demand read) or D2's. A read
// that goes to paging whatever happens, because it crosses two dwords (an x87 operand's) or its page, takes no token, and the x87 instruction
// behind it may issue beside it and take one. Nor does a word that may not run (mem_op_elig_ns: a dead slot's, one left behind the end of
// an instruction, one held off by a direct load); a hold that stalls (the rest of mem_op_eligible) lets no instruction issue.
// +p2i_ucfree_break=1, 2 (simulation only, broken versions for the check): the crossing, that word not looked at.
logic [1:0] ucfree_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_ucfree_break=%d", ucfree_break_sim)) ucfree_break_sim = 2'd0;
// synthesis translate_on
wire ucfree_w0 = (ucrd_uc_read || x87_direct_mem_req) && (mem_op_elig_ns || (ucfree_break_sim == 2'd2)) &&
                 (!ucrd_cross_now || ucrd_xok_now || (ucfree_break_sim == 2'd1));
wire ucfree_w  = ucfree_w0 && !((ucrd0_break_sim == 4'd1) && ucrd_valid_r && !ucrd_hit_raw) && (ucrd0_break_sim != 4'd2);
// synthesis translate_off
longint p2i_uf_n = 0;
always @(posedge clk) if (reset_n) begin
    if ((x87_iss_taken && (ucfree_w0 || ucrd_busy)) || (ucrd_take && (!ucfree_w0 || ucrd_busy)))
        $fatal(1, "P2I UCFREE MISMATCH: an x87 operand taken at its issue %b (the word %03x reads memory %b, by a token %b, a token in flight %b), a word's read taken %b (may run %b, address %b, holds aside %b, stall %b)",
               x87_iss_taken, uc_addr, ucrd_uc_read || x87_direct_mem_req, ucfree_w0, ucrd_busy, ucrd_take, mem_op_eligible, ind_linear_valid, mem_op_elig_ns, stall);
    if (x87_iss_taken && (ucrd_uc_read || x87_direct_mem_req)) p2i_uf_n <= p2i_uf_n + 1;
end
final $display("[data_access] ucfree coverage: x87 operands taken at the issue beside a word's read %0d", p2i_uf_n);
// synthesis translate_on
// P2i Lab (easel, timing only, 2026-12-23): the token's address from the pieces of the issue's (address_unit.sv), as the probe's and the
// preread's have it: this choice stood behind their last gate. Check "P2I EASEL" (simulation). +p2i_uclin_break (simulation only, a broken
// version for it): a ModR/M address is lost.
logic uclin_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_uclin_break")) uclin_break_sim = 1'b1;
// synthesis translate_on
// (isslin: its bits 15:0; a word's bits 31:16 are ind_linear's, the issuing instruction's come a clock later from lin_iss)
(* keep *) wire        ul_ea  = !ucfree_w && iml_ea;
(* keep *) wire [15:0] ul_oth = ucfree_w ? ind_linear[15:0] : iml_oth[15:0];
wire [15:0] ucrd_linear_d = {({14{ul_ea && !uclin_break_sim}} & iml_m[15:2]) | ul_oth[15:2], ucfree_w ? ind_linear[1:0] : ild_low};          // (lanelo)
wire        ucrd_ld       = !ucrd_busy || ((ucrd0_break_sim == 4'd1) && ucrd_valid_r && !ucrd_hit_raw);
// synthesis translate_off
always @(posedge clk)
    if (reset_n && (ucrd_linear_d !== (ucfree_w ? ind_linear[15:0] : {issue_load_linear[15:2], issue_load_low})))
        $fatal(1, "P2I EASEL MISMATCH: a read's address %04x, before %04x (of a word %b)", ucrd_linear_d,
               ucfree_w ? ind_linear[15:0] : {issue_load_linear[15:2], issue_load_low}, ucfree_w);
// synthesis translate_on
// Microcode read token: probe in the RD cycle, resolve the next. A miss
// (TLB, permission, VGA aperture, cache) enters paging from the token, which
// writes OPR_R; every uop waits until it does.
always_ff @(posedge clk) begin
    if (!reset_n) begin
        ucrd_valid_r <= 1'b0;
        ucrd_tlbok_r <= 1'b0;
        ucrd_iss_r <= 1'b0;
        ucl_lo_r <= 16'd0;                     // (isslin)
        ucl_hi_r <= 16'd0;
        ucrd_size_r <= 2'd0;
        ucrd_cpl_r <= 2'd0;
        ucrd_x87_r <= 1'b0;
        ucrd_phys_ok_r <= 1'b0;
        // synthesis translate_off
        p2i_op_uc <= 32'd0;                    // (onephys)
        // synthesis translate_on
        ucrd_slow_req_r <= 1'b0;
        ucrd_slow_wait_r <= 1'b0;
        ucrd_held_r <= 1'b0;
        // synthesis translate_off
        ucrd_held_data_r <= 32'd0;             // (xpair)
        // synthesis translate_on
        ucrd_strict_r <= 1'b0;
        ucrd_fill_wait_r <= 1'b0;
        ucrd_x_r <= 1'b0;                      // P2i Lab (xucrd)
        ucrd_xb_r <= 1'b0;
        // synthesis translate_off
        ucrd_xa_r <= 32'd0;                    // (xpair)
        // synthesis translate_on
        // synthesis translate_off
        ucrd_xb_lin_r <= 32'd0;                // (xblin)
        // synthesis translate_on
        ucrd_xw_r <= 1'b0;                     // P2i Lab (m64y)
    end else begin
        ucrd_xw_r <= (ucrd_take && ucrd_x87w_now && x87_wide_fast) || (x87_iss_taken && x87_iss_wide);     // P2i Lab (m64y)
        // P2i Lab (xucrd): phase B's probe resolves in the next cycle, as a take's
        ucrd_valid_r <= ucrd_take || (ucrd_xprobe && dcache_vipt_probe_direct_accepted) || x87_iss_taken;
        ucrd_iss_r <= x87_iss_taken;           // P2i Lab (xrd1)
        if (ucrd_held_commit)
            ucrd_held_r <= 1'b0;
        if (ucrd_hit_hold) begin
            ucrd_held_r <= 1'b1;
            // synthesis translate_off
            ucrd_held_data_r <= ucrd_hit_data; // (xpair)
            // synthesis translate_on
        end
        // The read's translation was known good, or its next word writes only scratch state
        // (str-p1); ucrd_take stays the last AND.
        // P2i Lab (xucrd): phase B's translation is phase A's (same page), which hit
        ucrd_tlbok_r <= (ucrd_take &&
                         ((sidecar_valid_r && (sidecar_page == ind_linear[31:12]) &&
                           !vipt_tlb_is_vga_mem &&
                           (!vipt_page_enabled ||
                            (vipt_tlb_hit && ((pg_cpl != 2'd3) || vipt_tlb_user)))) ||
                          ucrd_next_scratch)) ||
                        (ucrd_xprobe && dcache_vipt_probe_direct_accepted);
        // P2i Lab (ucfree, timing only, 2026-12-22): the token's address, size, level and kind say nothing without a token in flight (ucrd_busy,
        // see ucrd0): they are loaded in every such clock, from the word's address if the word reads memory, else from the instruction in D2
        // (an x87 operand's); no token is taken beside another one. It waited for the issue of the x87 load (the flags of a jump, the
        // stalls) and for the L1. Checks "P2I UCRD0" (the token in flight) and "P2I UCFREE" (an x87 operand's take beside a word's
        // read). +p2i_ucrd0_break=2 (simulation only, a broken version for the first): from D2 also when the word reads memory.
        ucl_hi_r <= ucrd_ld ? ind_linear[31:16] : (isslin_break_sim == 4'd2) ? ucl_hi_r : ucrd_linear_r[31:16];      // (isslin)
        if (ucrd_ld) begin
            ucl_lo_r <= ucrd_linear_d;                            // (easel)
            ucrd_size_r <= ucfree_w ? ucrd_size_now : 2'd2;
            // P2i Lab (xrdcpl): an x87 operand read at its issue: the level of its own instruction, not of the word in EX (the last one of the instruction
            // in front, which has the supervisor's right behind a descriptor's read: MOV Sreg, LAR, IRETD ...; that let level 3 read a supervisor page)
            ucrd_cpl_r <= (ucfree_w || xrdcpl_off_sim) ? pg_cpl : iss_cpl;
            ucrd_x87_r <= !ucfree_w || x87_direct_mem_req;
            ucrd_strict_r <= !ucfree_w || i_first || x87_direct_mem_req;
        end
        if (ucrd_take) begin
            // P2i Lab (xucrd): a take that crosses passed ucrd_xok_now
            // (m64x: and an x87 m64 load's aligned first read takes both dwords)
            ucrd_x_r <= ucrd_cross_now || ucrd_x87w_now;
            ucrd_xb_r <= 1'b0;
            // synthesis translate_off
            ucrd_xb_lin_r <= (xucrd_break_sim == 4'd3) ? {ind_linear[31:2], 2'b00}      // (xblin)
                           : {ind_linear[31:12], ind_linear[11:2] + 10'd1, 2'b00};
            // synthesis translate_on
        end
        // P2i Lab (xrd1): an x87 operand read at its issue, with the D2 address (its byte lane as a D2 load's; ucfree: loaded above)
        if (x87_iss_taken) begin
            ucrd_x_r <= x87_iss_wide;          // P2i Lab (m64y)
            ucrd_xb_r <= 1'b0;
        end
        // P2i Lab (xucrd): phase A's hit keeps the first dword; phase B then probes the next one
        if (ucrd_xa_res && (ucrd_iss_r ? x87_iss_xgo : ucrd_hit_raw)) begin        // (m64y)
            // synthesis translate_off
            ucrd_xa_r <= dcache_vipt_resolve_data;                     // (xpair)
            // synthesis translate_on
            ucrd_xb_r <= 1'b1;
        end
        // P2i Lab (m64y): phase B's address, also for a token begun at the issue; that one is dropped when it cannot go on
        // synthesis translate_off
        if (ucrd_xw_r)
            ucrd_xb_lin_r <= ucrd_xc_linear;   // (xblin)
        // synthesis translate_on
        if (ucrd_xa_res && ucrd_iss_r && !x87_iss_xgo) begin
            ucrd_valid_r <= 1'b0;
            ucrd_x_r <= 1'b0;
        end
        // synthesis translate_off
        if ((xucrd_break_sim == 4'd4) && ucrd_xb_r && !ucrd_valid_r && !ucrd_xprobe)
            ucrd_xa_r <= 32'd0;
        // synthesis translate_on
        // phase B's hit commits the operand (ucrd_hit)
        if (ucrd_valid_r && ucrd_xb_r && ucrd_hit_raw) begin
            ucrd_x_r <= 1'b0;
            ucrd_xb_r <= 1'b0;
        end
        // P2i Lab (xucrd): a crossing read's miss (either dword) starts no fill and enters paging
        // without a pretranslated address: paging splits the access
        // (P2i Lab, xrd1: a read at the issue is dropped, unless its line fill started: x87fill)
        if (ucrd_valid_r && !ucrd_hit_raw && (!ucrd_iss_r || (X87FILL && dcache_vipt_fill_start))) begin
            if (dcache_vipt_fill_start && !ucrd_x_r)
                ucrd_fill_wait_r <= 1'b1;
            else
                ucrd_slow_req_r <= 1'b1;
            // A DLY that passed the resolve cycle leaves its wait to the
            // uops after it.
            if (uc_bus_or_dly)
                ucrd_strict_r <= 1'b1;
            ucrd_phys_ok_r <= ucrd_translation_ok && !vipt_tlb_is_vga_mem && !ucrd_x_r;
            // synthesis translate_off
            p2i_op_uc <= vipt_resolve_phys;    // (onephys)
            // synthesis translate_on
            ucrd_x_r <= 1'b0;
            ucrd_xb_r <= 1'b0;
            if (ucrd_xw_r)                     // P2i Lab (m64y): phase B's probe of this very cycle is dropped
                ucrd_valid_r <= 1'b0;
        end
        if (ucrd_slow_submit && mem_accepted) begin
            ucrd_slow_req_r <= 1'b0;
            ucrd_slow_wait_r <= 1'b1;
        end
        if (ucrd_slow_wait_r && !mem_servicing)
            ucrd_slow_wait_r <= 1'b0;
        if (ucrd_fill_done)
            ucrd_fill_wait_r <= 1'b0;
        if (q_flush || any_fault || interrupt_entry) begin
            ucrd_valid_r <= 1'b0;
            ucrd_slow_req_r <= 1'b0;
            ucrd_slow_wait_r <= 1'b0;
            ucrd_fill_wait_r <= 1'b0;
            ucrd_x_r <= 1'b0;                  // P2i Lab (xucrd)
            ucrd_xb_r <= 1'b0;
            ucrd_xw_r <= 1'b0;                 // P2i Lab (m64y)
        end
    end
end

// synthesis translate_off
// P2I ISSLIN: bits 31:16 of the four addresses as the former registers took them, behind the address adders
reg [15:0] p2i_il_ex = 16'd0, p2i_il_rp2 = 16'd0, p2i_il_uc = 16'd0, p2i_il_rd = 16'd0;
longint    p2i_il_n [0:7] = '{default: 0};
always @(posedge clk)
    if (!reset_n) begin
        p2i_il_ex <= 16'd0; p2i_il_rp2 <= 16'd0; p2i_il_uc <= 16'd0; p2i_il_rd <= 16'd0;
    end else begin
        if (!vipt_ex_hold) p2i_il_ex <= vipt_replay_try ? vipt_load_replay_r.linear_addr[31:16] : issue_load_linear[31:16];
        if (!vipt_load_replay2_r.valid) p2i_il_rp2 <= issue_load_linear[31:16];
        if (ucrd_ld) p2i_il_uc <= ucfree_w ? ind_linear[31:16] : issue_load_linear[31:16];
        if (rd_fast_issue) p2i_il_rd <= issue_ind_linear[31:16];
        if ((vipt_load_ex_r.valid && (vipt_ex_lin[31:16] !== p2i_il_ex)) ||
            ((vipt_load_replay2_r.valid || vipt_rp_up_r) && (vipt_rp2_lin[31:16] !== p2i_il_rp2)) ||
            (ucrd_busy && (ucrd_linear_r[31:16] !== p2i_il_uc)) || (rd_fast_linear_r[31:16] !== p2i_il_rd))
            $fatal(1, "P2I ISSLIN MISMATCH: bits 31:16 of an address: EX %04x, before %04x (token %b); second place %04x, %04x (%b%b); microcode read %04x, %04x (%b); RMW %04x, %04x",
                   vipt_ex_lin[31:16], p2i_il_ex, vipt_load_ex_r.valid, vipt_rp2_lin[31:16], p2i_il_rp2, vipt_load_replay2_r.valid, vipt_rp_up_r,
                   ucrd_linear_r[31:16], p2i_il_uc, ucrd_busy, rd_fast_linear_r[31:16], p2i_il_rd);
        if (vipt_load_ex_r.valid && exl_new_r)   p2i_il_n[0] <= p2i_il_n[0] + 1;
        if (vipt_load_ex_r.valid && exl_new_r && vipt_ex_hold) p2i_il_n[1] <= p2i_il_n[1] + 1;
        if (vipt_load_ex_r.valid && !exl_new_r)  p2i_il_n[2] <= p2i_il_n[2] + 1;
        if (vipt_rp_up_r && rpl2_new_r)          p2i_il_n[3] <= p2i_il_n[3] + 1;
        if (vipt_rp_up_r && !rpl2_new_r)         p2i_il_n[4] <= p2i_il_n[4] + 1;
        if (ucrd_busy && ucrd_iss_r)             p2i_il_n[5] <= p2i_il_n[5] + 1;
        if (ucrd_busy && !ucrd_iss_r)            p2i_il_n[6] <= p2i_il_n[6] + 1;
        if (rdl_new_r)                           p2i_il_n[7] <= p2i_il_n[7] + 1;
    end
final $display("[data_access] isslin coverage: loads in EX behind their issue %0d (kept there %0d), later %0d; D2's token in the replay slot %0d, the second place's %0d; clocks of an x87 operand read behind its issue %0d, of another read %0d; RMWs %0d",
               p2i_il_n[0], p2i_il_n[1], p2i_il_n[2], p2i_il_n[3], p2i_il_n[4], p2i_il_n[5], p2i_il_n[6], p2i_il_n[7]);
// synthesis translate_on

// synthesis translate_off
always @(posedge clk)
    if (reset_n && ucrd_take && !dcache_vipt_probe_accepted)
        $fatal(1, "microcode read probe not accepted");
// synthesis translate_on

// synthesis translate_off
longint p2i_drk_n [0:1] = '{default: 0};
always @(posedge clk) if (reset_n && d2_vipt_candidate) begin
    if ({d2t_pop, d2t_ret} !== {d2_vipt_pop, d2_vipt_ret})
        $fatal(1, "P2I DRETK: a direct load's token says POP %b RET %b, the instruction's decode %b %b (opcode %02x)", d2t_pop, d2t_ret,
               d2_vipt_pop, d2_vipt_ret, i_bus.opcode);
    if (d2_vipt_pop) p2i_drk_n[0] <= p2i_drk_n[0] + 1;
    if (d2_vipt_ret) p2i_drk_n[1] <= p2i_drk_n[1] + 1;
end
final $display("[data_access] dretk coverage: clocks with a direct POP %0d, with a direct RET %0d", p2i_drk_n[0], p2i_drk_n[1]);
// synthesis translate_on
// synthesis translate_off
// P2i Lab: str-p1 bookkeeping for z486.sv's check "P2I STRRD MISMATCH" and the coverage line.
// p2i_strrd_only_r: the read probed last cycle lets its next word run only by the list (the
// base's rule, p2i_strrd_old, would have held it); p2i_strrd_rd_r: that read's word address.
// Both load only at a probe (and only_r is cleared by reset), so testbench register writes after
// the reset edge cannot set them.
wire       p2i_strrd_old = sidecar_valid_r && (sidecar_page == ind_linear[31:12]) &&
                           !vipt_tlb_is_vga_mem &&
                           (!vipt_page_enabled ||
                            (vipt_tlb_hit && ((pg_cpl != 2'd3) || vipt_tlb_user)));
reg        p2i_strrd_only_r = 1'b0;
reg [11:0] p2i_strrd_rd_r = 12'd0;
longint    p2i_strrd_pass_n = 0, p2i_strrd_miss_n = 0;
always @(posedge clk) begin
    if (!reset_n)
        p2i_strrd_only_r <= 1'b0;
    else
        p2i_strrd_only_r <= ucrd_take && ucrd_next_scratch && !p2i_strrd_old;
    if (ucrd_take)
        p2i_strrd_rd_r <= uc_addr;
    if (reset_n && ucrd_valid_r && p2i_strrd_only_r && uc_exec) begin
        p2i_strrd_pass_n <= p2i_strrd_pass_n + 1;
        if (!ucrd_hit)
            p2i_strrd_miss_n <= p2i_strrd_miss_n + 1;
    end
end
final $display("[data_access] strrd coverage: words run in a read's resolve cycle by the list %0d, their read missing (TLB, permission, VGA, cache) %0d",
               p2i_strrd_pass_n, p2i_strrd_miss_n);
// P2i Lab (xload) coverage: crossing tokens resolved in EX (probed, past their limit check), their
// first dwords hit (phase A), second dwords probed from the replay slot, second dwords missed,
// merges written back, merges dropped by a flush, an interrupt or a fault
longint    p2i_xl_tok_n = 0, p2i_xl_a_n = 0, p2i_xl_rp_n = 0, p2i_xl_bmiss_n = 0, p2i_xl_m_n = 0,
           p2i_xl_mdrop_n = 0;
always @(posedge clk) begin
    if (reset_n && vipt_load_ex_r.valid && !vipt_ex_limit_fault && !wb_fault) begin
        if (vipt_load_ex_probed_r && vipt_ex_xpend && !vipt_ex_xb_r)
            p2i_xl_tok_n <= p2i_xl_tok_n + 1;
        if (vipt_load_ex_probed_r && vipt_ex_xa_hit)
            p2i_xl_a_n <= p2i_xl_a_n + 1;
        if (!vipt_load_ex_probed_r && vipt_ex_xb_r && !(ex_reprobe && dcache_vipt_probe_direct_accepted))
            p2i_xl_rp_n <= p2i_xl_rp_n + 1;
        if (vipt_load_ex_probed_r && vipt_ex_xb_r && !vipt_load_ex_hit)
            p2i_xl_bmiss_n <= p2i_xl_bmiss_n + 1;
    end
    if (reset_n && vipt_xm_r) begin
        if (q_flush || wb_fault || interrupt_entry)
            p2i_xl_mdrop_n <= p2i_xl_mdrop_n + 1;
        else
            p2i_xl_m_n <= p2i_xl_m_n + 1;
    end
end
final $display("[data_access] xload coverage: crossing tokens %0d, first dword hits %0d, second dword via the replay slot %0d, second dword misses %0d, merges %0d, merges dropped %0d",
               p2i_xl_tok_n, p2i_xl_a_n, p2i_xl_rp_n, p2i_xl_bmiss_n, p2i_xl_m_n, p2i_xl_mdrop_n);
// synthesis translate_on

// Direct register loads share one token after D2.  MOVZX/MOVSX use SRCREG as
// their architectural destination in the original microcode; plain MOV uses
// DSTREG and may name AH/CH/DH/BH.  Crossing operands are admitted here so EX
// can transfer their registered address and metadata to normal paging.
// Both address sizes are eligible: address_unit has already masked a16 offsets
// and added the selected segment base before issue. Complex base+index+disp
// forms retain their separate D2 partial-sum cycle.
// A write uop and its D2 successor can overlap on the edge where paging first
// captures the write.  The store may still need a dirty-bit page walk, so it
// is not yet visible to the cache's store queue.  Accept the younger load token
// but discard that edge's speculative preread, then replay it only after paging
// releases the older request.  The load retains VIPT while cache/store-queue
// ordering sees the accepted store before the replayed lookup.
assign d2_vipt_older_store = uc_active && uc_is_write;
wire d2_vipt_plain_mov = !i_bus.has_0f &&
                         ((i_bus.opcode == 8'h8A) ||
                          (i_bus.opcode == 8'h8B));
wire d2_vipt_movx = i_bus.has_0f && i_bus.data32 &&
                    ((i_bus.opcode == 8'hB6) ||
                     (i_bus.opcode == 8'hB7) ||
                     (i_bus.opcode == 8'hBE) ||
                     (i_bus.opcode == 8'hBF));
assign d2_vipt_alu = i_bus.vipt_alu;
// P2i Lab (cmpd): a direct CMP / TEST names its register as the destination (always ModR/M.reg:
// src_reg_sel for 38/39 and 84/85), so the interlocks of an ALU load's destination protect it; it
// writes no register. An immediate form has none: destination 0 (the low byte of the captured
// immediate is a byte operand) and no destination mask.
// P2i Lab (dretk, timing only, 2026-12-20): the token's fields took "a direct POP" and "a direct RET", behind the stack's room and its
// segment. The fields count only if the instruction goes as a direct load, and such a POP or RET is a direct one: the opcode
// (registers) is enough. Check "P2I DRETK" (below). +p2i_dretk_break (simulation only, a broken version for it): a POP is not told.
logic dretk_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_dretk_break")) dretk_break_sim = 1'b1;
// synthesis translate_on
wire d2t_pop = d2_stk_pop && !dretk_break_sim;
wire d2t_ret = d2_stk_ret;
assign d2_vipt_dst = d2t_ret ? 3'd4 :
                     d2_cls.x87m ? 3'd0 :                                  // P2i Lab (dl): none
                     (d2_vipt_movx || i_bus.vipt_srcreg) ? i_bus.src_reg_sel :
                     i_bus.vipt_imm ? 3'd0 : i_bus.dst_reg_sel;
assign d2_vipt_alu_op = !i_bus.vipt_cmpf ? i_bus.decoded_alu_op :
                        i_bus.cmptest_is_cmp ? ALU_SUBT : ALU_AND;
assign d2_vipt_esp_restore = i_bus.vipt_imm ? i_bus.immediate : forwarded_esp;
assign d2_vipt_mem_size = d2t_ret ? (i_bus.data32 ? 2'd2 : 2'd1) :
                          d2_cls.x87m ? 2'd2 :                             // P2i Lab (dl): a double word whatever the code's size
                          d2_vipt_movx ? i_bus.source_size : i_bus.operand_size;
assign d2_vipt_write_size = (d2_vipt_movx || d2t_ret || d2_cls.x87m) ? 2'd2      // (dl)
                                                          : i_bus.operand_size;
wire [2:0] d2_vipt_dst_wide = (d2_vipt_write_size == 2'd0)
                            ? {1'b0, d2_vipt_dst[1:0]} : d2_vipt_dst;
assign d2_vipt_dst_onehot = (i_bus.vipt_imm || d2_cls.x87m) ? 8'h00 : (8'h01 << d2_vipt_dst_wide);      // (dl)
assign d2_vipt_result_kind = !d2_vipt_movx ? LOAD_RESULT_COPY :
    (i_bus.opcode[3] ? LOAD_RESULT_SIGN_EXTEND : LOAD_RESULT_ZERO_EXTEND);
// MOV AL/eAX,moffs shares MOV r,m's recipe; its address is the immediate.
// A ModR/M load has an earlier AGU cycle in which IND takes the ordinary
// segment-limit check; a moffs literal reaches IND on the edge that launches
// the direct token. So only a flat DS (protected mode, page-granular,
// 4 GB limit, not expand-down), where no contained access can violate the
// limit, takes the direct path; others keep the ROM path's precise check.
wire d2_vipt_moffs = !i_bus.has_0f && i_bus.has_moffs &&
                     ((i_bus.opcode == 8'hA0) || (i_bus.opcode == 8'hA1)) &&
                     pe && (i_bus.mem_seg == SEG_DS) && ds_flat;
// POP r is a direct load at the stack address. Its first ROM word still
// executes for its ESP write (its read is suppressed); like moffs, the
// address reaches IND on the token's launch edge, so only a flat 32-bit SS
// takes this path. POP ESP keeps the ROM path.
// P2i Lab: the opcode parts named, for the candidate below (timing study 5, stk5-1); z486.sv's
// ss_direct16 rebuilt from its two parts.
wire ss_direct16 = ss_direct16_pre && ss16_room_esp;
wire d2_flat_ss32 = pe && ss_flat32;
wire d2_stk_pop = !i_bus.has_0f && (i_bus.opcode[7:3] == 5'b01011) &&
                  (i_bus.opcode[2:0] != 3'd4) && i_bus.stack_op;
wire d2_stk_ret = !i_bus.has_0f && ((i_bus.opcode == 8'hC3) || (i_bus.opcode == 8'hC2)) &&
                  i_bus.stack_op;
assign d2_vipt_pop = d2_stk_pop && (d2_flat_ss32 || ss_direct16);
// A 32-bit near RET is a direct load of its target: on writeback the load
// port writes ESP (ESP + 4 + imm16) and the target redirects the front end,
// as the hardware branch uStep does; its ROM words do not execute.
// (P2i Lab: d2_flat_ss32 and d2_stk_ret are above.)
assign d2_vipt_ret = d2_stk_ret && ((i_bus.data32 && d2_flat_ss32) || ss_direct16);
// P2i Lab: on a 16-bit stack SP wraps at 16 bits and the upper half of ESP stays; a 16-bit
// RET pops a word.
// P2i Lab (retsum, space only, 2026-12-23): one sum for both stacks: a direct RET on a flat 32-bit stack always pops a double word
// (d2_vipt_ret), and on a 16-bit stack the upper half is ESP's own. Check "P2I RETSUM MISMATCH" (simulation, a direct RET in D2).
// +p2i_dasp_break=2 (simulation only, a broken version for it): a 16-bit RET pops four bytes.
wire        d2_ret_4   = i_bus.data32 || (dasp_break_sim == 4'd2);
wire [31:0] d2_ret_sum = forwarded_esp + {16'd0, i_bus.immediate[15:0] & {16{i_bus.opcode == 8'hC2}}} + {29'd0, d2_ret_4, !d2_ret_4, 1'b0};
assign d2_ret_esp = {d2_flat_ss32 ? d2_ret_sum[31:16] : forwarded_esp[31:16], d2_ret_sum[15:0]};
// synthesis translate_off
wire [15:0] p2i_ret_sp16 = forwarded_esp[15:0] + (i_bus.data32 ? 16'd4 : 16'd2) + ((i_bus.opcode == 8'hC2) ? i_bus.immediate[15:0] : 16'd0);
wire [31:0] p2i_ret_old  = d2_flat_ss32 ? (forwarded_esp + 32'd4 + ((i_bus.opcode == 8'hC2) ? {16'd0, i_bus.immediate[15:0]} : 32'd0))
                                        : {forwarded_esp[31:16], p2i_ret_sp16};
always @(posedge clk)
    if (reset_n && d2_vipt_candidate && d2_vipt_ret && (^p2i_ret_old !== 1'bx) && (d2_ret_esp !== p2i_ret_old))
        $fatal(1, "P2I RETSUM MISMATCH: a return leaves ESP at %08x, before %08x (opcode %02x, 32 bits %b, flat stack %b)", d2_ret_esp,
               p2i_ret_old, i_bus.opcode, i_bus.data32, d2_flat_ss32);
// synthesis translate_on
// A direct access skips the microcode's segment check; one whose segment is
// not readable (a null selector) takes the ROM path, which faults.
wire d2_seg_readable = !pe || vm || (i_bus.mem_seg < 4'd6 && seg_readable[i_bus.mem_seg[2:0]]);
// P2i Lab: the same function with the 16-bit stack forms split off (timing study 5, stk5-1, with
// its review's fixes). With D = ss_direct16 = ss_direct16_pre && ss16_room_esp,
// d2_vipt_pop || d2_vipt_ret = (pop && flat) || (ret && data32 && flat) || ((pop || ret) && D), so
// the old S && K && N && Q && (F || M || pop' || ret') is S && (x0 || (y0 && ss16_room_esp)) with
// x0 = KNQ && (F || M || pop && flat || ret && data32 && flat), y0 = KNQ && (pop || ret) &&
// ss_direct16_pre. Neither needs ESP and both are kept nodes, so the ESP compare and
// d2_seg_readable meet them at the last LUT. Checked below ("P2I STKSS MISMATCH (cand)").
// P2i Lab (d2pre, timing only, 2026-12-17): the opcode's part comes from registers loaded with the instruction (d2_cls,
// z486_pkg.sv issue_class); the same check compares.
wire d2_cand_ok = !hardwired_off && !single_step;
// P2i Lab (dlreq, timing only, the Fast core, 2026-12-25): THE X87'S PORT STRAIGHT TO THE CHOICE. An x87 m32 form does not go as a direct load while a request to the x87's port stands
// (dcache_rq_x87, paging_unit.sv). That went into the x87 unit's answer (dl_mode), then into this choice: three gates and two ways of 1.5 ns in front of the issue and of all that it loads, the front
// of 1000 paths of a compile (-4.77 ns at 110 MHz). It enters the choice's last gate now; the other forms (d2_cand_xa) and the x87's own answer (d2_cand_xl) stand beside it. The same function: check
// "P2I DLREQ", and the base's own below ("P2I STKSS"). +p2i_dlreq_break (simulation only, a broken version for them): the request is not asked.
logic dlreq_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_dlreq_break")) dlreq_break_sim = 1'b1;
// synthesis translate_on
`Z486_KEEP_NODE wire d2_cand_xa = d2_cand_ok && (d2_cls.x0_mem || (d2_cls.x0_moffs && pe && ds_flat) || (d2_cls.x0_stk32 && pe && ss_flat32));
`Z486_KEEP_NODE wire d2_cand_xl = d2_cand_ok && d2_cls.x87m && dl_mode;                                  // P2i Lab (dl)
`Z486_KEEP_NODE wire d2_cand_x0 = d2_cand_xa || (d2_cand_xl && (!dl_rq || dlreq_break_sim));
// synthesis translate_off
longint p2i_dlr_n [0:1] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if (d2_cand_x0 !== (d2_cand_ok && (d2_cls.x0_mem || (d2_cls.x0_moffs && pe && ds_flat) || (d2_cls.x87m && dl_mode && !dl_rq) || (d2_cls.x0_stk32 && pe && ss_flat32))))
        $fatal(1, "P2I DLREQ MISMATCH: a direct load in D2 %b, before %b (an x87 form %b, the x87's answer %b, a request to its port %b)", d2_cand_x0, !d2_cand_x0, d2_cls.x87m, dl_mode, dl_rq);
    if (d2_cand_xl && dl_rq)  p2i_dlr_n[0] <= p2i_dlr_n[0] + 1;
    if (d2_cand_xl && !dl_rq) p2i_dlr_n[1] <= p2i_dlr_n[1] + 1;
end
final $display("[data_access] dlreq coverage: clocks in which an x87 form in D2 waits for a request to the x87's port %0d, in which it may go %0d", p2i_dlr_n[0], p2i_dlr_n[1]);
// synthesis translate_on
`Z486_KEEP_NODE wire d2_cand_y0 = d2_cand_ok && d2_cls.y0_stk && ss_direct16_pre;
assign d2_cand_sx0 = d2_seg_readable && d2_cand_x0;
assign d2_cand_sy0 = d2_seg_readable && d2_cand_y0;
assign d2_vipt_candidate = d2_cand_sx0 || (d2_cand_sy0 && ss16_room_esp);
// synthesis translate_off
// P2i Lab: check of stk5-1 here ("P2I STKSS MISMATCH (cand)"), every edge with reset_n high:
// d2_vipt_candidate, d2_vipt_pop and d2_vipt_ret must equal the base's expressions, verbatim, on
// the same inputs, with ss_direct16 written out as ss_direct16_pre && ss16_room_esp (z486.sv's
// (room) and (direct16) parts tie that to the base's ss_direct16, its (flat) part ties
// ss_flat32 / ds_flat to the base's ANDs of desc_cache).
wire p2i_stkc_pop_old = !i_bus.has_0f && (i_bus.opcode[7:3] == 5'b01011) &&
                        (i_bus.opcode[2:0] != 3'd4) && i_bus.stack_op &&
                        ((pe && ss_flat32) || (ss_direct16_pre && ss16_room_esp));
wire p2i_stkc_ret_old = !i_bus.has_0f && ((i_bus.opcode == 8'hC3) || (i_bus.opcode == 8'hC2)) &&
                        i_bus.stack_op &&
                        ((i_bus.data32 && (pe && ss_flat32)) || (ss_direct16_pre && ss16_room_esp));
wire p2i_stkc_cand_old = d2_seg_readable && !hardwired_off &&
                         (i_bus.rep_lock == PREFIX_NOREPLOCK) &&
                         (((d2_vipt_plain_mov || d2_vipt_movx || d2_vipt_alu) &&
                           i_bus.has_modrm && (i_bus.modrm[7:6] != 2'b11) &&
                           !i_bus.has_moffs && !i_bus.stack_op) ||
                          d2_vipt_moffs || p2i_stkc_pop_old || p2i_stkc_ret_old || (d2_cls.x87m && dl_mode && !dl_rq)) &&      // (dl, dlreq)
                         !single_step;
always @(posedge clk)
    if (reset_n && (^{p2i_stkc_cand_old, p2i_stkc_pop_old, p2i_stkc_ret_old} !== 1'bx) &&
        ({d2_vipt_candidate, d2_vipt_pop, d2_vipt_ret} !==
         {p2i_stkc_cand_old, p2i_stkc_pop_old, p2i_stkc_ret_old}))
        $fatal(1, "P2I STKSS MISMATCH (cand): candidate %0d old %0d, pop %0d old %0d, ret %0d old %0d (op %02x 0f %0d stack %0d d32 %0d pe %0d flat %0d pre %0d room %0d x0 %0d y0 %0d hwoff %0d step %0d)",
               d2_vipt_candidate, p2i_stkc_cand_old, d2_vipt_pop, p2i_stkc_pop_old,
               d2_vipt_ret, p2i_stkc_ret_old, i_bus.opcode, i_bus.has_0f, i_bus.stack_op,
               i_bus.data32, pe, ss_flat32, ss_direct16_pre, ss16_room_esp, d2_cand_x0,
               d2_cand_y0, hardwired_off, single_step);
// synthesis translate_on
// A direct load or RMW waits while an older microcode read resolves or misses:
// its own miss must not reach paging (and OPR_R) ahead of the older read.
// P2i Lab: behind a write uop the load waited in D2 (its probe would have been discarded: the
// write owned the cache's read port and may still need paging). spre: it issues beside the write,
// which yields the read port when it takes the direct store port (see fast_store_yield).
// spre2: in the L1's first S_SPRE cycle (spre_c1_r) not behind a write uop: that write cannot be
// accepted there (S_SPRE takes no request), so its yield would cost the cycle for nothing.
// P2i Lab (xload): nor beside a crossing token that may read its second dword (vipt_ex_xpend, as in
// d2_vipt_pipe_ready; z486.sv's d2_vipt_issue_ready looks only at the EX token's probe).
// P2i Lab (d2pre, timing only, 2026-12-17): ucrd_route_pre0 (a microcode or x87 read takes the probe port in this very clock)
// was asked here too. It waits for the address in IND, and it is never set in a clock in which an instruction can issue: the
// word in EX is then an instruction's last one, a direct load's first one or a Jcc's uStep, the word behind an instruction's last
// one, or none, and no such word reads memory. Check "P2I ISSRD" (z486.sv: no read of that kind in a clock with pb_slot).
assign d2_load_ok = dcache_vipt_probe_ready && !ucrd_busy &&
                    !vipt_load_replay_r.valid && !vipt_load_slow_busy && !rmw_fast_active_r &&
                    (!vipt_ex_xpend || (xload_break_sim == 4'd2)) &&
                    !(d2_vipt_older_store && (spre_off_sim || spre_c1_r)) &&
                    (!d2_cls.x87m || dl_room);                                        // P2i Lab (dl)
assign d2_vipt_load = d2_vipt_candidate && d2_load_ok;
assign d2_vipt_rmw_candidate = d2_seg_readable && d2_cand_ok && d2_cls.rmw;
// synthesis translate_off
// "P2I D2PRE MISMATCH (rmw)": the former expression of the fast read-modify-write candidate
wire d2_vipt_rmw_opcode = ((i_bus.opcode == 8'hF6) ||
                            (i_bus.opcode == 8'hF7))
                         ? ((i_bus.modrm[5:3] == 3'b010) ||
                            (i_bus.modrm[5:3] == 3'b011))
                         : (((i_bus.opcode == 8'hFE) ||
                             (i_bus.opcode == 8'hFF)) &&
                            ((i_bus.modrm[5:3] == 3'b000) ||
                             (i_bus.modrm[5:3] == 3'b001)));
wire p2i_rmw_cand_old = d2_seg_readable && !hardwired_off &&
                           (i_bus.ucode_action == RECIPE_ACTION_RMW_FAST) &&
                           (((i_bus.opcode == 8'hF6) ||
                             (i_bus.opcode == 8'hF7) ||
                             (i_bus.opcode == 8'hFE) ||
                             (i_bus.opcode == 8'hFF))
                                ? d2_vipt_rmw_opcode : 1'b1) &&
                           (i_bus.rep_lock == PREFIX_NOREPLOCK) &&
                           i_bus.has_modrm &&
                           (i_bus.modrm[7:6] != 2'b11) &&
                           !i_bus.has_moffs && !i_bus.stack_op &&
                           !single_step;
always @(posedge clk)
    if (reset_n && (^p2i_rmw_cand_old !== 1'bx) && (d2_vipt_rmw_candidate !== p2i_rmw_cand_old))
        $fatal(1, "P2I D2PRE MISMATCH (rmw): candidate %b, before %b (op %02x modrm %02x)", d2_vipt_rmw_candidate,
               p2i_rmw_cand_old, i_bus.opcode, i_bus.modrm);
// synthesis translate_on
assign d2_vipt_rmw = d2_vipt_rmw_candidate &&
                     dcache_vipt_probe_ready && !spre_c1_r && !ucrd_busy &&
                     !vipt_load_replay_r.valid && !vipt_load_slow_busy &&
                     // The retiring WR_FAST owns the demand preread, but a
                     // same-word successor can share it.  Admit the successor
                     // on the acceptance edge so N/N+1/N+2 is truly a
                     // three-cycle first-to-first sequence; backpressure still
                     // keeps the younger instruction out of EX.
                     (!rmw_fast_active_r || rmw_store_accepted) &&
                     !mem_servicing;
// P2i Lab (rmwacc, timing only, 2026-12-22): whether the store of the instruction before is taken by the L1 in this clock went from there
// through seven gates into the issue. That store is presented in the instruction's last word, and a store that is not taken stalls the
// word (stall_fast_store): the issue, which waits for the stall, need not ask again. Checks "P2I RMWACC" and "VIPT ISSUE READY" (z486.sv)
// against the expression above. +p2i_rmwacc_break (simulation only, a broken version for them): nor whether the L1 can look it up.
logic rmwacc_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_rmwacc_break")) rmwacc_break_sim = 1'b1;
// synthesis translate_on
assign d2_vipt_rmw_iss = d2_vipt_rmw_candidate &&
                         (dcache_vipt_probe_ready || rmwacc_break_sim) && !spre_c1_r && !ucrd_busy &&
                         !vipt_load_replay_r.valid && !vipt_load_slow_busy && !mem_servicing;
// synthesis translate_off
// P2I HWOFF (armrmw, see stall_rmw_probe)
integer p2i_ho_n = 0;
always @(posedge clk) if (reset_n) begin
    if (hardwired_off && rd_fast_issue) p2i_ho_n <= p2i_ho_n + 1;
    if (hardwired_off && (rmw_fast_active_r || vipt_load_ex_r.valid || ucrd_valid_r))
        $fatal(1, "P2I HWOFF: an access goes a direct way while the fast paths are off (read-modify-write %b, load %b, microcode read %b)",
               rmw_fast_active_r, vipt_load_ex_r.valid, ucrd_valid_r);
end
final $display("[data_access] armrmw coverage: fast forms of a read-modify-write sent to the original routine because the fast paths are off %0d", p2i_ho_n);
integer p2i_ra_n [0:1] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if (d2_vipt_rmw_iss && !d2_vipt_rmw) p2i_ra_n[0] <= p2i_ra_n[0] + 1;
    if (rd_fast_issue && rmw_fast_active_r) p2i_ra_n[1] <= p2i_ra_n[1] + 1;
    if (rd_fast_issue && (d2_vipt_rmw !== d2_vipt_rmw_iss))
        $fatal(1, "P2I RMWACC MISMATCH: a read-modify-write issues beside a store that is not taken");
end
final $display("[data_access] rmwacc coverage: clocks in which one waits for the store of another %0d, issues beside that store %0d", p2i_ra_n[0], p2i_ra_n[1]);
// synthesis translate_on

// synthesis translate_off
// P2i Lab (sidemerge): the page the compares read equals the sidecar register while that is valid
integer p2i_sm_hit_n = 0;
always @(posedge clk) begin
    if (reset_n && sidecar_valid_r && (sidecar_page != sidecar_page_r))
        $fatal(1, "P2I SIDEMERGE: sidecar page %05x, the sidecar register %05x", sidecar_page,
               sidecar_page_r);
    if (reset_n && sidecar_valid_r && (sidecar_page_r == ind_linear[31:12]) && ind_linear_valid)
        p2i_sm_hit_n <= p2i_sm_hit_n + 1;
end
final $display("[data_access] sidemerge coverage: clocks with a valid sidecar page matching ind_linear %0d",
               p2i_sm_hit_n);
// synthesis translate_on

// synthesis translate_off
// P2i Lab: RDCOPY check (rdcopy), every clock out of reset: the copy equals rd_fast_linear_r.
// Coverage: crossing steps (rd_fast_linear_r stepping to the next dword, the case break 1 misses).
integer p2i_rdc_step_n = 0;
always @(posedge clk) begin
    if (reset_n && (rd_fast_lin_res_r !== rd_fast_linear_r))
        $fatal(1, "P2I RDCOPY: copy %08x, rd_fast_linear_r %08x", rd_fast_lin_res_r, rd_fast_linear_r);
    if (reset_n && rd_fast_valid_r && rd_fast_x_r && rd_fast_probed_r && !rd_fast_xb_r)
        p2i_rdc_step_n <= p2i_rdc_step_n + 1;
end
final $display("[data_access] rdcopy coverage: crossing steps %0d", p2i_rdc_step_n);
// synthesis translate_on

// synthesis translate_off
// P2i Lab (cwfast): "P2I CWFAST MISMATCH": a check answered by the sidecar asks paging for nothing, writes nothing, and
// the main TLB, when it holds the page, says the same. Coverage: checks answered at once, checks sent to paging.
longint p2i_cwf_n = 0, p2i_cwf_p = 0;
wire    p2i_cwf_now = st_route_pre && st_cw_word && st_postable && !gp_fault_trigger && uc_exec;
always @(posedge clk) if (reset_n) begin
    if (p2i_cwf_now) p2i_cwf_n <= p2i_cwf_n + 1;
    if (uc_exec && mem_op_eligible && uc_data_busreq && uc_is_mem_busop && uc_is_check_write && !uc_buscode[2] && !p2i_cwf_now && !gp_fault_trigger)
        p2i_cwf_p <= p2i_cwf_p + 1;
    if (p2i_cwf_now && (st_take || st_x1))
        $fatal(1, "P2I CWFAST MISMATCH: a check took the store port at %08x", ind_linear);
end
final $display("[data_access] cwfast coverage: write checks answered by the sidecar %0d, sent to paging %0d", p2i_cwf_n, p2i_cwf_p);
// synthesis translate_on

// synthesis translate_off
// P2i Lab (wsc): P2I WSC MISMATCH (simulation). (a) The word at WSC_UADDR, when it runs, is an IND load
// (BUSOP_IND_SRC): the ROM still has the REP MOVS loop there (a moved loop would only lose the gain).
// (b) A direct store (its only or first part) with paging on is in the page the sidecar holds: the rule
// never lets a write use another page's translation (+p2i_wsc_break fails here, at the first
// destination page crossing). The final line: wsc prereads, then the first write after each: through
// the direct store port, or into paging (a new destination page, a translation the VIPT TLB does not
// hold, or one that does not allow posting: not dirty, read-only, VGA).
integer p2i_wsc_pre_n = 0;
integer p2i_wsc_direct_n = 0;
integer p2i_wsc_paged_n = 0;
reg     p2i_wsc_arm_r = 1'b0;
always @(posedge clk) begin
    if (!reset_n)
        p2i_wsc_arm_r <= 1'b0;
    else begin
        if (uc_exec && WSC_ON && (uc_addr == WSC_UADDR) && (uc_buscode != BUSOP_IND_SRC))
            $fatal(1, "P2I WSC MISMATCH (a): word %03x runs with bus code %02x, not IND_SRC", uc_addr,
                   uc_buscode);
        if (st_take1 && !st_x2_r && vipt_page_enabled && !fmv_wr &&       // (fmv: its own check below)
            !(sidecar_valid_r && (sidecar_page == ind_linear[31:12])))
            $fatal(1, "P2I WSC MISMATCH (b): a direct store to %08x while the sidecar holds page %05x",
                   ind_linear, sidecar_page);
        if (wsc_pre && sidecar_bg_pre) begin
            p2i_wsc_pre_n <= p2i_wsc_pre_n + 1;
            p2i_wsc_arm_r <= 1'b1;
        end else if (p2i_wsc_arm_r && wsc_wr_now) begin
            p2i_wsc_arm_r <= 1'b0;
            if (st_route)
                p2i_wsc_direct_n <= p2i_wsc_direct_n + 1;
            else
                p2i_wsc_paged_n <= p2i_wsc_paged_n + 1;
        end
    end
end
// P2i Lab (fmv): "P2I FMV MISMATCH" here: the read words run exactly with their probe, the write words exactly with their store,
// of a whole double word, and a missed read is not in paging beside a write. Coverage: the clocks a write waited, the reads
// whose data waited for it, the reads that missed.
longint p2i_fmv_w_n = 0, p2i_fmv_wait_n = 0, p2i_fmv_hold_n = 0, p2i_fmv_miss_n = 0, p2i_fmv_rwait_n = 0;
always @(posedge clk) if (reset_n) begin
    if (fmv_rd && ((uc_exec !== 1'b0) || (ucrd_take !== 1'b0)) && (uc_exec !== ucrd_take))
        $fatal(1, "P2I FMV MISMATCH: read word %03x runs %0d, probes %0d", uc_addr, uc_exec, ucrd_take);
    if (fmv_vid_push && (!fmv_wr || st_take || fast_store_valid || gp_fault_trigger))                         // (fmvid)
        $fatal(1, "P2I FMVID MISMATCH: word %03x gives the queue a double word beside a store of the L1's (%b %b), fault %b", uc_addr, st_take,
               fast_store_valid, gp_fault_trigger);
    if (fmv_wr && ((uc_exec !== (st_take || fmv_vid_push)) || (fmv_wr_take !== (st_take || fmv_vid_push)) || (st_take && fmv_vid)))
        $fatal(1, "P2I FMV MISMATCH: write word %03x runs %0d, stores %0d (%0d)", uc_addr, uc_exec, st_take, fmv_wr_take);
    if (fmv_wr && uc_exec && ((st_be != 4'hF) || (ind_linear[1:0] != 2'b00) || fast_store_other || (mem_wdata !== OPR_R)))
        $fatal(1, "P2I FMV MISMATCH: write word %03x at %08x, bytes %h, data %08x, OPR_R %08x", uc_addr, ind_linear, st_be,
               mem_wdata, OPR_R);
    if (fmv_wr && (mem_servicing || ucrd_slow_wait_r))
        $fatal(1, "P2I FMV MISMATCH: write word %03x beside a demand access in paging", uc_addr);
    if (fmv_wr && ucrd_valid_r && ucrd_translation_ok && vipt_tlb_is_vga_mem)
        $fatal(1, "P2I FMV MISMATCH: a read ahead of the VGA aperture at %08x beside write word %03x", ucrd_linear_r, uc_addr);
    if (((fmv_rd && !fmv_vid) || fmv_wr) && (any_fault || hardwired_off))        // (fmvid: the routine's own write may still be in the paging unit)
        $fatal(1, "P2I FMV MISMATCH: word %03x with a fault %0d (hardwired off %0d), linear address %08x", uc_addr, any_fault,
               hardwired_off, ind_linear);
    if (fmv_wr && uc_exec) p2i_fmv_w_n <= p2i_fmv_w_n + 1;
    if (fmv_wr && !uc_exec) p2i_fmv_wait_n <= p2i_fmv_wait_n + 1;
    if (fmv_rd && !uc_exec) p2i_fmv_rwait_n <= p2i_fmv_rwait_n + 1;
    if (fmv_wr && ucrd_hit_hold) p2i_fmv_hold_n <= p2i_fmv_hold_n + 1;
    if (fmv_wr && ucrd_valid_r && !ucrd_hit_raw) p2i_fmv_miss_n <= p2i_fmv_miss_n + 1;
end
final $display("[data_access] fmv coverage: double words written %0d, clocks a write waited %0d, a read waited %0d, data held behind a write %0d, reads that missed beside a write %0d",
               p2i_fmv_w_n, p2i_fmv_wait_n, p2i_fmv_rwait_n, p2i_fmv_hold_n, p2i_fmv_miss_n);
final $display("[data_access] wsc coverage (rule compiled in: %0d): destination prereads %0d; the write after one: direct %0d, into paging %0d",
               WSC_ON, p2i_wsc_pre_n, p2i_wsc_direct_n, p2i_wsc_paged_n);
// synthesis translate_on

endmodule
`default_nettype wire
