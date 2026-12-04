//============================================================================
//  File      : ahb_sram_rm.sv
//  Brief     : 参考模型 / 计分板（按字节通道读写比对）
//============================================================================
`ifndef AHB_SRAM_RM__SV
`define AHB_SRAM_RM__SV

class ahb_sram_rm extends uvm_scoreboard;

    `uvm_component_utils(ahb_sram_rm)

    uvm_analysis_imp #(ahb_sram_item, ahb_sram_rm) imp;

    bit [31:0] ref_mem [0:AHB_SRAM_DEPTH-1];
    int        checks;
    int        errors;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        imp = new("imp", this);
        foreach (ref_mem[i]) ref_mem[i] = 32'h0;
    endfunction

    function void write(ahb_sram_item tr);
        int        idx;
        int        sh;
        bit [31:0] mask;

        idx = tr.addr[AHB_SRAM_AW-1:2];
        case (tr.size)
            AHB_SIZE_BYTE: begin sh = 8 * tr.addr[1:0];    mask = 32'h0000_00FF << sh; end
            AHB_SIZE_HALF: begin sh = tr.addr[1] ? 16 : 0; mask = 32'h0000_FFFF << sh; end
            default:       begin sh = 0;                   mask = 32'hFFFF_FFFF;       end
        endcase

        checks++;
        if (tr.write) begin
            if (tr.wdata.size() == 0) begin
                errors++;
                `uvm_error("RM", $sformatf("写事务没有数据: %s", tr.convert2string()))
                return;
            end
            ref_mem[idx] = (ref_mem[idx] & ~mask) | (tr.wdata[0] & mask);
        end else begin
            if (tr.rdata.size() == 0) begin
                errors++;
                `uvm_error("RM", $sformatf("读事务没有数据: %s", tr.convert2string()))
                return;
            end
            if ((tr.rdata[0] & mask) !== (ref_mem[idx] & mask)) begin
                errors++;
                `uvm_error("RM", $sformatf("读数据错 addr=0x%04h size=%0d exp=0x%08h got=0x%08h mask=0x%08h",
                                           tr.addr, tr.size, ref_mem[idx], tr.rdata[0], mask))
            end
        end
    endfunction

    function void report_phase(uvm_phase phase);
        if (errors == 0)
            `uvm_info("RM", $sformatf("TEST PASS  checks=%0d errors=%0d", checks, errors), UVM_NONE)
        else
            `uvm_error("RM", $sformatf("TEST FAILED  checks=%0d errors=%0d", checks, errors))
    endfunction

endclass

`endif
