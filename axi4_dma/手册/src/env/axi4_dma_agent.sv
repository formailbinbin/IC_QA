//============================================================================
//  File      : axi4_dma_agent.sv
//  Brief     : CSR 口 AXI4-Lite 主机 agent（driver + monitor + sequencer）
//============================================================================
`ifndef AXI4_DMA_AGENT__SV
`define AXI4_DMA_AGENT__SV

class axi4_dma_agent extends uvm_agent;

    `uvm_component_utils(axi4_dma_agent)

    axi4_dma_driver                   drv;
    axi4_lite_monitor                 mon;
    uvm_sequencer #(axi4_lite_item)   seqr;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        mon = axi4_lite_monitor::type_id::create("mon", this);
        if (get_is_active() == UVM_ACTIVE) begin
            drv  = axi4_dma_driver::type_id::create("drv", this);
            seqr = uvm_sequencer #(axi4_lite_item)::type_id::create("seqr", this);
        end
    endfunction

    function void connect_phase(uvm_phase phase);
        if (get_is_active() == UVM_ACTIVE)
            drv.seq_item_port.connect(seqr.seq_item_export);
    endfunction

endclass

`endif
