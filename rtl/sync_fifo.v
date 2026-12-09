// Top-level synchronous queue: storage + pointers + occupancy lamps.
//
// Reset classes:
//   rst_n      cold / power-on reset, asynchronous, always wipes everything.
//   mid_rst_n  mid-stream reset, synchronous, active low.  Its post-reset
//              shape is chosen by soft_resume (see fifo_ptr):
//                soft_resume=0 -> 硬抽空 (hard wipe): level/lamps/queue set
//                                 all read empty; pre-reset bytes are never
//                                 dequeued again.
//                soft_resume=1 -> 软续跑 (soft keep): level/queue set still
//                                 equal the pre-reset string; popping then
//                                 continues in the same order.
// Only one of these two is true for a given run (authority selection).
`include "fifo_params.vh"

module sync_fifo #(
    parameter integer DATA_W   = `FIFO_DATA_W,
    parameter integer DEPTH    = `FIFO_DEPTH,
    parameter integer ADDR_W   = `FIFO_ADDR_W,
    parameter integer AF_LEVEL = `FIFO_AF_LEVEL,
    parameter integer AE_LEVEL = `FIFO_AE_LEVEL
) (
    input  wire                 clk,
    input  wire                 rst_n,
    input  wire                 mid_rst_n,
    input  wire                 soft_resume,
    input  wire                 wr_en,
    input  wire [DATA_W-1:0]    wr_data,
    input  wire                 rd_en,
    output wire [DATA_W-1:0]    rd_data,
    output wire                 full,
    output wire                 empty,
    output wire                 almost_full,
    output wire                 almost_empty,
    output wire [ADDR_W:0]      level
);
    wire [ADDR_W-1:0] wptr;
    wire [ADDR_W-1:0] rptr;
    wire              we;
    wire              ptr_full;
    wire              ptr_empty;
    wire              mid_active;

    assign mid_active = ~mid_rst_n;
    assign we = wr_en & ~ptr_full & ~mid_active;

    fifo_ptr #(
        .DEPTH(DEPTH),
        .ADDR_W(ADDR_W)
    ) u_ptr (
        .clk         (clk),
        .rst_n       (rst_n),
        .mid_rst_n   (mid_rst_n),
        .soft_resume (soft_resume),
        .push        (wr_en),
        .pop         (rd_en),
        .wptr        (wptr),
        .rptr        (rptr),
        .count       (level),
        .full        (ptr_full),
        .empty       (ptr_empty)
    );

    fifo_mem #(
        .DATA_W(DATA_W),
        .DEPTH (DEPTH),
        .ADDR_W(ADDR_W)
    ) u_mem (
        .clk   (clk),
        .we    (we),
        .waddr (wptr),
        .wdata (wr_data),
        .raddr (rptr),
        .rdata (rd_data)
    );

    fifo_flags #(
        .ADDR_W  (ADDR_W),
        .DEPTH   (DEPTH),
        .AF_LEVEL(AF_LEVEL),
        .AE_LEVEL(AE_LEVEL)
    ) u_flags (
        .level        (level),
        .full         (full),
        .empty        (empty),
        .almost_full  (almost_full),
        .almost_empty (almost_empty)
    );
endmodule
