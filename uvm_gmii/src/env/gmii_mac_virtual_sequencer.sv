`ifndef GMII_MAC_VIRTUAL_SEQUENCER__SV
`define GMII_MAC_VIRTUAL_SEQUENCER__SV

class gmii_mac_virtual_sequencer extends uvm_sequencer #(uvm_sequence_item);
    `uvm_component_utils(gmii_mac_virtual_sequencer)

    uvm_sequencer #(gmii_apb_item)          apb_seqr;
    uvm_sequencer #(gmii_host_tx_item)      htx_seqr;
    uvm_sequencer #(gmii_phy_item)          phy_seqr;
    uvm_sequencer #(gmii_host_rx_ctrl_item) hrx_seqr;
    ral_block_CSR_GMII                     regmodel;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction
endclass

`endif
