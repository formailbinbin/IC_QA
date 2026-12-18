//============================================================================
//  File      : gmii_apb_monitor.sv
//  Brief     : APB 配置口监视器
//============================================================================
`ifndef GMII_APB_MONITOR__SV
`define GMII_APB_MONITOR__SV

`timescale 1ns/1ps

class gmii_apb_monitor extends uvm_monitor;

    `uvm_component_utils(gmii_apb_monitor)

    virtual apb_if vif;
    uvm_analysis_port #(gmii_apb_item) ap;
    uvm_analysis_port #(gmii_apb_item) successful_ap;

    function new(string name, uvm_component parent);
        super.new(name, parent);
        ap = new("ap", this);
        successful_ap = new("successful_ap", this);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual apb_if)::get(this, "", "vif", vif))
            `uvm_fatal("NOVIF", "未配置 virtual apb_if")
    endfunction

    // RAL 收尾读也需要经过监视器预测。
    task run_phase(uvm_phase phase);
        forever begin
            @(vif.mon_cb);
            if (vif.presetn !== 1'b1) continue;

            if (vif.mon_cb.psel && vif.mon_cb.penable && vif.mon_cb.pready) begin
                gmii_apb_item tr;
                tr = gmii_apb_item::type_id::create("tr");
                tr.write  = vif.mon_cb.pwrite;
                tr.addr   = {24'h0, vif.mon_cb.paddr};
                tr.data   = vif.mon_cb.pwrite ? vif.mon_cb.pwdata : vif.mon_cb.prdata;
                tr.slverr = vif.mon_cb.pslverr;
                tr.irq    = vif.mon_cb.irq;
                `uvm_info("APBMON", tr.convert2string(), UVM_HIGH)
                ap.write(tr);
                if (!tr.slverr)
                    successful_ap.write(tr);
            end
        end
    endtask

endclass

`endif
