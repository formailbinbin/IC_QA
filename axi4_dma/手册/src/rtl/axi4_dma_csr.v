//============================================================================
//  File      : axi4_dma_csr.v
//  Brief     : AXI4 DMA 的 AXI4-Lite 从机 + 寄存器实体
//              - 独立模块，便于在 Verdi 中展开层次查看寄存器与握手状态
//              - 写通道 AW / W 独立接收，B 通道单拍响应
//              - 读通道 AR 单拍接收，R 通道单拍响应
//              - 合法访问（已映射 + 全字 WSTRB + 字对齐）：OKAY
//              - 非法访问：SLVERR，且不产生寄存器副作用
//  Registers :
//    0x00 SRC_ADDR  [AW-1:2] 源地址（word 对齐）
//    0x04 DST_ADDR  [AW-1:2] 目的地址（word 对齐）
//    0x08 LEN       [AW-2:0] 搬运 beat 数
//    0x0C CTRL      [0] START(写 1 启动，读为 0)  [1] IE 中断使能
//    0x10 STATUS    [0] BUSY(RO)  [1] DONE(W1C)  [2] ERR(W1C)
//    0x14 BURST     [4:0] 每拍突发 beat 数（1~16，复位 1）
//============================================================================
module axi4_dma_csr #(
    parameter integer AW = 12,
    parameter integer DW = 32
) (
    input  wire          ACLK,
    input  wire          ARESETn,

    // AXI4-Lite slave：写地址通道
    input  wire [AW-1:0] s_AWADDR,
    input  wire          s_AWVALID,
    output wire          s_AWREADY,
    // 写数据通道
    input  wire [DW-1:0] s_WDATA,
    input  wire [DW/8-1:0] s_WSTRB,
    input  wire          s_WVALID,
    output wire          s_WREADY,
    // 写响应通道
    output reg  [1:0]    s_BRESP,
    output reg           s_BVALID,
    input  wire          s_BREADY,
    // 读地址通道
    input  wire [AW-1:0] s_ARADDR,
    input  wire          s_ARVALID,
    output wire          s_ARREADY,
    // 读数据通道
    output reg  [DW-1:0] s_RDATA,
    output reg  [1:0]    s_RRESP,
    output reg           s_RVALID,
    input  wire          s_RREADY,

    // 配置输出（START 拍由 DMA 引擎锁存）
    output wire [AW-2:0] src_cfg,
    output wire [AW-2:0] dst_cfg,
    output wire [AW-2:0] len_cfg,
    output wire [4:0]    burst_cfg,
    output wire          start_pulse,

    // 状态输入 / 置位脉冲（来自 DMA 引擎）
    input  wire          busy,
    input  wire          set_done,
    input  wire          set_err,

    output wire          irq
);

    localparam [AW-1:0] REG_SRC    = 'h00;
    localparam [AW-1:0] REG_DST    = 'h04;
    localparam [AW-1:0] REG_LEN    = 'h08;
    localparam [AW-1:0] REG_CTRL   = 'h0C;
    localparam [AW-1:0] REG_STATUS = 'h10;
    localparam [AW-1:0] REG_BURST  = 'h14;

    localparam [1:0] RESP_OKAY   = 2'b00;
    localparam [1:0] RESP_SLVERR = 2'b10;

    //------------------------------------------------------------------------
    // 写通道：AW / W 独立接收，两路都到齐后执行一次写并回 B
    //------------------------------------------------------------------------
    reg          aw_have;
    reg [AW-1:0] aw_addr_r;
    reg          w_have;
    reg [DW-1:0] w_data_r;
    reg [DW/8-1:0] w_strb_r;

    assign s_AWREADY = !aw_have && !s_BVALID;
    assign s_WREADY  = !w_have  && !s_BVALID;

    wire aw_xfer = s_AWVALID && s_AWREADY;
    wire w_xfer  = s_WVALID  && s_WREADY;

    wire wr_hit  = (aw_addr_r == REG_SRC) || (aw_addr_r == REG_DST) ||
                   (aw_addr_r == REG_LEN) || (aw_addr_r == REG_CTRL) ||
                   (aw_addr_r == REG_STATUS) || (aw_addr_r == REG_BURST);
    wire wr_ok   = wr_hit && (aw_addr_r[1:0] == 2'b00) &&
                   (w_strb_r == {(DW/8){1'b1}});

    // 寄存器实体
    //   Verdi：展开 dut.u_csr 即可观察以下寄存器与状态
    reg [AW-2:0] src_r;
    reg [AW-2:0] dst_r;
    reg [AW-2:0] len_r;
    reg [4:0]    burst_r;
    reg          ie_r;
    reg          done_r;
    reg          err_r;
    reg          start_r;

    always @(posedge ACLK or negedge ARESETn) begin
        if (!ARESETn) begin
            aw_have   <= 1'b0;
            aw_addr_r <= {AW{1'b0}};
            w_have    <= 1'b0;
            w_data_r  <= {DW{1'b0}};
            w_strb_r  <= {(DW/8){1'b0}};
            s_BVALID  <= 1'b0;
            s_BRESP   <= RESP_OKAY;

            src_r     <= {(AW-1){1'b0}};
            dst_r     <= {(AW-1){1'b0}};
            len_r     <= {(AW-1){1'b0}};
            burst_r   <= 5'd1;
            ie_r      <= 1'b0;
            done_r    <= 1'b0;
            err_r     <= 1'b0;
            start_r   <= 1'b0;
        end
        else begin
            // START 只保持一拍
            start_r <= 1'b0;

            // 写地址 / 写数据分别接收
            if (aw_xfer) begin
                aw_have   <= 1'b1;
                aw_addr_r <= s_AWADDR;
            end
            if (w_xfer) begin
                w_have   <= 1'b1;
                w_data_r <= s_WDATA;
                w_strb_r <= s_WSTRB;
            end

            // 两路齐备：产生写副作用并给出单拍 B 响应
            if (aw_have && w_have && !s_BVALID) begin
                aw_have  <= 1'b0;
                w_have   <= 1'b0;
                s_BVALID <= 1'b1;
                s_BRESP  <= wr_ok ? RESP_OKAY : RESP_SLVERR;

                if (wr_ok) begin
                    case (aw_addr_r)
                        REG_SRC  : src_r <= w_data_r[AW-1:2];
                        REG_DST  : dst_r <= w_data_r[AW-1:2];
                        REG_LEN  : len_r <= w_data_r[AW-2:0];
                        REG_CTRL : ie_r  <= w_data_r[1];
                        REG_BURST: burst_r <= (w_data_r[4:0] == 5'd0) ?
                                             5'd1 :
                                             ((w_data_r[4:0] > 5'd16) ? 5'd16
                                                                      : w_data_r[4:0]);
                        REG_STATUS: begin
                            // W1C 先清
                            if (w_data_r[1]) done_r <= 1'b0;
                            if (w_data_r[2]) err_r  <= 1'b0;
                        end
                        default  : ;
                    endcase
                    if (aw_addr_r == REG_CTRL && w_data_r[0])
                        start_r <= 1'b1;
                end
            end
            else if (s_BVALID && s_BREADY) begin
                s_BVALID <= 1'b0;
            end

            // 状态置位最后执行：同一拍 W1C 与置位冲突时置位优先
            if (set_done) done_r <= 1'b1;
            if (set_err)  err_r  <= 1'b1;
        end
    end

    //------------------------------------------------------------------------
    // 读通道：AR 单拍接收，R 单拍响应
    //------------------------------------------------------------------------
    wire rd_hit = (s_ARADDR == REG_SRC) || (s_ARADDR == REG_DST) ||
                  (s_ARADDR == REG_LEN) || (s_ARADDR == REG_CTRL) ||
                  (s_ARADDR == REG_STATUS) || (s_ARADDR == REG_BURST);
    wire rd_ok  = rd_hit && (s_ARADDR[1:0] == 2'b00);

    reg [DW-1:0] rd_mux;

    always @(*) begin
        case (s_ARADDR)
            REG_SRC    : rd_mux = {{(DW-AW){1'b0}}, src_r, 2'b00};
            REG_DST    : rd_mux = {{(DW-AW){1'b0}}, dst_r, 2'b00};
            REG_LEN    : rd_mux = {{(DW-(AW-1)){1'b0}}, len_r};
            REG_CTRL   : rd_mux = {{(DW-2){1'b0}}, ie_r, 1'b0};
            REG_STATUS : rd_mux = {{(DW-3){1'b0}}, err_r, done_r, busy};
            REG_BURST  : rd_mux = {{(DW-5){1'b0}}, burst_r};
            default    : rd_mux = {DW{1'b0}};
        endcase
    end

    assign s_ARREADY = !s_RVALID;

    always @(posedge ACLK or negedge ARESETn) begin
        if (!ARESETn) begin
            s_RVALID <= 1'b0;
            s_RDATA  <= {DW{1'b0}};
            s_RRESP  <= RESP_OKAY;
        end
        else if (s_ARVALID && s_ARREADY) begin
            s_RVALID <= 1'b1;
            s_RDATA  <= rd_ok ? rd_mux : {DW{1'b0}};
            s_RRESP  <= rd_ok ? RESP_OKAY : RESP_SLVERR;
        end
        else if (s_RVALID && s_RREADY) begin
            s_RVALID <= 1'b0;
        end
    end

    //------------------------------------------------------------------------
    // 配置输出 / 中断
    //------------------------------------------------------------------------
    assign src_cfg     = src_r;
    assign dst_cfg     = dst_r;
    assign len_cfg     = len_r;
    assign burst_cfg   = burst_r;
    assign start_pulse = start_r;
    assign irq         = ie_r & done_r;

endmodule
