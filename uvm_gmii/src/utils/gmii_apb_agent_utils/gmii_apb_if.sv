//============================================================================
//  File      : gmii_apb_if.sv
//  Brief     : APB 配置口接口（含驱动/监视时钟块与协议断言）
//============================================================================
`ifndef GMII_APB_IF__SV
`define GMII_APB_IF__SV

`timescale 1ns/1ps

interface apb_if (
    input logic pclk,
    input logic presetn
);

    bit power_on_reset_sampled;
    always @(posedge pclk)
        if (presetn === 1'b0)
            power_on_reset_sampled <= 1'b1;

    logic [7:0]  paddr;
    logic [31:0] pwdata;
    logic        pwrite;
    logic        psel;
    logic        penable;
    logic [31:0] prdata;
    logic        pready;
    logic        pslverr;
    logic        irq;                 // DUT 中断输出（电平）

    // 主机驱动时钟块：posedge 后输出，带 1ns 输出偏斜
    clocking drv_cb @(posedge pclk);
        default input #1step output #1ns;
        output paddr, pwdata, pwrite, psel, penable;
        input  prdata, pready, pslverr;
    endclocking

    // 监视时钟块：在时钟沿前一刻采样
    clocking mon_cb @(posedge pclk);
        default input #1step;
        input paddr, pwdata, pwrite, psel, penable, prdata, pready, pslverr, irq;
    endclocking

    //------------------------------------------------------------------------
    // 协议断言
    //------------------------------------------------------------------------
    // 建立拍之后必须进入访问拍
    property p_setup_to_access;
        @(posedge pclk) disable iff (!presetn)
        (psel && !penable) |=> penable;
    endproperty
    a_setup_to_access : assert property (p_setup_to_access)
        else $error("[SVA] APB 建立拍之后未进入访问拍");

    // 等待期间地址 / 方向 / 写数据保持稳定
    property p_access_stable;
        @(posedge pclk) disable iff (!presetn)
        (psel && penable && !pready) |=>
            psel && penable && $stable(paddr) && $stable(pwrite) &&
            (!pwrite || $stable(pwdata));
    endproperty
    a_access_stable : assert property (p_access_stable)
        else $error("[SVA] APB 等待期间控制信号发生变化");

    // 控制信号不得为 X
    property p_ctrl_known;
        @(posedge pclk) disable iff (!presetn)
        psel |-> !$isunknown({paddr, pwrite});
    endproperty
    a_ctrl_known : assert property (p_ctrl_known)
        else $error("[SVA] APB 控制信号出现 X/Z");

    // 读访问拍的读数据必须确定
    property p_rdata_known;
        @(posedge pclk) disable iff (!presetn)
        (psel && penable && !pwrite && pready) |-> !$isunknown(prdata);
    endproperty
    a_rdata_known : assert property (p_rdata_known)
        else $error("[SVA] APB 读数据出现 X/Z");

    // 从机错误只能在访问拍出现
    property p_slverr_phase;
        @(posedge pclk) disable iff (!presetn)
        pslverr |-> (psel && penable);
    endproperty
    a_slverr_phase : assert property (p_slverr_phase)
        else $error("[SVA] PSLVERR 出现在非访问拍");

    // 复位期间不得发起访问
    property p_reset_idle;
        @(posedge pclk) disable iff ($isunknown(psel))
        (!presetn) |-> (!psel && !penable);
    endproperty
    a_reset_idle : assert property (p_reset_idle)
        else $error("[SVA] 复位期间出现 APB 访问");

endinterface

`endif
