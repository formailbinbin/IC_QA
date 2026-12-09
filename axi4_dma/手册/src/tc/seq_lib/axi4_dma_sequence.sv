//============================================================================
//  File      : axi4_dma_sequence.sv
//  Brief     : 主序列：定向搬运 + 随机搬运（源 / 目的区域不重叠）
//============================================================================
`ifndef AXI4_DMA_SEQUENCE__SV
`define AXI4_DMA_SEQUENCE__SV

class axi4_dma_sequence extends axi4_dma_base_sequence;

    `uvm_object_utils(axi4_dma_sequence)

    int unsigned n_rand = 20;

    function new(string name = "axi4_dma_sequence");
        super.new(name);
    endfunction

    task body();
        int unsigned half = AXI4_DEPTH / 2;   // 低半区作源，高半区作目的
        int unsigned s, d, l, b;

        // 复位值检查
        rd_check(DMA_REG_SRC,    32'h0);
        rd_check(DMA_REG_DST,    32'h0);
        rd_check(DMA_REG_LEN,    32'h0);
        rd_check(DMA_REG_CTRL,   32'h0);
        rd_check(DMA_REG_STATUS, 32'h0);
        rd_check(DMA_REG_BURST,  32'h1);

        // CSR 协议错误响应：未映射地址读写均应返回 SLVERR 且不影响寄存器
        err_csr_access(32'h020);
        err_csr_access(32'h040);
        rd_check(DMA_REG_SRC, 32'h0);
        rd_check(DMA_REG_LEN, 32'h0);

        // 定向用例
        dma_xfer(32'h000, half * 4, 0, 1);              // LEN=0
        dma_xfer(32'h000, half * 4, 1, 1);              // 单 beat
        dma_xfer(32'h010, half * 4 + 32'h100, 16, 4);   // 4 个 4-beat 突发
        dma_xfer(32'h400, half * 4 + 32'h200, 64, 16);  // 4 个 16-beat 突发
        dma_xfer(32'h200, half * 4 + 32'h300, 33, 8);   // 尾突发不满：8+8+8+8+1
        dma_xfer(32'h800, half * 4 + 32'h400, 5,  1);   // 单 beat 突发连发

        // 4KB 边界拆分：突发被裁剪，不跨页
        dma_xfer(32'hF00, half * 4 + 32'h600, 100, 16); // 源 0xF00 起跨 0x1000
        dma_xfer(half * 4 + 32'h700, 32'hF80, 100, 16); // 目的 0xF80 起跨 0x1000
        dma_xfer(32'hFE8, 32'hFC8, 40, 8);              // 源/目的同时跨页
        dma_xfer(32'h5200, 32'hFF4, 8, 8);              // 目的仅余 3 beat，写突发被裁剪

        // 搬运口错误响应：目的 / 源落入错误保留区，应置 STATUS.ERR
        dma_xfer(32'h000, AXI4_ERR_BASE_IDX * 4, 2, 2, 1'b1);
        dma_xfer(AXI4_ERR_BASE_IDX * 4, half * 4, 2, 2, 1'b1);

        // 随机用例（目的地址避开错误保留区）
        repeat (n_rand) begin
            l = $urandom_range(0, 80);
            b = $urandom_range(1, AXI4_MAX_BURST);
            s = $urandom_range(0, half - 1 - l);
            d = $urandom_range(half, AXI4_ERR_BASE_IDX - 1 - l);
            dma_xfer(s * 4, d * 4, l, b);
        end

        // 反向搬运（高半区 -> 低半区）
        dma_xfer(half * 4 + 32'h040, 32'h080, 32, 8);
    endtask

endclass

`endif
