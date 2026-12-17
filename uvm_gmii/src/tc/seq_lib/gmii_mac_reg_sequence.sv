`ifndef GMII_MAC_REG_SEQUENCE__SV
`define GMII_MAC_REG_SEQUENCE__SV

`timescale 1ns/1ps

class gmii_mac_reg_sequence extends gmii_mac_v_sequence;

    `uvm_object_utils(gmii_mac_reg_sequence)

    bit check_addresses;

    local const bit [31:0] rw_addr[6] = '{GMII_REG_CTRL, GMII_REG_ADDR_LO,
        GMII_REG_ADDR_HI, GMII_REG_IPG, GMII_REG_MAXLEN, GMII_REG_SLOT};
    local const bit [31:0] rw_mask[6] = '{32'hBF, 32'hFFFF_FFFF,
        32'hFFFF, 32'hFF, 32'hFFF, 32'hFF};

    function new(string name = "gmii_mac_reg_sequence");
        super.new(name);
    endfunction

    task body();
        bit [31:0] saved[6];

        setup();
        foreach (rw_addr[i])
            csr_rd(rw_addr[i], saved[i]);

        if (check_addresses)
            address_adhesion();
        else
            data_adhesion();

        foreach (rw_addr[i])
            csr_wr(rw_addr[i], saved[i]);
        foreach (rw_addr[i])
            csr_rd_check(rw_addr[i], saved[i]);
    endtask

    local task data_adhesion();
        const bit [31:0] ro_addr[5] = '{GMII_REG_TX_CNT, GMII_REG_RX_CNT,
            GMII_REG_ERR_CNT, GMII_REG_COL_CNT, GMII_REG_VERSION};
        bit [31:0] pattern, baseline;
        int idx;

        foreach (rw_addr[i]) begin
            for (int b = 0; b < 32; b++) begin
                if (rw_mask[i][b]) begin
                    pattern = 32'b1 << b;
                    csr_wr(rw_addr[i], pattern);
                    csr_rd_check(rw_addr[i], pattern);
                    csr_wr(rw_addr[i], ~pattern);
                    csr_rd_check(rw_addr[i], ~pattern & rw_mask[i]);
                end
            end
            csr_wr(rw_addr[i], '1);
            csr_rd_check(rw_addr[i], rw_mask[i]);
        end

        repeat (32) begin
            idx = $urandom_range(0, $size(rw_addr)-1);
            pattern = $urandom;
            csr_wr(rw_addr[idx], pattern);
            csr_rd_check(rw_addr[idx], pattern & rw_mask[idx]);
        end

        csr_wr(GMII_REG_STATUS, '1);
        csr_rd_check(GMII_REG_STATUS, '0);
        csr_wr(GMII_REG_CNT_CLR, '1);
        csr_rd_check(GMII_REG_CNT_CLR, '0);

        foreach (ro_addr[i]) begin
            csr_rd(ro_addr[i], baseline);
            apb_ro_wr(ro_addr[i], ~baseline);
            csr_rd_check(ro_addr[i], baseline);
        end
    endtask

    local task address_adhesion();
        const bit [31:0] signature[6] = '{32'h15, 32'h89AB_23C7,
            32'hC352, 32'h68, 32'h7A9, 32'hB6};
        const bit [31:0] invalid_addr[4] = '{32'h34, 32'h40, 32'h02, 32'h01};
        bit [31:0] expected[6];

        for (int pass = 0; pass < 2; pass++) begin
            foreach (rw_addr[i]) begin
                expected[i] = (pass == 0 ? signature[i] : ~signature[i]) & rw_mask[i];
                csr_wr(rw_addr[i], expected[i]);
            end
            foreach (rw_addr[i])
                csr_rd_check(rw_addr[i], expected[i]);
        end

        foreach (invalid_addr[i]) begin
            apb_err_access(invalid_addr[i]);
            foreach (rw_addr[j])
                csr_rd_check(rw_addr[j], expected[j]);
        end
    endtask

endclass

`endif
