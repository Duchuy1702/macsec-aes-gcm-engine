module aes_gcm_core (
    input  logic         clk,
    input  logic         rst_n,

    input  logic [127:0] key_in,
    input  logic [127:0] j0,
    input  logic         new_packet,

    input  logic         aad_valid,
    input  logic [127:0] aad_block,
    input  logic         aad_last,

    input  logic         pt_valid,
    input  logic [127:0] plaintext,
    input  logic         pt_last,

    input  logic [63:0]  aad_bitlen,
    input  logic [63:0]  pt_bitlen,

    output logic         ready,
    output logic         ct_valid,
    output logic [127:0] ciphertext,

    output logic         tag_valid,
    output logic [127:0] tag
);

    typedef enum logic [2:0] {
        IDLE, WAIT_H, PROC_AAD, PROC_PT, PROC_LEN, WAIT_TAG, DONE
    } state_t;

    state_t state;

    logic [127:0] key_prev;
    logic         recompute_h;

    logic key_changed_edge, h_pending;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) key_prev <= 128'd0;
        else        key_prev <= key_in;
    end
    assign key_changed_edge = (key_in != key_prev);

    logic h_valid;
    logic h_start_ack;
    logic ej0_start_ack;
    logic [127:0] h_out;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) h_pending <= 1'b1;
        else if (key_changed_edge) h_pending <= 1'b1;
        else if (h_start_ack)      h_pending <= 1'b0;
    end
    assign recompute_h = h_pending;

    logic recompute_ej0, ej0_pending;
    logic ej0_valid;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) ej0_pending <= 1'b0;
        else if (new_packet)    ej0_pending <= 1'b1;
        else if (ej0_start_ack) ej0_pending <= 1'b0;
    end
    assign recompute_ej0 = ej0_pending;

    logic ghash_valid_in, ghash_first_block;
    logic [127:0] ghash_x_block;
    logic [127:0] ghash_y_out;

    ghash ghash_inst (
        .clk        (clk),
        .rst_n      (rst_n),
        .valid      (ghash_valid_in),
        .first_block(ghash_first_block),
        .x_block    (ghash_x_block),
        .h_in       (h_out),
        .y_out      (ghash_y_out)
    );

    logic ghash_result_valid;

    tag_engine tag_engine_inst (
        .clk               (clk),
        .rst_n             (rst_n),
        .key_in            (key_in),
        .j0                (j0),
        .recompute_h       (recompute_h),
        .recompute_ej0     (recompute_ej0),
        .h_valid           (h_valid),
        .h_start_ack       (h_start_ack),
        .ej0_start_ack     (ej0_start_ack),
        .h_out             (h_out),
        .ej0_valid         (ej0_valid),
        .ghash_result_valid(ghash_result_valid),
        .ghash_result      (ghash_y_out),
        .tag_valid         (tag_valid),
        .tag               (tag)
    );

    logic ctr_ready;
    logic ctr_load;
    logic [127:0] ctr_ciphertext;

    logic ctr_accepted, ctr_ct_valid;
    assign ctr_accepted = ctr_ready && pt_valid && (state == PROC_PT);

    ctr_mode ctr_mode_inst (
        .clk       (clk),
        .rst_n     (rst_n),
        .key_in    (key_in),
        .j0        (j0),
        .load      (ctr_load),
        .plaintext (plaintext),
        .valid_in  (pt_valid && (state == PROC_PT)),
        .ready     (ctr_ready),
        .valid_out (ctr_ct_valid),
        .ciphertext(ctr_ciphertext)
    );

    assign ciphertext = ctr_ciphertext;
    assign ct_valid   = ctr_ct_valid;

    logic [3:0] in_flight;
    logic       pt_last_seen;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state        <= IDLE;
            in_flight    <= 4'd0;
            pt_last_seen <= 1'b0;
            ctr_load     <= 1'b0;
        end else begin
            ctr_load <= 1'b0;

            case (state)
                IDLE: begin
                    if (new_packet) begin
                        state        <= WAIT_H;
                        in_flight    <= 4'd0;
                        pt_last_seen <= 1'b0;
                    end
                end

                WAIT_H: begin
                    if (h_valid) begin
                        state    <= PROC_AAD;
                        ctr_load <= 1'b1;
                    end
                end

                PROC_AAD: begin
                    if (aad_last) begin
                        state <= PROC_PT;
                    end
                end

                PROC_PT: begin

                    if (ctr_accepted && ctr_ct_valid) begin
                        in_flight <= in_flight;
                    end else if (ctr_accepted) begin
                        in_flight <= in_flight + 4'd1;
                    end else if (ctr_ct_valid) begin
                        in_flight <= in_flight - 4'd1;
                    end

                    if (ctr_accepted && pt_last) begin
                        pt_last_seen <= 1'b1;
                    end

                    if (pt_last_seen &&
                        ((in_flight == 4'd1 && ctr_ct_valid && !ctr_accepted) ||
                         (in_flight == 4'd0 && !ctr_ct_valid))) begin
                        state <= PROC_LEN;
                    end
                end

                PROC_LEN: begin

                    state <= WAIT_TAG;
                end

                WAIT_TAG: begin

                    if (tag_valid) begin
                        state <= DONE;
                    end
                end

                DONE: begin
                    state <= IDLE;
                end

                default: state <= IDLE;
            endcase
        end
    end

    function automatic logic [127:0] reverse_bytes_128(input logic [127:0] v);
        logic [127:0] r;
        for (int i = 0; i < 16; i++) begin
            r[i*8 +: 8] = v[(15-i)*8 +: 8];
        end
        reverse_bytes_128 = r;
    endfunction

    logic [3:0]  pt_block_idx;
    logic [3:0]  total_pt_blocks;
    logic [4:0]  last_block_valid_bytes;
    logic        is_last_pt_block;
    logic [127:0] ghash_ct_masked;

    assign total_pt_blocks = (pt_bitlen[6:0] == 7'd0) ? pt_bitlen[10:7] : (pt_bitlen[10:7] + 4'd1);
    assign last_block_valid_bytes = (pt_bitlen[6:0] == 7'd0) ? 5'd16 : {1'b0, pt_bitlen[6:3]};
    assign is_last_pt_block = (pt_block_idx == total_pt_blocks - 4'd1);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) pt_block_idx <= 4'd0;
        else if (state == IDLE && new_packet) pt_block_idx <= 4'd0;
        else if (ctr_ct_valid) pt_block_idx <= pt_block_idx + 4'd1;
    end

    always_comb begin
        ghash_ct_masked = ctr_ciphertext;
        if (is_last_pt_block) begin
            for (int b = 0; b < 16; b++) begin
                if (b >= last_block_valid_bytes) begin
                    ghash_ct_masked[b*8 +: 8] = 8'h00;
                end
            end
        end
    end

    logic ghash_started;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) ghash_started <= 1'b0;
        else if (state == IDLE && new_packet) ghash_started <= 1'b0;
        else if (ghash_valid_in) ghash_started <= 1'b1;
    end

    always_comb begin
        ghash_valid_in    = 1'b0;
        ghash_first_block = 1'b0;
        ghash_x_block     = 128'd0;
        ready             = 1'b0;
        ghash_result_valid = 1'b0;

        case (state)
            PROC_AAD: begin
                if (aad_valid) begin
                    ghash_valid_in    = 1'b1;
                    ghash_first_block = !ghash_started;
                    ghash_x_block     = aad_block;
                end
            end

            PROC_PT: begin
                ready = ctr_ready;
                if (ctr_ct_valid) begin
                    ghash_valid_in    = 1'b1;
                    ghash_first_block = !ghash_started;
                    ghash_x_block     = ghash_ct_masked;
                end
            end

            PROC_LEN: begin
                ghash_valid_in    = 1'b1;
                ghash_first_block = !ghash_started;
                ghash_x_block     = reverse_bytes_128({aad_bitlen, pt_bitlen});
            end

            WAIT_TAG: begin

                ghash_result_valid = 1'b1;
            end

            default: begin
            end
        endcase
    end

endmodule
