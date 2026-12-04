//============================================================================
//  File      : ahb_sram_coverage.sv
//  Brief     : 功能覆盖率（SIZE x WRITE 交叉 + 地址低 2 位）
//============================================================================
`ifndef AHB_SRAM_COVERAGE__SV
`define AHB_SRAM_COVERAGE__SV

class ahb_sram_coverage extends uvm_subscriber #(ahb_sram_item);

    `uvm_component_utils(ahb_sram_coverage)

    ahb_sram_item m_item;

    covergroup cg;
        option.per_instance = 1;
        cp_size : coverpoint m_item.size {
            bins b_byte = {AHB_SIZE_BYTE};
            bins b_half = {AHB_SIZE_HALF};
            bins b_word = {AHB_SIZE_WORD};
        }
        cp_write : coverpoint m_item.write;
        cp_lane  : coverpoint m_item.addr[1:0];
        cx_size_write : cross cp_size, cp_write;
    endgroup

    function new(string name, uvm_component parent);
        super.new(name, parent);
        cg = new();
    endfunction

    function void write(ahb_sram_item t);
        m_item = t;
        cg.sample();
    endfunction

endclass

`endif
