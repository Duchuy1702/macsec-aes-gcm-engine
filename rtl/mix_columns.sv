module mix_columns (
    input  logic [127:0] state_in,
    output logic [127:0] state_out
);

    function automatic logic [7:0] xtime(input logic [7:0] x);
        xtime = {x[6:0], 1'b0} ^ (x[7] ? 8'h1b : 8'h00);
    endfunction

    function automatic logic [7:0] mul3(input logic [7:0] x);
        mul3 = xtime(x) ^ x;
    endfunction

    genvar col;
    generate
        for (col = 0; col < 4; col++) begin : gen_col

            logic [7:0] a0, a1, a2, a3;
            assign a0 = state_in[(4*col+0)*8 +: 8];
            assign a1 = state_in[(4*col+1)*8 +: 8];
            assign a2 = state_in[(4*col+2)*8 +: 8];
            assign a3 = state_in[(4*col+3)*8 +: 8];

            assign state_out[(4*col+0)*8 +: 8] = xtime(a0) ^ mul3(a1)  ^ a2        ^ a3;
            assign state_out[(4*col+1)*8 +: 8] = a0        ^ xtime(a1) ^ mul3(a2)  ^ a3;
            assign state_out[(4*col+2)*8 +: 8] = a0        ^ a1        ^ xtime(a2) ^ mul3(a3);
            assign state_out[(4*col+3)*8 +: 8] = mul3(a0)  ^ a1        ^ a2        ^ xtime(a3);
        end
    endgenerate

endmodule
