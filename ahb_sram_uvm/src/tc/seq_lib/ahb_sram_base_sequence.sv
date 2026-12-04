//============================================================================
//  File      : ahb_sram_base_sequence.sv
//  Brief     : 序列基类（单拍读 / 写、突发、lane 对齐）
//============================================================================
`ifndef AHB_SRAM_BASE_SEQUENCE__SV
`define AHB_SRAM_BASE_SEQUENCE__SV

class ahb_sram_base_sequence extends uvm_sequence #(ahb_sram_item);

    `uvm_object_utils(ahb_sram_base_sequence)

    function new(string name = "ahb_sram_base_sequence");
        super.new(name);
    endfunction

    // 按 AHB 字节通道规则把数据放到正确 lane
    function bit [31:0] lane_data(bit [31:0] a, bit [31:0] d, bit [2:0] sz);
        case (sz)
            AHB_SIZE_BYTE: return d << (8 * a[1:0]);
            AHB_SIZE_HALF: return d << (a[1] ? 16 : 0);
            default:       return d;
        endcase
    endfunction

    // 通用发送：beats=1 单拍，4/8/16 突发
    task automatic send(bit wr, bit [31:0] a, bit [2:0] sz,
                        int unsigned beats, bit [31:0] first_data = 32'h0);
        ahb_sram_item it;
        it = ahb_sram_item::type_id::create("it");
        start_item(it);
        it.write  = wr;
        it.addr   = a;
        it.size   = sz;
        it.beats  = beats;
        it.hburst = (beats == 4)  ? AHB_INCR4  :
                    (beats == 8)  ? AHB_INCR8  :
                    (beats == 16) ? AHB_INCR16 : AHB_SINGLE;
        if (wr)
            for (int i = 0; i < beats; i++)
                it.wdata.push_back(first_data + i * (1 << sz));
        finish_item(it);
    endtask

    // 指定突发类型发送（INCR / WRAP4 / WRAP8 / WRAP16 / INCR16 等）
    task automatic send_burst(bit wr, bit [31:0] a, bit [2:0] sz, bit [2:0] burst,
                              int unsigned beats, bit [31:0] first_data = 32'h0);
        ahb_sram_item it;
        it = ahb_sram_item::type_id::create("it");
        start_item(it);
        it.write  = wr;
        it.addr   = a;
        it.size   = sz;
        it.beats  = beats;
        it.hburst = burst;
        if (wr)
            for (int i = 0; i < beats; i++)
                it.wdata.push_back(first_data + i * (1 << sz));
        finish_item(it);
    endtask

    task wr(bit [31:0] a, bit [31:0] d, bit [2:0] sz);
        send(1'b1, a, sz, 1, lane_data(a, d, sz));
    endtask

    task rd(bit [31:0] a, bit [2:0] sz);
        send(1'b0, a, sz, 1);
    endtask

endclass

`endif
