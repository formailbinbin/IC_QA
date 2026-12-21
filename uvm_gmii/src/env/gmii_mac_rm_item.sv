//============================================================================
//  File      : gmii_mac_rm_item.sv
//  Brief     : 环境级事务（GMII 发送/接收线观测、接收判定、期望项）
//============================================================================
`ifndef GMII_MAC_RM_ITEM__SV
`define GMII_MAC_RM_ITEM__SV

`timescale 1ns/1ps

class gmii_gtx_item extends uvm_sequence_item;

    int unsigned pre_cnt;         // 前导码 0x55 字节数
    bit          pre_ok;          // 前导码 / SFD 结构是否正确
    bit          sfd_ok;          // 是否找到 SFD
    bit [7:0]    raw[$];          // SFD 之后的全部字节（数据 + FCS）
    int unsigned ifg;             // 本帧起始前的空闲周期数
    int unsigned crs_wait;        // 本帧起始前 CRS 连续有效的周期数
    int unsigned crs_idle_max;    // 上一帧结束以来空闲期间 CRS 连续有效的最长拍数
    bit          col_seen;        // 发送期间是否观测到冲突（该帧被放弃）
    int unsigned col_pos;         // 首次观测到冲突时距帧起始（gtx_en 拉高）的拍数
    bit          er_seen;         // 发送期间是否出现 TX_ER

    `uvm_object_utils_begin(gmii_gtx_item)
        `uvm_field_int(pre_cnt,  UVM_ALL_ON)
        `uvm_field_int(pre_ok,   UVM_ALL_ON)
        `uvm_field_int(sfd_ok,   UVM_ALL_ON)
        `uvm_field_queue_int(raw, UVM_ALL_ON)
        `uvm_field_int(ifg,      UVM_ALL_ON)
        `uvm_field_int(crs_wait, UVM_ALL_ON)
        `uvm_field_int(crs_idle_max, UVM_ALL_ON)
        `uvm_field_int(col_seen, UVM_ALL_ON)
        `uvm_field_int(col_pos,  UVM_ALL_ON)
        `uvm_field_int(er_seen,  UVM_ALL_ON)
    `uvm_object_utils_end

    function new(string name = "gmii_gtx_item");
        super.new(name);
    endfunction

    function string convert2string();
        return $sformatf("GTX pre=%0d pre_ok=%0b sfd_ok=%0b raw=%0d ifg=%0d crs_wait=%0d col=%0b col_pos=%0d er=%0b",
                         pre_cnt, pre_ok, sfd_ok, raw.size(), ifg, crs_wait, col_seen, col_pos, er_seen);
    endfunction

endclass
class gmii_grx_item extends uvm_sequence_item;

    int unsigned pre_cnt;
    bit          pre_ok;
    bit          sfd_ok;
    bit [7:0]    raw[$];          // SFD 之后的全部字节（数据 + FCS）
    bit          er_seen;         // 帧期间是否出现 RX_ER

    `uvm_object_utils_begin(gmii_grx_item)
        `uvm_field_int(pre_cnt, UVM_ALL_ON)
        `uvm_field_int(pre_ok,  UVM_ALL_ON)
        `uvm_field_int(sfd_ok,  UVM_ALL_ON)
        `uvm_field_queue_int(raw, UVM_ALL_ON)
        `uvm_field_int(er_seen, UVM_ALL_ON)
    `uvm_object_utils_end

    function new(string name = "gmii_grx_item");
        super.new(name);
    endfunction

    function string convert2string();
        return $sformatf("GRX pre=%0d pre_ok=%0b sfd_ok=%0b raw=%0d er=%0b",
                         pre_cnt, pre_ok, sfd_ok, raw.size(), er_seen);
    endfunction

endclass
class gmii_rx_verdict_item extends uvm_sequence_item;

    int unsigned total_len;         // 数据 + FCS
    int unsigned data_len;          // 数据长度
    int          da_type;           // GMII_DA_*
    int          err_type;          // GMII_ERR_*
    bit          accept;            // 是否提交主机
    bit          promisc;
    bit          full_duplex;

    `uvm_object_utils_begin(gmii_rx_verdict_item)
        `uvm_field_int(total_len,   UVM_ALL_ON)
        `uvm_field_int(data_len,    UVM_ALL_ON)
        `uvm_field_int(da_type,     UVM_ALL_ON)
        `uvm_field_int(err_type,    UVM_ALL_ON)
        `uvm_field_int(accept,      UVM_ALL_ON)
        `uvm_field_int(promisc,     UVM_ALL_ON)
        `uvm_field_int(full_duplex, UVM_ALL_ON)
    `uvm_object_utils_end

    function new(string name = "gmii_rx_verdict_item");
        super.new(name);
    endfunction

endclass
class gmii_exp_item extends uvm_sequence_item;

    int          kind;             // GMII_EXP_*

    //---------------- APB ----------------
    bit          mapped;           // 地址是否已映射（未映射期望 PSLVERR、读数据为 0）
    bit [31:0]   exp_rdata;        // 读操作的期望数据

    //---------------- GMII 发送线 ----------------
    bit          abort;            // 1 = 冲突放弃帧
    bit          over_col;         // 1 = 第 16 次冲突，期望 TX_ERR 并丢弃该帧
    bit          raw_ok;           // 0 = 线上字节数不足 5
    bit          has_exp;          // 期望队列中是否存在对应的主机发送帧
    int unsigned exp_len;          // 期望帧数据长度（不含 FCS）
    bit [7:0]    exp_data[$];      // 期望帧数据
    int unsigned exp_ifg;          // 帧间间隙下限（上一帧结束时刻生效的 IPG）
    bit          er_exp;           // 当前 TX_ER 注入配置
    bit          full_duplex;      // 当前双工配置
    int unsigned col_cnt;          // 本帧累计冲突次数

    //---------------- 收尾（GMII_EXP_FINAL） ----------------
    int unsigned f_tx_cnt, f_rx_cnt, f_err_cnt, f_col_cnt;   // 影子计数器
    int unsigned exp_tx_left, exp_rx_left;                   // 残留期望帧
    int unsigned n_gtx_ok, n_hrx;                            // 观测到的完整发送帧 / 主机接收帧

    `uvm_object_utils_begin(gmii_exp_item)
        `uvm_field_int(kind,          UVM_ALL_ON)
        `uvm_field_int(mapped,        UVM_ALL_ON)
        `uvm_field_int(exp_rdata,     UVM_ALL_ON)
        `uvm_field_int(abort,         UVM_ALL_ON)
        `uvm_field_int(over_col,      UVM_ALL_ON)
        `uvm_field_int(raw_ok,        UVM_ALL_ON)
        `uvm_field_int(has_exp,       UVM_ALL_ON)
        `uvm_field_int(exp_len,       UVM_ALL_ON)
        `uvm_field_queue_int(exp_data, UVM_ALL_ON)
        `uvm_field_int(exp_ifg,       UVM_ALL_ON)
        `uvm_field_int(er_exp,        UVM_ALL_ON)
        `uvm_field_int(full_duplex,   UVM_ALL_ON)
        `uvm_field_int(col_cnt,       UVM_ALL_ON)
        `uvm_field_int(f_tx_cnt,      UVM_ALL_ON)
        `uvm_field_int(f_rx_cnt,      UVM_ALL_ON)
        `uvm_field_int(f_err_cnt,     UVM_ALL_ON)
        `uvm_field_int(f_col_cnt,     UVM_ALL_ON)
        `uvm_field_int(exp_tx_left,   UVM_ALL_ON)
        `uvm_field_int(exp_rx_left,   UVM_ALL_ON)
        `uvm_field_int(n_gtx_ok,      UVM_ALL_ON)
        `uvm_field_int(n_hrx,         UVM_ALL_ON)
    `uvm_object_utils_end

    function new(string name = "gmii_exp_item");
        super.new(name);
    endfunction

endclass

`endif
