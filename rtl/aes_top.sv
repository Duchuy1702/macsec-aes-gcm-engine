module aes_top (
    input  logic         clk, rst_n,
    input  logic [127:0] key_in,
    input  logic [127:0] data,
    input  logic         valid_in,
    output logic         ready,
    output logic         valid_out,
    output logic [127:0] ciphertext
);
    logic [127:0] key_reg;
    logic accepted;

    assign accepted = ready && valid_in;

    key_stall_controller ctrl (
        .clk(clk), .rst_n(rst_n),
        .key_in(key_in),
        .key_reg(key_reg),
        .ready(ready)
    );

    aes_structure core (
        .clk(clk), .rst_n(rst_n),
        .key(key_reg),
        .data(data),
        .ciphertext(ciphertext)
    );

    logic [9:0] valid_shift;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) valid_shift <= 10'd0;
        else        valid_shift <= {valid_shift[8:0], accepted};
    end
    assign valid_out = valid_shift[9];

endmodule
