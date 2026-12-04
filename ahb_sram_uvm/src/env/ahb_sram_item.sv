//============================================================================
//  File      : ahb_sram_item.sv
//  Brief     : AHB 事务（单拍或一个突发）
//============================================================================
`ifndef AHB_SRAM_ITEM__SV
`define AHB_SRAM_ITEM__SV

class ahb_sram_item extends uvm_sequence_item;

    bit          write;         // 1=写, 0=读
    bit [31:0]   addr;          // 首地址
    bit [2:0]    size;          // HSIZE
    bit [2:0]    hburst;        // HBURST：SINGLE/INCR/INCR4~16/WRAP4~16
    int unsigned beats;         // 拍数（INCR 可为任意值）
    bit [31:0]   wdata[$];      // 写数据，长度 = beats
    bit [31:0]   rdata[$];      // 读数据，由 monitor 填充

    `uvm_object_utils(ahb_sram_item)

    function new(string name = "ahb_sram_item");
        super.new(name);
    endfunction

    function string convert2string();
        return $sformatf("%s addr=0x%04h size=%0d beats=%0d nwdata=%0d",
                         write ? "WR" : "RD", addr, size, beats, wdata.size());
    endfunction

endclass

`endif
