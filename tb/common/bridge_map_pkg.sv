package bridge_map_pkg;
  localparam logic [31:0] APB_BASE = 32'h4000_0000;  // window = APB_BASE .. APB_BASE + 'hFFF
  // offsets inside the window
  localparam logic [11:0] REG_LO  = 12'h000, REG_HI  = 12'h01B;  // seven 32-bit registers
  localparam logic [11:0] HOLE_LO = 12'h01C, HOLE_HI = 12'h3FF;  // unmapped
  localparam logic [11:0] MEM_LO  = 12'h400, MEM_HI  = 12'hBFF;  // 2 KB memory, 512 words
  localparam logic [11:0] RSVD_LO = 12'hC00, RSVD_HI = 12'hFFF;  // unmapped
  localparam int          MAX_APB_WAIT_STATES = 16;              // upper bound any completer knob may use

  function automatic bit in_window (logic [31:0] a); return a[31:12] == APB_BASE[31:12]; endfunction
  function automatic bit is_reg    (logic [31:0] a); return in_window(a) && (a[11:0] <= REG_HI); endfunction
  function automatic bit is_mem    (logic [31:0] a); return in_window(a) && (a[11:0] >= MEM_LO) && (a[11:0] <= MEM_HI); endfunction
  function automatic bit is_mapped (logic [31:0] a); return is_reg(a) || is_mem(a); endfunction
endpackage
