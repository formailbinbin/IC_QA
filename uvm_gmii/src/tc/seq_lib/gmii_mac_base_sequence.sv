//============================================================================
//  File      : gmii_mac_base_sequence.sv
//  Brief     : 虚拟序列基类
//              - 通过虚拟 sequencer 获取 RAL 和各激励 sequencer，封装 CSR 访问、收发帧激励、
//                冲突注入、载波强制与主机接收流反压
//              - 各场景序列（主回归 / 发送 / 接收）继承本类
//============================================================================
`ifndef GMII_MAC_BASE_SEQUENCE__SV
`define GMII_MAC_BASE_SEQUENCE__SV

`timescale 1ns/1ps

class gmii_mac_v_sequence extends uvm_sequence;

    `uvm_object_utils(gmii_mac_v_sequence)
    `uvm_declare_p_sequencer(gmii_mac_virtual_sequencer)

    gmii_mac_env env;                    // 由 test 传入
    ral_block_CSR_GMII regmodel;

    uvm_sequencer #(gmii_apb_item)          apb_seqr;
    uvm_sequencer #(gmii_host_tx_item)      htx_seqr;
    uvm_sequencer #(gmii_phy_item)          phy_seqr;
    uvm_sequencer #(gmii_host_rx_ctrl_item) hrx_seqr;

    virtual apb_if apb_vif;

    function new(string name = "gmii_mac_v_sequence");
        super.new(name);
    endfunction

    //--------------------------------------------------------------------
    // 初始化句柄（各场景序列 body 开头调用）
    //--------------------------------------------------------------------
    task setup();
        if (env == null)
            `uvm_fatal("SEQ", "虚拟序列未获得 env 句柄")

        if (p_sequencer == null)
            `uvm_fatal("SEQ", "虚拟序列未启动在虚拟 sequencer 上")

        apb_seqr = p_sequencer.apb_seqr;
        htx_seqr = p_sequencer.htx_seqr;
        phy_seqr = p_sequencer.phy_seqr;
        hrx_seqr = p_sequencer.hrx_seqr;
        regmodel = p_sequencer.regmodel;
        if (apb_seqr == null || htx_seqr == null || phy_seqr == null || hrx_seqr == null || regmodel == null)
            `uvm_fatal("SEQ", "虚拟 sequencer 未连接激励 sequencer 或 RAL")

        if (!uvm_config_db#(virtual apb_if)::get(null, "", "apb_vif", apb_vif))
            `uvm_fatal("SEQ", "未配置 apb_vif")
    endtask

    //--------------------------------------------------------------------
    // RAL 前门访问
    //--------------------------------------------------------------------
    function uvm_reg csr_at(bit [31:0] a);
        uvm_reg rg;
        rg = regmodel.default_map.get_reg_by_offset(a);
        if (rg == null)
            `uvm_fatal("SEQ", $sformatf("RAL 未映射寄存器 0x%02h", a[7:0]))
        return rg;
    endfunction

    task csr_wr(bit [31:0] a, bit [31:0] d);
        uvm_reg rg;
        uvm_status_e status;
        rg = csr_at(a);
        rg.write(status, d, UVM_FRONTDOOR, regmodel.default_map, this);
        if (status != UVM_IS_OK)
            `uvm_fatal("SEQ", $sformatf("RAL 写 0x%02h 失败：%s", a[7:0], status.name()))
    endtask

    task csr_rd(bit [31:0] a, output bit [31:0] d);
        uvm_reg rg;
        uvm_status_e status;
        uvm_reg_data_t value;
        rg = csr_at(a);
        rg.read(status, value, UVM_FRONTDOOR, regmodel.default_map, this);
        if (status != UVM_IS_OK)
            `uvm_fatal("SEQ", $sformatf("RAL 读 0x%02h 失败：%s", a[7:0], status.name()))
        d = value[31:0];
    endtask

    task csr_rd_check(bit [31:0] a, bit [31:0] exp, bit [31:0] mask = 32'hFFFF_FFFF);
        bit [31:0] d;
        csr_rd(a, d);
        if ((d & mask) !== (exp & mask))
            `uvm_error("SEQ", $sformatf("寄存器 0x%02h 读回 0x%08h，期望 0x%08h (mask 0x%08h)",
                                        a[7:0], d, exp, mask))
    endtask

    // RAL 会拦截 RO 写；发原始事务才能验证 RTL 忽略写入且不返回 PSLVERR。
    task apb_ro_wr(bit [31:0] a, bit [31:0] d);
        gmii_apb_item it;
        it = gmii_apb_item::type_id::create("it");
        start_item(it, -1, apb_seqr);
        it.write = 1'b1;
        it.addr  = a;
        it.data  = d;
        finish_item(it);
        if (it.slverr)
            `uvm_error("SEQ", $sformatf("写只读寄存器 0x%02h 返回 PSLVERR", a[7:0]))
    endtask

    // 未映射 / 非字对齐地址访问：期望 PSLVERR，读数据为 0
    task apb_err_access(bit [31:0] a);
        gmii_apb_item it;

        it = gmii_apb_item::type_id::create("it");
        start_item(it, -1, apb_seqr);
        it.write = 1'b1;
        it.addr  = a;
        it.data  = 32'hDEAD_BEEF;
        finish_item(it);
        if (!it.slverr)
            `uvm_error("SEQ", $sformatf("写未映射地址 0x%02h 未返回 PSLVERR", a[7:0]))

        it = gmii_apb_item::type_id::create("it");
        start_item(it, -1, apb_seqr);
        it.write = 1'b0;
        it.addr  = a;
        finish_item(it);
        if (!it.slverr)
            `uvm_error("SEQ", $sformatf("读未映射地址 0x%02h 未返回 PSLVERR", a[7:0]))
        else if (it.data !== 32'h0)
            `uvm_error("SEQ", $sformatf("读未映射地址 0x%02h 数据非 0：0x%08h", a[7:0], it.data))
    endtask

    //--------------------------------------------------------------------
    // 配置
    //--------------------------------------------------------------------
    task cfg_ctrl(bit tx_en, bit rx_en, bit full_duplex, bit promisc,
                  bit crc_chk, bit tx_er_inject, bit irq_en);
        csr_wr(GMII_REG_CTRL, gmii_ctrl_word(tx_en, rx_en, full_duplex, promisc,
                                             crc_chk, tx_er_inject, irq_en));
    endtask

    task cfg_mac_addr(bit [47:0] mac);
        csr_wr(GMII_REG_ADDR_LO, mac[31:0]);
        csr_wr(GMII_REG_ADDR_HI, {16'h0, mac[47:32]});
    endtask

    task clr_status(bit [7:0] mask = 8'hFF);
        csr_wr(GMII_REG_STATUS, {24'h0, mask});
    endtask

    // 等待跨时钟域事件与监视器收敛后再读状态
    task settle();
        #300;
    endtask

    task wait_status(bit [7:0] mask, int unsigned max_polls = 2000);
        bit [31:0]  st;
        int unsigned polls;

        settle();
        polls = 0;
        do begin
            csr_rd(GMII_REG_STATUS, st);
            polls++;
            if (polls > max_polls) begin
                `uvm_error("SEQ", $sformatf("等待状态位 0x%02h 超时 (STATUS=0x%08h)", mask, st))
                break;
            end
        end while ((st[7:0] & mask) == 8'h0);
    endtask

    task check_status_bit(int idx, bit exp);
        bit [31:0] st;
        settle();
        csr_rd(GMII_REG_STATUS, st);
        if (st[idx] !== exp)
            `uvm_error("SEQ", $sformatf("STATUS[%0d]=%0b，期望 %0b (STATUS=0x%08h)",
                                        idx, st[idx], exp, st))
    endtask

    // 中断电平与 STATUS 的一致性检查（irq = irq_en && status != 0）
    task check_irq(bit expect_high);
        bit [31:0] st;
        settle();
        csr_rd(GMII_REG_STATUS, st);
        if (expect_high) begin
            if (st[7:0] == 8'h0)
                `uvm_error("SEQ", "期望中断拉高，但 STATUS 为空")
            if (apb_vif.irq !== 1'b1)
                `uvm_error("SEQ", "STATUS 非空且 IRQ_EN=1 时 irq 未拉高")
        end
        else begin
            if (st[7:0] != 8'h0)
                `uvm_error("SEQ", $sformatf("期望中断拉低，但 STATUS=0x%02h", st[7:0]))
            if (apb_vif.irq !== 1'b0)
                `uvm_error("SEQ", "STATUS 为空时 irq 未拉低")
        end
    endtask

    //--------------------------------------------------------------------
    // 帧构造
    //--------------------------------------------------------------------
    function gmii_byte_q mk_frame(int unsigned len, bit [47:0] da);
        gmii_byte_q d;
        bit [7:0]  b;
        d.delete();
        for (int i = 0; i < len; i++) begin
            if (i < 6) begin
                d.push_back(da[8*i +: 8]);
            end
            else begin
                b = $urandom_range(0, 255);
                d.push_back(b);
            end
        end
        return d;
    endfunction

    //--------------------------------------------------------------------
    // 收发激励
    //--------------------------------------------------------------------
    task send_tx_frame(bit [7:0] d[$], int unsigned gap = 0);
        gmii_host_tx_item it;
        it = gmii_host_tx_item::type_id::create("it");
        start_item(it, -1, htx_seqr);
        it.data = d;
        it.gap  = gap;
        finish_item(it);
    endtask

    task send_phy_frame(bit [7:0] d[$], bit crc_err = 1'b0, bit rx_er = 1'b0,
                        bit pre_err = 1'b0, int unsigned gap = 12);
        gmii_phy_item it;
        it = gmii_phy_item::type_id::create("it");
        start_item(it, -1, phy_seqr);
        it.kind    = GMII_PHY_FRAME;
        it.data    = d;
        it.crc_err = crc_err;
        it.rx_er   = rx_er;
        it.pre_err = pre_err;
        it.gap     = gap;
        it.col_cnt = 0;
        it.crs_cycles = 0;
        finish_item(it);
    endtask

    task send_phy_col(int unsigned n, int unsigned offset = 0);
        gmii_phy_item it;
        it = gmii_phy_item::type_id::create("it");
        start_item(it, -1, phy_seqr);
        it.kind    = GMII_PHY_COL;
        it.col_cnt = n;
        it.col_offset = offset;
        it.gap     = 0;
        it.crs_cycles = 0;
        it.crc_err = 1'b0;
        it.rx_er   = 1'b0;
        it.pre_err = 1'b0;
        it.data.delete();
        finish_item(it);
    endtask

    task send_phy_crs(int unsigned cycles);
        gmii_phy_item it;
        it = gmii_phy_item::type_id::create("it");
        start_item(it, -1, phy_seqr);
        it.kind       = GMII_PHY_CRS;
        it.crs_cycles = cycles;
        it.col_cnt    = 0;
        it.gap        = 0;
        it.crc_err    = 1'b0;
        it.rx_er      = 1'b0;
        it.pre_err    = 1'b0;
        it.data.delete();
        finish_item(it);
    endtask

    // 主机发送一帧，同时由 PHY 注入 n 次冲突；offset 为 gtx_en 拉高后延迟的拍数
    task collide(int unsigned n, bit [7:0] d[$], int unsigned offset = 0);
        fork
            begin
                send_tx_frame(d);
            end
            begin
                send_phy_col(n, offset);
            end
        join
    endtask

    // 主机发送一帧，同时由 PHY 拉高载波（验证载波侦听推迟）
    task defer_tx(int unsigned crs_cycles, bit [7:0] d[$]);
        fork
            begin
                send_phy_crs(crs_cycles);
            end
            begin
                send_tx_frame(d);
            end
        join
    endtask

    //--------------------------------------------------------------------
    // 主机接收流反压
    //--------------------------------------------------------------------
    task hrx_hold();
        gmii_host_rx_ctrl_item it;
        it = gmii_host_rx_ctrl_item::type_id::create("it");
        start_item(it, -1, hrx_seqr);
        it.hold         = 1'b1;
        it.stall_cycles = 0;
        finish_item(it);
    endtask

    task hrx_release();
        gmii_host_rx_ctrl_item it;
        it = gmii_host_rx_ctrl_item::type_id::create("it");
        start_item(it, -1, hrx_seqr);
        it.hold         = 1'b0;
        it.stall_cycles = 0;
        finish_item(it);
    endtask

    task hrx_stall(int unsigned n);
        gmii_host_rx_ctrl_item it;
        it = gmii_host_rx_ctrl_item::type_id::create("it");
        start_item(it, -1, hrx_seqr);
        it.hold         = 1'b0;
        it.stall_cycles = n;
        finish_item(it);
    endtask

    // 等待接收缓冲排空（参考模型占用计数归零）
    task wait_rx_drain(int unsigned max_iter = 2000);
        int unsigned n;
        n = 0;
        while ((env.rm.occ_desc != 0) && (n < max_iter)) begin
            #500;
            n++;
        end
        if (env.rm.occ_desc != 0)
            `uvm_error("SEQ", $sformatf("接收缓冲未排空：occ_desc=%0d occ_bytes=%0d",
                                        env.rm.occ_desc, env.rm.occ_bytes))
    endtask

    // 等待发送队列清空（参考模型期望队列为空，即所有主机帧都已上线）
    task wait_tx_idle(int unsigned max_iter = 4000);
        int unsigned n;
        n = 0;
        while ((env.rm.exp_tx_q.size() != 0) && (n < max_iter)) begin
            #500;
            n++;
        end
        if (env.rm.exp_tx_q.size() != 0)
            `uvm_error("SEQ", $sformatf("发送队列未清空：剩余 %0d 帧", env.rm.exp_tx_q.size()))
    endtask

    //--------------------------------------------------------------------
    // 收尾：读回统计计数器并交给检查器与模型交叉核对
    //--------------------------------------------------------------------
    task final_counters();
        bit [31:0] d;

        settle();
        csr_rd(GMII_REG_TX_CNT,  d);  env.chk.csr_tx_cnt  = d;
        csr_rd(GMII_REG_RX_CNT,  d);  env.chk.csr_rx_cnt  = d;
        csr_rd(GMII_REG_ERR_CNT, d);  env.chk.csr_err_cnt = d;
        csr_rd(GMII_REG_COL_CNT, d);  env.chk.csr_col_cnt = d;
        env.chk.csr_cnt_valid = 1'b1;
    endtask

    //====================================================================
    //  场景：全双工发送（定向长度 + 随机流量 + 中断电平）
    //====================================================================
    task scn_tx_full_duplex();
        cfg_mac_addr(GMII_DEFAULT_MAC);
        cfg_ctrl(1'b1, 1'b1, 1'b1, 1'b0, 1'b1, 1'b0, 1'b1);
        settle();
        clr_status();
        settle();

        // 定向长度：1 / 短帧 / 最小 / 中间 / 最大 / 超长
        send_tx_frame(mk_frame(1,    GMII_DEFAULT_MAC));
        send_tx_frame(mk_frame(30,   GMII_DEFAULT_MAC));
        send_tx_frame(mk_frame(60,   GMII_DEFAULT_MAC));
        send_tx_frame(mk_frame(500,  GMII_DEFAULT_MAC));
        send_tx_frame(mk_frame(1500, GMII_DEFAULT_MAC));
        send_tx_frame(mk_frame(1514, GMII_DEFAULT_MAC));
        send_tx_frame(mk_frame(2000, GMII_DEFAULT_MAC));

        // 随机流量（含字节间空闲）
        for (int i = 0; i < 10; i++)
            send_tx_frame(mk_frame($urandom_range(61, 800), GMII_DEFAULT_MAC),
                          $urandom_range(0, 2));

        wait_tx_idle();
        settle();
        check_status_bit(GMII_ST_TX_DONE, 1'b1);
        check_irq(1'b1);
        clr_status();
        settle();
        check_irq(1'b0);
    endtask

    //====================================================================
    //  场景：全双工接收（定向长度 + 随机流量）
    //====================================================================
    task scn_rx_full_duplex();
        cfg_mac_addr(GMII_DEFAULT_MAC);
        cfg_ctrl(1'b1, 1'b1, 1'b1, 1'b0, 1'b1, 1'b0, 1'b1);
        settle();
        clr_status();
        settle();

        send_phy_frame(mk_frame(60,   GMII_DEFAULT_MAC));    // 最小合法帧（总长 64）
        send_phy_frame(mk_frame(100,  GMII_DEFAULT_MAC));
        send_phy_frame(mk_frame(1500, GMII_DEFAULT_MAC));    // 主机接收数据最大长度
        send_phy_frame(mk_frame(1514, GMII_DEFAULT_MAC));    // 总长 1518
        send_phy_frame(mk_frame(60,   GMII_BROADCAST));

        for (int i = 0; i < 10; i++)
            send_phy_frame(mk_frame($urandom_range(61, 800), GMII_DEFAULT_MAC),
                           1'b0, 1'b0, 1'b0, $urandom_range(4, 20));

        settle();
        check_status_bit(GMII_ST_RX_DONE, 1'b1);
        clr_status();
        settle();
    endtask

    //====================================================================
    //  场景：目的地址过滤（非混杂 / 混杂）
    //====================================================================
    task scn_addr_filter();
        cfg_mac_addr(GMII_DEFAULT_MAC);
        cfg_ctrl(1'b1, 1'b1, 1'b1, 1'b0, 1'b1, 1'b0, 1'b1);    // 非混杂
        settle();
        clr_status();
        settle();

        // 单播匹配 / 广播：接收
        send_phy_frame(mk_frame(64, GMII_DEFAULT_MAC));
        send_phy_frame(mk_frame(64, GMII_BROADCAST));
        // 单播不匹配 / 组播：丢弃
        send_phy_frame(mk_frame(64, 48'h0011_2233_4466));
        send_phy_frame(mk_frame(64, 48'h0111_2233_4455));
        // 目的地址不完整（同时是过短帧）
        send_phy_frame(mk_frame(5,  48'h0));
        settle();
        check_status_bit(GMII_ST_RX_DONE, 1'b1);
        clr_status();
        settle();

        // 混杂模式：全部接收
        cfg_ctrl(1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b0, 1'b1);
        settle();
        send_phy_frame(mk_frame(64, GMII_DEFAULT_MAC));
        send_phy_frame(mk_frame(64, GMII_BROADCAST));
        send_phy_frame(mk_frame(64, 48'h0011_2233_4466));
        send_phy_frame(mk_frame(64, 48'h0111_2233_4455));
        send_phy_frame(mk_frame(5,  48'h0));
        settle();
        check_status_bit(GMII_ST_RX_DONE, 1'b1);
        clr_status();
        settle();

        // 关闭混杂
        cfg_ctrl(1'b1, 1'b1, 1'b1, 1'b0, 1'b1, 1'b0, 1'b1);
        settle();
    endtask

    //====================================================================
    //  场景：接收错误注入（CRC / RX_ER / 前导码）与 CRC 校验关闭
    //====================================================================
    task scn_rx_errors();
        cfg_mac_addr(GMII_DEFAULT_MAC);
        cfg_ctrl(1'b1, 1'b1, 1'b1, 1'b0, 1'b1, 1'b0, 1'b1);
        settle();
        clr_status();
        settle();

        send_phy_frame(mk_frame(64, GMII_DEFAULT_MAC), 1'b1, 1'b0, 1'b0);   // CRC 错误
        send_phy_frame(mk_frame(64, GMII_DEFAULT_MAC), 1'b0, 1'b1, 1'b0);   // RX_ER
        send_phy_frame(mk_frame(64, GMII_DEFAULT_MAC), 1'b0, 1'b0, 1'b1);   // 前导码错误
        settle();
        check_status_bit(GMII_ST_RX_CRC_ERR,   1'b1);
        check_status_bit(GMII_ST_RX_FRAME_ERR, 1'b1);
        clr_status();
        settle();

        // 关闭 CRC 校验：CRC 错误帧也应提交主机
        cfg_ctrl(1'b1, 1'b1, 1'b1, 1'b0, 1'b0, 1'b0, 1'b1);
        settle();
        send_phy_frame(mk_frame(64, GMII_DEFAULT_MAC), 1'b1, 1'b0, 1'b0);
        settle();
        check_status_bit(GMII_ST_RX_DONE,    1'b1);
        check_status_bit(GMII_ST_RX_CRC_ERR, 1'b0);
        clr_status();
        settle();

        cfg_ctrl(1'b1, 1'b1, 1'b1, 1'b0, 1'b1, 1'b0, 1'b1);
        settle();
    endtask

    //====================================================================
    //  场景：接收帧长度边界（过短 / 最小 / 最大 / 超长 / 放宽上限）
    //====================================================================
    task scn_len_limits();
        cfg_mac_addr(GMII_DEFAULT_MAC);
        cfg_ctrl(1'b1, 1'b1, 1'b1, 1'b0, 1'b1, 1'b0, 1'b1);
        settle();
        clr_status();
        settle();

        send_phy_frame(mk_frame(20,   GMII_DEFAULT_MAC));   // 总长 24：过短
        send_phy_frame(mk_frame(60,   GMII_DEFAULT_MAC));   // 总长 64：最小合法
        send_phy_frame(mk_frame(1514, GMII_DEFAULT_MAC));   // 总长 1518：最大合法
        send_phy_frame(mk_frame(1600, GMII_DEFAULT_MAC));   // 总长 1604：超长
        settle();
        check_status_bit(GMII_ST_RX_LEN_ERR, 1'b1);
        check_status_bit(GMII_ST_RX_DONE,    1'b1);
        clr_status();
        settle();

        // 放宽 MAX_LEN 后超长帧可接收
        csr_wr(GMII_REG_MAXLEN, 32'd2048);
        settle();
        send_phy_frame(mk_frame(2000, GMII_DEFAULT_MAC));
        settle();
        check_status_bit(GMII_ST_RX_DONE,    1'b1);
        check_status_bit(GMII_ST_RX_LEN_ERR, 1'b0);
        clr_status();
        settle();

        csr_wr(GMII_REG_MAXLEN, 32'd1518);
        settle();
    endtask

    //====================================================================
    //  场景：帧间间隙配置（12 / 8 / 16 / 硬件钳位）
    //====================================================================
    task scn_ipg();
        cfg_ctrl(1'b1, 1'b1, 1'b1, 1'b0, 1'b1, 1'b0, 1'b1);
        settle();
        clr_status();
        settle();

        csr_wr(GMII_REG_IPG, 32'd12);
        settle();
        send_tx_frame(mk_frame(64, GMII_DEFAULT_MAC));
        send_tx_frame(mk_frame(64, GMII_DEFAULT_MAC));
        wait_tx_idle();

        csr_wr(GMII_REG_IPG, 32'd8);
        settle();
        send_tx_frame(mk_frame(64, GMII_DEFAULT_MAC));
        send_tx_frame(mk_frame(64, GMII_DEFAULT_MAC));
        wait_tx_idle();

        csr_wr(GMII_REG_IPG, 32'd16);
        settle();
        send_tx_frame(mk_frame(64, GMII_DEFAULT_MAC));
        send_tx_frame(mk_frame(64, GMII_DEFAULT_MAC));
        wait_tx_idle();

        // 配置 4：硬件钳位到 8
        csr_wr(GMII_REG_IPG, 32'd4);
        settle();
        send_tx_frame(mk_frame(64, GMII_DEFAULT_MAC));
        send_tx_frame(mk_frame(64, GMII_DEFAULT_MAC));
        wait_tx_idle();

        csr_wr(GMII_REG_IPG, 32'd12);
        settle();
        check_status_bit(GMII_ST_TX_DONE, 1'b1);
        clr_status();
        settle();
    endtask

    //====================================================================
    //  场景：TX_ER 注入
    //====================================================================
    task scn_tx_er();
        cfg_ctrl(1'b1, 1'b1, 1'b1, 1'b0, 1'b1, 1'b1, 1'b1);    // TX_ER_INJECT=1
        settle();
        clr_status();
        settle();

        send_tx_frame(mk_frame(64, GMII_DEFAULT_MAC));
        wait_tx_idle();
        settle();
        check_status_bit(GMII_ST_TX_DONE, 1'b1);
        clr_status();
        settle();

        cfg_ctrl(1'b1, 1'b1, 1'b1, 1'b0, 1'b1, 1'b0, 1'b1);
        settle();
    endtask

    //====================================================================
    //  场景：半双工收发
    //====================================================================
    task scn_half_duplex();
        cfg_mac_addr(GMII_DEFAULT_MAC);
        cfg_ctrl(1'b1, 1'b1, 1'b0, 1'b0, 1'b1, 1'b0, 1'b1);    // 半双工
        settle();
        clr_status();
        settle();

        // 半双工发送
        send_tx_frame(mk_frame(64, GMII_DEFAULT_MAC));
        wait_tx_idle();
        settle();
        wait_status(8'h01);
        clr_status();
        settle();

        // 半双工接收：好帧 + CRC 错误帧
        send_phy_frame(mk_frame(64, GMII_DEFAULT_MAC));
        settle();
        check_status_bit(GMII_ST_RX_DONE, 1'b1);
        clr_status();
        settle();

        send_phy_frame(mk_frame(64, GMII_DEFAULT_MAC), 1'b1, 1'b0, 1'b0);
        settle();
        check_status_bit(GMII_ST_RX_CRC_ERR, 1'b1);
        clr_status();
        settle();
    endtask

    //====================================================================
    //  场景：冲突重传（1 / 2 / 3 次）
    //====================================================================
    task scn_collision();
        cfg_ctrl(1'b1, 1'b1, 1'b0, 1'b0, 1'b1, 1'b0, 1'b1);    // 半双工
        csr_wr(GMII_REG_SLOT, 32'd8);
        settle();
        clr_status();
        settle();

        collide(1, mk_frame(64,  GMII_DEFAULT_MAC));
        wait_tx_idle();
        settle();
        wait_status(8'h01);
        check_status_bit(GMII_ST_TX_COL, 1'b1);
        clr_status();
        settle();

        collide(2, mk_frame(100, GMII_DEFAULT_MAC));
        wait_tx_idle();
        settle();
        wait_status(8'h01);
        clr_status();
        settle();

        collide(3, mk_frame(200, GMII_DEFAULT_MAC));
        wait_tx_idle();
        settle();
        wait_status(8'h01);
        clr_status();
        settle();

        csr_wr(GMII_REG_SLOT, 32'd64);
        settle();
    endtask

    //====================================================================
    //  场景：冲突注入位置（前导码 / 数据起始 / 超过一个时隙 / FCS）
    //====================================================================
    task collide_at(int unsigned offset, int unsigned len);
        collide(1, mk_frame(len, GMII_DEFAULT_MAC), offset);
        wait_tx_idle();
        settle();
        wait_status(8'h01);
        check_status_bit(GMII_ST_TX_COL, 1'b1);
        clr_status();
        settle();
    endtask

    task scn_collision_pos();
        cfg_ctrl(1'b1, 1'b1, 1'b0, 1'b0, 1'b1, 1'b0, 1'b1);    // 半双工
        csr_wr(GMII_REG_SLOT, 32'd8);
        settle();
        clr_status();
        settle();

        // offset 以 gtx_en 拉高后的拍数计：0~6 前导码、7 SFD、8 起数据、末尾 4 拍 FCS；
        // COL 经顶层 3 拍同步，MAC 侧实际判定位置比注入点晚约 3 拍。
        collide_at(0,   200);    // 前导码期间
        collide_at(10,  200);    // 数据起始
        collide_at(120, 200);    // 数据中段，已超过一个时隙（8 + 64 = 72 拍）
        collide_at(202, 200);    // 数据末尾，接近 FCS（8 + 200 = 208 拍进入 FCS）

        csr_wr(GMII_REG_SLOT, 32'd64);
        settle();
    endtask

    //====================================================================
    //  场景：过度冲突（16 次）→ TX_ERR 并丢弃该帧
    //====================================================================
    task scn_excessive_collision();
        cfg_ctrl(1'b1, 1'b1, 1'b0, 1'b0, 1'b1, 1'b0, 1'b1);    // 半双工
        csr_wr(GMII_REG_SLOT, 32'd2);
        settle();
        clr_status();
        settle();

        collide(16, mk_frame(64, GMII_DEFAULT_MAC));
        wait_tx_idle();
        settle();
        check_status_bit(GMII_ST_TX_ERR,  1'b1);
        check_status_bit(GMII_ST_TX_DONE, 1'b0);
        clr_status();
        settle();

        // 恢复时隙后仍可正常发送
        csr_wr(GMII_REG_SLOT, 32'd64);
        settle();
        send_tx_frame(mk_frame(64, GMII_DEFAULT_MAC));
        wait_tx_idle();
        settle();
        wait_status(8'h01);
        clr_status();
        settle();
    endtask

    //====================================================================
    //  场景：载波侦听推迟发送
    //====================================================================
    task scn_defer();
        cfg_ctrl(1'b1, 1'b1, 1'b0, 1'b0, 1'b1, 1'b0, 1'b1);    // 半双工
        settle();
        clr_status();
        settle();

        // 载波有效 200 拍期间 MAC 必须推迟发送
        defer_tx(200, mk_frame(64, GMII_DEFAULT_MAC));
        wait_tx_idle();
        settle();
        wait_status(8'h01);
        clr_status();
        settle();

        // 短载波脉冲（24 拍）：同样不得在载波有效期间启动发送
        defer_tx(24, mk_frame(64, GMII_DEFAULT_MAC));
        wait_tx_idle();
        settle();
        wait_status(8'h01);
        clr_status();
        settle();
    endtask

    //====================================================================
    //  场景：接收缓冲溢出（字节上限 / 描述符上限）
    //====================================================================
    task scn_rx_ovf();
        cfg_mac_addr(GMII_DEFAULT_MAC);
        cfg_ctrl(1'b1, 1'b1, 1'b1, 1'b0, 1'b1, 1'b0, 1'b1);    // 全双工
        settle();
        clr_status();
        settle();
        wait_rx_drain();

        // 字节上限：挂起主机接收，连续注入 1000 字节帧
        hrx_hold();
        repeat (6) send_phy_frame(mk_frame(1000, GMII_DEFAULT_MAC));
        settle();
        check_status_bit(GMII_ST_RX_OVF, 1'b1);
        hrx_release();
        wait_rx_drain();
        clr_status();
        settle();

        // 描述符上限：挂起主机接收，连续注入 60 字节短帧
        hrx_hold();
        repeat (12) send_phy_frame(mk_frame(60, GMII_DEFAULT_MAC));
        settle();
        check_status_bit(GMII_ST_RX_OVF, 1'b1);
        hrx_release();
        wait_rx_drain();
        clr_status();
        settle();
    endtask

    //====================================================================
    //  场景：背靠背帧（发送最小间隙连续帧 + 接收背靠背帧）
    //====================================================================
    task scn_back_to_back();
        cfg_mac_addr(GMII_DEFAULT_MAC);
        cfg_ctrl(1'b1, 1'b1, 1'b1, 1'b0, 1'b1, 1'b0, 1'b1);
        csr_wr(GMII_REG_IPG, 32'd8);              // 最小帧间间隙
        settle();
        clr_status();
        settle();

        // 发送背靠背：连续 8 帧，帧间不留额外空闲
        for (int i = 0; i < 8; i++)
            send_tx_frame(mk_frame($urandom_range(60, 200), GMII_DEFAULT_MAC));
        wait_tx_idle();
        settle();
        check_status_bit(GMII_ST_TX_DONE, 1'b1);
        clr_status();
        settle();

        // 接收背靠背：帧间不插空闲拍
        for (int i = 0; i < 8; i++)
            send_phy_frame(mk_frame($urandom_range(60, 200), GMII_DEFAULT_MAC),
                           1'b0, 1'b0, 1'b0, 0);
        settle();
        wait_rx_drain();
        check_status_bit(GMII_ST_RX_DONE, 1'b1);
        clr_status();
        settle();

        csr_wr(GMII_REG_IPG, 32'd12);
        settle();
    endtask

    //====================================================================
    //  场景：发送 FIFO 压力（连续大帧触发 tx_din_ready 反压）
    //====================================================================
    task scn_tx_fifo_pressure();
        cfg_mac_addr(GMII_DEFAULT_MAC);
        cfg_ctrl(1'b1, 1'b1, 1'b1, 1'b0, 1'b1, 1'b0, 1'b1);
        settle();
        clr_status();
        settle();

        // 连续送入大帧：FIFO 深度 4096，总量超过后主机侧被反压
        send_tx_frame(mk_frame(2000, GMII_DEFAULT_MAC));
        send_tx_frame(mk_frame(2000, GMII_DEFAULT_MAC));
        send_tx_frame(mk_frame(4000, GMII_DEFAULT_MAC));   // 接近 FIFO 深度
        send_tx_frame(mk_frame(64,   GMII_DEFAULT_MAC));
        wait_tx_idle();
        settle();
        check_status_bit(GMII_ST_TX_DONE, 1'b1);
        clr_status();
        settle();
    endtask

    //====================================================================
    //  场景：主机接收流随机反压（缓冲占用随 stall 变化）
    //====================================================================
    task scn_rx_backpressure();
        cfg_mac_addr(GMII_DEFAULT_MAC);
        cfg_ctrl(1'b1, 1'b1, 1'b1, 1'b0, 1'b1, 1'b0, 1'b1);
        settle();
        clr_status();
        settle();
        wait_rx_drain();

        for (int i = 0; i < 12; i++) begin
            send_phy_frame(mk_frame($urandom_range(60, 600), GMII_DEFAULT_MAC));
            hrx_stall($urandom_range(0, 20));
        end
        wait_rx_drain();
        settle();
        check_status_bit(GMII_ST_RX_DONE, 1'b1);
        clr_status();
        settle();
    endtask

    //====================================================================
    //  场景：多重错误并存的判定优先级（帧错误 > 长度 > CRC > 地址 > 溢出）
    //====================================================================
    task scn_error_priority();
        cfg_mac_addr(GMII_DEFAULT_MAC);
        cfg_ctrl(1'b1, 1'b1, 1'b1, 1'b0, 1'b1, 1'b0, 1'b1);
        settle();
        clr_status();
        settle();

        // 帧错误优先：前导码错误 + 过短 + CRC 错误
        send_phy_frame(mk_frame(20, GMII_DEFAULT_MAC), 1'b1, 1'b0, 1'b1);
        // 帧错误优先：RX_ER + CRC 错误
        send_phy_frame(mk_frame(64, GMII_DEFAULT_MAC), 1'b1, 1'b1, 1'b0);
        // 长度优先于 CRC：过短 + CRC 错误
        send_phy_frame(mk_frame(20, GMII_DEFAULT_MAC), 1'b1, 1'b0, 1'b0);
        // 长度优先于地址：超长 + 地址不匹配
        send_phy_frame(mk_frame(1600, 48'h0011_2233_4466));
        // CRC 优先于地址：CRC 错误 + 地址不匹配
        send_phy_frame(mk_frame(64, 48'h0011_2233_4466), 1'b1, 1'b0, 1'b0);
        // 仅地址不匹配：不计入错误统计
        send_phy_frame(mk_frame(64, 48'h0011_2233_4466));

        settle();
        check_status_bit(GMII_ST_RX_FRAME_ERR, 1'b1);
        check_status_bit(GMII_ST_RX_LEN_ERR,   1'b1);
        check_status_bit(GMII_ST_RX_CRC_ERR,   1'b1);
        check_status_bit(GMII_ST_RX_DONE,      1'b0);
        wait_rx_drain();
        clr_status();
        settle();
    endtask

    //====================================================================
    //  场景：收发使能门控（RX_EN 关闭时忽略线上帧，重新使能后恢复）
    //====================================================================
    task scn_enable_gate();
        cfg_mac_addr(GMII_DEFAULT_MAC);
        cfg_ctrl(1'b0, 1'b0, 1'b1, 1'b0, 1'b1, 1'b0, 1'b1);    // 收发全关
        settle();
        clr_status();
        settle();

        // RX_EN=0：线上帧必须被完全忽略（不提交主机、不置 RX_DONE）
        send_phy_frame(mk_frame(64, GMII_DEFAULT_MAC));
        send_phy_frame(mk_frame(64, GMII_BROADCAST));
        settle();
        check_status_bit(GMII_ST_RX_DONE, 1'b0);
        wait_rx_drain();

        // 重新使能后恢复正常接收
        cfg_ctrl(1'b1, 1'b1, 1'b1, 1'b0, 1'b1, 1'b0, 1'b1);
        settle();
        send_phy_frame(mk_frame(64, GMII_DEFAULT_MAC));
        settle();
        check_status_bit(GMII_ST_RX_DONE, 1'b1);
        wait_rx_drain();
        clr_status();
        settle();
    endtask

    //====================================================================
    //  场景：STATUS 粘性位逐位 W1C 与中断电平
    //====================================================================
    task scn_status_irq();
        cfg_mac_addr(GMII_DEFAULT_MAC);
        cfg_ctrl(1'b1, 1'b1, 1'b0, 1'b0, 1'b1, 1'b0, 1'b1);    // 半双工 + IRQ_EN
        settle();
        clr_status();
        settle();

        // 触发多类事件：冲突 + 发送完成 + 接收完成 + CRC 错误
        collide(1, mk_frame(64, GMII_DEFAULT_MAC));
        wait_tx_idle();
        send_phy_frame(mk_frame(64, GMII_DEFAULT_MAC));
        send_phy_frame(mk_frame(64, GMII_DEFAULT_MAC), 1'b1, 1'b0, 1'b0);
        settle();

        // 逐位清除：清 TX_DONE 后其余位仍保持，中断仍为高
        clr_status(8'h01);
        settle();
        check_status_bit(GMII_ST_TX_DONE, 1'b0);
        check_status_bit(GMII_ST_RX_DONE, 1'b1);
        check_status_bit(GMII_ST_TX_COL,  1'b1);
        check_irq(1'b1);

        // 全部清除后中断拉低
        clr_status(8'hFF);
        settle();
        check_irq(1'b0);

        // IRQ_EN=0：STATUS 非空但 irq 保持低
        cfg_ctrl(1'b1, 1'b1, 1'b0, 1'b0, 1'b1, 1'b0, 1'b0);
        settle();
        send_phy_frame(mk_frame(64, GMII_DEFAULT_MAC));
        settle();
        check_status_bit(GMII_ST_RX_DONE, 1'b1);
        if (apb_vif.irq !== 1'b0)
            `uvm_error("SEQ", "IRQ_EN=0 时 irq 不应拉高");
        wait_rx_drain();
        clr_status(8'hFF);
        settle();

        cfg_ctrl(1'b1, 1'b1, 1'b1, 1'b0, 1'b1, 1'b0, 1'b1);
        settle();
    endtask

    //====================================================================
    //  场景：运行中清零统计计数器并继续收发
    //====================================================================
    task scn_cnt_clr();
        bit [31:0] tx_cnt, rx_cnt, err_cnt;

        cfg_mac_addr(GMII_DEFAULT_MAC);
        cfg_ctrl(1'b1, 1'b1, 1'b1, 1'b0, 1'b1, 1'b0, 1'b1);
        settle();
        clr_status();
        settle();

        // 产生发送 / 接收 / 错误计数
        send_tx_frame(mk_frame(64, GMII_DEFAULT_MAC));
        send_tx_frame(mk_frame(64, GMII_DEFAULT_MAC));
        wait_tx_idle();
        send_phy_frame(mk_frame(64, GMII_DEFAULT_MAC));
        send_phy_frame(mk_frame(64, GMII_DEFAULT_MAC), 1'b1, 1'b0, 1'b0);
        settle();
        wait_rx_drain();

        csr_rd(GMII_REG_TX_CNT,  tx_cnt);
        csr_rd(GMII_REG_RX_CNT,  rx_cnt);
        csr_rd(GMII_REG_ERR_CNT, err_cnt);
        if ((tx_cnt == 0) || (rx_cnt == 0) || (err_cnt == 0))
            `uvm_error("SEQ", $sformatf("清零前计数器应非 0：TX=%0d RX=%0d ERR=%0d",
                                        tx_cnt, rx_cnt, err_cnt));

        // 运行中清零
        csr_wr(GMII_REG_CNT_CLR, 32'h1);
        csr_rd_check(GMII_REG_TX_CNT,  32'h0);
        csr_rd_check(GMII_REG_RX_CNT,  32'h0);
        csr_rd_check(GMII_REG_ERR_CNT, 32'h0);
        csr_rd_check(GMII_REG_COL_CNT, 32'h0);

        // 清零后继续收发：计数从 0 重新累加
        send_tx_frame(mk_frame(64, GMII_DEFAULT_MAC));
        wait_tx_idle();
        send_phy_frame(mk_frame(64, GMII_DEFAULT_MAC));
        settle();
        wait_rx_drain();
        csr_rd_check(GMII_REG_TX_CNT, 32'd1);
        csr_rd_check(GMII_REG_RX_CNT, 32'd1);
        clr_status();
        settle();
    endtask

    //====================================================================
    //  场景：收尾（计数器比对 + 关闭收发）
    //====================================================================
    task scn_final();
        wait_tx_idle();
        wait_rx_drain();
        final_counters();
        clr_status();
        cfg_ctrl(1'b0, 1'b0, 1'b1, 1'b0, 1'b1, 1'b0, 1'b0);
        settle();
    endtask

endclass

`endif
