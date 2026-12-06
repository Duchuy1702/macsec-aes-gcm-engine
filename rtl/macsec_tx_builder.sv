module macsec_tx_builder (
    input  logic         clk,
    input  logic         rst_n,

    input  logic [47:0]  mac_da,
    input  logic [47:0]  mac_sa,
    input  logic [127:0] sectag,
    input  logic [4:0]   sectag_len,

    input  logic         start_frame,
    input  logic         ct_valid,
    input  logic [127:0] ciphertext,
    input  logic [63:0]  pt_bitlen,
    input  logic         tag_valid,
    input  logic [127:0] tag,

    output logic         out_valid,
    output logic [127:0] out_data,
    output logic         out_last,
    output logic [15:0]  out_keep
);

    function automatic logic [127:0] reverse_bytes_128(input logic [127:0] v);
        logic [127:0] r;
        for (int i = 0; i < 16; i++) r[i*8 +: 8] = v[(15-i)*8 +: 8];
        reverse_bytes_128 = r;
    endfunction

    logic [3:0] total_pt_blocks;
    logic [4:0] last_block_valid_bytes;
    assign total_pt_blocks        = (pt_bitlen[6:0]==7'd0) ? pt_bitlen[10:7] : (pt_bitlen[10:7]+4'd1);
    assign last_block_valid_bytes = (pt_bitlen[6:0]==7'd0) ? 5'd16 : {1'b0, pt_bitlen[6:3]};

    logic [3:0] ct_block_idx;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) ct_block_idx <= 4'd0;
        else if (start_frame) ct_block_idx <= 4'd0;
        else if (ct_valid) ct_block_idx <= ct_block_idx + 4'd1;
    end
    logic is_last_ct_block;
    assign is_last_ct_block = (ct_block_idx == total_pt_blocks - 4'd1);

    logic [4:0] ct_push_bytes;
    assign ct_push_bytes = is_last_ct_block ? last_block_valid_bytes : 5'd16;

    logic [127:0] sectag_natural;
    assign sectag_natural = reverse_bytes_128(sectag);

    logic [255:0] push_chunk_natural;
    logic [5:0]   push_len;
    logic         push_valid;

    always_comb begin
        push_chunk_natural = 256'd0;
        push_len   = 6'd0;
        push_valid = 1'b0;

        if (start_frame) begin
            push_chunk_natural = {mac_da, mac_sa, sectag_natural, 32'd0};
            push_len   = 6'd12 + {1'b0, sectag_len};
            push_valid = 1'b1;
        end else if (ct_valid) begin
            push_chunk_natural = {reverse_bytes_128(ciphertext), 128'd0};
            push_len   = {1'b0, ct_push_bytes};
            push_valid = 1'b1;
        end else if (tag_valid) begin
            push_chunk_natural = {reverse_bytes_128(tag), 128'd0};
            push_len   = 6'd16;
            push_valid = 1'b1;
        end
    end

    logic tag_pushed;
    logic tag_push_now;
    assign tag_push_now = tag_valid && !start_frame && !ct_valid;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) tag_pushed <= 1'b0;
        else if (start_frame) tag_pushed <= 1'b0;
        else if (tag_valid) tag_pushed <= 1'b1;
    end

    logic [255:0] buf_data, buf_data_next;
    logic [5:0]   buf_count, buf_count_next;

    always_comb begin
        buf_data_next  = buf_data;
        buf_count_next = buf_count;
        if (push_valid) begin
            for (int j = 0; j < 32; j++) begin
                if (j < push_len) begin
                    buf_data_next[(buf_count + j[5:0])*8 +: 8] = push_chunk_natural[(31-j)*8 +: 8];
                end
            end
            buf_count_next = buf_count + push_len;
        end
    end

    logic pop_full;
    logic flush_tail;
    assign pop_full   = (buf_count_next >= 6'd16);
    assign flush_tail = !push_valid && tag_pushed && (buf_count > 6'd0) && !pop_full;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            buf_data  <= 256'd0;
            buf_count <= 6'd0;
            out_valid <= 1'b0;
            out_data  <= 128'd0;
            out_last  <= 1'b0;
            out_keep  <= 16'd0;
        end else if (pop_full) begin
            out_valid <= 1'b1;
            out_data  <= buf_data_next[127:0];
            out_keep  <= 16'hFFFF;
            out_last  <= (tag_pushed || tag_push_now) && ((buf_count_next - 6'd16) == 6'd0);
            buf_data  <= buf_data_next >> 128;
            buf_count <= buf_count_next - 6'd16;
        end else if (flush_tail) begin
            out_valid <= 1'b1;
            out_data  <= buf_data[127:0];
            out_keep  <= (16'h1 << buf_count) - 16'h1;
            out_last  <= 1'b1;
            buf_data  <= 256'd0;
            buf_count <= 6'd0;
        end else begin
            out_valid <= 1'b0;
            out_last  <= 1'b0;
            buf_data  <= buf_data_next;
            buf_count <= buf_count_next;
        end
    end

endmodule
