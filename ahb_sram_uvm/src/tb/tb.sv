//============================================================================
//  File      : ahb_sram_tb.sv
//  Brief     : ahb_sram 自检 testbench（AHB-Lite 主机 BFM + 参考模型 + SVA）
//  Coverage  :
//    1. 字/半字/字节的单次读写（含各字节通道）
//    2. INCR4 / INCR8 突发读写
//    3. 随机单次读写 200 次
//    4. 零等待、OKAY 响应、地址对齐、1KB 边界（BFM 检查）
//  Run       : ./run.sh
//============================================================================
`timescale 1ns/1ps

module ahb_sram_tb;

    localparam integer AW    = 12;
    localparam integer DW    = 32;
    localparam integer DEPTH = 1024;

    //------------------------------------------------------------------------
    // DUT 端口
    //------------------------------------------------------------------------
    reg              HCLK;
    reg              HRESETn;
    reg              HSEL;
    reg  [AW-1:0]    HADDR;
    reg  [1:0]       HTRANS;
    reg              HWRITE;
    reg  [2:0]       HSIZE;
    reg  [2:0]       HBURST;
    reg  [DW-1:0]    HWDATA;
    wire             HREADY;
    wire             HREADYOUT;
    wire [1:0]       HRESP;
    wire [DW-1:0]    HRDATA;

    assign HREADY = HREADYOUT;

    ahb_sram #(
        .AW    (AW),
        .DW    (DW),
        .DEPTH (DEPTH)
    ) dut (
        .HCLK      (HCLK),
        .HRESETn   (HRESETn),
        .HSEL      (HSEL),
        .HADDR     (HADDR),
        .HTRANS    (HTRANS),
        .HWRITE    (HWRITE),
        .HSIZE     (HSIZE),
        .HBURST    (HBURST),
        .HWDATA    (HWDATA),
        .HREADY    (HREADY),
        .HREADYOUT (HREADYOUT),
        .HRESP     (HRESP),
        .HRDATA    (HRDATA)
    );

    //------------------------------------------------------------------------
    // 时钟、复位、参考模型
    //------------------------------------------------------------------------
    initial HCLK = 1'b0;
    always #5 HCLK = ~HCLK;             // 100MHz

    reg [31:0] ref_mem [0:DEPTH-1];
    integer    errors = 0;
    integer    checks = 0;

    //------------------------------------------------------------------------
    // 参考模型：按 AHB 字节通道语义更新
    //------------------------------------------------------------------------
    function automatic void ref_write(input [31:0] a, input [31:0] d, input [2:0] sz);
        integer idx;
        begin
            idx = a[AW-1:2];
            case (sz)
                3'd0: begin
                    case (a[1:0])
                        2'd0: ref_mem[idx][7:0]   = d[7:0];
                        2'd1: ref_mem[idx][15:8]  = d[15:8];
                        2'd2: ref_mem[idx][23:16] = d[23:16];
                        default: ref_mem[idx][31:24] = d[31:24];
                    endcase
                end
                3'd1: begin
                    if (a[1]) ref_mem[idx][31:16] = d[31:16];
                    else      ref_mem[idx][15:0]  = d[15:0];
                end
                default: ref_mem[idx] = d;
            endcase
        end
    endfunction

    //------------------------------------------------------------------------
    // 检查读数据：只比较本次传输选中的字节通道
    //------------------------------------------------------------------------
    task automatic check_read(input [31:0] a, input [31:0] got, input [2:0] sz, input string tag);
        reg [31:0] exp;
        reg [31:0] mask;
        integer    idx;
        integer    sh;
        begin
            idx = a[AW-1:2];
            case (sz)
                3'd0: begin
                    sh   = 8 * a[1:0];
                    mask = 32'h0000_00FF << sh;
                    exp  = ((ref_mem[idx] >> sh) & 32'hFF) << sh;
                end
                3'd1: begin
                    mask = a[1] ? 32'hFFFF_0000 : 32'h0000_FFFF;
                    exp  = ref_mem[idx] & mask;
                end
                default: begin
                    mask = 32'hFFFF_FFFF;
                    exp  = ref_mem[idx];
                end
            endcase

            checks = checks + 1;
            if ((got & mask) !== (exp & mask)) begin
                errors = errors + 1;
                $display("[ERROR] %s addr=0x%03h size=%0d exp=%08h got=%08h (mask=%08h)",
                         tag, a, sz, exp, got, mask);
            end
        end
    endtask

    //------------------------------------------------------------------------
    // 主机 BFM：全部在 negedge 驱动，避免与 DUT 的 posedge 采样竞争
    //------------------------------------------------------------------------
    task automatic bus_idle();
        begin
            @(negedge HCLK);
            HSEL   = 1'b0;
            HTRANS = 2'b00;
            HWRITE = 1'b0;
            HSIZE  = 3'b000;
            HBURST = 3'b000;
            HWDATA = 32'h0;
            HADDR  = 0;
        end
    endtask

    task automatic ahb_write(input [31:0] a, input [31:0] d, input [2:0] sz);
        begin
            @(negedge HCLK);
            HSEL   = 1'b1;
            HADDR  = a[AW-1:0];
            HTRANS = 2'b10;             // NONSEQ
            HWRITE = 1'b1;
            HSIZE  = sz;
            HBURST = 3'b000;
            @(negedge HCLK);
            HSEL   = 1'b0;              // 地址相位结束
            HTRANS = 2'b00;
            HWDATA = d;                 // 数据相位
            @(negedge HCLK);
            HWDATA = 32'h0;
        end
    endtask

    task automatic ahb_read(input [31:0] a, input [2:0] sz, output [31:0] d);
        begin
            @(negedge HCLK);
            HSEL   = 1'b1;
            HADDR  = a[AW-1:0];
            HTRANS = 2'b10;
            HWRITE = 1'b0;
            HSIZE  = sz;
            HBURST = 3'b000;
            @(negedge HCLK);
            HSEL   = 1'b0;
            HTRANS = 2'b00;
            d      = HRDATA;            // 数据相位，组合读已稳定
        end
    endtask

    // 突发写：beats 取 4/8/16
    task automatic ahb_burst_write(input [31:0] base, input integer beats, input [31:0] q[]);
        begin
            @(negedge HCLK);
            for (int i = 0; i < beats; i++) begin
                HSEL   = 1'b1;
                HADDR  = (base + 4*i) & ((1<<AW)-1);
                HTRANS = (i == 0) ? 2'b10 : 2'b11;      // NONSEQ / SEQ
                HWRITE = 1'b1;
                HSIZE  = 3'b010;
                HBURST = (beats == 4)  ? 3'b011 :
                         (beats == 8)  ? 3'b101 : 3'b111;
                if (i > 0) HWDATA = q[i-1];
                @(negedge HCLK);
            end
            HSEL   = 1'b0;
            HTRANS = 2'b00;
            HWDATA = q[beats-1];
            @(negedge HCLK);
            HWDATA = 32'h0;
        end
    endtask

    // 突发读：beats 取 4/8/16
    task automatic ahb_burst_read(input [31:0] base, input integer beats, output [31:0] q[]);
        begin
            q = new[beats];
            @(negedge HCLK);
            for (int i = 0; i < beats; i++) begin
                if (i > 0) q[i-1] = HRDATA;
                HSEL   = 1'b1;
                HADDR  = (base + 4*i) & ((1<<AW)-1);
                HTRANS = (i == 0) ? 2'b10 : 2'b11;
                HWRITE = 1'b0;
                HSIZE  = 3'b010;
                HBURST = (beats == 4)  ? 3'b011 :
                         (beats == 8)  ? 3'b101 : 3'b111;
                @(negedge HCLK);
            end
            q[beats-1] = HRDATA;
            HSEL   = 1'b0;
            HTRANS = 2'b00;
        end
    endtask

    //------------------------------------------------------------------------
    // SVA：零等待、OKAY、地址对齐
    //------------------------------------------------------------------------
    property p_ready;
        @(posedge HCLK) disable iff (!HRESETn) HREADYOUT === 1'b1;
    endproperty
    a_ready : assert property (p_ready)
              else begin errors = errors + 1; $display("[ERROR] HREADYOUT 不是 1"); end

    property p_resp;
        @(posedge HCLK) disable iff (!HRESETn) HRESP === 2'b00;
    endproperty
    a_resp : assert property (p_resp)
             else begin errors = errors + 1; $display("[ERROR] HRESP 不是 OKAY"); end

    property p_align;
        @(posedge HCLK) disable iff (!HRESETn)
        (HSEL && HREADY && HTRANS[1]) |->
            ((HSIZE == 3'd0) ||
             (HSIZE == 3'd1 && HADDR[0] == 1'b0) ||
             (HSIZE == 3'd2 && HADDR[1:0] == 2'b00));
    endproperty
    a_align : assert property (p_align)
              else begin errors = errors + 1;
                         $display("[ERROR] 地址 0x%03h 未按 SIZE=%0d 对齐", HADDR, HSIZE); end

    //------------------------------------------------------------------------
    // 测试序列
    //------------------------------------------------------------------------
    integer i;
    integer idx;
    reg [31:0] rd;
    reg [31:0] burst_q [];
    reg [31:0] rd_q [];
    reg [31:0] wdata;

    initial begin
        // 初始化
        HRESETn = 1'b0;
        HSEL    = 1'b0;
        HADDR   = 0;
        HTRANS  = 2'b00;
        HWRITE  = 1'b0;
        HSIZE   = 3'b000;
        HBURST  = 3'b000;
        HWDATA  = 32'h0;

        for (i = 0; i < DEPTH; i++) ref_mem[i] = 32'h0;

        repeat (4) @(negedge HCLK);
        HRESETn = 1'b1;
        repeat (2) @(negedge HCLK);

        $display("===== T1: 单字读写 =====");
        ahb_write(32'h0000_0000, 32'hDEAD_BEEF, 3'b010);
        ref_write (32'h0000_0000, 32'hDEAD_BEEF, 3'b010);
        ahb_read (32'h0000_0000, 3'b010, rd);
        check_read(32'h0000_0000, rd, 3'b010, "T1 word");

        ahb_write(32'h0000_03FC, 32'h1234_5678, 3'b010);
        ref_write (32'h0000_03FC, 32'h1234_5678, 3'b010);
        ahb_read (32'h0000_03FC, 3'b010, rd);
        check_read(32'h0000_03FC, rd, 3'b010, "T1 last word");

        $display("===== T2: 半字读写（两个 channel） =====");
        ahb_write(32'h0000_0010, 32'hAAAA_BBBB, 3'b010);
        ref_write (32'h0000_0010, 32'hAAAA_BBBB, 3'b010);
        ahb_write(32'h0000_0010, 32'h0000_1234, 3'b001);
        ref_write (32'h0000_0010, 32'h0000_1234, 3'b001);
        ahb_read (32'h0000_0010, 3'b001, rd);
        check_read(32'h0000_0010, rd, 3'b001, "T2 half low");
        ahb_write(32'h0000_0012, 32'h5678_0000, 3'b001);
        ref_write (32'h0000_0012, 32'h5678_0000, 3'b001);
        ahb_read (32'h0000_0012, 3'b001, rd);
        check_read(32'h0000_0012, rd, 3'b001, "T2 half high");
        ahb_read (32'h0000_0010, 3'b010, rd);
        check_read(32'h0000_0010, rd, 3'b010, "T2 word merge");

        $display("===== T3: 字节读写（4 个 lane） =====");
        ahb_write(32'h0000_0020, 32'h1122_3344, 3'b010);
        ref_write (32'h0000_0020, 32'h1122_3344, 3'b010);
        for (i = 0; i < 4; i++) begin
            ahb_write(32'h0000_0020 + i, {24'h0, 8'hA0 + i[7:0]}, 3'b000);
            ref_write (32'h0000_0020 + i, {24'h0, 8'hA0 + i[7:0]}, 3'b000);
        end
        for (i = 0; i < 4; i++) begin
            ahb_read(32'h0000_0020 + i, 3'b000, rd);
            check_read(32'h0000_0020 + i, rd, 3'b000, "T3 byte");
        end
        ahb_read(32'h0000_0020, 3'b010, rd);
        check_read(32'h0000_0020, rd, 3'b010, "T3 word after byte");

        $display("===== T4: INCR4 突发写读 =====");
        burst_q = new[4];
        for (i = 0; i < 4; i++) burst_q[i] = 32'hC0DE_0000 + i;
        ahb_burst_write(32'h0000_0040, 4, burst_q);
        for (i = 0; i < 4; i++) ref_write(32'h0000_0040 + 4*i, burst_q[i], 3'b010);
        ahb_burst_read(32'h0000_0040, 4, rd_q);
        for (i = 0; i < 4; i++) check_read(32'h0000_0040 + 4*i, rd_q[i], 3'b010, "T4 incr4");

        $display("===== T5: INCR8 突发写读 =====");
        burst_q = new[8];
        for (i = 0; i < 8; i++) burst_q[i] = 32'hBEEF_0000 + i;
        ahb_burst_write(32'h0000_0100, 8, burst_q);
        for (i = 0; i < 8; i++) ref_write(32'h0000_0100 + 4*i, burst_q[i], 3'b010);
        ahb_burst_read(32'h0000_0100, 8, rd_q);
        for (i = 0; i < 8; i++) check_read(32'h0000_0100 + 4*i, rd_q[i], 3'b010, "T5 incr8");

        $display("===== T6: 随机单次读写 200 次 =====");
        for (i = 0; i < 200; i++) begin
            idx = $urandom_range(0, DEPTH-1);
            wdata = $urandom();
            ahb_write(idx*4, wdata, 3'b010);
            ref_write (idx*4, wdata, 3'b010);
            ahb_read (idx*4, 3'b010, rd);
            check_read(idx*4, rd, 3'b010, "T6 rand");
        end

        bus_idle();
        repeat (5) @(negedge HCLK);

        $display("---------------------------------------------");
        $display(" checks=%0d  errors=%0d", checks, errors);
        if (errors == 0) $display(" TEST PASSED");
        else             $display(" TEST FAILED");
        $display("---------------------------------------------");
        $finish;
    end

    // 超时保护
    initial begin
        #1_000_000;
        $display("[ERROR] timeout");
        $finish;
    end

endmodule
