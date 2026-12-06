module gf128_mult (
    input  logic [127:0] x_in,
    input  logic [127:0] h_in,
    output logic [127:0] z_out
);

    function automatic logic [127:0] reverse_bytes(input logic [127:0] v);
        logic [127:0] r;
        for (int i = 0; i < 16; i++) begin
            r[i*8 +: 8] = v[(15-i)*8 +: 8];
        end
        reverse_bytes = r;
    endfunction

    logic [127:0] x_net, h_net, z_net;

    assign x_net = reverse_bytes(x_in);
    assign h_net = reverse_bytes(h_in);

    always_comb begin
        logic [127:0] z, v;
        z = 128'd0;
        v = h_net;
        for (int i = 0; i < 128; i++) begin
            if (x_net[127-i]) begin
                z = z ^ v;
            end
            if (v[0]) begin
                v = (v >> 1) ^ (128'hE1 << 120);
            end else begin
                v = v >> 1;
            end
        end
        z_net = z;
    end

    assign z_out = reverse_bytes(z_net);

endmodule
