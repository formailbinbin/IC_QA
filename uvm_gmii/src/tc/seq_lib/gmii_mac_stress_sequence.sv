//============================================================================
//  File      : gmii_mac_stress_sequence.sv
//  Brief     : 随机压力序列：收发并发 + 随机帧长 / 目的地址 / 帧间空闲 /
//              错误注入 + 主机接收流随机反压
//              - 发送线程、接收线程、反压线程并行运行，覆盖单向场景无法触及的
//                收发同时进行与随机组合
//              - 并发期间不读写 STATUS / 计数器、不改 IPG / MAX_LEN，避免
//                「模型与 DUT 事件时刻不同」造成的误报；收尾统一核对
//============================================================================
`ifndef GMII_MAC_STRESS_SEQUENCE__SV
`define GMII_MAC_STRESS_SEQUENCE__SV

`timescale 1ns/1ps

class gmii_mac_stress_sequence extends gmii_mac_v_sequence;

    `uvm_object_utils(gmii_mac_stress_sequence)

    int unsigned n_tx = 40;
    int unsigned n_rx = 40;
    int unsigned n_ctrl = 24;

    function new(string name = "gmii_mac_stress_sequence");
        super.new(name);
    endfunction

    task body();
        setup();

        cfg_mac_addr(GMII_DEFAULT_MAC);
        cfg_ctrl(1'b1, 1'b1, 1'b1, 1'b0, 1'b1, 1'b0, 1'b1);    // 全双工
        settle();
        clr_status();
        settle();

        fork
            tx_thread();
            rx_thread();
            ctrl_thread();
        join

        wait_tx_idle();
        wait_rx_drain();
        settle();
        clr_status();
        scn_final();
    endtask

    //--------------------------------------------------------------------
    //  发送线程：随机帧长（1 ~ 1514）+ 随机字节间空闲
    //--------------------------------------------------------------------
    task tx_thread();
        for (int i = 0; i < n_tx; i++)
            send_tx_frame(mk_frame($urandom_range(1, 1514), GMII_DEFAULT_MAC),
                          $urandom_range(0, 3));
    endtask

    //--------------------------------------------------------------------
    //  接收线程：随机帧长 + 随机目的地址 + 低概率错误注入 + 随机帧间空闲
    //--------------------------------------------------------------------
    task rx_thread();
        bit [47:0] da;

        for (int i = 0; i < n_rx; i++) begin
            case ($urandom_range(0, 3))
                0:       da = GMII_DEFAULT_MAC;        // 单播匹配
                1:       da = GMII_BROADCAST;          // 广播
                2:       da = 48'h0011_2233_4466;      // 单播不匹配
                default: da = 48'h0111_2233_4455;      // 组播
            endcase
            send_phy_frame(mk_frame($urandom_range(60, 1514), da),
                           ($urandom_range(0, 9)  == 0),     // 10% CRC 错误
                           ($urandom_range(0, 19) == 0),     // 5% RX_ER
                           ($urandom_range(0, 19) == 0),     // 5% 前导码错误
                           $urandom_range(0, 20));           // 随机帧间空闲
        end
    endtask

    //--------------------------------------------------------------------
    //  反压线程：随机挂起主机接收流，驱动接收缓冲 / 描述符占用变化
    //--------------------------------------------------------------------
    task ctrl_thread();
        for (int i = 0; i < n_ctrl; i++) begin
            #($urandom_range(2000, 8000));
            hrx_stall($urandom_range(0, 30));
        end
    endtask

endclass

`endif
