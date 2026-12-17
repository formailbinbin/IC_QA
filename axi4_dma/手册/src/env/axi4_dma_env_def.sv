//============================================================================
//  File      : axi4_dma_env_def.sv
//  Brief     : UVM 环境公共定义（导入 UVM、全局常量、存储器初值函数）
//============================================================================
`ifndef AXI4_DMA_ENV_DEF__SV
`define AXI4_DMA_ENV_DEF__SV

`timescale 1ns/1ps

`include "uvm_macros.svh"
import uvm_pkg::*;

// 搬运口地址 16 bit（64KB 空间）：使 4KB 边界拆分可被真实覆盖
localparam integer AXI4_AW        = 16;
localparam integer AXI4_DW        = 32;
localparam integer AXI4_IDW       = 4;
localparam integer AXI4_DEPTH     = 1 << (AXI4_AW - 2);   // 搬运总线存储器 word 数
localparam integer AXI4_MAX_BURST = 16;

// 错误响应保留区：索引 >= AXI4_ERR_BASE_IDX 的地址返回 SLVERR
localparam integer AXI4_ERR_BASE_IDX = AXI4_DEPTH - 16;

// CSR 寄存器偏移
localparam bit [31:0] DMA_REG_SRC    = 32'h00;
localparam bit [31:0] DMA_REG_DST    = 32'h04;
localparam bit [31:0] DMA_REG_LEN    = 32'h08;
localparam bit [31:0] DMA_REG_CTRL   = 32'h0C;
localparam bit [31:0] DMA_REG_STATUS = 32'h10;
localparam bit [31:0] DMA_REG_BURST  = 32'h14;

// AXI 响应编码
localparam bit [1:0] AXI_RESP_OKAY   = 2'b00;
localparam bit [1:0] AXI_RESP_EXOKAY = 2'b01;
localparam bit [1:0] AXI_RESP_SLVERR = 2'b10;
localparam bit [1:0] AXI_RESP_DECERR = 2'b11;

// AXI 突发类型
localparam bit [1:0] AXI_BURST_FIXED = 2'b00;
localparam bit [1:0] AXI_BURST_INCR  = 2'b01;
localparam bit [1:0] AXI_BURST_WRAP  = 2'b10;

// AXI 传输大小
localparam bit [2:0] AXI_SIZE_WORD = 3'b010;

// 搬运总线存储器初值（TB 存储模型与参考模型共用，保证影子存储一致）
function automatic bit [31:0] axi4_mem_init(int unsigned idx);
    return 32'hA500_0000 ^ (idx * 32'h9E37_79B1);
endfunction

`endif
