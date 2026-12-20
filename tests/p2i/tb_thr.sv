// tb_thr: the speed limiter with its numbers in registers beside the former one: every speed, random changes, random activity, resets
module tb_thr;
    logic clk = 0, reset_n = 0; always #5 clk = ~clk;
    logic [2:0] sel = 0; logic act = 0;
    wire [2:0] n100, o100, n85, o85, n56, o56;
    cpu_throttle     #(.CLOCK_RATE_MHZ(7'd100)) a (.clk, .reset_n, .speed_sel(sel), .active_cycle(act), .hold(n100[0]), .release_cycle(n100[1]), .full_speed(n100[2]));
    cpu_throttle_old #(.CLOCK_RATE_MHZ(7'd100)) b (.clk, .reset_n, .speed_sel(sel), .active_cycle(act), .hold(o100[0]), .release_cycle(o100[1]), .full_speed(o100[2]));
    cpu_throttle     #(.CLOCK_RATE_MHZ(7'd85))  c (.clk, .reset_n, .speed_sel(sel), .active_cycle(act), .hold(n85[0]), .release_cycle(n85[1]), .full_speed(n85[2]));
    cpu_throttle_old #(.CLOCK_RATE_MHZ(7'd85))  d (.clk, .reset_n, .speed_sel(sel), .active_cycle(act), .hold(o85[0]), .release_cycle(o85[1]), .full_speed(o85[2]));
    cpu_throttle     #(.CLOCK_RATE_MHZ(7'd56))  e (.clk, .reset_n, .speed_sel(sel), .active_cycle(act), .hold(n56[0]), .release_cycle(n56[1]), .full_speed(n56[2]));
    cpu_throttle_old #(.CLOCK_RATE_MHZ(7'd56))  f (.clk, .reset_n, .speed_sel(sel), .active_cycle(act), .hold(o56[0]), .release_cycle(o56[1]), .full_speed(o56[2]));
    longint n = 0, holds = 0, changes = 0; int left = 0;
    always @(negedge clk) begin
        n <= n + 1;
        act <= ($urandom_range(0, 3) != 0) && !n100[0];
        if (left == 0) begin left <= $urandom_range(0, 9) == 0 ? 1 : $urandom_range(1, 3000); sel <= 3'($urandom_range(0, 7)); changes <= changes + 1; end
        else left <= left - 1;
        reset_n <= (n > 4) && ((n % 400000) > 3);
        if (n100[0]) holds <= holds + 1;
        if (n == 4000000) begin $display("thr: %0d clocks, %0d changes of speed, %0d clocks held at 100 MHz: equal", n, changes, holds); $finish; end
    end
    always @(posedge clk) if (reset_n && ({n100, n85, n56} !== {o100, o85, o56}))
        $fatal(1, "thr: different at clock %0d: %b %b %b, before %b %b %b", n, n100, n85, n56, o100, o85, o56);
endmodule
