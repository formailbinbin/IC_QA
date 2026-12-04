//============================================================================
//  File      : ahb_sram_monitor.sv
//  Brief     : 逐拍采样 AHB 总线，拼出完整事务送 scoreboard / coverage
//============================================================================
`ifndef AHB_SRAM_MONITOR__SV
`define AHB_SRAM_MONITOR__SV

class ahb_sram_monitor extends uvm_monitor;

    `uvm_component_utils(ahb_sram_monitor)

    virtual ahb_sram_if        vif;
    uvm_analysis_port #(ahb_sram_item) ap;
    ahb_sram_item              m_pend;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        ap = new("ap", this);
        if (!uvm_config_db#(virtual ahb_sram_if)::get(this, "", "vif", vif))
            `uvm_fatal("NOVIF", "未配置 virtual ahb_sram_if")
    endfunction

    task run_phase(uvm_phase phase);
        forever begin
            @(vif.mon_cb);

            // 数据相位：结束上一拍的传输
            if (m_pend != null && vif.mon_cb.HREADY) begin
                if (m_pend.write) m_pend.wdata.push_back(vif.mon_cb.HWDATA);
                else              m_pend.rdata.push_back(vif.mon_cb.HRDATA);
                ap.write(m_pend);
                m_pend = null;
            end

            // 地址相位：NONSEQ / SEQ 且总线 ready
            if (vif.mon_cb.HSEL && vif.mon_cb.HTRANS[1] && vif.mon_cb.HREADY) begin
                m_pend       = ahb_sram_item::type_id::create("m_pend");
                m_pend.addr  = vif.mon_cb.HADDR;
                m_pend.write = vif.mon_cb.HWRITE;
                m_pend.size  = vif.mon_cb.HSIZE;
                m_pend.beats = 1;
            end
        end
    endtask

endclass

`endif
