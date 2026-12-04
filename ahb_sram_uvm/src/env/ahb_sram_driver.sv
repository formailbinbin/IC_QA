//============================================================================
//  File      : ahb_sram_driver.sv
//  Brief     : AHB-Lite 主机驱动器（地址相位 + 数据相位两级流水）
//============================================================================
`ifndef AHB_SRAM_DRIVER__SV
`define AHB_SRAM_DRIVER__SV

class ahb_sram_driver extends uvm_driver #(ahb_sram_item);

    `uvm_component_utils(ahb_sram_driver)

    virtual ahb_sram_if vif;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual ahb_sram_if)::get(this, "", "vif", vif))
            `uvm_fatal("NOVIF", "未配置 virtual ahb_sram_if")
    endfunction

    task run_phase(uvm_phase phase);
        idle();
        // 等复位释放后再接事务
        wait (vif.HRESETn === 1'b1);
        repeat (2) @(vif.drv_cb);

        forever begin
            ahb_sram_item tr;
            seq_item_port.get_next_item(tr);
            drive(tr);
            seq_item_port.item_done();
        end
    endtask

    task automatic idle();
        @(vif.drv_cb);
        vif.drv_cb.HSEL   <= 1'b0;
        vif.drv_cb.HTRANS <= AHB_IDLE;
        vif.drv_cb.HWRITE <= 1'b0;
        vif.drv_cb.HSIZE  <= AHB_SIZE_WORD;
        vif.drv_cb.HBURST <= AHB_SINGLE;
        vif.drv_cb.HADDR  <= '0;
        vif.drv_cb.HWDATA <= '0;
    endtask

    task automatic drive(ahb_sram_item tr);
        bit [2:0]  hburst;
        bit [31:0] base;
        bit [31:0] a;
        int        inc;
        int        total;

        inc    = 1 << tr.size;
        hburst = tr.hburst;
        total  = tr.beats * inc;

        // WRAP：地址在 total 字节对齐的边界内循环；INCR* 则从首地址顺序递增
        if (hburst inside {AHB_WRAP4, AHB_WRAP8, AHB_WRAP16})
            base = tr.addr & ~(total - 1);
        else
            base = tr.addr;

        // 第 0 拍地址相位（NONSEQ）
        @(vif.drv_cb);
        vif.drv_cb.HSEL   <= 1'b1;
        vif.drv_cb.HADDR  <= tr.addr[AHB_SRAM_AW-1:0];
        vif.drv_cb.HTRANS <= AHB_NONSEQ;
        vif.drv_cb.HWRITE <= tr.write;
        vif.drv_cb.HSIZE  <= tr.size;
        vif.drv_cb.HBURST <= hburst;

        for (int i = 0; i < tr.beats; i++) begin
            @(vif.drv_cb);
            // 第 i 拍的数据相位
            if (tr.write) vif.drv_cb.HWDATA <= tr.wdata[i];

            if (i + 1 < tr.beats) begin
                // 下一拍地址相位（SEQ）：回卷公式对 INCR 同样成立（base=首地址）
                a = base + ((tr.addr - base + (i + 1) * inc) % total);
                vif.drv_cb.HSEL   <= 1'b1;
                vif.drv_cb.HADDR  <= a[AHB_SRAM_AW-1:0];
                vif.drv_cb.HTRANS <= AHB_SEQ;
                vif.drv_cb.HWRITE <= tr.write;
                vif.drv_cb.HSIZE  <= tr.size;
                vif.drv_cb.HBURST <= hburst;
            end else begin
                vif.drv_cb.HSEL   <= 1'b0;
                vif.drv_cb.HTRANS <= AHB_IDLE;
                vif.drv_cb.HBURST <= AHB_SINGLE;
            end
        end

        // 写数据保持到最后一个数据相位结束
        @(vif.drv_cb);
        vif.drv_cb.HWDATA <= '0;
        vif.drv_cb.HADDR  <= '0;
    endtask

endclass

`endif
