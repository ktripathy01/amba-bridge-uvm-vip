module apb_mem_completer #(parameter int WAIT_STATES = 0 ) // ACCESS cycles with PREADY low before the completing cycl

    (
        input  logic        PCLK,
        input  logic        PRESETn,
        input  logic        PSEL,
        input  logic        PENABLE,
        input  logic        PWRITE,
        input  logic [31:0] PADDR,
        input  logic [31:0] PWDATA,
        input  logic [3:0]  PSTRB,
        input  logic [2:0]  PPROT,
        output logic        PREADY,
        output logic [31:0] PRDATA,
        output logic        PSLVERR
      );
        import bridge_map_pkg::*;

        logic [31:0] mem [0:511];           // 512 words = 2 KB, the memory region of the map
        logic [8:0]  idx;                   // word index inside the region
        logic [4:0]  wait_cnt;              // counts ACCESS cycles of the current transfer
        logic        access;                // ACCESS phase: PSEL and PENABLE both high
        logic        mapped;                // address is inside the memory region
        logic        complete;              // this is the completing cycle

        assign access   = PSEL && PENABLE;
        assign mapped   = is_mem(PADDR);
        assign idx      = PADDR[10:2];                   // 512 words of 0x400..0xBFF; bits [10:2] pick the word, is_mem() gates the region (spec 6.4)
        assign complete = access && (int'(wait_cnt) == WAIT_STATES);

        // wait-state counter: restarts for every transfer
        always_ff @(posedge PCLK or negedge PRESETn) begin
          if (!PRESETn)       wait_cnt <= '0;
          else if (!access)   wait_cnt <= '0;
          else if (complete)  wait_cnt <= '0;
          else                wait_cnt <= wait_cnt + 5'd1;
        end

        // outputs: PREADY only in the completing cycle, PSLVERR for unmapped addresses, data for mapped reads
        assign PREADY  = complete;
        assign PSLVERR = complete && !mapped;
        assign PRDATA  = (complete && mapped && !PWRITE) ? mem[idx] : 32'h0;

        // writes land at the completing edge, one byte lane per strobe bit
        always_ff @(posedge PCLK or negedge PRESETn) begin
          if (!PRESETn) begin
            mem <= '{default: 32'h0};                     // every word to zero in one assignment
          end else if (complete && mapped && PWRITE) begin
            if (PSTRB[0]) mem[idx][7:0]   <= PWDATA[7:0];
            if (PSTRB[1]) mem[idx][15:8]  <= PWDATA[15:8];
            if (PSTRB[2]) mem[idx][23:16] <= PWDATA[23:16];
            if (PSTRB[3]) mem[idx][31:24] <= PWDATA[31:24];
          end
        end
endmodule
