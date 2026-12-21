//============================================================================
//  File      : gmii_mac_tx_sequence.sv
//  Brief     : 发送方向回归序列：全双工发送 / 帧间间隙 / TX_ER / 半双工 /
//              冲突重传 / 过度冲突 / 载波侦听
//============================================================================
`ifndef GMII_MAC_TX_SEQUENCE__SV
`define GMII_MAC_TX_SEQUENCE__SV

`timescale 1ns/1ps

class gmii_mac_tx_sequence extends gmii_mac_v_sequence;

    `uvm_object_utils(gmii_mac_tx_sequence)

    function new(string name = "gmii_mac_tx_sequence");
        super.new(name);
    endfunction

    task body();
        setup();
        env.chk.chk_rx = 1'b0;     // 本序列不检查接收方向

        scn_tx_full_duplex();
        scn_ipg();
        scn_tx_er();

        scn_half_duplex();
        scn_collision();
        scn_collision_pos();
        scn_excessive_collision();
        scn_defer();

        scn_final();
    endtask

endclass

`endif
