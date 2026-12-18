//============================================================================
//  File      : gmii_apb_item.sv
//  Brief     : APB 单拍事务
//============================================================================
`ifndef GMII_APB_ITEM__SV
`define GMII_APB_ITEM__SV

`timescale 1ns/1ps

class gmii_apb_item extends uvm_sequence_item;

    rand bit        write;
    rand bit [31:0] addr;
    rand bit [31:0] data;      // 写：PWDATA；读：driver / monitor 回填 PRDATA
         bit        slverr;
         bit        irq;       // 访问拍采样到的中断电平

    `uvm_object_utils_begin(gmii_apb_item)
        `uvm_field_int(write,  UVM_ALL_ON)
        `uvm_field_int(addr,   UVM_ALL_ON)
        `uvm_field_int(data,   UVM_ALL_ON)
        `uvm_field_int(slverr, UVM_ALL_ON)
        `uvm_field_int(irq,    UVM_ALL_ON)
    `uvm_object_utils_end

    function new(string name = "gmii_apb_item");
        super.new(name);
    endfunction

    function string convert2string();
        return $sformatf("%s addr=0x%02h data=0x%08h slverr=%0b irq=%0b",
                         write ? "WR" : "RD", addr[7:0], data, slverr, irq);
    endfunction

endclass

`endif
