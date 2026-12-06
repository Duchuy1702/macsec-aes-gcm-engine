`timescale 1ns/1ps

module tb_aes_gcm_core;

    logic         clk;
    logic         rst_n;
    logic [127:0] key_in;
    logic [127:0] j0;
    logic         new_packet;
    logic         aad_valid;
    logic [127:0] aad_block;
    logic         aad_last;
    logic         pt_valid;
    logic [127:0] plaintext;
    logic         pt_last;
    logic [63:0]  aad_bitlen;
    logic [63:0]  pt_bitlen;
    logic         ready;
    logic         ct_valid;
    logic [127:0] ciphertext;
    logic         tag_valid;
    logic [127:0] tag;

    aes_gcm_core dut (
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
        .pt_bitlen (pt_bitlen),
        .ready     (ready),
        .ct_valid  (ct_valid),
        .ciphertext(ciphertext),
        .tag_valid (tag_valid),
        .tag       (tag)
    );

    localparam logic [2:0] ST_PROC_AAD = 3'd2;

    initial clk = 1'b0;
    always #2.5 clk = ~clk;

    string        p_name    [0:31];
    logic [127:0] p_key     [0:31];
    logic [127:0] p_j0      [0:31];
    int           p_aad_len [0:31];
    int           p_pt_len  [0:31];
    logic [127:0] p_tag     [0:31];
    logic [127:0] p_aad     [0:63];
    logic [127:0] p_pt      [0:511];
    logic [127:0] p_ct      [0:511];

    `include "vectors_gcm.svh"

    int cur;
    int ct_idx;
    int tag_seen;
    int errors;
    int pkt_errors;
    int blocks_checked;

    function automatic logic [127:0] byte_mask(input int nbytes);
        logic [127:0] m;
        m = 128'd0;
        for (int b = 0; b < 16; b++) begin
            if (b < nbytes) m[b*8 +: 8] = 8'hff;
        end
        return m;
    endfunction

    always @(posedge clk) begin
        if (rst_n && ct_valid) begin
            int nblk;
            int nb;
            nblk = (p_pt_len[cur] + 15) / 16;
            nb   = (ct_idx == nblk - 1) ? p_pt_len[cur] - 16 * ct_idx : 16;
            if (ct_idx >= nblk) begin
                $display("ERROR: %s extra ciphertext block", p_name[cur]);
                pkt_errors = pkt_errors + 1;
            end else if ((ciphertext & byte_mask(nb)) !== (p_ct[cur * 16 + ct_idx] & byte_mask(nb))) begin
                $display("ERROR: %s block %0d got %h expected %h", p_name[cur], ct_idx,
                         ciphertext & byte_mask(nb), p_ct[cur * 16 + ct_idx] & byte_mask(nb));
                pkt_errors = pkt_errors + 1;
            end
            ct_idx         = ct_idx + 1;
            blocks_checked = blocks_checked + 1;
        end
        if (rst_n && tag_valid) begin
            if (tag !== p_tag[cur]) begin
                $display("ERROR: %s tag got %h expected %h", p_name[cur], tag, p_tag[cur]);
                pkt_errors = pkt_errors + 1;
            end
            tag_seen = tag_seen + 1;
        end
    end

    task automatic run_packet(input int n);
        int naad;
        int npt;
        int guard;
        naad = (p_aad_len[n] + 15) / 16;
        npt  = (p_pt_len[n] + 15) / 16;
        cur        = n;
        ct_idx     = 0;
        tag_seen   = 0;
        pkt_errors = 0;

        @(negedge clk);
        key_in     = p_key[n];
        j0         = p_j0[n];
        aad_bitlen = 64'(p_aad_len[n]) * 64'd8;
        pt_bitlen  = 64'(p_pt_len[n]) * 64'd8;
        new_packet = 1'b1;
        @(negedge clk);
        new_packet = 1'b0;

        guard = 0;
        while (dut.state != ST_PROC_AAD && guard < 500) begin
            @(negedge clk);
            guard++;
        end

        if (naad == 0) begin
            aad_last = 1'b1;
            @(negedge clk);
            aad_last = 1'b0;
        end else begin
            for (int i = 0; i < naad; i++) begin
                aad_valid = 1'b1;
                aad_block = p_aad[n * 2 + i];
                aad_last  = (i == naad - 1);
                @(negedge clk);
            end
            aad_valid = 1'b0;
            aad_last  = 1'b0;
        end

        for (int i = 0; i < npt; i++) begin
            pt_valid  = 1'b1;
            plaintext = p_pt[n * 16 + i];
            pt_last   = (i == npt - 1);
            @(posedge clk);
            while (!ready) @(posedge clk);
            @(negedge clk);
        end
        pt_valid = 1'b0;
        pt_last  = 1'b0;

        guard = 0;
        while (tag_seen == 0 && guard < 500) begin
            @(negedge clk);
            guard++;
        end
        repeat (3) @(negedge clk);

        if (ct_idx != npt) begin
            $display("ERROR: %s got %0d ciphertext blocks, expected %0d", p_name[n], ct_idx, npt);
            pkt_errors++;
        end
        if (tag_seen != 1) begin
            $display("ERROR: %s tag_valid seen %0d times", p_name[n], tag_seen);
            pkt_errors++;
        end
        if (pkt_errors == 0)
            $display("  %-14s AAD %2d B, PT %3d B : ciphertext and tag match", p_name[n], p_aad_len[n], p_pt_len[n]);
        errors += pkt_errors;
    endtask

    initial begin
        rst_n          = 1'b0;
        key_in         = 128'd0;
        j0             = 128'd0;
        new_packet     = 1'b0;
        aad_valid      = 1'b0;
        aad_block      = 128'd0;
        aad_last       = 1'b0;
        pt_valid       = 1'b0;
        plaintext      = 128'd0;
        pt_last        = 1'b0;
        aad_bitlen     = 64'd0;
        pt_bitlen      = 64'd0;
        errors         = 0;
        blocks_checked = 0;
        cur            = 0;
        load_gcm_vectors();
        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        repeat (2) @(posedge clk);

        for (int n = 0; n < N_PKT; n++) run_packet(n);

        $display("");
        if (errors == 0)
            $display("PASS: tb_aes_gcm_core, %0d packets, %0d ciphertext blocks, 0 errors", N_PKT, blocks_checked);
        else
            $display("FAIL: tb_aes_gcm_core, %0d errors", errors);
        $finish;
    end

    initial begin
        #500000;
        $display("FAIL: timeout");
        $finish;
    end

endmodule
