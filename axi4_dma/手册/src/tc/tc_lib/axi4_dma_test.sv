//============================================================================
//  File      : axi4_dma_test.sv
//  Brief     : axi4_dma 回归测试
//============================================================================
`ifndef AXI4_DMA_TEST__SV
`define AXI4_DMA_TEST__SV

class axi4_dma_test extends axi4_dma_base_test;

    `uvm_component_utils(axi4_dma_test)

    function new(string name = "axi4_dma_test", uvm_component parent = null);
        super.new(name, parent);
    endfunction

    task run_phase(uvm_phase phase);
        axi4_dma_sequence seq;
        phase.raise_objection(this);
        seq = axi4_dma_sequence::type_id::create("seq");
        seq.start(env.agent.seqr);
        #200;
        phase.drop_objection(this);
    endtask

endclass

`endif
