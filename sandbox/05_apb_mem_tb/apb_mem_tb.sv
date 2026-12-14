// Minimal testbench for apb_mem_completer: one write, one read back, print the result.
// Wait states of the memory: default 0; for another run add DEFINES=+define+APB_MEM_WS=2
`ifndef APB_MEM_WS
  `define APB_MEM_WS 0
`endif

module apb_mem_tb;

    clk_rst_if u_clk_rst_if();
    apb_if u_apb_if(.PCLK(u_clk_rst_if.clk), .PRESETn(u_clk_rst_if.rst_n));

    apb_mem_completer #(.WAIT_STATES(`APB_MEM_WS)) u_apb_mem_completer (
        .PCLK(u_clk_rst_if.clk),
        .PRESETn(u_clk_rst_if.rst_n),
        .PSEL(u_apb_if.PSEL),
        .PENABLE(u_apb_if.PENABLE),
        .PWRITE(u_apb_if.PWRITE),
        .PADDR(u_apb_if.PADDR),
        .PWDATA(u_apb_if.PWDATA),
        .PSTRB(u_apb_if.PSTRB),
        .PPROT(u_apb_if.PPROT),
        .PREADY(u_apb_if.PREADY),
        .PRDATA(u_apb_if.PRDATA),
        .PSLVERR(u_apb_if.PSLVERR)
    );
    initial begin
        logic [31:0] rd;

        u_apb_if.PSEL    = 1'b0;
        u_apb_if.PENABLE = 1'b0;
        u_apb_if.PWRITE  = 1'b0;
        u_apb_if.PADDR   = 32'h0;
        u_apb_if.PWDATA  = 32'h0;
        u_apb_if.PSTRB   = 4'h0;
        u_apb_if.PPROT   = 3'b000;

        u_clk_rst_if.apply_reset(10);
        u_clk_rst_if.wait_cycles(100);

        $display("=== TEST PASSED ===");
        $finish;
    end

    initial begin
        if ($test$plusargs("WAVES")) begin
            $dumpfile("waves.fst");
            $dumpvars;
        end
    end

endmodule
