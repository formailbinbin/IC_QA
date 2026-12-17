//============================================================================
//  File      : axi4_dma_interface.sv
//  Brief     : AXI4 DMA 的两个接口
//              - axi4_lite_if：CSR 口（TB 主机驱动，DUT 从机响应）
//              - axi4_if     ：搬运口（DUT 主机驱动，TB 从机响应）
//              每个接口包含驱动/监视时钟块与协议断言
//============================================================================
`ifndef AXI4_DMA_INTERFACE__SV
`define AXI4_DMA_INTERFACE__SV

`timescale 1ns/1ps

//============================================================================
//  AXI4-Lite：CSR 口
//============================================================================
interface axi4_lite_if #(
    parameter integer AW = 12,
    parameter integer DW = 32
) (
    input logic ACLK,
    input logic ARESETn
);

    logic [AW-1:0]   AWADDR;
    logic            AWVALID;
    logic            AWREADY;

    logic [DW-1:0]   WDATA;
    logic [DW/8-1:0] WSTRB;
    logic            WVALID;
    logic            WREADY;

    logic [1:0]      BRESP;
    logic            BVALID;
    logic            BREADY;

    logic [AW-1:0]   ARADDR;
    logic            ARVALID;
    logic            ARREADY;

    logic [DW-1:0]   RDATA;
    logic [1:0]      RRESP;
    logic            RVALID;
    logic            RREADY;

    // 主机驱动时钟块：posedge 后输出，带 1ns 输出偏斜
    clocking drv_cb @(posedge ACLK);
        default input #1step output #1ns;
        output AWADDR, AWVALID, WDATA, WSTRB, WVALID, BREADY;
        output ARADDR, ARVALID, RREADY;
        input  AWREADY, WREADY, BRESP, BVALID, ARREADY, RDATA, RRESP, RVALID;
    endclocking

    // 监视时钟块：在时钟沿前一刻采样
    clocking mon_cb @(posedge ACLK);
        default input #1step;
        input AWADDR, AWVALID, AWREADY, WDATA, WSTRB, WVALID, WREADY;
        input BRESP, BVALID, BREADY;
        input ARADDR, ARVALID, ARREADY, RDATA, RRESP, RVALID, RREADY;
    endclocking

    //------------------------------------------------------------------------
    // 协议断言
    //------------------------------------------------------------------------
    // 响应码必须是确定的 2 bit（OKAY/SLVERR）
    property p_lite_resp;
        @(posedge ACLK) disable iff (!ARESETn)
        (!BVALID || !$isunknown(BRESP)) && (!RVALID || !$isunknown(RRESP));
    endproperty
    a_lite_resp : assert property (p_lite_resp)
                  else $error("[SVA] AXI4-Lite 响应码出现 X/Z");

    // VALID 拉高后必须保持，直到 READY 握手
    property p_lite_aw_hold;
        @(posedge ACLK) disable iff (!ARESETn)
        (AWVALID && !AWREADY) |=> AWVALID && $stable(AWADDR);
    endproperty
    a_lite_aw_hold : assert property (p_lite_aw_hold)
                     else $error("[SVA] AWVALID 等待期间地址/有效位发生变化");

    property p_lite_w_hold;
        @(posedge ACLK) disable iff (!ARESETn)
        (WVALID && !WREADY) |=> WVALID && $stable(WDATA) && $stable(WSTRB);
    endproperty
    a_lite_w_hold : assert property (p_lite_w_hold)
                    else $error("[SVA] WVALID 等待期间写数据/掩码发生变化");

    property p_lite_ar_hold;
        @(posedge ACLK) disable iff (!ARESETn)
        (ARVALID && !ARREADY) |=> ARVALID && $stable(ARADDR);
    endproperty
    a_lite_ar_hold : assert property (p_lite_ar_hold)
                     else $error("[SVA] ARVALID 等待期间地址发生变化");

    // 复位期间不得出现任何有效传输
    //（首个时钟沿前 VALID 可能尚未驱动，出现 X 时不检查）
    property p_lite_reset;
        @(posedge ACLK) disable iff ($isunknown(AWVALID) || $isunknown(WVALID) ||
                                      $isunknown(ARVALID))
        (!ARESETn) |-> (!AWVALID && !WVALID && !ARVALID);
    endproperty
    a_lite_reset : assert property (p_lite_reset)
                   else $error("[SVA] 复位期间出现 AXI4-Lite 有效传输");

endinterface

//============================================================================
//  AXI4：搬运口
//============================================================================
interface axi4_if #(
    parameter integer AW  = 12,
    parameter integer DW  = 32,
    parameter integer IDW = 4
) (
    input logic ACLK,
    input logic ARESETn
);

    // 写地址通道
    logic [IDW-1:0]  AWID;
    logic [AW-1:0]   AWADDR;
    logic [7:0]      AWLEN;
    logic [2:0]      AWSIZE;
    logic [1:0]      AWBURST;
    logic            AWLOCK;
    logic [3:0]      AWCACHE;
    logic [2:0]      AWPROT;
    logic [3:0]      AWQOS;
    logic [3:0]      AWREGION;
    logic            AWVALID;
    logic            AWREADY;

    // 写数据通道
    logic [DW-1:0]   WDATA;
    logic [DW/8-1:0] WSTRB;
    logic            WLAST;
    logic            WVALID;
    logic            WREADY;

    // 写响应通道
    logic [IDW-1:0]  BID;
    logic [1:0]      BRESP;
    logic            BVALID;
    logic            BREADY;

    // 读地址通道
    logic [IDW-1:0]  ARID;
    logic [AW-1:0]   ARADDR;
    logic [7:0]      ARLEN;
    logic [2:0]      ARSIZE;
    logic [1:0]      ARBURST;
    logic            ARLOCK;
    logic [3:0]      ARCACHE;
    logic [2:0]      ARPROT;
    logic [3:0]      ARQOS;
    logic [3:0]      ARREGION;
    logic            ARVALID;
    logic            ARREADY;

    // 读数据通道
    logic [IDW-1:0]  RID;
    logic [DW-1:0]   RDATA;
    logic [1:0]      RRESP;
    logic            RLAST;
    logic            RVALID;
    logic            RREADY;

    // 主机驱动时钟块
    clocking drv_cb @(posedge ACLK);
        default input #1step output #1ns;
        output AWID, AWADDR, AWLEN, AWSIZE, AWBURST, AWLOCK, AWCACHE, AWPROT,
               AWQOS, AWREGION, AWVALID;
        output WDATA, WSTRB, WLAST, WVALID;
        output BREADY;
        output ARID, ARADDR, ARLEN, ARSIZE, ARBURST, ARLOCK, ARCACHE, ARPROT,
               ARQOS, ARREGION, ARVALID;
        output RREADY;
        input  AWREADY, WREADY, BID, BRESP, BVALID, ARREADY, RID, RDATA, RRESP,
               RLAST, RVALID;
    endclocking

    // 监视时钟块
    clocking mon_cb @(posedge ACLK);
        default input #1step;
        input AWID, AWADDR, AWLEN, AWSIZE, AWBURST, AWVALID, AWREADY;
        input WDATA, WSTRB, WLAST, WVALID, WREADY;
        input BID, BRESP, BVALID, BREADY;
        input ARID, ARADDR, ARLEN, ARSIZE, ARBURST, ARVALID, ARREADY;
        input RID, RDATA, RRESP, RLAST, RVALID, RREADY;
    endclocking

    //------------------------------------------------------------------------
    // 协议断言
    //------------------------------------------------------------------------
    // VALID 拉高后必须保持到 READY 握手
    property p_aw_hold;
        @(posedge ACLK) disable iff (!ARESETn)
        (AWVALID && !AWREADY) |=> AWVALID && $stable(AWADDR) && $stable(AWLEN) &&
                                     $stable(AWSIZE) && $stable(AWBURST);
    endproperty
    a_aw_hold : assert property (p_aw_hold)
                else $error("[SVA] AWVALID 等待期间地址/控制发生变化");

    property p_w_hold;
        @(posedge ACLK) disable iff (!ARESETn)
        (WVALID && !WREADY) |=> WVALID && $stable(WDATA) &&
                                     $stable(WSTRB) && $stable(WLAST);
    endproperty
    a_w_hold : assert property (p_w_hold)
               else $error("[SVA] WVALID 等待期间写数据/LAST 发生变化");

    property p_ar_hold;
        @(posedge ACLK) disable iff (!ARESETn)
        (ARVALID && !ARREADY) |=> ARVALID && $stable(ARADDR) && $stable(ARLEN) &&
                                      $stable(ARSIZE) && $stable(ARBURST);
    endproperty
    a_ar_hold : assert property (p_ar_hold)
                else $error("[SVA] ARVALID 等待期间地址/控制发生变化");

    // 响应码确定
    property p_resp;
        @(posedge ACLK) disable iff (!ARESETn)
        (!BVALID || !$isunknown(BRESP)) && (!RVALID || !$isunknown(RRESP));
    endproperty
    a_resp : assert property (p_resp)
             else $error("[SVA] AXI4 响应码出现 X/Z");

    // 本设计的突发上限为 16 beat
    property p_len;
        @(posedge ACLK) disable iff (!ARESETn)
        (!ARVALID || (ARLEN <= 8'd15)) && (!AWVALID || (AWLEN <= 8'd15));
    endproperty
    a_len : assert property (p_len)
            else $error("[SVA] 突发长度超过 16 beat: ARLEN=%0d AWLEN=%0d", ARLEN, AWLEN);

    // 单笔突发不得跨越 4KB 边界
    property p_4k;
        @(posedge ACLK) disable iff (!ARESETn)
        (!(ARVALID && ARREADY) || (({20'd0, ARADDR[11:0]} +
                                    (({24'd0, ARLEN} + 32'd1) * (DW/8))) <= 32'd4096)) &&
        (!(AWVALID && AWREADY) || (({20'd0, AWADDR[11:0]} +
                                    (({24'd0, AWLEN} + 32'd1) * (DW/8))) <= 32'd4096));
    endproperty
    a_4k : assert property (p_4k)
           else $error("[SVA] 突发跨越 4KB 边界: ARADDR=0x%04h ARLEN=%0d AWADDR=0x%04h AWLEN=%0d",
                       ARADDR, ARLEN, AWADDR, AWLEN);

    // 只做 word 传输，且写掩码全 1
    property p_word;
        @(posedge ACLK) disable iff (!ARESETn)
        (!ARVALID || (ARSIZE == 3'b010)) && (!AWVALID || (AWSIZE == 3'b010)) &&
        (!WVALID  || (WSTRB == {(DW/8){1'b1}}));
    endproperty
    a_word : assert property (p_word)
             else $error("[SVA] 非 word 传输或写掩码非全 1");

    // 读数据必须连续到 RLAST；RLAST 与 ARLEN 的严格配对由 monitor 检查

    // 复位期间不得出现有效传输
    //（首个时钟沿前 VALID 可能尚未驱动，出现 X 时不检查）
    property p_reset;
        @(posedge ACLK) disable iff ($isunknown(AWVALID) || $isunknown(WVALID) ||
                                      $isunknown(ARVALID))
        (!ARESETn) |-> (!AWVALID && !WVALID && !ARVALID);
    endproperty
    a_reset : assert property (p_reset)
              else $error("[SVA] 复位期间出现 AXI4 有效传输");

endinterface

`endif
