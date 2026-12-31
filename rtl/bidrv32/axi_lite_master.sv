`timescale 1ns/1ps

module axi_lite_master (
    input  logic        clk,
    input  logic        rstn,

    input  logic        re,
    input  logic [3:0]  wstrb,
    input  logic [31:0] addr,
    input  logic [31:0] wdata,
    output logic [31:0] rdata,
    output logic        stall,
    output logic        err,
    output logic        done,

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

typedef enum logic [2:0] {IDLE, READ, WRITE, DONE, ERROR} state_t;
state_t state;

logic        we;
logic [31:0] addr_q;
assign we = (wstrb != 4'b0000);

// The CPU holds its request while stall = 1
assign stall = (re || we) && (state != DONE) && (state != ERROR);
assign done  = (state == DONE);
assign err   = (state == ERROR);

assign m_axi_araddr = addr_q;
assign m_axi_awaddr = addr_q;
assign m_axi_arprot = 3'b000;
assign m_axi_awprot = 3'b000;

always_ff @(posedge clk or negedge rstn) begin
    if (!rstn) begin
        state         <= IDLE;
        addr_q        <= 32'b0;
        rdata         <= 32'b0;
        m_axi_wdata   <= 32'b0;
        m_axi_wstrb   <= 4'b0;
        m_axi_arvalid <= 1'b0;
        m_axi_rready  <= 1'b0;
        m_axi_awvalid <= 1'b0;
        m_axi_wvalid  <= 1'b0;
        m_axi_bready  <= 1'b0;
    end
    else case (state)
        IDLE: begin
            if (re || we) addr_q <= {addr[31:2], 2'b00};
            if (re) begin
                m_axi_arvalid <= 1'b1;
                m_axi_rready  <= 1'b1;
                state         <= READ;
            end
            else if (we) begin
                m_axi_wdata   <= wdata;
                m_axi_wstrb   <= wstrb;
                m_axi_awvalid <= 1'b1;
                m_axi_wvalid  <= 1'b1;
                m_axi_bready  <= 1'b1;
                state         <= WRITE;
            end
        end

        READ: begin
            if (m_axi_arready) m_axi_arvalid <= 1'b0;
            if (m_axi_rvalid) begin
                rdata        <= m_axi_rdata;
                m_axi_rready <= 1'b0;
                state        <= m_axi_rresp[1] ? ERROR : DONE;
            end
        end

        // Address and data may be accepted in any order
        WRITE: begin
            if (m_axi_awready) m_axi_awvalid <= 1'b0;
            if (m_axi_wready)  m_axi_wvalid  <= 1'b0;
            if (m_axi_bvalid) begin
                m_axi_bready <= 1'b0;
                state        <= m_axi_bresp[1] ? ERROR : DONE;
            end
        end

        DONE:    state <= IDLE;
        default: state <= ERROR;
    endcase
end

endmodule
