//============================================================================
//  File      : gmii_mac_checker.sv
//  Brief     : GMII MAC 检查器（比对 + 报错，唯一判定出口）
//              两个入口：
//                - 预期数据入口 exp_imp ：参考模型 gmii_mac_rm 发布的期望项
//                - DUT 数据入口        ：APB / GMII 发送线 / 主机接收流
//                                         （analysis fifo，线程内阻塞取）
//              每个数据流一个线程：阻塞取 DUT 观测 -> 弹出队首期望项 -> 比对，
//              命中 / 失配分别计数；检查器不持有模型句柄，不维护任何 DUT 状态
//              - APB：未映射地址的 PSLVERR / 读数据、已映射地址的 PSLVERR、
//                每次读回与影子 CSR 期望值比对
//              - 发送线：前导码 / SFD 结构、TX_ER 与配置一致性、线上 FCS 自洽、
//                与主机期望帧按序逐字节比对、帧间间隙、半双工载波侦听、FIFO 深度
//              - 主机接收流：与模型期望帧按序比对（长度 + 逐字节）
//              - 收尾：残留期望帧、无帧观测、CSR 计数器与模型统计交叉核对
//              - 汇总报告：期望 / 观测条数、命中数、失配数、未配对数与 PASS / FAIL
//============================================================================
`ifndef GMII_MAC_CHECKER__SV
`define GMII_MAC_CHECKER__SV

class gmii_mac_checker extends uvm_component;

    `uvm_component_utils(gmii_mac_checker)

    //---------------- DUT 数据入口（analysis fifo，线程内阻塞取） ----------------
    uvm_tlm_analysis_fifo #(gmii_apb_item)     apb_fifo;
    uvm_tlm_analysis_fifo #(gmii_gtx_item)     gtx_fifo;
    uvm_tlm_analysis_fifo #(gmii_host_rx_item) hrx_fifo;

    //---------------- 预期数据入口 ----------------
    uvm_tlm_analysis_fifo #(gmii_exp_item) exp_fifo;

    //---------------- 期望队列（按数据流） ----------------
    gmii_exp_item apb_exp_q[$];
    gmii_exp_item gtx_exp_q[$];
    gmii_exp_item hrx_exp_q[$];
    gmii_exp_item final_exp;
    bit           final_got;

    //---------------- 检查开关（由序列按用例设置） ----------------
    bit          chk_tx = 1'b1;
    bit          chk_rx = 1'b1;

    //---------------- 序列回填的计数器读值 ----------------
    bit          csr_cnt_valid;
    int unsigned csr_tx_cnt, csr_rx_cnt, csr_err_cnt, csr_col_cnt;

    //---------------- 统计 ----------------
    int unsigned n_err;

    //---------------- 汇总统计（按数据流：APB / GTX / HRX） ----------------
    int unsigned n_exp[3];           // 收到的期望项
    int unsigned n_dut[3];           // 收到的 DUT 观测
    int unsigned n_matched[3];       // 比对一致
    int unsigned n_mismatched[3];    // 比对失配
    int unsigned n_not_found_exp[3]; // DUT 观测到达时没有可用期望

    function new(string name, uvm_component parent);
        super.new(name, parent);
        apb_fifo = new("apb_fifo", this);
        gtx_fifo = new("gtx_fifo", this);
        hrx_fifo = new("hrx_fifo", this);
        exp_fifo = new("exp_fifo", this);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);

        // 模型 CRC 函数自检：CRC-32("123456789") = 0xCBF43926
        begin
            bit [7:0] d[$];
            d.delete();
            for (int i = 0; i < 9; i++) d.push_back(8'h31 + i[7:0]);
            if (gmii_crc32(d) !== 32'hCBF4_3926)
                err($sformatf("CRC 自检失败：得到 0x%08h，期望 0xCBF43926", gmii_crc32(d)));
        end
    endfunction

    // 三个比对线程贯穿整个 run 阶段（含 shutdown_phase 的收尾读）
    task run_phase(uvm_phase phase);
        fork
            apb_thread();
            gtx_thread();
            hrx_thread();
            forever begin
                gmii_exp_item x;
                exp_fifo.get(x);
                write_exp(x);
            end
        join
    endtask

    function void err(string msg);
        n_err++;
        `uvm_error("CHK", msg)
    endfunction

    //====================================================================
    //  DUT 数据入口：阻塞取观测 -> 弹出队首期望 -> 比对
    //====================================================================
    task apb_thread();
        gmii_apb_item tr;

        forever begin
            apb_fifo.get(tr);
            n_dut[GMII_EXP_APB]++;

            wait (n_exp[GMII_EXP_APB] >= n_dut[GMII_EXP_APB]);
            if (cmp_apb(tr, apb_exp_q.pop_front())) begin
                n_matched[GMII_EXP_APB]++;
                `uvm_info("CHK", $sformatf("APB 比对一致：%s", tr.convert2string()), UVM_HIGH)
            end
            else begin
                n_mismatched[GMII_EXP_APB]++;
            end
        end
    endtask

    task gtx_thread();
        gmii_gtx_item tr;

        forever begin
            gtx_fifo.get(tr);
            n_dut[GMII_EXP_GTX]++;

            wait (n_exp[GMII_EXP_GTX] >= n_dut[GMII_EXP_GTX]);
            if (cmp_gtx(tr, gtx_exp_q.pop_front())) begin
                n_matched[GMII_EXP_GTX]++;
                `uvm_info("CHK", $sformatf("发送帧比对一致：%s", tr.convert2string()), UVM_HIGH)
            end
            else begin
                n_mismatched[GMII_EXP_GTX]++;
            end
        end
    endtask

    task hrx_thread();
        gmii_host_rx_item tr;

        forever begin
            hrx_fifo.get(tr);
            n_dut[GMII_EXP_HRX]++;

            wait (n_exp[GMII_EXP_HRX] >= n_dut[GMII_EXP_HRX]);
            if (cmp_hrx(tr, hrx_exp_q.pop_front())) begin
                n_matched[GMII_EXP_HRX]++;
                `uvm_info("CHK", $sformatf("接收帧比对一致：%s", tr.convert2string()), UVM_HIGH)
            end
            else begin
                n_mismatched[GMII_EXP_HRX]++;
            end
        end
    endtask

    //====================================================================
    //  预期数据入口：按类型入队，等待对应的 DUT 观测
    //====================================================================
    function void write_exp(gmii_exp_item x);
        case (x.kind)
            GMII_EXP_APB: begin
                n_exp[GMII_EXP_APB]++;
                apb_exp_q.push_back(x);
            end
            GMII_EXP_GTX: begin
                n_exp[GMII_EXP_GTX]++;
                gtx_exp_q.push_back(x);
            end
            GMII_EXP_HRX: begin
                n_exp[GMII_EXP_HRX]++;
                hrx_exp_q.push_back(x);
            end
            GMII_EXP_FINAL: begin
                final_exp = x;
                final_got = 1'b1;
            end
            default: err($sformatf("未知的期望项类型 kind=%0d", x.kind));
        endcase
    endfunction

    //====================================================================
    //  APB：影子寄存器读回比对（返回 1 = 一致）
    //====================================================================
    function bit cmp_apb(gmii_apb_item t, gmii_exp_item e);
        bit ok;
        ok = 1'b1;

        if (!e.mapped) begin
            if (!t.slverr) begin
                err($sformatf("未映射地址 0x%02h 访问未返回 PSLVERR: %s",
                              t.addr[7:0], t.convert2string()));
                ok = 1'b0;
            end
            else if (!t.write && (t.data !== 32'h0)) begin
                err($sformatf("未映射地址 0x%02h 读数据非 0: 0x%08h", t.addr[7:0], t.data));
                ok = 1'b0;
            end
        end
        else begin
            if (t.slverr) begin
                err($sformatf("已映射地址 0x%02h 返回 PSLVERR: %s", t.addr[7:0], t.convert2string()));
                ok = 1'b0;
            end
            if (!t.write && (t.data !== e.exp_rdata)) begin
                err($sformatf("寄存器 0x%02h 读回 0x%08h，期望 0x%08h",
                              t.addr[7:0], t.data, e.exp_rdata));
                ok = 1'b0;
            end
        end

        return ok;
    endfunction

    //====================================================================
    //  GMII 发送线：与模型期望比对（返回 1 = 一致）
    //====================================================================
    function bit cmp_gtx(gmii_gtx_item t, gmii_exp_item e);
        int unsigned  n_raw;
        int           dlen;
        bit [7:0]     data[$];
        bit [31:0]    fcs_got, fcs_exp;
        bit           ok;

        ok = 1'b1;

        //---------------- 冲突放弃帧 ----------------
        if (e.abort) begin
            if (e.over_col && !e.has_exp) begin
                err("冲突放弃帧但没有对应的期望发送帧");
                ok = 1'b0;
            end
            `uvm_info("CHK", $sformatf("发送帧被冲突放弃（累计 %0d 次）", e.col_cnt), UVM_HIGH)
            return ok;
        end

        //---------------- 完整帧 ----------------
        n_raw = t.raw.size();

        if (!t.pre_ok || !t.sfd_ok || (t.pre_cnt != 7)) begin
            err($sformatf("发送帧前导码 / SFD 结构错误：pre=%0d pre_ok=%0b sfd_ok=%0b",
                          t.pre_cnt, t.pre_ok, t.sfd_ok));
            ok = 1'b0;
        end

        if (t.er_seen !== e.er_exp) begin
            err($sformatf("TX_ER 与配置不符：线上 %0b，配置 %0b", t.er_seen, e.er_exp));
            ok = 1'b0;
        end

        if (!e.raw_ok) begin
            err($sformatf("发送帧长度不足：raw=%0d", n_raw));
            return 1'b0;
        end

        dlen    = n_raw - 4;
        data    = t.raw[0:dlen-1];
        fcs_got = {t.raw[dlen+3], t.raw[dlen+2], t.raw[dlen+1], t.raw[dlen]};
        fcs_exp = gmii_crc32(data);

        if (fcs_got !== fcs_exp) begin
            err($sformatf("发送帧 FCS 错误：线上 0x%08h，期望 0x%08h", fcs_got, fcs_exp));
            ok = 1'b0;
        end

        if (!e.has_exp) begin
            err($sformatf("线上出现未预期的发送帧 len=%0d", dlen));
            ok = 1'b0;
        end
        else if (e.exp_len != dlen) begin
            err($sformatf("发送帧长度不符：线上 %0d，期望 %0d", dlen, e.exp_len));
            ok = 1'b0;
        end
        else begin
            for (int i = 0; i < dlen; i++) begin
                if (e.exp_data[i] !== data[i]) begin
                    err($sformatf("发送帧数据不符：第 %0d 字节 线上 0x%02h 期望 0x%02h",
                                  i, data[i], e.exp_data[i]));
                    ok = 1'b0;
                    break;
                end
            end
        end

        if (t.ifg < e.exp_ifg) begin
            err($sformatf("帧间间隙不足：实测 %0d，上一帧结束时配置下限 %0d", t.ifg, e.exp_ifg));
            ok = 1'b0;
        end

        if (!e.full_duplex && (t.crs_wait >= 8)) begin
            err($sformatf("半双工下在 CRS 连续有效 %0d 拍后仍启动发送", t.crs_wait));
            ok = 1'b0;
        end

        if (dlen > GMII_TX_FIFO_DEPTH) begin
            err($sformatf("发送帧长度 %0d 超出发送 FIFO 深度", dlen));
            ok = 1'b0;
        end

        return ok;
    endfunction

    //====================================================================
    //  主机接收流：与模型期望帧比对（返回 1 = 一致）
    //====================================================================
    function bit cmp_hrx(gmii_host_rx_item t, gmii_exp_item e);
        int n;
        bit ok;

        ok = 1'b1;
        n  = t.data.size();

        if (!e.has_exp) begin
            err($sformatf("主机收到未预期的帧 len=%0d", n));
            return 1'b0;
        end

        if (e.exp_len != n) begin
            err($sformatf("主机接收帧长度不符：实际 %0d，期望 %0d", n, e.exp_len));
            ok = 1'b0;
        end
        else begin
            for (int i = 0; i < n; i++) begin
                if (e.exp_data[i] !== t.data[i]) begin
                    err($sformatf("主机接收帧数据不符：第 %0d 字节 实际 0x%02h 期望 0x%02h",
                                  i, t.data[i], e.exp_data[i]));
                    ok = 1'b0;
                    break;
                end
            end
        end

        return ok;
    endfunction

    //====================================================================
    //  汇总报告（比对统计 + PASS / FAIL）
    //====================================================================
    function string box_top();
        return {"┌", {39{"─"}}, "┐\n"};
    endfunction

    function string box_mid();
        return {"├", {39{"─"}}, "┤\n"};
    endfunction

    function string box_bot();
        return {"└", {39{"─"}}, "┘\n"};
    endfunction

    function string box_line(string s);
        return $sformatf("│%-39s│\n", s);
    endfunction

    function void report_summary();
        string       msg;
        string       color, reset, st;
        string       names[3];
        int unsigned nf_dut[3];
        int unsigned nf_exp[3];
        int unsigned exp_all, dut_all, matched_all, mismatched_all;

        names[GMII_EXP_APB] = "APB";
        names[GMII_EXP_GTX] = "GTX";
        names[GMII_EXP_HRX] = "HRX";

        nf_dut[GMII_EXP_APB] = apb_exp_q.size();        // 期望未等到对应 DUT 观测
        nf_dut[GMII_EXP_GTX] = gtx_exp_q.size();
        nf_dut[GMII_EXP_HRX] = hrx_exp_q.size();
        nf_exp[GMII_EXP_APB] = n_not_found_exp[GMII_EXP_APB];   // DUT 观测未找到对应期望
        nf_exp[GMII_EXP_GTX] = n_not_found_exp[GMII_EXP_GTX];
        nf_exp[GMII_EXP_HRX] = n_not_found_exp[GMII_EXP_HRX];

        exp_all        = n_exp[0] + n_exp[1] + n_exp[2];
        dut_all        = n_dut[0] + n_dut[1] + n_dut[2];
        matched_all    = n_matched[0] + n_matched[1] + n_matched[2];
        mismatched_all = n_mismatched[0] + n_mismatched[1] + n_mismatched[2];

        reset = "\033[0m";
        if (n_err == 0) begin
            color = "\033[32m";
            st    = "PASS";
        end
        else begin
            color = "\033[31m";
            st    = "FAIL";
        end

        msg = {"\n", box_top()};
        msg = {msg, box_line($sformatf("  Summary     : %-22s", "GMII MAC"))};
        msg = {msg, $sformatf("│ Transaction Comparison Summary   %s%-4s%s │\n", color, st, reset)};
        msg = {msg, box_mid()};
        msg = {msg, box_line($sformatf(" n_exp_inserted      : %-15d", exp_all))};
        msg = {msg, box_line($sformatf(" n_observe_inserted  : %-15d", dut_all))};
        msg = {msg, box_line($sformatf(" matched             : %-15d", matched_all))};
        msg = {msg, box_line($sformatf(" n_mismatched        : %-15d", mismatched_all))};
        msg = {msg, box_line($sformatf(" n_not_found_dut     : %-15d", nf_dut[0] + nf_dut[1] + nf_dut[2]))};
        msg = {msg, box_line($sformatf(" n_not_found_exp     : %-15d", nf_exp[0] + nf_exp[1] + nf_exp[2]))};
        msg = {msg, box_line($sformatf(" n_error             : %-15d", n_err))};
        msg = {msg, box_bot()};

        msg = {msg, box_top()};
        msg = {msg, box_line("        ---- sub details ----")};
        for (int i = 0; i < 3; i++) begin
            msg = {msg, box_line($sformatf("  ---- %s ----", names[i]))};
            msg = {msg, box_line($sformatf(" sub_exp_inserted    : %-15d", n_exp[i]))};
            msg = {msg, box_line($sformatf(" sub_observe_inserted: %-15d", n_dut[i]))};
            msg = {msg, box_line($sformatf(" sub_matched         : %-15d", n_matched[i]))};
            msg = {msg, box_line($sformatf(" sub_mismatched      : %-15d", n_mismatched[i]))};
            msg = {msg, box_line($sformatf(" sub_n_not_found_dut : %-15d", nf_dut[i]))};
            msg = {msg, box_line($sformatf(" sub_n_not_found_exp : %-15d", nf_exp[i]))};
        end
        msg = {msg, box_bot()};

        `uvm_info("CHK", msg, UVM_NONE)
    endfunction

    //====================================================================
    //  收尾检查
    //====================================================================
    function void check_phase(uvm_phase phase);
        int unsigned pending[3];
        pending[GMII_EXP_APB] = apb_fifo.used();
        pending[GMII_EXP_GTX] = gtx_fifo.used();
        pending[GMII_EXP_HRX] = hrx_fifo.used();
        for (int i = 0; i < 3; i++) begin
            n_dut[i] += pending[i];
            n_not_found_exp[i] = n_dut[i] - n_matched[i] - n_mismatched[i];
            if (n_not_found_exp[i] != 0)
                err($sformatf("流 %0d 有 %0d 条观测未完成比对", i, n_not_found_exp[i]));
        end
        if (exp_fifo.used() != 0)
            err($sformatf("有 %0d 条期望未分发", exp_fifo.used()));
        // 期望项到齐却没有对应 DUT 观测
        if (apb_exp_q.size() != 0)   err($sformatf("有 %0d 条 APB 期望没有对应观测", apb_exp_q.size()));
        if (gtx_exp_q.size() != 0)   err($sformatf("有 %0d 条发送帧期望没有对应观测", gtx_exp_q.size()));
        if (hrx_exp_q.size() != 0)   err($sformatf("有 %0d 条接收帧期望没有对应观测", hrx_exp_q.size()));

        if (!final_got) begin
            err("未收到参考模型的收尾期望");
        end
        else begin
            if (chk_tx && (final_exp.exp_tx_left != 0))
                err($sformatf("仍有 %0d 个主机发送帧未在线上出现", final_exp.exp_tx_left));
            if (chk_rx && (final_exp.exp_rx_left != 0))
                err($sformatf("仍有 %0d 个接收帧未交付主机", final_exp.exp_rx_left));
            if (chk_tx && (final_exp.n_gtx_ok == 0))
                err("没有观测到任何完整发送帧");
            if (chk_rx && (final_exp.n_hrx == 0))
                err("没有观测到任何主机接收帧");

            if (csr_cnt_valid) begin
                if (csr_tx_cnt != final_exp.f_tx_cnt)
                    err($sformatf("TX_CNT 不符：CSR %0d，模型 %0d", csr_tx_cnt, final_exp.f_tx_cnt));
                if (csr_rx_cnt != final_exp.f_rx_cnt)
                    err($sformatf("RX_CNT 不符：CSR %0d，模型 %0d", csr_rx_cnt, final_exp.f_rx_cnt));
                if (csr_err_cnt != final_exp.f_err_cnt)
                    err($sformatf("ERR_CNT 不符：CSR %0d，模型 %0d", csr_err_cnt, final_exp.f_err_cnt));
                if (csr_col_cnt != final_exp.f_col_cnt)
                    err($sformatf("COL_CNT 不符：CSR %0d，模型 %0d", csr_col_cnt, final_exp.f_col_cnt));
            end
        end

        report_summary();

        if (n_err == 0)
            `uvm_info("CHK", "检查无错误", UVM_NONE)
    endfunction

endclass

`endif
