//============================================================================
//  File      : axi4_dma_driver.sv
//  Brief     : CSR 口 AXI4-Lite 主机驱动器（单拍读/写，读数据回填 item）
//============================================================================
`ifndef AXI4_DMA_DRIVER__SV
`define AXI4_DMA_DRIVER__SV

class axi4_dma_driver extends uvm_driver #(axi4_lite_item);

    `uvm_component_utils(axi4_dma_driver)

    virtual axi4_lite_if vif;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual axi4_lite_if)::get(this, "", "vif", vif))
            `uvm_fatal("NOVIF", "未配置 virtual axi4_lite_if")
    endfunction

    task run_phase(uvm_phase phase);
        idle();
        // 等复位释放后再接事务
        wait (vif.ARESETn === 1'b1);
        repeat (2) @(vif.drv_cb);

        forever begin
            axi4_lite_item tr;
            seq_item_port.get_next_item(tr);
            drive(tr);
            seq_item_port.item_done();
        end
    endtask

    task automatic idle();
        @(vif.drv_cb);
        vif.drv_cb.AWVALID <= 1'b0;
        vif.drv_cb.AWADDR  <= '0;
        vif.drv_cb.WVALID  <= 1'b0;
        vif.drv_cb.WDATA   <= '0;
        vif.drv_cb.WSTRB   <= '0;
        vif.drv_cb.BREADY  <= 1'b0;
        vif.drv_cb.ARVALID <= 1'b0;
        vif.drv_cb.ARADDR  <= '0;
        vif.drv_cb.RREADY  <= 1'b0;
    endtask

    task automatic drive(axi4_lite_item tr);
        if (tr.write) begin
            // AW 与 W 同拍发起；两路各自握手后立即撤销 VALID
            @(vif.drv_cb);
            vif.drv_cb.AWADDR  <= tr.addr[AXI4_AW-1:0];
            vif.drv_cb.AWVALID <= 1'b1;
            vif.drv_cb.WDATA   <= tr.data;
            vif.drv_cb.WSTRB   <= {(AXI4_DW/8){1'b1}};
            vif.drv_cb.WVALID  <= 1'b1;

            fork
                begin
                    do @(vif.drv_cb); while (!vif.drv_cb.AWREADY);
                    vif.drv_cb.AWVALID <= 1'b0;
                end
                begin
                    do @(vif.drv_cb); while (!vif.drv_cb.WREADY);
                    vif.drv_cb.WVALID <= 1'b0;
                end
            join

            // 等待写响应
            vif.drv_cb.BREADY <= 1'b1;
            do @(vif.drv_cb); while (!vif.drv_cb.BVALID);
            tr.resp = vif.drv_cb.BRESP;
            vif.drv_cb.BREADY <= 1'b0;
        end
        else begin
            // 读地址通道
            @(vif.drv_cb);
            vif.drv_cb.ARADDR  <= tr.addr[AXI4_AW-1:0];
            vif.drv_cb.ARVALID <= 1'b1;
            do @(vif.drv_cb); while (!vif.drv_cb.ARREADY);
            vif.drv_cb.ARVALID <= 1'b0;

            // 读数据通道（单拍）
            vif.drv_cb.RREADY <= 1'b1;
            do @(vif.drv_cb); while (!vif.drv_cb.RVALID);
            tr.data = vif.drv_cb.RDATA;
            tr.resp = vif.drv_cb.RRESP;
            vif.drv_cb.RREADY <= 1'b0;
        end
    endtask

endclass

`endif
