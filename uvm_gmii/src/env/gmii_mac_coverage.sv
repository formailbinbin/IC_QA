//============================================================================
//  File      : gmii_mac_line_monitor.sv
//  Brief     : 环境级监视器（GMII 发送线 / 接收线帧重组）
//============================================================================
`ifndef GMII_MAC_LINE_MONITOR__SV
`define GMII_MAC_LINE_MONITOR__SV

`timescale 1ns/1ps

class gmii_gtx_monitor extends uvm_monitor;

    `uvm_component_utils(gmii_gtx_monitor)

    virtual gmii_tx_if vif;
    uvm_analysis_port #(gmii_gtx_item) ap;

    function new(string name, uvm_component parent);
        super.new(name, parent);
        ap = new("ap", this);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual gmii_tx_if)::get(this, "", "vif", vif))
            `uvm_fatal("NOVIF", "未配置 virtual gmii_tx_if")
    endfunction

    task main_phase(uvm_phase phase);
        bit          in_frame;
        bit          pre_ok, sfd_ok, col_seen, er_seen;
        int unsigned pre_cnt;
        int unsigned idle_cnt, crs_cnt, crs_max;
        int unsigned ifg_s, crs_wait_s, crs_idle_max_s;
        int unsigned byte_idx, col_pos_s;
        bit [7:0]    raw[$];

        in_frame = 1'b0;
        idle_cnt = 0;
        crs_cnt  = 0;
        crs_max  = 0;

        forever begin
            @(vif.mon_cb);
            if (vif.rst_n !== 1'b1) begin
                in_frame = 1'b0;
                idle_cnt = 0;
                crs_cnt  = 0;
                crs_max  = 0;
                byte_idx = 0;
                col_pos_s = 0;
                raw.delete();
                continue;
            end

            if (vif.mon_cb.gtx_en) begin
                if (!in_frame) begin
                    in_frame   = 1'b1;
                    pre_cnt    = 0;
                    pre_ok     = 1'b1;
                    sfd_ok     = 1'b0;
                    col_seen   = 1'b0;
                    col_pos_s  = 0;
                    byte_idx   = 0;
                    er_seen    = 1'b0;
                    ifg_s      = idle_cnt;
                    crs_wait_s = crs_cnt;
                    crs_idle_max_s = crs_max;
                    idle_cnt   = 0;
                    crs_cnt    = 0;
                    crs_max    = 0;
                    raw.delete();
                end

                if (vif.mon_cb.col_mon && !col_seen) begin
                    col_seen  = 1'b1;
                    col_pos_s = byte_idx;
                end
                if (vif.mon_cb.gtx_er)  er_seen  = 1'b1;
                byte_idx++;

                if (!sfd_ok) begin
                    if (vif.mon_cb.gtx_d == 8'hD5)      sfd_ok = 1'b1;
                    else if (vif.mon_cb.gtx_d == 8'h55) pre_cnt++;
                    else                                pre_ok = 1'b0;
                end
                else begin
                    raw.push_back(vif.mon_cb.gtx_d);
                end
            end
            else begin
                if (in_frame) begin
                    gmii_gtx_item tr;
                    tr = gmii_gtx_item::type_id::create("tr");
                    tr.pre_cnt      = pre_cnt;
                    tr.pre_ok       = pre_ok;
                    tr.sfd_ok       = sfd_ok;
                    tr.raw          = raw;
                    tr.ifg          = ifg_s;
                    tr.crs_wait     = crs_wait_s;
                    tr.crs_idle_max = crs_idle_max_s;
                    tr.col_seen     = col_seen;
                    tr.col_pos      = col_pos_s;
                    tr.er_seen      = er_seen;
                    `uvm_info("GTXMON", tr.convert2string(), UVM_HIGH)
                    ap.write(tr);
                    in_frame = 1'b0;
                    raw.delete();
                end
                idle_cnt++;
                if (vif.mon_cb.crs_mon) begin
                    crs_cnt++;
                    if (crs_cnt > crs_max) crs_max = crs_cnt;
                end
                else begin
                    crs_cnt = 0;
                end
            end
        end
    endtask

endclass
class gmii_grx_monitor extends uvm_monitor;

    `uvm_component_utils(gmii_grx_monitor)

    virtual gmii_rx_if vif;
    uvm_analysis_port #(gmii_grx_item) ap;

    function new(string name, uvm_component parent);
        super.new(name, parent);
        ap = new("ap", this);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual gmii_rx_if)::get(this, "", "vif", vif))
            `uvm_fatal("NOVIF", "未配置 virtual gmii_rx_if")
    endfunction

    task main_phase(uvm_phase phase);
        bit          in_frame;
        bit          pre_ok, sfd_ok, er_seen;
        int unsigned pre_cnt;
        bit [7:0]    raw[$];

        in_frame = 1'b0;

        forever begin
            @(vif.mon_cb);
            if (vif.rst_n !== 1'b1) begin
                in_frame = 1'b0;
                raw.delete();
                continue;
            end

            if (vif.mon_cb.grx_dv) begin
                if (!in_frame) begin
                    in_frame = 1'b1;
                    pre_cnt  = 0;
                    pre_ok   = 1'b1;
                    sfd_ok   = 1'b0;
                    er_seen  = 1'b0;
                    raw.delete();
                end

                if (vif.mon_cb.grx_er) er_seen = 1'b1;

                if (!sfd_ok) begin
                    if (vif.mon_cb.grx_d == 8'hD5)      sfd_ok = 1'b1;
                    else if (vif.mon_cb.grx_d == 8'h55) pre_cnt++;
                    else                                pre_ok = 1'b0;
                end
                else begin
                    raw.push_back(vif.mon_cb.grx_d);
                end
            end
            else begin
                if (in_frame) begin
                    gmii_grx_item tr;
                    tr = gmii_grx_item::type_id::create("tr");
                    tr.pre_cnt = pre_cnt;
                    tr.pre_ok  = pre_ok;
                    tr.sfd_ok  = sfd_ok;
                    tr.raw     = raw;
                    tr.er_seen = er_seen;
                    `uvm_info("GRXMON", tr.convert2string(), UVM_HIGH)
                    ap.write(tr);
                    in_frame = 1'b0;
                    raw.delete();
                end
            end
        end
    endtask

endclass

`endif
