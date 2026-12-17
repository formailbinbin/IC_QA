//============================================================================
//  File      : axi4_dma_item.sv
//  Brief     : 事务定义
//              - axi4_lite_item ：CSR 单拍读写（AXI4-Lite）
//              - axi4_burst_item：搬运口一次完整突发（AXI4）
//============================================================================
`ifndef AXI4_DMA_ITEM__SV
`define AXI4_DMA_ITEM__SV

//------------------------------------------------------------------------
// CSR 单拍事务
//------------------------------------------------------------------------
class axi4_lite_item extends uvm_sequence_item;

    rand bit        write;
    rand bit [31:0] addr;
    rand bit [31:0] data;     // 写：WDATA；读：driver/monitor 回填 RDATA
         bit [1:0]  resp;     // AXI：00=OKAY，10=SLVERR

    constraint c_align { addr[1:0] == 2'b00; }

    `uvm_object_utils_begin(axi4_lite_item)
        `uvm_field_int(write, UVM_ALL_ON)
        `uvm_field_int(addr,  UVM_ALL_ON)
        `uvm_field_int(data,  UVM_ALL_ON)
        `uvm_field_int(resp,  UVM_ALL_ON)
    `uvm_object_utils_end

    function new(string name = "axi4_lite_item");
        super.new(name);
    endfunction

    function string resp_str();
        case (resp)
            2'b00  : return "OKAY";
            2'b01  : return "EXOKAY";
            2'b10  : return "SLVERR";
            default: return "DECERR";
        endcase
    endfunction

    function string convert2string();
        return $sformatf("%s addr=0x%03h data=0x%08h resp=%s",
                         write ? "WR" : "RD", addr, data, resp_str());
    endfunction

endclass

//------------------------------------------------------------------------
// 搬运口一次完整突发
//------------------------------------------------------------------------
class axi4_burst_item extends uvm_sequence_item;

    bit          write;
    bit [31:0]   addr;
    int unsigned len;         // beat 数
    bit [1:0]    resp;
    bit [31:0]   data[$];     // 各 beat 数据
    bit [3:0]    id;

    `uvm_object_utils_begin(axi4_burst_item)
        `uvm_field_int  (write, UVM_ALL_ON)
        `uvm_field_int  (addr,  UVM_ALL_ON)
        `uvm_field_int  (len,   UVM_ALL_ON)
        `uvm_field_int  (resp,  UVM_ALL_ON)
        `uvm_field_int  (id,    UVM_ALL_ON)
        `uvm_field_queue_int(data, UVM_ALL_ON)
    `uvm_object_utils_end

    function new(string name = "axi4_burst_item");
        super.new(name);
    endfunction

    function string resp_str();
        case (resp)
            2'b00  : return "OKAY";
            2'b01  : return "EXOKAY";
            2'b10  : return "SLVERR";
            default: return "DECERR";
        endcase
    endfunction

    function string convert2string();
        return $sformatf("%s addr=0x%03h len=%0d resp=%s",
                         write ? "WR" : "RD", addr, len, resp_str());
    endfunction

endclass

`endif
