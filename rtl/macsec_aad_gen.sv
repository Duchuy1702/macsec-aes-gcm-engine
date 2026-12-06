module macsec_aad_gen (
    input  logic [47:0]  mac_da,
    input  logic [47:0]  mac_sa,
    input  logic [127:0] sectag,
    input  logic [4:0]   sectag_len,
    output logic [127:0] aad_block1,
    output logic [127:0] aad_block2,
    output logic [63:0]  aad_bitlen
);

    function automatic logic [127:0] reverse_bytes_128(input logic [127:0] v);
        logic [127:0] r;
        for (int i = 0; i < 16; i++) r[i*8 +: 8] = v[(15-i)*8 +: 8];
        reverse_bytes_128 = r;
    endfunction

    logic [127:0] sectag_natural;
    assign sectag_natural = reverse_bytes_128(sectag);

    logic [255:0] aad_natural_buf;
    assign aad_natural_buf = {mac_da, mac_sa, sectag_natural, 32'b0};

    assign aad_block1 = reverse_bytes_128(aad_natural_buf[255:128]);
    assign aad_block2 = reverse_bytes_128(aad_natural_buf[127:0]);

    assign aad_bitlen = (64'd12 + {59'd0, sectag_len}) * 64'd8;

endmodule
