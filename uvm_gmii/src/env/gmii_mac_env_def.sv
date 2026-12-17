//============================================================================
//  File      : gmii_mac_env_def.sv
//  Brief     : UVM 环境公共定义（导入 UVM、CSR 偏移/位定义、RTL 参数镜像、CRC 函数）
//============================================================================
`ifndef GMII_MAC_ENV_DEF__SV
`define GMII_MAC_ENV_DEF__SV

`timescale 1ns/1ps

`include "uvm_macros.svh"
import uvm_pkg::*;

//------------------------------------------------------------------------
// analysis imp 后缀声明（整个编译单元只声明一次）
//------------------------------------------------------------------------
`uvm_analysis_imp_decl(_apb)
`uvm_analysis_imp_decl(_htx)
`uvm_analysis_imp_decl(_gtx)
`uvm_analysis_imp_decl(_grx)
`uvm_analysis_imp_decl(_hrx)
`uvm_analysis_imp_decl(_verdict)
`uvm_analysis_imp_decl(_exp)

//------------------------------------------------------------------------
// CSR 寄存器偏移
//------------------------------------------------------------------------
localparam bit [31:0] GMII_REG_CTRL    = 32'h00;
localparam bit [31:0] GMII_REG_STATUS  = 32'h04;
localparam bit [31:0] GMII_REG_ADDR_LO = 32'h08;
localparam bit [31:0] GMII_REG_ADDR_HI = 32'h0C;
localparam bit [31:0] GMII_REG_IPG     = 32'h10;
localparam bit [31:0] GMII_REG_MAXLEN  = 32'h14;
localparam bit [31:0] GMII_REG_SLOT    = 32'h18;
localparam bit [31:0] GMII_REG_CNT_CLR = 32'h1C;
localparam bit [31:0] GMII_REG_TX_CNT  = 32'h20;
localparam bit [31:0] GMII_REG_RX_CNT  = 32'h24;
localparam bit [31:0] GMII_REG_ERR_CNT = 32'h28;
localparam bit [31:0] GMII_REG_COL_CNT = 32'h2C;
localparam bit [31:0] GMII_REG_VERSION = 32'h30;

localparam bit [31:0] GMII_VERSION = 32'h474D_0100;

//------------------------------------------------------------------------
// CTRL 位
//------------------------------------------------------------------------
localparam int GMII_CTRL_TX_EN        = 0;
localparam int GMII_CTRL_RX_EN        = 1;
localparam int GMII_CTRL_FULL_DUPLEX  = 2;
localparam int GMII_CTRL_PROMISC      = 3;
localparam int GMII_CTRL_CRC_CHK      = 4;
localparam int GMII_CTRL_TX_ER_INJECT = 5;
localparam int GMII_CTRL_IRQ_EN       = 7;

//------------------------------------------------------------------------
// STATUS 位（W1C）
//------------------------------------------------------------------------
localparam int GMII_ST_TX_DONE      = 0;
localparam int GMII_ST_TX_ERR       = 1;
localparam int GMII_ST_RX_DONE      = 2;
localparam int GMII_ST_RX_CRC_ERR   = 3;
localparam int GMII_ST_RX_FRAME_ERR = 4;
localparam int GMII_ST_RX_LEN_ERR   = 5;
localparam int GMII_ST_RX_OVF       = 6;
localparam int GMII_ST_TX_COL       = 7;

//------------------------------------------------------------------------
// RTL 参数镜像（参考模型 / 覆盖率的判定依据）
//------------------------------------------------------------------------
localparam int GMII_RX_BUF_DEPTH  = 4096;   // 接收帧缓冲字节数
localparam int GMII_RX_DESC_N     = 8;      // 接收帧描述符个数
localparam int GMII_TX_FIFO_DEPTH = 4096;   // 发送 FIFO 字节数
localparam int GMII_MIN_IFG       = 8;      // IPG 硬件下限（字节周期）
localparam int GMII_MIN_FRAME     = 64;     // 接收帧总长下限（数据 + FCS）
localparam int GMII_MAX_COL       = 16;     // 同一帧最大冲突重传次数
localparam int GMII_DEFAULT_IPG   = 12;
localparam int GMII_DEFAULT_MAXLEN= 1518;
localparam int GMII_DEFAULT_SLOT  = 64;

localparam bit [47:0] GMII_DEFAULT_MAC = 48'h0011_2233_4455;
localparam bit [47:0] GMII_BROADCAST   = 48'hFFFF_FFFF_FFFF;

//------------------------------------------------------------------------
// PHY 侧激励类型
//------------------------------------------------------------------------
localparam int GMII_PHY_FRAME = 0;   // 发送一帧（含前导码 / SFD / FCS）
localparam int GMII_PHY_COL   = 1;   // 在 MAC 发送期间强制注入冲突
localparam int GMII_PHY_CRS   = 2;   // 强制拉高载波（不携带帧）

//------------------------------------------------------------------------
// 接收帧目的地址类型 / 丢弃原因（参考模型判定结果）
//------------------------------------------------------------------------
localparam int GMII_DA_UNICAST   = 0;   // 与 MAC 地址匹配
localparam int GMII_DA_BROADCAST = 1;
localparam int GMII_DA_MULTICAST = 2;   // 组播（首字节 bit0=1 且非全 F）
localparam int GMII_DA_MISMATCH  = 3;   // 单播但不匹配
localparam int GMII_DA_SHORT     = 4;   // 数据不足 6 字节，目的地址不完整

localparam int GMII_ERR_NONE  = 0;
localparam int GMII_ERR_FRAME = 1;
localparam int GMII_ERR_LEN   = 2;
localparam int GMII_ERR_CRC   = 3;
localparam int GMII_ERR_DA    = 4;
localparam int GMII_ERR_OVF   = 5;

//------------------------------------------------------------------------
// 期望项类型（参考模型 -> 检查器）
//------------------------------------------------------------------------
localparam int GMII_EXP_APB   = 0;   // 一次 APB 访问的期望
localparam int GMII_EXP_GTX   = 1;   // GMII 发送线上一帧的期望
localparam int GMII_EXP_HRX   = 2;   // 主机接收流上一帧的期望
localparam int GMII_EXP_FINAL = 3;   // 收尾期望（计数器 + 残留队列）

//------------------------------------------------------------------------
// CRC-32（反射多项式 0xEDB88320），返回值即 FCS（已取反，低字节先发）
//   自检向量："123456789" 的 CRC-32 = 0xCBF43926，FCS 字节序 26 39 F4 CB
//------------------------------------------------------------------------
function automatic bit [31:0] gmii_crc32_byte(bit [31:0] crc_in, bit [7:0] d);
    bit [31:0] c;
    c = crc_in ^ {24'h0, d};
    for (int i = 0; i < 8; i++)
        c = c[0] ? ((c >> 1) ^ 32'hEDB8_8320) : (c >> 1);
    return c;
endfunction

function automatic bit [31:0] gmii_crc32(bit [7:0] data[$]);
    bit [31:0] c;
    c = 32'hFFFF_FFFF;
    foreach (data[i]) c = gmii_crc32_byte(c, data[i]);
    return ~c;
endfunction

//------------------------------------------------------------------------
// 常用类型与工具函数
//------------------------------------------------------------------------
typedef bit [7:0] gmii_byte_q[$];     // 帧字节队列

//------------------------------------------------------------------------
function automatic bit [31:0] gmii_ctrl_word(bit tx_en, bit rx_en, bit full_duplex,
                                              bit promisc, bit crc_chk,
                                              bit tx_er_inject, bit irq_en);
    bit [31:0] w;
    w = 32'h0;
    w[GMII_CTRL_TX_EN]        = tx_en;
    w[GMII_CTRL_RX_EN]        = rx_en;
    w[GMII_CTRL_FULL_DUPLEX]  = full_duplex;
    w[GMII_CTRL_PROMISC]      = promisc;
    w[GMII_CTRL_CRC_CHK]      = crc_chk;
    w[GMII_CTRL_TX_ER_INJECT] = tx_er_inject;
    w[GMII_CTRL_IRQ_EN]       = irq_en;
    return w;
endfunction

`endif
