//============================================================================
//  File      : axi4_dma_base_sequence.sv
//  Brief     : 序列基类（CSR 单拍读 / 写、启动一次 DMA 搬运并等待完成）
//============================================================================
`ifndef AXI4_DMA_BASE_SEQUENCE__SV
`define AXI4_DMA_BASE_SEQUENCE__SV

class axi4_dma_base_sequence extends uvm_sequence #(axi4_lite_item);

    `uvm_object_utils(axi4_dma_base_sequence)

    function new(string name = "axi4_dma_base_sequence");
        super.new(name);
    endfunction

    // 写访问：返回响应码
    task wr_resp(bit [31:0] a, bit [31:0] d, output bit [1:0] r);
        axi4_lite_item it;
        it = axi4_lite_item::type_id::create("it");
        start_item(it);
        it.write = 1'b1;
        it.addr  = a;
        it.data  = d;
        finish_item(it);
        r = it.resp;
    endtask

    task wr(bit [31:0] a, bit [31:0] d);
        bit [1:0] r;
        wr_resp(a, d, r);
        if (r !== AXI_RESP_OKAY)
            `uvm_error("SEQ", $sformatf("写 0x%03h 返回响应 %s", a,
                                        (r == AXI_RESP_SLVERR) ? "SLVERR" : "OTHER"))
    endtask

    // 读访问：返回数据与响应码
    task rd_resp(bit [31:0] a, output bit [31:0] d, output bit [1:0] r);
        axi4_lite_item it;
        it = axi4_lite_item::type_id::create("it");
        start_item(it);
        it.write = 1'b0;
        it.addr  = a;
        finish_item(it);
        d = it.data;
        r = it.resp;
    endtask

    task rd(bit [31:0] a, output bit [31:0] d);
        bit [1:0] r;
        rd_resp(a, d, r);
        if (r !== AXI_RESP_OKAY)
            `uvm_error("SEQ", $sformatf("读 0x%03h 返回响应 %s", a,
                                        (r == AXI_RESP_SLVERR) ? "SLVERR" : "OTHER"))
    endtask

    // 未映射地址访问：期望 SLVERR 响应
    task err_csr_access(bit [31:0] a);
        bit [31:0] d;
        bit [1:0]  r;
        wr_resp(a, 32'hDEAD_BEEF, r);
        if (r !== AXI_RESP_SLVERR)
            `uvm_error("SEQ", $sformatf("写未映射地址 0x%03h 响应 %s，期望 SLVERR", a,
                                        (r == AXI_RESP_OKAY) ? "OKAY" : "OTHER"))
        rd_resp(a, d, r);
        if (r !== AXI_RESP_SLVERR)
            `uvm_error("SEQ", $sformatf("读未映射地址 0x%03h 响应 %s，期望 SLVERR", a,
                                        (r == AXI_RESP_OKAY) ? "OKAY" : "OTHER"))
    endtask

    // 读寄存器并与期望值比较
    task rd_check(bit [31:0] a, bit [31:0] exp, bit [31:0] mask = 32'hFFFF_FFFF);
        bit [31:0] d;
        rd(a, d);
        if ((d & mask) !== (exp & mask))
            `uvm_error("SEQ", $sformatf("寄存器 0x%02h 读回 0x%08h，期望 0x%08h (mask 0x%08h)",
                                        a, d, exp, mask))
    endtask

    // 配置并启动一次搬运，轮询 DONE 后清除；exp_err 指定是否期望错误响应
    task dma_xfer(bit [31:0] src, bit [31:0] dst, bit [31:0] len,
                  bit [31:0] burst, bit exp_err = 1'b0);
        bit [31:0] st;
        int        polls;

        `uvm_info("SEQ", $sformatf("DMA 搬运 src=0x%03h dst=0x%03h len=%0d burst=%0d exp_err=%0b",
                                   src, dst, len, burst, exp_err), UVM_LOW)

        wr(DMA_REG_SRC,   src);
        wr(DMA_REG_DST,   dst);
        wr(DMA_REG_LEN,   len);
        wr(DMA_REG_BURST, burst);
        rd_check(DMA_REG_SRC,   src);
        rd_check(DMA_REG_DST,   dst);
        rd_check(DMA_REG_LEN,   len);
        rd_check(DMA_REG_BURST, burst);

        wr(DMA_REG_CTRL, 32'h3);            // START | IE

        polls = 0;
        do begin
            rd(DMA_REG_STATUS, st);
            polls++;
            if (polls > 10000) begin
                `uvm_error("SEQ", "等待 DONE 超时")
                break;
            end
        end while (!(st[1] || st[2]));     // DONE 或 ERR 任一置位即结束

        if (st[2] !== exp_err)
            `uvm_error("SEQ", $sformatf("STATUS.ERR=%0b，期望 %0b (STATUS=0x%08h)",
                                        st[2], exp_err, st))
        if (st[0])
            `uvm_error("SEQ", $sformatf("DONE 后 BUSY 仍为 1 (STATUS=0x%08h)", st))

        wr(DMA_REG_STATUS, 32'h6);          // 清 DONE / ERR
        rd_check(DMA_REG_STATUS, 32'h0, 32'h7);
    endtask

endclass

`endif
