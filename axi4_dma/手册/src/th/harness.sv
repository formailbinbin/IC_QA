//============================================================================
//  File      : harness.sv
//  Brief     : UVM 顶层（时钟/复位/接口/DUT/搬运口 AXI4 从机存储模型/config_db/run_test）
//============================================================================
`ifndef HARNESS__SV
`define HARNESS__SV

`timescale 1ns/1ps

`include "uvm_macros.svh"
import uvm_pkg::*;

module harness();

    logic ACLK;
    logic ARESETn;

    initial ACLK = 1'b0;
    always #5 ACLK = ~ACLK;             // 100MHz

    initial begin
        ARESETn = 1'b0;
        repeat (4) @(posedge ACLK);
        ARESETn = 1'b1;
    end

    // CSR 口（UVM 主机驱动，DUT 为 AXI4-Lite 从机）
    axi4_lite_if #(.AW(AXI4_AW), .DW(AXI4_DW)) csr_if (
        .ACLK    (ACLK),
        .ARESETn (ARESETn)
    );

    // 搬运口（DUT 为 AXI4 主机，TB 存储模型为从机）
    axi4_if #(.AW(AXI4_AW), .DW(AXI4_DW), .IDW(AXI4_IDW)) bus_if (
        .ACLK    (ACLK),
        .ARESETn (ARESETn)
    );

    wire irq;

    axi4_dma #(
        .AW  (AXI4_AW),
        .DW  (AXI4_DW),
        .IDW (AXI4_IDW)
    ) U_DUT (
        .ACLK        (ACLK),
        .ARESETn     (ARESETn),

        .s_AWADDR    (csr_if.AWADDR),
        .s_AWVALID   (csr_if.AWVALID),
        .s_AWREADY   (csr_if.AWREADY),
        .s_WDATA     (csr_if.WDATA),
        .s_WSTRB     (csr_if.WSTRB),
        .s_WVALID    (csr_if.WVALID),
        .s_WREADY    (csr_if.WREADY),
        .s_BRESP     (csr_if.BRESP),
        .s_BVALID    (csr_if.BVALID),
        .s_BREADY    (csr_if.BREADY),
        .s_ARADDR    (csr_if.ARADDR),
        .s_ARVALID   (csr_if.ARVALID),
        .s_ARREADY   (csr_if.ARREADY),
        .s_RDATA     (csr_if.RDATA),
        .s_RRESP     (csr_if.RRESP),
        .s_RVALID    (csr_if.RVALID),
        .s_RREADY    (csr_if.RREADY),

        .m_AWID      (bus_if.AWID),
        .m_AWADDR    (bus_if.AWADDR),
        .m_AWLEN     (bus_if.AWLEN),
        .m_AWSIZE    (bus_if.AWSIZE),
        .m_AWBURST   (bus_if.AWBURST),
        .m_AWLOCK    (bus_if.AWLOCK),
        .m_AWCACHE   (bus_if.AWCACHE),
        .m_AWPROT    (bus_if.AWPROT),
        .m_AWQOS     (bus_if.AWQOS),
        .m_AWREGION  (bus_if.AWREGION),
        .m_AWVALID   (bus_if.AWVALID),
        .m_AWREADY   (bus_if.AWREADY),
        .m_WDATA     (bus_if.WDATA),
        .m_WSTRB     (bus_if.WSTRB),
        .m_WLAST     (bus_if.WLAST),
        .m_WVALID    (bus_if.WVALID),
        .m_WREADY    (bus_if.WREADY),
        .m_BID       (bus_if.BID),
        .m_BRESP     (bus_if.BRESP),
        .m_BVALID    (bus_if.BVALID),
        .m_BREADY    (bus_if.BREADY),
        .m_ARID      (bus_if.ARID),
        .m_ARADDR    (bus_if.ARADDR),
        .m_ARLEN     (bus_if.ARLEN),
        .m_ARSIZE    (bus_if.ARSIZE),
        .m_ARBURST   (bus_if.ARBURST),
        .m_ARLOCK    (bus_if.ARLOCK),
        .m_ARCACHE   (bus_if.ARCACHE),
        .m_ARPROT    (bus_if.ARPROT),
        .m_ARQOS     (bus_if.ARQOS),
        .m_ARREGION  (bus_if.ARREGION),
        .m_ARVALID   (bus_if.ARVALID),
        .m_ARREADY   (bus_if.ARREADY),
        .m_RID       (bus_if.RID),
        .m_RDATA     (bus_if.RDATA),
        .m_RRESP     (bus_if.RRESP),
        .m_RLAST     (bus_if.RLAST),
        .m_RVALID    (bus_if.RVALID),
        .m_RREADY    (bus_if.RREADY),

        .irq         (irq)
    );

    //------------------------------------------------------------------------
    // 搬运口 AXI4 从机存储模型
    //   - 普通区域：随机插入 0~2 拍等待后 OKAY 响应
    //   - 错误区域（索引 >= AXI4_ERR_BASE_IDX）：SLVERR 响应，
    //     读逐拍判定；写按整笔判定（任一 beat 落入错误区即整笔 SLVERR
    //     且不更新存储器），与参考模型 is_err_idx 的整笔判据保持一致
    //   - 单 outstanding：同一时刻只处理一笔读突发 / 一笔写突发
    //------------------------------------------------------------------------
    logic [AXI4_DW-1:0] mem [AXI4_DEPTH];

    // 读通道
    logic               ar_busy;
    logic [AXI4_AW-1:0] r_addr;
    logic [8:0]         r_cnt;
    logic [1:0]         r_gap;

    wire r_err = (r_addr[AXI4_AW-1:2] >= AXI4_ERR_BASE_IDX);

    assign bus_if.ARREADY = !ar_busy;
    assign bus_if.RVALID  = ar_busy && (r_gap == 2'd0);
    assign bus_if.RDATA   = mem[r_addr[AXI4_AW-1:2]];
    assign bus_if.RRESP   = r_err ? AXI_RESP_SLVERR : AXI_RESP_OKAY;
    assign bus_if.RLAST   = ar_busy && (r_cnt == 9'd1);
    assign bus_if.RID     = {AXI4_IDW{1'b0}};

    // 写通道
    logic               aw_busy;
    logic [AXI4_AW-1:0] aw_addr;
    logic [7:0]         aw_len;
    logic [4:0]         w_idx;
    logic [AXI4_DW-1:0] wbuf [0:15];
    logic [AXI4_DW/8-1:0] wstrb_buf [0:15];
    logic               bvalid_r;
    logic [1:0]         bresp_r;

    // 整笔写突发的错误判定：索引随 beat 单调递增，当前 WLAST 对应的 beat
    // 即本笔最后一拍，其索引越界就说明整笔有 beat 落入错误区
    wire w_err = ((aw_addr[AXI4_AW-1:2] + w_idx) >= AXI4_ERR_BASE_IDX);

    assign bus_if.AWREADY = !aw_busy && !bvalid_r;
    assign bus_if.WREADY  = aw_busy && !bvalid_r;
    assign bus_if.BVALID  = bvalid_r;
    assign bus_if.BRESP   = bresp_r;
    assign bus_if.BID     = {AXI4_IDW{1'b0}};

    initial foreach (mem[i]) mem[i] = axi4_mem_init(i);

    integer k;
    integer byte_i;

    always @(posedge ACLK or negedge ARESETn) begin
        if (!ARESETn) begin
            ar_busy <= 1'b0;
            r_addr  <= {AXI4_AW{1'b0}};
            r_cnt   <= 9'd0;
            r_gap   <= 2'd0;
        end
        else if (!ar_busy) begin
            if (bus_if.ARVALID) begin
                ar_busy <= 1'b1;
                r_addr  <= bus_if.ARADDR;
                r_cnt   <= {1'b0, bus_if.ARLEN} + 9'd1;
                r_gap   <= $urandom_range(0, 2);
            end
        end
        else if (r_gap != 2'd0) begin
            r_gap <= r_gap - 2'd1;
        end
        else if (bus_if.RREADY) begin
            if (r_cnt == 9'd1) begin
                ar_busy <= 1'b0;
                r_cnt   <= 9'd0;
            end
            else begin
                r_addr <= r_addr + 32'd4;
                r_cnt  <= r_cnt - 9'd1;
                r_gap  <= $urandom_range(0, 1);
            end
        end
    end

    always @(posedge ACLK or negedge ARESETn) begin
        if (!ARESETn) begin
            aw_busy   <= 1'b0;
            aw_addr   <= {AXI4_AW{1'b0}};
            aw_len    <= 8'd0;
            w_idx     <= 5'd0;
            bvalid_r  <= 1'b0;
            bresp_r   <= AXI_RESP_OKAY;
            for (k = 0; k < 16; k = k + 1) begin
                wbuf[k]      <= {AXI4_DW{1'b0}};
                wstrb_buf[k] <= {(AXI4_DW/8){1'b0}};
            end
        end
        else begin
            if (bvalid_r && bus_if.BREADY)
                bvalid_r <= 1'b0;

            if (bus_if.AWVALID && bus_if.AWREADY) begin
                aw_busy <= 1'b1;
                aw_addr <= bus_if.AWADDR;
                aw_len  <= bus_if.AWLEN;
                w_idx   <= 5'd0;
            end

            if (bus_if.WVALID && bus_if.WREADY) begin
                wbuf[w_idx]      <= bus_if.WDATA;
                wstrb_buf[w_idx] <= bus_if.WSTRB;

                if (bus_if.WLAST) begin
                    if (!w_err) begin
                        // 先写已缓存的 beat
                        for (k = 0; k < w_idx; k = k + 1) begin
                            for (byte_i = 0; byte_i < AXI4_DW/8; byte_i = byte_i + 1) begin
                                if (wstrb_buf[k][byte_i])
                                    mem[aw_addr[AXI4_AW-1:2] + k][byte_i*8 +: 8] <=
                                        wbuf[k][byte_i*8 +: 8];
                            end
                        end
                        // 再写当前 beat
                        for (byte_i = 0; byte_i < AXI4_DW/8; byte_i = byte_i + 1) begin
                            if (bus_if.WSTRB[byte_i])
                                mem[aw_addr[AXI4_AW-1:2] + w_idx][byte_i*8 +: 8] <=
                                    bus_if.WDATA[byte_i*8 +: 8];
                        end
                    end
                    bvalid_r <= 1'b1;
                    bresp_r  <= w_err ? AXI_RESP_SLVERR : AXI_RESP_OKAY;
                    aw_busy  <= 1'b0;
                end
                else begin
                    w_idx <= w_idx + 5'd1;
                end
            end
        end
    end

    //------------------------------------------------------------------------
    // 存储模型自检：防止 DUT 行为超出模型假设时静默写坏仿真状态
    //------------------------------------------------------------------------
`ifndef SYNTHESIS
    property p_mem_w_idx;
        @(posedge ACLK) disable iff (!ARESETn)
        (bus_if.WVALID && bus_if.WREADY) |-> (w_idx < 16);
    endproperty
    a_mem_w_idx : assert property (p_mem_w_idx)
        else `uvm_error("MEM", $sformatf("W beat 数超出模型缓冲（16 拍），w_idx=%0d", w_idx))

    property p_mem_w_last;
        @(posedge ACLK) disable iff (!ARESETn)
        (bus_if.WVALID && bus_if.WREADY) |-> (bus_if.WLAST == ({3'b000, w_idx} == aw_len));
    endproperty
    a_mem_w_last : assert property (p_mem_w_last)
        else `uvm_error("MEM", $sformatf("WLAST 与 AWLEN 不一致：WLAST=%0b w_idx=%0d AWLEN=%0d",
                                         bus_if.WLAST, w_idx, aw_len))
`endif

    initial begin
        uvm_config_db#(virtual axi4_lite_if)::set(null, "uvm_test_top.env.agent*", "vif", csr_if);
        uvm_config_db#(virtual axi4_if)::set(null, "uvm_test_top.env.bus_mon", "vif", bus_if);
        run_test();
    end

    // 超时保护
    initial begin
        #2_000_000;
        `uvm_fatal("TIMEOUT", "仿真超时")
    end

endmodule

`endif
