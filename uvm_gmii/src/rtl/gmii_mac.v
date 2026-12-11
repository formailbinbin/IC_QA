//============================================================================
//  File      : gmii_mac.v
//  Brief     : GMII MAC 顶层
//              - clk   ：125MHz，APB 配置口与 GMII 发送（GT_CLK）域
//              - rx_clk：125MHz，GMII 接收域，由 PHY 提供
//              - 跨时钟域处理：
//                  * RX_EN / PROMISC / CRC_CHK 经 2 级同步器进入 rx_clk 域
//                  * CRS / COL 经 2 级同步器进入 clk 域
//                  * 接收事件以 toggle 形式跨域，在 clk 域做边沿检测转单拍脉冲
//                  * MAC_ADDR / MAX_LEN 属准静态配置，要求在使能前写入并保持稳定
//                  * 复位 rst_n 经各域 2 级同步器（异步置位、同步释放）后再使用
//============================================================================
`ifndef GMII_MAC__V
`define GMII_MAC__V

`timescale 1ns/1ps

module gmii_mac (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        rx_clk,

    // APB 配置接口
    input  wire [7:0]  paddr,
    input  wire        pwrite,
    input  wire        psel,
    input  wire        penable,
    input  wire [31:0] pwdata,
    output wire [31:0] prdata,
    output wire        pready,
    output wire        pslverr,

    // 主机侧发送字节流（clk 域）
    input  wire [7:0]  tx_din,
    input  wire        tx_din_valid,
    output wire        tx_din_ready,
    input  wire        tx_din_last,

    // 主机侧接收字节流（rx_clk 域）
    output wire [7:0]  rx_dout,
    output wire        rx_dout_valid,
    input  wire        rx_dout_ready,
    output wire        rx_dout_last,

    // GMII 发送（clk 域）
    output wire [7:0]  gtx_d,
    output wire        gtx_en,
    output wire        gtx_er,

    // GMII 接收（rx_clk 域）
    input  wire [7:0]  grx_d,
    input  wire        grx_dv,
    input  wire        grx_er,

    // 载波 / 冲突（PHY 驱动，rx_clk 域）
    input  wire        crs,
    input  wire        col,

    output wire        irq
);

    //------------------------------------------------------------------------
    // 复位同步：异步置位、同步释放，两个时钟域各一份
    //  - rst_n 为外部异步复位，只驱动两级同步器首级
    //  - rst_n_clk / rst_n_rx 作为各域复位，释放沿与本域时钟同步，
    //    避免恢复 / 移除时间违例
    //------------------------------------------------------------------------
    reg [1:0] rst_clk_sy;
    reg [1:0] rst_rx_sy;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) rst_clk_sy <= 2'b00;
        else        rst_clk_sy <= {rst_clk_sy[0], 1'b1};
    end

    always @(posedge rx_clk or negedge rst_n) begin
        if (!rst_n) rst_rx_sy <= 2'b00;
        else        rst_rx_sy <= {rst_rx_sy[0], 1'b1};
    end

    wire rst_n_clk = rst_clk_sy[1];
    wire rst_n_rx  = rst_rx_sy[1];

    //------------------------------------------------------------------------
    // CSR
    //------------------------------------------------------------------------
    wire        tx_en;
    wire        rx_en;
    wire        full_duplex;
    wire        promisc;
    wire        crc_chk;
    wire        tx_er_inject;
    wire [31:0] mac_addr_lo;
    wire [15:0] mac_addr_hi;
    wire [7:0]  ipg_cfg;
    wire [11:0] max_len_cfg;
    wire [7:0]  slot_cfg;

    wire        ev_tx_done;
    wire        ev_tx_err;
    wire        ev_col;
    wire        ev_rx_done;
    wire        ev_rx_crc_err;
    wire        ev_rx_frame_err;
    wire        ev_rx_len_err;
    wire        ev_rx_ovf;

    gmii_mac_csr u_csr (
        .clk            (clk),
        .rst_n          (rst_n_clk),
        .paddr          (paddr),
        .pwrite         (pwrite),
        .psel           (psel),
        .penable        (penable),
        .pwdata         (pwdata),
        .prdata         (prdata),
        .pready         (pready),
        .pslverr        (pslverr),
        .tx_en          (tx_en),
        .rx_en          (rx_en),
        .full_duplex    (full_duplex),
        .promisc        (promisc),
        .crc_chk        (crc_chk),
        .tx_er_inject   (tx_er_inject),
        .mac_addr_lo    (mac_addr_lo),
        .mac_addr_hi    (mac_addr_hi),
        .ipg_cfg        (ipg_cfg),
        .max_len_cfg    (max_len_cfg),
        .slot_cfg       (slot_cfg),
        .ev_tx_done     (ev_tx_done),
        .ev_tx_err      (ev_tx_err),
        .ev_col         (ev_col),
        .ev_rx_done     (ev_rx_done),
        .ev_rx_crc_err  (ev_rx_crc_err),
        .ev_rx_frame_err(ev_rx_frame_err),
        .ev_rx_len_err  (ev_rx_len_err),
        .ev_rx_ovf      (ev_rx_ovf),
        .irq            (irq)
    );

    //------------------------------------------------------------------------
    // 跨时钟域：clk 域 -> rx_clk 域（单比特控制）
    //------------------------------------------------------------------------
    reg [2:0] rx_en_sy;
    reg [2:0] promisc_sy;
    reg [2:0] crc_chk_sy;

    always @(posedge rx_clk or negedge rst_n_rx) begin
        if (!rst_n_rx) begin
            rx_en_sy   <= 3'b000;
            promisc_sy <= 3'b000;
            crc_chk_sy <= 3'b111;
        end
        else begin
            rx_en_sy   <= {rx_en_sy[1:0],   rx_en};
            promisc_sy <= {promisc_sy[1:0], promisc};
            crc_chk_sy <= {crc_chk_sy[1:0], crc_chk};
        end
    end

    wire rx_en_r   = rx_en_sy[2];
    wire promisc_r = promisc_sy[2];
    wire crc_chk_r = crc_chk_sy[2];

    //------------------------------------------------------------------------
    // 跨时钟域：rx_clk 域 -> clk 域（CRS / COL）
    //------------------------------------------------------------------------
    reg [2:0] crs_sy;
    reg [2:0] col_sy;

    always @(posedge clk or negedge rst_n_clk) begin
        if (!rst_n_clk) begin
            crs_sy <= 3'b000;
            col_sy <= 3'b000;
        end
        else begin
            crs_sy <= {crs_sy[1:0], crs};
            col_sy <= {col_sy[1:0], col};
        end
    end

    wire crs_s = crs_sy[2];
    wire col_s = col_sy[2];

    //------------------------------------------------------------------------
    // 跨时钟域：接收事件 toggle -> clk 域单拍脉冲
    //------------------------------------------------------------------------
    wire ev_rx_done_tog;
    wire ev_rx_crc_err_tog;
    wire ev_rx_frame_err_tog;
    wire ev_rx_len_err_tog;
    wire ev_rx_ovf_tog;

    reg [2:0] done_sy;
    reg [2:0] crc_sy;
    reg [2:0] ferr_sy;
    reg [2:0] lerr_sy;
    reg [2:0] ovf_sy;

    always @(posedge clk or negedge rst_n_clk) begin
        if (!rst_n_clk) begin
            done_sy <= 3'b000;
            crc_sy  <= 3'b000;
            ferr_sy <= 3'b000;
            lerr_sy <= 3'b000;
            ovf_sy  <= 3'b000;
        end
        else begin
            done_sy <= {done_sy[1:0], ev_rx_done_tog};
            crc_sy  <= {crc_sy[1:0],  ev_rx_crc_err_tog};
            ferr_sy <= {ferr_sy[1:0], ev_rx_frame_err_tog};
            lerr_sy <= {lerr_sy[1:0], ev_rx_len_err_tog};
            ovf_sy  <= {ovf_sy[1:0],  ev_rx_ovf_tog};
        end
    end

    assign ev_rx_done      = done_sy[2] ^ done_sy[1];
    assign ev_rx_crc_err   = crc_sy[2]  ^ crc_sy[1];
    assign ev_rx_frame_err = ferr_sy[2] ^ ferr_sy[1];
    assign ev_rx_len_err   = lerr_sy[2] ^ lerr_sy[1];
    assign ev_rx_ovf       = ovf_sy[2]  ^ ovf_sy[1];

    //------------------------------------------------------------------------
    // 发送引擎
    //------------------------------------------------------------------------
    gmii_mac_tx u_tx (
        .clk          (clk),
        .rst_n        (rst_n_clk),
        .tx_en        (tx_en),
        .full_duplex  (full_duplex),
        .tx_er_inject (tx_er_inject),
        .ipg_cfg      (ipg_cfg),
        .slot_cfg     (slot_cfg),
        .crs_s        (crs_s),
        .col_s        (col_s),
        .tx_din       (tx_din),
        .tx_din_valid (tx_din_valid),
        .tx_din_ready (tx_din_ready),
        .tx_din_last  (tx_din_last),
        .gtx_d        (gtx_d),
        .gtx_en       (gtx_en),
        .gtx_er       (gtx_er),
        .ev_tx_done   (ev_tx_done),
        .ev_tx_err    (ev_tx_err),
        .ev_col       (ev_col)
    );

    //------------------------------------------------------------------------
    // 接收引擎
    //------------------------------------------------------------------------
    wire [47:0] mac_addr = {mac_addr_hi, mac_addr_lo};

    gmii_mac_rx u_rx (
        .rx_clk              (rx_clk),
        .rst_n               (rst_n_rx),
        .rx_en_s             (rx_en_r),
        .promisc_s           (promisc_r),
        .crc_chk_s           (crc_chk_r),
        .mac_addr            (mac_addr),
        .max_len_s           (max_len_cfg),
        .grx_d               (grx_d),
        .grx_dv              (grx_dv),
        .grx_er              (grx_er),
        .rx_dout             (rx_dout),
        .rx_dout_valid       (rx_dout_valid),
        .rx_dout_ready       (rx_dout_ready),
        .rx_dout_last        (rx_dout_last),
        .ev_rx_done_tog      (ev_rx_done_tog),
        .ev_rx_crc_err_tog   (ev_rx_crc_err_tog),
        .ev_rx_frame_err_tog (ev_rx_frame_err_tog),
        .ev_rx_len_err_tog   (ev_rx_len_err_tog),
        .ev_rx_ovf_tog       (ev_rx_ovf_tog)
    );

endmodule

`endif
