//============================================================================
//  File      : ral_CSR_GMII.sv
//  Brief     : GMII MAC CSR 的寄存器模型（reggen 风格：逐寄存器一个 uvm_reg
//              子类 + 单一 uvm_reg_block），地址与 rtl/gmii_mac_csr.v 一一对应
//    0x00 CTRL      RW   [0]TX_EN [1]RX_EN [2]FULL_DUPLEX [3]PROMISC
//                         [4]CRC_CHK [5]TX_ER_INJECT [6]保留 [7]IRQ_EN
//    0x04 STATUS    W1C  粘性状态位，写 1 清除，复位 0
//    0x08 ADDR_LO   RW   MAC 地址低 32 位
//    0x0C ADDR_HI   RW   MAC 地址高 16 位
//    0x10 IPG       RW   帧间间隙，复位 12
//    0x14 MAX_LEN   RW   接收帧长上限，复位 1518
//    0x18 SLOT      RW   冲突退避时隙，复位 64
//    0x1C CNT_CLR   RW   [0] 写 1 清零统计计数器（读回 0）
//    0x20 TX_CNT    RO   发送帧计数
//    0x24 RX_CNT    RO   接收帧计数
//    0x28 ERR_CNT   RO   接收错误计数
//    0x2C COL_CNT   RO   冲突计数
//    0x30 VERSION   RO   版本号 0x474D0100
//============================================================================
`ifndef RAL_CSR_GMII__SV
`define RAL_CSR_GMII__SV

`timescale 1ns/1ps

//------------------------------------------------------------------------
// 0x00 CTRL
//------------------------------------------------------------------------
class ral_reg_CSR_GMII_CSR_CTRL extends uvm_reg;

    rand uvm_reg_field TX_EN;
    rand uvm_reg_field RX_EN;
    rand uvm_reg_field FULL_DUPLEX;
    rand uvm_reg_field PROMISC;
    rand uvm_reg_field CRC_CHK;
    rand uvm_reg_field TX_ER_INJECT;
         uvm_reg_field RSVD_6;
    rand uvm_reg_field IRQ_EN;

    `uvm_object_utils(ral_reg_CSR_GMII_CSR_CTRL)

    function new(string name = "ral_reg_CSR_GMII_CSR_CTRL");
        super.new(name, 32, build_coverage(UVM_NO_COVERAGE));
    endfunction

    virtual function void build();
        this.TX_EN        = uvm_reg_field::type_id::create("TX_EN");
        this.RX_EN        = uvm_reg_field::type_id::create("RX_EN");
        this.FULL_DUPLEX  = uvm_reg_field::type_id::create("FULL_DUPLEX");
        this.PROMISC      = uvm_reg_field::type_id::create("PROMISC");
        this.CRC_CHK      = uvm_reg_field::type_id::create("CRC_CHK");
        this.TX_ER_INJECT = uvm_reg_field::type_id::create("TX_ER_INJECT");
        this.RSVD_6       = uvm_reg_field::type_id::create("RSVD_6");
        this.IRQ_EN       = uvm_reg_field::type_id::create("IRQ_EN");

        this.TX_EN.configure       (this, 1, 0, "RW", 0, 1'b0, 1, 1, 0);
        this.RX_EN.configure       (this, 1, 1, "RW", 0, 1'b0, 1, 1, 0);
        this.FULL_DUPLEX.configure (this, 1, 2, "RW", 0, 1'b0, 1, 1, 0);
        this.PROMISC.configure     (this, 1, 3, "RW", 0, 1'b0, 1, 1, 0);
        this.CRC_CHK.configure     (this, 1, 4, "RW", 0, 1'b1, 1, 1, 0);
        this.TX_ER_INJECT.configure(this, 1, 5, "RW", 0, 1'b0, 1, 1, 0);
        this.RSVD_6.configure      (this, 1, 6, "RO", 0, 1'b0, 1, 0, 0);
        this.IRQ_EN.configure      (this, 1, 7, "RW", 0, 1'b0, 1, 1, 0);
    endfunction

endclass

//------------------------------------------------------------------------
// 0x04 STATUS（W1C 粘性位）
//------------------------------------------------------------------------
class ral_reg_CSR_GMII_CSR_STATUS extends uvm_reg;

    uvm_reg_field TX_DONE;
    uvm_reg_field TX_ERR;
    uvm_reg_field RX_DONE;
    uvm_reg_field RX_CRC_ERR;
    uvm_reg_field RX_FRAME_ERR;
    uvm_reg_field RX_LEN_ERR;
    uvm_reg_field RX_OVF;
    uvm_reg_field TX_COL;

    `uvm_object_utils(ral_reg_CSR_GMII_CSR_STATUS)

    function new(string name = "ral_reg_CSR_GMII_CSR_STATUS");
        super.new(name, 32, build_coverage(UVM_NO_COVERAGE));
    endfunction

    virtual function void build();
        this.TX_DONE      = uvm_reg_field::type_id::create("TX_DONE");
        this.TX_ERR       = uvm_reg_field::type_id::create("TX_ERR");
        this.RX_DONE      = uvm_reg_field::type_id::create("RX_DONE");
        this.RX_CRC_ERR   = uvm_reg_field::type_id::create("RX_CRC_ERR");
        this.RX_FRAME_ERR = uvm_reg_field::type_id::create("RX_FRAME_ERR");
        this.RX_LEN_ERR   = uvm_reg_field::type_id::create("RX_LEN_ERR");
        this.RX_OVF       = uvm_reg_field::type_id::create("RX_OVF");
        this.TX_COL       = uvm_reg_field::type_id::create("TX_COL");

        this.TX_DONE.configure      (this, 1, 0, "W1C", 1, 1'b0, 1, 0, 0);
        this.TX_ERR.configure       (this, 1, 1, "W1C", 1, 1'b0, 1, 0, 0);
        this.RX_DONE.configure      (this, 1, 2, "W1C", 1, 1'b0, 1, 0, 0);
        this.RX_CRC_ERR.configure   (this, 1, 3, "W1C", 1, 1'b0, 1, 0, 0);
        this.RX_FRAME_ERR.configure (this, 1, 4, "W1C", 1, 1'b0, 1, 0, 0);
        this.RX_LEN_ERR.configure   (this, 1, 5, "W1C", 1, 1'b0, 1, 0, 0);
        this.RX_OVF.configure       (this, 1, 6, "W1C", 1, 1'b0, 1, 0, 0);
        this.TX_COL.configure       (this, 1, 7, "W1C", 1, 1'b0, 1, 0, 0);
    endfunction

endclass

//------------------------------------------------------------------------
// 0x08 ADDR_LO
//------------------------------------------------------------------------
class ral_reg_CSR_GMII_CSR_ADDR_LO extends uvm_reg;

    rand uvm_reg_field MAC_ADDR_LO;

    `uvm_object_utils(ral_reg_CSR_GMII_CSR_ADDR_LO)

    function new(string name = "ral_reg_CSR_GMII_CSR_ADDR_LO");
        super.new(name, 32, build_coverage(UVM_NO_COVERAGE));
    endfunction

    virtual function void build();
        this.MAC_ADDR_LO = uvm_reg_field::type_id::create("MAC_ADDR_LO");
        this.MAC_ADDR_LO.configure(this, 32, 0, "RW", 0, 32'h0, 1, 1, 0);
    endfunction

endclass

//------------------------------------------------------------------------
// 0x0C ADDR_HI
//------------------------------------------------------------------------
class ral_reg_CSR_GMII_CSR_ADDR_HI extends uvm_reg;

    rand uvm_reg_field MAC_ADDR_HI;

    `uvm_object_utils(ral_reg_CSR_GMII_CSR_ADDR_HI)

    function new(string name = "ral_reg_CSR_GMII_CSR_ADDR_HI");
        super.new(name, 32, build_coverage(UVM_NO_COVERAGE));
    endfunction

    virtual function void build();
        this.MAC_ADDR_HI = uvm_reg_field::type_id::create("MAC_ADDR_HI");
        this.MAC_ADDR_HI.configure(this, 16, 0, "RW", 0, 16'h0, 1, 1, 0);
    endfunction

endclass

//------------------------------------------------------------------------
// 0x10 IPG
//------------------------------------------------------------------------
class ral_reg_CSR_GMII_CSR_IPG extends uvm_reg;

    rand uvm_reg_field IPG_CFG;

    `uvm_object_utils(ral_reg_CSR_GMII_CSR_IPG)

    function new(string name = "ral_reg_CSR_GMII_CSR_IPG");
        super.new(name, 32, build_coverage(UVM_NO_COVERAGE));
    endfunction

    virtual function void build();
        this.IPG_CFG = uvm_reg_field::type_id::create("IPG_CFG");
        this.IPG_CFG.configure(this, 8, 0, "RW", 0, 8'd12, 1, 1, 0);
    endfunction

endclass

//------------------------------------------------------------------------
// 0x14 MAX_LEN
//------------------------------------------------------------------------
class ral_reg_CSR_GMII_CSR_MAX_LEN extends uvm_reg;

    rand uvm_reg_field MAX_LEN_CFG;

    `uvm_object_utils(ral_reg_CSR_GMII_CSR_MAX_LEN)

    function new(string name = "ral_reg_CSR_GMII_CSR_MAX_LEN");
        super.new(name, 32, build_coverage(UVM_NO_COVERAGE));
    endfunction

    virtual function void build();
        this.MAX_LEN_CFG = uvm_reg_field::type_id::create("MAX_LEN_CFG");
        this.MAX_LEN_CFG.configure(this, 12, 0, "RW", 0, 12'd1518, 1, 1, 0);
    endfunction

endclass

//------------------------------------------------------------------------
// 0x18 SLOT
//------------------------------------------------------------------------
class ral_reg_CSR_GMII_CSR_SLOT extends uvm_reg;

    rand uvm_reg_field SLOT_CFG;

    `uvm_object_utils(ral_reg_CSR_GMII_CSR_SLOT)

    function new(string name = "ral_reg_CSR_GMII_CSR_SLOT");
        super.new(name, 32, build_coverage(UVM_NO_COVERAGE));
    endfunction

    virtual function void build();
        this.SLOT_CFG = uvm_reg_field::type_id::create("SLOT_CFG");
        this.SLOT_CFG.configure(this, 8, 0, "RW", 0, 8'd64, 1, 1, 0);
    endfunction

endclass

//------------------------------------------------------------------------
// 0x1C CNT_CLR（写 1 清零，读回 0）
//------------------------------------------------------------------------
class ral_reg_CSR_GMII_CSR_CNT_CLR extends uvm_reg;

    uvm_reg_field CNT_CLR;

    `uvm_object_utils(ral_reg_CSR_GMII_CSR_CNT_CLR)

    function new(string name = "ral_reg_CSR_GMII_CSR_CNT_CLR");
        super.new(name, 32, build_coverage(UVM_NO_COVERAGE));
    endfunction

    virtual function void build();
        this.CNT_CLR = uvm_reg_field::type_id::create("CNT_CLR");
        this.CNT_CLR.configure(this, 1, 0, "WC", 0, 1'b0, 1, 0, 0);
    endfunction

endclass

//------------------------------------------------------------------------
// 0x20 TX_CNT（只读统计）
//------------------------------------------------------------------------
class ral_reg_CSR_GMII_CSR_TX_CNT extends uvm_reg;

    uvm_reg_field TX_CNT;

    `uvm_object_utils(ral_reg_CSR_GMII_CSR_TX_CNT)

    function new(string name = "ral_reg_CSR_GMII_CSR_TX_CNT");
        super.new(name, 32, build_coverage(UVM_NO_COVERAGE));
    endfunction

    virtual function void build();
        this.TX_CNT = uvm_reg_field::type_id::create("TX_CNT");
        this.TX_CNT.configure(this, 32, 0, "RO", 1, 32'h0, 1, 0, 0);
    endfunction

endclass

//------------------------------------------------------------------------
// 0x24 RX_CNT
//------------------------------------------------------------------------
class ral_reg_CSR_GMII_CSR_RX_CNT extends uvm_reg;

    uvm_reg_field RX_CNT;

    `uvm_object_utils(ral_reg_CSR_GMII_CSR_RX_CNT)

    function new(string name = "ral_reg_CSR_GMII_CSR_RX_CNT");
        super.new(name, 32, build_coverage(UVM_NO_COVERAGE));
    endfunction

    virtual function void build();
        this.RX_CNT = uvm_reg_field::type_id::create("RX_CNT");
        this.RX_CNT.configure(this, 32, 0, "RO", 1, 32'h0, 1, 0, 0);
    endfunction

endclass

//------------------------------------------------------------------------
// 0x28 ERR_CNT
//------------------------------------------------------------------------
class ral_reg_CSR_GMII_CSR_ERR_CNT extends uvm_reg;

    uvm_reg_field ERR_CNT;

    `uvm_object_utils(ral_reg_CSR_GMII_CSR_ERR_CNT)

    function new(string name = "ral_reg_CSR_GMII_CSR_ERR_CNT");
        super.new(name, 32, build_coverage(UVM_NO_COVERAGE));
    endfunction

    virtual function void build();
        this.ERR_CNT = uvm_reg_field::type_id::create("ERR_CNT");
        this.ERR_CNT.configure(this, 32, 0, "RO", 1, 32'h0, 1, 0, 0);
    endfunction

endclass

//------------------------------------------------------------------------
// 0x2C COL_CNT
//------------------------------------------------------------------------
class ral_reg_CSR_GMII_CSR_COL_CNT extends uvm_reg;

    uvm_reg_field COL_CNT;

    `uvm_object_utils(ral_reg_CSR_GMII_CSR_COL_CNT)

    function new(string name = "ral_reg_CSR_GMII_CSR_COL_CNT");
        super.new(name, 32, build_coverage(UVM_NO_COVERAGE));
    endfunction

    virtual function void build();
        this.COL_CNT = uvm_reg_field::type_id::create("COL_CNT");
        this.COL_CNT.configure(this, 32, 0, "RO", 1, 32'h0, 1, 0, 0);
    endfunction

endclass

//------------------------------------------------------------------------
// 0x30 VERSION（只读常量）
//------------------------------------------------------------------------
class ral_reg_CSR_GMII_CSR_VERSION extends uvm_reg;

    uvm_reg_field VERSION;

    `uvm_object_utils(ral_reg_CSR_GMII_CSR_VERSION)

    function new(string name = "ral_reg_CSR_GMII_CSR_VERSION");
        super.new(name, 32, build_coverage(UVM_NO_COVERAGE));
    endfunction

    virtual function void build();
        this.VERSION = uvm_reg_field::type_id::create("VERSION");
        this.VERSION.configure(this, 32, 0, "RO", 0, 32'h474D_0100, 1, 0, 0);
    endfunction

endclass

class ral_block_CSR_GMII extends uvm_reg_block;

    rand ral_reg_CSR_GMII_CSR_CTRL    CTRL;
         ral_reg_CSR_GMII_CSR_STATUS  STATUS;
    rand ral_reg_CSR_GMII_CSR_ADDR_LO ADDR_LO;
    rand ral_reg_CSR_GMII_CSR_ADDR_HI ADDR_HI;
    rand ral_reg_CSR_GMII_CSR_IPG     IPG;
    rand ral_reg_CSR_GMII_CSR_MAX_LEN MAX_LEN;
    rand ral_reg_CSR_GMII_CSR_SLOT    SLOT;
         ral_reg_CSR_GMII_CSR_CNT_CLR CNT_CLR;
         ral_reg_CSR_GMII_CSR_TX_CNT  TX_CNT;
         ral_reg_CSR_GMII_CSR_RX_CNT  RX_CNT;
         ral_reg_CSR_GMII_CSR_ERR_CNT ERR_CNT;
         ral_reg_CSR_GMII_CSR_COL_CNT COL_CNT;
         ral_reg_CSR_GMII_CSR_VERSION VERSION;

    uvm_reg_field CTRL_TX_EN, CTRL_RX_EN, CTRL_FULL_DUPLEX, CTRL_PROMISC;
    uvm_reg_field CTRL_CRC_CHK, CTRL_TX_ER_INJECT, CTRL_RSVD_6, CTRL_IRQ_EN;
    uvm_reg_field STATUS_TX_DONE, STATUS_TX_ERR, STATUS_RX_DONE, STATUS_RX_CRC_ERR;
    uvm_reg_field STATUS_RX_FRAME_ERR, STATUS_RX_LEN_ERR, STATUS_RX_OVF, STATUS_TX_COL;
    uvm_reg_field ADDR_LO_MAC_ADDR_LO, ADDR_HI_MAC_ADDR_HI;
    uvm_reg_field IPG_IPG_CFG, MAX_LEN_MAX_LEN_CFG, SLOT_SLOT_CFG, CNT_CLR_CNT_CLR;
    uvm_reg_field TX_CNT_TX_CNT, RX_CNT_RX_CNT, ERR_CNT_ERR_CNT, COL_CNT_COL_CNT;
    uvm_reg_field VERSION_VERSION;

    `uvm_object_utils(ral_block_CSR_GMII)

    function new(string name = "ral_block_CSR_GMII");
        super.new(name, UVM_NO_COVERAGE);
    endfunction

    virtual function void build();
        default_map = create_map("default_map", 'h0, 4, UVM_LITTLE_ENDIAN, 1);

        CTRL = ral_reg_CSR_GMII_CSR_CTRL::type_id::create("CTRL");
        CTRL.configure(this);
        CTRL.build();
        default_map.add_reg(CTRL, 'h00, "RW");

        STATUS = ral_reg_CSR_GMII_CSR_STATUS::type_id::create("STATUS");
        STATUS.configure(this);
        STATUS.build();
        STATUS.add_hdl_path_slice("status", 0, 8);
        default_map.add_reg(STATUS, 'h04, "RW");

        ADDR_LO = ral_reg_CSR_GMII_CSR_ADDR_LO::type_id::create("ADDR_LO");
        ADDR_LO.configure(this);
        ADDR_LO.build();
        default_map.add_reg(ADDR_LO, 'h08, "RW");

        ADDR_HI = ral_reg_CSR_GMII_CSR_ADDR_HI::type_id::create("ADDR_HI");
        ADDR_HI.configure(this);
        ADDR_HI.build();
        default_map.add_reg(ADDR_HI, 'h0C, "RW");

        IPG = ral_reg_CSR_GMII_CSR_IPG::type_id::create("IPG");
        IPG.configure(this);
        IPG.build();
        default_map.add_reg(IPG, 'h10, "RW");

        MAX_LEN = ral_reg_CSR_GMII_CSR_MAX_LEN::type_id::create("MAX_LEN");
        MAX_LEN.configure(this);
        MAX_LEN.build();
        default_map.add_reg(MAX_LEN, 'h14, "RW");

        SLOT = ral_reg_CSR_GMII_CSR_SLOT::type_id::create("SLOT");
        SLOT.configure(this);
        SLOT.build();
        default_map.add_reg(SLOT, 'h18, "RW");

        CNT_CLR = ral_reg_CSR_GMII_CSR_CNT_CLR::type_id::create("CNT_CLR");
        CNT_CLR.configure(this);
        CNT_CLR.build();
        default_map.add_reg(CNT_CLR, 'h1C, "RW");

        TX_CNT = ral_reg_CSR_GMII_CSR_TX_CNT::type_id::create("TX_CNT");
        TX_CNT.configure(this);
        TX_CNT.build();
        TX_CNT.add_hdl_path_slice("tx_cnt", 0, 32);
        default_map.add_reg(TX_CNT, 'h20, "RO");

        RX_CNT = ral_reg_CSR_GMII_CSR_RX_CNT::type_id::create("RX_CNT");
        RX_CNT.configure(this);
        RX_CNT.build();
        RX_CNT.add_hdl_path_slice("rx_cnt", 0, 32);
        default_map.add_reg(RX_CNT, 'h24, "RO");

        ERR_CNT = ral_reg_CSR_GMII_CSR_ERR_CNT::type_id::create("ERR_CNT");
        ERR_CNT.configure(this);
        ERR_CNT.build();
        ERR_CNT.add_hdl_path_slice("err_cnt", 0, 32);
        default_map.add_reg(ERR_CNT, 'h28, "RO");

        COL_CNT = ral_reg_CSR_GMII_CSR_COL_CNT::type_id::create("COL_CNT");
        COL_CNT.configure(this);
        COL_CNT.build();
        COL_CNT.add_hdl_path_slice("col_cnt", 0, 32);
        default_map.add_reg(COL_CNT, 'h2C, "RO");

        VERSION = ral_reg_CSR_GMII_CSR_VERSION::type_id::create("VERSION");
        VERSION.configure(this);
        VERSION.build();
        default_map.add_reg(VERSION, 'h30, "RO");

        CTRL_TX_EN        = CTRL.TX_EN;
        CTRL_RX_EN        = CTRL.RX_EN;
        CTRL_FULL_DUPLEX  = CTRL.FULL_DUPLEX;
        CTRL_PROMISC      = CTRL.PROMISC;
        CTRL_CRC_CHK      = CTRL.CRC_CHK;
        CTRL_TX_ER_INJECT = CTRL.TX_ER_INJECT;
        CTRL_RSVD_6       = CTRL.RSVD_6;
        CTRL_IRQ_EN       = CTRL.IRQ_EN;
        STATUS_TX_DONE      = STATUS.TX_DONE;
        STATUS_TX_ERR       = STATUS.TX_ERR;
        STATUS_RX_DONE      = STATUS.RX_DONE;
        STATUS_RX_CRC_ERR   = STATUS.RX_CRC_ERR;
        STATUS_RX_FRAME_ERR = STATUS.RX_FRAME_ERR;
        STATUS_RX_LEN_ERR   = STATUS.RX_LEN_ERR;
        STATUS_RX_OVF       = STATUS.RX_OVF;
        STATUS_TX_COL       = STATUS.TX_COL;
        ADDR_LO_MAC_ADDR_LO = ADDR_LO.MAC_ADDR_LO;
        ADDR_HI_MAC_ADDR_HI = ADDR_HI.MAC_ADDR_HI;
        IPG_IPG_CFG         = IPG.IPG_CFG;
        MAX_LEN_MAX_LEN_CFG = MAX_LEN.MAX_LEN_CFG;
        SLOT_SLOT_CFG       = SLOT.SLOT_CFG;
        CNT_CLR_CNT_CLR     = CNT_CLR.CNT_CLR;
        TX_CNT_TX_CNT       = TX_CNT.TX_CNT;
        RX_CNT_RX_CNT       = RX_CNT.RX_CNT;
        ERR_CNT_ERR_CNT     = ERR_CNT.ERR_CNT;
        COL_CNT_COL_CNT     = COL_CNT.COL_CNT;
        VERSION_VERSION     = VERSION.VERSION;

        uvm_config_db#(uvm_reg_block)::set(null, "", "RegisterModel_Debug", this);
    endfunction

endclass

`endif
