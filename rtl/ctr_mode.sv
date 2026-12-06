module ctr_mode (
    input  logic         clk,
    input  logic         rst_n,
    input  logic [127:0] key_in,
    input  logic [127:0] j0,
    input  logic         load,
    input  logic [127:0] plaintext,
    input  logic         valid_in,
    output logic         ready,
    output logic         valid_out,
    output logic [127:0] ciphertext
);

    logic [127:0] counter_val;
    logic [127:0] keystream;
    logic [127:0] plaintext_delayed;
    logic         aes_valid_out;

    counter_gen counter_gen_inst (
        .clk        (clk),
        .rst_n      (rst_n),
        .load       (load),
        .j0         (j0),
        .enable     (ready && valid_in),
        .counter_out(counter_val)
    );

    aes_top aes_top_inst (
        .clk       (clk),
        .rst_n     (rst_n),
        .key_in    (key_in),
        .data      (counter_val),
        .valid_in  (valid_in),
        .ready     (ready),
        .valid_out (aes_valid_out),
        .ciphertext(keystream)
    );

    delay_buffer #(
        .WIDTH(128),
        .DEPTH(10)
    ) delay_buffer_inst (
        .clk     (clk),
        .rst_n   (rst_n),
        .data_in (plaintext),
        .data_out(plaintext_delayed)
    );

    assign ciphertext = keystream ^ plaintext_delayed;
    assign valid_out  = aes_valid_out;

endmodule
