//============================================================================
//  File      : axi4_dma_rm.sv
//  Brief     : 参考模型 + 记分板
//              维护影子存储器，检查 AXI4 突发读数据与写数据的正确性
//============================================================================
`ifndef AXI4_DMA_RM__SV
`define AXI4_DMA_RM__SV

class axi4_dma_rm extends uvm_component;

    `uvm_component_utils(axi4_dma_rm)

    uvm_analysis_imp #(axi4_burst_item, axi4_dma_rm) bus_imp;

    bit [31:0]   shadow[AXI4_DEPTH];
    bit [31:0]   rd_fifo[$];          // 成功读出的数据，等待对应写
    int unsigned n_rd_burst, n_wr_burst;
    int unsigned n_rd_beat,  n_wr_beat;
    int unsigned n_rd_err,   n_wr_err, n_err;

    function new(string name, uvm_component parent);
        super.new(name, parent);
        bus_imp = new("bus_imp", this);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        foreach (shadow[i]) shadow[i] = axi4_mem_init(i);
    endfunction

    // 整个突发都落在错误保留区
    function bit in_err_region(bit [31:0] addr, int unsigned len);
        int unsigned idx = addr[AXI4_AW-1:2];
        return (idx >= AXI4_ERR_BASE_IDX) || (idx + len > AXI4_ERR_BASE_IDX);
    endfunction

    function void write(axi4_burst_item tr);
        int unsigned idx = tr.addr[AXI4_AW-1:2];
        bit          err = in_err_region(tr.addr, tr.len);
        int unsigned i;

        if (!tr.write) begin
            n_rd_burst++;
            if (err) begin
                if (tr.resp !== AXI_RESP_SLVERR) begin
                    n_err++;
                    `uvm_error("RM", $sformatf("错误区读未返回 SLVERR: %s", tr.convert2string()))
                end
                else begin
                    n_rd_err++;
                end
            end
            else begin
                if (tr.resp !== AXI_RESP_OKAY) begin
                    n_err++;
                    `uvm_error("RM", $sformatf("普通区读出现错误响应: %s", tr.convert2string()))
                end
                n_rd_beat += tr.len;
                for (i = 0; i < tr.len; i++) begin
                    if (tr.data.size() <= i) begin
                        n_err++;
                        `uvm_error("RM", $sformatf("读突发 beat 数不足: %s", tr.convert2string()))
                        break;
                    end
                    if (tr.data[i] !== shadow[idx+i]) begin
                        n_err++;
                        `uvm_error("RM", $sformatf("读数据不符 addr=0x%03h exp=0x%08h act=0x%08h",
                                                   (idx+i)*4, shadow[idx+i], tr.data[i]))
                    end
                    rd_fifo.push_back(tr.data[i]);
                end
            end
        end
        else begin
            n_wr_burst++;
            if (err) begin
                if (tr.resp !== AXI_RESP_SLVERR) begin
                    n_err++;
                    `uvm_error("RM", $sformatf("错误区写未返回 SLVERR: %s", tr.convert2string()))
                end
                else begin
                    n_wr_err++;
                end
                // 读成功但写失败：丢弃对应的读数据
                for (i = 0; i < tr.len; i++) begin
                    if (rd_fifo.size() > 0) rd_fifo.pop_front();
                end
            end
            else begin
                if (tr.resp !== AXI_RESP_OKAY) begin
                    n_err++;
                    `uvm_error("RM", $sformatf("普通区写出现错误响应: %s", tr.convert2string()))
                end
                n_wr_beat += tr.len;
                for (i = 0; i < tr.len; i++) begin
                    if (tr.data.size() <= i) begin
                        n_err++;
                        `uvm_error("RM", $sformatf("写突发 beat 数不足: %s", tr.convert2string()))
                        break;
                    end
                    if (rd_fifo.size() == 0) begin
                        n_err++;
                        `uvm_error("RM", $sformatf("写之前没有对应的读: %s", tr.convert2string()))
                    end
                    else begin
                        bit [31:0] exp = rd_fifo.pop_front();
                        if (tr.data[i] !== exp) begin
                            n_err++;
                            `uvm_error("RM", $sformatf("写数据不符 addr=0x%03h exp=0x%08h act=0x%08h",
                                                       (idx+i)*4, exp, tr.data[i]))
                        end
                    end
                    shadow[idx+i] = tr.data[i];
                end
            end
        end
        `uvm_info("RM", tr.convert2string(), UVM_HIGH)
    endfunction

    function void report_phase(uvm_phase phase);
        `uvm_info("RM", $sformatf("搬运口检查: 读突发 %0d (错误 %0d) / 写突发 %0d (错误 %0d), beat 读 %0d 写 %0d, 错误 %0d 次",
                                  n_rd_burst, n_rd_err, n_wr_burst, n_wr_err,
                                  n_rd_beat, n_wr_beat, n_err), UVM_NONE)
        if (rd_fifo.size() != 0)
            `uvm_error("RM", $sformatf("仍有 %0d 个读 beat 未配对写", rd_fifo.size()))
        if (n_wr_beat == 0)
            `uvm_error("RM", "没有观测到任何搬运写传输")
    endfunction

endclass

`endif
