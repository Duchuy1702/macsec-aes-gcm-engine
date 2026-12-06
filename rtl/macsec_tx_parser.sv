module macsec_tx_parser (
    input  logic         clk,
    input  logic         rst_n,

    input  logic         start_frame,

    input  logic         in_valid,
    input  logic [127:0] in_data,
    input  logic         in_last,
    input  logic [4:0]   in_valid_bytes,

    output logic         da_sa_valid,
    output logic [47:0]  mac_da,
    output logic [47:0]  mac_sa,

    output logic         pt_valid,
    output logic [127:0] pt_block,
    output logic         pt_last,
    output logic [63:0]  pt_bitlen
);

    function automatic logic [47:0] reverse_bytes_48(input logic [47:0] v);
        logic [47:0] r;
        for (int i = 0; i < 6; i++) r[i*8 +: 8] = v[(5-i)*8 +: 8];
        reverse_bytes_48 = r;
    endfunction

    logic [255:0] accum_data, accum_data_pushed;
    logic [5:0]   accum_count, accum_count_pushed;
    logic         header_done;
    logic         tail_pending;
    logic [63:0]  total_in_bytes;

    logic [4:0] push_len;
    assign push_len = in_last ? in_valid_bytes : 5'd16;

    always_comb begin
        accum_data_pushed  = accum_data;
        accum_count_pushed = accum_count;
        if (in_valid) begin
            for (int j = 0; j < 16; j++) begin
                if (j < push_len) begin
                    accum_data_pushed[(accum_count + j[5:0])*8 +: 8] = in_data[j*8 +: 8];
                end
            end
            accum_count_pushed = accum_count + {1'b0, push_len};
        end
    end

    logic         header_extract_now;
    logic [255:0] accum_data_after_header;
    logic [5:0]   accum_count_after_header;
    logic [47:0]  mac_da_comb, mac_sa_comb;

    assign header_extract_now = in_valid && !header_done && (accum_count_pushed >= 6'd12);

    always_comb begin
        accum_data_after_header  = accum_data_pushed;
        accum_count_after_header = accum_count_pushed;
        mac_da_comb = mac_da;
        mac_sa_comb = mac_sa;
        if (header_extract_now) begin
            mac_da_comb = reverse_bytes_48(accum_data_pushed[47:0]);
            mac_sa_comb = reverse_bytes_48(accum_data_pushed[95:48]);
            accum_data_after_header  = accum_data_pushed >> 96;
            accum_count_after_header = accum_count_pushed - 6'd12;
        end
    end

    logic header_done_after;
    assign header_done_after = header_done || header_extract_now;

    logic pop_full;
    logic flush_tail;
    assign pop_full   = header_done_after && (accum_count_after_header >= 6'd16);
    assign flush_tail = header_done_after && in_last && !pop_full && (accum_count_after_header > 6'd0);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            accum_data     <= 256'd0;
            accum_count    <= 6'd0;
            header_done    <= 1'b0;
            mac_da         <= 48'd0;
            mac_sa         <= 48'd0;
            da_sa_valid    <= 1'b0;
            total_in_bytes <= 64'd0;
            pt_valid       <= 1'b0;
            pt_block       <= 128'd0;
            pt_last        <= 1'b0;
            pt_bitlen      <= 64'd0;
            tail_pending   <= 1'b0;
        end else begin
            da_sa_valid <= 1'b0;
            pt_valid    <= 1'b0;
            pt_last     <= 1'b0;

            if (start_frame) begin
                accum_data     <= 256'd0;
                accum_count    <= 6'd0;
                header_done    <= 1'b0;
                total_in_bytes <= 64'd0;
                tail_pending   <= 1'b0;
            end else if (tail_pending) begin
                pt_valid     <= 1'b1;
                pt_block     <= accum_data[127:0];
                pt_last      <= 1'b1;
                accum_data   <= 256'd0;
                accum_count  <= 6'd0;
                tail_pending <= 1'b0;
            end else if (in_valid) begin
                total_in_bytes <= total_in_bytes + {59'd0, push_len};
                if (in_last)
                    pt_bitlen <= (total_in_bytes + {59'd0, push_len} - 64'd12) * 64'd8;

                if (header_extract_now) begin
                    mac_da      <= mac_da_comb;
                    mac_sa      <= mac_sa_comb;
                    da_sa_valid <= 1'b1;
                    header_done <= 1'b1;
                end

                if (pop_full) begin
                    pt_valid <= 1'b1;
                    pt_block <= accum_data_after_header[127:0];
                    accum_data  <= accum_data_after_header >> 128;
                    accum_count <= accum_count_after_header - 6'd16;
                    pt_last     <= in_last && (accum_count_after_header == 6'd16);
                    if (in_last && (accum_count_after_header > 6'd16))
                        tail_pending <= 1'b1;
                end else if (flush_tail) begin
                    pt_valid  <= 1'b1;
                    pt_block  <= accum_data_after_header[127:0];
                    pt_last   <= 1'b1;
                    accum_data  <= 256'd0;
                    accum_count <= 6'd0;
                end else begin
                    accum_data  <= accum_data_after_header;
                    accum_count <= accum_count_after_header;
                end
            end
        end
    end

endmodule
