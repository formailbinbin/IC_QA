//============================================================================
//  File      : ahb_sram_sequence.sv
//  Brief     : 回归序列（T1~T6）
//============================================================================
`ifndef AHB_SRAM_SEQUENCE__SV
`define AHB_SRAM_SEQUENCE__SV

class ahb_sram_sequence extends ahb_sram_base_sequence;

    `uvm_object_utils(ahb_sram_sequence)

    function new(string name = "ahb_sram_sequence");
        super.new(name);
    endfunction

    task body();
        int unsigned idx;
        bit [31:0]   w;

        `uvm_info("SEQ", "===== T1 单字读写 =====", UVM_LOW)
        wr(32'h0000_0000, 32'hDEAD_BEEF, AHB_SIZE_WORD);
        rd(32'h0000_0000, AHB_SIZE_WORD);
        wr(32'h0000_03FC, 32'h1234_5678, AHB_SIZE_WORD);
        rd(32'h0000_03FC, AHB_SIZE_WORD);

        `uvm_info("SEQ", "===== T2 半字读写 =====", UVM_LOW)
        wr(32'h0000_0010, 32'hAAAA_BBBB, AHB_SIZE_WORD);
        wr(32'h0000_0010, 32'h0000_1234, AHB_SIZE_HALF);
        wr(32'h0000_0012, 32'h0000_5678, AHB_SIZE_HALF);
        rd(32'h0000_0010, AHB_SIZE_HALF);
        rd(32'h0000_0012, AHB_SIZE_HALF);
        rd(32'h0000_0010, AHB_SIZE_WORD);

        `uvm_info("SEQ", "===== T3 字节读写 =====", UVM_LOW)
        wr(32'h0000_0020, 32'h1122_3344, AHB_SIZE_WORD);
        for (int i = 0; i < 4; i++)
            wr(32'h0000_0020 + i, 32'h0000_00A0 + i, AHB_SIZE_BYTE);
        for (int i = 0; i < 4; i++)
            rd(32'h0000_0020 + i, AHB_SIZE_BYTE);
        rd(32'h0000_0020, AHB_SIZE_WORD);

        `uvm_info("SEQ", "===== T4 INCR4 突发写读 =====", UVM_LOW)
        send(1'b1, 32'h0000_0040, AHB_SIZE_WORD, 4, 32'hC0DE_0000);
        send(1'b0, 32'h0000_0040, AHB_SIZE_WORD, 4);

        `uvm_info("SEQ", "===== T5 INCR8 突发写读 =====", UVM_LOW)
        send(1'b1, 32'h0000_0100, AHB_SIZE_WORD, 8, 32'hBEEF_0000);
        send(1'b0, 32'h0000_0100, AHB_SIZE_WORD, 8);

        `uvm_info("SEQ", "===== T6 随机单字读写 200 次 =====", UVM_LOW)
        for (int i = 0; i < 200; i++) begin
            idx = $urandom_range(0, AHB_SRAM_DEPTH - 1);
            w   = $urandom();
            wr(idx * 4, w, AHB_SIZE_WORD);
            rd(idx * 4, AHB_SIZE_WORD);
        end

        `uvm_info("SEQ", "回归序列结束", UVM_LOW)
    endtask

endclass

`endif
