`ifndef GMII_MAC_ENV_CFG__SV
`define GMII_MAC_ENV_CFG__SV

class gmii_mac_env_cfg extends uvm_object;
    `uvm_object_utils(gmii_mac_env_cfg)

    bit eoc_on = 1;

    function new(string name = "gmii_mac_env_cfg");
        super.new(name);
    endfunction
endclass

`endif
