module shift_rows (
    input  logic [127:0] state_in,
    output logic [127:0] state_out
);

    genvar row, col;
    generate
        for (row = 0; row < 4; row++) begin : gen_row
            for (col = 0; col < 4; col++) begin : gen_col

                localparam int OUT_IDX = 4*col + row;

                localparam int SRC_COL = (col + row) % 4;
                localparam int IN_IDX  = 4*SRC_COL + row;

                assign state_out[OUT_IDX*8 +: 8] = state_in[IN_IDX*8 +: 8];
            end
        end
    endgenerate

endmodule
