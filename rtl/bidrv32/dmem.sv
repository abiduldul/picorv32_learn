`timescale 1ns/1ps

module dmem #(
    parameter int WORDS = 1024
) (
    input  logic        clk,
    input  logic [31:0] addr,
    input  logic [31:0] wdata,
    input  logic [3:0]  wstrb,
    output logic [31:0] rdata
);

    logic [31:0] mem [0:WORDS-1];
    logic [$clog2(WORDS)-1:0] word;

    assign word  = addr[$clog2(WORDS)+1:2];
    assign rdata = mem[word];

    always_ff @(posedge clk) begin
        for (int i = 0; i < 4; i++)
            if (wstrb[i]) mem[word][8*i +: 8] <= wdata[8*i +: 8];
    end

endmodule
