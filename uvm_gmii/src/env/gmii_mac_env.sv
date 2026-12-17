//============================================================================
//  File      : gmii_mac_env.sv
//  Brief     : 验证环境
//              APB agent + 主机发送 agent + PHY agent + 主机接收 agent
//              + GMII 发送 / 接收线监视器 + 参考模型（纯模型）+ 检查器 + 功能覆盖率
//============================================================================
`ifndef GMII_MAC_ENV__SV
`define GMII_MAC_ENV__SV

class gmii_mac_env extends uvm_env;

    `uvm_component_utils(gmii_mac_env)

    gmii_apb_agent             apb_agent;
    gmii_host_tx_agent         htx_agent;
    gmii_phy_agent             phy_agent;
    gmii_host_rx_agent         hrx_agent;
    gmii_gtx_monitor           gtx_mon;
    gmii_grx_monitor           grx_mon;
    gmii_mac_rm                rm;
    gmii_mac_checker           chk;
    gmii_mac_coverage          cov;
    gmii_mac_env_cfg           cfg;
    gmii_mac_virtual_sequencer vsqr;
    ral_block_CSR_GMII         regmodel;
    gmii_apb_reg_adapter       reg_adapter;
    uvm_reg_predictor #(gmii_apb_item) reg_predictor;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(gmii_mac_env_cfg)::get(this, "", "cfg", cfg))
            cfg = gmii_mac_env_cfg::type_id::create("cfg");
        vsqr = gmii_mac_virtual_sequencer::type_id::create("vsqr", this);
        regmodel = ral_block_CSR_GMII::type_id::create("regmodel");
        regmodel.build();
        regmodel.set_hdl_path_root("harness.U_DUT.u_csr");
        regmodel.lock_model();
        regmodel.reset();
        reg_adapter = gmii_apb_reg_adapter::type_id::create("reg_adapter");
        reg_predictor = uvm_reg_predictor#(gmii_apb_item)::type_id::create("reg_predictor", this);
        apb_agent = gmii_apb_agent::type_id::create("apb_agent", this);
        htx_agent = gmii_host_tx_agent::type_id::create("htx_agent", this);
        phy_agent = gmii_phy_agent::type_id::create("phy_agent", this);
        hrx_agent = gmii_host_rx_agent::type_id::create("hrx_agent", this);
        gtx_mon   = gmii_gtx_monitor::type_id::create("gtx_mon", this);
        grx_mon   = gmii_grx_monitor::type_id::create("grx_mon", this);
        rm        = gmii_mac_rm::type_id::create("rm", this);
        chk       = gmii_mac_checker::type_id::create("chk", this);
        cov       = gmii_mac_coverage::type_id::create("cov", this);
    endfunction

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        vsqr.apb_seqr = apb_agent.seqr;
        vsqr.htx_seqr = htx_agent.seqr;
        vsqr.phy_seqr = phy_agent.seqr;
        vsqr.hrx_seqr = hrx_agent.seqr;
        vsqr.regmodel = regmodel;

        regmodel.default_map.set_sequencer(apb_agent.seqr, reg_adapter);
        regmodel.default_map.set_auto_predict(0);
        reg_predictor.map = regmodel.default_map;
        reg_predictor.adapter = reg_adapter;
        // UVM 1.2 predictor 不检查 bus2reg 返回的 status。
        apb_agent.mon.successful_ap.connect(reg_predictor.bus_in);

        // APB
        apb_agent.mon.ap.connect(rm.apb_fifo.analysis_export);
        apb_agent.mon.ap.connect(chk.apb_fifo.analysis_export);
        apb_agent.mon.ap.connect(cov.analysis_export);

        // 主机发送流 / GMII 发送线
        htx_agent.mon.ap.connect(rm.htx_fifo.analysis_export);
        htx_agent.mon.ap.connect(cov.htx_imp);
        gtx_mon.ap.connect(rm.gtx_fifo.analysis_export);
        gtx_mon.ap.connect(chk.gtx_fifo.analysis_export);
        gtx_mon.ap.connect(cov.gtx_imp);

        // GMII 接收线 / 主机接收流
        grx_mon.ap.connect(rm.grx_fifo.analysis_export);
        grx_mon.ap.connect(cov.grx_imp);
        hrx_agent.mon.ap.connect(rm.hrx_fifo.analysis_export);
        hrx_agent.mon.ap.connect(chk.hrx_fifo.analysis_export);
        hrx_agent.mon.ap.connect(cov.hrx_imp);

        // 参考模型期望 -> 检查器；参考模型判定结果 -> 覆盖率
        rm.exp_ap.connect(chk.exp_fifo.analysis_export);
        rm.verdict_ap.connect(cov.verdict_imp);
    endfunction

    //--------------------------------------------------------------------
    //  shutdown_phase：唯一的收口检查入口（无需用例显式调用）
    //    runtime 分支在 main_phase 之后执行 shutdown_phase，
    //    静态检查与计数器读检查全部合并在此 phase 内完成
    //--------------------------------------------------------------------
    task shutdown_phase(uvm_phase phase);
        int unsigned n_fail;

        phase.raise_objection(this);

        if (cfg.eoc_on) begin
            n_fail = end_of_check_static();
            if (n_fail == 0)
                `uvm_info("ENV", "END_OF_CHECK 静态检查通过", UVM_NONE)
            end_of_check();
        end

        // 发布收尾期望（计数器终值 + 残留期望队列），供检查器 report_phase 比对
        rm.publish_final();
        wait (chk.final_got);
        #0;
        phase.drop_objection(this);
    endtask

    //--------------------------------------------------------------------
    //  end_of_check：收口检查（任务）
    //    - 读 TX_CNT / RX_CNT / ERR_CNT / COL_CNT，与参考模型统计逐项比对
    //    期望队列残留仍由检查器 report_phase 负责，此处不重复
    //--------------------------------------------------------------------
    task end_of_check();
        uvm_reg_data_t tx_cnt, rx_cnt, err_cnt, col_cnt;
        uvm_status_e tx_status, rx_status, err_status, col_status;
        int unsigned n_fail;

        n_fail = 0;

        regmodel.TX_CNT.read(tx_status, tx_cnt, UVM_FRONTDOOR);
        regmodel.RX_CNT.read(rx_status, rx_cnt, UVM_FRONTDOOR);
        regmodel.ERR_CNT.read(err_status, err_cnt, UVM_FRONTDOOR);
        regmodel.COL_CNT.read(col_status, col_cnt, UVM_FRONTDOOR);
        if (tx_status != UVM_IS_OK || rx_status != UVM_IS_OK ||
            err_status != UVM_IS_OK || col_status != UVM_IS_OK) begin
            `uvm_error("ENV", $sformatf("END_OF_CHECK: RAL read failed: TX=%s RX=%s ERR=%s COL=%s",
                                       tx_status.name(), rx_status.name(), err_status.name(), col_status.name()))
            return;
        end

        if (tx_cnt != rm.s_tx_cnt) begin
            `uvm_error("ENV", $sformatf("END_OF_CHECK：TX_CNT 读回 %0d，模型 %0d", tx_cnt, rm.s_tx_cnt))
            n_fail++;
        end
        if (rx_cnt != rm.s_rx_cnt) begin
            `uvm_error("ENV", $sformatf("END_OF_CHECK：RX_CNT 读回 %0d，模型 %0d", rx_cnt, rm.s_rx_cnt))
            n_fail++;
        end
        if (err_cnt != rm.s_err_cnt) begin
            `uvm_error("ENV", $sformatf("END_OF_CHECK：ERR_CNT 读回 %0d，模型 %0d", err_cnt, rm.s_err_cnt))
            n_fail++;
        end
        if (col_cnt != rm.s_col_cnt) begin
            `uvm_error("ENV", $sformatf("END_OF_CHECK：COL_CNT 读回 %0d，模型 %0d", col_cnt, rm.s_col_cnt))
            n_fail++;
        end

        if (n_fail == 0)
            `uvm_info("ENV", $sformatf("END_OF_CHECK 计数器读检查通过：TX=%0d RX=%0d ERR=%0d COL=%0d",
                                       tx_cnt, rx_cnt, err_cnt, col_cnt), UVM_NONE)
    endtask

    //--------------------------------------------------------------------
    //  end_of_check_static：静态收口检查（函数，由 shutdown_phase 调用）
    //    - DUT 关键输出不得为 X/Z
    //    - 线上不得残留发送 / 接收活动
    //    - 参考模型的接收缓冲与描述符占用必须归零
    //--------------------------------------------------------------------
    function int unsigned end_of_check_static();
        int unsigned n;

        n = 0;

        // 1) DUT 关键输出不得为 X/Z
        if ($isunknown({gtx_mon.vif.gtx_d, gtx_mon.vif.gtx_en, gtx_mon.vif.gtx_er})) begin
            `uvm_error("ENV", "END_OF_CHECK：GMII 发送输出存在 X/Z")
            n++;
        end
        // rx_dout 直连接收缓冲，仅在 rx_dout_valid 有效时才有定义。
        if ($isunknown({grx_mon.vif.rx_dout_valid, grx_mon.vif.rx_dout_last}) ||
            (grx_mon.vif.rx_dout_valid && $isunknown(grx_mon.vif.rx_dout))) begin
            `uvm_error("ENV", "END_OF_CHECK：主机接收输出存在 X/Z")
            n++;
        end
        if ($isunknown({apb_agent.mon.vif.prdata, apb_agent.mon.vif.pready, apb_agent.mon.vif.pslverr})) begin
            `uvm_error("ENV", "END_OF_CHECK：APB 输出存在 X/Z")
            n++;
        end

        // 2) 线上不得残留活动
        if (gtx_mon.vif.gtx_en !== 1'b0) begin
            `uvm_error("ENV", "END_OF_CHECK：结束时 gtx_en 仍为高，线上存在未发完的帧")
            n++;
        end
        if (grx_mon.vif.rx_dout_valid !== 1'b0) begin
            `uvm_error("ENV", "END_OF_CHECK：结束时 rx_dout_valid 仍为高，主机侧有未读完的帧")
            n++;
        end

        // 3) 接收缓冲与描述符占用必须归零
        if ((rm.occ_desc != 0) || (rm.occ_bytes != 0)) begin
            `uvm_error("ENV", $sformatf("END_OF_CHECK：接收缓冲未排空 occ_desc=%0d occ_bytes=%0d",
                                        rm.occ_desc, rm.occ_bytes))
            n++;
        end

        return n;
    endfunction

endclass

`endif
