//============================================================================
//  File      : ahb_sram_env.sv
//  Brief     : UVM 环境（agent + rm + coverage）
//============================================================================
`ifndef AHB_SRAM_ENV__SV
`define AHB_SRAM_ENV__SV

class ahb_sram_env extends uvm_env;

    `uvm_component_utils(ahb_sram_env)

    ahb_sram_agent    agent;
    ahb_sram_rm       rm;
    ahb_sram_coverage cov;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        agent = ahb_sram_agent::type_id::create("agent", this);
        rm    = ahb_sram_rm::type_id::create("rm", this);
        cov   = ahb_sram_coverage::type_id::create("cov", this);
    endfunction

    function void connect_phase(uvm_phase phase);
        agent.mon.ap.connect(rm.imp);
        agent.mon.ap.connect(cov.analysis_export);
    endfunction

endclass

`endif
