//============================================================================
//  File      : ahb_sram_agent.sv
//  Brief     : AHB 主机 agent（driver + monitor + sequencer）
//============================================================================
`ifndef AHB_SRAM_AGENT__SV
`define AHB_SRAM_AGENT__SV

class ahb_sram_agent extends uvm_agent;

    `uvm_component_utils(ahb_sram_agent)

    ahb_sram_driver                drv;
    ahb_sram_monitor               mon;
    uvm_sequencer #(ahb_sram_item) seqr;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        mon = ahb_sram_monitor::type_id::create("mon", this);
        if (get_is_active() == UVM_ACTIVE) begin
            drv  = ahb_sram_driver::type_id::create("drv", this);
            seqr = uvm_sequencer #(ahb_sram_item)::type_id::create("seqr", this);
        end
    endfunction

    function void connect_phase(uvm_phase phase);
        if (get_is_active() == UVM_ACTIVE)
            drv.seq_item_port.connect(seqr.seq_item_export);
    endfunction

endclass

`endif
