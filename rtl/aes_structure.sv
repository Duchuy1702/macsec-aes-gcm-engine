module aes_structure (
    input logic         clk   ,
    input logic         rst_n ,
    input logic [127:0] key   ,
    input logic [127:0] data  ,
    output logic [127:0] ciphertext

);

    logic [127:0] round_key[0:10] ;

    logic [127:0] data_round_in[1:10] ;
    logic [127:0] data_round_out[0:9];

    logic [127:0] data_sub_round[1:10] ;
    logic [127:0] data_shift_round[1:10];
    logic [127:0] data_mix_round[1:9];

    key_expansion key_exp_inst (
        .clk(clk),
        .rst_n(rst_n),
        .key(key),
        .round_key_initial(round_key[0]),
        .round_key1(round_key[1]),
        .round_key2(round_key[2]),
        .round_key3(round_key[3]),
        .round_key4(round_key[4]),
        .round_key5(round_key[5]),
        .round_key6(round_key[6]),
        .round_key7(round_key[7]),
        .round_key8(round_key[8]),
        .round_key9(round_key[9]),
        .round_key10(round_key[10])

    );

   assign data_round_out[0] = data ^ round_key[0];

 genvar i;
  generate

    for (i = 1; i < 10; i++) begin : aes_rounds
        always_ff @(posedge clk or negedge rst_n) begin
            if (!rst_n) begin
                data_round_in[i] <= 128'b0;
            end else begin
                data_round_in[i] <= data_round_out[i-1] ;
            end
        end
       sub_bytes sub_bytes_inst (
            .state_in(data_round_in[i]),
            .state_out(data_sub_round[i])
        );
        shift_rows shift_rows_inst (
            .state_in(data_sub_round[i]),
            .state_out(data_shift_round[i])
        );

        mix_columns mix_columns_inst (
            .state_in(data_shift_round[i]),
            .state_out(data_mix_round[i])
        );
     assign data_round_out[i] = data_mix_round[i] ^ round_key[i];

    end

  endgenerate

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            data_round_in[10] <= 128'b0;
        end else begin
            data_round_in[10] <= data_round_out[9];
        end
    end
       sub_bytes sub_bytes_inst (
            .state_in(data_round_in[10]),
            .state_out(data_sub_round[10])
        );
        shift_rows shift_rows_inst (
            .state_in(data_sub_round[10]),
            .state_out(data_shift_round[10])
        );

     assign ciphertext = data_shift_round[10] ^ round_key[10];

    endmodule
