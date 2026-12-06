module delay_buffer #(
    parameter int WIDTH = 128,
    parameter int DEPTH = 10
) (
    input  logic             clk,
    input  logic             rst_n,
    input  logic [WIDTH-1:0] data_in,
    output logic [WIDTH-1:0] data_out
);

    logic [WIDTH-1:0] shift_reg [0:DEPTH-1];
    integer idx;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (idx = 0; idx < DEPTH; idx++) begin
                shift_reg[idx] <= {WIDTH{1'b0}};
            end
        end else begin
            shift_reg[0] <= data_in;
            for (idx = 1; idx < DEPTH; idx++) begin
                shift_reg[idx] <= shift_reg[idx-1];
            end
        end
    end

    assign data_out = shift_reg[DEPTH-1];

endmodule
