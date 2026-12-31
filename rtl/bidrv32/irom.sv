`timescale 1ns/1ps

module irom #(
    parameter int WORDS     = 1024,
    parameter     INIT_FILE = ""
) (
    input  logic [31:0] addr,
    output logic [31:0] instr
);

    logic [31:0] mem [0:WORDS-1];

    initial begin
        if (INIT_FILE != "") $readmemh(INIT_FILE, mem);
    end

    assign instr = mem[addr[$clog2(WORDS)+1:2]];

endmodule
