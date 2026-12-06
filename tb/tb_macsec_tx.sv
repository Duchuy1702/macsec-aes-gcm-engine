`timescale 1ns/1ps

module tb_macsec_tx;

    logic clk;
    logic rst_n;

    localparam logic [2:0] ST_PROC_AAD = 3'd2;

    initial clk = 1'b0;
    always #2.5 clk = ~clk;

    logic         p_start;
    logic         p_in_valid;
    logic [127:0] p_in_data;
    logic         p_in_last;
    logic [4:0]   p_in_valid_bytes;
    logic         p_da_sa_valid;
    logic [47:0]  p_mac_da;
    logic [47:0]  p_mac_sa;
    logic         p_pt_valid;
    logic [127:0] p_pt_block;
    logic         p_pt_last;
    logic [63:0]  p_pt_bitlen;

    macsec_tx_parser u_parser (
        .clk           (clk),
        .rst_n         (rst_n),
        .start_frame   (p_start),
        .in_valid      (p_in_valid),
        .in_data       (p_in_data),
        .in_last       (p_in_last),
        .in_valid_bytes(p_in_valid_bytes),
        .da_sa_valid   (p_da_sa_valid),
        .mac_da        (p_mac_da),
        .mac_sa        (p_mac_sa),
        .pt_valid      (p_pt_valid),
        .pt_block      (p_pt_block),
        .pt_last       (p_pt_last),
        .pt_bitlen     (p_pt_bitlen)
    );

    logic [7:0]   tci_an;
    logic [7:0]   sl;
    logic [31:0]  pn;
    logic [63:0]  sci;
    logic         include_sci;
    logic [127:0] sectag;
    logic [4:0]   sectag_len;
    logic [127:0] j0;
    logic [127:0] aad_block1;
    logic [127:0] aad_block2;
    logic [63:0]  aad_bitlen;

    macsec_sectag_gen u_sectag (
        .tci_an     (tci_an),
        .sl         (sl),
        .pn         (pn),
        .sci        (sci),
        .include_sci(include_sci),
        .sectag     (sectag),
        .sectag_len (sectag_len)
    );

    macsec_iv_gen u_iv (
        .sci(sci),
        .pn (pn),
        .j0 (j0)
    );

    macsec_aad_gen u_aad (
        .mac_da    (p_mac_da),
        .mac_sa    (p_mac_sa),
        .sectag    (sectag),
        .sectag_len(sectag_len),
        .aad_block1(aad_block1),
        .aad_block2(aad_block2),
        .aad_bitlen(aad_bitlen)
    );

    logic [127:0] key_in;
    logic         new_packet;
    logic         aad_valid;
    logic [127:0] aad_block;
    logic         aad_last;
    logic         pt_valid;
    logic [127:0] plaintext;
    logic         pt_last;
    logic         ready;
    logic         ct_valid;
    logic [127:0] ciphertext;
    logic         tag_valid;
    logic [127:0] tag;

    aes_gcm_core u_gcm (
        .clk       (clk),
        .rst_n     (rst_n),
        .key_in    (key_in),
        .j0        (j0),
        .new_packet(new_packet),
        .aad_valid (aad_valid),
        .aad_block (aad_block),
        .aad_last  (aad_last),
        .pt_valid  (pt_valid),
        .plaintext (plaintext),
        .pt_last   (pt_last),
        .aad_bitlen(aad_bitlen),
        .pt_bitlen (p_pt_bitlen),
        .ready     (ready),
        .ct_valid  (ct_valid),
        .ciphertext(ciphertext),
        .tag_valid (tag_valid),
        .tag       (tag)
    );

    logic         b_start;
    logic         out_valid;
    logic [127:0] out_data;
    logic         out_last;
    logic [15:0]  out_keep;

    macsec_tx_builder u_builder (
        .clk        (clk),
        .rst_n      (rst_n),
        .mac_da     (p_mac_da),
        .mac_sa     (p_mac_sa),
        .sectag     (sectag),
        .sectag_len (sectag_len),
        .start_frame(b_start),
        .ct_valid   (ct_valid),
        .ciphertext (ciphertext),
        .pt_bitlen  (p_pt_bitlen),
        .tag_valid  (tag_valid),
        .tag        (tag),
        .out_valid  (out_valid),
        .out_data   (out_data),
        .out_last   (out_last),
        .out_keep   (out_keep)
    );

    logic         f_inc_sci [0:31];
    logic [7:0]   f_tci     [0:31];
    logic [7:0]   f_sl      [0:31];
    logic [31:0]  f_pn      [0:31];
    logic [63:0]  f_sci     [0:31];
    int           f_in_len  [0:31];
    int           f_out_len [0:31];
    logic [127:0] f_in      [0:639];
    logic [127:0] f_out     [0:639];

    `include "vectors_macsec.svh"

    logic [127:0] pt_q [0:31];
    int           pt_cnt;
    logic [7:0]   rx_bytes [0:511];
    int           rx_cnt;
    int           rx_last;
    int           errors;

    always @(posedge clk) begin
        if (rst_n && p_pt_valid) begin
            pt_q[pt_cnt] = p_pt_block;
            pt_cnt       = pt_cnt + 1;
        end
        if (rst_n && out_valid) begin
            for (int b = 0; b < 16; b++) begin
                if (out_keep[b]) begin
                    rx_bytes[rx_cnt] = out_data[b*8 +: 8];
                    rx_cnt           = rx_cnt + 1;
                end
            end
            if (out_last) rx_last = rx_last + 1;
        end
    end

    task automatic run_frame(input int n);
        int nin;
        int nout;
        int guard;
        int ferr;
        logic [7:0] exp_b;
        nin  = (f_in_len[n] + 15) / 16;
        pt_cnt  = 0;
        rx_cnt  = 0;
        rx_last = 0;
        ferr    = 0;

        @(negedge clk);
        tci_an      = f_tci[n];
        sl          = f_sl[n];
        pn          = f_pn[n];
        sci         = f_sci[n];
        include_sci = f_inc_sci[n];
        p_start     = 1'b1;
        @(negedge clk);
        p_start = 1'b0;
        for (int i = 0; i < nin; i++) begin
            p_in_valid       = 1'b1;
            p_in_data        = f_in[n * 20 + i];
            p_in_last        = (i == nin - 1);
            p_in_valid_bytes = (i == nin - 1) ? 5'(f_in_len[n] - 16 * i) : 5'd16;
            @(negedge clk);
        end
        p_in_valid = 1'b0;
        p_in_last  = 1'b0;
        repeat (2) @(negedge clk);

        b_start = 1'b1;
        @(negedge clk);
        b_start    = 1'b0;
        new_packet = 1'b1;
        @(negedge clk);
        new_packet = 1'b0;

        guard = 0;
        while (u_gcm.state != ST_PROC_AAD && guard < 500) begin
            @(negedge clk);
            guard++;
        end
        aad_valid = 1'b1;
        aad_block = aad_block1;
        @(negedge clk);
        aad_block = aad_block2;
        aad_last  = 1'b1;
        @(negedge clk);
        aad_valid = 1'b0;
        aad_last  = 1'b0;

        for (int i = 0; i < pt_cnt; i++) begin
            pt_valid  = 1'b1;
            plaintext = pt_q[i];
            pt_last   = (i == pt_cnt - 1);
            @(posedge clk);
            while (!ready) @(posedge clk);
            @(negedge clk);
        end
        pt_valid = 1'b0;
        pt_last  = 1'b0;

        guard = 0;
        while (rx_last == 0 && guard < 500) begin
            @(negedge clk);
            guard++;
        end
        repeat (3) @(negedge clk);

        if (rx_cnt != f_out_len[n]) begin
            $display("ERROR: frame %0d output %0d bytes, expected %0d", n, rx_cnt, f_out_len[n]);
            ferr++;
        end
        if (rx_last != 1) begin
            $display("ERROR: frame %0d out_last seen %0d times", n, rx_last);
            ferr++;
        end
        for (int i = 0; i < f_out_len[n] && i < rx_cnt; i++) begin
            exp_b = f_out[n * 20 + i / 16][(i % 16) * 8 +: 8];
            if (rx_bytes[i] !== exp_b) begin
                if (ferr < 4) $display("ERROR: frame %0d byte %0d got %h expected %h", n, i, rx_bytes[i], exp_b);
                ferr++;
            end
        end
        if (ferr == 0)
            $display("  frame %0d: user data %3d B, SCI %s, output %3d B (DA|SA|SecTAG|C|ICV) match",
                     n, f_in_len[n] - 12, f_inc_sci[n] ? "in SecTAG " : "implicit  ", rx_cnt);
        errors += ferr;
    endtask

    initial begin
        rst_n            = 1'b0;
        p_start          = 1'b0;
        p_in_valid       = 1'b0;
        p_in_data        = 128'd0;
        p_in_last        = 1'b0;
        p_in_valid_bytes = 5'd0;
        tci_an           = 8'h00;
        sl               = 8'h00;
        pn               = 32'h0;
        sci              = 64'h0;
        include_sci      = 1'b0;
        new_packet       = 1'b0;
        aad_valid        = 1'b0;
        aad_block        = 128'd0;
        aad_last         = 1'b0;
        pt_valid         = 1'b0;
        plaintext        = 128'd0;
        pt_last          = 1'b0;
        b_start          = 1'b0;
        errors           = 0;
        load_macsec_vectors();
        key_in = M_KEY;
        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        repeat (2) @(posedge clk);

        for (int n = 0; n < N_FRM; n++) run_frame(n);

        $display("");
        if (errors == 0)
            $display("PASS: tb_macsec_tx, %0d frames, 0 errors", N_FRM);
        else
            $display("FAIL: tb_macsec_tx, %0d errors", errors);
        $finish;
    end

    initial begin
        #500000;
        $display("FAIL: timeout");
        $finish;
    end

endmodule
