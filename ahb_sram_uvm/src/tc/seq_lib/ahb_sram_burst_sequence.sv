//============================================================================
//  File      : ahb_sram_burst_sequence.sv
//  Brief     : 突发补充序列（T7~T11：INCR16 / INCR / WRAP4 / WRAP8 / WRAP16）
//============================================================================
`ifndef AHB_SRAM_BURST_SEQUENCE__SV
`define AHB_SRAM_BURST_SEQUENCE__SV

class ahb_sram_burst_sequence extends ahb_sram_base_sequence;

    `uvm_object_utils(ahb_sram_burst_sequence)

    function new(string name = "ahb_sram_burst_sequence");
        super.new(name);
    endfunction

    task body();
        `uvm_info("SEQ", "===== T7 INCR16 突发写读 =====", UVM_LOW)
        send_burst(1'b1, 32'h0000_0200, AHB_SIZE_WORD, AHB_INCR16, 16, 32'hA5A5_0000);
        send_burst(1'b0, 32'h0000_0200, AHB_SIZE_WORD, AHB_INCR16, 16);

        `uvm_info("SEQ", "===== T8 INCR 不定长突发写读（6 拍）=====", UVM_LOW)
        send_burst(1'b1, 32'h0000_0300, AHB_SIZE_WORD, AHB_INCR, 6, 32'h5A5A_0000);
        send_burst(1'b0, 32'h0000_0300, AHB_SIZE_WORD, AHB_INCR, 6);

        `uvm_info("SEQ", "===== T9 WRAP4 写读（起始 0x108，回卷到 0x100）=====", UVM_LOW)
        send_burst(1'b1, 32'h0000_0108, AHB_SIZE_WORD, AHB_WRAP4, 4, 32'h1111_0000);
        send_burst(1'b0, 32'h0000_0108, AHB_SIZE_WORD, AHB_WRAP4, 4);

        `uvm_info("SEQ", "===== T10 WRAP8 写读（起始 0x218，回卷到 0x200）=====", UVM_LOW)
        send_burst(1'b1, 32'h0000_0218, AHB_SIZE_WORD, AHB_WRAP8, 8, 32'h2222_0000);
        send_burst(1'b0, 32'h0000_0218, AHB_SIZE_WORD, AHB_WRAP8, 8);

        `uvm_info("SEQ", "===== T11 WRAP16 写读（起始 0x418，回卷到 0x400）=====", UVM_LOW)
        send_burst(1'b1, 32'h0000_0418, AHB_SIZE_WORD, AHB_WRAP16, 16, 32'h3333_0000);
        send_burst(1'b0, 32'h0000_0418, AHB_SIZE_WORD, AHB_WRAP16, 16);

        `uvm_info("SEQ", "突发补充序列结束", UVM_LOW)
    endtask

endclass

`endif
