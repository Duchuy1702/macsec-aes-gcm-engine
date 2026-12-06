module counter_gen (
    input  logic         clk,
    input  logic         rst_n,
    input  logic         load,
    input  logic [127:0] j0,
    input  logic         enable,
    output logic [127:0] counter_out
);

    function automatic logic [31:0] inc32_field(input logic [31:0] field);
        logic [31:0] counter_int, new_int;
        counter_int = {field[7:0], field[15:8], field[23:16], field[31:24]};
        new_int     = counter_int + 32'd1;
        inc32_field = {new_int[7:0], new_int[15:8], new_int[23:16], new_int[31:24]};
    endfunction

    logic [127:0] counter_reg;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            counter_reg <= 128'b0;
        end else if (load) begin

            counter_reg <= {inc32_field(j0[127:96]), j0[95:0]};
        end else if (enable) begin
            counter_reg <= {inc32_field(counter_reg[127:96]), counter_reg[95:0]};
        end

    end

    assign counter_out = counter_reg;

endmodule
