//============================================================================
//  File      : ahb_sram_burst_test.sv
//  Brief     : 突发补充测试（INCR16 / INCR / WRAP4 / WRAP8 / WRAP16）
//============================================================================
`ifndef AHB_SRAM_BURST_TEST__SV
`define AHB_SRAM_BURST_TEST__SV

class ahb_sram_burst_test extends ahb_sram_base_test;

    `uvm_component_utils(ahb_sram_burst_test)

    function new(string name = "ahb_sram_burst_test", uvm_component parent = null);
        super.new(name, parent);
    endfunction

    task run_phase(uvm_phase phase);
        ahb_sram_burst_sequence seq;
        phase.raise_objection(this);
        seq = ahb_sram_burst_sequence::type_id::create("seq");
        seq.start(env.agent.seqr);
        #200;
        phase.drop_objection(this);
    endtask

endclass

`endif
