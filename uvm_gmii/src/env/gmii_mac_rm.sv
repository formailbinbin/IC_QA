//============================================================================
//  File      : gmii_mac_rm.sv
//  Brief     : GMII MAC 参考模型（纯模型：状态跟踪 + 期望预测，不做比对与报错）
//              - 影子 CSR：跟踪 APB 写操作，为每次读操作给出期望值（含未映射地址判定）
//              - 发送预测：记录主机送入的期望帧；线上每帧给出期望数据、帧间间隙下限，
//                并跟踪冲突重传与过度冲突（16 次）后的丢弃预期
//              - 接收预测：按 RTL 相同优先级（帧错误 > 长度 > CRC > 目的地址 > 溢出）
//                预测每帧是否提交主机，并建模接收帧缓冲 / 描述符占用
//              - 主机接收流：给出期望帧并回收缓冲 / 描述符占用
//              模型订阅监视器给出预测，并通过 exp_ap 把每条期望（APB / 发送线 /
//              主机接收流 / 收尾）发布给检查器；比对与报错全部由检查器负责
//============================================================================
`ifndef GMII_MAC_RM__SV
`define GMII_MAC_RM__SV

//------------------------------------------------------------------------
// 帧队列：扁平存储 + 每帧长度
//------------------------------------------------------------------------
class gmii_frame_q;

    bit [7:0] flat[$];
    int       len[$];

    function void push(bit [7:0] d[$]);
        foreach (d[i]) flat.push_back(d[i]);
        len.push_back(d.size());
    endfunction

    function int size();
        return len.size();
    endfunction

    function int head_len();
        if (len.size() == 0) return 0;
        return len[0];
    endfunction

    function bit [7:0] head_byte(int pos);
        return flat[pos];
    endfunction

    function void pop();
        int n;
        if (len.size() == 0) return;
        n = len.pop_front();
        repeat (n) void'(flat.pop_front());
    endfunction

    function void clear();
        flat.delete();
        len.delete();
    endfunction

endclass

//------------------------------------------------------------------------
// 模型输出：GMII 发送线上一帧的期望
//------------------------------------------------------------------------
class gmii_tx_expect;

    bit          abort;         // 1 = 冲突放弃帧
    bit          over_col;      // 1 = 第 16 次冲突，期望 TX_ERR 并丢弃该帧
    bit          raw_ok;        // 0 = 线上字节数不足 5（数据 + FCS 至少 1 + 4）
    bit          has_exp;       // 期望队列中是否存在对应的主机发送帧
    int unsigned exp_len;       // 期望帧数据长度（不含 FCS）
    bit [7:0]    exp_data[$];   // 期望帧数据
    int unsigned exp_ifg;       // 帧间间隙下限（上一帧结束时刻生效的 IPG）
    bit          er_exp;        // 当前 TX_ER 注入配置
    bit          full_duplex;   // 当前双工配置
    int unsigned col_cnt;       // 本帧累计冲突次数

endclass

//------------------------------------------------------------------------
// 模型输出：主机接收流上一帧的期望
//------------------------------------------------------------------------
class gmii_rx_frame_expect;

    bit          has_exp;       // 期望队列中是否存在待交付帧
    int unsigned exp_len;
    bit [7:0]    exp_data[$];

endclass

//------------------------------------------------------------------------
class gmii_mac_rm extends uvm_component;

    `uvm_component_utils(gmii_mac_rm)

    uvm_analysis_port #(gmii_rx_verdict_item) verdict_ap;   // 接收判定预测 -> 覆盖率
    uvm_analysis_port #(gmii_exp_item)        exp_ap;      // 期望数据 -> 检查器

    //---------------- DUT 观测入口（与检查器订阅同一批监视器） ----------------
    uvm_tlm_analysis_fifo #(gmii_apb_item)     apb_fifo;
    uvm_tlm_analysis_fifo #(gmii_host_tx_item) htx_fifo;
    uvm_tlm_analysis_fifo #(gmii_gtx_item)     gtx_fifo;
    uvm_tlm_analysis_fifo #(gmii_grx_item)     grx_fifo;
    uvm_tlm_analysis_fifo #(gmii_host_rx_item) hrx_fifo;

    //---------------- 影子 CSR ----------------
    bit          s_tx_en, s_rx_en, s_full_duplex, s_promisc;
    bit          s_crc_chk, s_tx_er_inject, s_irq_en;
    bit [31:0]   s_addr_lo;
    bit [15:0]   s_addr_hi;
    bit [7:0]    s_ipg;
    bit [7:0]    s_ipg_prev;              // 上一帧结束时刻生效的 IPG
    bit [11:0]   s_maxlen;
    bit [7:0]    s_slot;
    bit [7:0]    s_status;
    int unsigned s_tx_cnt, s_rx_cnt, s_err_cnt, s_col_cnt;

    //---------------- 期望队列与占用模型 ----------------
    gmii_frame_q exp_tx_q;
    gmii_frame_q exp_rx_q;
    int unsigned occ_bytes;
    int unsigned occ_desc;
    int unsigned cur_col;             // 当前发送帧已发生的冲突次数

    //---------------- 统计 ----------------
    int unsigned n_htx, n_gtx_ok, n_gtx_abort;
    int unsigned n_grx, n_hrx, n_rx_accept, n_rx_drop, n_da_drop;
    string       htx_lens;             // 主机发送帧长度序列（调试用）

    function new(string name, uvm_component parent);
        super.new(name, parent);
        verdict_ap = new("verdict_ap", this);
        exp_ap     = new("exp_ap", this);
        apb_fifo   = new("apb_fifo", this);
        htx_fifo   = new("htx_fifo", this);
        gtx_fifo   = new("gtx_fifo", this);
        grx_fifo   = new("grx_fifo", this);
        hrx_fifo   = new("hrx_fifo", this);
        exp_tx_q   = new();
        exp_rx_q   = new();
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);

        // 复位值
        s_tx_en        = 1'b0;
        s_rx_en        = 1'b0;
        s_full_duplex  = 1'b0;
        s_promisc      = 1'b0;
        s_crc_chk      = 1'b1;
        s_tx_er_inject = 1'b0;
        s_irq_en       = 1'b0;
        s_addr_lo      = 32'h0;
        s_addr_hi      = 16'h0;
        s_ipg          = GMII_DEFAULT_IPG;
        s_ipg_prev     = GMII_DEFAULT_IPG;
        s_maxlen       = GMII_DEFAULT_MAXLEN;
        s_slot         = GMII_DEFAULT_SLOT;
        s_status       = 8'h0;
        s_tx_cnt       = 0;
        s_rx_cnt       = 0;
        s_err_cnt      = 0;
        s_col_cnt      = 0;
        occ_bytes      = 0;
        occ_desc       = 0;
        cur_col        = 0;
    endfunction

    function bit [47:0] s_mac();
        return {s_addr_hi, s_addr_lo};
    endfunction

    function int ipg_eff();
        return (s_ipg < GMII_MIN_IFG) ? GMII_MIN_IFG : int'(s_ipg);
    endfunction

    function int ipg_eff_of(int v);
        return (v < GMII_MIN_IFG) ? GMII_MIN_IFG : v;
    endfunction

    function bit is_mapped(bit [7:0] a);
        return (a[1:0] == 2'b00) &&
               ((a == GMII_REG_CTRL[7:0])    || (a == GMII_REG_STATUS[7:0])  ||
                (a == GMII_REG_ADDR_LO[7:0]) || (a == GMII_REG_ADDR_HI[7:0]) ||
                (a == GMII_REG_IPG[7:0])     || (a == GMII_REG_MAXLEN[7:0])  ||
                (a == GMII_REG_SLOT[7:0])    || (a == GMII_REG_CNT_CLR[7:0]) ||
                (a == GMII_REG_TX_CNT[7:0])  || (a == GMII_REG_RX_CNT[7:0])  ||
                (a == GMII_REG_ERR_CNT[7:0]) || (a == GMII_REG_COL_CNT[7:0]) ||
                (a == GMII_REG_VERSION[7:0]));
    endfunction

    //====================================================================
    //  APB：影子寄存器更新与读期望
    //    mapped    = 地址是否已映射（未映射访问期望 PSLVERR、读数据为 0）
    //    exp_rdata = 读操作的期望数据（写操作为 0）
    //====================================================================
    function void model_apb(gmii_apb_item t, output bit mapped, output bit [31:0] exp_rdata);
        bit [7:0] a;

        a         = t.addr[7:0];
        mapped    = is_mapped(a);
        exp_rdata = 32'h0;

        if (!mapped) return;

        if (t.write) begin
            case (a)
                GMII_REG_CTRL[7:0]: begin
                    s_tx_en        = t.data[GMII_CTRL_TX_EN];
                    s_rx_en        = t.data[GMII_CTRL_RX_EN];
                    s_full_duplex  = t.data[GMII_CTRL_FULL_DUPLEX];
                    s_promisc      = t.data[GMII_CTRL_PROMISC];
                    s_crc_chk      = t.data[GMII_CTRL_CRC_CHK];
                    s_tx_er_inject = t.data[GMII_CTRL_TX_ER_INJECT];
                    s_irq_en       = t.data[GMII_CTRL_IRQ_EN];
                end
                GMII_REG_STATUS[7:0] : s_status  = s_status & ~t.data[7:0];
                GMII_REG_ADDR_LO[7:0]: s_addr_lo = t.data;
                GMII_REG_ADDR_HI[7:0]: s_addr_hi = t.data[15:0];
                GMII_REG_IPG[7:0]    : s_ipg     = t.data[7:0];
                GMII_REG_MAXLEN[7:0] : s_maxlen  = t.data[11:0];
                GMII_REG_SLOT[7:0]   : s_slot    = t.data[7:0];
                GMII_REG_CNT_CLR[7:0]: begin
                    if (t.data[0]) begin
                        s_tx_cnt  = 0;
                        s_rx_cnt  = 0;
                        s_err_cnt = 0;
                        s_col_cnt = 0;
                    end
                end
                default: ;
            endcase
        end
        else begin
            case (a)
                GMII_REG_CTRL[7:0]:
                    exp_rdata = {24'h0, s_irq_en, 1'b0, s_tx_er_inject, s_crc_chk,
                                 s_promisc, s_full_duplex, s_rx_en, s_tx_en};
                GMII_REG_STATUS[7:0] : exp_rdata = {24'h0, s_status};
                GMII_REG_ADDR_LO[7:0]: exp_rdata = s_addr_lo;
                GMII_REG_ADDR_HI[7:0]: exp_rdata = {16'h0, s_addr_hi};
                GMII_REG_IPG[7:0]    : exp_rdata = {24'h0, s_ipg};
                GMII_REG_MAXLEN[7:0] : exp_rdata = {20'h0, s_maxlen};
                GMII_REG_SLOT[7:0]   : exp_rdata = {24'h0, s_slot};
                GMII_REG_CNT_CLR[7:0]: exp_rdata = 32'h0;
                GMII_REG_TX_CNT[7:0] : exp_rdata = s_tx_cnt;
                GMII_REG_RX_CNT[7:0] : exp_rdata = s_rx_cnt;
                GMII_REG_ERR_CNT[7:0]: exp_rdata = s_err_cnt;
                GMII_REG_COL_CNT[7:0]: exp_rdata = s_col_cnt;
                GMII_REG_VERSION[7:0]: exp_rdata = GMII_VERSION;
                default              : exp_rdata = 32'h0;
            endcase
        end
    endfunction

    //====================================================================
    //  主机发送流：记录期望帧
    //====================================================================
    function void model_htx(gmii_host_tx_item t);
        n_htx++;
        exp_tx_q.push(t.data);
        htx_lens = {htx_lens, $sformatf("%0d ", t.data.size())};
        `uvm_info("RM", $sformatf("期望发送帧 #%0d len=%0d", n_htx, t.data.size()), UVM_HIGH)
    endfunction

    //====================================================================
    //  GMII 发送线：更新冲突 / 计数状态并给出期望
    //====================================================================
    function gmii_tx_expect model_gtx(gmii_gtx_item t);
        gmii_tx_expect e;

        e = new();

        // 帧间间隙由「上一帧结束时刻」生效的 IPG 决定，先取旧值再更新
        e.exp_ifg     = ipg_eff_of(s_ipg_prev);
        s_ipg_prev    = s_ipg;
        e.er_exp      = s_tx_er_inject;
        e.full_duplex = s_full_duplex;
        e.raw_ok      = (t.raw.size() >= 5);

        //---------------- 冲突放弃帧 ----------------
        if (t.col_seen) begin
            e.abort = 1'b1;
            n_gtx_abort++;
            s_col_cnt++;
            s_status[GMII_ST_TX_COL] = 1'b1;
            cur_col++;
            e.col_cnt = cur_col;

            if (cur_col >= GMII_MAX_COL) begin
                // 第 16 次冲突：期望 TX_ERR 并丢弃该帧
                e.over_col = 1'b1;
                s_status[GMII_ST_TX_ERR] = 1'b1;
                e.has_exp = (exp_tx_q.size() != 0);
                if (e.has_exp) exp_tx_q.pop();
                cur_col = 0;
            end
            return e;
        end

        //---------------- 完整帧 ----------------
        n_gtx_ok++;

        // 线上字节数不足时不退役期望帧、不计入 TX_CNT
        if (!e.raw_ok) return e;

        e.has_exp = (exp_tx_q.size() != 0);
        if (e.has_exp) begin
            e.exp_len = exp_tx_q.head_len();
            for (int i = 0; i < e.exp_len; i++) e.exp_data.push_back(exp_tx_q.head_byte(i));
            exp_tx_q.pop();
        end

        s_tx_cnt++;
        s_status[GMII_ST_TX_DONE] = 1'b1;
        cur_col = 0;
        return e;
    endfunction

    //====================================================================
    //  GMII 接收线：预测是否提交主机（预测结果送覆盖率）
    //====================================================================
    function void model_grx(gmii_grx_item t);
        int unsigned n_raw, total, dlen;
        bit [7:0]    data[$];
        bit [31:0]   fcs_got, fcs_exp;
        bit          crc_ok;
        int          da_type, err_type;
        bit          accept;
        gmii_rx_verdict_item v;

        n_grx++;

        // 接收未使能时 DUT 完全忽略该帧
        if (!s_rx_en) return;

        n_raw  = t.raw.size();
        total  = n_raw;
        dlen   = (n_raw >= 4) ? (n_raw - 4) : 0;
        data.delete();
        if (n_raw >= 4) begin
            for (int i = 0; i < dlen; i++) data.push_back(t.raw[i]);
            fcs_got = {t.raw[n_raw-1], t.raw[n_raw-2], t.raw[n_raw-3], t.raw[n_raw-4]};
            fcs_exp = gmii_crc32(data);
            crc_ok  = (fcs_got === fcs_exp);
        end
        else begin
            crc_ok = 1'b0;
        end

        //---------------- 目的地址类型 ----------------
        if (dlen < 6) begin
            da_type = GMII_DA_SHORT;
        end
        else begin
            bit [47:0] da;
            da = {data[5], data[4], data[3], data[2], data[1], data[0]};
            if (da == s_mac())                da_type = GMII_DA_UNICAST;
            else if (da == GMII_BROADCAST)    da_type = GMII_DA_BROADCAST;
            else if (data[0][0])              da_type = GMII_DA_MULTICAST;
            else                              da_type = GMII_DA_MISMATCH;
        end

        //---------------- 判定（与 RTL 优先级一致） ----------------
        accept   = 1'b0;
        err_type = GMII_ERR_NONE;

        if (!t.pre_ok || !t.sfd_ok || t.er_seen)
            err_type = GMII_ERR_FRAME;
        else if ((n_raw < 5) || (total < GMII_MIN_FRAME) || (total > s_maxlen))
            err_type = GMII_ERR_LEN;
        else if (s_crc_chk && !crc_ok)
            err_type = GMII_ERR_CRC;
        else if (!(s_promisc || (da_type == GMII_DA_UNICAST) || (da_type == GMII_DA_BROADCAST)))
            err_type = GMII_ERR_DA;
        else if (((occ_bytes + dlen) > GMII_RX_BUF_DEPTH) || (occ_desc >= GMII_RX_DESC_N))
            err_type = GMII_ERR_OVF;
        else
            accept = 1'b1;

        //---------------- 副作用 ----------------
        case (err_type)
            GMII_ERR_FRAME: begin
                s_err_cnt++;
                s_status[GMII_ST_RX_FRAME_ERR] = 1'b1;
                n_rx_drop++;
            end
            GMII_ERR_LEN: begin
                s_err_cnt++;
                s_status[GMII_ST_RX_LEN_ERR] = 1'b1;
                n_rx_drop++;
            end
            GMII_ERR_CRC: begin
                s_err_cnt++;
                s_status[GMII_ST_RX_CRC_ERR] = 1'b1;
                n_rx_drop++;
            end
            GMII_ERR_DA: begin
                n_da_drop++;                    // 地址过滤丢弃不计入错误统计
            end
            GMII_ERR_OVF: begin
                s_err_cnt++;
                s_status[GMII_ST_RX_OVF] = 1'b1;
                n_rx_drop++;
            end
            default: begin
                exp_rx_q.push(data);
                occ_bytes += dlen;
                occ_desc++;
                s_rx_cnt++;
                s_status[GMII_ST_RX_DONE] = 1'b1;
                n_rx_accept++;
            end
        endcase

        //---------------- 覆盖率 ----------------
        v = gmii_rx_verdict_item::type_id::create("v");
        v.total_len   = total;
        v.data_len    = dlen;
        v.da_type     = da_type;
        v.err_type    = err_type;
        v.accept      = accept;
        v.promisc     = s_promisc;
        v.full_duplex = s_full_duplex;
        verdict_ap.write(v);
    endfunction

    //====================================================================
    //  主机接收流：给出期望帧并回收缓冲 / 描述符占用
    //====================================================================
    function gmii_rx_frame_expect model_hrx(gmii_host_rx_item t);
        gmii_rx_frame_expect x;
        int n;

        n = t.data.size();
        x = new();

        n_hrx++;
        x.has_exp = (exp_rx_q.size() != 0);
        if (!x.has_exp) return x;

        x.exp_len = exp_rx_q.head_len();
        for (int i = 0; i < x.exp_len; i++) x.exp_data.push_back(exp_rx_q.head_byte(i));
        exp_rx_q.pop();

        if (occ_bytes >= n) occ_bytes -= n;
        else                occ_bytes = 0;
        if (occ_desc > 0)   occ_desc--;
        return x;
    endfunction

    //====================================================================
    //  监视器订阅入口：预测 + 发布期望（检查器只消费期望，不再直调模型）
    //====================================================================
    task run_phase(uvm_phase phase);
        fork
            forever begin
                gmii_apb_item t;
                apb_fifo.get(t);
                write_apb(t);
            end
            forever begin
                gmii_host_tx_item t;
                htx_fifo.get(t);
                write_htx(t);
            end
            forever begin
                gmii_gtx_item t;
                gtx_fifo.get(t);
                write_gtx(t);
            end
            forever begin
                gmii_grx_item t;
                grx_fifo.get(t);
                write_grx(t);
            end
            forever begin
                gmii_host_rx_item t;
                hrx_fifo.get(t);
                write_hrx(t);
            end
        join
    endtask

    function void write_apb(gmii_apb_item t);
        gmii_exp_item x;
        bit            mapped;
        bit [31:0]     exp_rdata;

        model_apb(t, mapped, exp_rdata);

        x           = gmii_exp_item::type_id::create("x");
        x.kind      = GMII_EXP_APB;
        x.mapped    = mapped;
        x.exp_rdata = exp_rdata;
        exp_ap.write(x);
    endfunction

    function void write_htx(gmii_host_tx_item t);
        model_htx(t);
    endfunction

    function void write_gtx(gmii_gtx_item t);
        gmii_tx_expect e;
        gmii_exp_item  x;

        e = model_gtx(t);

        x             = gmii_exp_item::type_id::create("x");
        x.kind        = GMII_EXP_GTX;
        x.abort       = e.abort;
        x.over_col    = e.over_col;
        x.raw_ok      = e.raw_ok;
        x.has_exp     = e.has_exp;
        x.exp_len     = e.exp_len;
        x.exp_data    = e.exp_data;
        x.exp_ifg     = e.exp_ifg;
        x.er_exp      = e.er_exp;
        x.full_duplex = e.full_duplex;
        x.col_cnt     = e.col_cnt;
        exp_ap.write(x);
    endfunction

    function void write_grx(gmii_grx_item t);
        model_grx(t);
    endfunction

    function void write_hrx(gmii_host_rx_item t);
        gmii_rx_frame_expect r;
        gmii_exp_item        x;

        r = model_hrx(t);

        x          = gmii_exp_item::type_id::create("x");
        x.kind     = GMII_EXP_HRX;
        x.has_exp  = r.has_exp;
        x.exp_len  = r.exp_len;
        x.exp_data = r.exp_data;
        exp_ap.write(x);
    endfunction

    //--------------------------------------------------------------------
    //  publish_final：发布收尾期望（由 env 在 shutdown_phase 调用）
    //--------------------------------------------------------------------
    function void publish_final();
        gmii_exp_item x;

        x             = gmii_exp_item::type_id::create("x");
        x.kind        = GMII_EXP_FINAL;
        x.f_tx_cnt    = s_tx_cnt;
        x.f_rx_cnt    = s_rx_cnt;
        x.f_err_cnt   = s_err_cnt;
        x.f_col_cnt   = s_col_cnt;
        x.exp_tx_left = exp_tx_q.size();
        x.exp_rx_left = exp_rx_q.size();
        x.n_gtx_ok    = n_gtx_ok;
        x.n_hrx       = n_hrx;
        exp_ap.write(x);
    endfunction

    //====================================================================
    //  统计报告（只做统计，不做判定）
    //====================================================================
    function void report_phase(uvm_phase phase);
        `uvm_info("RM", $sformatf("发送统计：主机帧 %0d / 线上完整帧 %0d / 冲突放弃 %0d / 冲突计数 %0d",
                                  n_htx, n_gtx_ok, n_gtx_abort, s_col_cnt), UVM_NONE)
        `uvm_info("RM", $sformatf("接收统计：线上帧 %0d / 提交 %0d / 错误丢弃 %0d / 地址过滤丢弃 %0d / 主机收帧 %0d",
                                  n_grx, n_rx_accept, n_rx_drop, n_da_drop, n_hrx), UVM_NONE)
        `uvm_info("RM", $sformatf("主机发送帧长度序列：%s", htx_lens), UVM_NONE)
    endfunction

endclass

`endif
