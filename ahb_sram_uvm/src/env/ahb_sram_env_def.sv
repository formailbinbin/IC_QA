//============================================================================
//  File      : ahb_sram_env_def.sv
//  Brief     : UVM 环境公共定义（导入 UVM、全局常量）
//============================================================================
`ifndef AHB_SRAM_ENV_DEF__SV
`define AHB_SRAM_ENV_DEF__SV

`timescale 1ns/1ps

`include "uvm_macros.svh"
import uvm_pkg::*;

localparam integer AHB_SRAM_AW    = 12;
localparam integer AHB_SRAM_DW    = 32;
localparam integer AHB_SRAM_DEPTH = 1 << (AHB_SRAM_AW - 2);

// HTRANS 编码
localparam bit [1:0] AHB_IDLE   = 2'b00;
localparam bit [1:0] AHB_NONSEQ = 2'b10;
localparam bit [1:0] AHB_SEQ    = 2'b11;

// HBURST 编码
localparam bit [2:0] AHB_SINGLE = 3'b000;
localparam bit [2:0] AHB_INCR   = 3'b001;   // 不定长递增
localparam bit [2:0] AHB_WRAP4  = 3'b010;   // 4 拍回卷
localparam bit [2:0] AHB_INCR4  = 3'b011;
localparam bit [2:0] AHB_WRAP8  = 3'b100;   // 8 拍回卷
localparam bit [2:0] AHB_INCR8  = 3'b101;
localparam bit [2:0] AHB_WRAP16 = 3'b110;   // 16 拍回卷
localparam bit [2:0] AHB_INCR16 = 3'b111;

// HSIZE 编码
localparam bit [2:0] AHB_SIZE_BYTE = 3'd0;
localparam bit [2:0] AHB_SIZE_HALF = 3'd1;
localparam bit [2:0] AHB_SIZE_WORD = 3'd2;

`endif
