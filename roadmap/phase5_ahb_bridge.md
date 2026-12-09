# Phase 5: AHB-Lite VIP and bridge

Result when done: the AHB-Lite Manager agent (`ahb_agent` with its driver in non-pipelined and then in pipelined mode, monitor, coverage `cg_ahb` and sequences), the second bridge `ahb_to_apb_bridge` built on the shared `apb_requester` of Phase 3, the converter `ahb_to_bus_txn` and the adapter `ahb_reg_adapter` plugged into the same `bridge_env`, the top `tb_ahb_bridge`, every Phase 3 and Phase 4 test passing on it with several seeds, the new `ahb_pipeline_test`, the AHB checker `ahb_sva` bound into the bridge and seen failing on three deliberate mistakes; tag `v0.4.0`.

Estimate: three weeks.

Naming reminder: the spec (`docs/architecture.md`) section 3 fixes every name below. The APB agent of Phase 2, the AXI4-Lite agent of Phase 3, `rtl/apb_requester.sv` and the register model files of Phase 4 are reused exactly as they are: nothing under `tb/apb/`, `tb/axi4l/`, `rtl/apb_requester.sv`, `tb/env/bridge_reg_block.sv`, `tb/env/bridge_reg_predictor.sv` or the two Phase 4 adapters changes. The shared files that do change are edited line by line in steps 5.8, 5.10 and 5.11, each edit quoting the existing line: `bridge_env_config.sv`, `bridge_env.sv`, `bridge_env_pkg.sv`, `bridge_base_test.sv`, `bridge_test_pkg.sv`, five Phase 3 tests and `flist/tb_axi4l_bridge.f` (three AHB lines added in step 5.8).

Two words you will read in every step, from the AHB note. An address phase is **accepted** at a rising edge where `HREADY` is high; from that edge on the transfer is in its data phase. A data phase is **completed** at the next rising edge where `HREADY` is high; that same edge accepts the next address phase. Everything the driver, the monitor, the bridge and the checker do hangs on those two edges.

---

### Step 5.1: Branch and read

**Goal:** start the phase branch; have the AHB-Lite pipeline, the capture rule and the two-cycle ERROR response in your head before typing anything.

**Read:** AHB note, all of it, with the signal table beside you; spec sections 6.3, 6.5, 8.5 and 8.10, the `cg_ahb` row of section 11 and the `BUG_AHB_*` rows of section 12.

**Do:**

1. ```bash
   git switch main
   ```
   ```bash
   git pull
   ```
   ```bash
   git switch -c feat/phase5-ahb-bridge
   ```
2. Draw on paper, from the AHB note (the signal table) and the spec section 9 (the paragraph on the tops), which component drives which `ahb_if` signal in `tb_ahb_bridge`: the Manager driver, the bridge, the two `assign` lines of the top, the monitor (drives nothing), the checker (drives nothing). Twelve signals, each with exactly one driver.
3. The paper exercise. Three back-to-back transfers against an ideal Subordinate: a word write to A, a word read from B, a halfword write to C. The Subordinate inserts exactly one wait state, in B's data phase, and none elsewhere. Fill in the table; one row is one clock cycle, the values are what is on the wires during that cycle, and the last column says what happens at the rising edge that ends the cycle. T0 is done:

   | Cycle | `HTRANS` | `HADDR` | `HWRITE` | `HWDATA` | `HRDATA` | `HREADY` | At the edge that ends this cycle |
   |-------|----------|---------|----------|----------|----------|----------|----------------------------------|
   | T0 | NONSEQ | A | 1 | - | - | 1 | A accepted |
   | T1 | | | | | | | |
   | T2 | | | | | | | |
   | T3 | | | | | | | |
   | T4 | | | | | | | |
   | T5 | IDLE | - | - | - | - | 1 | nothing |

4. Answer in writing, two sentences each: why does the bridge qualify its capture with the `HREADY` input and not with its own `HREADYOUT`, although the top wires the two together; what are the values of `HRESP` and `HREADYOUT` in the two cycles of an ERROR response; which `PSTRB` does a halfword write to an address with `HADDR[1:0] = 10` produce, and which `PADDR`?

**Check:** `git branch --show-current` prints `feat/phase5-ahb-bridge`. Your drawing has the driver on seven signals (`HADDR`, `HTRANS`, `HWRITE`, `HSIZE`, `HBURST`, `HPROT`, `HWDATA`), the bridge on three (`HRDATA`, `HREADYOUT`, `HRESP`) and the top's two `assign` lines on `HSEL` and `HREADY`. Your table reads: T1 `NONSEQ B 0 DataA - 1`, A completes and DataA is taken, B accepted; T2 `NONSEQ C 1 - any 0`, the wait state: B's data phase is extended and C's address phase is held; T3 `NONSEQ C 1 - DataB 1`, the Manager samples DataB, B completes, C accepted; T4 `IDLE - - DataC - 1`, C completes. Your answers say: the state of the whole bus is `HREADY`, and in a system with a second Subordinate `HSEL` can be high while `HREADY` is low (IHI 0033C 4.2), so the same RTL must work there; first cycle `HRESP = 1, HREADYOUT = 0`, second cycle `HRESP = 1, HREADYOUT = 1`; `PSTRB = 4'b1100` and `PADDR` with its low two bits cleared.

**Report:** the drawing as a list ("HADDR: Manager driver", and so on), the filled table and the three answers.

- [ ] 5.1 done

---

### Step 5.2: The AHB-Lite interface

**Goal:** the one file both the agent and the top include for the AHB side.

**Read:** spec section 8.1; AHB note, the signal table and the section on `HREADY` versus `HREADYOUT`.

**Do:**

1. ```bash
   mkdir -p tb/ahb
   ```
   Create `tb/ahb/ahb_if.sv`. The signal names are Arm's, in uppercase, because the bind of step 5.9 and the bridge's port list use the same spelling. `HMASTLOCK` is not here: the spec's signal list leaves it out, and the bridge has no port for it:
   ```systemverilog
   interface ahb_if (input logic HCLK, input logic HRESETn);
     // address phase: the Manager drives these; HSEL comes from the top's address decoder
     logic        HSEL;
     logic [31:0] HADDR;
     logic [1:0]  HTRANS;
     logic        HWRITE;
     logic [2:0]  HSIZE;
     logic [2:0]  HBURST;
     logic [3:0]  HPROT;
     // data phase
     logic        HREADY;      // the system-wide ready; the top wires it to HREADYOUT
     logic [31:0] HWDATA;      // Manager
     logic [31:0] HRDATA;      // Subordinate
     logic        HREADYOUT;   // Subordinate
     logic        HRESP;       // Subordinate: 0 OKAY, 1 ERROR
   endinterface
   ```
2. Lint it on its own:
   ```bash
   verilator --lint-only -Wall -Wno-fatal --timescale 1ns/1ps tb/ahb/ahb_if.sv
   ```
   Warnings about unused or undriven signals are expected for an interface linted alone. `-Wno-fatal` keeps them from turning into the closing `%Error: Exiting due to N warning(s)` line. If Verilator instead complains that there is no top module, that is fine for an interface linted alone; the interface is compiled for real in the next step. Any other `%Error` line that points into the file is a typo.

**Check:** the file has twelve `logic` declarations plus the two ports; the lint prints no `%Error` line that points into the file (a possible no-top-module complaint is fine).

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add ahb_if"
```

**Report:** the lint output.

- [ ] 5.2 done

---

### Step 5.3: Sequence item, config object, package skeleton, stub top and file list

**Goal:** the data classes of the AHB agent compile inside `ahb_pkg`, and a stub top plus the real file list let you compile the whole AHB testbench after every step from now on.

**Read:** spec section 8.5 (item and config paragraphs) and 7.3; AHB note, the sections on sizes, lanes and alignment and on the sequence item.

**Do:**

1. Create `tb/ahb/ahb_seq_item.sv`. The constraints use only `inside` and `->`, as spec section 13 allows; the alignment ones say what IHI 0033C 3.6 says: a halfword lives at an even address, a word at a multiple of four:
   ```systemverilog
   class ahb_seq_item extends uvm_sequence_item;
     `uvm_object_utils(ahb_seq_item)

     // request fields, randomized by sequences
     rand bit [31:0]   addr;
     rand bit          write;
     rand bit [2:0]    size;           // HSIZE: 0 byte, 1 halfword, 2 word (a logarithm, not a byte count)
     rand bit [31:0]   wdata;          // the whole bus word; the lanes HSIZE and addr[1:0] select carry the data
     rand bit [3:0]    prot;
     rand int unsigned idle_cycles;    // IDLE address phases the driver puts in front of the transfer

     // response and observation fields, filled by the driver or the monitor
     bit [31:0] rdata;
     bit        resp;                  // 0 OKAY, 1 ERROR
     int        wait_states;           // HREADY-low edges inside the data phase
     int        idle_before;           // monitor: accepting edges with nothing accepted since the last completion
     bit        aborted;
     time       start_time;
     time       end_time;

     constraint c_size         { size inside {0, 1, 2}; }
     constraint c_half_aligned { size == 1 -> addr[0] == 1'b0; }
     constraint c_word_aligned { size == 2 -> addr[1:0] == 2'b00; }
     constraint c_idle         { idle_cycles inside {[0:2]}; }
     constraint c_prot         { prot == 4'b0011; }     // data access, privileged, not bufferable, not cacheable

     function new(string name = "ahb_seq_item");
       super.new(name);
     endfunction

     virtual function void do_copy(uvm_object rhs);
       ahb_seq_item t;
       if (!$cast(t, rhs)) `uvm_fatal("CAST", "do_copy: rhs is not an ahb_seq_item")
       super.do_copy(rhs);
       addr        = t.addr;
       write       = t.write;
       size        = t.size;
       wdata       = t.wdata;
       prot        = t.prot;
       idle_cycles = t.idle_cycles;
       rdata       = t.rdata;
       resp        = t.resp;
       wait_states = t.wait_states;
       idle_before = t.idle_before;
       aborted     = t.aborted;
       start_time  = t.start_time;
       end_time    = t.end_time;
     endfunction

     virtual function bit do_compare(uvm_object rhs, uvm_comparer comparer);
       ahb_seq_item t;
       if (!$cast(t, rhs)) return 0;
       return (addr == t.addr) && (write == t.write) && (size == t.size) &&
              (!write || (wdata == t.wdata)) && (write || (rdata == t.rdata)) &&
              (resp == t.resp);
     endfunction

     virtual function string convert2string();
       return $sformatf("%s size=%0d addr=0x%08h wdata=0x%08h rdata=0x%08h resp=%0b waits=%0d idle=%0d%s",
                        write ? "WR" : "RD", size, addr, wdata, rdata, resp, wait_states, idle_before,
                        aborted ? " ABORTED" : "");
     endfunction
   endclass
   ```
   There is no `strb` field. AHB-Lite has no write strobes; the lanes follow from `size` and `addr[1:0]`, and the bridge, the converter of step 5.8 and the scoreboard all compute them from the same table (spec section 6.3). There are no `HBURST` and `HTRANS` fields either: the driver always drives `SINGLE` and `NONSEQ` in version 1.
2. Create `tb/ahb/ahb_config.sv`:
   ```systemverilog
   class ahb_config extends uvm_object;
     `uvm_object_utils(ahb_config)

     virtual ahb_if          vif;
     uvm_active_passive_enum is_active    = UVM_ACTIVE;
     bit                     has_coverage = 1;
     bit                     pipelined    = 0;   // 0: one transfer at a time (register tests); 1: step 5.10

     function new(string name = "ahb_config");
       super.new(name);
     endfunction

     virtual function string convert2string();
       return $sformatf("is_active=%s has_coverage=%0b pipelined=%0b", is_active.name(), has_coverage, pipelined);
     endfunction
   endclass
   ```
3. Create `tb/ahb/ahb_pkg.sv`. The commented lines are added in later steps; type them as comments now so the order is already right:
   ```systemverilog
   package ahb_pkg;
     import uvm_pkg::*;
     `include "uvm_macros.svh"

     `include "ahb_seq_item.sv"
     `include "ahb_config.sv"
     typedef uvm_sequencer #(ahb_seq_item) ahb_sequencer;
     // step 5.4: `include "ahb_manager_driver.sv"
     // step 5.5: `include "ahb_monitor.sv"
     // step 5.6: `include "ahb_coverage.sv"
     // step 5.6: `include "ahb_agent.sv"
     // step 5.6: `include "ahb_seq_lib.sv"
   endpackage
   ```
4. Create a stub `tb/top/tb_ahb_bridge.sv` (replaced in step 5.8):
   ```systemverilog
   module tb_ahb_bridge;
     import bridge_map_pkg::*;
     import apb_pkg::*;
     import ahb_pkg::*;

     clk_rst_if clk_rst ();
     ahb_if     ahb_vif (.HCLK(clk_rst.clk), .HRESETn(clk_rst.rst_n));
     apb_if     apb_vif (.PCLK(clk_rst.clk), .PRESETn(clk_rst.rst_n));

     initial begin
       #100ns;
       $display("stub top compiled and ran");
       $finish;
     end
   endmodule
   ```
5. Create `flist/tb_ahb_bridge.f` in the order of the spec section 13 rule 10. The AXI interface and package are in this list too, although no AXI signal exists on this top: `bridge_env_pkg` includes `axi4l_to_bus_txn.sv` and `axi4l_reg_adapter.sv`, and those classes name the types `axi4l_seq_item` and `virtual axi4l_if`. An interface that is only ever named through a `virtual` handle and never instantiated compiles fine. Lines for later steps are typed now as comments:
   ```
   +incdir+tb/apb
   +incdir+tb/axi4l
   +incdir+tb/ahb
   +incdir+tb/env
   +incdir+tb/tests
   tb/common/bridge_map_pkg.sv
   tb/common/clk_rst_if.sv
   tb/apb/apb_if.sv
   tb/axi4l/axi4l_if.sv
   tb/ahb/ahb_if.sv
   rtl/apb_requester.sv
   // step 5.7: rtl/ahb_to_apb_bridge.sv
   rtl/apb_mem_completer.sv
   tb/apb/apb_pkg.sv
   tb/axi4l/axi4l_pkg.sv
   tb/ahb/ahb_pkg.sv
   // step 5.8: tb/env/bridge_env_pkg.sv
   // step 5.8: tb/tests/bridge_test_pkg.sv
   // step 5.9: tb/sva/apb_sva.sv
   // step 5.9: tb/sva/ahb_sva.sv
   // step 5.9: tb/sva/tb_ahb_bridge_binds.sv
   tb/top/tb_ahb_bridge.sv
   ```
6. ```bash
   make sim TOP=tb_ahb_bridge TEST=none
   ```
   `FLIST` is derived from `TOP` as `flist/tb_ahb_bridge.f`, so it is never typed for this top. The build directory is `sim/build/tb_ahb_bridge/`, separate from the AXI top's.

**Check:** the build succeeds and the run prints `stub top compiled and ran`. Warnings that `apb_requester` and `apb_mem_completer` are unused modules are expected until step 5.8; a `%Warning` that names `ahb_seq_item.sv` or `ahb_config.sv` is a typo to look at. If the build instead stops with a `%Error` that names `axi4l_if`, use the fallback described under "If it fails" in step 5.8 (one unconnected `axi4l_if` instance in this top) and report it.

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add ahb_seq_item, ahb_config, ahb_pkg skeleton, AHB top stub and file list"
```

**Report:** the last 15 lines of the build output and the run output.

- [ ] 5.3 done

---
### Step 5.4: The Manager driver, non-pipelined mode

**Goal:** the driver turns one item into AHB-Lite signal changes, one transfer at a time: idle address phases, the address phase held until it is accepted, the data phase held until it completes, the response written into the item before `item_done`.

**Read:** spec section 8.5 (the driver paragraph, `pipelined = 0`) and 7.1 (the reset table); AHB note, the sections on the two-phase pipeline (what the Manager holds while `HREADY` is low) and on the Manager driver with `pipelined = 0`; the `apb_requester_driver.sv` and `axi4l_manager_driver.sv` you typed, whose shape this driver copies.

**Do:**

1. Create `tb/ahb/ahb_manager_driver.sv`. Pipelined mode arrives in step 5.10; until then the driver refuses it:
   ```systemverilog
   class ahb_manager_driver extends uvm_driver #(ahb_seq_item);
     `uvm_component_utils(ahb_manager_driver)

     ahb_config     cfg;     // the agent sets this before build_phase
     virtual ahb_if vif;

     function new(string name, uvm_component parent);
       super.new(name, parent);
     endfunction

     function void build_phase(uvm_phase phase);
       super.build_phase(phase);
       if (cfg == null) `uvm_fatal("CFG", "ahb_manager_driver: cfg is null; the agent must set it")
       vif = cfg.vif;
       if (vif == null) `uvm_fatal("CFG", "ahb_manager_driver: cfg.vif is null; the top must put ahb_if in the config db")
     endfunction

     task run_phase(uvm_phase phase);
       drive_idle();
       if (cfg.pipelined) `uvm_fatal("CFG", "ahb_manager_driver: pipelined mode arrives in step 5.10")
       run_serial();
     endtask

     // One transfer at a time: address phase, data phase, item_done. The only mode the register layer uses.
     task run_serial();
       forever begin
         seq_item_port.get_next_item(req);
         wait_for_reset_release();
         req.aborted = 1'b0;
         fork
           drive_item(req);
           begin
             @(negedge vif.HRESETn);        // reset in the middle of a transfer
             req.aborted = 1'b1;
           end
         join_any
         disable fork;
         if (req.aborted) drive_idle();
         `uvm_info("AHB_DRV", req.convert2string(), UVM_HIGH)
         seq_item_port.item_done();         // rdata and resp are already in req; the register adapter relies on it
       end
     endtask

     // IDLE with valid levels on every address-phase signal: what a Manager must show in reset (IHI 0033C 7.1.2)
     // and what this driver shows whenever it has nothing to send.
     task drive_idle();
       vif.HTRANS <= 2'b00;        // IDLE
       vif.HADDR  <= '0;
       vif.HWRITE <= 1'b0;
       vif.HSIZE  <= 3'b010;       // word
       vif.HBURST <= 3'b000;       // SINGLE
       vif.HPROT  <= 4'b0011;
       vif.HWDATA <= '0;
     endtask

     task wait_for_reset_release();
       if (!vif.HRESETn) begin
         drive_idle();
         wait (vif.HRESETn);
         @(posedge vif.HCLK);
       end
     endtask

     // The address phase of one item. It is on the bus from the next NBA update until the edge at which HREADY
     // is sampled high; nothing here may change before that edge (IHI 0033C 3.7).
     task present(ahb_seq_item it);
       vif.HTRANS <= 2'b10;        // NONSEQ: a single transfer is a burst of length one
       vif.HADDR  <= it.addr;
       vif.HWRITE <= it.write;
       vif.HSIZE  <= it.size;
       vif.HBURST <= 3'b000;
       vif.HPROT  <= it.prot;
     endtask

     task drive_item(ahb_seq_item it);
       it.wait_states = 0;
       repeat (it.idle_cycles) @(posedge vif.HCLK);        // HTRANS is IDLE here: idle address phases
       it.start_time = $time;
       present(it);
       @(posedge vif.HCLK);
       while (!vif.HREADY) @(posedge vif.HCLK);            // the edge that ends this loop accepted the address phase
       // data phase: nothing follows, so HTRANS goes to IDLE; HWDATA is valid from the first data-phase cycle
       vif.HTRANS <= 2'b00;
       vif.HWDATA <= it.write ? it.wdata : 32'h0;
       @(posedge vif.HCLK);
       while (!vif.HREADY) begin                           // wait states; the first cycle of an ERROR is one of them
         it.wait_states++;
         @(posedge vif.HCLK);
       end
       // the edge that just passed completed the transfer: HRDATA and HRESP were valid in the cycle before it
       it.rdata    = vif.HRDATA;
       it.resp     = vif.HRESP;
       it.end_time = $time;
     endtask
   endclass
   ```
   Three things to understand before you move on. First, every drive is a nonblocking assignment made right after a clock edge, so the new values are on the bus for the cycle that follows and are sampled at its end, exactly like the Phase 2 and 3 drivers. Second, the data phase needs no special code for an ERROR: its first cycle has `HREADY` low, so the `while` loop counts it as a wait state, and the sample happens at the edge that ends the second cycle, where `HREADY` is high and `HRESP` is still 1. Third, during the data phase only `HTRANS` goes to `IDLE`; `HADDR` keeps the item's address, so `HSEL` stays high and the bridge answers that IDLE with its zero-wait OKAY. That is legal (an IDLE's address is a don't care as long as it is a valid level) and it exercises the bridge's IDLE path in every test.
2. In `tb/ahb/ahb_pkg.sv` uncomment the `ahb_manager_driver.sv` include (remove `// step 5.4: `).
3. ```bash
   make compile TOP=tb_ahb_bridge
   ```

**Check:** the build succeeds. Answer for yourself: with the bridge of spec section 6.3 behind a zero-wait completer, at which edge after the accepting edge does `drive_item` leave the second `while` loop, and what value does `it.wait_states` hold then (the fifth edge; 4)? What would `it.resp` be after a transfer to a hole, and how many wait states (1; 5)?

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add ahb_manager_driver, non-pipelined mode"
```

**Report:** the last 15 lines of the build output and your two answers.

- [ ] 5.4 done

---

### Step 5.5: The monitor

**Goal:** the monitor rebuilds one transfer from the two edges that matter, the accepting one and the completing one, and publishes it once, as a new object, at completion.

**Read:** spec section 8.5 (the monitor paragraph); AHB note, the section on the monitor and the pitfall on monitor pairing bugs; UVM note, the section on the monitor and its analysis port.

**Do:**

1. Create `tb/ahb/ahb_monitor.sv`. One loop at every edge, in a fixed order: first finish the data phase in flight, then look at the address phase on the bus. At a back-to-back edge both happen, and the completion belongs to the old item:
   ```systemverilog
   class ahb_monitor extends uvm_monitor;
     `uvm_component_utils(ahb_monitor)

     ahb_config     cfg;
     virtual ahb_if vif;
     uvm_analysis_port #(ahb_seq_item) ap;

     // the transfer in its data phase, if any
     ahb_seq_item tr;
     bit          in_data_phase;
     bit          first_data_edge;   // the next edge is the first one of the data phase: HWDATA is captured there
     int          gap;               // HREADY-high edges since the last completion at which nothing was accepted

     function new(string name, uvm_component parent);
       super.new(name, parent);
       ap = new("ap", this);
     endfunction

     function void build_phase(uvm_phase phase);
       super.build_phase(phase);
       if (cfg == null) `uvm_fatal("CFG", "ahb_monitor: cfg is null; the agent must set it")
       vif = cfg.vif;
       if (vif == null) `uvm_fatal("CFG", "ahb_monitor: cfg.vif is null")
     endfunction

     task run_phase(uvm_phase phase);
       bit completed_now;
       in_data_phase   = 1'b0;
       first_data_edge = 1'b0;
       gap             = 0;
       forever begin
         @(posedge vif.HCLK);
         if (!vif.HRESETn) begin                  // a transfer cut by reset is never published
           in_data_phase   = 1'b0;
           first_data_edge = 1'b0;
           gap             = 0;
           continue;
         end
         completed_now = 1'b0;
         // 1. the data phase in flight: HWDATA at its first edge, then wait states or completion
         if (in_data_phase) begin
           if (first_data_edge) begin
             tr.wdata        = vif.HWDATA;        // HWDATA belongs to the first data-phase cycle
             first_data_edge = 1'b0;
           end
           if (vif.HREADY) begin                  // this edge completes the data phase
             tr.rdata    = vif.HRDATA;
             tr.resp     = vif.HRESP;             // 1 only in the second ERROR cycle, the one with HREADY high
             tr.end_time = $time;
             `uvm_info("AHB_MON", tr.convert2string(), UVM_HIGH)
             ap.write(tr);
             in_data_phase = 1'b0;
             completed_now = 1'b1;
           end else begin
             tr.wait_states++;
           end
         end
         // 2. the address phase on the bus: accepted at this edge if HREADY is high
         if (vif.HREADY) begin
           if (vif.HSEL && vif.HTRANS[1]) begin   // NONSEQ or SEQ, for this Subordinate
             tr = ahb_seq_item::type_id::create("tr");   // a new object for every transfer
             tr.addr        = vif.HADDR;
             tr.write       = vif.HWRITE;
             tr.size        = vif.HSIZE;
             tr.prot        = vif.HPROT;
             tr.idle_before = completed_now ? 0 : gap;   // 0: accepted at the edge that completed the previous one
             tr.wait_states = 0;
             tr.start_time  = $time;
             in_data_phase   = 1'b1;
             first_data_edge = 1'b1;
             gap = 0;
           end else begin
             gap++;                               // IDLE, BUSY or not selected: nothing to publish
           end
         end
       end
     endtask
   endclass
   ```
   `wait_states` counts the HREADY-low edges inside the data phase: 4 for a zero-wait APB completer behind this bridge, 5 for an ERROR, one more for every APB wait state. `idle_before` is 0 only when the address phase was accepted at the very edge that completed the previous transfer, which the non-pipelined driver never does; `cg_ahb.cp_gap.b2b` of step 5.6 counts exactly that, and step 5.10 is where it starts to hit.
2. In `tb/ahb/ahb_pkg.sv` uncomment the `ahb_monitor.sv` include.
3. ```bash
   make compile TOP=tb_ahb_bridge
   ```

**Check:** the build succeeds. Answer for yourself: why is `wdata` captured one edge after the accepting edge and not at the accepting edge (the Manager drives `HWDATA` during the data phase, which starts after acceptance; at the accepting edge the bus carries the previous transfer's data), and what would go wrong at a back-to-back edge if part 2 of the loop ran before part 1 (the new transfer would overwrite `tr` before the old one was published)?

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add ahb_monitor"
```

**Report:** the last 15 lines of the build output and your two answers.

- [ ] 5.5 done

---

### Step 5.6: Coverage, agent and sequences

**Goal:** the complete AHB-Lite agent: `cg_ahb` sampled from the monitor, the agent that builds driver and sequencer only when active, and the four sequences the tests use.

**Read:** spec section 8.5 (coverage, agent and sequence paragraphs), section 11 (the `cg_ahb` row) and section 13 rule 4; the `axi4l_coverage.sv`, `axi4l_agent.sv` and `axi4l_seq_lib.sv` files you typed in Phase 3, which these three files mirror.

**Do:**

1. Create `tb/ahb/ahb_coverage.sv`. The `cp_size` bins are `byte_t`, `half`, `word` as the spec spells them: `byte` is a SystemVerilog keyword and cannot name a bin. The `iff` of `cp_lane` takes a plain bit computed in `write()`, the same form Phase 3 used for `cp_order`:
   ```systemverilog
   class ahb_coverage extends uvm_subscriber #(ahb_seq_item);
     `uvm_component_utils(ahb_coverage)

     covergroup cg_ahb with function sample(bit is_write, bit [2:0] size, bit resp, int wait_states,
                                            int idle_before, bit [1:0] lane, bit narrow, bit [11:0] offset);
       option.per_instance = 1;
       cp_dir:    coverpoint is_write    { bins rd = {0}; bins wr = {1}; }
       cp_size:   coverpoint size        { bins byte_t = {3'b000}; bins half = {3'b001}; bins word = {3'b010}; }
       cp_resp:   coverpoint resp        { bins okay = {0}; bins error = {1}; }
       // this bridge needs 4 wait states with a zero-wait completer, 5 for an ERROR; every APB wait state adds one
       cp_wait:   coverpoint wait_states { bins four = {4}; bins five = {5}; bins few = {[6:8]}; bins many = {[9:24]}; }
       cp_gap:    coverpoint idle_before { bins b2b = {0}; bins one = {1}; bins more = {[2:100]}; }
       cp_lane:   coverpoint lane iff (narrow) { bins l0 = {0}; bins l1 = {1}; bins l2 = {2}; bins l3 = {3}; }
       cp_region: coverpoint offset {
                    bins regs = {[12'h000:12'h01B]}; bins hole = {[12'h01C:12'h3FF]};
                    bins mem  = {[12'h400:12'hBFF]}; bins rsvd = {[12'hC00:12'hFFF]}; }
       x_dir_resp: cross cp_dir, cp_resp;
       x_size_dir: cross cp_size, cp_dir;
     endgroup

     function new(string name, uvm_component parent);
       super.new(name, parent);
       cg_ahb = new();                       // only here, in the constructor
     endfunction

     virtual function void write(ahb_seq_item t);
       cg_ahb.sample(t.write, t.size, t.resp, t.wait_states, t.idle_before, t.addr[1:0], (t.size != 3'b010), t.addr[11:0]);
     endfunction

     function void report_phase(uvm_phase phase);
       super.report_phase(phase);
       `uvm_info("AHB_COV", $sformatf("cg_ahb coverage = %.2f%%", cg_ahb.get_inst_coverage()), UVM_LOW)
     endfunction
   endclass
   ```
2. Create `tb/ahb/ahb_agent.sv`. The AHB agent has one role only (Manager), so there is no `role` knob:
   ```systemverilog
   class ahb_agent extends uvm_agent;
     `uvm_component_utils(ahb_agent)

     ahb_config         cfg;          // the environment sets this before build_phase
     ahb_monitor        monitor;
     ahb_coverage       coverage;
     ahb_sequencer      sequencer;    // active only
     ahb_manager_driver driver;       // active only

     function new(string name, uvm_component parent);
       super.new(name, parent);
     endfunction

     function void build_phase(uvm_phase phase);
       super.build_phase(phase);
       if (cfg == null) `uvm_fatal("CFG", {get_full_name(), ": cfg is null; the environment must set agent.cfg before build"})
       is_active = cfg.is_active;   // keep uvm_agent's own flag (get_is_active) in step with the config object
       `uvm_info("AHB_AGENT", {"config: ", cfg.convert2string()}, UVM_LOW)
       monitor = ahb_monitor::type_id::create("monitor", this);
       monitor.cfg = cfg;
       if (cfg.has_coverage) coverage = ahb_coverage::type_id::create("coverage", this);
       if (cfg.is_active == UVM_ACTIVE) begin
         sequencer  = ahb_sequencer::type_id::create("sequencer", this);
         driver     = ahb_manager_driver::type_id::create("driver", this);
         driver.cfg = cfg;
       end
     endfunction

     function void connect_phase(uvm_phase phase);
       super.connect_phase(phase);
       if (driver != null)   driver.seq_item_port.connect(sequencer.seq_item_export);
       if (coverage != null) monitor.ap.connect(coverage.analysis_export);
     endfunction
   endclass
   ```
3. Create `tb/ahb/ahb_seq_lib.sv`:
   ```systemverilog
   class ahb_base_seq extends uvm_sequence #(ahb_seq_item);
     `uvm_object_utils(ahb_base_seq)

     function new(string name = "ahb_base_seq");
       super.new(name);
     endfunction

     // One transfer with no idle cycles in front. Hands back the item; with pipelined = 0 it holds rdata and resp.
     task do_transfer(input bit is_write, input bit [31:0] a, input bit [2:0] sz, input bit [31:0] d,
                      output ahb_seq_item result);
       ahb_seq_item it = ahb_seq_item::type_id::create("it");
       start_item(it);
       if (!it.randomize() with { idle_cycles == 0; }) `uvm_fatal("RAND", "ahb_seq_item randomize failed")
       it.write = is_write;
       it.addr  = a;
       it.size  = sz;
       it.wdata = is_write ? d : 32'h0;
       finish_item(it);
       result = it;
     endtask
   endclass

   class ahb_write_seq extends ahb_base_seq;
     `uvm_object_utils(ahb_write_seq)
     bit [31:0]   addr;
     bit [31:0]   data;            // on the bus lanes the size and address select: a halfword at addr[1:0] = 10 sits in bits 31:16
     bit [2:0]    size = 3'b010;   // word
     bit          resp;            // filled by body: 1 = ERROR
     ahb_seq_item result;

     function new(string name = "ahb_write_seq");
       super.new(name);
     endfunction

     task body();
       do_transfer(1'b1, addr, size, data, result);
       resp = result.resp;
     endtask
   endclass

   class ahb_read_seq extends ahb_base_seq;
     `uvm_object_utils(ahb_read_seq)
     bit [31:0]   addr;
     bit [2:0]    size = 3'b010;
     bit [31:0]   data;            // filled by body: the whole bus word
     bit          resp;            // filled by body
     ahb_seq_item result;

     function new(string name = "ahb_read_seq");
       super.new(name);
     endfunction

     task body();
       do_transfer(1'b0, addr, size, 32'h0, result);
       data = result.rdata;
       resp = result.resp;
     endtask
   endclass

   // Random transfers in an address range, with an optional alternate range used for pct_alt percent of them,
   // random size with the matching alignment, random idle cycles up to max_idle. This sequence checks no data:
   // the scoreboard owns that job in the bridge testbench.
   class ahb_rand_seq extends ahb_base_seq;
     `uvm_object_utils(ahb_rand_seq)

     int        n_items  = 50;
     bit [31:0] addr_lo  = 32'h0000_0000;   // main range, inclusive
     bit [31:0] addr_hi  = 32'h0000_0FFF;
     bit [31:0] alt_lo   = 32'h0000_0000;   // alternate range
     bit [31:0] alt_hi   = 32'h0000_0000;
     int        pct_alt  = 0;
     int        max_idle = 2;               // upper bound for idle_cycles; 0 gives back-to-back traffic
     int        n_done   = 0;

     function new(string name = "ahb_rand_seq");
       super.new(name);
     endfunction

     // A random address in one of the two ranges, aligned to the transfer size (IHI 0033C 3.6).
     function bit [31:0] pick_addr(bit [2:0] size);
       bit [31:0] a;
       bit is_alt = ($urandom_range(99, 0) < pct_alt);
       a = is_alt ? $urandom_range(alt_hi, alt_lo) : $urandom_range(addr_hi, addr_lo);
       if (size == 3'b010)      a[1:0] = 2'b00;   // word
       else if (size == 3'b001) a[0]   = 1'b0;    // halfword
       return a;                                  // byte: any address
     endfunction

     task body();
       ahb_seq_item it;
       for (int i = 0; i < n_items; i++) begin
         it = ahb_seq_item::type_id::create($sformatf("it%0d", i));
         start_item(it);
         if (!it.randomize() with { idle_cycles <= max_idle; }) `uvm_fatal("RAND", "ahb_seq_item randomize failed")
         it.addr = pick_addr(it.size);
         finish_item(it);
         if (it.aborted) continue;
         n_done++;
       end
       `uvm_info("AHB_RAND_SEQ", $sformatf("%0d items sent, %0d completed", n_items, n_done), UVM_LOW)
     endtask
   endclass
   ```
   `pick_addr` runs after `randomize()` and overwrites `addr`, so the alignment the constraints gave is redone by hand for the chosen range; the two agree by construction. The sequence never reads `rdata`: in pipelined mode (step 5.10) the response is not in the item when `finish_item` returns, and the scoreboard checks the data anyway.
4. In `tb/ahb/ahb_pkg.sv` uncomment the three remaining includes (`ahb_coverage.sv`, `ahb_agent.sv`, `ahb_seq_lib.sv`), keeping the order shown there.
5. ```bash
   make compile TOP=tb_ahb_bridge
   ```

**Check:** the build succeeds. If Verilator rejects a covergroup line, compare it with `axi4l_coverage.sv`, which uses the same forms, before changing anything.

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add ahb_coverage, ahb_agent and the AHB-Lite sequence library"
```

**Report:** the last 15 lines of the build output.

- [ ] 5.6 done

---
### Step 5.7: The AHB-Lite-to-APB bridge RTL

**Goal:** `rtl/ahb_to_apb_bridge.sv`, exactly the design of the spec section 6.3, built on the requester of Phase 3.

**Read:** spec sections 6.3 and 6.5 and the first paragraph of section 6; AHB note, the sections on the capture rule, on IDLE and BUSY, on the ERROR response and on this project's bridge (the five-cycle data phase).

**Do:**

1. Create `rtl/ahb_to_apb_bridge.sv`:
   ```systemverilog
   // AHB-Lite Subordinate to APB4 Requester, one transfer at a time (docs/architecture.md 6.3).
   // The address phase is captured only at an edge where HSEL, HREADY and HTRANS[1] are all high
   // and the bridge is free (IHI 0033C 4.2); IDLE and BUSY transfers get a zero-wait OKAY without
   // any APB activity; PSLVERR becomes the two-cycle ERROR response (IHI 0033C 5.1.3); every AHB
   // output is decoded from registered state only.
   module ahb_to_apb_bridge (
     input  logic        HCLK,
     input  logic        HRESETn,
     // AHB-Lite address phase
     input  logic        HSEL,
     input  logic [31:0] HADDR,
     input  logic [1:0]  HTRANS,
     input  logic        HWRITE,
     input  logic [2:0]  HSIZE,
     input  logic [2:0]  HBURST,
     input  logic [3:0]  HPROT,
     input  logic        HREADY,      // the system-wide ready: an input, even with one Subordinate
     // AHB-Lite data phase
     input  logic [31:0] HWDATA,
     output logic [31:0] HRDATA,
     output logic        HREADYOUT,
     output logic        HRESP,
     // APB side, wired straight to the requester
     output logic        PSEL,
     output logic        PENABLE,
     output logic        PWRITE,
     output logic [31:0] PADDR,
     output logic [31:0] PWDATA,
     output logic [3:0]  PSTRB,
     output logic [2:0]  PPROT,
     input  logic [31:0] PRDATA,
     input  logic        PREADY,
     input  logic        PSLVERR
   );
     typedef enum logic [2:0] {IDLE, REQ, WAIT, DONE, ERR1, ERR2} state_t;
     state_t state, state_n;

     // the address phase, captured at the accepting edge and held for the whole data phase
     logic [31:0] addr_r;
     logic        write_r;
     logic [2:0]  size_r;
     logic [3:0]  prot_r;      // stored as the spec asks; PPROT is fixed at 3'b000 in version 1
     // the response, captured when the APB transfer completes
     logic [31:0] rdata_r;

     // requester interface
     logic        req_valid, req_ready, req_write;
     logic [31:0] req_addr, req_wdata;
     logic [3:0]  req_strb;
     logic [2:0]  req_prot;
     logic        rsp_valid, rsp_slverr;
     logic [31:0] rsp_rdata;

     // 1. capture rule: the bridge is free (the three states that drive HREADYOUT high), the transfer
     //    is for this Subordinate, the bus is moving, and it is a real transfer (NONSEQ or SEQ)
     logic free, accept;
     assign free   = (state == IDLE) || (state == DONE) || (state == ERR2);
     assign accept = free && HSEL && HREADY && HTRANS[1];

     // byte strobes from the captured size and the low address bits (little endian), zero on reads
     function automatic logic [3:0] strb_of(input logic write, input logic [2:0] size, input logic [1:0] lo);
       logic [3:0] s;
       case (size)
         3'b000:  s = 4'b0001 << lo;                 // byte: one lane
         3'b001:  s = 4'b0011 << {lo[1], 1'b0};      // halfword: two lanes, shifted by 0 or 2
         default: s = 4'b1111;                       // word
       endcase
       return write ? s : 4'b0000;                   // APB rule: all strobes low on a read
     endfunction

     // next state
     always_comb begin
       state_n = state;
       case (state)
         IDLE, DONE, ERR2: state_n = accept ? REQ : IDLE;
         REQ:     if (req_ready) state_n = WAIT;     // the requester is idle here, so this is one cycle
         WAIT:    if (rsp_valid) state_n = rsp_slverr ? ERR1 : DONE;
         ERR1:    state_n = ERR2;
         default: state_n = IDLE;
       endcase
     end

     // registers
     always_ff @(posedge HCLK or negedge HRESETn) begin
       if (!HRESETn) begin
         state   <= IDLE;
         addr_r  <= '0;
         write_r <= 1'b0;
         size_r  <= 3'b010;
         prot_r  <= '0;
         rdata_r <= '0;
       end else begin
         state <= state_n;
         if (accept) begin
           addr_r  <= HADDR;
           write_r <= HWRITE;
           size_r  <= HSIZE;
           prot_r  <= HPROT;
         end
         if (state == WAIT && rsp_valid) rdata_r <= rsp_rdata;   // PRDATA passed through, even on an error
       end
     end

     // 2. the request to the APB requester: offered in REQ, the first data-phase cycle, when HWDATA is valid.
     //    HWDATA is passed straight through: the Manager must hold it while HREADYOUT is low, and the
     //    requester copies every req_* field into its own registers at the handshake edge.
     assign req_valid = (state == REQ);
     assign req_write = write_r;
     assign req_addr  = addr_r;
     assign req_wdata = HWDATA;
     assign req_strb  = strb_of(write_r, size_r, addr_r[1:0]);
     assign req_prot  = 3'b000;                      // fixed; mapping HPROT to PPROT is a documented stretch

     // 3. AHB outputs, from the state register only
     assign HREADYOUT = free;                        // IDLE, DONE, ERR2: the transfer in the data phase completes
     assign HRESP     = (state == ERR1) || (state == ERR2);
     assign HRDATA    = rdata_r;

     apb_requester u_apb_requester (
       .PCLK(HCLK), .PRESETn(HRESETn),
       .req_valid(req_valid), .req_ready(req_ready), .req_write(req_write), .req_addr(req_addr),
       .req_wdata(req_wdata), .req_strb(req_strb), .req_prot(req_prot),
       .rsp_valid(rsp_valid), .rsp_rdata(rsp_rdata), .rsp_slverr(rsp_slverr),
       .PSEL(PSEL), .PENABLE(PENABLE), .PWRITE(PWRITE), .PADDR(PADDR), .PWDATA(PWDATA),
       .PSTRB(PSTRB), .PPROT(PPROT), .PRDATA(PRDATA), .PREADY(PREADY), .PSLVERR(PSLVERR)
     );
   endmodule
   ```
   Three design points to read twice. `accept` has four terms: `HSEL && HREADY && HTRANS[1]` is the protocol's capture rule, and `free` is the bridge's own "I am not in the middle of a transfer"; in this bench `free` equals `HREADYOUT` equals `HREADY`, so two of the terms say the same thing, and both stay because the `HREADY` input is what makes the RTL correct next to a second Subordinate. An IDLE accepted in `DONE` or `ERR2` sends the state to `IDLE`, which drives `HREADYOUT = 1, HRESP = 0`: that is the zero-wait OKAY, and no code is needed for it. The error path adds exactly one cycle: `ERR1` has `HREADYOUT = 0` with `HRESP = 1`, `ERR2` has both high and still allows a capture, so a Manager that continues after an ERROR has its next transfer accepted at the edge that ends `ERR2`.
2. Lint the two RTL files together:
   ```bash
   verilator --lint-only -Wall -Wno-fatal --timescale 1ns/1ps rtl/apb_requester.sv rtl/ahb_to_apb_bridge.sv --top-module ahb_to_apb_bridge
   ```
   Exactly three `%Warning-UNUSEDSIGNAL` lines are expected and harmless: `HTRANS[0]` (the bridge keys on bit 1 only), `HBURST` (every beat is one APB transfer, so the burst type is irrelevant) and `prot_r` (stored, not yet mapped to `PPROT`). Anything else is yours to fix.
3. In `flist/tb_ahb_bridge.f` uncomment the `rtl/ahb_to_apb_bridge.sv` line, then:
   ```bash
   make compile TOP=tb_ahb_bridge
   ```
4. Trace one word write on paper with the spec's timing line in 6.3, zero-wait completer: address phase accepted at edge 0; cycle 0 `REQ` with `req_valid` high and `HWDATA` on `req_wdata`; edge 1 the requester handshake, cycle 1 `SETUP` (`PSEL` high, `PENABLE` low) while the bridge is in `WAIT`; cycle 2 `ACCESS`; edge 3 `PREADY` sampled, the requester back to `IDLE`, `rsp_valid` high during cycle 3; edge 4 the bridge sees `rsp_valid`, loads `rdata_r` and enters `DONE`; cycle 4 `HREADYOUT = 1`; edge 5 the transfer completes and the next address phase is accepted. Write down which register changes at each edge, then redo the trace with `PSLVERR = 1` at edge 3.

**Check:** the lint prints no `%Error` line and only the three warnings named above (with `-Wno-fatal` there is no closing `Exiting due to` line); the AHB top compiles; your trace has five data-phase cycles (four with `HREADYOUT` low) for the OKAY case and six for the ERROR case, with `HRESP` high in cycles 4 and 5 and `HREADYOUT` low in cycle 4 and high in cycle 5.

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add ahb_to_apb_bridge RTL"
```

**Report:** the lint output and your two edge-by-edge traces.

- [ ] 5.7 done

---

### Step 5.8: Converter, adapter, the AHB branch of the environment, the shared tests on the AHB top

**Goal:** `bridge_env` grows its AHB branch and the same tests run unchanged in meaning on `tb_ahb_bridge`: `=== TEST PASSED ===` for the smoke test, the random test and the three register tests, with the scoreboard and the register layer checking everything end to end.

**Read:** spec sections 8.6 (the AHB converter), 8.7 (`ahb_reg_adapter`), 8.8 and 9 (the paragraph on the tops); UVM note, the sections on adapters and on the environment; AHB note, the sections on sizes, lanes and alignment and on the register adapter (in the section on the agent, `pipelined = 1`).

**Do:**

1. Create `tb/env/ahb_to_bus_txn.sv`:
   ```systemverilog
   // Subscribes to the AHB monitor and republishes every transfer as a bus_txn. AHB-Lite has no write strobes,
   // so the byte lanes the scoreboard compares against PSTRB are computed here from HSIZE and HADDR[1:0], with
   // the table of spec section 6.3, the same table the bridge uses.
   class ahb_to_bus_txn extends uvm_subscriber #(ahb_seq_item);
     `uvm_component_utils(ahb_to_bus_txn)

     uvm_analysis_port #(bus_txn) ap;

     function new(string name, uvm_component parent);
       super.new(name, parent);
       ap = new("ap", this);
     endfunction

     // little endian: byte 0 is bits 7:0 and strobe bit 0 covers it
     function bit [3:0] strb_of(bit write, bit [2:0] size, bit [1:0] lo);
       bit [3:0] s;
       case (size)
         3'b000:  s = 4'b0001 << lo;               // byte: one lane
         3'b001:  s = 4'b0011 << {lo[1], 1'b0};    // halfword: two lanes, shifted by 0 or 2
         default: s = 4'b1111;                     // word
       endcase
       return write ? s : 4'b0000;                 // reads carry no strobes, exactly like PSTRB
     endfunction

     virtual function void write(ahb_seq_item t);
       bus_txn b = bus_txn::type_id::create("b");
       b.addr       = {t.addr[31:2], 2'b00};       // the requester forces PADDR[1:0] = 00; the lanes carry the rest
       b.write      = t.write;
       b.wdata      = t.wdata;
       b.strb       = strb_of(t.write, t.size, t.addr[1:0]);
       b.rdata      = t.rdata;
       b.resp_err   = t.resp;                      // HRESP = 1 is ERROR
       b.src        = UPSTREAM_AHB;
       b.start_time = t.start_time;
       b.end_time   = t.end_time;
       ap.write(b);
     endfunction
   endclass
   ```
2. Create `tb/env/ahb_reg_adapter.sv`:
   ```systemverilog
   // The frontdoor adapter of the AHB-Lite testbench: word transfers only. The register layer calls reg2bus
   // before every regmodel.X.write() or read(), sends the item to the AHB agent's sequencer, and calls bus2reg
   // on the same item when the driver is done with it. That last step is why the driver must be in
   // non-pipelined mode: with pipelined = 1 item_done comes at the accepting edge, before rdata and resp
   // exist, and bus2reg would read zeros.
   class ahb_reg_adapter extends uvm_reg_adapter;
     `uvm_object_utils(ahb_reg_adapter)

     function new(string name = "ahb_reg_adapter");
       super.new(name);
       supports_byte_enable = 1;   // spec 8.7: every adapter; a word transfer carries all four lanes anyway
       provides_responses   = 0;   // the driver writes rdata and resp into the request before item_done
     endfunction

     virtual function uvm_sequence_item reg2bus(const ref uvm_reg_bus_op rw);
       ahb_seq_item t = ahb_seq_item::type_id::create("reg2bus_item");
       t.write       = (rw.kind == UVM_WRITE);
       t.addr        = rw.addr[31:0];
       t.size        = 3'b010;              // word: every register is 32 bits wide and word aligned
       t.wdata       = t.write ? rw.data[31:0] : 32'h0;
       t.prot        = 4'b0011;
       t.idle_cycles = 0;
       if (t.write && rw.byte_en[3:0] != 4'b1111)
         `uvm_warning("AHB_ADAPTER", $sformatf("byte_en %b on a write to 0x%08h: an AHB word transfer writes all four lanes",
                                               rw.byte_en[3:0], t.addr))
       return t;
     endfunction

     virtual function void bus2reg(uvm_sequence_item bus_item, ref uvm_reg_bus_op rw);
       ahb_seq_item t;
       if (!$cast(t, bus_item)) begin
         `uvm_fatal("AHB_ADAPTER", "bus2reg: bus_item is not an ahb_seq_item")
         return;
       end
       rw.kind    = t.write ? UVM_WRITE : UVM_READ;
       rw.addr    = uvm_reg_addr_t'(t.addr);
       rw.data    = uvm_reg_data_t'(t.write ? t.wdata : t.rdata);
       rw.byte_en = uvm_reg_byte_en_t'(4'b1111);     // a word transfer touches every lane
       rw.n_bits  = 32;
       // OKAY is the only good answer; an item cut short by a reset never completed, so it is not OK either
       rw.status  = (!t.resp && !t.aborted) ? UVM_IS_OK : UVM_NOT_OK;
     endfunction
   endclass
   ```
   The warning exists for one case the Phase 4 tests never produce: a write of a single field by name (`regmodel.CONFIG.PRESCALE.write(...)`) asks the map for a byte-enabled write, which AHB-Lite can only express with a halfword or byte transfer. The Phase 4 tests write whole registers, so the warning stays silent; if you ever see it, write the whole register instead.
3. In `tb/env/bridge_env_config.sv` replace the line
   ```systemverilog
     // Phase 5: ahb_config ahb_cfg;
   ```
   with
   ```systemverilog
     ahb_config         ahb_cfg;                          // created by the test when upstream_kind is UPSTREAM_AHB
   ```
4. In `tb/env/bridge_env.sv`, six edits. Among the members, replace the three lines
   ```systemverilog
     // Phase 5: AHB branch
     //   ahb_agent      ahb_agt;
     //   ahb_to_bus_txn ahb_conv;
   ```
   with
   ```systemverilog
     ahb_agent         ahb_agt;       // built when cfg.upstream_kind == UPSTREAM_AHB
     ahb_to_bus_txn    ahb_conv;
   ```
   and, a few lines further down among the register model members, replace
   ```systemverilog
     // Phase 5: ahb_reg_adapter ahb_adapter;
   ```
   with
   ```systemverilog
     ahb_reg_adapter      ahb_adapter;
   ```
   In `build_phase`, replace the four lines
   ```systemverilog
       end else begin
         // Phase 5: AHB branch
         `uvm_fatal("CFG", "bridge_env: upstream_kind UPSTREAM_AHB arrives in Phase 5")
       end
   ```
   with
   ```systemverilog
       end else begin
         if (cfg.ahb_cfg == null) `uvm_fatal("CFG", "bridge_env: cfg.ahb_cfg is null; the test must create it")
         cfg.ahb_cfg.has_coverage = cfg.has_coverage;
         if (cfg.ahb_cfg.pipelined)
           `uvm_warning("ENV", "ahb_cfg.pipelined = 1: the register layer must not be used in this run (the AHB adapter needs the response in the item at item_done)")
         ahb_agt     = ahb_agent::type_id::create("ahb_agt", this);
         ahb_agt.cfg = cfg.ahb_cfg;
         ahb_conv    = ahb_to_bus_txn::type_id::create("ahb_conv", this);
       end
   ```
   and replace
   ```systemverilog
       // Phase 5: ahb_adapter = ahb_reg_adapter::type_id::create("ahb_adapter");
   ```
   with
   ```systemverilog
       ahb_adapter   = ahb_reg_adapter::type_id::create("ahb_adapter");
   ```
   In `connect_phase`, replace the line
   ```systemverilog
       // Phase 5: AHB branch
   ```
   with
   ```systemverilog
       if (cfg.upstream_kind == UPSTREAM_AHB) begin
         ahb_agt.monitor.ap.connect(ahb_conv.analysis_export);
         ahb_conv.ap.connect(scoreboard.up_imp);
       end
   ```
   and replace
   ```systemverilog
       // Phase 5: else regmodel.default_map.set_sequencer(ahb_agt.sequencer, ahb_adapter);
   ```
   with
   ```systemverilog
       else
         regmodel.default_map.set_sequencer(ahb_agt.sequencer, ahb_adapter);
   ```
   After this edit the register model lines read `if (cfg.upstream_kind == UPSTREAM_AXI4L) ... set_sequencer(axi4l_agt.sequencer, axi4l_adapter); else ... set_sequencer(ahb_agt.sequencer, ahb_adapter);`: one map, two possible frontdoor paths, chosen by the top. Everything else in the environment (model, scoreboard, predictor, APB agent) is untouched; that is the sharing the spec section 1 promises.
5. In `tb/env/bridge_env_pkg.sv` uncomment the three `Phase 5` lines: `// Phase 5: import ahb_pkg::*;`, `` // Phase 5: `include "ahb_to_bus_txn.sv" `` and `` // Phase 5: `include "ahb_reg_adapter.sv" `` (remove the `// Phase 5: ` prefix of each; keep their positions).
6. In `tb/tests/bridge_base_test.sv`, four edits. Replace
   ```systemverilog
     // Phase 5: ahb_config ahb_cfg;
   ```
   with
   ```systemverilog
     ahb_config         ahb_cfg;
   ```
   After the line
   ```systemverilog
     int pready_idle_random = 0;
   ```
   add
   ```systemverilog
     int pipelined          = 0;   // AHB driver mode: 0 one transfer at a time (register tests), 1 pipelined (step 5.10)
   ```
   After the line
   ```systemverilog
       void'($value$plusargs("pready_idle_random=%d", pready_idle_random));
   ```
   add
   ```systemverilog
       void'($value$plusargs("pipelined=%d", pipelined));
   ```
   And replace the line
   ```systemverilog
       // Phase 5: AHB branch
   ```
   with
   ```systemverilog
       if (upstream_kind == UPSTREAM_AHB) begin
         ahb_cfg = ahb_config::type_id::create("ahb_cfg");
         if (!uvm_config_db#(virtual ahb_if)::get(this, "", "ahb_vif", ahb_cfg.vif))
           `uvm_fatal("CFG", "ahb_vif not found; the top must set it")
         ahb_cfg.pipelined = (pipelined != 0);
         env_cfg.ahb_cfg   = ahb_cfg;
       end
   ```
7. The Phase 3 tests name the AXI sequences and `env.axi4l_agt.sequencer`, so each one gets an AHB branch, selected by the `upstream_kind` the top put in the config db; the three Phase 4 register tests talk to `env.regmodel` only and need no change. First `tb/tests/bridge_smoke_test.sv`: change the line
   ```systemverilog
     virtual task main_seq();
   ```
   to
   ```systemverilog
     task smoke_axi4l();
   ```
   and after the `endtask` that closes that task (the last line before `endclass`) add:
   ```systemverilog
     virtual task main_seq();
       if (upstream_kind == UPSTREAM_AXI4L) smoke_axi4l();
       else                                 smoke_ahb();
     endtask

     task smoke_ahb();
       ahb_write_seq wr = ahb_write_seq::type_id::create("wr");
       ahb_read_seq  rd = ahb_read_seq::type_id::create("rd");

       wr.addr = APB_BASE + MEM_LO;                  // first memory word, 0x4000_0400
       wr.data = 32'hCAFE_F00D;
       wr.start(env.ahb_agt.sequencer);
       if (wr.resp) `uvm_error("SMOKE", "write returned HRESP=1 (ERROR)")

       rd.addr = wr.addr;
       rd.start(env.ahb_agt.sequencer);
       if (rd.resp)
         `uvm_error("SMOKE", "read returned HRESP=1 (ERROR)")
       else if (rd.data != wr.data)
         `uvm_error("SMOKE", $sformatf("read 0x%08h, expected 0x%08h", rd.data, wr.data))
       else
         `uvm_info("SMOKE", $sformatf("read back 0x%08h as expected", rd.data), UVM_LOW)

       rd.addr = APB_BASE + OFF_ID;                  // a register: ID must hold its reset value
       rd.start(env.ahb_agt.sequencer);
       if (rd.resp || rd.data != RST_ID)
         `uvm_error("SMOKE", $sformatf("ID read HRESP=%0b data=0x%08h, expected OKAY 0x%08h", rd.resp, rd.data, RST_ID))
     endtask
   ```
8. Then `tb/tests/bridge_rand_test.sv`: change the line
   ```systemverilog
     virtual task main_seq();
   ```
   to
   ```systemverilog
     task rand_axi4l();
   ```
   and after its `endtask` add:
   ```systemverilog
     virtual task main_seq();
       if (upstream_kind == UPSTREAM_AXI4L) rand_axi4l();
       else                                 rand_ahb();
     endtask

     task rand_ahb();
       ahb_rand_seq seq = ahb_rand_seq::type_id::create("seq");
       seq.n_items = n_items;
       seq.addr_lo = APB_BASE;                       // the whole window: holes, memory, reserved
       seq.addr_hi = APB_BASE + RSVD_HI;
       seq.alt_lo  = APB_BASE + REG_LO;              // and the register region, which is too small to hit by chance
       seq.alt_hi  = APB_BASE + REG_HI;
       seq.pct_alt = 20;
       seq.start(env.ahb_agt.sequencer);
     endtask
   ```
   `bridge_wait_test` extends `bridge_rand_test` and inherits this `main_seq`, so it needs nothing. `bridge_err_test`, `bridge_b2b_test` and `bridge_passive_apb_test` have their own `main_seq` and get their AHB branches in steps 5.10 and 5.11, right before they are run on this top.
9. In `tb/tests/bridge_test_pkg.sv` uncomment the line `// Phase 5: import ahb_pkg::*;` (remove the `// Phase 5: ` prefix).
10. In `flist/tb_axi4l_bridge.f` add three lines: `+incdir+tb/ahb` directly after `+incdir+tb/axi4l`, `tb/ahb/ahb_if.sv` directly after `tb/axi4l/axi4l_if.sv`, and `tb/ahb/ahb_pkg.sv` directly after `tb/axi4l/axi4l_pkg.sv`. From this step on `bridge_env_pkg` and `bridge_test_pkg` import `ahb_pkg` and the base test names `virtual ahb_if`, so the AXI top compiles them too; `ahb_if` is never instantiated there, exactly as `axi4l_if` is not in `tb_ahb_bridge`.
11. Replace the whole of `tb/top/tb_ahb_bridge.sv` with the real top:
    ```systemverilog
    module tb_ahb_bridge;
      import uvm_pkg::*;
      `include "uvm_macros.svh"
      import bridge_map_pkg::*;
      import bridge_env_pkg::*;      // upstream_kind_e for the config db
      import bridge_test_pkg::*;     // compiles the tests so the factory knows them

    `ifndef APB_MEM_WS
      `define APB_MEM_WS 0
    `endif

      clk_rst_if clk_rst ();
      ahb_if     ahb_vif (.HCLK(clk_rst.clk), .HRESETn(clk_rst.rst_n));
      apb_if     apb_vif (.PCLK(clk_rst.clk), .PRESETn(clk_rst.rst_n));

      // The two lines an interconnect would provide: the address decoder (one Subordinate owning the 4 KB
      // window) and the ready multiplexor, which with one Subordinate is a wire.
      assign ahb_vif.HSEL   = bridge_map_pkg::in_window(ahb_vif.HADDR);
      assign ahb_vif.HREADY = ahb_vif.HREADYOUT;

      ahb_to_apb_bridge u_dut (
        .HCLK(clk_rst.clk), .HRESETn(clk_rst.rst_n),
        .HSEL(ahb_vif.HSEL), .HADDR(ahb_vif.HADDR), .HTRANS(ahb_vif.HTRANS), .HWRITE(ahb_vif.HWRITE),
        .HSIZE(ahb_vif.HSIZE), .HBURST(ahb_vif.HBURST), .HPROT(ahb_vif.HPROT), .HREADY(ahb_vif.HREADY),
        .HWDATA(ahb_vif.HWDATA), .HRDATA(ahb_vif.HRDATA), .HREADYOUT(ahb_vif.HREADYOUT), .HRESP(ahb_vif.HRESP),
        .PSEL(apb_vif.PSEL), .PENABLE(apb_vif.PENABLE), .PWRITE(apb_vif.PWRITE), .PADDR(apb_vif.PADDR),
        .PWDATA(apb_vif.PWDATA), .PSTRB(apb_vif.PSTRB), .PPROT(apb_vif.PPROT),
        .PRDATA(apb_vif.PRDATA), .PREADY(apb_vif.PREADY), .PSLVERR(apb_vif.PSLVERR)
      );

    `ifdef USE_RTL_COMPLETER
      // Your Phase 2 memory answers the APB side; the APB agent is then passive (step 5.11).
      apb_mem_completer #(.WAIT_STATES(`APB_MEM_WS)) u_mem (
        .PCLK(clk_rst.clk), .PRESETn(clk_rst.rst_n),
        .PSEL(apb_vif.PSEL), .PENABLE(apb_vif.PENABLE), .PWRITE(apb_vif.PWRITE), .PADDR(apb_vif.PADDR),
        .PWDATA(apb_vif.PWDATA), .PSTRB(apb_vif.PSTRB), .PPROT(apb_vif.PPROT),
        .PREADY(apb_vif.PREADY), .PRDATA(apb_vif.PRDATA), .PSLVERR(apb_vif.PSLVERR)
      );
    `endif

      // step 5.9: bind module instance

      initial begin
        uvm_config_db#(virtual clk_rst_if)::set(null, "uvm_test_top", "clk_rst_vif", clk_rst);
        uvm_config_db#(virtual ahb_if)::set(null, "uvm_test_top", "ahb_vif", ahb_vif);
        uvm_config_db#(virtual apb_if)::set(null, "uvm_test_top", "apb_vif", apb_vif);
        uvm_config_db#(upstream_kind_e)::set(null, "uvm_test_top", "upstream_kind", UPSTREAM_AHB);
    `ifdef USE_RTL_COMPLETER
        uvm_config_db#(bit)::set(null, "uvm_test_top", "apb_passive", 1'b1);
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
    Compare it with `tb_axi4l_bridge.sv`: the interface, the DUT instance, one config db line and the two `assign` lines differ; nothing else. The test name alone still selects the traffic.
12. In `flist/tb_ahb_bridge.f` uncomment the `tb/env/bridge_env_pkg.sv` and `tb/tests/bridge_test_pkg.sv` lines.
13. The smoke test, then the random test on three seeds (the first command builds, `make run` reuses the binary):
    ```bash
    make sim TOP=tb_ahb_bridge TEST=bridge_smoke_test
    ```
    ```bash
    make run TOP=tb_ahb_bridge TEST=bridge_rand_test PLUSARGS="+n_items=200"
    ```
    ```bash
    make run TOP=tb_ahb_bridge TEST=bridge_rand_test SEED=2 PLUSARGS="+n_items=200"
    ```
    ```bash
    make run TOP=tb_ahb_bridge TEST=bridge_rand_test SEED=3 PLUSARGS="+n_items=200" VERB=UVM_HIGH
    ```
    In the third log find an `AHB_MON` line with `size=0` or `size=1` and the `APB_MON` line just before it: the AHB side has no strobes, the APB side has exactly the lanes of the table (a `size=1` transfer whose address ends in `2`, `6`, `a` or `e` shows `strb=1100`), and the `SB_MATCH` line after them says the scoreboard agreed.
14. The three register tests of Phase 4, unchanged, now through the AHB bridge and the `ahb_reg_adapter`:
    ```bash
    make run TOP=tb_ahb_bridge TEST=bridge_reg_hw_reset_test
    ```
    ```bash
    make run TOP=tb_ahb_bridge TEST=bridge_reg_bitbash_test
    ```
    ```bash
    make run TOP=tb_ahb_bridge TEST=bridge_reg_access_test
    ```
    ```bash
    make run TOP=tb_ahb_bridge TEST=bridge_reg_access_test SEED=2 PLUSARGS="+max_wait=4"
    ```
15. Look at the address phase and the data phase in Surfer:
    ```bash
    make sim TOP=tb_ahb_bridge TEST=bridge_smoke_test WAVES=1
    ```
    ```bash
    make waves TOP=tb_ahb_bridge TEST=bridge_smoke_test
    ```
    Press Space and enter `scope_add tb_ahb_bridge.ahb_vif`, then Space and `scope_add tb_ahb_bridge.apb_vif`, then Shift+F. Find the first write after reset: `HTRANS` is `2` for exactly one cycle with `HADDR = 40000400` and `HWRITE = 1`, and `HREADY` is high in that cycle (the address phase, accepted at its end). In the next cycle `HTRANS` is back to `0`, `HWDATA` shows `CAFEF00D` and `HREADYOUT` has dropped: the data phase has started. Count the cycles with `HREADYOUT` low: four. Inside them `PSEL` rises in the second one (SETUP), `PENABLE` in the third (ACCESS) with `PREADY` high in the same cycle, and `HREADYOUT` is high again in the fifth data-phase cycle. Then find the read of the same address: `HRDATA = CAFEF00D` in the cycle where `HREADYOUT` is high, and `PRDATA = CAFEF00D` two cycles earlier.

**Check:** the smoke log contains the topology: `ahb_agt` with `coverage`, `driver`, `monitor` and `sequencer` under it, `apb_agt` with `cmp_driver`, `coverage` and `monitor`, plus `ahb_conv`, `scoreboard` and `predictor` (no `axi4l_agt`); an `AHB_AGENT` line with `config: is_active=UVM_ACTIVE has_coverage=1 pipelined=0`; the `SMOKE` line `read back 0xcafef00d as expected`; `SB_SUMMARY ... upstream=3 apb=3 matches=3 mismatches=0`; `UVM_ERROR :    0`; `=== TEST PASSED ===`. The three random runs end with `200 items sent, 200 completed`, `SB_SUMMARY ... upstream=200 apb=200 matches=200 mismatches=0` and `=== TEST PASSED ===`, with no line carrying the id `RegModel`. The register runs pass exactly as they did on the AXI top in Phase 4: `upstream=7 apb=7` for the reset test, `upstream=896 apb=896` for the bit bash, `upstream=25 apb=25` and eight `REG_ACCESS ... as expected` lines for the access test, and no `AHB_ADAPTER` warning anywhere. In Surfer you counted four cycles of `HREADYOUT` low per transfer.

If it fails: `ROADMAP.md` section 6 applies. The mistakes specific to this step: the `ahb_vif` config db get failing because the top's key and the test's key differ (fatal at build); `set_sequencer` still called with `axi4l_agt.sequencer` on this top (a null handle, so `REG_NULL_SQR` or a crash in `connect_phase`); a `main_seq` dispatcher typo that still runs the AXI task (a null-object crash on `env.axi4l_agt`); a run that ends with `PH_TIMEOUT` with the first `AHB_MON` line missing (the driver's address phase never accepted: check the two `assign` lines in the top). If the build stops with a `%Error` that names `axi4l_if` (the `virtual axi4l_if` type of a never-instantiated interface), add one unconnected instance to `tb/top/tb_ahb_bridge.sv` next to the other interfaces, `axi4l_if unused_axi4l_vif (.ACLK(1'b0), .ARESETn(1'b0));`, and the mirror `ahb_if unused_ahb_vif (.HCLK(1'b0), .HRESETn(1'b0));` to `tb/top/tb_axi4l_bridge.sv`, then report it: the config db never hands these instances to anyone.

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add ahb_to_bus_txn and ahb_reg_adapter, the AHB branch of bridge_env and bridge_base_test, the real tb_ahb_bridge top; shared tests pass on the AHB bridge"
```

**Report:** the complete `sim.log` of the smoke run, the `SB_SUMMARY` and banner lines of the three random runs and the four register runs, and the three log lines of item 13 (`APB_MON`, `AHB_MON`, `SB_MATCH` of one byte or halfword write).

- [ ] 5.8 done

---
### Step 5.9: The AHB checker, the bind module, and seeing it fail

**Goal:** `ahb_sva` with every rule of the spec section 8.10, bound into the bridge from outside next to the APB checker, two `checker alive` lines in every log, and proof that the checker fires on two real mistakes.

**Read:** spec section 8.10 (the `ahb_sva` table and the bind modules) and 7.4; SVA note, the sections on bookkeeping inside a checker, on reset-behavior rules without `disable iff`, and on attaching a checker with bind; AHB note, the section on the AHB checker (what "AHB pipelining" means in this project).

**Do:**

1. Create `tb/sva/ahb_sva.sv`. The port list holds only the bridge signals the rules read, and it includes three APB ports, because the lockstep rule counts completed APB transfers on the far side of the bridge:
   ```systemverilog
   // AHB-Lite protocol checker for ahb_to_apb_bridge (IHI 0033C 3.1, 3.7, 4.2, 5.1.3, 6.1.1, 7.1.2).
   // Bound by module name, so the port names are the bridge's port names exactly. It sees both sides
   // of the bridge: the AHB ports for the protocol rules and the APB ports for the lockstep rule.
   module ahb_sva #(
     parameter int MAX_WAIT_AHB = bridge_map_pkg::MAX_APB_WAIT_STATES + 8   // testbench bound, not a protocol rule
   ) (
     input logic        HCLK,
     input logic        HRESETn,
     input logic        HSEL,
     input logic [31:0] HADDR,
     input logic [1:0]  HTRANS,
     input logic        HWRITE,
     input logic [2:0]  HSIZE,
     input logic [31:0] HWDATA,
     input logic        HREADY,
     input logic        HREADYOUT,
     input logic        HRESP,
     input logic        PSEL,
     input logic        PENABLE,
     input logic        PREADY
   );
     import uvm_pkg::*;
     `include "uvm_macros.svh"

     initial $display("checker alive: %m");

     // Bookkeeping. accepted and dphase_write describe the transfer in its data phase; they change only
     // at HREADY-high edges, because only those edges accept an address phase. acc_cnt counts accepted
     // AHB address phases, apb_cnt counts completed APB transfers on the bridge's APB side.
     logic accepted;
     logic dphase_write;
     int   acc_cnt;
     int   apb_cnt;

     always_ff @(posedge HCLK or negedge HRESETn) begin
       if (!HRESETn) begin
         accepted     <= 1'b0;
         dphase_write <= 1'b0;
         acc_cnt      <= 0;
         apb_cnt      <= 0;
       end else begin
         if (HREADY) begin
           accepted     <= HSEL && HTRANS[1];
           dphase_write <= HSEL && HTRANS[1] && HWRITE;
         end
         if (HSEL && HREADY && HTRANS[1])  acc_cnt <= acc_cnt + 1;
         if (PSEL && PENABLE && PREADY)    apb_cnt <= apb_cnt + 1;
       end
     end

     // Protocol rules (disabled during reset)

     // 3.7.1, 3.7.2: a real address phase held under wait does not change. The first ERROR cycle is
     // exempt (HRESP in the antecedent): the Manager may change the address to cancel the next transfer.
     a_ahb_addr_stable_when_wait: assert property (@(posedge HCLK) disable iff (!HRESETn)
         (!HREADY && !HRESP && HSEL && HTRANS[1]) |-> ##1 ($stable(HADDR) && $stable(HTRANS) && $stable(HWRITE) && $stable(HSIZE)))
       else `uvm_error("AHB_SVA", $sformatf("%m a_ahb_addr_stable_when_wait: address phase changed while HREADY was low (HADDR=0x%08h HTRANS=%b)", $sampled(HADDR), $sampled(HTRANS)))

     // 6.1.1: write data held until HREADY is high
     a_ahb_hwdata_stable_when_wait: assert property (@(posedge HCLK) disable iff (!HRESETn)
         (!HREADY && dphase_write) |-> ##1 $stable(HWDATA))
       else `uvm_error("AHB_SVA", $sformatf("%m a_ahb_hwdata_stable_when_wait: HWDATA changed while HREADY was low (HWDATA=0x%08h)", $sampled(HWDATA)))

     // Table 3-1: IDLE and BUSY get a zero-wait OKAY in their data phase
     a_ahb_idle_busy_zero_wait: assert property (@(posedge HCLK) disable iff (!HRESETn)
         (HSEL && HREADY && !HTRANS[1]) |-> ##1 (HREADYOUT && !HRESP))
       else `uvm_error("AHB_SVA", $sformatf("%m a_ahb_idle_busy_zero_wait: IDLE/BUSY answered with HREADYOUT=%0b HRESP=%0b", $sampled(HREADYOUT), $sampled(HRESP)))

     // 5.1.3: the two-cycle ERROR response, three rules that together force exactly two cycles
     a_ahb_error_first_cycle_ready_low: assert property (@(posedge HCLK) disable iff (!HRESETn)
         $rose(HRESP) |-> !HREADYOUT)
       else `uvm_error("AHB_SVA", $sformatf("%m a_ahb_error_first_cycle_ready_low: HRESP rose with HREADYOUT=%0b (single-cycle ERROR)", $sampled(HREADYOUT)))

     a_ahb_error_two_cycles: assert property (@(posedge HCLK) disable iff (!HRESETn)
         (HRESP && !HREADYOUT) |-> ##1 (HRESP && HREADYOUT))
       else `uvm_error("AHB_SVA", $sformatf("%m a_ahb_error_two_cycles: HRESP=%0b HREADYOUT=%0b after the first ERROR cycle", $sampled(HRESP), $sampled(HREADYOUT)))

     a_ahb_error_ends: assert property (@(posedge HCLK) disable iff (!HRESETn)
         (HRESP && HREADYOUT) |-> ##1 !HRESP)
       else `uvm_error("AHB_SVA", $sformatf("%m a_ahb_error_ends: HRESP still %0b after the second ERROR cycle", $sampled(HRESP)))

     // 3.1, 4.2: every accepted address phase produces exactly one APB transfer, and never a second one
     // in flight. Counting APB completions is what lets this rule fail on a bridge that captures while
     // HREADY is low: it then issues APB transfers that no accepted phase asked for.
     a_ahb_pipelining_lockstep: assert property (@(posedge HCLK) disable iff (!HRESETn)
         (acc_cnt - apb_cnt) inside {0, 1})
       else `uvm_error("AHB_SVA", $sformatf("%m a_ahb_pipelining_lockstep: accepted=%0d APB completed=%0d", $sampled(acc_cnt), $sampled(apb_cnt)))

     // Testbench rule: a data phase ends within MAX_WAIT_AHB cycles
     a_ahb_bounded_wait: assert property (@(posedge HCLK) disable iff (!HRESETn)
         (accepted && !HREADYOUT) |-> ##[1:MAX_WAIT_AHB] HREADYOUT)
       else `uvm_error("AHB_SVA", $sformatf("%m a_ahb_bounded_wait: no HREADYOUT within %0d cycles (testbench rule)", MAX_WAIT_AHB))

     // Reset rules (no disable iff: they are about reset itself). 7.1.2.

     a_ahb_readyout_high_in_reset: assert property (@(posedge HCLK)
         !HRESETn |-> HREADYOUT)
       else `uvm_error("AHB_SVA", $sformatf("%m a_ahb_readyout_high_in_reset: HREADYOUT=%0b during reset", $sampled(HREADYOUT)))

     a_ahb_htrans_idle_in_reset: assert property (@(posedge HCLK)
         !HRESETn |-> (HTRANS == 2'b00))
       else `uvm_error("AHB_SVA", $sformatf("%m a_ahb_htrans_idle_in_reset: HTRANS=%b during reset (the agent must drive IDLE)", $sampled(HTRANS)))

     // Covers (counted with --coverage-user)

     c_ahb_back_to_back: cover property (@(posedge HCLK) disable iff (!HRESETn)
         (accepted && HREADY && HSEL && HTRANS[1]));          // accepted at the edge that completes a data phase
     c_ahb_wait_states: cover property (@(posedge HCLK) disable iff (!HRESETn)
         (accepted && !HREADYOUT));
     c_ahb_error: cover property (@(posedge HCLK) disable iff (!HRESETn)
         (HRESP && !HREADYOUT) ##1 (HRESP && HREADYOUT));
     c_ahb_byte: cover property (@(posedge HCLK) disable iff (!HRESETn)
         (HSEL && HREADY && HTRANS[1] && HSIZE == 3'b000));
     c_ahb_halfword: cover property (@(posedge HCLK) disable iff (!HRESETn)
         (HSEL && HREADY && HTRANS[1] && HSIZE == 3'b001));
   endmodule
   ```
   Why `accepted` changes only at HREADY-high edges: between two such edges the same transfer is in its data phase, so the flag describes that transfer for the whole stall. Why the lockstep rule compares against APB completions and not against `HREADYOUT`: the difference between accepted address phases and finished AHB data phases is the bridge's own busy flag, 0 or 1 by construction, and a rule built on it could never fail; the APB side is independent evidence of what the bridge actually did.
2. Create `tb/sva/tb_ahb_bridge_binds.sv`:
   ```systemverilog
   // Attaches the checkers to the design by module name: every apb_requester (there is one inside
   // the bridge) gets an apb_sva, every ahb_to_apb_bridge gets an ahb_sva. The RTL files are not edited.
   module tb_ahb_bridge_binds;
     bind apb_requester     apb_sva u_apb_sva (.*);
     bind ahb_to_apb_bridge ahb_sva u_ahb_sva (.*);
   endmodule
   ```
   `(.*)` connects each checker port to the bridge signal of the same name; `HBURST`, `HPROT`, `HRDATA` and the other APB ports have no checker port and stay unconnected. The same `apb_sva` of Phase 2 now watches the requester inside the second bridge, which is the "one shared checker" of the spec section 0.
3. In `tb/top/tb_ahb_bridge.sv` replace the line `// step 5.9: bind module instance` with:
   ```systemverilog
     tb_ahb_bridge_binds u_binds ();
   ```
4. In `flist/tb_ahb_bridge.f` uncomment the three lines `tb/sva/apb_sva.sv`, `tb/sva/ahb_sva.sv` and `tb/sva/tb_ahb_bridge_binds.sv` (they stay in that order, after the test package and before the top).
5. ```bash
   make sim TOP=tb_ahb_bridge TEST=bridge_smoke_test
   ```
   ```bash
   make run TOP=tb_ahb_bridge TEST=bridge_rand_test SEED=4 PLUSARGS="+n_items=200"
   ```
   ```bash
   grep "checker alive" sim/runs/tb_ahb_bridge/bridge_smoke_test/seed_1/sim.log
   ```
   Both runs must still pass, and the grep must print exactly two lines: `checker alive: tb_ahb_bridge.u_dut.u_apb_requester.u_apb_sva` and `checker alive: tb_ahb_bridge.u_dut.u_ahb_sva`.
6. Prove the covers are reachable: run the random test with coverage and look at the report, using the `verilator_coverage` command of step 2.10 on `sim/runs/tb_ahb_bridge/bridge_rand_test/seed_4/coverage.dat`:
   ```bash
   make sim TOP=tb_ahb_bridge TEST=bridge_rand_test SEED=4 COV=1 PLUSARGS="+n_items=200"
   ```
   ```bash
   verilator_coverage --annotate-min 1 --report summary,hier sim/runs/tb_ahb_bridge/bridge_rand_test/seed_4/coverage.dat
   ```
   The covers appear as rows named `tb_ahb_bridge.u_dut.u_ahb_sva.c_ahb_...`. `c_ahb_wait_states`, `c_ahb_error` (holes and the reserved region produce errors), `c_ahb_byte` and `c_ahb_halfword` must show `1/1`. `c_ahb_back_to_back` shows `0/1`: the non-pipelined driver never accepts an address phase at a completing edge. Step 5.10 fills it.
7. First sabotage, in the bridge: skip the first ERROR cycle. In `rtl/ahb_to_apb_bridge.sv` change the line
   ```systemverilog
         WAIT:    if (rsp_valid) state_n = rsp_slverr ? ERR1 : DONE;
   ```
   to
   ```systemverilog
         WAIT:    if (rsp_valid) state_n = rsp_slverr ? ERR2 : DONE;
   ```
   so that an ERROR is a single cycle with `HRESP` and `HREADYOUT` both high. Run the random test, whose holes produce errors:
   ```bash
   make sim TOP=tb_ahb_bridge TEST=bridge_rand_test SEED=4 PLUSARGS="+n_items=200"
   ```
   At the first errored transfer `a_ahb_error_first_cycle_ready_low` fires: `UVM_ERROR ... [AHB_SVA] tb_ahb_bridge.u_dut.u_ahb_sva.a_ahb_error_first_cycle_ready_low a_ahb_error_first_cycle_ready_low: HRESP rose with HREADYOUT=1 (single-cycle ERROR)`. Notice what does not fire: the driver and the monitor both sample `HRESP = 1` at the single completing edge, the converter reports `resp_err = 1`, the APB monitor reports `slverr = 1`, and the scoreboard is content. A protocol-shape bug is invisible to a data checker; only the assertion sees it. After ten errors the quit count set by the base test stops the run without a banner, exactly as in step 4.8.
8. Undo and rerun:
   ```bash
   git checkout -- rtl/ahb_to_apb_bridge.sv
   ```
   ```bash
   make sim TOP=tb_ahb_bridge TEST=bridge_rand_test SEED=4 PLUSARGS="+n_items=200"
   ```
9. Second sabotage: `HREADYOUT` low during reset. In `rtl/ahb_to_apb_bridge.sv` change the line
   ```systemverilog
     assign HREADYOUT = free;                        // IDLE, DONE, ERR2: the transfer in the data phase completes
   ```
   to
   ```systemverilog
     assign HREADYOUT = free && HRESETn;             // IDLE, DONE, ERR2: the transfer in the data phase completes
   ```
   and run the smoke test:
   ```bash
   make sim TOP=tb_ahb_bridge TEST=bridge_smoke_test
   ```
   `a_ahb_readyout_high_in_reset` fires at every rising edge while `rst_n` is low, five or six times for `apply_reset(5)`: `UVM_ERROR ... [AHB_SVA] ... a_ahb_readyout_high_in_reset: HREADYOUT=0 during reset`. The traffic afterwards is fine (the bridge is correct once reset is released), so the `SMOKE` and `SB_SUMMARY` lines look normal, and only the error count turns the banner into `=== TEST FAILED ===`. This is the rule that `disable iff` would have switched off, which is why the two reset rules have none.
10. Undo and rerun:
    ```bash
    git checkout -- rtl/ahb_to_apb_bridge.sv
    ```
    ```bash
    make sim TOP=tb_ahb_bridge TEST=bridge_smoke_test
    ```

**Check:** the final smoke and random runs pass with two `checker alive` lines each and `git status --short` shows no change under `rtl/`; item 7 produced `UVM_ERROR` lines with the id `AHB_SVA` whose text contains `a_ahb_error_first_cycle_ready_low` and no `SB_` error; item 9 produced `UVM_ERROR` lines with the id `AHB_SVA` whose text contains `a_ahb_readyout_high_in_reset`; the coverage report of item 6 shows four `c_ahb_*` covers hit and `c_ahb_back_to_back` not yet.

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add ahb_sva and tb_ahb_bridge_binds; bind both checkers into the AHB bridge"
```

**Report:** the two `checker alive` lines, the first three `UVM_ERROR` lines of item 7 and of item 9, the cover rows of the coverage report, and the summary of the final passing smoke run.

- [ ] 5.9 done

---

### Step 5.10: Pipelined mode, the pipeline test, back-to-back on the AHB top

**Goal:** the driver's second mode, in which the next address phase overlaps the current data phase; `ahb_pipeline_test`; `bridge_b2b_test` running on the AHB top; `c_ahb_back_to_back` and `cg_ahb.cp_gap.b2b` hit; the lockstep rule exercised on real pipelined traffic and then seen failing.

**Read:** spec section 8.5 (the `pipelined = 1` paragraph) and 10 (the `bridge_b2b_test` and `ahb_pipeline_test` rows); AHB note, the sections on the pipelined driver, on what "AHB pipelining" means in this project, and the first two pitfalls; UVM note, the section on the sequencer handshake (why `item_done` releases `finish_item`).

**Do:**

1. In `tb/ahb/ahb_manager_driver.sv`, three edits. After the line
   ```systemverilog
     virtual ahb_if vif;
   ```
   add the three handles the pipelined mode shares between its two stages:
   ```systemverilog

     // pipelined mode: the item taken from the sequencer whose item_done has not been called yet, the item
     // whose address phase is on the bus, and the item in its data phase
     ahb_seq_item fetched;
     ahb_seq_item ap;
     ahb_seq_item dp;
   ```
   In `run_phase`, replace the two lines
   ```systemverilog
       if (cfg.pipelined) `uvm_fatal("CFG", "ahb_manager_driver: pipelined mode arrives in step 5.10")
       run_serial();
   ```
   with
   ```systemverilog
       if (cfg.pipelined) run_pipelined();
       else               run_serial();
   ```
   And after the `endtask` of `run_serial` add the three tasks of the pipelined mode:
   ```systemverilog

     // Pipelined mode: two stages run at once. fetch_stage takes items from the sequencer and presents each
     // address phase as soon as it has one; clock_stage watches every edge, moves an accepted item into its
     // data phase (and calls item_done then), and completes the data phase at the next HREADY-high edge.
     // A reset kills both; afterwards the items in flight are marked aborted and the handshake of an item that
     // was fetched but not yet accepted is completed, so no sequence is left waiting in finish_item.
     task run_pipelined();
       forever begin
         wait_for_reset_release();
         fetched = null;
         ap      = null;
         dp      = null;
         fork
           fetch_stage();
           clock_stage();
           @(negedge vif.HRESETn);
         join_any
         disable fork;
         drive_idle();
         if (dp != null) begin
           dp.aborted = 1'b1;                 // its item_done was already called: the sequence has moved on
           dp = null;
         end
         if (fetched != null) begin
           fetched.aborted = 1'b1;
           seq_item_port.item_done();         // never leave a sequence waiting in finish_item
           fetched = null;
           ap      = null;
         end
       end
     endtask

     // Address stage. HTRANS goes to IDLE before the blocking get_next_item; when an item is ready at once,
     // the NONSEQ written by present() lands in the same time step and wins, so consecutive transfers show
     // NONSEQ in consecutive accepted cycles. While the item waits for HREADY nothing here touches the bus.
     task fetch_stage();
       ahb_seq_item it;
       forever begin
         vif.HTRANS <= 2'b00;                           // IDLE while nothing is presented
         seq_item_port.get_next_item(it);
         fetched    = it;
         it.aborted = 1'b0;
         repeat (it.idle_cycles) @(posedge vif.HCLK);   // optional gap; HTRANS stays IDLE meanwhile
         it.start_time = $time;
         present(it);
         ap = it;
         wait (ap == null);                             // clock_stage clears it at the accepting edge
       end
     endtask

     // Data stage, one edge at a time. At an HREADY-high edge the data phase in flight completes and the
     // address phase on the bus is accepted, in that order; at an HREADY-low edge the data phase waits.
     task clock_stage();
       forever begin
         @(posedge vif.HCLK);
         if (vif.HREADY) begin
           if (dp != null) begin                        // the edge that just passed completed dp's data phase
             dp.rdata    = vif.HRDATA;
             dp.resp     = vif.HRESP;
             dp.end_time = $time;
             `uvm_info("AHB_DRV", dp.convert2string(), UVM_HIGH)
             dp = null;
           end
           if (ap != null && ap.start_time < $time) begin   // accepted ap's address phase (presented at an earlier edge): its data phase starts now
             dp = ap;
             dp.wait_states = 0;
             vif.HWDATA <= dp.write ? dp.wdata : 32'h0; // valid in the first data-phase cycle, held until HREADY
             fetched = null;
             seq_item_port.item_done();                 // the sequencer may hand out the next item now
             ap = null;                                 // last: this wakes fetch_stage, and the handshake is complete
           end
         end else if (dp != null) begin
           dp.wait_states++;
         end
       end
     endtask
   ```
   Four consequences to understand, because they shape every pipelined test. First, `item_done` is called at the accepting edge, not at completion: the sequencer hands out the next item only after `item_done`, and the driver needs that item in the very next cycle to present its address phase during the data phase that just started; `finish_item` therefore returns before `rdata` and `resp` exist, and they are written into the same item object later, when the data phase completes. A sequence in pipelined mode must not read `rdata` or `resp`; the scoreboard checks the data from the monitors. Second, that is also why the register adapter is never used with `pipelined = 1`: the map calls `bus2reg` on the item right after `finish_item`, which here is before the response exists, and every register read would see zeros; the environment warns when both are combined. Third, the order inside `clock_stage` matters twice: completion before acceptance at a back-to-back edge, and `item_done` before `ap = null`, so that when `fetch_stage` wakes and calls `get_next_item` the previous handshake is already closed (the library reports "Get_next_item called twice without item_done" otherwise). Fourth, the guard `ap.start_time < $time` in `clock_stage`: when an item follows an idle gap, `fetch_stage` and `clock_stage` wake at the same edge and the language fixes no order between them; without the guard, `clock_stage` running second would treat an address phase that `present()` only scheduled for the coming cycle as already accepted, call `item_done`, and `fetch_stage` would then drive `HTRANS` back to IDLE in the same time step, so the bridge would never see the transfer. An item presented in this time step is first sampled at the next edge, which is when the guard lets it through.
2. Create `tb/tests/ahb_pipeline_test.sv`:
   ```systemverilog
   // The hardest path of the AHB bridge: pipelined driver, no idle cycles, mixed sizes and lanes, random APB
   // wait states 0 to 4, traffic over the whole window. The lockstep rule of ahb_sva runs on every edge of it.
   class ahb_pipeline_test extends bridge_base_test;
     `uvm_component_utils(ahb_pipeline_test)

     function new(string name, uvm_component parent);
       super.new(name, parent);
     endfunction

     function void build_phase(uvm_phase phase);
       pipelined = 1;
       max_wait  = 4;
       super.build_phase(phase);
     endfunction

     virtual task main_seq();
       ahb_rand_seq seq = ahb_rand_seq::type_id::create("seq");
       if (upstream_kind != UPSTREAM_AHB)
         `uvm_fatal("TEST", "ahb_pipeline_test runs on tb_ahb_bridge only")
       seq.n_items  = n_items;
       seq.addr_lo  = APB_BASE;
       seq.addr_hi  = APB_BASE + RSVD_HI;
       seq.alt_lo   = APB_BASE + REG_LO;
       seq.alt_hi   = APB_BASE + REG_HI;
       seq.pct_alt  = 20;
       seq.max_idle = 0;                             // back to back: every address phase accepted at a completing edge
       seq.start(env.ahb_agt.sequencer);
     endtask
   endclass
   ```
3. `bridge_b2b_test` on the AHB top means `pipelined = 1` with no idle cycles (spec section 10). In `tb/tests/bridge_b2b_test.sv`, after the constructor's `endfunction` add
   ```systemverilog

     function void build_phase(uvm_phase phase);
       pipelined = 1;                 // AHB top: the next address phase overlaps the current data phase; no effect on AXI
       super.build_phase(phase);
     endfunction
   ```
   then change the line
   ```systemverilog
     virtual task main_seq();
   ```
   to
   ```systemverilog
     task b2b_axi4l();
   ```
   and after its `endtask` add:
   ```systemverilog
     virtual task main_seq();
       if (upstream_kind == UPSTREAM_AXI4L) b2b_axi4l();
       else                                 b2b_ahb();
     endtask

     task b2b_ahb();
       ahb_rand_seq seq = ahb_rand_seq::type_id::create("seq");
       seq.n_items  = n_items;
       seq.addr_lo  = APB_BASE;
       seq.addr_hi  = APB_BASE + RSVD_HI;
       seq.alt_lo   = APB_BASE + REG_LO;
       seq.alt_hi   = APB_BASE + REG_HI;
       seq.pct_alt  = 20;
       seq.max_idle = 0;
       seq.start(env.ahb_agt.sequencer);
     endtask
   ```
4. In `tb/tests/bridge_test_pkg.sv`, after the line `` `include "bridge_passive_apb_test.sv" `` add
   ```systemverilog
     `include "ahb_pipeline_test.sv"
   ```
5. Pipelined traffic, three seeds, the second at `UVM_HIGH`:
   ```bash
   make sim TOP=tb_ahb_bridge TEST=ahb_pipeline_test PLUSARGS="+n_items=300"
   ```
   ```bash
   make run TOP=tb_ahb_bridge TEST=ahb_pipeline_test SEED=2 PLUSARGS="+n_items=300" VERB=UVM_HIGH
   ```
   ```bash
   make run TOP=tb_ahb_bridge TEST=bridge_b2b_test PLUSARGS="+n_items=300"
   ```
   In the `UVM_HIGH` log the `AHB_MON` lines say `idle=0` for almost every transfer, and the `AHB_DRV` lines now appear at completion, in the same time step as the `AHB_MON` line of the same transfer (just before or just after it: both processes wake at the same edge, and the language fixes no order between them), because the driver writes the response into the item only then.
6. Coverage of the pipelined run:
   ```bash
   make sim TOP=tb_ahb_bridge TEST=ahb_pipeline_test SEED=3 COV=1 PLUSARGS="+n_items=300"
   ```
   ```bash
   verilator_coverage --annotate-min 1 --report summary,hier sim/runs/tb_ahb_bridge/ahb_pipeline_test/seed_3/coverage.dat
   ```
   `c_ahb_back_to_back` now shows `1/1`, and in the `cg_ahb` rows `cp_gap.b2b`, `cp_size.byte_t`, `cp_size.half`, `cp_size.word`, `cp_lane.l0` to `l3`, `cp_wait.four`, `cp_wait.five` and `cp_wait.few` are hit. The lockstep rule has no row of its own: an assertion that holds is silent, and its evidence is the absence of `AHB_SVA` errors across hundreds of back-to-back acceptances, which the `c_ahb_back_to_back` count proves happened.
7. Look at real pipelining in Surfer:
   ```bash
   make sim TOP=tb_ahb_bridge TEST=ahb_pipeline_test SEED=3 WAVES=1 PLUSARGS="+n_items=20"
   ```
   ```bash
   make waves TOP=tb_ahb_bridge TEST=ahb_pipeline_test SEED=3
   ```
   Add `tb_ahb_bridge.ahb_vif` and `tb_ahb_bridge.apb_vif` as in step 5.8. `HTRANS` is `2` almost all the time now: while one transfer's data phase runs (`HREADYOUT` low), the next transfer's `HADDR` is already on the bus and held unchanged; `HWDATA` changes exactly in the cycles after `HREADYOUT` was high; and `PSEL` rises again one cycle after each completing edge, with no idle APB cycle between the APB transfers other than the bridge's own `REQ` cycle.
8. Third sabotage: a bridge that issues an APB transfer nobody asked for. In `rtl/ahb_to_apb_bridge.sv` change the line
   ```systemverilog
     assign req_valid = (state == REQ);
   ```
   to
   ```systemverilog
     assign req_valid = (state == REQ) || (state == DONE);
   ```
   so that every completed transfer is followed by a phantom APB transfer with the old address. Run:
   ```bash
   make sim TOP=tb_ahb_bridge TEST=ahb_pipeline_test PLUSARGS="+n_items=300"
   ```
   The first `UVM_ERROR` in the log carries the id `AHB_SVA` and the text `a_ahb_pipelining_lockstep: accepted=2 APB completed=3` (the two numbers may differ by run, the second is always one larger than the first): the APB side completed a transfer that no accepted address phase asked for. Scoreboard errors (`SB_FIELD_MISMATCH`, then `SB_EXTRA_APB` if the run reaches `check_phase`) follow, because the phantom transfers are paired with the wrong upstream transactions; the quit count stops the run after ten errors.
9. Undo and rerun:
   ```bash
   git checkout -- rtl/ahb_to_apb_bridge.sv
   ```
   ```bash
   make sim TOP=tb_ahb_bridge TEST=ahb_pipeline_test PLUSARGS="+n_items=300"
   ```
10. The AXI top is untouched by `pipelined = 1`: its driver never reads the knob, and `bridge_b2b_test` now sets it on both tops. Run the AXI back-to-back test once to be sure (`make sim`, because a shared test file changed):
    ```bash
    make sim TOP=tb_axi4l_bridge TEST=bridge_b2b_test PLUSARGS="+n_items=200"
    ```

**Check:** the three runs of item 5 and the coverage run of item 6 print `300 items sent, 300 completed`, `SB_SUMMARY ... upstream=300 apb=300 matches=300 mismatches=0`, no `AHB_SVA` or `APB_SVA` error, and `=== TEST PASSED ===`; the coverage report shows `c_ahb_back_to_back` at `1/1` and `cp_gap.b2b` hit; the first error of item 8 names `a_ahb_pipelining_lockstep`; after item 9 the test passes again and `git status --short` shows no change under `rtl/`; the AXI run of item 10 still passes with `=== TEST PASSED ===`.

If a pipelined run ends with `PH_TIMEOUT`: the first `AHB_DRV` line tells you whether any transfer completed. None at all points at `clock_stage` never seeing `HREADY` high (the two `assign` lines in the top); a stop after the first item points at the handshake order in `clock_stage` (`item_done` must come before `ap = null`); a library error `Get_next_item called twice` points at the same place. If the build itself stops at `wait (ap == null);` with a `%Error-UNSUPPORTED` naming that line, replace the variable wait with a named event: add `event ap_taken;` under the three handles of item 1, write `-> ap_taken;` on the line directly after `ap = null;` in `clock_stage`, and replace `wait (ap == null);` in `fetch_stage` with `@ap_taken;` (`fetch_stage` reaches the `@` in the same time step in which it sets `ap`, and the trigger comes at a later edge, so no trigger is missed).

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add pipelined mode to ahb_manager_driver, ahb_pipeline_test, bridge_b2b_test on the AHB top"
```

**Report:** the `SB_SUMMARY` and banner lines of the runs of items 5 and 6, the `c_ahb_*` and `cg_ahb.cp_gap` rows of the coverage report, three consecutive `AHB_MON` lines of the `UVM_HIGH` run, and the first three `UVM_ERROR` lines of item 8.

- [ ] 5.10 done

---

### Step 5.11: The full matrix on the AHB top, changelog, pull request, tag v0.4.0

**Goal:** every test of the spec section 10 that exists so far passes on `tb_ahb_bridge` with several seeds, the AXI top still passes everything after this phase's edits to shared files, and the phase is merged and tagged.

**Read:** spec section 10 (every row marked "both bridges") and 11 (the `tb_ahb_bridge` column); git note, the sections on pull requests, on tags and releases, and on the changelog.

**Do:**

1. The two remaining Phase 3 tests get their AHB branch. In `tb/tests/bridge_err_test.sv` change the line
   ```systemverilog
     virtual task main_seq();
   ```
   to
   ```systemverilog
     task err_axi4l();
   ```
   and after its `endtask` add:
   ```systemverilog
     virtual task main_seq();
       if (upstream_kind == UPSTREAM_AXI4L) err_axi4l();
       else                                 err_ahb();
     endtask

     task err_ahb();
       ahb_rand_seq seq = ahb_rand_seq::type_id::create("seq");
       seq.n_items = n_items;
       seq.addr_lo = APB_BASE + HOLE_LO;             // holes, then memory, then reserved
       seq.addr_hi = APB_BASE + RSVD_HI;
       seq.alt_lo  = APB_BASE + RSVD_LO;             // extra weight on the reserved region
       seq.alt_hi  = APB_BASE + RSVD_HI;
       seq.pct_alt = 30;
       seq.start(env.ahb_agt.sequencer);
     endtask
   ```
2. In `tb/tests/bridge_passive_apb_test.sv` change the line
   ```systemverilog
     virtual task main_seq();
   ```
   to
   ```systemverilog
     task passive_axi4l();
   ```
   and after its `endtask` add:
   ```systemverilog
     virtual task main_seq();
       if (upstream_kind == UPSTREAM_AXI4L) passive_axi4l();
       else                                 passive_ahb();
     endtask

     task passive_ahb();
       ahb_rand_seq seq = ahb_rand_seq::type_id::create("seq");
       if (!apb_passive)
         `uvm_fatal("TEST", "bridge_passive_apb_test needs a build with DEFINES=+define+USE_RTL_COMPLETER")
       seq.n_items = n_items;
       seq.addr_lo = APB_BASE + MEM_LO;
       seq.addr_hi = APB_BASE + MEM_HI;
       seq.alt_lo  = APB_BASE + HOLE_LO;             // the RTL memory answers holes with PSLVERR
       seq.alt_hi  = APB_BASE + HOLE_HI;
       seq.pct_alt = 10;
       seq.start(env.ahb_agt.sequencer);
     endtask
   ```
   Byte and halfword transfers reach your Phase 2 memory here for the first time; it applies `PSTRB` lane by lane, so nothing changes for it.
3. Wait states and random idle `PREADY`, two seeds, then one run with coverage:
   ```bash
   make sim TOP=tb_ahb_bridge TEST=bridge_wait_test PLUSARGS="+n_items=200"
   ```
   ```bash
   make run TOP=tb_ahb_bridge TEST=bridge_wait_test SEED=2 PLUSARGS="+n_items=200"
   ```
   ```bash
   make sim TOP=tb_ahb_bridge TEST=bridge_wait_test SEED=3 COV=1 PLUSARGS="+n_items=300"
   ```
   In the coverage report of the third run (the `verilator_coverage` command of step 5.9 on this run's `coverage.dat`) `cg_ahb.cp_wait.many`, `cg_apb.cp_wait.many`, `c_apb_pready_high_in_setup` and `c_apb_read_waited` must be hit.
4. Errors, two seeds, the second at `UVM_HIGH`:
   ```bash
   make run TOP=tb_ahb_bridge TEST=bridge_err_test PLUSARGS="+n_items=200"
   ```
   ```bash
   make run TOP=tb_ahb_bridge TEST=bridge_err_test SEED=2 PLUSARGS="+n_items=200" VERB=UVM_HIGH
   ```
   In the second log find an `APB_MON` line with `slverr=1`, the `AHB_MON` line of the same transfer with `resp=1` and `waits=5`, and confirm that no `SB_` error follows: the scoreboard saw the error on both sides and skipped the data checks, and the two-cycle response cost one wait state more than an OKAY.
5. Back to back, a second seed; the pipeline test, two more seeds:
   ```bash
   make run TOP=tb_ahb_bridge TEST=bridge_b2b_test SEED=2 PLUSARGS="+n_items=300"
   ```
   ```bash
   make run TOP=tb_ahb_bridge TEST=ahb_pipeline_test SEED=4 PLUSARGS="+n_items=300"
   ```
   ```bash
   make run TOP=tb_ahb_bridge TEST=ahb_pipeline_test SEED=5 PLUSARGS="+n_items=300"
   ```
6. The register tests with wait states:
   ```bash
   make run TOP=tb_ahb_bridge TEST=bridge_reg_hw_reset_test SEED=2 PLUSARGS="+max_wait=4"
   ```
   ```bash
   make run TOP=tb_ahb_bridge TEST=bridge_reg_bitbash_test SEED=2 PLUSARGS="+max_wait=4"
   ```
7. Passive APB agent with your RTL memory, two seeds, the second with wait states in the memory (a separate build because of the define):
   ```bash
   make sim TOP=tb_ahb_bridge TEST=bridge_passive_apb_test DEFINES=+define+USE_RTL_COMPLETER PLUSARGS="+n_items=200"
   ```
   ```bash
   make sim TOP=tb_ahb_bridge TEST=bridge_passive_apb_test SEED=2 DEFINES="+define+USE_RTL_COMPLETER +define+APB_MEM_WS=3" PLUSARGS="+n_items=200"
   ```
8. The AXI top must not notice this phase. Its shared files changed (`bridge_env`, `bridge_base_test`, five tests, `flist/tb_axi4l_bridge.f`), so rerun one test of each kind there:
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_smoke_test
   ```
   ```bash
   make run TOP=tb_axi4l_bridge TEST=bridge_rand_test PLUSARGS="+n_items=200"
   ```
   ```bash
   make run TOP=tb_axi4l_bridge TEST=bridge_err_test PLUSARGS="+n_items=200"
   ```
   ```bash
   make run TOP=tb_axi4l_bridge TEST=bridge_reg_access_test
   ```
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_passive_apb_test DEFINES=+define+USE_RTL_COMPLETER PLUSARGS="+n_items=200"
   ```
9. Add to `CHANGELOG.md` under `## [Unreleased]` a `### Added` list with one line each: `ahb_if` and the AHB-Lite Manager agent (driver with non-pipelined and pipelined modes, monitor, coverage `cg_ahb`, sequences); the RTL `ahb_to_apb_bridge` on the shared `apb_requester`, with the strobe table and the two-cycle ERROR response; `ahb_to_bus_txn` and `ahb_reg_adapter`; the AHB branch of `bridge_env` and `bridge_base_test` (`upstream_kind = UPSTREAM_AHB`, `+pipelined=`); `tb_ahb_bridge` and `flist/tb_ahb_bridge.f`; the AHB interface and package in `flist/tb_axi4l_bridge.f` (the shared packages import both agents); `ahb_sva` and `tb_ahb_bridge_binds`, with the checker seen failing on three injected mistakes; `ahb_pipeline_test`. Add a `### Changed` line: the Phase 3 tests dispatch on `upstream_kind` and run on both tops.
10. Tick every box of this file, then:
    ```bash
    git add -A
    ```
    ```bash
    git commit -m "Add bridge_err_test and bridge_passive_apb_test on the AHB top, update the changelog, tick Phase 5"
    ```
    ```bash
    git push -u origin feat/phase5-ahb-bridge
    ```
    ```bash
    gh pr create --fill
    ```
    ```bash
    gh pr view --web
    ```
    Read the diff once, top to bottom. Look especially at `rtl/ahb_to_apb_bridge.sv` and `tb/sva/ahb_sva.sv` side by side: every state the bridge has should be visible in a rule or a cover. Then:
    ```bash
    gh pr merge --merge --delete-branch
    ```
    ```bash
    git switch main
    ```
    ```bash
    git pull
    ```
11. Tag and release:
    ```bash
    git tag -a v0.4.0 -m "AHB-Lite VIP and bridge, pipelined driver, ahb_sva; the shared environment runs on both bridges"
    ```
    ```bash
    git push origin v0.4.0
    ```
    ```bash
    gh release create v0.4.0 --generate-notes --title "v0.4.0 AHB-Lite VIP and bridge"
    ```

**Check:** the twelve runs of items 3 to 7 print `=== TEST PASSED ===` with `mismatches=0` in `SB_SUMMARY` and no `AHB_SVA`, `APB_SVA` or `RegModel` line (if a rule fires with `+pready_idle_random`, the rule is wrong, not the completer: report it); the topology of the passive runs shows `coverage` and `monitor` under `apb_agt` but no `cmp_driver`; the five AXI runs of item 8 pass; `git tag` lists `v0.1.0` to `v0.4.0`; the GitHub page shows the release; `gh pr list` is empty.

**Report:** the `SB_SUMMARY` and banner lines of all seventeen passing runs, the three log lines of item 4, the `cp_wait` rows of the coverage report of item 3, the release URL, and one paragraph in your own words: which parts of the testbench were written once and now verify two bridges, what the AHB checker can see that the scoreboard cannot, and why the pipelined driver cannot serve the register layer.

- [ ] 5.11 done
