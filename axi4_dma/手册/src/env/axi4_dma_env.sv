//============================================================================
//  File      : axi4_dma_env.sv
//  Brief     : 验证环境（CSR agent + 搬运口被动 monitor + rm + coverage）
//============================================================================
`ifndef AXI4_DMA_ENV__SV
`define AXI4_DMA_ENV__SV

class axi4_dma_env extends uvm_env;

    `uvm_component_utils(axi4_dma_env)

    axi4_dma_agent     agent;
    axi4_burst_monitor bus_mon;
    axi4_dma_rm        rm;
    axi4_dma_coverage  cov;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        agent   = axi4_dma_agent::type_id::create("agent", this);
        bus_mon = axi4_burst_monitor::type_id::create("bus_mon", this);
        rm      = axi4_dma_rm::type_id::create("rm", this);
        cov     = axi4_dma_coverage::type_id::create("cov", this);
    endfunction

    function void connect_phase(uvm_phase phase);
        bus_mon.ap.connect(rm.bus_imp);
        bus_mon.ap.connect(cov.bus_imp);
        agent.mon.ap.connect(cov.analysis_export);
    endfunction

endclass

`endif
