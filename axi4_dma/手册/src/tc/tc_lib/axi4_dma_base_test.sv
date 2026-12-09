//============================================================================
//  File      : axi4_dma_base_test.sv
//  Brief     : 测试基类（建 env，统一 PASS/FAIL 报告）
//============================================================================
`ifndef AXI4_DMA_BASE_TEST__SV
`define AXI4_DMA_BASE_TEST__SV

class axi4_dma_base_test extends uvm_test;

    `uvm_component_utils(axi4_dma_base_test)

    axi4_dma_env env;

    function new(string name = "axi4_dma_base_test", uvm_component parent = null);
        super.new(name, parent);
    endfunction

    virtual function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        env = axi4_dma_env::type_id::create("env", this);
    endfunction

    virtual function void report_phase(uvm_phase phase);
        uvm_report_server svr;
        svr = uvm_report_server::get_server();
        if (svr.get_severity_count(UVM_ERROR) == 0 &&
            svr.get_severity_count(UVM_FATAL) == 0)
            `uvm_info("TEST", "TEST PASS", UVM_NONE)
        else
            `uvm_info("TEST", "TEST FAILED", UVM_NONE)
    endfunction

endclass

`endif
