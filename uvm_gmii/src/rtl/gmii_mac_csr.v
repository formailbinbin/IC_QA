//============================================================================
//  File      : gmii_mac_csr.v
//  Brief     : GMII MAC 的 APB 从机 + 寄存器实体
//              - 零等待周期（pready 恒为 1），读写均为单拍完成
//              - 未映射地址 / 非字对齐地址返回 PSLVERR，且不产生寄存器副作用
//              - STATUS 为 W1C 粘性状态位，事件脉冲置位优先于写清
//  Registers :
//    0x00 CTRL      [0] TX_EN  [1] RX_EN  [2] FULL_DUPLEX  [3] PROMISC
//                   [4] CRC_CHK  [5] TX_ER_INJECT  [7] IRQ_EN
//    0x04 STATUS    [0] TX_DONE  [1] TX_ERR  [2] RX_DONE  [3] RX_CRC_ERR
//                   [4] RX_FRAME_ERR  [5] RX_LEN_ERR  [6] RX_OVF  [7] TX_COL   (W1C)
//    0x08 ADDR_LO   目的地址过滤用 MAC 地址低 4 字节（DA[0] 在 [7:0]）
//    0x0C ADDR_HI   目的地址过滤用 MAC 地址高 2 字节（DA[4] 在 [7:0]）
//    0x10 IPG       帧间间隙（字节周期），复位 12，硬件下限 8
//    0x14 MAX_LEN   接收帧总长上限（数据 + FCS），复位 1518
//    0x18 SLOT      冲突退避时隙长度（字节周期），复位 64，硬件下限 1
//    0x1C CNT_CLR   [0] 写 1 清零全部统计计数器（自清零）
//    0x20 TX_CNT    成功发送帧计数
//    0x24 RX_CNT    成功接收（已提交主机）帧计数
//    0x28 ERR_CNT   接收错误丢弃帧计数（CRC / 帧错误 / 长度 / 溢出）
//    0x2C COL_CNT   冲突次数计数
//    0x30 VERSION   只读版本号 0x474D0100
//============================================================================
`ifndef GMII_MAC_CSR__V
`define GMII_MAC_CSR__V

`timescale 1ns/1ps

module gmii_mac_csr (
    input  wire        clk,
    input  wire        rst_n,

    // APB 从机接口
    input  wire [7:0]  paddr,
    input  wire        pwrite,
    input  wire        psel,
    input  wire        penable,
    input  wire [31:0] pwdata,
    output reg  [31:0] prdata,
    output wire        pready,
    output wire        pslverr,

    // 配置输出
    output reg         tx_en,
    output reg         rx_en,
    output reg         full_duplex,
    output reg         promisc,
    output reg         crc_chk,
    output reg         tx_er_inject,
    output reg  [31:0] mac_addr_lo,
    output reg  [15:0] mac_addr_hi,
    output reg  [7:0]  ipg_cfg,
    output reg  [11:0] max_len_cfg,
    output reg  [7:0]  slot_cfg,

    // 事件脉冲（clk 域单拍）
    input  wire        ev_tx_done,
    input  wire        ev_tx_err,
    input  wire        ev_col,
    input  wire        ev_rx_done,
    input  wire        ev_rx_crc_err,
    input  wire        ev_rx_frame_err,
    input  wire        ev_rx_len_err,
    input  wire        ev_rx_ovf,

    output wire        irq
);

    localparam [7:0] REG_CTRL    = 8'h00;
    localparam [7:0] REG_STATUS  = 8'h04;
    localparam [7:0] REG_ADDR_LO = 8'h08;
    localparam [7:0] REG_ADDR_HI = 8'h0C;
    localparam [7:0] REG_IPG     = 8'h10;
    localparam [7:0] REG_MAXLEN  = 8'h14;
    localparam [7:0] REG_SLOT    = 8'h18;
    localparam [7:0] REG_CNT_CLR = 8'h1C;
    localparam [7:0] REG_TX_CNT  = 8'h20;
    localparam [7:0] REG_RX_CNT  = 8'h24;
    localparam [7:0] REG_ERR_CNT = 8'h28;
    localparam [7:0] REG_COL_CNT = 8'h2C;
    localparam [7:0] REG_VERSION = 8'h30;

    localparam [31:0] MAC_VERSION = 32'h474D_0100;

    // STATUS 位定义
    localparam integer ST_TX_DONE      = 0;
    localparam integer ST_TX_ERR       = 1;
    localparam integer ST_RX_DONE      = 2;
    localparam integer ST_RX_CRC_ERR   = 3;
    localparam integer ST_RX_FRAME_ERR = 4;
    localparam integer ST_RX_LEN_ERR   = 5;
    localparam integer ST_RX_OVF       = 6;
    localparam integer ST_TX_COL       = 7;

    reg [7:0]  status;
    reg [31:0] tx_cnt;
    reg [31:0] rx_cnt;
    reg [31:0] err_cnt;
    reg [31:0] col_cnt;
    reg        irq_en;                    // 中断使能（仅内部使用）

    //------------------------------------------------------------------------
    // APB 访问译码
    //------------------------------------------------------------------------
    wire access = psel && penable;
    wire wr     = access &&  pwrite;
    wire rd     = access && !pwrite;

    wire addr_hit = (paddr[1:0] == 2'b00) &&
                    ((paddr == REG_CTRL)    || (paddr == REG_STATUS)  ||
                     (paddr == REG_ADDR_LO) || (paddr == REG_ADDR_HI) ||
                     (paddr == REG_IPG)     || (paddr == REG_MAXLEN)  ||
                     (paddr == REG_SLOT)    || (paddr == REG_CNT_CLR) ||
                     (paddr == REG_TX_CNT)  || (paddr == REG_RX_CNT)  ||
                     (paddr == REG_ERR_CNT) || (paddr == REG_COL_CNT) ||
                     (paddr == REG_VERSION));

    assign pready  = 1'b1;
    assign pslverr = access && !addr_hit;

    // 读数据（组合输出，零等待周期下在访问拍即有效）
    always @(*) begin
        prdata = 32'h0;
        if (rd && addr_hit) begin
            case (paddr)
                REG_CTRL   : prdata = {24'h0, irq_en, 1'b0, tx_er_inject,
                                       crc_chk, promisc, full_duplex, rx_en, tx_en};
                REG_STATUS : prdata = {24'h0, status};
                REG_ADDR_LO: prdata = mac_addr_lo;
                REG_ADDR_HI: prdata = {16'h0, mac_addr_hi};
                REG_IPG    : prdata = {24'h0, ipg_cfg};
                REG_MAXLEN : prdata = {20'h0, max_len_cfg};
                REG_SLOT   : prdata = {24'h0, slot_cfg};
                REG_TX_CNT : prdata = tx_cnt;
                REG_RX_CNT : prdata = rx_cnt;
                REG_ERR_CNT: prdata = err_cnt;
                REG_COL_CNT: prdata = col_cnt;
                REG_VERSION: prdata = MAC_VERSION;
                default    : prdata = 32'h0;
            endcase
        end
    end

    //------------------------------------------------------------------------
    // STATUS 次态：W1C 写清与事件置位同拍时，置位优先（不丢事件）
    //------------------------------------------------------------------------
    reg [7:0] status_n;

    always @(*) begin
        status_n = status;
        if (wr && (paddr == REG_STATUS))
            status_n = status & ~pwdata[7:0];
        if (ev_tx_done)      status_n[ST_TX_DONE]      = 1'b1;
        if (ev_tx_err)       status_n[ST_TX_ERR]       = 1'b1;
        if (ev_rx_done)      status_n[ST_RX_DONE]      = 1'b1;
        if (ev_rx_crc_err)   status_n[ST_RX_CRC_ERR]   = 1'b1;
        if (ev_rx_frame_err) status_n[ST_RX_FRAME_ERR] = 1'b1;
        if (ev_rx_len_err)   status_n[ST_RX_LEN_ERR]   = 1'b1;
        if (ev_rx_ovf)       status_n[ST_RX_OVF]       = 1'b1;
        if (ev_col)          status_n[ST_TX_COL]       = 1'b1;
    end

    wire cnt_clr = wr && (paddr == REG_CNT_CLR) && pwdata[0];

    //------------------------------------------------------------------------
    // 寄存器实体
    //------------------------------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tx_en        <= 1'b0;
            rx_en        <= 1'b0;
            full_duplex  <= 1'b0;
            promisc      <= 1'b0;
            crc_chk      <= 1'b1;
            tx_er_inject <= 1'b0;
            irq_en       <= 1'b0;
            mac_addr_lo  <= 32'h0;
            mac_addr_hi  <= 16'h0;
            ipg_cfg      <= 8'd12;
            max_len_cfg  <= 12'd1518;
            slot_cfg     <= 8'd64;
            status       <= 8'h0;
            tx_cnt       <= 32'h0;
            rx_cnt       <= 32'h0;
            err_cnt      <= 32'h0;
            col_cnt      <= 32'h0;
        end
        else begin
            status <= status_n;

            if (cnt_clr) begin
                tx_cnt  <= 32'h0;
                rx_cnt  <= 32'h0;
                err_cnt <= 32'h0;
                col_cnt <= 32'h0;
            end
            else begin
                if (ev_tx_done) tx_cnt <= tx_cnt + 32'd1;
                if (ev_rx_done) rx_cnt <= rx_cnt + 32'd1;
                if (ev_rx_crc_err || ev_rx_frame_err || ev_rx_len_err || ev_rx_ovf)
                    err_cnt <= err_cnt + 32'd1;
                if (ev_col) col_cnt <= col_cnt + 32'd1;
            end

            if (wr && addr_hit) begin
                case (paddr)
                    REG_CTRL: begin
                        tx_en        <= pwdata[0];
                        rx_en        <= pwdata[1];
                        full_duplex  <= pwdata[2];
                        promisc      <= pwdata[3];
                        crc_chk      <= pwdata[4];
                        tx_er_inject <= pwdata[5];
                        irq_en       <= pwdata[7];
                    end
                    REG_ADDR_LO: mac_addr_lo <= pwdata;
                    REG_ADDR_HI: mac_addr_hi <= pwdata[15:0];
                    REG_IPG    : ipg_cfg     <= pwdata[7:0];
                    REG_MAXLEN : max_len_cfg <= pwdata[11:0];
                    REG_SLOT   : slot_cfg    <= pwdata[7:0];
                    default    : ;
                endcase
            end
        end
    end

    // 电平中断：任一粘性状态位置位且 IRQ_EN 打开即拉高
    assign irq = irq_en && (status != 8'h0);

endmodule

`endif
