interface apb_if(input PCLK, input PRESETn);

    logic [31:0] PRDATA;
    logic [31:0] PWDATA;
    logic [31:0] PADDR; 
    logic PSEL;
    logic PENABLE;
    logic PWRITE;
    logic PREADY;
    logic PSLVERR;
    logic [2:0] PPROT;
    logic [3:0] PSTRB;
endinterface
