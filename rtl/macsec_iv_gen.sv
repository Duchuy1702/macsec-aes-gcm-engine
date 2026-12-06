module macsec_iv_gen (
    input  logic [63:0] sci,
    input  logic [31:0] pn,
    output logic [127:0] j0
);

    function automatic logic [127:0] reverse_bytes_from_natural(
        input logic [127:0] natural_order, input int n_bytes
    );
        logic [127:0] r;
        r = 128'd0;
        for (int i = 0; i < n_bytes; i++) begin
            r[i*8 +: 8] = natural_order[(n_bytes-1-i)*8 +: 8];
        end
        reverse_bytes_from_natural = r;
    endfunction

    logic [127:0] j0_natural;

    always_comb begin

        j0_natural = {sci, pn, 32'h00000001};
        j0         = reverse_bytes_from_natural(j0_natural, 16);
    end

endmodule
