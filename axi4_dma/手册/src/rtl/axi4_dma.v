//============================================================================
//  File      : axi4_dma.v
//  Brief     : 单通道 AXI4 DMA（读 / 写双引擎并行 + FIFO 解耦 + 4KB 拆分）
//              - CSR 口：实例化 axi4_dma_csr（AXI4-Lite 从机，寄存器实体）
//              - 读引擎：AR -> R 收一整笔突发，逐 beat 压入 FIFO
//              - 写引擎：从 FIFO 取数 -> AW -> W -> B，与读引擎并行工作
//              - 每笔突发按 4KB 边界自动裁剪，保证不跨页
//  说明 :
//    读引擎只把「整笔成功完成的突发」计入 ready_cnt，写引擎发起的突发长度
//    不超过 ready_cnt，因此读错误时不会把半笔数据写出去；出错后两引擎各自
//    收尾，再 flush FIFO 并置 ERR。
//============================================================================
module axi4_dma #(
    parameter integer AW         = 12,
    parameter integer DW         = 32,
    parameter integer IDW        = 4,
    parameter integer FIFO_DEPTH = 32
) (
    input  wire            ACLK,
    input  wire            ARESETn,

    //------------------------------------------------------------------------
    // AXI4-Lite CSR slave
    //------------------------------------------------------------------------
    input  wire [AW-1:0]   s_AWADDR,
    input  wire            s_AWVALID,
    output wire            s_AWREADY,
    input  wire [DW-1:0]   s_WDATA,
    input  wire [DW/8-1:0] s_WSTRB,
    input  wire            s_WVALID,
    output wire            s_WREADY,
    output wire [1:0]      s_BRESP,
    output wire            s_BVALID,
    input  wire            s_BREADY,
    input  wire [AW-1:0]   s_ARADDR,
    input  wire            s_ARVALID,
    output wire            s_ARREADY,
    output wire [DW-1:0]   s_RDATA,
    output wire [1:0]      s_RRESP,
    output wire            s_RVALID,
    input  wire            s_RREADY,

    //------------------------------------------------------------------------
    // AXI4 master（搬运口）
    //------------------------------------------------------------------------
    // 写地址通道
    output wire [IDW-1:0]  m_AWID,
    output wire [AW-1:0]   m_AWADDR,
    output wire [7:0]      m_AWLEN,
    output wire [2:0]      m_AWSIZE,
    output wire [1:0]      m_AWBURST,
    output wire            m_AWLOCK,
    output wire [3:0]      m_AWCACHE,
    output wire [2:0]      m_AWPROT,
    output wire [3:0]      m_AWQOS,
    output wire [3:0]      m_AWREGION,
    output wire            m_AWVALID,
    input  wire            m_AWREADY,
    // 写数据通道
    output wire [DW-1:0]   m_WDATA,
    output wire [DW/8-1:0] m_WSTRB,
    output wire            m_WLAST,
    output wire            m_WVALID,
    input  wire            m_WREADY,
    // 写响应通道
    input  wire [IDW-1:0]  m_BID,
    input  wire [1:0]      m_BRESP,
    input  wire            m_BVALID,
    output wire            m_BREADY,
    // 读地址通道
    output wire [IDW-1:0]  m_ARID,
    output wire [AW-1:0]   m_ARADDR,
    output wire [7:0]      m_ARLEN,
    output wire [2:0]      m_ARSIZE,
    output wire [1:0]      m_ARBURST,
    output wire            m_ARLOCK,
    output wire [3:0]      m_ARCACHE,
    output wire [2:0]      m_ARPROT,
    output wire [3:0]      m_ARQOS,
    output wire [3:0]      m_ARREGION,
    output wire            m_ARVALID,
    input  wire            m_ARREADY,
    // 读数据通道
    input  wire [IDW-1:0]  m_RID,
    input  wire [DW-1:0]   m_RDATA,
    input  wire [1:0]      m_RRESP,
    input  wire            m_RLAST,
    input  wire            m_RVALID,
    output wire            m_RREADY,

    output wire            irq
);

    localparam integer BEAT_BYTES = DW / 8;
    localparam integer LOG2B      = $clog2(BEAT_BYTES);
    localparam integer CNT_W      = $clog2(FIFO_DEPTH + 1);
    localparam integer PAGE_BYTES = 4096;

    localparam [1:0] RESP_OKAY   = 2'b00;

    localparam [2:0] S_IDLE  = 3'd0;
    localparam [2:0] S_RUN   = 3'd1;
    localparam [2:0] S_ABORT = 3'd2;

    localparam [2:0] R_IDLE = 3'd0;
    localparam [2:0] R_AR   = 3'd1;
    localparam [2:0] R_DATA = 3'd2;

    localparam [2:0] W_IDLE = 3'd0;
    localparam [2:0] W_AW   = 3'd1;
    localparam [2:0] W_W    = 3'd2;
    localparam [2:0] W_B    = 3'd3;

    // 取三个 32 位无符号数的最小值
    function [31:0] f_min3;
        input [31:0] a;
        input [31:0] b;
        input [31:0] c;
        begin
            f_min3 = (a < b) ? ((a < c) ? a : c)
                             : ((b < c) ? b : c);
        end
    endfunction

    function [31:0] f_min2;
        input [31:0] a;
        input [31:0] b;
        begin
            f_min2 = (a < b) ? a : b;
        end
    endfunction

    function [31:0] f_min4;
        input [31:0] a;
        input [31:0] b;
        input [31:0] c;
        input [31:0] d;
        begin
            f_min4 = f_min2(f_min2(a, b), f_min2(c, d));
        end
    endfunction

    //------------------------------------------------------------------------
    // 控制 / 状态
    //------------------------------------------------------------------------
    reg [2:0]  st;

    // 读引擎
    reg [2:0]  rd_st;
    reg [AW-1:0] rd_addr;     // 字节地址
    reg [AW-2:0] rd_left;     // 剩余 beat 数
    reg [4:0]  rd_beats;      // 本笔突发 beat 数
    reg [4:0]  rd_cnt;        // 本笔突发内已收 beat 数
    reg        rd_err_seen;   // 本笔突发内已出现非 OKAY 响应

    // 写引擎
    reg [2:0]  wr_st;
    reg [AW-1:0] wr_addr;
    reg [AW-2:0] wr_left;
    reg [4:0]  wr_beats;
    reg [4:0]  wr_cnt;

    // FIFO 中「属于已成功完成读突发」的 beat 数
    reg [CNT_W-1:0] ready_cnt;

    // CSR 接口
    wire [AW-2:0] cfg_src;
    wire [AW-2:0] cfg_dst;
    wire [AW-2:0] cfg_len;
    wire [4:0]    cfg_burst;
    wire          start;

    reg           set_done_p;
    reg           set_err_p;
    (* keep = "true" *) reg done_pulse;

    //------------------------------------------------------------------------
    // FIFO
    //------------------------------------------------------------------------
    wire                  fifo_wr_en;
    wire [DW-1:0]         fifo_wr_data;
    wire                  fifo_rd_en;
    wire [DW-1:0]         fifo_rd_data;
    wire                  fifo_empty;
    wire [CNT_W-1:0]      fifo_count;
    wire                  fifo_flush;

    axi4_dma_fifo #(
        .WIDTH (DW),
        .DEPTH (FIFO_DEPTH)
    ) u_fifo (
        .ACLK    (ACLK),
        .ARESETn (ARESETn),
        .flush   (fifo_flush),
        .wr_en   (fifo_wr_en),
        .wr_data (fifo_wr_data),
        .rd_en   (fifo_rd_en),
        .rd_data (fifo_rd_data),
        .empty   (fifo_empty),
        .full    (),
        .count   (fifo_count)
    );

    //------------------------------------------------------------------------
    // 突发长度计算（BURST 上限、剩余量、4KB 页内余量）
    //------------------------------------------------------------------------
    wire [31:0] burst_max   = (cfg_burst == 5'd0) ? 32'd1 :
                              ((cfg_burst > 5'd16) ? 32'd16 : {27'd0, cfg_burst});
    wire [11:0] rd_page_off = rd_addr[11:0];
    wire [31:0] rd_page_beats = (PAGE_BYTES - rd_page_off) >> LOG2B;
    wire [11:0] wr_page_off = wr_addr[11:0];
    wire [31:0] wr_page_beats = (PAGE_BYTES - wr_page_off) >> LOG2B;

    wire [31:0] rd_left_n  = rd_left;
    wire [31:0] wr_left_n  = wr_left;
    wire [31:0] ready_n    = ready_cnt;
    wire [31:0] cnt_n      = fifo_count;

    wire [31:0] rd_burst_n = f_min3(burst_max, rd_left_n, rd_page_beats);
    wire [31:0] wr_burst_n = f_min4(burst_max, wr_left_n, wr_page_beats, ready_n);
    wire [4:0]  rd_burst   = rd_burst_n[4:0];
    wire [4:0]  wr_burst   = wr_burst_n[4:0];

    //------------------------------------------------------------------------
    // 响应/完成事件
    //------------------------------------------------------------------------
    wire rd_burst_ok = (rd_st == R_DATA) && m_RVALID && m_RLAST &&
                       !rd_err_seen && (m_RRESP == RESP_OKAY);
    wire rd_err_evt  = (rd_st == R_DATA) && m_RVALID && m_RLAST &&
                       (rd_err_seen || (m_RRESP != RESP_OKAY));
    wire wr_pop      = (wr_st == W_W) && m_WVALID && m_WREADY;
    wire wr_err_evt  = (wr_st == W_B) && m_BVALID && m_BREADY &&
                       (m_BRESP != RESP_OKAY);

    //------------------------------------------------------------------------
    // 主状态机 + 完成 / 错误脉冲
    //------------------------------------------------------------------------
    always @(posedge ACLK or negedge ARESETn) begin
        if (!ARESETn) begin
            st         <= S_IDLE;
            set_done_p <= 1'b0;
            set_err_p  <= 1'b0;
            done_pulse <= 1'b0;
        end
        else begin
            set_done_p <= 1'b0;
            set_err_p  <= 1'b0;
            done_pulse <= 1'b0;

            case (st)
                S_IDLE: begin
                    if (start) begin
                        if (cfg_len == {(AW-1){1'b0}}) begin
                            // 零长搬运：直接完成，不占用总线
                            set_done_p <= 1'b1;
                            done_pulse <= 1'b1;
                        end
                        else begin
                            st <= S_RUN;
                        end
                    end
                end

                S_RUN: begin
                    if (rd_err_evt || wr_err_evt) begin
                        st <= S_ABORT;
                    end
                    else if ((rd_left == {(AW-1){1'b0}}) &&
                             (wr_left == {(AW-1){1'b0}}) &&
                             (rd_st == R_IDLE) && (wr_st == W_IDLE) &&
                             (ready_cnt == {CNT_W{1'b0}}) &&
                             (fifo_count == {CNT_W{1'b0}})) begin
                        set_done_p <= 1'b1;
                        done_pulse <= 1'b1;
                        st         <= S_IDLE;
                    end
                end

                S_ABORT: begin
                    // 等两引擎收尾、FIFO 清空后报错
                    if ((rd_st == R_IDLE) && (wr_st == W_IDLE) &&
                        (fifo_count == {CNT_W{1'b0}})) begin
                        set_err_p <= 1'b1;
                        st        <= S_IDLE;
                    end
                end

                default: st <= S_IDLE;
            endcase
        end
    end

    // FIFO 清空：仅在 abort 且两引擎都空闲时进行
    assign fifo_flush = (st == S_ABORT) && (rd_st == R_IDLE) &&
                        (wr_st == W_IDLE) && (fifo_count != {CNT_W{1'b0}});

    //------------------------------------------------------------------------
    // ready_cnt：整笔读突发成功完成时增加，写引擎弹出 beat 时减少
    //------------------------------------------------------------------------
    always @(posedge ACLK or negedge ARESETn) begin
        if (!ARESETn)
            ready_cnt <= {CNT_W{1'b0}};
        else if (st != S_RUN)
            ready_cnt <= {CNT_W{1'b0}};
        else begin
            case ({rd_burst_ok, wr_pop})
                2'b10:   ready_cnt <= ready_cnt + {{(CNT_W-5){1'b0}}, rd_beats};
                2'b01:   ready_cnt <= ready_cnt - 1'b1;
                2'b11:   ready_cnt <= ready_cnt + {{(CNT_W-5){1'b0}}, rd_beats} - 1'b1;
                default: ready_cnt <= ready_cnt;
            endcase
        end
    end

    //------------------------------------------------------------------------
    // 读引擎
    //------------------------------------------------------------------------
    always @(posedge ACLK or negedge ARESETn) begin
        if (!ARESETn) begin
            rd_st       <= R_IDLE;
            rd_addr     <= {AW{1'b0}};
            rd_left     <= {(AW-1){1'b0}};
            rd_beats    <= 5'd0;
            rd_cnt      <= 5'd0;
            rd_err_seen <= 1'b0;
        end
        else if ((st == S_IDLE) && start) begin
            rd_addr     <= {cfg_src, 2'b00};
            rd_left     <= cfg_len;
            rd_st       <= R_IDLE;
            rd_cnt      <= 5'd0;
            rd_err_seen <= 1'b0;
        end
        else begin
            case (rd_st)
                R_IDLE: begin
                    if ((st == S_RUN) && (rd_left != {(AW-1){1'b0}}) &&
                        (cnt_n + rd_burst_n <= FIFO_DEPTH)) begin                        rd_beats    <= rd_burst;
                        rd_cnt      <= 5'd0;
                        rd_err_seen <= 1'b0;
                        rd_st       <= R_AR;
                    end
                end

                R_AR: begin
                    if (m_ARREADY) rd_st <= R_DATA;
                end

                R_DATA: begin
                    if (m_RVALID) begin
                        if (m_RRESP != RESP_OKAY) rd_err_seen <= 1'b1;

                        if (m_RLAST) begin
                            rd_addr <= rd_addr + (rd_beats * BEAT_BYTES);
                            rd_left <= rd_left - rd_beats;
                            rd_st   <= R_IDLE;
                        end
                        else begin
                            rd_cnt <= rd_cnt + 5'd1;
                        end
                    end
                end

                default: rd_st <= R_IDLE;
            endcase
        end
    end

    //------------------------------------------------------------------------
    // 写引擎
    //------------------------------------------------------------------------
    always @(posedge ACLK or negedge ARESETn) begin
        if (!ARESETn) begin
            wr_st    <= W_IDLE;
            wr_addr  <= {AW{1'b0}};
            wr_left  <= {(AW-1){1'b0}};
            wr_beats <= 5'd0;
            wr_cnt   <= 5'd0;
        end
        else if ((st == S_IDLE) && start) begin
            wr_addr  <= {cfg_dst, 2'b00};
            wr_left  <= cfg_len;
            wr_st    <= W_IDLE;
            wr_cnt   <= 5'd0;
        end
        else begin
            case (wr_st)
                W_IDLE: begin
                    if ((st == S_RUN) && (wr_left != {(AW-1){1'b0}}) &&
                        (ready_cnt != {CNT_W{1'b0}}) && (wr_burst_n != 32'd0)) begin
                        wr_beats <= wr_burst;
                        wr_cnt   <= 5'd0;
                        wr_st    <= W_AW;
                    end
                end

                W_AW: begin
                    if (m_AWREADY) wr_st <= W_W;
                end

                W_W: begin
                    if (m_WVALID && m_WREADY) begin
                        if (m_WLAST) wr_st <= W_B;
                        else         wr_cnt <= wr_cnt + 5'd1;
                    end
                end

                W_B: begin
                    if (m_BVALID && m_BREADY) begin
                        if (m_BRESP == RESP_OKAY) begin
                            wr_addr <= wr_addr + (wr_beats * BEAT_BYTES);
                            wr_left <= wr_left - wr_beats;
                        end
                        wr_st <= W_IDLE;
                    end
                end

                default: wr_st <= W_IDLE;
            endcase
        end
    end

    //------------------------------------------------------------------------
    // CSR 寄存器实体
    //------------------------------------------------------------------------
    wire busy = (st != S_IDLE);

    axi4_dma_csr #(
        .AW (AW),
        .DW (DW)
    ) u_csr (
        .ACLK        (ACLK),
        .ARESETn     (ARESETn),
        .s_AWADDR    (s_AWADDR),
        .s_AWVALID   (s_AWVALID),
        .s_AWREADY   (s_AWREADY),
        .s_WDATA     (s_WDATA),
        .s_WSTRB     (s_WSTRB),
        .s_WVALID    (s_WVALID),
        .s_WREADY    (s_WREADY),
        .s_BRESP     (s_BRESP),
        .s_BVALID    (s_BVALID),
        .s_BREADY    (s_BREADY),
        .s_ARADDR    (s_ARADDR),
        .s_ARVALID   (s_ARVALID),
        .s_ARREADY   (s_ARREADY),
        .s_RDATA     (s_RDATA),
        .s_RRESP     (s_RRESP),
        .s_RVALID    (s_RVALID),
        .s_RREADY    (s_RREADY),
        .src_cfg     (cfg_src),
        .dst_cfg     (cfg_dst),
        .len_cfg     (cfg_len),
        .burst_cfg   (cfg_burst),
        .start_pulse (start),
        .busy        (busy),
        .set_done    (set_done_p),
        .set_err     (set_err_p),
        .irq         (irq)
    );

    //------------------------------------------------------------------------
    // AXI4 主机输出
    //------------------------------------------------------------------------
    assign m_ARVALID  = (rd_st == R_AR);
    assign m_ARADDR   = rd_addr;
    assign m_ARLEN    = {3'b000, (rd_beats - 5'd1)};
    assign m_ARSIZE   = 3'b010;
    assign m_ARBURST  = 2'b01;          // INCR
    assign m_ARID     = {IDW{1'b0}};
    assign m_ARLOCK   = 1'b0;
    assign m_ARCACHE  = 4'b0000;
    assign m_ARPROT   = 3'b000;
    assign m_ARQOS    = 4'b0000;
    assign m_ARREGION = 4'b0000;
    assign m_RREADY   = (rd_st == R_DATA);

    assign m_AWVALID  = (wr_st == W_AW);
    assign m_AWADDR   = wr_addr;
    assign m_AWLEN    = {3'b000, (wr_beats - 5'd1)};
    assign m_AWSIZE   = 3'b010;
    assign m_AWBURST  = 2'b01;          // INCR
    assign m_AWID     = {IDW{1'b0}};
    assign m_AWLOCK   = 1'b0;
    assign m_AWCACHE  = 4'b0000;
    assign m_AWPROT   = 3'b000;
    assign m_AWQOS    = 4'b0000;
    assign m_AWREGION = 4'b0000;

    assign m_WVALID   = (wr_st == W_W) && !fifo_empty;
    assign m_WDATA    = fifo_rd_data;
    assign m_WSTRB    = {(DW/8){1'b1}};
    assign m_WLAST    = (wr_st == W_W) && (wr_cnt == (wr_beats - 5'd1));

    assign m_BREADY   = (wr_st == W_B);

    //------------------------------------------------------------------------
    // 读数据入 FIFO / 写数据出 FIFO
    //------------------------------------------------------------------------
    assign fifo_wr_en   = (rd_st == R_DATA) && m_RVALID &&
                          (m_RRESP == RESP_OKAY) && !rd_err_seen;
    assign fifo_wr_data = m_RDATA;
    assign fifo_rd_en   = wr_pop;

endmodule
