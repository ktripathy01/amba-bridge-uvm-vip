# Phase 2: APB VIP

Result when done: your own RTL APB memory (`apb_mem_completer`), the APB agent working as an active requester and as an active completer (with the pluggable model), the monitor, sequences, a passing UVM test with the `=== TEST PASSED ===` banner, the APB checker bound in and seen failing on a deliberate bug, and APB functional coverage. This is the template every later agent copies, so every class here is given in full. Type it, do not paste it, and read each line as you type.

Estimate: three weeks.

Naming reminder: the spec (`docs/architecture.md`) section 3 fixes every name used below. The APB agent never knows about the project's registers; that knowledge arrives in Phase 3 through `bridge_apb_model`.

---

### Step 2.1: Branch and read

**Goal:** start the phase branch; have the APB protocol and the UVM agent structure fresh in mind.

**Read:** APB note (again, now with the signal table beside you); UVM note, the sections on the sequence item, the driver and sequencer handshake, the monitor and analysis ports, the agent and config object; spec sections 4, 6.4, 7, 8.1 and 8.2.

**Do:**

1. ```bash
   git switch main
   ```
   ```bash
   git pull
   ```
   ```bash
   git switch -c feat/phase2-apb-vip
   ```
2. Draw on paper, from the spec section 8.2, which component drives which `apb_if` signal in the unit testbench: the requester driver, your RTL memory, the monitor (drives nothing), the checker (drives nothing).

**Check:** `git branch --show-current` prints `feat/phase2-apb-vip`.

**Report:** your drawing as a short list ("PSEL: requester driver", and so on).

- [ ] 2.1 done

---

### Step 2.2: Shared package, clock-and-reset interface, APB interface

**Goal:** the three files that everything else includes.

**Read:** spec sections 4, 7.1 and 8.1; SV note sections 4 and 5.

**Do:**

1. Create `tb/common/bridge_map_pkg.sv` exactly as printed in the spec section 4 (the `package bridge_map_pkg; ... endpackage` block).
2. Create `tb/common/clk_rst_if.sv` exactly as printed in the spec section 7.1.
3. Create `tb/apb/apb_if.sv`:
   ```systemverilog
   interface apb_if (input logic PCLK, input logic PRESETn);
     logic        PSEL;
     logic        PENABLE;
     logic        PWRITE;
     logic [31:0] PADDR;
     logic [31:0] PWDATA;
     logic [3:0]  PSTRB;
     logic [2:0]  PPROT;
     logic        PREADY;
     logic [31:0] PRDATA;
     logic        PSLVERR;
   endinterface
   ```
4. Lint the package alone (interfaces are linted in the next step together with the RTL):
   ```bash
   verilator --lint-only -Wall -Wno-fatal --timescale 1ns/1ps tb/common/bridge_map_pkg.sv
   ```
   If Verilator complains that there is no top module, that is fine for a package-only lint; any other message is a typo to fix.

**Check:** the three files exist with the exact names; the lint prints no `%Error` (a package-only lint may complain that there is no top module; that is fine).

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add bridge_map_pkg, clk_rst_if and apb_if"
```

**Report:** the lint output.

- [ ] 2.2 done

---

### Step 2.3: Your first RTL design: `apb_mem_completer`

**Goal:** a small APB memory that follows the spec section 6.4: 512 words at offsets `0x400` to `0xBFF`, byte strobes, a fixed number of wait states, `PSLVERR` for every other offset.

**Read:** spec section 6.4; APB note (the completer's view of the bus); SV note section 3.

**Do:**

1. Create `rtl/apb_mem_completer.sv`:
   ```systemverilog
   module apb_mem_completer #(
     parameter int WAIT_STATES = 0        // ACCESS cycles with PREADY low before the completing cycle
   ) (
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
   ```
2. Lint everything written so far:
   ```bash
   verilator --lint-only -Wall -Wno-fatal --timescale 1ns/1ps tb/common/bridge_map_pkg.sv tb/common/clk_rst_if.sv tb/apb/apb_if.sv rtl/apb_mem_completer.sv --top-module apb_mem_completer
   ```
   One warning is expected and harmless: `PPROT` is never used (the memory ignores protection). `-Wno-fatal` keeps that warning from turning into the closing `%Error: Exiting due to 1 warning(s)` line. Every other warning is yours to fix. If Verilator reports an error on the `mem <= '{default: 32'h0};` line, replace it with `for (int i = 0; i < 512; i++) mem[i] <= 32'h0;`, lint again and report the message.
3. Answer for yourself before moving on: with `WAIT_STATES = 2`, in which ACCESS cycle does `PREADY` go high, and why does the counter reset when `access` is low?

**Check:** the lint prints the one expected `%Warning-UNUSEDSIGNAL` line for `PPROT` and no `%Error` line; you can explain the `complete` expression in one sentence.

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add apb_mem_completer RTL"
```

**Report:** the lint output and your answers to item 3.

- [ ] 2.3 done

---

### Step 2.4: Drive the memory from a plain SystemVerilog testbench

**Goal:** see a real APB transfer on your own design before any UVM, using the posedge-plus-`<=` rule by hand.

**Read:** SV note section 4.2; APB note (cycle tables).

**Do:**

1. ```bash
   mkdir -p sandbox/05_apb_mem_tb
   ```
   Create `sandbox/05_apb_mem_tb/apb_mem_tb.sv`:
   ```systemverilog
   module apb_mem_tb;
     import bridge_map_pkg::*;

   `ifndef WS
     `define WS 0
   `endif

     clk_rst_if clk_rst ();
     apb_if     apb (.PCLK(clk_rst.clk), .PRESETn(clk_rst.rst_n));

     apb_mem_completer #(.WAIT_STATES(`WS)) u_mem (
       .PCLK(clk_rst.clk), .PRESETn(clk_rst.rst_n),
       .PSEL(apb.PSEL), .PENABLE(apb.PENABLE), .PWRITE(apb.PWRITE), .PADDR(apb.PADDR),
       .PWDATA(apb.PWDATA), .PSTRB(apb.PSTRB), .PPROT(apb.PPROT),
       .PREADY(apb.PREADY), .PRDATA(apb.PRDATA), .PSLVERR(apb.PSLVERR)
     );

     // Feature probe for step 2.7: the UVM base test calls an interface task through a virtual interface
     // handle (clk_rst_vif.apply_reset(5)). This tiny class does the same here, in a cheap non-UVM build.
     class rst_ctl;
       virtual clk_rst_if v;
       function new(virtual clk_rst_if h); v = h; endfunction
       task reset(int n); v.apply_reset(n); endtask
     endclass
     rst_ctl rc;

     int errors = 0;

     // one APB transfer with the posedge-plus-<= rule
     task automatic transfer(input bit write, input bit [31:0] addr, input bit [31:0] wdata, input bit [3:0] strb,
                             output bit [31:0] rdata, output bit slverr, output int waits);
       waits = 0;
       @(posedge clk_rst.clk);
       apb.PSEL    <= 1'b1;                       // SETUP cycle starts
       apb.PENABLE <= 1'b0;
       apb.PWRITE  <= write;
       apb.PADDR   <= addr;
       apb.PWDATA  <= write ? wdata : 32'h0;
       apb.PSTRB   <= write ? strb  : 4'b0000;
       apb.PPROT   <= 3'b000;
       @(posedge clk_rst.clk);
       apb.PENABLE <= 1'b1;                       // ACCESS cycle starts
       @(posedge clk_rst.clk);
       while (!apb.PREADY) begin                  // wait states
         waits++;
         @(posedge clk_rst.clk);
       end
       rdata  = apb.PRDATA;                       // the edge that just passed was the completing edge
       slverr = apb.PSLVERR;
       apb.PSEL    <= 1'b0;
       apb.PENABLE <= 1'b0;
     endtask

     task automatic expect_eq(string what, bit [31:0] got, bit [31:0] exp);
       if (got !== exp) begin
         errors++;
         $display("FAIL %s: got 0x%08h expected 0x%08h", what, got, exp);
       end else begin
         $display("ok   %s: 0x%08h", what, got);
       end
     endtask

     initial begin
       bit [31:0] rd;
       bit        err;
       int        w;
       apb.PSEL <= 1'b0; apb.PENABLE <= 1'b0; apb.PWRITE <= 1'b0; apb.PADDR <= '0;
       apb.PWDATA <= '0; apb.PSTRB <= '0; apb.PPROT <= '0;
       rc = new(clk_rst); rc.reset(3);   // through the virtual interface, as the UVM base test will
       repeat (2) @(posedge clk_rst.clk);

       transfer(1'b1, APB_BASE + MEM_LO, 32'h1122_3344, 4'b1111, rd, err, w);
       expect_eq("write slverr", err, 0);
       expect_eq("write wait states", w, `WS);
       transfer(1'b0, APB_BASE + MEM_LO, 32'h0, 4'b0000, rd, err, w);
       expect_eq("read data", rd, 32'h1122_3344);
       expect_eq("read slverr", err, 0);
       transfer(1'b1, APB_BASE + MEM_LO, 32'hAABB_CCDD, 4'b0011, rd, err, w);   // lower half only
       transfer(1'b0, APB_BASE + MEM_LO, 32'h0, 4'b0000, rd, err, w);
       expect_eq("strobed data", rd, 32'h1122_CCDD);
       transfer(1'b0, APB_BASE + MEM_LO + 4, 32'h0, 4'b0000, rd, err, w);
       expect_eq("never-written word", rd, 32'h0);
       transfer(1'b0, APB_BASE + HOLE_LO, 32'h0, 4'b0000, rd, err, w);
       expect_eq("hole slverr", err, 1);
       transfer(1'b1, APB_BASE + RSVD_LO, 32'hFFFF_FFFF, 4'b1111, rd, err, w);
       expect_eq("reserved slverr", err, 1);

       if (errors == 0) $display("=== TEST PASSED ===");
       else             $display("=== TEST FAILED === (%0d errors)", errors);
       $finish;
     end

     initial begin
       if ($test$plusargs("WAVES")) begin
         $dumpfile("waves.fst");
         $dumpvars;
       end
     end
   endmodule
   ```
2. Create `sandbox/05_apb_mem_tb/apb_mem_tb.f`:
   ```
   tb/common/bridge_map_pkg.sv
   tb/common/clk_rst_if.sv
   tb/apb/apb_if.sv
   rtl/apb_mem_completer.sv
   sandbox/05_apb_mem_tb/apb_mem_tb.sv
   ```
3. ```bash
   make sim TOP=apb_mem_tb TEST=none FLIST=sandbox/05_apb_mem_tb/apb_mem_tb.f WAVES=1 UVM=0
   ```
   ```bash
   make sim TOP=apb_mem_tb TEST=ws2 FLIST=sandbox/05_apb_mem_tb/apb_mem_tb.f DEFINES=+define+WS=2 UVM=0
   ```
4. ```bash
   make waves TOP=apb_mem_tb TEST=none
   ```
   Add `apb_mem_tb.apb` (all signals) and find the first write: count the SETUP cycle (PSEL high, PENABLE low), the ACCESS cycle and the edge where PREADY is high. Then find the hole read and watch PSLVERR.

**Check:** both runs print `=== TEST PASSED ===`; the second run reports `write wait states: 0x00000002`; in Surfer you can point at the completing edge of the first write; if Verilator reports `Unsupported` or an error on `v.apply_reset`, stop and report it before step 2.7 (the UVM base test uses the same call).

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add plain SystemVerilog testbench for apb_mem_completer"
```

**Report:** both run outputs and one sentence on what PREADY did in the `WS=2` run (describe the cycles).

- [ ] 2.4 done

---

### Step 2.5: Sequence item, completer model, config object, package skeleton, top stub

**Goal:** the data classes of the agent compile inside `apb_pkg`, and a stub top lets you compile the whole file list after every step from now on.

**Read:** UVM note, the sections on sequence items, objects versus components, the utils macros and config objects; spec section 8.2.

**Do:**

1. Create `tb/apb/apb_seq_item.sv`:
   ```systemverilog
   class apb_seq_item extends uvm_sequence_item;
     `uvm_object_utils(apb_seq_item)

     // request fields, randomized by sequences
     rand bit [31:0]   addr;
     rand bit          write;
     rand bit [31:0]   wdata;
     rand bit [3:0]    strb;
     rand bit [2:0]    prot;
     rand int unsigned idle_cycles;    // cycles with PSEL low that the requester driver inserts first

     // response and observation fields, filled by the driver or the monitor
     bit [31:0] rdata;
     bit        slverr;
     int        wait_states;
     int        idle_before;
     bit        aborted;
     time       start_time;
     time       end_time;

     constraint c_aligned   { addr[1:0] == 2'b00; }
     constraint c_read_strb { !write -> strb == 4'b0000; }
     constraint c_idle      { idle_cycles inside {[0:3]}; }
     constraint c_prot      { prot == 3'b000; }

     function new(string name = "apb_seq_item");
       super.new(name);
     endfunction

     virtual function void do_copy(uvm_object rhs);
       apb_seq_item t;
       if (!$cast(t, rhs)) `uvm_fatal("CAST", "do_copy: rhs is not an apb_seq_item")
       super.do_copy(rhs);
       addr        = t.addr;
       write       = t.write;
       wdata       = t.wdata;
       strb        = t.strb;
       prot        = t.prot;
       idle_cycles = t.idle_cycles;
       rdata       = t.rdata;
       slverr      = t.slverr;
       wait_states = t.wait_states;
       idle_before = t.idle_before;
       aborted     = t.aborted;
       start_time  = t.start_time;
       end_time    = t.end_time;
     endfunction

     virtual function bit do_compare(uvm_object rhs, uvm_comparer comparer);
       apb_seq_item t;
       if (!$cast(t, rhs)) return 0;
       return (addr == t.addr) && (write == t.write) && (strb == t.strb) &&
              (!write || (wdata == t.wdata)) && (write || (rdata == t.rdata)) &&
              (slverr == t.slverr);
     endfunction

     virtual function string convert2string();
       return $sformatf("%s addr=0x%08h wdata=0x%08h strb=%b rdata=0x%08h slverr=%0b waits=%0d idle=%0d%s",
                        write ? "WR" : "RD", addr, wdata, strb, rdata, slverr, wait_states, idle_before,
                        aborted ? " ABORTED" : "");
     endfunction
   endclass
   ```
2. Create `tb/apb/apb_completer_model.sv`:
   ```systemverilog
   // The completer driver's view of "what is behind the bus": a sparse byte memory.
   // The environment extends this class to add the project's registers (Phase 3).
   class apb_completer_model extends uvm_object;
     `uvm_object_utils(apb_completer_model)

     bit [7:0] mem [bit [31:0]];       // byte address -> byte
     bit [7:0] default_byte = 8'h00;   // value of a byte that was never written

     function new(string name = "apb_completer_model");
       super.new(name);
     endfunction

     virtual function void reset();
       mem.delete();
     endfunction

     virtual function bit is_mapped(bit [31:0] addr);
       return 1'b1;                    // the plain model answers every address
     endfunction

     virtual function bit [31:0] read(bit [31:0] addr);
       bit [31:0] base = {addr[31:2], 2'b00};
       bit [31:0] data = '0;
       for (int i = 0; i < 4; i++) begin
         bit [31:0] a = base + i;
         data[8*i +: 8] = mem.exists(a) ? mem[a] : default_byte;
       end
       return data;
     endfunction

     virtual function void write(bit [31:0] addr, bit [31:0] data, bit [3:0] strb);
       bit [31:0] base = {addr[31:2], 2'b00};
       for (int i = 0; i < 4; i++) begin
         bit [31:0] a = base + i;
         if (strb[i]) mem[a] = data[8*i +: 8];
       end
     endfunction
   endclass
   ```
3. Create `tb/apb/apb_config.sv`:
   ```systemverilog
   class apb_config extends uvm_object;
     `uvm_object_utils(apb_config)

     virtual apb_if          vif;
     uvm_active_passive_enum is_active    = UVM_ACTIVE;
     apb_role_e              role         = APB_REQUESTER;
     bit                     has_coverage = 1;

     // completer knobs (used only when role == APB_COMPLETER)
     int        min_wait_states    = 0;
     int        max_wait_states    = 0;
     int        slverr_pct         = 0;        // 0..100, random PSLVERR on mapped addresses
     bit        err_on_unmapped    = 1;
     bit        pready_idle_random = 0;
     bit        clear_mem_on_reset = 1;
     bit [7:0]  default_byte       = 8'h00;
     bit [31:0] err_rdata          = 32'hDEAD_BEEF;
     apb_completer_model model;                 // null: the completer driver creates the plain model

     function new(string name = "apb_config");
       super.new(name);
     endfunction

     virtual function string convert2string();
       return $sformatf("is_active=%s role=%s waits=%0d..%0d slverr_pct=%0d err_on_unmapped=%0b pready_idle_random=%0b",
                        is_active.name(), role.name(), min_wait_states, max_wait_states,
                        slverr_pct, err_on_unmapped, pready_idle_random);
     endfunction
   endclass
   ```
4. Create `tb/apb/apb_pkg.sv`. The commented lines are added in later steps; type them as comments now so the order is already right:
   ```systemverilog
   package apb_pkg;
     import uvm_pkg::*;
     `include "uvm_macros.svh"

     typedef enum {APB_REQUESTER, APB_COMPLETER} apb_role_e;

     `include "apb_seq_item.sv"
     `include "apb_completer_model.sv"
     `include "apb_config.sv"
     typedef uvm_sequencer #(apb_seq_item) apb_sequencer;
     // step 2.6:  `include "apb_requester_driver.sv"
     // step 2.6:  `include "apb_monitor.sv"
     // step 2.10: `include "apb_coverage.sv"
     // step 2.11: `include "apb_completer_driver.sv"
     // step 2.6:  `include "apb_agent.sv"
     // step 2.6:  `include "apb_seq_lib.sv"
   endpackage
   ```
5. Create a stub `tb/top/tb_apb_unit.sv` (replaced in step 2.7):
   ```systemverilog
   module tb_apb_unit;
     import bridge_map_pkg::*;
     import apb_pkg::*;

     clk_rst_if clk_rst ();
     apb_if     apb_vif (.PCLK(clk_rst.clk), .PRESETn(clk_rst.rst_n));

     apb_mem_completer #(.WAIT_STATES(0)) u_mem (
       .PCLK(clk_rst.clk), .PRESETn(clk_rst.rst_n),
       .PSEL(apb_vif.PSEL), .PENABLE(apb_vif.PENABLE), .PWRITE(apb_vif.PWRITE), .PADDR(apb_vif.PADDR),
       .PWDATA(apb_vif.PWDATA), .PSTRB(apb_vif.PSTRB), .PPROT(apb_vif.PPROT),
       .PREADY(apb_vif.PREADY), .PRDATA(apb_vif.PRDATA), .PSLVERR(apb_vif.PSLVERR)
     );

     initial begin
       #100ns;
       $display("stub top compiled and ran");
       $finish;
     end
   endmodule
   ```
6. Create `flist/tb_apb_unit.f` (named after the top so that `make` finds it from `TOP`; lines marked for later steps are typed now as comments, which Verilator ignores):
   ```
   +incdir+tb/apb
   +incdir+tb/apb_unit
   tb/common/bridge_map_pkg.sv
   tb/common/clk_rst_if.sv
   tb/apb/apb_if.sv
   rtl/apb_mem_completer.sv
   tb/apb/apb_pkg.sv
   // step 2.7: tb/apb_unit/apb_unit_pkg.sv
   // step 2.9: tb/sva/apb_sva.sv
   tb/top/tb_apb_unit.sv
   ```
7. ```bash
   make sim TOP=tb_apb_unit TEST=none
   ```
   From now on `FLIST` is never given: the Makefile derives it as `flist/$(TOP).f`.

**Check:** the build succeeds (UVM plus your package) and the run prints `stub top compiled and ran`.

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add apb_seq_item, apb_completer_model, apb_config, apb_pkg skeleton and unit top stub"
```

**Report:** the last 15 lines of the build output and the run output.

- [ ] 2.5 done

---

### Step 2.6: Requester driver, monitor, agent and basic sequences

**Goal:** the agent can drive transfers and observe them.

**Read:** UVM note, the sections on the driver, the monitor, analysis ports, the agent and sequences; spec section 8.2 (driver and monitor paragraphs) and section 7.1 (reset table).

**Do:**

1. Create `tb/apb/apb_requester_driver.sv`:
   ```systemverilog
   class apb_requester_driver extends uvm_driver #(apb_seq_item);
     `uvm_component_utils(apb_requester_driver)

     apb_config     cfg;     // the agent sets this before build_phase
     virtual apb_if vif;

     function new(string name, uvm_component parent);
       super.new(name, parent);
     endfunction

     function void build_phase(uvm_phase phase);
       super.build_phase(phase);
       if (cfg == null) `uvm_fatal("CFG", "apb_requester_driver: cfg is null; the agent must set it")
       vif = cfg.vif;
       if (vif == null) `uvm_fatal("CFG", "apb_requester_driver: cfg.vif is null; the top must put apb_if in the config db")
     endfunction

     task run_phase(uvm_phase phase);
       drive_idle();
       forever begin
         seq_item_port.get_next_item(req);
         wait_for_reset_release();
         req.aborted = 1'b0;
         fork
           drive_item(req);
           begin
             @(negedge vif.PRESETn);        // reset in the middle of a transfer
             req.aborted = 1'b1;
           end
         join_any
         disable fork;
         if (req.aborted) drive_idle();
         `uvm_info("APB_DRV", req.convert2string(), UVM_HIGH)
         seq_item_port.item_done();
       end
     endtask

     task drive_idle();
       vif.PSEL    <= 1'b0;
       vif.PENABLE <= 1'b0;
       vif.PWRITE  <= 1'b0;
       vif.PADDR   <= '0;
       vif.PWDATA  <= '0;
       vif.PSTRB   <= '0;
       vif.PPROT   <= '0;
     endtask

     task wait_for_reset_release();
       if (!vif.PRESETn) begin
         drive_idle();
         wait (vif.PRESETn);
         @(posedge vif.PCLK);
       end
     endtask

     task drive_item(apb_seq_item it);
       int waits = 0;
       repeat (it.idle_cycles) @(posedge vif.PCLK);   // PSEL stays low during idle cycles
       it.start_time = $time;
       // SETUP cycle
       vif.PSEL    <= 1'b1;
       vif.PENABLE <= 1'b0;
       vif.PWRITE  <= it.write;
       vif.PADDR   <= it.addr;
       vif.PWDATA  <= it.write ? it.wdata : 32'h0;
       vif.PSTRB   <= it.write ? it.strb  : 4'b0000;
       vif.PPROT   <= it.prot;
       @(posedge vif.PCLK);
       // ACCESS cycle(s)
       vif.PENABLE <= 1'b1;
       @(posedge vif.PCLK);
       while (!vif.PREADY) begin
         waits++;
         @(posedge vif.PCLK);
       end
       // the edge that just passed was the completing edge
       it.rdata       = vif.PRDATA;
       it.slverr      = vif.PSLVERR;
       it.wait_states = waits;
       it.end_time    = $time;
       vif.PSEL    <= 1'b0;
       vif.PENABLE <= 1'b0;
     endtask
   endclass
   ```
2. Create `tb/apb/apb_monitor.sv`:
   ```systemverilog
   class apb_monitor extends uvm_monitor;
     `uvm_component_utils(apb_monitor)

     apb_config     cfg;
     virtual apb_if vif;
     uvm_analysis_port #(apb_seq_item) ap;

     function new(string name, uvm_component parent);
       super.new(name, parent);
       ap = new("ap", this);
     endfunction

     function void build_phase(uvm_phase phase);
       super.build_phase(phase);
       if (cfg == null) `uvm_fatal("CFG", "apb_monitor: cfg is null; the agent must set it")
       vif = cfg.vif;
       if (vif == null) `uvm_fatal("CFG", "apb_monitor: cfg.vif is null")
     endfunction

     task run_phase(uvm_phase phase);
       apb_seq_item tr;
       int idle = 0;
       forever begin
         @(posedge vif.PCLK);
         if (!vif.PRESETn) begin
           idle = 0;
           continue;
         end
         if (vif.PSEL && !vif.PENABLE) begin          // a SETUP cycle was on the bus
           tr = apb_seq_item::type_id::create("tr");  // a new object for every transfer
           tr.addr        = vif.PADDR;
           tr.write       = vif.PWRITE;
           tr.wdata       = vif.PWDATA;
           tr.strb        = vif.PSTRB;
           tr.prot        = vif.PPROT;
           tr.idle_before = idle;
           tr.start_time  = $time;
           tr.wait_states = 0;
           idle = 0;
           collect_access(tr);
         end else if (!vif.PSEL) begin
           idle++;
         end
       end
     endtask

     // Called right after the SETUP edge. Returns after the completing edge, or when reset drops the transfer.
     task collect_access(apb_seq_item tr);
       forever begin
         @(posedge vif.PCLK);
         if (!vif.PRESETn) return;                    // partial transfer: publish nothing
         if (!(vif.PSEL && vif.PENABLE)) begin
           `uvm_warning("APB_MON", "transfer left ACCESS without PREADY; the APB checker reports the violation")
           return;
         end
         if (vif.PREADY) begin
           tr.rdata    = vif.PRDATA;
           tr.slverr   = vif.PSLVERR;
           tr.end_time = $time;
           `uvm_info("APB_MON", tr.convert2string(), UVM_HIGH)
           ap.write(tr);
           return;
         end
         tr.wait_states++;
       end
     endtask
   endclass
   ```
3. Create `tb/apb/apb_agent.sv` (requester role only for now; the completer and coverage lines are added in steps 2.10 and 2.11):
   ```systemverilog
   class apb_agent extends uvm_agent;
     `uvm_component_utils(apb_agent)

     apb_config           cfg;          // the environment sets this before build_phase
     apb_monitor          monitor;
     apb_sequencer        sequencer;    // requester role only
     apb_requester_driver req_driver;   // requester role only

     function new(string name, uvm_component parent);
       super.new(name, parent);
     endfunction

     function void build_phase(uvm_phase phase);
       super.build_phase(phase);
       if (cfg == null) `uvm_fatal("CFG", {get_full_name(), ": cfg is null; the environment must set agent.cfg before build"})
       is_active = cfg.is_active;   // keep uvm_agent's own flag (get_is_active) in step with the config object
       `uvm_info("APB_AGENT", {"config: ", cfg.convert2string()}, UVM_LOW)
       monitor = apb_monitor::type_id::create("monitor", this);
       monitor.cfg = cfg;
       if (cfg.is_active == UVM_ACTIVE) begin
         if (cfg.role == APB_REQUESTER) begin
           sequencer  = apb_sequencer::type_id::create("sequencer", this);
           req_driver = apb_requester_driver::type_id::create("req_driver", this);
           req_driver.cfg = cfg;
         end else begin
           `uvm_fatal("CFG", "completer role arrives in step 2.11")
         end
       end
     endfunction

     function void connect_phase(uvm_phase phase);
       super.connect_phase(phase);
       if (req_driver != null) req_driver.seq_item_port.connect(sequencer.seq_item_export);
     endfunction
   endclass
   ```
4. Create `tb/apb/apb_seq_lib.sv`:
   ```systemverilog
   class apb_base_seq extends uvm_sequence #(apb_seq_item);
     `uvm_object_utils(apb_base_seq)

     function new(string name = "apb_base_seq");
       super.new(name);
     endfunction

     // Send one transfer and hand back the item, now holding rdata, slverr and wait_states.
     task do_transfer(input bit is_write, input bit [31:0] a, input bit [31:0] d, input bit [3:0] s,
                      output apb_seq_item result);
       apb_seq_item it = apb_seq_item::type_id::create("it");
       start_item(it);
       if (!it.randomize() with { idle_cycles == 0; }) `uvm_fatal("RAND", "apb_seq_item randomize failed")
       it.write = is_write;
       it.addr  = a;
       it.wdata = is_write ? d : 32'h0;
       it.strb  = is_write ? s : 4'b0000;
       finish_item(it);
       result = it;
     endtask
   endclass

   class apb_write_seq extends apb_base_seq;
     `uvm_object_utils(apb_write_seq)
     bit [31:0]   addr;
     bit [31:0]   data;
     bit [3:0]    strb = 4'b1111;
     apb_seq_item result;

     function new(string name = "apb_write_seq");
       super.new(name);
     endfunction

     task body();
       do_transfer(1'b1, addr, data, strb, result);
     endtask
   endclass

   class apb_read_seq extends apb_base_seq;
     `uvm_object_utils(apb_read_seq)
     bit [31:0]   addr;
     bit [31:0]   data;      // filled by body
     bit          slverr;    // filled by body
     apb_seq_item result;

     function new(string name = "apb_read_seq");
       super.new(name);
     endfunction

     task body();
       do_transfer(1'b0, addr, 32'h0, 4'b0000, result);
       data   = result.rdata;
       slverr = result.slverr;
     endtask
   endclass
   ```
5. In `tb/apb/apb_pkg.sv` uncomment (remove `// step 2.6: `) the four lines for `apb_requester_driver.sv`, `apb_monitor.sv`, `apb_agent.sv` and `apb_seq_lib.sv`, keeping the order shown there.
6. ```bash
   make compile TOP=tb_apb_unit
   ```

**Check:** the build succeeds. Read any `%Warning` that names one of your files and decide whether it is a mistake (an unused variable in a class is not).

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add APB requester driver, monitor, agent and basic sequences"
```

**Report:** the last 15 lines of the build output; the answers: at which edge does the driver sample `PREADY`, and at which edge does the monitor publish the item?

- [ ] 2.6 done

---

### Step 2.7: Environment, base test, smoke test, real top: the first passing UVM test

**Goal:** `=== TEST PASSED ===`.

**Read:** UVM note, the sections on the environment, the test, objections, phases, reporting and the banner; spec section 8.9.

**Do:**

1. Create `tb/apb_unit/apb_unit_env.sv`:
   ```systemverilog
   class apb_unit_env extends uvm_env;
     `uvm_component_utils(apb_unit_env)

     apb_config req_cfg;     // the test sets this before build_phase
     apb_config cmp_cfg;     // optional second agent in completer role (step 2.11); null = none
     apb_agent  req_agent;
     apb_agent  cmp_agent;

     function new(string name, uvm_component parent);
       super.new(name, parent);
     endfunction

     function void build_phase(uvm_phase phase);
       super.build_phase(phase);
       if (req_cfg == null) `uvm_fatal("CFG", "apb_unit_env: req_cfg is null; the test must set it")
       req_agent = apb_agent::type_id::create("req_agent", this);
       req_agent.cfg = req_cfg;
       if (cmp_cfg != null) begin
         cmp_agent = apb_agent::type_id::create("cmp_agent", this);
         cmp_agent.cfg = cmp_cfg;
       end
     endfunction
   endclass
   ```
2. Create `tb/apb_unit/apb_unit_base_test.sv`:
   ```systemverilog
   class apb_unit_base_test extends uvm_test;
     `uvm_component_utils(apb_unit_base_test)

     apb_unit_env       env;
     apb_config         req_cfg;
     apb_config         cmp_cfg;
     virtual clk_rst_if clk_rst_vif;

     // knobs, overridable from the command line
     bit use_uvm_completer  = 0;   // set by the top when built with +define+USE_UVM_COMPLETER
     int n_items            = 50;
     int min_wait           = 0;
     int max_wait           = 0;
     int slverr_pct         = 0;
     int pready_idle_random = 0;

     function new(string name, uvm_component parent);
       super.new(name, parent);
     endfunction

     function void build_phase(uvm_phase phase);
       super.build_phase(phase);
       if (!uvm_config_db#(virtual clk_rst_if)::get(this, "", "clk_rst_vif", clk_rst_vif))
         `uvm_fatal("CFG", "clk_rst_vif not found; the top must set it")
       void'(uvm_config_db#(bit)::get(this, "", "use_uvm_completer", use_uvm_completer));
       void'($value$plusargs("n_items=%d", n_items));
       void'($value$plusargs("min_wait=%d", min_wait));
       void'($value$plusargs("max_wait=%d", max_wait));
       void'($value$plusargs("slverr_pct=%d", slverr_pct));
       void'($value$plusargs("pready_idle_random=%d", pready_idle_random));

       req_cfg = apb_config::type_id::create("req_cfg");
       if (!uvm_config_db#(virtual apb_if)::get(this, "", "apb_vif", req_cfg.vif))
         `uvm_fatal("CFG", "apb_vif not found; the top must set it")
       req_cfg.is_active = UVM_ACTIVE;
       req_cfg.role      = APB_REQUESTER;

       env = apb_unit_env::type_id::create("env", this);
       env.req_cfg = req_cfg;

       if (use_uvm_completer) begin
         cmp_cfg = apb_config::type_id::create("cmp_cfg");
         cmp_cfg.vif                = req_cfg.vif;
         cmp_cfg.is_active          = UVM_ACTIVE;
         cmp_cfg.role               = APB_COMPLETER;
         cmp_cfg.has_coverage       = 0;            // one coverage collector per bus is enough
         cmp_cfg.min_wait_states    = min_wait;
         cmp_cfg.max_wait_states    = max_wait;
         cmp_cfg.slverr_pct         = slverr_pct;
         cmp_cfg.pready_idle_random = pready_idle_random[0];
         env.cmp_cfg = cmp_cfg;
       end
     endfunction

     // UVM reads none of these under UVM_NO_DPI, so the test applies them itself.
     function void start_of_simulation_phase(uvm_phase phase);
       string verb;
       int    timeout_ns = 1_000_000;   // 1 ms = 100,000 clock cycles
       uvm_report_server svr = uvm_report_server::get_server();
       super.start_of_simulation_phase(phase);
       if ($value$plusargs("UVM_VERBOSITY=%s", verb)) begin
         case (verb)
           "UVM_NONE":   uvm_root::get().set_report_verbosity_level_hier(UVM_NONE);
           "UVM_LOW":    uvm_root::get().set_report_verbosity_level_hier(UVM_LOW);
           "UVM_MEDIUM": uvm_root::get().set_report_verbosity_level_hier(UVM_MEDIUM);
           "UVM_HIGH":   uvm_root::get().set_report_verbosity_level_hier(UVM_HIGH);
           "UVM_FULL":   uvm_root::get().set_report_verbosity_level_hier(UVM_FULL);
           "UVM_DEBUG":  uvm_root::get().set_report_verbosity_level_hier(UVM_DEBUG);
           default:      `uvm_warning("VERB", {"unknown +UVM_VERBOSITY=", verb})
         endcase
       end
       void'($value$plusargs("timeout_ns=%d", timeout_ns));
       uvm_root::get().set_timeout(timeout_ns * 1ns, 0);
       svr.set_max_quit_count(10);
     endfunction

     function void end_of_elaboration_phase(uvm_phase phase);
       super.end_of_elaboration_phase(phase);
       uvm_root::get().print_topology();
     endfunction

     task run_phase(uvm_phase phase);
       phase.raise_objection(this, "test running");
       clk_rst_vif.apply_reset(5);
       clk_rst_vif.wait_cycles(1);      // one idle edge before traffic (the run contract of spec 8.9)
       main_seq();
       phase.get_objection().set_drain_time(this, 200ns);
       phase.drop_objection(this, "test done");
     endtask

     virtual task main_seq();
       `uvm_info("TEST", "base test has no traffic", UVM_LOW)
     endtask

     function void report_phase(uvm_phase phase);
       uvm_report_server svr = uvm_report_server::get_server();
       super.report_phase(phase);
       if (svr.get_severity_count(UVM_ERROR) == 0 && svr.get_severity_count(UVM_FATAL) == 0)
         $display("=== TEST PASSED ===");
       else
         $display("=== TEST FAILED ===");
     endfunction
   endclass
   ```
3. Create `tb/apb_unit/apb_smoke_test.sv` (valid only with the RTL memory as the completer):
   ```systemverilog
   class apb_smoke_test extends apb_unit_base_test;
     `uvm_component_utils(apb_smoke_test)

     function new(string name, uvm_component parent);
       super.new(name, parent);
     endfunction

     virtual task main_seq();
       apb_write_seq wr = apb_write_seq::type_id::create("wr");
       apb_read_seq  rd = apb_read_seq::type_id::create("rd");

       wr.addr = APB_BASE + MEM_LO;              // first memory word, 0x4000_0400
       wr.data = 32'hCAFE_F00D;
       wr.start(env.req_agent.sequencer);

       rd.addr = wr.addr;
       rd.start(env.req_agent.sequencer);
       if (rd.slverr)
         `uvm_error("SMOKE", "read of a memory word returned PSLVERR")
       else if (rd.data != wr.data)
         `uvm_error("SMOKE", $sformatf("read 0x%08h, expected 0x%08h", rd.data, wr.data))
       else
         `uvm_info("SMOKE", $sformatf("read back 0x%08h as expected", rd.data), UVM_LOW)

       rd.addr = APB_BASE + HOLE_LO;             // a hole must answer with PSLVERR
       rd.start(env.req_agent.sequencer);
       if (!rd.slverr) `uvm_error("SMOKE", "hole address did not return PSLVERR")
     endtask
   endclass
   ```
4. Create `tb/apb_unit/apb_unit_pkg.sv`:
   ```systemverilog
   package apb_unit_pkg;
     import uvm_pkg::*;
     `include "uvm_macros.svh"
     import bridge_map_pkg::*;
     import apb_pkg::*;

     `include "apb_unit_env.sv"
     `include "apb_unit_base_test.sv"
     `include "apb_smoke_test.sv"
     // step 2.8:  `include "apb_rand_test.sv"
     // step 2.11: `include "apb_agent_pair_test.sv"
   endpackage
   ```
5. Replace the whole of `tb/top/tb_apb_unit.sv` with the real top:
   ```systemverilog
   module tb_apb_unit;
     import uvm_pkg::*;
     `include "uvm_macros.svh"
     import bridge_map_pkg::*;
     import apb_unit_pkg::*;      // compiles the tests so the factory knows them

   `ifndef APB_MEM_WS
     `define APB_MEM_WS 0
   `endif

     clk_rst_if clk_rst ();
     apb_if     apb_vif (.PCLK(clk_rst.clk), .PRESETn(clk_rst.rst_n));

   `ifndef USE_UVM_COMPLETER
     apb_mem_completer #(.WAIT_STATES(`APB_MEM_WS)) u_mem (
       .PCLK(clk_rst.clk), .PRESETn(clk_rst.rst_n),
       .PSEL(apb_vif.PSEL), .PENABLE(apb_vif.PENABLE), .PWRITE(apb_vif.PWRITE), .PADDR(apb_vif.PADDR),
       .PWDATA(apb_vif.PWDATA), .PSTRB(apb_vif.PSTRB), .PPROT(apb_vif.PPROT),
       .PREADY(apb_vif.PREADY), .PRDATA(apb_vif.PRDATA), .PSLVERR(apb_vif.PSLVERR)
     );
   `endif

     // step 2.9: apb_sva instance goes here

     initial begin
       uvm_config_db#(virtual clk_rst_if)::set(null, "uvm_test_top", "clk_rst_vif", clk_rst);
       uvm_config_db#(virtual apb_if)::set(null, "uvm_test_top", "apb_vif", apb_vif);
   `ifdef USE_UVM_COMPLETER
       uvm_config_db#(bit)::set(null, "uvm_test_top", "use_uvm_completer", 1'b1);
   `endif
       run_test();
     end

     initial begin
       if ($test$plusargs("WAVES")) begin
         $dumpfile("waves.fst");
         $dumpvars;
       end
     end
   endmodule
   ```
6. In `flist/tb_apb_unit.f` uncomment the `tb/apb_unit/apb_unit_pkg.sv` line (it must stay before the top and after `apb_pkg.sv`).
7. ```bash
   make sim TOP=tb_apb_unit TEST=apb_smoke_test
   ```
8. When it passes, run it again with waves and look at the three transfers:
   ```bash
   make sim TOP=tb_apb_unit TEST=apb_smoke_test WAVES=1
   ```
   ```bash
   make waves TOP=tb_apb_unit TEST=apb_smoke_test
   ```

**Check:** the log contains the topology table (after `UVM testbench topology:`), whose `Name` column lists leaf names indented by level: `uvm_test_top`, under it `env`, under it `req_agent`, and under that `monitor`, `req_driver` and `sequencer` (the dotted full names appear only in message lines, never in this table), the `SMOKE` info line `read back 0xcafef00d as expected`, the summary with `UVM_ERROR :    0`, and the line `=== TEST PASSED ===`. The run folder `sim/runs/tb_apb_unit/apb_smoke_test/seed_1/` holds `sim.log` and, after item 8, `waves.fst`.

If it fails: the debugging protocol in `ROADMAP.md` section 6 applies. The usual first-time mistakes are a `uvm_config_db` name typo (fatal at build), a missing `+incdir+` (file not found at compile), and a wrong include order in a package (unknown type at compile).

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add APB unit environment, base test, smoke test and real top; first passing UVM test"
```

**Report:** the complete `sim.log` of the passing run.

- [ ] 2.7 done

---

### Step 2.8: Random sequence and random test

**Goal:** many random transfers with a read-after-write check inside the sequence, on zero and on three wait states, on several seeds.

**Read:** UVM note, the section on sequences (randomization, `start_item`/`finish_item`); SV note section 8 (associative arrays).

**Do:**

1. Append to `tb/apb/apb_seq_lib.sv`:
   ```systemverilog
   // Random transfers in an address range, with an optional alternate range (for example holes),
   // and a read-after-write check against a local expected-memory model.
   class apb_rand_seq extends apb_base_seq;
     `uvm_object_utils(apb_rand_seq)

     int        n_items        = 50;
     bit [31:0] addr_lo        = 32'h0000_0000;   // main range, inclusive
     bit [31:0] addr_hi        = 32'h0000_0FFF;
     bit [31:0] alt_lo         = 32'h0000_0000;   // alternate range, used for pct_alt percent of the transfers
     bit [31:0] alt_hi         = 32'h0000_0000;
     int        pct_alt        = 0;
     bit        expect_alt_err = 0;               // 1: every alternate-range transfer must return PSLVERR
     bit        check_rdata    = 1;
     int        n_errors       = 0;

     bit [31:0] expected [bit [31:0]];            // word address -> last data written with OKAY

     function new(string name = "apb_rand_seq");
       super.new(name);
     endfunction

     function bit [31:0] pick_addr(output bit is_alt);
       bit [31:0] a;
       is_alt = ($urandom_range(99, 0) < pct_alt);
       a = is_alt ? $urandom_range(alt_hi, alt_lo) : $urandom_range(addr_hi, addr_lo);
       a[1:0] = 2'b00;
       return a;
     endfunction

     task body();
       apb_seq_item it;
       bit is_alt;
       for (int i = 0; i < n_items; i++) begin
         it = apb_seq_item::type_id::create($sformatf("it%0d", i));
         start_item(it);
         if (!it.randomize()) `uvm_fatal("RAND", "apb_seq_item randomize failed")
         it.addr = pick_addr(is_alt);
         if (!it.write) it.strb = 4'b0000;
         finish_item(it);
         if (it.aborted) continue;
         if (is_alt && expect_alt_err && !it.slverr) begin
           n_errors++;
           `uvm_error("APB_RAND_SEQ", $sformatf("address 0x%08h should have returned PSLVERR", it.addr))
         end
         if (check_rdata) check_item(it);
       end
       `uvm_info("APB_RAND_SEQ", $sformatf("%0d items done, %0d errors", n_items, n_errors), UVM_LOW)
     endtask

     function void check_item(apb_seq_item it);
       bit [31:0] waddr = {it.addr[31:2], 2'b00};
       bit [31:0] cur;
       if (it.slverr) return;                       // errored transfers change nothing and carry no valid data
       cur = expected.exists(waddr) ? expected[waddr] : 32'h0;
       if (it.write) begin
         for (int b = 0; b < 4; b++)
           if (it.strb[b]) cur[8*b +: 8] = it.wdata[8*b +: 8];
         expected[waddr] = cur;
       end else if (it.rdata !== cur) begin
         n_errors++;
         `uvm_error("APB_RAND_SEQ", $sformatf("read mismatch at 0x%08h: got 0x%08h expected 0x%08h", waddr, it.rdata, cur))
       end
     endfunction
   endclass
   ```
2. Create `tb/apb_unit/apb_rand_test.sv`:
   ```systemverilog
   class apb_rand_test extends apb_unit_base_test;
     `uvm_component_utils(apb_rand_test)

     function new(string name, uvm_component parent);
       super.new(name, parent);
     endfunction

     virtual task main_seq();
       apb_rand_seq seq = apb_rand_seq::type_id::create("seq");
       seq.n_items        = n_items;
       seq.addr_lo        = APB_BASE + MEM_LO;
       seq.addr_hi        = APB_BASE + MEM_HI;
       seq.alt_lo         = APB_BASE + HOLE_LO;   // ten percent of the transfers hit a hole
       seq.alt_hi         = APB_BASE + HOLE_HI;
       seq.pct_alt        = 10;
       seq.expect_alt_err = 1;                    // the RTL memory answers holes with PSLVERR
       seq.start(env.req_agent.sequencer);
     endtask
   endclass
   ```
3. Uncomment the `apb_rand_test.sv` include in `tb/apb_unit/apb_unit_pkg.sv`.
4. ```bash
   make sim TOP=tb_apb_unit TEST=apb_rand_test PLUSARGS="+n_items=200" VERB=UVM_HIGH
   ```
   ```bash
   make sim TOP=tb_apb_unit TEST=apb_rand_test SEED=2 PLUSARGS="+n_items=200" VERB=UVM_HIGH
   ```
   ```bash
   make sim TOP=tb_apb_unit TEST=apb_rand_test SEED=3 DEFINES=+define+APB_MEM_WS=3 PLUSARGS="+n_items=200" VERB=UVM_HIGH
   ```
5. Compare the first ten `APB_MON` lines of seeds 1 and 2 (`VERB=UVM_HIGH` makes the `APB_MON` lines appear in the log; the Check and the Report of this step need them; a `+UVM_VERBOSITY` inside `PLUSARGS` would be ignored, because the Makefile puts its own `+UVM_VERBOSITY=$(VERB)` first and `$value$plusargs` takes the first match): the addresses must differ between seeds.

**Check:** all three runs end with `200 items done, 0 errors` and `=== TEST PASSED ===`; the third run's monitor lines show `waits=3`; seeds 1 and 2 produce different addresses.

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add apb_rand_seq and apb_rand_test"
```

**Report:** the summary lines of the three runs and three `APB_MON` lines from the `WS=3` run.

- [ ] 2.8 done

---

### Step 2.9: The APB checker, and seeing it fail

**Goal:** the bound-style checker `apb_sva` (instantiated directly here because there is no RTL requester yet), every rule of the spec section 8.10, and proof that it fires.

**Read:** SVA note (all); spec section 8.10, the `apb_sva` table; section 7.4 for `MAX_WAIT`.

**Do:**

1. Create `tb/sva/apb_sva.sv`:
   ```systemverilog
   module apb_sva #(
     parameter int MAX_WAIT = bridge_map_pkg::MAX_APB_WAIT_STATES + 1   // testbench bound, not a protocol rule
   ) (
     input logic        PCLK,
     input logic        PRESETn,
     input logic        PSEL,
     input logic        PENABLE,
     input logic        PWRITE,
     input logic [31:0] PADDR,
     input logic [31:0] PWDATA,
     input logic [3:0]  PSTRB,
     input logic [2:0]  PPROT,
     input logic [31:0] PRDATA,
     input logic        PREADY,
     input logic        PSLVERR
   );
     import uvm_pkg::*;
     `include "uvm_macros.svh"

     initial $display("checker alive: %m");

     // Protocol rules (disabled during reset)

     a_apb_first_cycle_is_setup: assert property (@(posedge PCLK) disable iff (!PRESETn)
         $rose(PSEL) |-> !PENABLE)
       else `uvm_error("APB_SVA", $sformatf("%m a_apb_first_cycle_is_setup: PENABLE=%0b in the first PSEL cycle", $sampled(PENABLE)))

     a_apb_setup_one_cycle: assert property (@(posedge PCLK) disable iff (!PRESETn)
         (PSEL && !PENABLE) |-> ##1 (PSEL && PENABLE))
       else `uvm_error("APB_SVA", $sformatf("%m a_apb_setup_one_cycle: SETUP not followed by ACCESS (PSEL=%0b PENABLE=%0b)", $sampled(PSEL), $sampled(PENABLE)))

     a_apb_access_holds_until_ready: assert property (@(posedge PCLK) disable iff (!PRESETn)
         (PSEL && PENABLE && !PREADY) |-> ##1 (PSEL && PENABLE))
       else `uvm_error("APB_SVA", $sformatf("%m a_apb_access_holds_until_ready: left ACCESS while PREADY was low (PSEL=%0b PENABLE=%0b)", $sampled(PSEL), $sampled(PENABLE)))

     a_apb_penable_drops_after_ready: assert property (@(posedge PCLK) disable iff (!PRESETn)
         (PSEL && PENABLE && PREADY) |-> ##1 !PENABLE)
       else `uvm_error("APB_SVA", $sformatf("%m a_apb_penable_drops_after_ready: PENABLE still high after the completing edge"))

     a_apb_no_penable_without_psel: assert property (@(posedge PCLK) disable iff (!PRESETn)
         PENABLE |-> PSEL)
       else `uvm_error("APB_SVA", $sformatf("%m a_apb_no_penable_without_psel: PENABLE high while PSEL low"))

     a_apb_stable_ctrl: assert property (@(posedge PCLK) disable iff (!PRESETn)
         (PSEL && PENABLE) |-> ($stable(PADDR) && $stable(PWRITE) && $stable(PSTRB) && $stable(PPROT)))
       else `uvm_error("APB_SVA", $sformatf("%m a_apb_stable_ctrl: PADDR/PWRITE/PSTRB/PPROT changed during ACCESS (PADDR=0x%08h)", $sampled(PADDR)))

     a_apb_stable_wdata: assert property (@(posedge PCLK) disable iff (!PRESETn)
         (PSEL && PENABLE && PWRITE) |-> $stable(PWDATA))
       else `uvm_error("APB_SVA", $sformatf("%m a_apb_stable_wdata: PWDATA changed during ACCESS (PWDATA=0x%08h)", $sampled(PWDATA)))

     a_apb_pstrb_zero_on_read: assert property (@(posedge PCLK) disable iff (!PRESETn)
         (PSEL && !PWRITE) |-> (PSTRB == 4'b0000))
       else `uvm_error("APB_SVA", $sformatf("%m a_apb_pstrb_zero_on_read: PSTRB=%b on a read", $sampled(PSTRB)))

     a_apb_addr_aligned: assert property (@(posedge PCLK) disable iff (!PRESETn)
         PSEL |-> (PADDR[1:0] == 2'b00))
       else `uvm_error("APB_SVA", $sformatf("%m a_apb_addr_aligned: unaligned PADDR=0x%08h (project rule)", $sampled(PADDR)))

     a_apb_bounded_wait: assert property (@(posedge PCLK) disable iff (!PRESETn)
         $rose(PENABLE) |-> ##[0:MAX_WAIT] PREADY)
       else `uvm_error("APB_SVA", $sformatf("%m a_apb_bounded_wait: no PREADY within %0d cycles (testbench rule)", MAX_WAIT))

     // Reset rule (no disable iff: it is about reset itself)

     a_apb_idle_in_reset: assert property (@(posedge PCLK)
         !PRESETn |-> (!PSEL && !PENABLE))
       else `uvm_error("APB_SVA", $sformatf("%m a_apb_idle_in_reset: PSEL=%0b PENABLE=%0b during reset", $sampled(PSEL), $sampled(PENABLE)))

     // Covers (counted with --coverage-user)

     c_apb_write_zero_wait: cover property (@(posedge PCLK) disable iff (!PRESETn)
         (PSEL && !PENABLE && PWRITE) ##1 (PSEL && PENABLE && PREADY));
     c_apb_read_waited: cover property (@(posedge PCLK) disable iff (!PRESETn)
         (PSEL && PENABLE && !PWRITE && !PREADY) ##1 (PSEL && PENABLE && PREADY));
     c_apb_slverr: cover property (@(posedge PCLK) disable iff (!PRESETn)
         (PSEL && PENABLE && PREADY && PSLVERR));
     c_apb_back_to_back: cover property (@(posedge PCLK) disable iff (!PRESETn)
         (PSEL && PENABLE && PREADY) ##1 (PSEL && !PENABLE));
     c_apb_pready_high_in_setup: cover property (@(posedge PCLK) disable iff (!PRESETn)
         (PSEL && !PENABLE && PREADY));
   endmodule
   ```
2. In `tb/top/tb_apb_unit.sv`, replace the comment line `// step 2.9: apb_sva instance goes here` with:
   ```systemverilog
     apb_sva u_apb_sva (
       .PCLK(clk_rst.clk), .PRESETn(clk_rst.rst_n),
       .PSEL(apb_vif.PSEL), .PENABLE(apb_vif.PENABLE), .PWRITE(apb_vif.PWRITE), .PADDR(apb_vif.PADDR),
       .PWDATA(apb_vif.PWDATA), .PSTRB(apb_vif.PSTRB), .PPROT(apb_vif.PPROT),
       .PRDATA(apb_vif.PRDATA), .PREADY(apb_vif.PREADY), .PSLVERR(apb_vif.PSLVERR)
     );
   ```
3. In `flist/tb_apb_unit.f` uncomment the `tb/sva/apb_sva.sv` line.
4. ```bash
   make sim TOP=tb_apb_unit TEST=apb_smoke_test
   ```
   ```bash
   make sim TOP=tb_apb_unit TEST=apb_rand_test SEED=4 DEFINES=+define+APB_MEM_WS=2 PLUSARGS="+n_items=200"
   ```
   Both must still pass, and the log must contain `checker alive: tb_apb_unit.u_apb_sva`.
5. Now break the requester on purpose. In `tb/apb/apb_requester_driver.sv`, in `drive_item`, change the SETUP line `vif.PENABLE <= 1'b0;` to `vif.PENABLE <= 1'b1;`. Run:
   ```bash
   make sim TOP=tb_apb_unit TEST=apb_smoke_test
   ```
   Read which labels fire and why (`a_apb_first_cycle_is_setup` must be among them), and expect about ten errors in all: every ACCESS cycle now follows a completing cycle with PENABLE still high.
6. Undo the sabotage with git, which restores the committed version of that one file:
   ```bash
   git checkout -- tb/apb/apb_requester_driver.sv
   ```
   ```bash
   make sim TOP=tb_apb_unit TEST=apb_smoke_test
   ```
7. Second sabotage, to see a different rule: in the same file change `vif.PSTRB   <= it.write ? it.strb  : 4'b0000;` to `vif.PSTRB   <= 4'b1111;` (driving `it.strb` would change nothing: `c_read_strb` and `do_transfer` already force the item's `strb` to zero on reads; all ones on every transfer is the read-rule violation that `BUG_APB_PSTRB_ON_READ` injects into the RTL in Phase 8). Run the smoke test: `a_apb_pstrb_zero_on_read` fires at the SETUP and the ACCESS edge of each of the two reads, four `UVM_ERROR` lines in all, the data checks still pass because the write already uses `4'b1111`, and the banner says `=== TEST FAILED ===`. Undo with the same `git checkout` command and run once more to confirm the pass.

**Check:** after item 7 the smoke test passes again and `git status --short` shows no change to the driver; you saw `UVM_ERROR` lines carrying the id `APB_SVA` in items 5 and 7; item 7 ends with `=== TEST FAILED ===`; item 5 ends either with `=== TEST FAILED ===` or, if the tenth `APB_SVA` error arrives first, with the summary line `UVM_ERROR :   10` and no banner (the quit count set by the base test stops the run before `report_phase`).

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add apb_sva checker to the APB unit testbench"
```

**Report:** the first five `UVM_ERROR` lines from item 5, the first from item 7, and the summary of the final passing run.

- [ ] 2.9 done

---

### Step 2.10: APB functional coverage

**Goal:** the covergroup of the spec section 8.2, sampled from the monitor, reported in the log and in the coverage data file.

**Read:** toolchain note, section 11; UVM note, the section on `uvm_subscriber`; spec sections 8.2 (coverage paragraph) and 11.

**Do:**

1. Create `tb/apb/apb_coverage.sv`:
   ```systemverilog
   class apb_coverage extends uvm_subscriber #(apb_seq_item);
     `uvm_component_utils(apb_coverage)

     covergroup cg_apb with function sample(bit is_write, bit slverr, int wait_states, bit [3:0] strb,
                                            bit [11:0] offset, int idle_before);
       option.per_instance = 1;
       cp_dir:    coverpoint is_write     { bins rd = {0}; bins wr = {1}; }
       cp_err:    coverpoint slverr       { bins okay = {0}; bins slverr = {1}; }
       cp_wait:   coverpoint wait_states  { bins zero = {0}; bins one = {1}; bins few = {[2:4]}; bins many = {[5:16]}; }
       cp_strb:   coverpoint strb iff (is_write) {
                    bins b0001 = {4'b0001}; bins b0010 = {4'b0010}; bins b0100 = {4'b0100}; bins b1000 = {4'b1000};
                    bins b0011 = {4'b0011}; bins b1100 = {4'b1100}; bins b1111 = {4'b1111};
                    bins other = default; }
       cp_region: coverpoint offset {
                    bins regs = {[12'h000:12'h01B]}; bins hole = {[12'h01C:12'h3FF]};
                    bins mem  = {[12'h400:12'hBFF]}; bins rsvd = {[12'hC00:12'hFFF]}; }
       cp_gap:    coverpoint idle_before  { bins b2b = {0}; bins one = {1}; bins more = {[2:100]}; }
       x_dir_err:    cross cp_dir, cp_err;
       x_dir_wait:   cross cp_dir, cp_wait;
       x_region_err: cross cp_region, cp_err;
     endgroup

     function new(string name, uvm_component parent);
       super.new(name, parent);
       cg_apb = new();                       // only here, in the constructor
     endfunction

     virtual function void write(apb_seq_item t);
       cg_apb.sample(t.write, t.slverr, t.wait_states, t.strb, t.addr[11:0], t.idle_before);
     endfunction

     function void report_phase(uvm_phase phase);
       super.report_phase(phase);
       `uvm_info("APB_COV", $sformatf("cg_apb coverage = %.2f%%", cg_apb.get_inst_coverage()), UVM_LOW)
     endfunction
   endclass
   ```
2. In `tb/apb/apb_pkg.sv` uncomment the `apb_coverage.sv` include (it must come before `apb_agent.sv`).
3. In `tb/apb/apb_agent.sv`: add the member `apb_coverage coverage;` next to `monitor`; in `build_phase`, after `monitor.cfg = cfg;`, add
   ```systemverilog
       if (cfg.has_coverage) coverage = apb_coverage::type_id::create("coverage", this);
   ```
   and in `connect_phase` add
   ```systemverilog
       if (coverage != null) monitor.ap.connect(coverage.analysis_export);
   ```
4. ```bash
   make sim TOP=tb_apb_unit TEST=apb_rand_test COV=1 DEFINES=+define+APB_MEM_WS=2 PLUSARGS="+n_items=300"
   ```
   ```bash
   verilator_coverage --annotate-min 1 --report summary,hier sim/runs/tb_apb_unit/apb_rand_test/seed_1/coverage.dat
   ```
   (The exact path of the coverage file follows your Makefile; the toolchain note section 11 says where it is written.)

**Check:** the log has an `APB_COV` line with a percentage above 0; the `verilator_coverage` report lists `cg_apb` with its coverpoints and crosses; `cp_region.regs` and `cp_region.rsvd` are uncovered (the test never addresses them), `cp_wait.few` is covered (two wait states) and `cp_wait.many` is not. Those gaps are expected now; Phase 7 closes them.

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add APB functional coverage"
```

**Report:** the `APB_COV` line and the covergroup part of the `verilator_coverage` report.

- [ ] 2.10 done

---

### Step 2.11: Completer driver, completer role, agent-to-agent test

**Goal:** the APB agent answers transfers as a completer with random wait states and errors, using the pluggable model. Two agents on one interface, no RTL.

**Read:** spec section 8.2 (completer driver paragraph) and 7.2, 7.5; APB note (the completer's timing); UVM note, the section on reset handling in drivers.

**Do:**

1. Create `tb/apb/apb_completer_driver.sv`:
   ```systemverilog
   // Reactive completer: watches for SETUP, decides wait states and PSLVERR from the knobs,
   // answers from the model. Not a uvm_driver: it has no sequencer.
   class apb_completer_driver extends uvm_component;
     `uvm_component_utils(apb_completer_driver)

     apb_config          cfg;
     virtual apb_if      vif;
     apb_completer_model model;

     function new(string name, uvm_component parent);
       super.new(name, parent);
     endfunction

     function void build_phase(uvm_phase phase);
       super.build_phase(phase);
       if (cfg == null) `uvm_fatal("CFG", "apb_completer_driver: cfg is null; the agent must set it")
       vif = cfg.vif;
       if (vif == null) `uvm_fatal("CFG", "apb_completer_driver: cfg.vif is null")
       if (cfg.model == null) cfg.model = apb_completer_model::type_id::create("model");
       model = cfg.model;
       model.default_byte = cfg.default_byte;
     endfunction

     task run_phase(uvm_phase phase);
       drive_idle();
       forever begin
         if (!vif.PRESETn) begin
           drive_idle();
           if (cfg.clear_mem_on_reset) model.reset();
           wait (vif.PRESETn);
         end
         fork
           serve_one();
           @(negedge vif.PRESETn);          // reset in the middle of a transfer
         join_any
         disable fork;
       end
     endtask

     task drive_idle();
       vif.PREADY  <= 1'b0;
       vif.PRDATA  <= '0;
       vif.PSLVERR <= 1'b0;
     endtask

     // Wait for a SETUP cycle, then complete exactly one transfer.
     task serve_one();
       int        n_wait;
       bit        slverr;
       bit [31:0] rdata;
       bit [31:0] addr;
       // 1. wait for SETUP (PSEL high, PENABLE low) sampled at a rising edge; PREADY is a don't-care meanwhile
       do begin
         @(posedge vif.PCLK);
         if (!(vif.PSEL && !vif.PENABLE))
           vif.PREADY <= cfg.pready_idle_random ? 1'($urandom_range(1, 0)) : 1'b0;
       end while (!(vif.PSEL && !vif.PENABLE));
       addr = vif.PADDR;
       // 2. decide the response
       n_wait = $urandom_range(cfg.max_wait_states, cfg.min_wait_states);
       if (!model.is_mapped(addr) && cfg.err_on_unmapped) slverr = 1'b1;
       else if ($urandom_range(100, 1) <= cfg.slverr_pct)  slverr = 1'b1;
       else                                                 slverr = 1'b0;
       rdata = slverr ? cfg.err_rdata : (vif.PWRITE ? 32'h0 : model.read(addr));
       // 3. wait states: PREADY low for the first n_wait ACCESS cycles
       repeat (n_wait) begin
         vif.PREADY <= 1'b0;
         @(posedge vif.PCLK);
       end
       // 4. completing cycle
       vif.PREADY  <= 1'b1;
       vif.PRDATA  <= rdata;
       vif.PSLVERR <= slverr;
       @(posedge vif.PCLK);                                   // the completing edge
       if (vif.PWRITE && !slverr) model.write(addr, vif.PWDATA, vif.PSTRB);
       `uvm_info("APB_CMP", $sformatf("%s addr=0x%08h waits=%0d slverr=%0b", vif.PWRITE ? "WR" : "RD", addr, n_wait, slverr), UVM_HIGH)
       drive_idle();
     endtask
   endclass
   ```
2. In `tb/apb/apb_pkg.sv` uncomment the `apb_completer_driver.sv` include (before `apb_agent.sv`).
3. In `tb/apb/apb_agent.sv`: add the member `apb_completer_driver cmp_driver;   // completer role only`, and replace the `uvm_fatal("CFG", "completer role arrives in step 2.11")` line with
   ```systemverilog
           cmp_driver = apb_completer_driver::type_id::create("cmp_driver", this);
           cmp_driver.cfg = cfg;
   ```
4. Create `tb/apb_unit/apb_agent_pair_test.sv`:
   ```systemverilog
   // Requester agent talking to completer agent on one apb_if; no RTL in the loop.
   // Needs a build with DEFINES=+define+USE_UVM_COMPLETER (the top then omits apb_mem_completer).
   class apb_agent_pair_test extends apb_unit_base_test;
     `uvm_component_utils(apb_agent_pair_test)

     function new(string name, uvm_component parent);
       super.new(name, parent);
     endfunction

     virtual task main_seq();
       apb_rand_seq seq = apb_rand_seq::type_id::create("seq");
       if (!use_uvm_completer)
         `uvm_fatal("TEST", "apb_agent_pair_test needs a build with DEFINES=+define+USE_UVM_COMPLETER")
       seq.n_items        = n_items;
       seq.addr_lo        = APB_BASE + MEM_LO;
       seq.addr_hi        = APB_BASE + MEM_HI;
       seq.alt_lo         = APB_BASE + HOLE_LO;
       seq.alt_hi         = APB_BASE + HOLE_HI;
       seq.pct_alt        = 10;
       seq.expect_alt_err = 0;                   // the plain model maps every address
       seq.start(env.req_agent.sequencer);
     endtask
   endclass
   ```
5. Uncomment the `apb_agent_pair_test.sv` include in `tb/apb_unit/apb_unit_pkg.sv`.
6. Runs (the first still uses the RTL memory, to prove nothing broke):
   ```bash
   make sim TOP=tb_apb_unit TEST=apb_rand_test PLUSARGS="+n_items=100"
   ```
   ```bash
   make sim TOP=tb_apb_unit TEST=apb_agent_pair_test DEFINES=+define+USE_UVM_COMPLETER PLUSARGS="+n_items=200"
   ```
   ```bash
   make sim TOP=tb_apb_unit TEST=apb_agent_pair_test SEED=2 DEFINES=+define+USE_UVM_COMPLETER PLUSARGS="+n_items=200 +max_wait=8 +pready_idle_random=1"
   ```
   ```bash
   make sim TOP=tb_apb_unit TEST=apb_agent_pair_test SEED=3 DEFINES=+define+USE_UVM_COMPLETER PLUSARGS="+n_items=200 +max_wait=8 +pready_idle_random=1 +slverr_pct=20"
   ```
7. Run the third command again with `COV=1` and look at the `verilator_coverage` report: `cp_wait.many` and `c_apb_pready_high_in_setup` must now be covered, and with the fourth command `cp_err.slverr` and `c_apb_slverr`.

**Check:** all four runs print `=== TEST PASSED ===` with `0 errors` from the sequence; the topology table of the pair runs shows `cmp_agent` with `cmp_driver` and `monitor` under it and no `sequencer` or `coverage` under it; the checker never fires with `+pready_idle_random=1` (the rule says PREADY is a don't-care while PENABLE is low; if a rule fires, the rule is wrong, not the completer; report it).

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add APB completer driver with pluggable model and agent-to-agent test"
```

**Report:** the summary lines of the four runs, three `APB_CMP` lines from the `slverr_pct=20` run (run it with `VERB=UVM_HIGH` added to the make command), and the coverage report of item 7.

- [ ] 2.11 done

---

### Step 2.12: Documents, pull request, tag v0.1.0

**Goal:** the memory map is documented in the repository, the phase is merged, the first tag exists.

**Read:** git note, sections on pull requests, tags and the changelog.

**Do:**

1. Create `docs/memory_map.md`: copy the `bridge_map_pkg` listing and the region table of the spec section 4 (one sentence on each of the four functions `in_window`, `is_reg`, `is_mem`, `is_mapped`) and the register table of section 5 with its six rules, with one introductory sentence each. This is the first document an interviewer reads.
2. Add to `CHANGELOG.md` under `## [Unreleased]` a `### Added` list (keep the heading `## [Unreleased]`; Phase 9 step 9.2 splits the file into one `## [0.N.0] - date` section per tag, so the git note's rename-at-each-tag rule is applied there, once, for every phase): APB interface and agent (requester and completer roles, pluggable model), `apb_mem_completer`, `apb_sva`, APB coverage, unit testbench with three tests.
3. Tick every box of this file, then:
   ```bash
   git add -A
   ```
   ```bash
   git commit -m "Document the memory map, update the changelog, tick Phase 2"
   ```
   ```bash
   git push -u origin feat/phase2-apb-vip
   ```
   ```bash
   gh pr create --fill
   ```
   ```bash
   gh pr view --web
   ```
   Read the diff once. Then:
   ```bash
   gh pr merge --merge --delete-branch
   ```
   ```bash
   git switch main
   ```
   ```bash
   git pull
   ```
4. Tag and release:
   ```bash
   git tag -a v0.1.0 -m "APB VIP: requester and completer agents, RTL memory, checker, coverage"
   ```
   ```bash
   git push origin v0.1.0
   ```
   ```bash
   gh release create v0.1.0 --generate-notes --title "v0.1.0 APB VIP"
   ```

**Check:** `git tag` lists `v0.1.0`; the GitHub page shows the release; `gh pr list` is empty.

**Report:** the release URL and one paragraph in your own words: what the APB agent can do now, and what the bridge testbench of Phase 3 will reuse from it.

- [ ] 2.12 done
