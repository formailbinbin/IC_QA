//============================================================================
//  File      : axi4_dma_coverage.sv
//  Brief     : 功能覆盖率（CSR 访问 + 搬运长度 + 突发长度/响应）
//============================================================================
`ifndef AXI4_DMA_COVERAGE__SV
`define AXI4_DMA_COVERAGE__SV

// 声明带 _bus 后缀的 analysis imp，回调 write_bus()
`uvm_analysis_imp_decl(_bus)

class axi4_dma_coverage extends uvm_subscriber #(axi4_lite_item);

    `uvm_component_utils(axi4_dma_coverage)

    uvm_analysis_imp_bus #(axi4_burst_item, axi4_dma_coverage) bus_imp;

    axi4_lite_item  tr;
    axi4_burst_item tr_bus;

    covergroup cg_csr;
        cp_reg : coverpoint tr.addr[7:0] {
            bins src      = {DMA_REG_SRC[7:0]};
            bins dst      = {DMA_REG_DST[7:0]};
            bins len      = {DMA_REG_LEN[7:0]};
            bins ctrl     = {DMA_REG_CTRL[7:0]};
            bins status   = {DMA_REG_STATUS[7:0]};
            bins burst    = {DMA_REG_BURST[7:0]};
            bins unmapped = default;
        }
        cp_dir : coverpoint tr.write;
        cp_resp : coverpoint tr.resp {
            bins okay   = {2'b00};
            bins slverr = {2'b10};
            bins other  = default;
        }
        cx_reg_dir  : cross cp_reg, cp_dir;
        cx_resp_dir : cross cp_resp, cp_dir;
    endgroup

    covergroup cg_len;
        cp_len : coverpoint tr.data[AXI4_AW-2:0] {
            bins zero  = {0};
            bins one   = {1};
            bins len_s = {[2:15]};
            bins len_m = {[16:63]};
            bins len_l = {[64:2047]};
        }
    endgroup

    covergroup cg_burst;
        cp_beats : coverpoint tr_bus.len {
            bins single = {1};
            bins two    = {2};
            bins quad   = {[3:4]};
            bins eight  = {[5:8]};
            bins full   = {[9:16]};
        }
        cp_dir : coverpoint tr_bus.write;
        cp_resp : coverpoint tr_bus.resp {
            bins okay   = {2'b00};
            bins slverr = {2'b10};
        }
        cx_beats_dir  : cross cp_beats, cp_dir;
        cx_dir_resp   : cross cp_dir, cp_resp;
    endgroup

    function new(string name, uvm_component parent);
        super.new(name, parent);
        bus_imp  = new("bus_imp", this);
        cg_csr   = new();
        cg_len   = new();
        cg_burst = new();
    endfunction

    function void write(axi4_lite_item t);
        tr = t;
        cg_csr.sample();
        if (t.write && t.addr[7:0] == DMA_REG_LEN[7:0])
            cg_len.sample();
    endfunction

    function void write_bus(axi4_burst_item t);
        tr_bus = t;
        cg_burst.sample();
    endfunction

    function void report_phase(uvm_phase phase);
        `uvm_info("COV", $sformatf("CSR 覆盖率 %0.2f%%, 长度覆盖率 %0.2f%%, 突发覆盖率 %0.2f%%",
                                   cg_csr.get_coverage(), cg_len.get_coverage(),
                                   cg_burst.get_coverage()), UVM_NONE)
    endfunction

endclass

`endif
