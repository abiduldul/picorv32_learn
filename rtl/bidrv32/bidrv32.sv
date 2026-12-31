`timescale 1ns/1ps

module bidrv32 (
    input  logic        clk,
    input  logic        rstn,

    output logic [31:0] pc,
    input  logic [31:0] instr,

    output logic [31:0] dmem_addr,
    output logic [31:0] dmem_wdata,
    output logic [3:0]  dmem_wstrb,
    output logic        dmem_re,
    input  logic [31:0] dmem_rdata,

    input  logic        stall,
    input  logic        dmem_err,

    output logic        trap
);

localparam logic [6:0] OP_REG    = 7'b0110011, 
                       OP_IMM    = 7'b0010011, 
                       OP_LOAD   = 7'b0000011,
                       OP_STORE  = 7'b0100011,
                       OP_BRANCH = 7'b1100011,
                       OP_JAL    = 7'b1101111,
                       OP_JALR   = 7'b1100111,
                       OP_LUI    = 7'b0110111,
                       OP_AUIPC  = 7'b0010111,
                       OP_FENCE  = 7'b0001111,
                       OP_SYSTEM = 7'b1110011;

localparam logic [3:0] ALU_ADD = 4'd0, ALU_SUB = 4'd1, ALU_AND = 4'd2, ALU_OR  = 4'd3,
                       ALU_XOR = 4'd4, ALU_SLL = 4'd5, ALU_SRL = 4'd6, ALU_SRA = 4'd7,
                       ALU_SLT = 4'd8, ALU_SLTU = 4'd9;

// Decoder
logic [6:0] opcode, funct7;
logic [4:0] rd, rs1, rs2;
logic [2:0] funct3;

assign opcode = instr[6:0];
assign rd     = instr[11:7];
assign funct3 = instr[14:12];
assign rs1    = instr[19:15];
assign rs2    = instr[24:20];
assign funct7 = instr[31:25];

// Immediate generator
logic [31:0] imm_i, imm_s, imm_b, imm_u, imm_j;

assign imm_i = {{20{instr[31]}}, instr[31:20]};
assign imm_s = {{20{instr[31]}}, instr[31:25], instr[11:7]};
assign imm_b = {{19{instr[31]}}, instr[31], instr[7], instr[30:25], instr[11:8], 1'b0};
assign imm_u = {instr[31:12], 12'b0};
assign imm_j = {{11{instr[31]}}, instr[31], instr[19:12], instr[20], instr[30:21], 1'b0};

// Control unit
logic       reg_we;
logic       mem_read, mem_write;
logic [3:0] alu_op;
logic       illegal;

function automatic logic [3:0] alu_decode(input logic [2:0] f3, input logic alt);
    case (f3)
        3'b000:  alu_decode = alt ? ALU_SUB : ALU_ADD;
        3'b001:  alu_decode = ALU_SLL;
        3'b010:  alu_decode = ALU_SLT;
        3'b011:  alu_decode = ALU_SLTU;
        3'b100:  alu_decode = ALU_XOR;
        3'b101:  alu_decode = alt ? ALU_SRA : ALU_SRL;
        3'b110:  alu_decode = ALU_OR;
        default: alu_decode = ALU_AND;
    endcase
endfunction

always_comb begin
    reg_we    = 1'b0;
    mem_read  = 1'b0;
    mem_write = 1'b0;
    alu_op    = ALU_ADD;
    illegal   = 1'b0;

    case (opcode)
        OP_REG: begin
            reg_we  = 1'b1;
            alu_op  = alu_decode(funct3, funct7[5]);
            illegal = !(funct7 == 7'b0000000 ||
                        (funct7 == 7'b0100000 && (funct3 == 3'b000 || funct3 == 3'b101)));
        end
        OP_IMM: begin
            reg_we = 1'b1;
            alu_op = alu_decode(funct3, (funct3 == 3'b101) && funct7[5]);
            if (funct3 == 3'b001) illegal = (funct7 != 7'b0000000);
            if (funct3 == 3'b101) illegal = (funct7 != 7'b0000000 && funct7 != 7'b0100000);
        end
        OP_LOAD: begin
            reg_we   = 1'b1;
            mem_read = 1'b1;
            illegal  = (funct3 == 3'b011 || funct3 == 3'b110 || funct3 == 3'b111);
        end
        OP_STORE: begin
            mem_write = 1'b1;
            illegal   = (funct3 > 3'b010);
        end
        OP_BRANCH: illegal = (funct3 == 3'b010 || funct3 == 3'b011);
        OP_JAL:    reg_we = 1'b1;
        OP_JALR: begin
            reg_we  = 1'b1;
            illegal = (funct3 != 3'b000);
        end
        OP_LUI, OP_AUIPC: reg_we = 1'b1;
        OP_FENCE:  ;                
        OP_SYSTEM: illegal = 1'b1;   
        default:   illegal = 1'b1;
    endcase
end

// Register file
logic [31:0] wd, rdata1, rdata2;
logic [31:0] regs [0:31];

always_ff @(posedge clk or negedge rstn) begin
    if (!rstn) begin
        for (int i = 0; i < 32; i++)
            regs[i] <= 32'b0;
    end
    else if (reg_we && !trap && !stall && (rd != 5'd0)) begin
        regs[rd] <= wd;
    end
end

assign rdata1 = (rs1 == 5'd0) ? 32'b0 : regs[rs1]; 
assign rdata2 = (rs2 == 5'd0) ? 32'b0 : regs[rs2];

// ALU
logic [31:0] alu_b, alu_result;

assign alu_b = (opcode == OP_REG)   ? rdata2 : (opcode == OP_STORE) ? imm_s  : imm_i;

always_comb begin
    case (alu_op)
        ALU_ADD:  alu_result = rdata1 + alu_b;
        ALU_SUB:  alu_result = rdata1 - alu_b;
        ALU_AND:  alu_result = rdata1 & alu_b;
        ALU_OR:   alu_result = rdata1 | alu_b;
        ALU_XOR:  alu_result = rdata1 ^ alu_b;
        ALU_SLL:  alu_result = rdata1 << alu_b[4:0];
        ALU_SRL:  alu_result = rdata1 >> alu_b[4:0];
        ALU_SRA:  alu_result = $signed(rdata1) >>> alu_b[4:0];
        ALU_SLT:  alu_result = {31'b0, $signed(rdata1) < $signed(alu_b)};
        ALU_SLTU: alu_result = {31'b0, rdata1 < alu_b};
        default:  alu_result = 32'b0;
    endcase
end

// Branch and next PC
logic        take_branch;
logic [31:0] pc_plus4, pc_next;

always_comb begin
    case (funct3)
        3'b000:  take_branch = (rdata1 == rdata2);
        3'b001:  take_branch = (rdata1 != rdata2);
        3'b100:  take_branch = ($signed(rdata1) <  $signed(rdata2));
        3'b101:  take_branch = ($signed(rdata1) >= $signed(rdata2));
        3'b110:  take_branch = (rdata1 <  rdata2);
        3'b111:  take_branch = (rdata1 >= rdata2);
        default: take_branch = 1'b0;
    endcase
end

assign pc_plus4 = pc + 32'd4;

always_comb begin
    case (opcode)
        OP_JAL:    pc_next = pc + imm_j;
        OP_JALR:   pc_next = {alu_result[31:1], 1'b0};    
        OP_BRANCH: pc_next = take_branch ? pc + imm_b : pc_plus4;
        default:   pc_next = pc_plus4;
    endcase
end

always_ff @(posedge clk or negedge rstn) begin
    if (!rstn)      pc <= 32'd0;
    else if (!trap && !stall) pc <= pc_next;
end

// Data memory
logic [1:0] offset;
logic       misaligned;

assign offset    = alu_result[1:0];
assign dmem_addr = alu_result;

assign misaligned = ((mem_read || mem_write) &&
                     ((funct3[1:0] == 2'b01 && offset[0]) ||
                      (funct3[1:0] == 2'b10 && offset != 2'b00)))
                    || (pc_next[1:0] != 2'b00);   

// dmem_err arrives after the access, so it must not block it
logic fault;
assign fault   = illegal || misaligned;
assign trap    = fault || (dmem_err && (mem_read || mem_write));
assign dmem_re = mem_read && !fault && rstn;

always_comb begin
    case (funct3[1:0])
        2'b00:   begin dmem_wdata = {4{rdata2[7:0]}};  dmem_wstrb = 4'b0001 << offset; end
        2'b01:   begin dmem_wdata = {2{rdata2[15:0]}}; dmem_wstrb = 4'b0011 << offset; end
        default: begin dmem_wdata = rdata2;            dmem_wstrb = 4'b1111;           end
    endcase
    if (!mem_write || fault || !rstn) dmem_wstrb = 4'b0000;
end

logic [31:0] shifted, load_data;
assign shifted = dmem_rdata >> {offset, 3'b000};    

always_comb begin
    case (funct3)
        3'b000:  load_data = {{24{shifted[7]}},  shifted[7:0]};
        3'b001:  load_data = {{16{shifted[15]}}, shifted[15:0]};
        3'b100:  load_data = {24'b0, shifted[7:0]};
        3'b101:  load_data = {16'b0, shifted[15:0]};
        default: load_data = dmem_rdata;
    endcase
end

// Write back
always_comb begin
    case (opcode)
        OP_LOAD:         wd = load_data;
        OP_JAL, OP_JALR: wd = pc_plus4;       
        OP_LUI:          wd = imm_u;
        OP_AUIPC:        wd = pc + imm_u;
        default:         wd = alu_result;
    endcase
end

endmodule
