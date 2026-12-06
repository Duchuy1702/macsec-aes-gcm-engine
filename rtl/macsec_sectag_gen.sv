module macsec_sectag_gen (
    input  logic [7:0]  tci_an,
    input  logic [7:0]  sl,
    input  logic [31:0] pn,
    input  logic [63:0] sci,
    input  logic        include_sci,

    output logic [127:0] sectag,
    output logic [4:0]   sectag_len
);

    localparam logic [15:0] MACSEC_ETHERTYPE = 16'h88E5;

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

    logic [127:0] sectag_natural;

    always_comb begin
        sectag     = 128'b0;
        sectag_len = 5'd0;

        if (include_sci) begin

            sectag_natural = {MACSEC_ETHERTYPE, tci_an, sl, pn, sci};
            sectag         = reverse_bytes_from_natural(sectag_natural, 16);
            sectag_len     = 5'd16;
        end else begin

            sectag_natural = {64'b0, MACSEC_ETHERTYPE, tci_an, sl, pn};
            sectag         = reverse_bytes_from_natural(sectag_natural, 8);
            sectag_len     = 5'd8;
        end
    end

endmodule
