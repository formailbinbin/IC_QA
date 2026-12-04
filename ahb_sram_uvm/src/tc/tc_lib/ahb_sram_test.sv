//============================================================================
//  File      : ahb_sram_test.sv
//  Brief     : ahb_sram 回归测试
//============================================================================
`ifndef AHB_SRAM_TEST__SV
`define AHB_SRAM_TEST__SV

class ahb_sram_test extends ahb_sram_base_test;

    `uvm_component_utils(ahb_sram_test)

    function new(string name = "ahb_sram_test", uvm_component parent = null);
        super.new(name, parent);
    endfunction

    task run_phase(uvm_phase phase);
        ahb_sram_sequence seq;
        phase.raise_objection(this);
        seq = ahb_sram_sequence::type_id::create("seq");
        seq.start(env.agent.seqr);
        #200;
        phase.drop_objection(this);
    endtask

endclass

`endif
