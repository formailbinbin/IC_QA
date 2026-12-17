//============================================================================
//  File      : axi4_dma_monitor.sv
//  Brief     : 被动监视器
//              - axi4_lite_monitor：CSR 口单拍事务
//              - axi4_burst_monitor：搬运口 AXI4 突发重组
//============================================================================
`ifndef AXI4_DMA_MONITOR__SV
`define AXI4_DMA_MONITOR__SV

//------------------------------------------------------------------------
// CSR 口监视器
//------------------------------------------------------------------------
class axi4_lite_monitor extends uvm_monitor;

    `uvm_component_utils(axi4_lite_monitor)

    virtual axi4_lite_if vif;
    uvm_analysis_port #(axi4_lite_item) ap;

    function new(string name, uvm_component parent);
        super.new(name, parent);
        ap = new("ap", this);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual axi4_lite_if)::get(this, "", "vif", vif))
            `uvm_fatal("NOVIF", "未配置 virtual axi4_lite_if")
    endfunction

    task run_phase(uvm_phase phase);
        bit          aw_got, w_got, ar_got;
        bit [AXI4_AW-1:0] aw_addr, ar_addr;
        bit [AXI4_DW-1:0] w_data;

        forever begin
            @(vif.mon_cb);
            if (vif.ARESETn !== 1'b1) begin
                aw_got = 1'b0;
                w_got  = 1'b0;
                ar_got = 1'b0;
                continue;
            end

            if (vif.mon_cb.AWVALID && vif.mon_cb.AWREADY) begin
                aw_got  = 1'b1;
                aw_addr = vif.mon_cb.AWADDR;
            end
            if (vif.mon_cb.WVALID && vif.mon_cb.WREADY) begin
                w_got  = 1'b1;
                w_data = vif.mon_cb.WDATA;
            end
            if (vif.mon_cb.BVALID && vif.mon_cb.BREADY && aw_got && w_got) begin
                axi4_lite_item tr;
                tr = axi4_lite_item::type_id::create("tr");
                tr.write = 1'b1;
                tr.addr  = aw_addr;
                tr.data  = w_data;
                tr.resp  = vif.mon_cb.BRESP;
                `uvm_info("MON", tr.convert2string(), UVM_HIGH)
                ap.write(tr);
                aw_got = 1'b0;
                w_got  = 1'b0;
            end

            if (vif.mon_cb.ARVALID && vif.mon_cb.ARREADY) begin
                ar_got  = 1'b1;
                ar_addr = vif.mon_cb.ARADDR;
            end
            if (vif.mon_cb.RVALID && vif.mon_cb.RREADY && ar_got) begin
                axi4_lite_item tr;
                tr = axi4_lite_item::type_id::create("tr");
                tr.write = 1'b0;
                tr.addr  = ar_addr;
                tr.data  = vif.mon_cb.RDATA;
                tr.resp  = vif.mon_cb.RRESP;
                `uvm_info("MON", tr.convert2string(), UVM_HIGH)
                ap.write(tr);
                ar_got = 1'b0;
            end
        end
    endtask

endclass

//------------------------------------------------------------------------
// 搬运口突发监视器
//------------------------------------------------------------------------
class axi4_burst_monitor extends uvm_monitor;

    `uvm_component_utils(axi4_burst_monitor)

    virtual axi4_if vif;
    uvm_analysis_port #(axi4_burst_item) ap;

    function new(string name, uvm_component parent);
        super.new(name, parent);
        ap = new("ap", this);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual axi4_if)::get(this, "", "vif", vif))
            `uvm_fatal("NOVIF", "未配置 virtual axi4_if")
    endfunction

    task run_phase(uvm_phase phase);
        bit               ar_got, aw_got, w_done;
        bit [AXI4_AW-1:0] ar_addr, aw_addr;
        bit [7:0]         ar_len, aw_len;
        bit [1:0]         r_resp;
        bit [AXI4_DW-1:0] r_data[$];
        bit [AXI4_DW-1:0] w_data[$];

        ar_got = 1'b0;
        aw_got = 1'b0;
        w_done = 1'b0;

        forever begin
            @(vif.mon_cb);
            if (vif.ARESETn !== 1'b1) begin
                ar_got = 1'b0;
                aw_got = 1'b0;
                w_done = 1'b0;
                r_data.delete();
                w_data.delete();
                continue;
            end

            //---------------- 读通道 ----------------
            if (vif.mon_cb.ARVALID && vif.mon_cb.ARREADY) begin
                ar_got  = 1'b1;
                ar_addr = vif.mon_cb.ARADDR;
                ar_len  = vif.mon_cb.ARLEN;
                r_resp  = 2'b00;
                r_data.delete();
            end

            if (ar_got && vif.mon_cb.RVALID && vif.mon_cb.RREADY) begin
                r_data.push_back(vif.mon_cb.RDATA);
                if (vif.mon_cb.RRESP != 2'b00) r_resp = vif.mon_cb.RRESP;
                if (vif.mon_cb.RLAST) begin
                    axi4_burst_item tr;
                    tr = axi4_burst_item::type_id::create("tr");
                    tr.write = 1'b0;
                    tr.addr  = ar_addr;
                    tr.len   = int'(ar_len) + 1;
                    tr.resp  = r_resp;
                    tr.data  = r_data;
                    tr.id    = vif.mon_cb.RID;
                    `uvm_info("MON", tr.convert2string(), UVM_HIGH)
                    ap.write(tr);
                    ar_got = 1'b0;
                    r_data.delete();
                end
            end

            //---------------- 写通道 ----------------
            if (vif.mon_cb.AWVALID && vif.mon_cb.AWREADY) begin
                aw_got  = 1'b1;
                aw_addr = vif.mon_cb.AWADDR;
                aw_len  = vif.mon_cb.AWLEN;
                w_done  = 1'b0;
                w_data.delete();
            end

            if (aw_got && vif.mon_cb.WVALID && vif.mon_cb.WREADY) begin
                w_data.push_back(vif.mon_cb.WDATA);
                if (vif.mon_cb.WLAST) w_done = 1'b1;
            end

            if (w_done && vif.mon_cb.BVALID && vif.mon_cb.BREADY) begin
                axi4_burst_item tr;
                tr = axi4_burst_item::type_id::create("tr");
                tr.write = 1'b1;
                tr.addr  = aw_addr;
                tr.len   = int'(aw_len) + 1;
                tr.resp  = vif.mon_cb.BRESP;
                tr.data  = w_data;
                tr.id    = vif.mon_cb.BID;
                `uvm_info("MON", tr.convert2string(), UVM_HIGH)
                ap.write(tr);
                aw_got = 1'b0;
                w_done = 1'b0;
                w_data.delete();
            end
        end
    endtask

endclass

`endif
