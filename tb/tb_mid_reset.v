`timescale 1ns/1ps
`include "../rtl/fifo_params.vh"

// Mid-stream reset fixture, two independent queues (A = 甲, B = 乙).
//
// Run-time authority is supplied with +soft=0|1:
//   +soft=0  hard wipe  (硬抽空): after the mid-reset edge the queue set,
//            level and empty lamp all read empty; pre-reset bytes are never
//            dequeued again.
//   +soft=1  soft keep  (软续跑): after the mid-reset edge the queue set and
//            level still equal the pre-reset string, and popping resumes the
//            pre-reset order.
//
// Same fixture at exactly half full.  The two outcomes are mutually exclusive:
// POST_SET is EMPTY for one authority and PRE for the other.
//
// Also exercised in the same run:
//   * cold boot / cold reset sample must be all empty (fixed discipline);
//   * resetting A must not disturb B's queue set or lamps;
//   * a pop attempt during the mid-reset window must not drain old bytes.
module tb_mid_reset;
    localparam integer DATA_W = `FIFO_DATA_W;
    localparam integer DEPTH  = `FIFO_DEPTH;
    localparam integer ADDR_W = `FIFO_ADDR_W;
    localparam integer AF_LVL = `FIFO_AF_LEVEL;
    localparam integer AE_LVL = `FIFO_AE_LEVEL;
    localparam integer HALF   = `FIFO_DEPTH / 2;

    reg                  clk;
    reg                  rst_n;
    reg                  mid_rst_n_a;
    reg                  mid_rst_n_b;
    reg                  soft_resume;
    reg                  wr_en_a;
    reg  [DATA_W-1:0]    wr_data_a;
    reg                  rd_en_a;
    wire [DATA_W-1:0]    rd_data_a;
    wire                 full_a;
    wire                 empty_a;
    wire                 almost_full_a;
    wire                 almost_empty_a;
    wire [ADDR_W:0]      level_a;

    reg                  wr_en_b;
    reg  [DATA_W-1:0]    wr_data_b;
    reg                  rd_en_b;
    wire [DATA_W-1:0]    rd_data_b;
    wire                 full_b;
    wire                 empty_b;
    wire                 almost_full_b;
    wire                 almost_empty_b;
    wire [ADDR_W:0]      level_b;

    integer soft_sel;
    integer errors;
    integer i;
    integer seen;
    integer cold_ok;
    integer b_unchanged_ok;
    integer order_ok;
    integer old_blocked_ok;
    integer post_set_empty;
    integer b_level_before;
    integer b_af_before;
    integer b_ae_before;
    integer b_empty_before;
    reg [DATA_W-1:0] pre_a [0:HALF-1];
    reg [DATA_W-1:0] pre_b [0:3];
    reg [DATA_W-1:0] got;

    sync_fifo #(
        .DATA_W(DATA_W), .DEPTH(DEPTH), .ADDR_W(ADDR_W),
        .AF_LEVEL(AF_LVL), .AE_LEVEL(AE_LVL)
    ) dut_a (
        .clk(clk), .rst_n(rst_n), .mid_rst_n(mid_rst_n_a), .soft_resume(soft_resume),
        .wr_en(wr_en_a), .wr_data(wr_data_a), .rd_en(rd_en_a), .rd_data(rd_data_a),
        .full(full_a), .empty(empty_a), .almost_full(almost_full_a),
        .almost_empty(almost_empty_a), .level(level_a)
    );

    sync_fifo #(
        .DATA_W(DATA_W), .DEPTH(DEPTH), .ADDR_W(ADDR_W),
        .AF_LEVEL(AF_LVL), .AE_LEVEL(AE_LVL)
    ) dut_b (
        .clk(clk), .rst_n(rst_n), .mid_rst_n(mid_rst_n_b), .soft_resume(soft_resume),
        .wr_en(wr_en_b), .wr_data(wr_data_b), .rd_en(rd_en_b), .rd_data(rd_data_b),
        .full(full_b), .empty(empty_b), .almost_full(almost_full_b),
        .almost_empty(almost_empty_b), .level(level_b)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    task automatic push_a(input [DATA_W-1:0] d);
        begin
            @(posedge clk); #1;
            wr_en_a = 1'b1; wr_data_a = d;
            @(posedge clk); #1;
            wr_en_a = 1'b0;
        end
    endtask

    task automatic push_b(input [DATA_W-1:0] d);
        begin
            @(posedge clk); #1;
            wr_en_b = 1'b1; wr_data_b = d;
            @(posedge clk); #1;
            wr_en_b = 1'b0;
        end
    endtask

    task automatic pop_a(output [DATA_W-1:0] d);
        begin
            @(posedge clk); #1;
            d = rd_data_a;
            rd_en_a = 1'b1;
            @(posedge clk); #1;
            rd_en_a = 1'b0;
        end
    endtask

    task automatic pop_b(output [DATA_W-1:0] d);
        begin
            @(posedge clk); #1;
            d = rd_data_b;
            rd_en_b = 1'b1;
            @(posedge clk); #1;
            rd_en_b = 1'b0;
        end
    endtask

    initial begin
        soft_sel = 0;
        if ($value$plusargs("soft=%d", soft_sel))
            soft_sel = soft_sel;
        if (soft_sel != 0)
            soft_sel = 1;
        soft_resume = (soft_sel != 0);

        errors = 0;
        cold_ok = 1;
        b_unchanged_ok = 1;
        order_ok = 1;
        old_blocked_ok = 1;
        post_set_empty = -1;
        wr_en_a = 0; rd_en_a = 0; wr_data_a = 0;
        wr_en_b = 0; rd_en_b = 0; wr_data_b = 0;
        mid_rst_n_a = 1'b1;
        mid_rst_n_b = 1'b1;
        rst_n = 1'b0;

        // ---- cold boot sample: everything must read empty -----------------
        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk); #1;
        if (!(empty_a && level_a == 0 && !almost_full_a) ||
            !(empty_b && level_b == 0 && !almost_full_b)) begin
            $display("FAIL cold boot A(level=%0d empty=%b) B(level=%0d empty=%b)",
                     level_a, empty_a, level_b, empty_b);
            errors = errors + 1;
            cold_ok = 0;
        end

        // ---- fill A to exactly half, B to 4 (a lamp-relevant level) -----
        for (i = 0; i < HALF; i = i + 1) begin
            pre_a[i] = 8'hA0 + i[7:0];
            push_a(pre_a[i]);
        end
        for (i = 0; i < 4; i = i + 1) begin
            pre_b[i] = 8'hB0 + i[7:0];
            push_b(pre_b[i]);
        end
        @(posedge clk); #1;
        if (level_a != HALF || level_b != 4) begin
            $display("FAIL pre-reset levels A=%0d B=%0d", level_a, level_b);
            errors = errors + 1;
        end
        b_level_before = level_b;
        b_af_before    = almost_full_b;
        b_ae_before    = almost_empty_b;
        b_empty_before = empty_b;

        // ---- mid-reset on A only, with a pop attempt during the window --
        // rst_n stays high: this is the mid-stream reset, not the cold one.
        mid_rst_n_a = 1'b0;
        rd_en_a = 1'b1;            // must not drain old bytes during reset
        wr_en_a = 1'b1; wr_data_a = 8'hEE;  // must not be accepted either
        repeat (2) @(posedge clk);
        #1;
        rd_en_a = 1'b0; wr_en_a = 1'b0;
        mid_rst_n_a = 1'b1;
        @(posedge clk); #1;

        // ---- B must be untouched by A's reset ---------------------------
        if (level_b != b_level_before ||
            almost_full_b != b_af_before ||
            almost_empty_b != b_ae_before ||
            empty_b != b_empty_before) begin
            $display("FAIL neighbor B disturbed level=%0d af=%b ae=%b",
                     level_b, almost_full_b, almost_empty_b);
            errors = errors + 1;
            b_unchanged_ok = 0;
        end
        for (i = 0; i < 4; i = i + 1) begin
            pop_b(got);
            if (got !== pre_b[i]) begin
                $display("FAIL neighbor B content %0d got=%h exp=%h", i, got, pre_b[i]);
                errors = errors + 1;
                b_unchanged_ok = 0;
            end
        end
        @(posedge clk); #1;
        if (!empty_b) begin
            $display("FAIL neighbor B did not drain empty level=%0d", level_b);
            errors = errors + 1;
            b_unchanged_ok = 0;
        end

        // ---- A post-reset shape: EMPTY (hard) xor PRE (soft) ------------
        if (soft_sel == 0) begin
            // hard wipe: queue set, level, empty lamp all empty.
            post_set_empty = 1;
            if (level_a != 0 || !empty_a || almost_full_a || !almost_empty_a) begin
                $display("FAIL hard-wipe shape level=%0d empty=%b af=%b ae=%b",
                         level_a, empty_a, almost_full_a, almost_empty_a);
                errors = errors + 1;
            end
            // Pre-reset bytes must never come back as a legal dequeue:
            // drive several pops; empty must hold and level stay 0.
            for (i = 0; i < HALF; i = i + 1) begin
                pop_a(got);
                if (!empty_a || level_a != 0) begin
                    $display("FAIL hard-wipe old byte escaped at %0d", i);
                    errors = errors + 1;
                    old_blocked_ok = 0;
                end
            end
            @(posedge clk); #1;
            if (!empty_a || level_a != 0) begin
                $display("FAIL hard-wipe drained level=%0d", level_a);
                errors = errors + 1;
                old_blocked_ok = 0;
            end
        end else begin
            // soft keep: queue set/level still the pre-reset string.
            post_set_empty = 0;
            if (level_a != HALF || empty_a || almost_full_a) begin
                $display("FAIL soft-keep shape level=%0d empty=%b", level_a, empty_a);
                errors = errors + 1;
            end
            for (i = 0; i < HALF; i = i + 1) begin
                pop_a(got);
                if (got !== pre_a[i]) begin
                    $display("FAIL soft-keep order %0d got=%h exp=%h", i, got, pre_a[i]);
                    errors = errors + 1;
                    order_ok = 0;
                end
            end
            @(posedge clk); #1;
            if (!empty_a) begin
                $display("FAIL soft-keep did not drain empty level=%0d", level_a);
                errors = errors + 1;
                order_ok = 0;
            end
        end

        // ---- cold reset sample again: everything wipes, policy ignored ---
        rst_n = 1'b0;
        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk); #1;
        if (!(empty_a && level_a == 0) || !(empty_b && level_b == 0)) begin
            $display("FAIL cold reset sample A(level=%0d) B(level=%0d)", level_a, level_b);
            errors = errors + 1;
            cold_ok = 0;
        end

        $display("MIDRST_SOFT=%0d", soft_sel);
        $display("MIDRST_POLICY=%s", soft_sel ? "soft_keep" : "hard_wipe");
        $display("MIDRST_FIXTURE=half_full");
        // Use an explicit branch: a ternaried %s between "EMPTY" (5 char) and
        // "PRE" (3 char) would zero/space-pad to 5 and print "  PRE".
        if (post_set_empty) $display("MIDRST_POST_SET=EMPTY");
        else                 $display("MIDRST_POST_SET=PRE");
        $display("MIDRST_POST_LEVEL=%0d", post_set_empty ? 0 : HALF);
        $display("MIDRST_COLD_EMPTY=%0d", cold_ok);
        $display("MIDRST_B_UNCHANGED=%0d", b_unchanged_ok);
        if (soft_sel == 0)
            $display("MIDRST_OLD_NOT_DEQUEUED=%0d", old_blocked_ok);
        else
            $display("MIDRST_ORDER_RESUMED=%0d", order_ok);
        if (errors == 0)
            $display("MIDRST_PASS");
        else
            $display("MIDRST_FAIL errors=%0d", errors);
        $finish;
    end
endmodule
