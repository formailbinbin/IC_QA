//============================================================================
//  File      : gmii_mac_rx_sequence.sv
//  Brief     : 接收方向回归序列：全双工接收 / 地址过滤 / 接收错误 /
//              长度边界 / 接收缓冲溢出
//============================================================================
`ifndef GMII_MAC_RX_SEQUENCE__SV
`define GMII_MAC_RX_SEQUENCE__SV

`timescale 1ns/1ps

class gmii_mac_rx_sequence extends gmii_mac_v_sequence;

    `uvm_object_utils(gmii_mac_rx_sequence)

    function new(string name = "gmii_mac_rx_sequence");
        super.new(name);
    endfunction

    task body();
        setup();
        env.chk.chk_tx = 1'b0;     // 本序列不检查发送方向

        scn_rx_full_duplex();
        scn_addr_filter();
        scn_rx_errors();
        scn_len_limits();
        scn_rx_ovf();

        scn_final();
    endtask

endclass

`endif
