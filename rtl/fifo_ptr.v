// Binary write/read pointers and occupancy count for a sync queue.
//
// Two reset classes with deliberately different discipline:
//   * rst_n       - cold / power-on reset.  Always wipes pointers and count.
//                   This discipline is fixed and is not subject to policy.
//   * mid_rst_n   - mid-stream (session) reset.  Behaviour is selected at
//                   run time by soft_resume:
//                     soft_resume = 0 -> hard wipe (硬抽空): pointers and
//                                        count are cleared, so pre-reset bytes
//                                        can never be dequeued again.
//                     soft_resume = 1 -> soft keep (软续跑): pointers and
//                                        count are held, so the queue resumes
//                                        with exactly the pre-reset shape.
//                   Push/pop are paused while mid_rst_n is asserted in both
//                   policies, so a mid reset never consumes or emits a byte.
//
// mid_rst is synchronous (sampled on the clock edge); cold rst_n is
// asynchronous.  Both paths describe plain clocked flops, so no latch is
// inferred by synthesis.
module fifo_ptr #(
    parameter integer DEPTH  = 16,
    parameter integer ADDR_W = 4
) (
    input  wire                 clk,
    input  wire                 rst_n,
    input  wire                 mid_rst_n,
    input  wire                 soft_resume,
    input  wire                 push,
    input  wire                 pop,
    output reg  [ADDR_W-1:0]    wptr,
    output reg  [ADDR_W-1:0]    rptr,
    output reg  [ADDR_W:0]      count,
    output wire                 full,
    output wire                 empty
);
    assign full  = (count == DEPTH[ADDR_W:0]);
    assign empty = (count == {(ADDR_W+1){1'b0}});

    wire mid_active = ~mid_rst_n;          // synchronous mid reset asserted
    wire mid_wipe   = mid_active & ~soft_resume;  // hard-wipe policy
    wire do_push    = push & ~full & ~mid_active;
    wire do_pop     = pop  & ~empty & ~mid_active;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            // Cold reset: always clear, regardless of policy.
            wptr  <= {ADDR_W{1'b0}};
            rptr  <= {ADDR_W{1'b0}};
            count <= {(ADDR_W+1){1'b0}};
        end else if (mid_wipe) begin
            // Mid reset under hard-wipe authority: clear occupancy.
            wptr  <= {ADDR_W{1'b0}};
            rptr  <= {ADDR_W{1'b0}};
            count <= {(ADDR_W+1){1'b0}};
        end else begin
            // Normal operation, or mid reset under soft-keep authority
            // (do_push/do_pop are gated off while mid_active, so pointers
            // and count simply hold the pre-reset shape).
            if (do_push)
                wptr <= wptr + {{(ADDR_W-1){1'b0}}, 1'b1};
            if (do_pop)
                rptr <= rptr + {{(ADDR_W-1){1'b0}}, 1'b1};

            case ({do_push, do_pop})
                2'b10: count <= count + {{ADDR_W{1'b0}}, 1'b1};
                2'b01: count <= count - {{ADDR_W{1'b0}}, 1'b1};
                default: count <= count;
            endcase
        end
    end
endmodule
