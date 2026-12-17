//============================================================================
//  File      : gmii_mac_coverage.sv
//  Brief     : 功能覆盖率
//              - cg_csr        ：APB 寄存器访问（地址 × 方向 × 错误响应）
//              - cg_htx        ：主机发送帧长度
//              - cg_gtx        ：GMII 发送线帧长 / 帧间间隙 / 冲突 / TX_ER / 载波等待
//              - cg_hrx        ：主机接收帧长度
//              - cg_rx_verdict ：接收帧判定（总长 × 目的地址类型 × 丢弃原因 ×
//                                 混杂模式 × 双工模式）
//============================================================================
`ifndef GMII_MAC_COVERAGE__SV
`define GMII_MAC_COVERAGE__SV

class gmii_mac_coverage extends uvm_subscriber #(gmii_apb_item);

    `uvm_component_utils(gmii_mac_coverage)

    uvm_analysis_imp_htx #(gmii_host_tx_item,     gmii_mac_coverage) htx_imp;
    uvm_analysis_imp_gtx #(gmii_gtx_item,         gmii_mac_coverage) gtx_imp;
    uvm_analysis_imp_grx #(gmii_grx_item,         gmii_mac_coverage) grx_imp;
    uvm_analysis_imp_hrx #(gmii_host_rx_item,     gmii_mac_coverage) hrx_imp;
    uvm_analysis_imp_verdict #(gmii_rx_verdict_item, gmii_mac_coverage) verdict_imp;

    gmii_apb_item          tr_apb;
    gmii_host_tx_item      tr_htx;
    gmii_gtx_item          tr_gtx;
    gmii_grx_item          tr_grx;
    gmii_host_rx_item      tr_hrx;
    gmii_rx_verdict_item   tr_v;

    //------------------------------------------------------------------------
    covergroup cg_csr;
        cp_reg : coverpoint tr_apb.addr[7:0] {
            bins ctrl     = {8'h00};
            bins status   = {8'h04};
            bins addr_lo  = {8'h08};
            bins addr_hi  = {8'h0C};
            bins ipg      = {8'h10};
            bins maxlen   = {8'h14};
            bins slot     = {8'h18};
            bins cnt_clr  = {8'h1C};
            bins tx_cnt   = {8'h20};
            bins rx_cnt   = {8'h24};
            bins err_cnt  = {8'h28};
            bins col_cnt  = {8'h2C};
            bins version  = {8'h30};
            bins unmapped = default;
        }
        cp_dir : coverpoint tr_apb.write;
        cp_err : coverpoint tr_apb.slverr;
        cx_reg_dir : cross cp_reg, cp_dir;
    endgroup

    //------------------------------------------------------------------------
    covergroup cg_htx;
        cp_len : coverpoint tr_htx.data.size() {
            bins one   = {1};
            bins short = {[2:59]};
            bins min   = {60};
            bins mid   = {[61:1499]};
            bins max   = {1500};
            bins over  = {[1501:2048]};
        }
    endgroup

    //------------------------------------------------------------------------
    covergroup cg_gtx;
        cp_len : coverpoint tr_gtx.raw.size() {
            bins runt  = {[0:4]};
            bins short = {[5:63]};
            bins min   = {64};
            bins mid   = {[65:1517]};
            bins max   = {1518};
            bins over  = {[1519:4100]};
        }
        cp_ifg : coverpoint tr_gtx.ifg {
            bins g8     = {8};
            bins g9_12  = {[9:12]};
            bins g13_16 = {[13:16]};
            bins g_big  = {[17:1000000]};
        }
        cp_col : coverpoint tr_gtx.col_seen;
        cp_er  : coverpoint tr_gtx.er_seen;
        cp_crs_idle : coverpoint tr_gtx.crs_idle_max {
            bins none  = {0};
            bins few   = {[1:63]};
            bins defer = {[64:1000000]};
        }
    endgroup

    //------------------------------------------------------------------------
    covergroup cg_hrx;
        cp_len : coverpoint tr_hrx.data.size() {
            bins min  = {60};
            bins mid  = {[61:1499]};
            bins max  = {1500};
            bins over = {[1501:2048]};
        }
    endgroup

    //------------------------------------------------------------------------
    covergroup cg_rx_verdict;
        cp_total : coverpoint tr_v.total_len {
            bins runt = {[0:63]};
            bins min  = {64};
            bins mid  = {[65:1517]};
            bins max  = {1518};
            bins over = {[1519:4096]};
        }
        cp_da : coverpoint tr_v.da_type {
            bins unicast  = {GMII_DA_UNICAST};
            bins bcast    = {GMII_DA_BROADCAST};
            bins mcast    = {GMII_DA_MULTICAST};
            bins mismatch = {GMII_DA_MISMATCH};
            bins short    = {GMII_DA_SHORT};
        }
        cp_err : coverpoint tr_v.err_type {
            bins none  = {GMII_ERR_NONE};
            bins frame = {GMII_ERR_FRAME};
            bins len   = {GMII_ERR_LEN};
            bins crc   = {GMII_ERR_CRC};
            bins da    = {GMII_ERR_DA};
            bins ovf   = {GMII_ERR_OVF};
        }
        cp_accept  : coverpoint tr_v.accept;
        cp_promisc : coverpoint tr_v.promisc;
        cp_duplex  : coverpoint tr_v.full_duplex;
        cx_promisc_da   : cross cp_promisc, cp_da;
        cx_duplex_accept: cross cp_duplex, cp_accept;
    endgroup

    //------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
        htx_imp     = new("htx_imp", this);
        gtx_imp     = new("gtx_imp", this);
        grx_imp     = new("grx_imp", this);
        hrx_imp     = new("hrx_imp", this);
        verdict_imp = new("verdict_imp", this);
        cg_csr         = new();
        cg_htx         = new();
        cg_gtx         = new();
        cg_hrx         = new();
        cg_rx_verdict  = new();
    endfunction

    function void write(gmii_apb_item t);
        tr_apb = t;
        cg_csr.sample();
    endfunction

    function void write_htx(gmii_host_tx_item t);
        tr_htx = t;
        cg_htx.sample();
    endfunction

    function void write_gtx(gmii_gtx_item t);
        tr_gtx = t;
        cg_gtx.sample();
    endfunction

    function void write_grx(gmii_grx_item t);
        tr_grx = t;
    endfunction

    function void write_hrx(gmii_host_rx_item t);
        tr_hrx = t;
        cg_hrx.sample();
    endfunction

    function void write_verdict(gmii_rx_verdict_item t);
        tr_v = t;
        cg_rx_verdict.sample();
    endfunction

    function void report_phase(uvm_phase phase);
        `uvm_info("COV", $sformatf("CSR 覆盖率 %0.2f%%, 主机发送 %0.2f%%, GMII 发送 %0.2f%%, 主机接收 %0.2f%%, 接收判定 %0.2f%%",
                                   cg_csr.get_coverage(), cg_htx.get_coverage(),
                                   cg_gtx.get_coverage(), cg_hrx.get_coverage(),
                                   cg_rx_verdict.get_coverage()), UVM_NONE)
        `uvm_info("COV", $sformatf("GMII 发送细分：帧长 %0.2f%%, 帧间间隙 %0.2f%%, 冲突 %0.2f%%, TX_ER %0.2f%%, 空闲载波 %0.2f%%",
                                   cg_gtx.cp_len.get_coverage(), cg_gtx.cp_ifg.get_coverage(),
                                   cg_gtx.cp_col.get_coverage(), cg_gtx.cp_er.get_coverage(),
                                   cg_gtx.cp_crs_idle.get_coverage()), UVM_NONE)
        `uvm_info("COV", $sformatf("接收判定细分：总长 %0.2f%%, 目的地址 %0.2f%%, 丢弃原因 %0.2f%%, 混杂×地址 %0.2f%%, 双工×提交 %0.2f%%",
                                   cg_rx_verdict.cp_total.get_coverage(), cg_rx_verdict.cp_da.get_coverage(),
                                   cg_rx_verdict.cp_err.get_coverage(),
                                   cg_rx_verdict.cx_promisc_da.get_coverage(),
                                   cg_rx_verdict.cx_duplex_accept.get_coverage()), UVM_NONE)
    endfunction

endclass

`endif
