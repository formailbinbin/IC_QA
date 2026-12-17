`ifndef GMII_APB_REG_ADAPTER__SV
`define GMII_APB_REG_ADAPTER__SV

class gmii_apb_reg_adapter extends uvm_reg_adapter;
    `uvm_object_utils(gmii_apb_reg_adapter)

    function new(string name = "gmii_apb_reg_adapter");
        super.new(name);
        supports_byte_enable = 0;
        provides_responses = 0;
    endfunction

    virtual function uvm_sequence_item reg2bus(const ref uvm_reg_bus_op rw);
        gmii_apb_item item = gmii_apb_item::type_id::create("item");
        item.write = (rw.kind == UVM_WRITE);
        item.addr = rw.addr[31:0];
        item.data = rw.data[31:0];
        return item;
    endfunction

    virtual function void bus2reg(uvm_sequence_item bus_item, ref uvm_reg_bus_op rw);
        gmii_apb_item item;
        if (!$cast(item, bus_item)) begin
            rw.status = UVM_NOT_OK;
            `uvm_fatal("APB_ADAPTER", "Expected gmii_apb_item")
            return;
        end
        rw.kind = item.write ? UVM_WRITE : UVM_READ;
        rw.addr = item.addr;
        rw.data = item.data;
        rw.n_bits = 32;
        rw.byte_en = '1;
        rw.status = item.slverr ? UVM_NOT_OK : UVM_IS_OK;
    endfunction
endclass

`endif
