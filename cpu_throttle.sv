//
// CPU Throttle
// Fixed-clock execution-rate limiter; memory and peripherals keep running at full speed
//
module cpu_throttle #(
    parameter logic [6:0] CLOCK_RATE_MHZ = 7'd85
)(
    input  logic       clk,
    input  logic       reset_n,
    input  logic [2:0] speed_sel,
    input  logic       active_cycle,
    output logic       hold,
    output logic       release_cycle,
    output logic       full_speed
);

logic [15:0] debt;
logic  [2:0] speed_r;
logic        release_r;

// Keep the original ao486 SYSCTL encodings in 0..3; bit 2 extends them.
// P2i Lab (thr, timing only, 2026-12-20): the speed's numbers are loaded with speed_r; they were a table behind it, in front of the two
// sums and the two comparisons of one clock. Check "P2I THR". +p2i_thr_break (simulation only, a broken version for it): the former
// speed's numbers stay.
function automatic logic [6:0] speed_mhz(input logic [2:0] s);
    case (s)
        3'd1: speed_mhz = 7'd15;
        3'd2: speed_mhz = 7'd30;
        3'd3: speed_mhz = 7'd56;
        3'd4: speed_mhz = 7'd6;
        3'd5: speed_mhz = 7'd5;
        3'd6: speed_mhz = 7'd4;
        3'd7: speed_mhz = 7'd3;
        default: speed_mhz = CLOCK_RATE_MHZ;
    endcase
endfunction
logic thr_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_thr_break")) thr_break_sim = 1'b1;
// synthesis translate_on
logic [6:0] thr_mhz_r, thr_charge_r;
logic       full_r;
always_ff @(posedge clk) begin
    if (!reset_n) begin
        thr_mhz_r    <= CLOCK_RATE_MHZ;
        thr_charge_r <= 7'd0;
        full_r       <= 1'b1;
    end else if ((speed_sel != speed_r) && !thr_break_sim) begin
        thr_mhz_r    <= speed_mhz(speed_sel);
        thr_charge_r <= CLOCK_RATE_MHZ - speed_mhz(speed_sel);
        full_r       <= (speed_sel == 3'd0) || (speed_mhz(speed_sel) >= CLOCK_RATE_MHZ);
    end
end
// synthesis translate_off
always @(posedge clk)
    if (reset_n && ({thr_mhz_r, thr_charge_r, full_r} !== {speed_mhz(speed_r), 7'(CLOCK_RATE_MHZ - speed_mhz(speed_r)),
                                                      (speed_r == 3'd0) || (speed_mhz(speed_r) >= CLOCK_RATE_MHZ)}))
        $fatal(1, "P2I THR: speed %0d: %0d MHz charge %0d full %b", speed_r, thr_mhz_r, thr_charge_r, full_r);
// synthesis translate_on
wire [15:0] target = {9'd0, thr_mhz_r};
wire [16:0] target_twice = {target, 1'b0};
wire [16:0] debt_sum = {1'b0, debt} + {10'd0, thr_charge_r};
wire [15:0] debt_repaid = debt - target;

assign full_speed = full_r;
assign release_cycle = release_r;

always_ff @(posedge clk) begin
    if (!reset_n) begin
        debt      <= 16'd0;
        speed_r   <= 3'd0;
        hold      <= 1'b0;
        release_r <= 1'b0;
    end else if (speed_sel != speed_r) begin
        debt      <= 16'd0;
        speed_r   <= speed_sel;
        hold      <= 1'b0;
        release_r <= 1'b0;
    end else if (full_speed) begin
        debt      <= 16'd0;
        hold      <= 1'b0;
        release_r <= 1'b0;
    end else if (active_cycle) begin
        debt      <= debt_sum[16] ? 16'hffff : debt_sum[15:0];
        hold      <= debt_sum >= {1'b0, target};
        release_r <= debt_sum >= {1'b0, target} &&
                     debt_sum < target_twice;
    end else if (hold) begin
        debt      <= debt_repaid;
        hold      <= debt_repaid >= target;
        release_r <= debt_repaid >= target &&
                     {1'b0, debt_repaid} < target_twice;
    end
end

endmodule
