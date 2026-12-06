module tag_engine (
    input  logic         clk,
    input  logic         rst_n,
    input  logic [127:0] key_in,
    input  logic [127:0] j0,
    input  logic         recompute_h,
    input  logic         recompute_ej0,
    output logic         h_valid,
    output logic         h_start_ack,
    output logic [127:0] h_out,
    output logic         ej0_start_ack,
    output logic         ej0_valid,
    input  logic         ghash_result_valid,
    input  logic [127:0] ghash_result,
    output logic         tag_valid,
    output logic [127:0] tag
);

    logic h_done;
    logic h_busy;
    logic [127:0] h_result;

    aes_ecb_block h_gen_inst (
        .clk      (clk),
        .rst_n    (rst_n),
        .key_in   (key_in),
        .start    (recompute_h),
        .block_in (128'd0),
        .busy     (h_busy),
        .done     (h_done),
        .block_out(h_result)
    );

    logic [127:0] h_reg;
    logic         h_valid_reg;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            h_reg       <= 128'd0;
            h_valid_reg <= 1'b0;
        end else if (recompute_h) begin
            h_valid_reg <= 1'b0;
        end else if (h_done) begin
            h_reg       <= h_result;
            h_valid_reg <= 1'b1;
        end
    end

    assign h_out   = h_reg;
    assign h_start_ack = recompute_h && !h_busy;
    assign h_valid     = h_valid_reg && !recompute_h;

    logic ej0_done;
    logic ej0_busy;
    logic [127:0] ej0_result;

    aes_ecb_block ej0_gen_inst (
        .clk      (clk),
        .rst_n    (rst_n),
        .key_in   (key_in),
        .start    (recompute_ej0),
        .block_in (j0),
        .busy     (ej0_busy),
        .done     (ej0_done),
        .block_out(ej0_result)
    );

    logic [127:0] ej0_reg;
    logic         ej0_valid_reg;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ej0_reg       <= 128'd0;
            ej0_valid_reg <= 1'b0;
        end else if (recompute_ej0) begin
            ej0_valid_reg <= 1'b0;
        end else if (ej0_done) begin
            ej0_reg       <= ej0_result;
            ej0_valid_reg <= 1'b1;
        end

    end

    assign ej0_start_ack = recompute_ej0 && !ej0_busy;
    assign ej0_valid     = ej0_valid_reg && !recompute_ej0;

    assign tag       = ej0_reg ^ ghash_result;
    assign tag_valid = ej0_valid && ghash_result_valid;

endmodule
