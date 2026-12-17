//============================================================================
//  File      : harness.sv
//  Brief     : UVM 顶层（时钟 / 复位 / 三个接口 / DUT / config_db / run_test）
//              - clk    ：125MHz，APB 配置口与 GMII 发送（GT_CLK）域
//              - rx_clk ：125MHz，GMII 接收域（由 PHY 侧模型提供，相对 clk 偏 2ns）
//============================================================================
`ifndef HARNESS__SV
`define HARNESS__SV

`timescale 1ns/1ps

`include "uvm_macros.svh"
import uvm_pkg::*;

module harness();

    logic clk;
    logic rx_clk;
    logic rst_n;

    // 125MHz（周期 8ns）
    initial clk = 1'b0;
    always #4 clk = ~clk;

    // 125MHz，相对 clk 偏移 2ns，用于验证跨时钟域处理
    initial begin
        rx_clk = 1'b0;
        #2;
        forever #4 rx_clk = ~rx_clk;
    end

    // 复位：避开两个时钟的有效沿释放
    initial begin
        rst_n = 1'b0;
        #17;
        rst_n = 1'b1;
    end

    //------------------------------------------------------------------------
    // 接口
    //------------------------------------------------------------------------
    apb_if apb_if (
        .pclk    (clk),
        .presetn (rst_n)
    );

    gmii_tx_if tx_if (
        .clk   (clk),
        .rst_n (rst_n)
    );

    gmii_rx_if rx_if (
        .rx_clk (rx_clk),
        .rst_n (rst_n)
    );

    // PHY 侧载波 / 冲突转接到发送侧监视器，MAC 发送使能转接到 PHY 侧模型
    assign tx_if.crs_mon    = rx_if.crs;
    assign tx_if.col_mon    = rx_if.col;
    assign rx_if.gtx_en_mon = tx_if.gtx_en;

    wire irq;

    //------------------------------------------------------------------------
    // DUT
    //------------------------------------------------------------------------
    gmii_mac U_DUT (
        .clk          (clk),
        .rst_n        (rst_n),
        .rx_clk       (rx_clk),

        .paddr        (apb_if.paddr),
        .pwrite       (apb_if.pwrite),
        .psel         (apb_if.psel),
        .penable      (apb_if.penable),
        .pwdata       (apb_if.pwdata),
        .prdata       (apb_if.prdata),
        .pready       (apb_if.pready),
        .pslverr      (apb_if.pslverr),

        .tx_din       (tx_if.tx_din),
        .tx_din_valid (tx_if.tx_din_valid),
        .tx_din_ready (tx_if.tx_din_ready),
        .tx_din_last  (tx_if.tx_din_last),

        .rx_dout      (rx_if.rx_dout),
        .rx_dout_valid(rx_if.rx_dout_valid),
        .rx_dout_ready(rx_if.rx_dout_ready),
        .rx_dout_last (rx_if.rx_dout_last),

        .gtx_d        (tx_if.gtx_d),
        .gtx_en       (tx_if.gtx_en),
        .gtx_er       (tx_if.gtx_er),

        .grx_d        (rx_if.grx_d),
        .grx_dv       (rx_if.grx_dv),
        .grx_er       (rx_if.grx_er),

        .crs          (rx_if.crs),
        .col          (rx_if.col),

        .irq          (irq)
    );

    assign apb_if.irq = irq;

    //------------------------------------------------------------------------
    // config_db
    //------------------------------------------------------------------------
    initial begin
        uvm_config_db#(virtual apb_if)::set(null, "uvm_test_top.env.apb_agent*", "vif", apb_if);
        uvm_config_db#(virtual gmii_tx_if)::set(null, "uvm_test_top.env.htx_agent*", "vif", tx_if);
        uvm_config_db#(virtual gmii_tx_if)::set(null, "uvm_test_top.env.gtx_mon", "vif", tx_if);
        uvm_config_db#(virtual gmii_rx_if)::set(null, "uvm_test_top.env.phy_agent*", "vif", rx_if);
        uvm_config_db#(virtual gmii_rx_if)::set(null, "uvm_test_top.env.hrx_agent*", "vif", rx_if);
        uvm_config_db#(virtual gmii_rx_if)::set(null, "uvm_test_top.env.grx_mon", "vif", rx_if);
        uvm_config_db#(virtual apb_if)::set(null, "", "apb_vif", apb_if);
        run_test();
    end

    // 超时保护
    initial begin
        #10_000_000;
        `uvm_fatal("TIMEOUT", "仿真超时")
    end

endmodule

`endif
