`timescale 1ns/1ps

module bidrv32_axi #(
    parameter int IROM_WORDS = 1024,
    parameter int DMEM_WORDS = 1024,
    parameter     INIT_FILE  = ""
) (
    input  logic        clk,
    input  logic        rstn,
    output logic        trap,

    output logic [31:0] m_axi_awaddr,
    output logic [2:0]  m_axi_awprot,
    output logic        m_axi_awvalid,
    input  logic        m_axi_awready,
    output logic [31:0] m_axi_wdata,
    output logic [3:0]  m_axi_wstrb,
    output logic        m_axi_wvalid,
    input  logic        m_axi_wready,
    input  logic [1:0]  m_axi_bresp,
    input  logic        m_axi_bvalid,
    output logic        m_axi_bready,
    output logic [31:0] m_axi_araddr,
    output logic [2:0]  m_axi_arprot,
    output logic        m_axi_arvalid,
    input  logic        m_axi_arready,
    input  logic [31:0] m_axi_rdata,
    input  logic [1:0]  m_axi_rresp,
    input  logic        m_axi_rvalid,
    output logic        m_axi_rready
);

logic [31:0] pc, instr, addr, wdata, rdata, local_rdata, axi_rdata;
logic [3:0]  wstrb;
logic        re, stall, err, axi_sel, axi_done;

// 0x4000_0000 and above goes to AXI, the rest to local memory
assign axi_sel = (addr[31:30] != 2'b00);
assign rdata   = axi_done ? axi_rdata : local_rdata;

bidrv32 cpu (
    .clk(clk), .rstn(rstn),
    .pc(pc), .instr(instr),
    .dmem_addr(addr), .dmem_wdata(wdata), .dmem_wstrb(wstrb), .dmem_re(re), .dmem_rdata(rdata),
    .stall(stall), .dmem_err(err),
    .trap(trap)
);

irom #(.WORDS(IROM_WORDS), .INIT_FILE(INIT_FILE)) rom (.addr(pc), .instr(instr));

dmem #(.WORDS(DMEM_WORDS)) ram (
    .clk(clk), .addr(addr), .wdata(wdata),
    .wstrb(axi_sel ? 4'b0000 : wstrb), .rdata(local_rdata)
);

axi_lite_master axi (
    .clk(clk), .rstn(rstn),
    .re(re && axi_sel), .wstrb(axi_sel ? wstrb : 4'b0000),
    .addr(addr), .wdata(wdata), .rdata(axi_rdata),
    .stall(stall), .err(err), .done(axi_done),
    .*
);

endmodule
