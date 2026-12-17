//============================================================================
//  File      : gmii_mac_base_test.sv
//  Brief     : 测试基类（建 env，统一 PASS / FAIL 报告）
//============================================================================
`ifndef GMII_MAC_BASE_TEST__SV
`define GMII_MAC_BASE_TEST__SV

`timescale 1ns/1ps

class gmii_mac_base_test extends uvm_test;

    `uvm_component_utils(gmii_mac_base_test)

    gmii_mac_env env;

    function new(string name = "gmii_mac_base_test", uvm_component parent = null);
        super.new(name, parent);
    endfunction

    virtual function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        env = gmii_mac_env::type_id::create("env", this);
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

class gmii_mac_reg_base_test extends gmii_mac_base_test;

    `uvm_component_utils(gmii_mac_reg_base_test)

    function new(string name = "gmii_mac_reg_base_test", uvm_component parent = null);
        super.new(name, parent);
    endfunction

    function void end_of_elaboration_phase(uvm_phase phase);
        super.end_of_elaboration_phase(phase);
        env.chk.chk_tx = 0;
        env.chk.chk_rx = 0;
    endfunction

endclass

`endif
