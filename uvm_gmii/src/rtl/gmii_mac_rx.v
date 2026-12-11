//============================================================================
//  File      : gmii_mac_rx.v
//  Brief     : GMII MAC 接收引擎（rx_clk 域，rx_clk 由 PHY 提供）
//              - 前导码 / SFD 检测：0x55 序列后出现 0xD5 即进入数据态；前导码中出现
//                其它字节或 SFD 之前 RX_DV 拉低均判为帧错误
//              - 4 字节延迟线分离数据与 FCS：数据字节送 CRC 并写入帧缓冲，帧尾 4 字节
//                作为 FCS 与本地 CRC 比较（CRC-32 反射多项式 0xEDB88320）
//              - 帧结束判定优先级：帧错误 > 长度错误 > CRC 错误 > 目的地址过滤 >
//                缓冲溢出；仅全部通过才提交主机
//              - 存储转发：整帧写入帧缓冲后才提交，丢弃帧不推进写指针，不影响已提交帧
//              - 主机侧通过描述符队列（每帧一项）按序读出，rx_dout_last 标记帧尾
//              - 事件以 toggle 形式输出，由顶层同步到 clk 域后转成单拍脉冲
//============================================================================
`ifndef GMII_MAC_RX__V
`define GMII_MAC_RX__V

`timescale 1ns/1ps

module gmii_mac_rx #(
    parameter integer BUF_AW  = 12,         // 4096 字节帧缓冲
    parameter integer DESC_AW = 3           // 8 个帧描述符
) (
    input  wire        rx_clk,
    input  wire        rst_n,

    input  wire        rx_en_s,              // 已同步到 rx_clk 域
    input  wire        promisc_s,
    input  wire        crc_chk_s,
    input  wire [47:0] mac_addr,            // 准静态配置，使用前需保持稳定
    input  wire [11:0] max_len_s,            // 准静态配置，使用前需保持稳定

    // GMII 接收信号
    input  wire [7:0]  grx_d,
    input  wire        grx_dv,
    input  wire        grx_er,

    // 主机侧接收字节流
    output wire [7:0]  rx_dout,
    output wire        rx_dout_valid,
    input  wire        rx_dout_ready,
    output wire        rx_dout_last,

    // 事件 toggle
    output reg         ev_rx_done_tog,
    output reg         ev_rx_crc_err_tog,
    output reg         ev_rx_frame_err_tog,
    output reg         ev_rx_len_err_tog,
    output reg         ev_rx_ovf_tog
);

    localparam integer BUF_DEPTH = 1 << BUF_AW;
    localparam integer PW        = BUF_AW + 1;
    localparam integer DESC_N    = 1 << DESC_AW;

    localparam [1:0] ST_IDLE = 2'd0,
                     ST_PRE  = 2'd1,
                     ST_DATA = 2'd2,
                     ST_DROP = 2'd3;

    //------------------------------------------------------------------------
    // 帧缓冲与描述符队列
    //------------------------------------------------------------------------
    reg [7:0]      rx_buf [0:BUF_DEPTH-1];
    reg [PW-1:0]   wr_ptr;                  // 已提交写指针
    reg [PW-1:0]   rd_ptr;                  // 主机读指针
    reg [12:0]     wr_off;                  // 当前帧内已写入的数据字节数

    reg [11:0]     desc_len [0:DESC_N-1];   // 各帧数据长度（不含 FCS）
    reg [DESC_AW:0] desc_wptr;
    reg [DESC_AW:0] desc_rptr;
    reg [DESC_AW:0] desc_cnt;
    reg [DESC_AW:0] desc_cnt_n;

    reg            rd_active;
    reg [11:0]     rd_off;
    reg [11:0]     rd_len;

    wire [PW-1:0]  used_w   = wr_ptr - rd_ptr;
    wire [PW:0]    need_w   = {1'b0, used_w} + {1'b0, wr_off} + 1'b1;
    wire           no_space = (need_w > BUF_DEPTH);
    wire [PW-1:0]  wr_addr  = wr_ptr + wr_off;

    wire [PW-1:0]  rd_addr  = rd_ptr + rd_off;

    assign rx_dout       = rx_buf[rd_addr[BUF_AW-1:0]];
    assign rx_dout_valid = rd_active;
    assign rx_dout_last  = rd_active && (rd_off == (rd_len - 12'd1));

    //------------------------------------------------------------------------
    // 帧组装寄存器
    //------------------------------------------------------------------------
    reg [1:0]  state;
    reg [3:0]  pre_cnt;
    reg [7:0]  fcs_buf [0:3];               // 4 字节延迟线（帧尾 4 字节即 FCS）
    reg [12:0] cnt;                         // 数据态已接收字节数（数据 + FCS）
    reg [31:0] crc;
    reg [47:0] da;
    reg [2:0]  da_idx;
    reg        pre_err;
    reg        err_seen;
    reg        ovf;

    //------------------------------------------------------------------------
    // 帧缓冲存储器写（单独成块、不带复位，便于综合推断为无复位存储器）
    //------------------------------------------------------------------------
    // 写使能：数据态、RX_DV 有效、已收字节数 >= 4 且剩余空间足够
    wire buf_wr_en = (state == ST_DATA) && grx_dv && (cnt >= 13'd4) && !no_space;

    always @(posedge rx_clk) begin
        if (buf_wr_en)
            rx_buf[wr_addr[BUF_AW-1:0]] <= fcs_buf[3];
    end

    //------------------------------------------------------------------------
    // 帧结束判定（组合）
    //------------------------------------------------------------------------
    wire [12:0] frame_total = cnt;
    wire [12:0] data_len    = (cnt >= 13'd4) ? (cnt - 13'd4) : 13'd0;
    wire        len_bad     = (cnt < 13'd5) || (frame_total < 13'd64) ||
                              (frame_total > {1'b0, max_len_s});
    wire [31:0] fcs_got     = {fcs_buf[0], fcs_buf[1], fcs_buf[2], fcs_buf[3]};
    wire        crc_bad     = crc_chk_s && (fcs_got != ~crc);
    wire        da_valid    = (data_len >= 13'd6);
    wire        da_match    = da_valid &&
                              ((da == mac_addr) || (da == 48'hFFFF_FFFF_FFFF));
    wire        da_accept   = promisc_s || da_match;

    //------------------------------------------------------------------------
    // 提交条件与描述符存储器写（单独成块、不带复位）
    //------------------------------------------------------------------------
    // 帧结束且全部判定通过、描述符队列未满（8 项）时提交主机
    wire commit_en = (state == ST_DATA) && !grx_dv && !pre_err && !err_seen &&
                     !len_bad && !crc_bad && da_accept && !ovf &&
                     (desc_cnt != DESC_N);

    always @(posedge rx_clk) begin
        if (commit_en)
            desc_len[desc_wptr[DESC_AW-1:0]] <= wr_off[11:0];
    end

    //------------------------------------------------------------------------
    // CRC-32（反射多项式 0xEDB88320）
    //------------------------------------------------------------------------
    function [31:0] crc32_byte;
        input [31:0] crc_in;
        input [7:0]  data;
        reg   [31:0] c;
        integer      i;
        begin
            c = crc_in ^ {24'h0, data};
            for (i = 0; i < 8; i = i + 1)
                c = c[0] ? ((c >> 1) ^ 32'hEDB8_8320) : (c >> 1);
            crc32_byte = c;
        end
    endfunction

    //------------------------------------------------------------------------
    // 接收引擎 + 主机读出（同一 always 块，保证 desc_cnt 单写者）
    //------------------------------------------------------------------------
    always @(posedge rx_clk or negedge rst_n) begin
        if (!rst_n) begin
            state               <= ST_IDLE;
            pre_cnt             <= 4'd0;
            fcs_buf[0]          <= 8'h00;
            fcs_buf[1]          <= 8'h00;
            fcs_buf[2]          <= 8'h00;
            fcs_buf[3]          <= 8'h00;
            cnt                 <= 13'd0;
            crc                 <= 32'hFFFF_FFFF;
            da                  <= 48'h0;
            da_idx              <= 3'd0;
            pre_err             <= 1'b0;
            err_seen            <= 1'b0;
            ovf                 <= 1'b0;
            wr_ptr              <= {PW{1'b0}};
            rd_ptr              <= {PW{1'b0}};
            wr_off              <= 13'd0;
            desc_wptr           <= {(DESC_AW+1){1'b0}};
            desc_rptr           <= {(DESC_AW+1){1'b0}};
            desc_cnt            <= {(DESC_AW+1){1'b0}};
            rd_active           <= 1'b0;
            rd_off              <= 12'd0;
            rd_len              <= 12'd0;
            ev_rx_done_tog      <= 1'b0;
            ev_rx_crc_err_tog   <= 1'b0;
            ev_rx_frame_err_tog <= 1'b0;
            ev_rx_len_err_tog   <= 1'b0;
            ev_rx_ovf_tog       <= 1'b0;
        end
        else begin
            desc_cnt_n = desc_cnt;

            //---------------- 主机读出侧 ----------------
            if (rd_active) begin
                if (rx_dout_ready) begin
                    if (rd_off == (rd_len - 12'd1)) begin
                        rd_active  <= 1'b0;
                        rd_ptr     <= rd_ptr + rd_len;
                        desc_rptr  <= desc_rptr + 1'b1;
                        desc_cnt_n = desc_cnt_n - 1'b1;
                    end
                    else begin
                        rd_off <= rd_off + 12'd1;
                    end
                end
            end
            else if (desc_cnt != {(DESC_AW+1){1'b0}}) begin
                rd_active <= 1'b1;
                rd_off    <= 12'd0;
                rd_len    <= desc_len[desc_rptr[DESC_AW-1:0]];
            end

            //---------------- 接收引擎 ----------------
            case (state)
                //--------------------------------------------------------
                ST_IDLE: begin
                    if (rx_en_s && grx_dv) begin
                        pre_cnt    <= 4'd0;
                        pre_err    <= 1'b0;
                        err_seen   <= 1'b0;
                        ovf        <= 1'b0;
                        cnt        <= 13'd0;
                        crc        <= 32'hFFFF_FFFF;
                        da         <= 48'h0;
                        da_idx     <= 3'd0;
                        wr_off     <= 13'd0;
                        fcs_buf[0] <= 8'h00;
                        fcs_buf[1] <= 8'h00;
                        fcs_buf[2] <= 8'h00;
                        fcs_buf[3] <= 8'h00;

                        if (grx_er) begin
                            err_seen <= 1'b1;
                            state    <= ST_DROP;
                        end
                        else if (grx_d == 8'hD5) begin
                            state <= ST_DATA;              // 无前导码直接出现 SFD
                        end
                        else if (grx_d != 8'h55) begin
                            pre_err <= 1'b1;
                            state   <= ST_DROP;
                        end
                        else begin
                            pre_cnt <= 4'd1;
                            state   <= ST_PRE;
                        end
                    end
                end

                //--------------------------------------------------------
                ST_PRE: begin
                    if (!grx_dv) begin
                        // SFD 之前 RX_DV 拉低：残帧
                        ev_rx_frame_err_tog <= ~ev_rx_frame_err_tog;
                        state               <= ST_IDLE;
                    end
                    else if (grx_er) begin
                        err_seen <= 1'b1;
                        state    <= ST_DROP;
                    end
                    else if (grx_d == 8'hD5) begin
                        state <= ST_DATA;
                    end
                    else if (grx_d != 8'h55) begin
                        pre_err <= 1'b1;
                        state   <= ST_DROP;
                    end
                    else begin
                        if (pre_cnt != 4'd15) pre_cnt <= pre_cnt + 4'd1;
                    end
                end

                //--------------------------------------------------------
                ST_DATA: begin
                    if (!grx_dv) begin
                        // 帧结束：按优先级判定
                        if (pre_err || err_seen) begin
                            ev_rx_frame_err_tog <= ~ev_rx_frame_err_tog;
                        end
                        else if (len_bad) begin
                            ev_rx_len_err_tog <= ~ev_rx_len_err_tog;
                        end
                        else if (crc_bad) begin
                            ev_rx_crc_err_tog <= ~ev_rx_crc_err_tog;
                        end
                        else if (!da_accept) begin
                            // 目的地址不匹配：静默丢弃，不计入错误统计
                        end
                        else if (ovf || (desc_cnt == DESC_N)) begin
                            ev_rx_ovf_tog <= ~ev_rx_ovf_tog;
                        end
                        else begin
                            // 描述符写入见上方独立 always 块
                            desc_wptr   <= desc_wptr + 1'b1;
                            wr_ptr      <= wr_ptr + wr_off;
                            desc_cnt_n  = desc_cnt_n + 1'b1;
                            ev_rx_done_tog <= ~ev_rx_done_tog;
                        end
                        state <= ST_IDLE;
                    end
                    else begin
                        if (grx_er) err_seen <= 1'b1;

                        // 4 字节延迟线移位
                        fcs_buf[3] <= fcs_buf[2];
                        fcs_buf[2] <= fcs_buf[1];
                        fcs_buf[1] <= fcs_buf[0];
                        fcs_buf[0] <= grx_d;

                        // 移出的最老字节（cnt >= 4 时）才是数据字节
                        if (cnt >= 13'd4) begin
                            crc <= crc32_byte(crc, fcs_buf[3]);
                            if (da_idx < 3'd6) begin
                                da[da_idx*8 +: 8] <= fcs_buf[3];
                                da_idx <= da_idx + 3'd1;
                            end
                            if (no_space) begin
                                ovf <= 1'b1;
                            end
                            else begin
                                wr_off <= wr_off + 13'd1;   // 数据写入见上方独立 always 块
                            end
                        end
                        cnt <= cnt + 13'd1;
                    end
                end

                //--------------------------------------------------------
                ST_DROP: begin
                    if (!grx_dv) begin
                        ev_rx_frame_err_tog <= ~ev_rx_frame_err_tog;
                        state               <= ST_IDLE;
                    end
                end

                default: state <= ST_IDLE;
            endcase

            desc_cnt <= desc_cnt_n;
        end
    end

endmodule

`endif
