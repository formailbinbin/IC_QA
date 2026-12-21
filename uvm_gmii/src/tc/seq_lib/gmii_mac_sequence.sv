//============================================================================
//  File      : gmii_mac_sequence.sv
//  Brief     : 主回归序列：全双工收发 / 地址过滤 / 接收错误 / 长度边界 /
//              帧间间隙 / TX_ER / 半双工 / 冲突重传 / 过度冲突 / 载波侦听 /
//              接收缓冲溢出 / 背靠背 / 发送 FIFO 压力 / 接收反压 / 错误优先级 /
//              使能门控 / STATUS 与中断 / 计数器清零 / 计数器比对
//============================================================================
`ifndef GMII_MAC_SEQUENCE__SV
`define GMII_MAC_SEQUENCE__SV

`timescale 1ns/1ps

class gmii_mac_sequence extends gmii_mac_v_sequence;

    `uvm_object_utils(gmii_mac_sequence)

    function new(string name = "gmii_mac_sequence");
        super.new(name);
    endfunction

    task body();
        setup();

        scn_tx_full_duplex();
        scn_rx_full_duplex();
        scn_addr_filter();
        scn_rx_errors();
        scn_len_limits();
        scn_ipg();
        scn_tx_er();

        scn_half_duplex();
        scn_collision();
        scn_collision_pos();
        scn_excessive_collision();
        scn_defer();

        scn_rx_ovf();

        scn_back_to_back();
        scn_tx_fifo_pressure();
        scn_rx_backpressure();
        scn_error_priority();
        scn_enable_gate();
        scn_status_irq();
        scn_cnt_clr();

        scn_final();
    endtask

endclass

`endif
