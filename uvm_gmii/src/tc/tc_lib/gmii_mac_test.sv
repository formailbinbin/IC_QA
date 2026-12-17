//============================================================================
//  File      : gmii_mac_test.sv
//  Brief     : gmii_mac 全量回归测试
//============================================================================
`ifndef GMII_MAC_TEST__SV
`define GMII_MAC_TEST__SV

`timescale 1ns/1ps

class gmii_mac_test extends gmii_mac_base_test;

    `uvm_component_utils(gmii_mac_test)

    function new(string name = "gmii_mac_test", uvm_component parent = null);
        super.new(name, parent);
    endfunction

    task main_phase(uvm_phase phase);
        gmii_mac_sequence seq;

        phase.raise_objection(this);
        seq = gmii_mac_sequence::type_id::create("seq");
        seq.env = env;
        seq.start(env.vsqr);
        #200;
        phase.drop_objection(this);
    endtask

endclass

`endif
