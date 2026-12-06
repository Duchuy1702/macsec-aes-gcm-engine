module ghash (
    input  logic         clk,
    input  logic         rst_n,
    input  logic         valid,
    input  logic         first_block,
    input  logic [127:0] x_block,
    input  logic [127:0] h_in,
    output logic [127:0] y_out
);

    logic [127:0] y_reg;
    logic [127:0] y_prev;
    logic [127:0] y_next;

    assign y_prev = first_block ? 128'd0 : y_reg;

    gf128_mult mult_inst (
        .x_in (y_prev ^ x_block),
        .h_in (h_in),
        .z_out(y_next)
    );

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            y_reg <= 128'd0;
        end else if (valid) begin
            y_reg <= y_next;
        end
    end

    assign y_out = y_reg;

endmodule
