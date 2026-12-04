//============================================================================
//  File      : ahb_sram_interface.sv
//  Brief     : AHB-Lite 从机接口：总线信号 + 驱动/监视时钟块 + 协议断言
//============================================================================
`ifndef AHB_SRAM_INTERFACE__SV
`define AHB_SRAM_INTERFACE__SV

`timescale 1ns/1ps

interface ahb_sram_if #(
    parameter integer AW = 12,
    parameter integer DW = 32
) (
    input logic HCLK,
    input logic HRESETn
);

    logic            HSEL;
    logic [AW-1:0]   HADDR;
    logic [1:0]      HTRANS;
    logic            HWRITE;
    logic [2:0]      HSIZE;
    logic [2:0]      HBURST;
    logic [DW-1:0]   HWDATA;

    logic            HREADYOUT;
    logic [1:0]      HRESP;
    logic [DW-1:0]   HRDATA;

    // 单从机：全局 ready 就是本从机的 HREADYOUT
    wire             HREADY = HREADYOUT;

    // 主机驱动时钟块：posedge 后输出，带 1ns 输出偏斜
    clocking drv_cb @(posedge HCLK);
        default input #1step output #1ns;
        output HSEL, HADDR, HTRANS, HWRITE, HSIZE, HBURST, HWDATA;
        input  HREADY, HREADYOUT, HRESP, HRDATA;
    endclocking

    // 监视时钟块：在时钟沿前一刻采样
    clocking mon_cb @(posedge HCLK);
        default input #1step;
        input HSEL, HADDR, HTRANS, HWRITE, HSIZE, HBURST, HWDATA;
        input HREADY, HREADYOUT, HRESP, HRDATA;
    endclocking

    // 复位前给总线一个确定值
    initial begin
        HSEL   = 1'b0;
        HADDR  = '0;
        HTRANS = AHB_IDLE;
        HWRITE = 1'b0;
        HSIZE  = AHB_SIZE_WORD;
        HBURST = AHB_SINGLE;
        HWDATA = '0;
    end

    //------------------------------------------------------------------------
    // 协议断言
    //------------------------------------------------------------------------
    property p_ready;
        @(posedge HCLK) disable iff (!HRESETn) HREADYOUT === 1'b1;
    endproperty
    a_ready : assert property (p_ready)
              else $error("[SVA] HREADYOUT 不为 1");

    property p_resp;
        @(posedge HCLK) disable iff (!HRESETn) HRESP === 2'b00;
    endproperty
    a_resp : assert property (p_resp)
             else $error("[SVA] HRESP 不为 OKAY");

    property p_align;
        @(posedge HCLK) disable iff (!HRESETn)
        (HSEL && HREADY && HTRANS[1]) |->
            ((HSIZE == AHB_SIZE_BYTE) ||
             (HSIZE == AHB_SIZE_HALF && HADDR[0] == 1'b0) ||
             (HSIZE == AHB_SIZE_WORD && HADDR[1:0] == 2'b00));
    endproperty
    a_align : assert property (p_align)
              else $error("[SVA] 地址 0x%03h 未按 HSIZE=%0d 对齐", HADDR, HSIZE);

endinterface

`endif
