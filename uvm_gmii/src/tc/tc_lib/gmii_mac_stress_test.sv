//============================================================================
//  File      : gmii_mac_stress_test.sv
//  Brief     : 随机压力测试：收发并发 + 随机帧长 / 目的地址 / 错误注入 / 接收反压
//============================================================================
`ifndef GMII_MAC_STRESS_TEST__SV
`define GMII_MAC_STRESS_TEST__SV

`timescale 1ns/1ps

class gmii_mac_stress_test extends gmii_mac_base_test;

    `uvm_component_utils(gmii_mac_stress_test)

    function new(string name = "gmii_mac_stress_test", uvm_component parent = null);
        super.new(name, parent);
    endfunction

    task main_phase(uvm_phase phase);
        gmii_mac_stress_sequence seq;

        phase.raise_objection(this);
        seq = gmii_mac_stress_sequence::type_id::create("seq");
        seq.env = env;
        seq.start(env.vsqr);
        #200;
        phase.drop_objection(this);
    endtask

endclass

`endif
