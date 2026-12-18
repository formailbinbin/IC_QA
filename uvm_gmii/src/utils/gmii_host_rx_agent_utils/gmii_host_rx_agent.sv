//============================================================================
//  File      : gmii_host_rx_agent.sv
//  Brief     : 主机接收 agent（driver + monitor + sequencer）
//============================================================================
`ifndef GMII_HOST_RX_AGENT__SV
`define GMII_HOST_RX_AGENT__SV

`timescale 1ns/1ps

class gmii_host_rx_agent extends uvm_agent;

    `uvm_component_utils(gmii_host_rx_agent)

    gmii_host_rx_driver                      drv;
    gmii_host_rx_monitor                     mon;
    uvm_sequencer #(gmii_host_rx_ctrl_item)  seqr;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        mon = gmii_host_rx_monitor::type_id::create("mon", this);
        if (get_is_active() == UVM_ACTIVE) begin
            drv  = gmii_host_rx_driver::type_id::create("drv", this);
            seqr = uvm_sequencer #(gmii_host_rx_ctrl_item)::type_id::create("seqr", this);
        end
    endfunction

    function void connect_phase(uvm_phase phase);
        if (get_is_active() == UVM_ACTIVE)
            drv.seq_item_port.connect(seqr.seq_item_export);
    endfunction

endclass

`endif
