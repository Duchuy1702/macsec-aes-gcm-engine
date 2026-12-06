module key_stall_controller (
    input  logic         clk,
    input  logic         rst_n,
    input  logic [127:0] key_in,
    output logic [127:0] key_reg,
    output logic         ready
);

    typedef enum logic [1:0] {IDLE, DRAINING, LOAD_KEY} state_t;
    state_t state;

    logic [3:0] drain_cnt;

    logic key_changed;
    assign key_changed = (key_in != key_reg);
    assign ready = (state == IDLE) && !key_changed;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state     <= IDLE;
            key_reg   <= 128'd0;
            drain_cnt <= 4'd0;
        end else begin
            case (state)
                IDLE: begin
                    if (key_changed) begin
                        state     <= DRAINING;
                        drain_cnt <= 4'd10;
                    end
                end

                DRAINING: begin
                    if (drain_cnt == 4'd0) begin
                        state <= LOAD_KEY;
                    end else begin
                        drain_cnt <= drain_cnt - 4'd1;
                    end
                end

                LOAD_KEY: begin
                    key_reg <= key_in;
                    state   <= IDLE;
                end

                default: state <= IDLE;
            endcase
        end
    end

endmodule
