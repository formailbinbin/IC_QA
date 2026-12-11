//============================================================================
//  File      : gmii_mac_tx.v
//  Brief     : GMII MAC 发送引擎（clk = GT_CLK 域）
//              - 主机侧字节流经内部 FIFO 缓存，整帧到齐（last 标记）后才启动发送，
//                保证 TX_EN 一旦拉高即连续发送，不会因主机断流产生欠载
//              - 帧封装：7 字节前导码 0x55 + SFD 0xD5 + 数据 + 4 字节 FCS（CRC-32，
//                反射多项式 0xEDB88320，取反后低字节先发）
//              - 帧间间隙 IPG 由 CSR 配置，硬件下限 8 字节周期
//              - 半双工：IDLE 阶段载波侦听（CRS 有效则推迟发送）；发送期间检测到
//                COL 则发 32 位 jam 码、按截断二进制指数退避后重传；同一帧第 16 次
//                冲突判定为过度冲突，置 TX_ERR 并丢弃该帧
//              - 冲突重传通过回滚 FIFO 读指针实现，不额外复制帧数据
//============================================================================
`ifndef GMII_MAC_TX__V
`define GMII_MAC_TX__V

`timescale 1ns/1ps

module gmii_mac_tx #(
    parameter integer FIFO_AW = 12          // 4096 字节发送 FIFO
) (
    input  wire        clk,
    input  wire        rst_n,

    input  wire        tx_en,
    input  wire        full_duplex,
    input  wire        tx_er_inject,
    input  wire [7:0]  ipg_cfg,
    input  wire [7:0]  slot_cfg,
    input  wire        crs_s,                // 已同步到 clk 域的载波
    input  wire        col_s,                // 已同步到 clk 域的冲突

    // 主机侧发送字节流
    input  wire [7:0]  tx_din,
    input  wire        tx_din_valid,
    output wire        tx_din_ready,
    input  wire        tx_din_last,

    // GMII 发送信号
    output reg  [7:0]  gtx_d,
    output reg         gtx_en,
    output reg         gtx_er,

    // 事件脉冲
    output reg         ev_tx_done,
    output reg         ev_tx_err,
    output reg         ev_col
);

    localparam integer DEPTH = 1 << FIFO_AW;
    localparam integer PW    = FIFO_AW + 1;

    localparam [3:0] ST_IDLE  = 4'd0,
                     ST_PRE   = 4'd1,
                     ST_SFD   = 4'd2,
                     ST_DATA  = 4'd3,
                     ST_FCS   = 4'd4,
                     ST_JAM   = 4'd5,
                     ST_BO    = 4'd6,
                     ST_DRAIN = 4'd7,
                     ST_IFG   = 4'd8;

    //------------------------------------------------------------------------
    // 发送 FIFO：{last, data}，整帧到齐后才允许启动发送
    //------------------------------------------------------------------------
    reg [8:0]    fifo [0:DEPTH-1];
    reg [PW-1:0] wr_ptr;
    reg [PW-1:0] rd_ptr;
    reg [15:0]   wr_last_cnt;               // 已写入的 last 标记数
    reg [15:0]   rd_last_cnt;               // 已退役（发送完成 / 丢弃）的帧数

    wire [PW-1:0] used        = wr_ptr - rd_ptr;
    wire          fifo_full   = (used == DEPTH);
    wire          fifo_empty  = (used == {PW{1'b0}});
    wire [8:0]    rd_data     = fifo[rd_ptr[FIFO_AW-1:0]];
    wire [15:0]   frame_cnt   = wr_last_cnt - rd_last_cnt;

    assign tx_din_ready = tx_en && !fifo_full;

    wire wr_fire = tx_din_valid && tx_din_ready;

    // 存储器写单独成块、不带复位，便于综合推断为无复位存储器
    always @(posedge clk) begin
        if (wr_fire)
            fifo[wr_ptr[FIFO_AW-1:0]] <= {tx_din_last, tx_din};
    end

    //------------------------------------------------------------------------
    // 参数钳位与退避随机数
    //------------------------------------------------------------------------
    wire [7:0] ipg_eff  = (ipg_cfg  < 8'd8) ? 8'd8  : ipg_cfg;
    wire [7:0] slot_eff = (slot_cfg == 8'd0) ? 8'd1  : slot_cfg;

    reg [15:0] lfsr;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) lfsr <= 16'hACE1;
        else        lfsr <= {lfsr[14:0], lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]};
    end

    //------------------------------------------------------------------------
    // 状态机寄存器
    //------------------------------------------------------------------------
    reg [3:0]    state;
    reg [2:0]    pre_cnt;
    reg [1:0]    fcs_cnt;
    reg [1:0]    jam_cnt;
    reg [7:0]    ifg_cnt;
    reg [9:0]    bo_slots;
    reg [7:0]    bo_bytes;
    reg [4:0]    attempt;                   // 本帧已发生的冲突次数
    reg [31:0]   crc;
    reg [PW-1:0] rd_snap;                   // 本帧起始读指针（冲突重传回滚点）
    reg [12:0]   len;                       // 本帧已发送数据字节数

    wire collision = !full_duplex && col_s &&
                     ((state == ST_PRE) || (state == ST_SFD) ||
                      (state == ST_DATA) || (state == ST_FCS));

    wire [9:0] bo_mask = (attempt >= 5'd10) ? 10'h3FF :
                         ((10'd1 << attempt) - 10'd1);
    wire [9:0] bo_rand = lfsr[9:0] & bo_mask;

    //------------------------------------------------------------------------
    // CRC-32（反射多项式 0xEDB88320），FCS = ~crc，低字节先发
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
    // 主状态机
    //------------------------------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state       <= ST_IDLE;
            pre_cnt     <= 3'd0;
            fcs_cnt     <= 2'd0;
            jam_cnt     <= 2'd0;
            ifg_cnt     <= 8'd0;
            bo_slots    <= 10'd0;
            bo_bytes    <= 8'd0;
            attempt     <= 5'd0;
            crc         <= 32'hFFFF_FFFF;
            rd_snap     <= {PW{1'b0}};
            len         <= 13'd0;
            wr_ptr      <= {PW{1'b0}};
            rd_ptr      <= {PW{1'b0}};
            wr_last_cnt <= 16'd0;
            rd_last_cnt <= 16'd0;
            gtx_d       <= 8'h00;
            gtx_en      <= 1'b0;
            gtx_er      <= 1'b0;
            ev_tx_done  <= 1'b0;
            ev_tx_err   <= 1'b0;
            ev_col      <= 1'b0;
        end
        else begin
            // 单拍脉冲与默认电平
            ev_tx_done <= 1'b0;
            ev_tx_err  <= 1'b0;
            ev_col     <= 1'b0;
            gtx_en     <= 1'b0;
            gtx_er     <= 1'b0;

            //---------------- FIFO 写侧指针与帧计数（数据写见上方独立 always 块） ----------------
            if (wr_fire) begin
                wr_ptr <= wr_ptr + 1'b1;
                if (tx_din_last) wr_last_cnt <= wr_last_cnt + 16'd1;
            end

            //---------------- 冲突处理（半双工） ----------------
            if (collision) begin
                ev_col <= 1'b1;
                rd_ptr <= rd_snap;                 // 回滚读指针以便重传
                if (attempt == 5'd15) begin
                    // 第 16 次冲突：过度冲突，丢弃本帧（TX_EN 拉低）
                    ev_tx_err <= 1'b1;
                    state     <= ST_DRAIN;
                end
                else begin
                    // 保持 TX_EN 有效，直接转入 jam 码发送
                    gtx_en  <= 1'b1;
                    attempt <= attempt + 5'd1;
                    jam_cnt <= 2'd0;
                    state   <= ST_JAM;
                end
            end
            else begin
                case (state)
                    //----------------------------------------------------
                    ST_IDLE: begin
                        if (tx_en && (frame_cnt != 16'd0) &&
                            (full_duplex || !crs_s)) begin
                            rd_snap <= rd_ptr;
                            crc     <= 32'hFFFF_FFFF;
                            len     <= 13'd0;
                            pre_cnt <= 3'd0;
                            state   <= ST_PRE;
                        end
                    end

                    //----------------------------------------------------
                    ST_PRE: begin
                        gtx_en <= 1'b1;
                        gtx_d  <= 8'h55;
                        if (pre_cnt == 3'd6) state   <= ST_SFD;
                        else                 pre_cnt <= pre_cnt + 3'd1;
                    end

                    //----------------------------------------------------
                    ST_SFD: begin
                        gtx_en <= 1'b1;
                        gtx_d  <= 8'hD5;
                        state  <= ST_DATA;
                    end

                    //----------------------------------------------------
                    ST_DATA: begin
                        gtx_en <= 1'b1;
                        if (fifo_empty) begin
                            // 欠载保护：正常不会发生（整帧到齐后才启动）
                            gtx_er    <= 1'b1;
                            ev_tx_err <= 1'b1;
                            state     <= ST_DRAIN;
                        end
                        else begin
                            gtx_d  <= rd_data[7:0];
                            crc    <= crc32_byte(crc, rd_data[7:0]);
                            rd_ptr <= rd_ptr + 1'b1;
                            len    <= len + 13'd1;
                            if (rd_data[8]) begin
                                fcs_cnt <= 2'd0;
                                state   <= ST_FCS;
                            end
                        end
                    end

                    //----------------------------------------------------
                    ST_FCS: begin
                        gtx_en <= 1'b1;
                        case (fcs_cnt)
                            2'd0   : gtx_d <= ~crc[7:0];
                            2'd1   : gtx_d <= ~crc[15:8];
                            2'd2   : gtx_d <= ~crc[23:16];
                            default: gtx_d <= ~crc[31:24];
                        endcase
                        if (tx_er_inject) gtx_er <= 1'b1;

                        if (fcs_cnt == 2'd3) begin
                            ev_tx_done  <= 1'b1;
                            attempt     <= 5'd0;
                            rd_last_cnt <= rd_last_cnt + 16'd1;
                            ifg_cnt     <= ipg_eff - 8'd1;
                            state       <= ST_IFG;
                        end
                        else begin
                            fcs_cnt <= fcs_cnt + 2'd1;
                        end
                    end

                    //----------------------------------------------------
                    ST_JAM: begin
                        gtx_en <= 1'b1;
                        gtx_d  <= 8'hFF;                // 32 位 jam 码
                        if (jam_cnt == 2'd3) begin
                            bo_slots <= bo_rand;
                            bo_bytes <= 8'd0;
                            state    <= ST_BO;
                        end
                        else begin
                            jam_cnt <= jam_cnt + 2'd1;
                        end
                    end

                    //----------------------------------------------------
                    ST_BO: begin
                        if ((bo_slots == 10'd0) && (bo_bytes == 8'd0)) begin
                            ifg_cnt <= ipg_eff - 8'd1;
                            state   <= ST_IFG;
                        end
                        else if (bo_bytes == 8'd0) begin
                            bo_slots <= bo_slots - 10'd1;
                            bo_bytes <= slot_eff - 8'd1;
                        end
                        else begin
                            bo_bytes <= bo_bytes - 8'd1;
                        end
                    end

                    //----------------------------------------------------
                    ST_DRAIN: begin
                        // 丢弃当前帧：读指针已回滚到帧首，读到 last 标记即退役
                        if (fifo_empty) begin
                            attempt     <= 5'd0;
                            rd_last_cnt <= rd_last_cnt + 16'd1;
                            ifg_cnt     <= ipg_eff - 8'd1;
                            state       <= ST_IFG;
                        end
                        else begin
                            rd_ptr <= rd_ptr + 1'b1;
                            if (rd_data[8]) begin
                                attempt     <= 5'd0;
                                rd_last_cnt <= rd_last_cnt + 16'd1;
                                ifg_cnt     <= ipg_eff - 8'd1;
                                state       <= ST_IFG;
                            end
                        end
                    end

                    //----------------------------------------------------
                    ST_IFG: begin
                        if (ifg_cnt <= 8'd1) state   <= ST_IDLE;
                        else                 ifg_cnt <= ifg_cnt - 8'd1;
                    end

                    default: state <= ST_IDLE;
                endcase
            end
        end
    end

endmodule

`endif
