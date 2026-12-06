module aes_ecb_block (
    input  logic         clk,
    input  logic         rst_n,
    input  logic [127:0] key_in,
    input  logic         start,
    input  logic [127:0] block_in,
    output logic         busy,
    output logic         done,
    output logic [127:0] block_out
);

    logic ready_int;

    assign busy = !ready_int;

    aes_top aes_core_inst (
        .clk       (clk),
        .rst_n     (rst_n),
        .key_in    (key_in),
        .data      (block_in),
        .valid_in  (start),
        .ready     (ready_int),
        .valid_out (done),
        .ciphertext(block_out)
    );

endmodule
