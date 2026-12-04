//============================================================================
//  File      : harness.sv
//  Brief     : UVM 顶层（时钟/复位/接口/DUT/config_db/run_test）
//============================================================================
`ifndef HARNESS__SV
`define HARNESS__SV

`timescale 1ns/1ps

module harness();

    logic HCLK;
    logic HRESETn;

    initial HCLK = 1'b0;
    always #5 HCLK = ~HCLK;             // 100MHz

    initial begin
        HRESETn = 1'b0;
        repeat (4) @(posedge HCLK);
        HRESETn = 1'b1;
    end

    ahb_sram_if u_if (
        .HCLK    (HCLK),
        .HRESETn (HRESETn)
    );

    ahb_sram #(
        .AW    (AHB_SRAM_AW),
        .DW    (AHB_SRAM_DW),
        .DEPTH (AHB_SRAM_DEPTH)
    ) dut (
        .HCLK      (HCLK),
        .HRESETn   (HRESETn),
        .HSEL      (u_if.HSEL),
        .HADDR     (u_if.HADDR),
        .HTRANS    (u_if.HTRANS),
        .HWRITE    (u_if.HWRITE),
        .HSIZE     (u_if.HSIZE),
        .HBURST    (u_if.HBURST),
        .HWDATA    (u_if.HWDATA),
        .HREADY    (u_if.HREADY),
        .HREADYOUT (u_if.HREADYOUT),
        .HRESP     (u_if.HRESP),
        .HRDATA    (u_if.HRDATA)
    );

    initial begin
        uvm_config_db#(virtual ahb_sram_if)::set(null, "*", "vif", u_if);
        run_test();
    end

    // 超时保护
    initial begin
        #2_000_000;
        `uvm_fatal("TIMEOUT", "仿真超时")
    end

endmodule

`endif
