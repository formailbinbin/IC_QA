//============================================================================
//  File      : ahb_sram.v
//  Brief     : AHB-Lite 零等待 SRAM 从机
//  Features  :
//    1. 支持 SINGLE / INCR4 / INCR8 / INCR16（突发由主机侧发起，从机只做响应）
//    2. 支持 8/16/32-bit 传输，字节通道按小端映射
//    3. 零等待：HREADYOUT 恒为 1，HRESP 恒为 OKAY
//    4. 地址相位寄存，数据相位读写，符合 AHB 地址/数据两级流水
//  Note      :
//    - 端口 HREADY 为总线的全局 ready；AMBA2 AHB 中把 HREADYOUT 直接当 HREADY 用
//    - 未实现 ERROR 响应（越界/非法 SIZE），需要时再加两周期 ERROR 状态机
//============================================================================
module ahb_sram #(
    parameter integer AW    = 12,       // 字节地址位宽，12 -> 4KB
    parameter integer DW    = 32,       // 数据位宽，本实现固定 32
    parameter integer DEPTH = 1024      // 字数，应等于 2**(AW-2)
)(
    // 时钟与复位
    input  wire            HCLK,
    input  wire            HRESETn,
    // AHB 从机接口
    input  wire            HSEL,
    input  wire [AW-1:0]   HADDR,
    input  wire [1:0]      HTRANS,
    input  wire            HWRITE,
    input  wire [2:0]      HSIZE,
    input  wire [2:0]      HBURST,      // 本从机不使用，保留接口
    input  wire [DW-1:0]   HWDATA,
    input  wire            HREADY,      // 全局 ready，来自互连/本从机
    output wire            HREADYOUT,
    output wire [1:0]      HRESP,
    output wire [DW-1:0]   HRDATA
);

    //------------------------------------------------------------------------
    // 存储阵列与地址相位寄存器
    //------------------------------------------------------------------------
    reg [DW-1:0] mem [0:DEPTH-1];

    reg [AW-1:0] addr_q;        // 数据相位使用的地址
    reg [1:0]    size_q;        // 数据相位使用的传输宽度
    reg          write_q;       // 数据相位是读还是写
    reg          valid_q;       // 当前周期存在有效数据相位

    // 地址相位：HSEL 有效、总线 ready、且是 NONSEQ/SEQ
    wire addr_phase = HSEL & HREADY & HTRANS[1];

    always @(posedge HCLK or negedge HRESETn) begin
        if (!HRESETn) begin
            addr_q  <= {AW{1'b0}};
            size_q  <= 2'b00;
            write_q <= 1'b0;
            valid_q <= 1'b0;
        end else begin
            valid_q <= addr_phase;
            if (addr_phase) begin
                addr_q  <= HADDR;
                size_q  <= HSIZE[1:0];
                write_q <= HWRITE;
            end
        end
    end

    //------------------------------------------------------------------------
    // 写字节通道译码：由 SIZE 和地址低位决定
    //   byte  : 由 addr_q[1:0] 选中 1 个字节
    //   half  : addr_q[1] 选中高/低半个字
    //   word  : 4 个字节全选
    //------------------------------------------------------------------------
    reg [3:0] byte_sel;
    always @* begin
        case (size_q)
            2'b00:   byte_sel = 4'b0001 << addr_q[1:0];
            2'b01:   byte_sel = addr_q[1] ? 4'b1100 : 4'b0011;
            default: byte_sel = 4'b1111;
        endcase
    end

    wire wr_en = valid_q & write_q;     // 零等待，数据相位每个有效拍都完成

    always @(posedge HCLK) begin
        if (wr_en) begin
            if (byte_sel[0]) mem[addr_q[AW-1:2]][7:0]   <= HWDATA[7:0];
            if (byte_sel[1]) mem[addr_q[AW-1:2]][15:8]  <= HWDATA[15:8];
            if (byte_sel[2]) mem[addr_q[AW-1:2]][23:16] <= HWDATA[23:16];
            if (byte_sel[3]) mem[addr_q[AW-1:2]][31:24] <= HWDATA[31:24];
        end
    end

    //------------------------------------------------------------------------
    // 读数据：组合读存储阵列，再按 SIZE/地址把数据放到正确的字节通道
    //------------------------------------------------------------------------
    wire [DW-1:0] rd_word = mem[addr_q[AW-1:2]];

    reg [DW-1:0] rd_mux;
    always @* begin
        rd_mux = {DW{1'b0}};
        case (size_q)
            2'b00: begin
                case (addr_q[1:0])
                    2'd0: rd_mux[7:0]   = rd_word[7:0];
                    2'd1: rd_mux[15:8]  = rd_word[15:8];
                    2'd2: rd_mux[23:16] = rd_word[23:16];
                    default: rd_mux[31:24] = rd_word[31:24];
                endcase
            end
            2'b01: begin
                if (addr_q[1]) rd_mux[31:16] = rd_word[31:16];
                else           rd_mux[15:0]  = rd_word[15:0];
            end
            default: rd_mux = rd_word;
        endcase
    end

    assign HRDATA    = valid_q ? rd_mux : {DW{1'b0}};
    assign HREADYOUT = 1'b1;
    assign HRESP     = 2'b00;

endmodule
