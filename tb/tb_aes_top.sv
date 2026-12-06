`timescale 1ns/1ps

module tb_aes_top;

    logic         clk;
    logic         rst_n;
    logic [127:0] key_in;
    logic [127:0] data;
    logic         valid_in;
    logic         ready;
    logic         valid_out;
    logic [127:0] ciphertext;

    aes_top dut (
        .clk       (clk),
        .rst_n     (rst_n),
        .key_in    (key_in),
        .data      (data),
        .valid_in  (valid_in),
        .ready     (ready),
        .valid_out (valid_out),
        .ciphertext(ciphertext)
    );

    initial clk = 1'b0;
    always #2.5 clk = ~clk;

    logic [127:0] v_key [0:127];
    logic [127:0] v_pt  [0:127];
    logic [127:0] v_ct  [0:127];

    `include "vectors_aes.svh"

    logic [127:0] exp_ct    [0:1023];
    int           exp_cycle [0:1023];
    int           wr_ptr;
    int           rd_ptr;
    int           cycle;
    int           errors;
    int           lat_min;
    int           lat_max;
    int           last_out_cycle;
    int           max_gap;
    int           pending_idx;

    always @(posedge clk) begin
        cycle <= cycle + 1;
        if (rst_n && ready && valid_in) begin
            exp_ct[wr_ptr]    <= v_ct[pending_idx];
            exp_cycle[wr_ptr] <= cycle;
            wr_ptr            <= wr_ptr + 1;
        end
        if (rst_n && valid_out) begin
            if (rd_ptr >= wr_ptr) begin
                $display("ERROR: unexpected output %h at cycle %0d", ciphertext, cycle);
                errors <= errors + 1;
            end else begin
                if (ciphertext !== exp_ct[rd_ptr]) begin
                    $display("ERROR: block %0d got %h expected %h", rd_ptr, ciphertext, exp_ct[rd_ptr]);
                    errors <= errors + 1;
                end
                if (cycle - exp_cycle[rd_ptr] < lat_min) lat_min <= cycle - exp_cycle[rd_ptr];
                if (cycle - exp_cycle[rd_ptr] > lat_max) lat_max <= cycle - exp_cycle[rd_ptr];
                rd_ptr <= rd_ptr + 1;
            end
        end
    end

    task automatic send_block(input int idx);
        @(negedge clk);
        key_in      = v_key[idx];
        data        = v_pt[idx];
        pending_idx = idx;
        valid_in    = 1'b1;
        @(posedge clk);
        while (!ready) @(posedge clk);
        #0.1;
    endtask

    task automatic idle(input int n);
        repeat (n) begin
            @(negedge clk);
            valid_in = 1'b0;
        end
    endtask

    task automatic wait_drain();
        int guard;
        guard = 0;
        while (rd_ptr != wr_ptr && guard < 200) begin
            @(posedge clk);
            guard++;
        end
        idle(2);
    endtask

    int t_start;
    int t_end;
    int b0;

    initial begin
        rst_n       = 1'b0;
        key_in      = 128'd0;
        data        = 128'd0;
        valid_in    = 1'b0;
        wr_ptr      = 0;
        rd_ptr      = 0;
        cycle       = 0;
        errors      = 0;
        lat_min     = 1000;
        lat_max     = 0;
        pending_idx = 0;
        load_aes_vectors();
        repeat (3) @(posedge clk);
        rst_n = 1'b1;

        $display("Test 1: FIPS-197 Appendix C.1");
        send_block(0);
        idle(1);
        wait_drain();

        $display("Test 2: SP 800-38A F.1.1 ECB-AES128, 4 blocks back to back");
        send_block(1);
        idle(1);
        wait_drain();
        b0 = wr_ptr;
        t_start = cycle;
        for (int i = 1; i <= 4; i++) send_block(i);
        idle(1);
        wait_drain();
        if (wr_ptr - b0 != 4) begin
            $display("ERROR: test 2 accepted %0d blocks", wr_ptr - b0);
            errors++;
        end
        if (exp_cycle[b0 + 3] - exp_cycle[b0] != 3) begin
            $display("ERROR: test 2 blocks were not accepted on consecutive cycles");
            errors++;
        end

        $display("Test 3: 64 random blocks, continuous input");
        send_block(5);
        idle(1);
        wait_drain();
        b0 = wr_ptr;
        for (int i = 5; i < N_AES; i++) send_block(i);
        idle(1);
        wait_drain();
        if (exp_cycle[wr_ptr - 1] - exp_cycle[b0] != N_AES - 6) begin
            $display("ERROR: test 3 input stalled, span %0d cycles", exp_cycle[wr_ptr - 1] - exp_cycle[b0]);
            errors++;
        end

        $display("Test 4: key change while blocks are in the pipeline");
        for (int i = 1; i <= 4; i++) send_block(i);
        send_block(0);
        for (int i = 6; i < 10; i++) send_block(i);
        idle(1);
        wait_drain();

        $display("Test 5: reset in the middle of a stream, then restart");
        send_block(1);
        send_block(2);
        @(negedge clk);
        valid_in = 1'b0;
        rst_n    = 1'b0;
        repeat (2) @(negedge clk);
        rst_n  = 1'b1;
        rd_ptr = wr_ptr;
        idle(15);
        send_block(0);
        idle(1);
        wait_drain();

        $display("");
        $display("blocks checked : %0d", rd_ptr);
        $display("latency        : %0d..%0d cycles", lat_min, lat_max);
        if (errors == 0 && rd_ptr == wr_ptr && lat_min == 10 && lat_max == 10)
            $display("PASS: tb_aes_top, %0d blocks, 0 errors", rd_ptr);
        else
            $display("FAIL: tb_aes_top, %0d errors", errors);
        $finish;
    end

    initial begin
        #200000;
        $display("FAIL: timeout");
        $finish;
    end

endmodule
