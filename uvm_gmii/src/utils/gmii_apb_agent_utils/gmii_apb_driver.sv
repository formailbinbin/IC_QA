//============================================================================
//  File      : gmii_apb_driver.sv
//  Brief     : APB 主机驱动（单拍读写）
//============================================================================
`ifndef GMII_APB_DRIVER__SV
`define GMII_APB_DRIVER__SV

`timescale 1ns/1ps

class gmii_apb_driver extends uvm_driver #(gmii_apb_item);

    `uvm_component_utils(gmii_apb_driver)

    virtual apb_if vif;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual apb_if)::get(this, "", "vif", vif))
            `uvm_fatal("NOVIF", "未配置 virtual apb_if")
    endfunction

    task main_phase(uvm_phase phase);
        idle();
        wait (vif.presetn === 1'b1);
        repeat (2) @(vif.drv_cb);
        serve_items();
    endtask

    // shutdown_phase 期间仍需响应 APB 读事务（env 的 end_of_check）
    task shutdown_phase(uvm_phase phase);
        serve_items();
    endtask

    task serve_items();
        forever begin
            gmii_apb_item tr;
            seq_item_port.get_next_item(tr);
            drive(tr);
            seq_item_port.item_done();
        end
    endtask

    task automatic idle();
        @(vif.drv_cb);
        vif.drv_cb.paddr   <= 8'h00;
        vif.drv_cb.pwdata  <= 32'h0;
        vif.drv_cb.pwrite  <= 1'b0;
        vif.drv_cb.psel    <= 1'b0;
        vif.drv_cb.penable <= 1'b0;
    endtask

    task automatic drive(gmii_apb_item tr);
        // 建立拍
        @(vif.drv_cb);
        vif.drv_cb.paddr   <= tr.addr[7:0];
        vif.drv_cb.pwdata  <= tr.data;
        vif.drv_cb.pwrite  <= tr.write;
        vif.drv_cb.psel    <= 1'b1;
        vif.drv_cb.penable <= 1'b0;

        // 访问拍
        @(vif.drv_cb);
        vif.drv_cb.penable <= 1'b1;

        do @(vif.drv_cb); while (!vif.drv_cb.pready);

        if (!tr.write) tr.data = vif.drv_cb.prdata;
        tr.slverr = vif.drv_cb.pslverr;

        vif.drv_cb.psel    <= 1'b0;
        vif.drv_cb.penable <= 1'b0;
        vif.drv_cb.pwrite  <= 1'b0;
    endtask

endclass

`endif
