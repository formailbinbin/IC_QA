//============================================================================
//  File      : axi4_dma_fifo.v
//  Brief     : 同步 FIFO（按 beat 存储），用于解耦 DMA 读引擎与写引擎
//              - 读引擎在流量空闲时写入，写引擎从头部取出
//              - flush 用于传输出错后清空残留数据
//============================================================================
`ifndef AXI4_DMA_FIFO__V
`define AXI4_DMA_FIFO__V

`timescale 1ns/1ps

module axi4_dma_fifo #(
    parameter integer WIDTH = 32,
    parameter integer DEPTH = 32
) (
    input  wire                    ACLK,
    input  wire                    ARESETn,
    input  wire                    flush,
    input  wire                    wr_en,
    input  wire [WIDTH-1:0]        wr_data,
    input  wire                    rd_en,
    output wire [WIDTH-1:0]        rd_data,
    output wire                    empty,
    output wire                    full,
    output wire [$clog2(DEPTH+1)-1:0] count
);

    localparam integer AW   = $clog2(DEPTH);
    localparam integer CNT_W = $clog2(DEPTH + 1);
    localparam [AW-1:0] LAST_PTR = DEPTH - 1;

    reg [WIDTH-1:0]     mem [0:DEPTH-1];
    reg [AW-1:0]        wp;
    reg [AW-1:0]        rp;
    reg [CNT_W-1:0]     cnt;

    wire do_wr = wr_en && !full;
    wire do_rd = rd_en && !empty;

    assign empty   = (cnt == 0);
    assign full    = (cnt == DEPTH);
    assign rd_data = mem[rp];
    assign count   = cnt;

    always @(posedge ACLK or negedge ARESETn) begin
        if (!ARESETn) begin
            wp  <= {AW{1'b0}};
            rp  <= {AW{1'b0}};
            cnt <= {CNT_W{1'b0}};
        end
        else if (flush) begin
            wp  <= {AW{1'b0}};
            rp  <= {AW{1'b0}};
            cnt <= {CNT_W{1'b0}};
        end
        else begin
            if (do_wr) begin
                mem[wp] <= wr_data;
                wp      <= (wp == LAST_PTR) ? {AW{1'b0}} : wp + 1'b1;
            end
            if (do_rd) begin
                rp <= (rp == LAST_PTR) ? {AW{1'b0}} : rp + 1'b1;
            end
            case ({do_wr, do_rd})
                2'b10:   cnt <= cnt + 1'b1;
                2'b01:   cnt <= cnt - 1'b1;
                default: cnt <= cnt;
            endcase
        end
    end

endmodule

`endif
