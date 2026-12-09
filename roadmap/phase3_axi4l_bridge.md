# Phase 3: AXI4-Lite VIP, bridge and scoreboard

Result when done: the AXI4-Lite Manager agent (`axi4l_agent` with driver, monitor, coverage and sequences), the shared RTL APB requester `apb_requester`, the first bridge `axi4l_to_apb_bridge`, the generic transaction `bus_txn` with its converter, the project's APB completer model `bridge_apb_model`, the `bridge_scoreboard` with a reference memory, `bridge_env` and `bridge_base_test`; six bridge tests passing on `tb_axi4l_bridge` with several seeds each; the APB checker bound into the requester and the AXI checker bound into the bridge, both seen failing on a deliberate bug; tag `v0.2.0`.

Estimate: three weeks.

Naming reminder: the spec (`docs/architecture.md`) section 3 fixes every name below. The APB agent of Phase 2 is reused as it is; no file under `tb/apb/` changes in this phase. Everything the bridge testbench adds to the APB side arrives through `apb_config` (the completer role, the knobs and the pluggable model).

---

### Step 3.1: Branch and read

**Goal:** start the phase branch; have the AXI4-Lite handshake rules and the bridge's behavior fresh in mind before typing anything.

**Read:** AXI note, all of it, with the signal table beside you; spec sections 6.1, 6.2, 8.4, 8.6, 8.8, 8.9 and 8.10.

**Do:**

1. ```bash
   git switch main
   ```
   ```bash
   git pull
   ```
   ```bash
   git switch -c feat/phase3-axi4l-bridge
   ```
2. Draw on paper, from the AXI note (the section on the five channels) and the spec section 8.4, which component drives which `axi4l_if` signal in `tb_axi4l_bridge`: the Manager driver, the bridge, the monitor (drives nothing), the checker (drives nothing). Nineteen signals, each with exactly one driver.
3. Answer in writing, two sentences each: at which edge does a handshake happen; what may a source never do before raising VALID; when may the bridge raise `BVALID`; what must the bridge drive during reset.

**Check:** `git branch --show-current` prints `feat/phase3-axi4l-bridge`; your drawing has the Manager driving eleven signals (`AWVALID`, `AWADDR`, `AWPROT`, `WVALID`, `WDATA`, `WSTRB`, `BREADY`, `ARVALID`, `ARADDR`, `ARPROT`, `RREADY`) and the bridge driving eight (`AWREADY`, `WREADY`, `BVALID`, `BRESP`, `ARREADY`, `RVALID`, `RDATA`, `RRESP`).

**Report:** the drawing as a list ("AWVALID: Manager driver", and so on) and the four answers.

- [ ] 3.1 done

---

### Step 3.2: The AXI4-Lite interface

**Goal:** the one file both the agent and the top include for the AXI side.

**Read:** spec section 8.1; AXI note, the section on the five channels and their signals.

**Do:**

1. ```bash
   mkdir -p tb/axi4l
   ```
   Create `tb/axi4l/axi4l_if.sv`. The signal names are Arm's, in uppercase, because the bind of step 3.11 and the bridge's port list use the same spelling:
   ```systemverilog
   interface axi4l_if (input logic ACLK, input logic ARESETn);
     // write address channel (Manager drives payload and VALID, Subordinate drives READY)
     logic [31:0] AWADDR;
     logic [2:0]  AWPROT;
     logic        AWVALID;
     logic        AWREADY;
     // write data channel
     logic [31:0] WDATA;
     logic [3:0]  WSTRB;
     logic        WVALID;
     logic        WREADY;
     // write response channel (Subordinate drives payload and VALID, Manager drives READY)
     logic [1:0]  BRESP;
     logic        BVALID;
     logic        BREADY;
     // read address channel
     logic [31:0] ARADDR;
     logic [2:0]  ARPROT;
     logic        ARVALID;
     logic        ARREADY;
     // read data channel
     logic [31:0] RDATA;
     logic [1:0]  RRESP;
     logic        RVALID;
     logic        RREADY;
   endinterface
   ```
2. Lint it on its own:
   ```bash
   verilator --lint-only -Wall -Wno-fatal --timescale 1ns/1ps tb/axi4l/axi4l_if.sv
   ```
   Warnings about unused or undriven signals are expected for an interface linted alone (nothing drives it yet). `-Wno-fatal` keeps them from turning into the closing `%Error: Exiting due to N warning(s)` line. If Verilator instead complains that there is no top module, that is fine for an interface linted alone; the interface is compiled for real in the next step. A `%Error` line that points into the file is a typo.

**Check:** the file has nineteen `logic` declarations plus the two ports; the lint prints no `%Error` line that points into the file (a possible no-top-module complaint is fine).

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add axi4l_if"
```

**Report:** the lint output.

- [ ] 3.2 done

---

### Step 3.3: Sequence item, config object, package skeleton, stub top and file list

**Goal:** the data classes of the AXI agent compile inside `axi4l_pkg`, and a stub top plus the real file list let you compile the whole bridge testbench after every step from now on.

**Read:** spec section 8.4 (item and config paragraphs); UVM note, the section on the sequence item; AXI note, the section on how the Manager agent sees the bus (the sequence item part).

**Do:**

1. Create `tb/axi4l/axi4l_seq_item.sv`:
   ```systemverilog
   class axi4l_seq_item extends uvm_sequence_item;
     `uvm_object_utils(axi4l_seq_item)

     // request fields, randomized by sequences
     rand bit [31:0]   addr;
     rand bit          write;
     rand bit [31:0]   wdata;
     rand bit [3:0]    strb;
     rand bit [2:0]    prot;
     rand int unsigned aw_delay;       // edges before AWVALID rises
     rand int unsigned w_delay;        // edges before WVALID rises
     rand int unsigned ar_delay;       // edges before ARVALID rises
     rand int unsigned bready_delay;   // cycles of back-pressure on the B channel (0: BREADY already high)
     rand int unsigned rready_delay;   // cycles of back-pressure on the R channel (0: RREADY already high)

     // response and observation fields, filled by the driver or the monitor
     bit [31:0]   rdata;
     bit [1:0]    resp;                // 2'b00 OKAY, 2'b10 SLVERR; 2'b01 and 2'b11 never appear in version 1
     aw_w_order_e order;               // monitor only: which of AW and W was accepted first
     bit          aborted;
     time         start_time;
     time         end_time;

     constraint c_aligned   { addr[1:0] == 2'b00; }
     constraint c_read_strb { !write -> strb == 4'b0000; }
     constraint c_delays    { aw_delay inside {[0:3]}; w_delay inside {[0:3]}; ar_delay inside {[0:3]};
                              bready_delay inside {[0:3]}; rready_delay inside {[0:3]}; }

     function new(string name = "axi4l_seq_item");
       super.new(name);
     endfunction

     virtual function void do_copy(uvm_object rhs);
       axi4l_seq_item t;
       if (!$cast(t, rhs)) `uvm_fatal("CAST", "do_copy: rhs is not an axi4l_seq_item")
       super.do_copy(rhs);
       addr         = t.addr;
       write        = t.write;
       wdata        = t.wdata;
       strb         = t.strb;
       prot         = t.prot;
       aw_delay     = t.aw_delay;
       w_delay      = t.w_delay;
       ar_delay     = t.ar_delay;
       bready_delay = t.bready_delay;
       rready_delay = t.rready_delay;
       rdata        = t.rdata;
       resp         = t.resp;
       order        = t.order;
       aborted      = t.aborted;
       start_time   = t.start_time;
       end_time     = t.end_time;
     endfunction

     virtual function bit do_compare(uvm_object rhs, uvm_comparer comparer);
       axi4l_seq_item t;
       if (!$cast(t, rhs)) return 0;
       return (addr == t.addr) && (write == t.write) && (strb == t.strb) &&
              (!write || (wdata == t.wdata)) && (write || (rdata == t.rdata)) &&
              (resp == t.resp);
     endfunction

     virtual function string convert2string();
       return $sformatf("%s addr=0x%08h wdata=0x%08h strb=%b rdata=0x%08h resp=%b order=%s delays aw=%0d w=%0d ar=%0d b=%0d r=%0d%s",
                        write ? "WR" : "RD", addr, wdata, strb, rdata, resp, order.name(),
                        aw_delay, w_delay, ar_delay, bready_delay, rready_delay,
                        aborted ? " ABORTED" : "");
     endfunction
   endclass
   ```
   Why the delays are in the item and not in the config: a sequence can then ask for one exact shape (data two cycles before the address, for example), and the monitor can record the shape it saw into the same fields, so coverage reads one object.
2. Create `tb/axi4l/axi4l_config.sv`:
   ```systemverilog
   class axi4l_config extends uvm_object;
     `uvm_object_utils(axi4l_config)

     virtual axi4l_if        vif;
     uvm_active_passive_enum is_active    = UVM_ACTIVE;
     bit                     has_coverage = 1;
     int                     max_delay    = 3;   // largest value any of the five delay knobs may take

     function new(string name = "axi4l_config");
       super.new(name);
     endfunction

     virtual function string convert2string();
       return $sformatf("is_active=%s has_coverage=%0b max_delay=%0d", is_active.name(), has_coverage, max_delay);
     endfunction
   endclass
   ```
3. Create `tb/axi4l/axi4l_pkg.sv`. The order enum must come before the item that uses it. The commented lines are added in later steps:
   ```systemverilog
   package axi4l_pkg;
     import uvm_pkg::*;
     `include "uvm_macros.svh"

     typedef enum {AW_FIRST, W_FIRST, SAME_CYCLE} aw_w_order_e;

     `include "axi4l_seq_item.sv"
     `include "axi4l_config.sv"
     typedef uvm_sequencer #(axi4l_seq_item) axi4l_sequencer;
     // step 3.4: `include "axi4l_manager_driver.sv"
     // step 3.5: `include "axi4l_monitor.sv"
     // step 3.6: `include "axi4l_coverage.sv"
     // step 3.6: `include "axi4l_agent.sv"
     // step 3.6: `include "axi4l_seq_lib.sv"
   endpackage
   ```
4. Create a stub `tb/top/tb_axi4l_bridge.sv` (replaced in step 3.10):
   ```systemverilog
   module tb_axi4l_bridge;
     import bridge_map_pkg::*;
     import apb_pkg::*;
     import axi4l_pkg::*;

     clk_rst_if clk_rst ();
     axi4l_if   axi4l_vif (.ACLK(clk_rst.clk), .ARESETn(clk_rst.rst_n));
     apb_if     apb_vif   (.PCLK(clk_rst.clk), .PRESETn(clk_rst.rst_n));

     initial begin
       #100ns;
       $display("stub top compiled and ran");
       $finish;
     end
   endmodule
   ```
5. Create `flist/tb_axi4l_bridge.f` in the order of the spec section 13 rule 10 (package, interfaces, RTL, VIP packages, env package, test package, SVA, bind module, top). Lines for later steps are typed now as comments:
   ```
   +incdir+tb/apb
   +incdir+tb/axi4l
   +incdir+tb/env
   +incdir+tb/tests
   tb/common/bridge_map_pkg.sv
   tb/common/clk_rst_if.sv
   tb/apb/apb_if.sv
   tb/axi4l/axi4l_if.sv
   // step 3.7:  rtl/apb_requester.sv
   // step 3.8:  rtl/axi4l_to_apb_bridge.sv
   // step 3.10: rtl/apb_mem_completer.sv
   tb/apb/apb_pkg.sv
   tb/axi4l/axi4l_pkg.sv
   // step 3.9:  tb/env/bridge_env_pkg.sv
   // step 3.10: tb/tests/bridge_test_pkg.sv
   // step 3.11: tb/sva/apb_sva.sv
   // step 3.11: tb/sva/axi4l_sva.sv
   // step 3.11: tb/sva/tb_axi4l_bridge_binds.sv
   tb/top/tb_axi4l_bridge.sv
   ```
6. ```bash
   make sim TOP=tb_axi4l_bridge TEST=none
   ```
   `FLIST` is derived from `TOP` as `flist/tb_axi4l_bridge.f`, so it is never typed for this top.

**Check:** the build succeeds and the run prints `stub top compiled and ran`. Any `%Warning` that names `axi4l_seq_item.sv` or `axi4l_config.sv` is a typo to look at; warnings about unused interface signals are not.

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add axi4l_seq_item, axi4l_config, axi4l_pkg skeleton, bridge top stub and file list"
```

**Report:** the last 15 lines of the build output and the run output.

- [ ] 3.3 done

---

### Step 3.4: The Manager driver

**Goal:** the driver turns one item into AXI4-Lite signal changes, one transaction at a time, with the AW and W channels as two independent threads and real back-pressure on the response channels.

**Read:** spec section 8.4 (driver paragraph) and 7.1 (reset table); AXI note, the sections on the VALID/READY handshake and on the driver; the `apb_requester_driver.sv` you typed in step 2.6 (the reset pattern is the same); UVM note, section 14, for what every component does at a reset.

**Do:**

1. Create `tb/axi4l/axi4l_manager_driver.sv`:
   ```systemverilog
   class axi4l_manager_driver extends uvm_driver #(axi4l_seq_item);
     `uvm_component_utils(axi4l_manager_driver)

     axi4l_config     cfg;     // the agent sets this before build_phase
     virtual axi4l_if vif;

     function new(string name, uvm_component parent);
       super.new(name, parent);
     endfunction

     function void build_phase(uvm_phase phase);
       super.build_phase(phase);
       if (cfg == null) `uvm_fatal("CFG", "axi4l_manager_driver: cfg is null; the agent must set it")
       vif = cfg.vif;
       if (vif == null) `uvm_fatal("CFG", "axi4l_manager_driver: cfg.vif is null; the top must put axi4l_if in the config db")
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
             @(negedge vif.ARESETn);        // reset in the middle of a transaction
             req.aborted = 1'b1;
           end
         join_any
         disable fork;                      // kills drive_item and its AW and W threads
         if (req.aborted) drive_idle();
         `uvm_info("AXI4L_DRV", req.convert2string(), UVM_HIGH)
         seq_item_port.item_done();         // the response fields are already in req (Phase 4 relies on this)
       end
     endtask

     // Every VALID low: the only thing the protocol demands of a Manager in reset.
     task drive_idle();
       vif.AWVALID <= 1'b0;
       vif.AWADDR  <= '0;
       vif.AWPROT  <= '0;
       vif.WVALID  <= 1'b0;
       vif.WDATA   <= '0;
       vif.WSTRB   <= '0;
       vif.BREADY  <= 1'b0;
       vif.ARVALID <= 1'b0;
       vif.ARADDR  <= '0;
       vif.ARPROT  <= '0;
       vif.RREADY  <= 1'b0;
     endtask

     // A Manager may raise a VALID at the earliest one edge after ARESETn is sampled high.
     task wait_for_reset_release();
       if (!vif.ARESETn) begin
         drive_idle();
         wait (vif.ARESETn);
         @(posedge vif.ACLK);
       end
     endtask

     task drive_item(axi4l_seq_item it);
       it.start_time = $time;
       if (it.write) begin
         fork
           drive_aw(it);
           drive_w(it);
         join                               // both handshakes done, in whatever order they happened
         accept_b(it);
       end else begin
         drive_ar(it);
         accept_r(it);
       end
       it.end_time = $time;
     endtask

     // One request channel: wait the delay, raise VALID with the payload, hold until READY is
     // sampled high, drop VALID. READY is never looked at before VALID is up.
     task drive_aw(axi4l_seq_item it);
       repeat (it.aw_delay) @(posedge vif.ACLK);
       vif.AWVALID <= 1'b1;
       vif.AWADDR  <= it.addr;
       vif.AWPROT  <= it.prot;
       @(posedge vif.ACLK);
       while (!vif.AWREADY) @(posedge vif.ACLK);   // the edge that ends this loop is the AW handshake
       vif.AWVALID <= 1'b0;
     endtask

     task drive_w(axi4l_seq_item it);
       repeat (it.w_delay) @(posedge vif.ACLK);
       vif.WVALID <= 1'b1;
       vif.WDATA  <= it.wdata;
       vif.WSTRB  <= it.strb;
       @(posedge vif.ACLK);
       while (!vif.WREADY) @(posedge vif.ACLK);
       vif.WVALID <= 1'b0;
     endtask

     task drive_ar(axi4l_seq_item it);
       repeat (it.ar_delay) @(posedge vif.ACLK);
       vif.ARVALID <= 1'b1;
       vif.ARADDR  <= it.addr;
       vif.ARPROT  <= it.prot;
       @(posedge vif.ACLK);
       while (!vif.ARREADY) @(posedge vif.ACLK);
       vif.ARVALID <= 1'b0;
     endtask

     // Response channel with back-pressure. bready_delay = 0: BREADY is raised right after the
     // request handshakes, so it is already high when BVALID arrives (READY before VALID).
     // bready_delay = n > 0: BREADY stays low for n edges at which BVALID is sampled high, then rises;
     // the bridge must hold BVALID and BRESP through those n cycles.
     task accept_b(axi4l_seq_item it);
       if (it.bready_delay == 0) begin
         vif.BREADY <= 1'b1;
         @(posedge vif.ACLK);
         while (!vif.BVALID) @(posedge vif.ACLK);        // this edge is the B handshake
       end else begin
         @(posedge vif.ACLK);
         while (!vif.BVALID) @(posedge vif.ACLK);        // BVALID seen, BREADY still low: back-pressure
         repeat (it.bready_delay - 1) @(posedge vif.ACLK);
         vif.BREADY <= 1'b1;
         @(posedge vif.ACLK);
         while (!vif.BVALID) @(posedge vif.ACLK);        // normally true at once: the B handshake
       end
       it.resp = vif.BRESP;
       vif.BREADY <= 1'b0;
     endtask

     task accept_r(axi4l_seq_item it);
       if (it.rready_delay == 0) begin
         vif.RREADY <= 1'b1;
         @(posedge vif.ACLK);
         while (!vif.RVALID) @(posedge vif.ACLK);
       end else begin
         @(posedge vif.ACLK);
         while (!vif.RVALID) @(posedge vif.ACLK);
         repeat (it.rready_delay - 1) @(posedge vif.ACLK);
         vif.RREADY <= 1'b1;
         @(posedge vif.ACLK);
         while (!vif.RVALID) @(posedge vif.ACLK);
       end
       it.rdata = vif.RDATA;
       it.resp  = vif.RRESP;
       vif.RREADY <= 1'b0;
     endtask
   endclass
   ```
   Two things to understand before you move on. First, every assignment follows a clock edge: the item arrives from the sequencer right after an edge (the previous item ended at one, or the test started the sequence one `wait_cycles(1)` edge after `apply_reset`), and every wait in the driver is `@(posedge vif.ACLK)`; sequences in this project never insert `#` delays. Second, the response delays are counted from the moment `BVALID` or `RVALID` is first seen, not from the request handshakes, as the spec section 8.4 says. A delay counted from the request handshakes ("wait `bready_delay` edges, raise `BREADY`") could never produce back-pressure, because the bridge needs at least four cycles before `BVALID` and the delay is at most three; `a_axi_bvalid_stable` would then never be exercised. Counting from `BVALID` gives exactly `bready_delay` cycles of `BVALID && !BREADY`, which is what `cp_bready_delay` and the cover `c_axi_bready_backpressure` measure. The base test adds one `wait_cycles(1)` after `apply_reset`, because an item that arrives in the time step of the release already sees `ARESETn` high and the driver's own wait would be skipped; after a mid-traffic reset the driver sees `ARESETn` low itself and waits the extra edge.
2. In `tb/axi4l/axi4l_pkg.sv` uncomment the `axi4l_manager_driver.sv` include (remove `// step 3.4: `).
3. ```bash
   make compile TOP=tb_axi4l_bridge
   ```

**Check:** the build succeeds. Answer for yourself: with `aw_delay = 2` and `w_delay = 0`, which channel handshakes first and at which edges, assuming the bridge is idle; with `bready_delay = 2`, at how many edges is `BVALID` sampled high while `BREADY` is low?

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add axi4l_manager_driver"
```

**Report:** the last 15 lines of the build output and your two answers.

- [ ] 3.4 done

---

### Step 3.5: The monitor

**Goal:** the monitor rebuilds one transaction from the five handshakes and publishes it once, as a new object, at the response handshake.

**Read:** spec section 8.4 (monitor paragraph); AXI note, the section on the monitor; UVM note, the section on the monitor and its analysis port.

**Do:**

1. Create `tb/axi4l/axi4l_monitor.sv`. One loop looks at all five channels at every edge; that is the same as five watchers, but the shared bookkeeping lives in one place and no two threads can race on it:
   ```systemverilog
   class axi4l_monitor extends uvm_monitor;
     `uvm_component_utils(axi4l_monitor)

     axi4l_config     cfg;
     virtual axi4l_if vif;
     uvm_analysis_port #(axi4l_seq_item) ap;

     // the parts of the transaction seen so far
     bit        aw_seen, w_seen, ar_seen;
     bit [31:0] aw_addr, ar_addr, w_data;
     bit [2:0]  aw_prot, ar_prot;
     bit [3:0]  w_strb;
     time       aw_time, w_time, ar_time;
     int        b_wait, r_wait;        // edges with VALID high and READY low on the B and R channels

     function new(string name, uvm_component parent);
       super.new(name, parent);
       ap = new("ap", this);
     endfunction

     function void build_phase(uvm_phase phase);
       super.build_phase(phase);
       if (cfg == null) `uvm_fatal("CFG", "axi4l_monitor: cfg is null; the agent must set it")
       vif = cfg.vif;
       if (vif == null) `uvm_fatal("CFG", "axi4l_monitor: cfg.vif is null")
     endfunction

     function void clear_partial();
       aw_seen = 1'b0;
       w_seen  = 1'b0;
       ar_seen = 1'b0;
       b_wait  = 0;
       r_wait  = 0;
     endfunction

     task run_phase(uvm_phase phase);
       clear_partial();
       forever begin
         @(posedge vif.ACLK);
         if (!vif.ARESETn) begin
           clear_partial();                     // a transaction cut by reset is never published
           continue;
         end
         // back-pressure counters
         if (vif.BVALID && !vif.BREADY) b_wait++;
         if (vif.RVALID && !vif.RREADY) r_wait++;
         // response handshakes first: a B at this edge belongs to the AW and W seen before it
         if (vif.BVALID && vif.BREADY) begin
           if (aw_seen && w_seen) publish_write(vif.BRESP);
           else `uvm_warning("AXI4L_MON", "B handshake without a complete AW and W pair; the AXI checker reports the violation")
           aw_seen = 1'b0;
           w_seen  = 1'b0;
           b_wait  = 0;
         end
         if (vif.RVALID && vif.RREADY) begin
           if (ar_seen) publish_read(vif.RDATA, vif.RRESP);
           else `uvm_warning("AXI4L_MON", "R handshake without an AR handshake; the AXI checker reports the violation")
           ar_seen = 1'b0;
           r_wait  = 0;
         end
         // request handshakes
         if (vif.AWVALID && vif.AWREADY) begin
           aw_seen = 1'b1;
           aw_addr = vif.AWADDR;
           aw_prot = vif.AWPROT;
           aw_time = $time;
         end
         if (vif.WVALID && vif.WREADY) begin
           w_seen = 1'b1;
           w_data = vif.WDATA;
           w_strb = vif.WSTRB;
           w_time = $time;
         end
         if (vif.ARVALID && vif.ARREADY) begin
           ar_seen = 1'b1;
           ar_addr = vif.ARADDR;
           ar_prot = vif.ARPROT;
           ar_time = $time;
         end
       end
     endtask

     function void publish_write(bit [1:0] bresp);
       axi4l_seq_item tr = axi4l_seq_item::type_id::create("tr");   // a new object for every transaction
       tr.write        = 1'b1;
       tr.addr         = aw_addr;
       tr.prot         = aw_prot;
       tr.wdata        = w_data;
       tr.strb         = w_strb;
       tr.resp         = bresp;
       tr.bready_delay = b_wait;                 // what the driver's knob of the same name produced
       if (aw_time < w_time)      tr.order = AW_FIRST;
       else if (w_time < aw_time) tr.order = W_FIRST;
       else                       tr.order = SAME_CYCLE;
       tr.start_time = (aw_time < w_time) ? aw_time : w_time;
       tr.end_time   = $time;
       `uvm_info("AXI4L_MON", tr.convert2string(), UVM_HIGH)
       ap.write(tr);
     endfunction

     function void publish_read(bit [31:0] rdata, bit [1:0] rresp);
       axi4l_seq_item tr = axi4l_seq_item::type_id::create("tr");
       tr.write        = 1'b0;
       tr.addr         = ar_addr;
       tr.prot         = ar_prot;
       tr.rdata        = rdata;
       tr.resp         = rresp;
       tr.rready_delay = r_wait;
       tr.start_time   = ar_time;
       tr.end_time     = $time;
       `uvm_info("AXI4L_MON", tr.convert2string(), UVM_HIGH)
       ap.write(tr);
     endfunction
   endclass
   ```
   The monitor records the back-pressure it measured into `bready_delay` and `rready_delay`. Coverage is sampled from the monitor, not from the driver, so this is the only way those bins can be filled, and it keeps working when the agent is passive.
2. In `tb/axi4l/axi4l_pkg.sv` uncomment the `axi4l_monitor.sv` include.
3. ```bash
   make compile TOP=tb_axi4l_bridge
   ```

**Check:** the build succeeds. Answer for yourself: why are the response handshakes handled before the request handshakes within one edge, and what would go wrong on a Subordinate that accepts a new `AW` at the same edge as the `B` of the previous write if the order were swapped?

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add axi4l_monitor"
```

**Report:** the last 15 lines of the build output and your answer.

- [ ] 3.5 done

---

### Step 3.6: Coverage, agent and sequences

**Goal:** the complete AXI4-Lite agent: `cg_axi4l` sampled from the monitor, the agent that builds driver and sequencer only when active, and the four sequences the tests use.

**Read:** spec section 8.4 (coverage, agent and sequence paragraphs) and section 13 rule 4; UVM note, the sections on `uvm_subscriber`, the agent and sequences; the `apb_coverage`, `apb_agent` and `apb_seq_lib.sv` files you typed in Phase 2, which these three files mirror.

**Do:**

1. Create `tb/axi4l/axi4l_coverage.sv`:
   ```systemverilog
   class axi4l_coverage extends uvm_subscriber #(axi4l_seq_item);
     `uvm_component_utils(axi4l_coverage)

     // order is passed as an int: 0 = AW_FIRST, 1 = W_FIRST, 2 = SAME_CYCLE (the enum's values)
     covergroup cg_axi4l with function sample(bit is_write, bit [1:0] resp, int order, bit [3:0] strb,
                                              int bready_delay, int rready_delay, bit [11:0] offset);
       option.per_instance = 1;
       cp_dir:          coverpoint is_write { bins rd = {0}; bins wr = {1}; }
       cp_resp:         coverpoint resp  { bins okay = {2'b00}; bins slverr = {2'b10}; }
       cp_order:        coverpoint order iff (is_write) { bins aw_first = {0}; bins w_first = {1}; bins same_cycle = {2}; }
       cp_strb:         coverpoint strb iff (is_write) {
                          bins b0001 = {4'b0001}; bins b0010 = {4'b0010}; bins b0100 = {4'b0100}; bins b1000 = {4'b1000};
                          bins b0011 = {4'b0011}; bins b1100 = {4'b1100}; bins b1111 = {4'b1111};
                          bins other = default; }
       cp_bready_delay: coverpoint bready_delay iff (is_write)  { bins zero = {0}; bins some = {[1:3]}; }
       cp_rready_delay: coverpoint rready_delay iff (!is_write) { bins zero = {0}; bins some = {[1:3]}; }
       cp_region:       coverpoint offset {
                          bins regs = {[12'h000:12'h01B]}; bins hole = {[12'h01C:12'h3FF]};
                          bins mem  = {[12'h400:12'hBFF]}; bins rsvd = {[12'hC00:12'hFFF]}; }
       x_dir_resp:   cross cp_dir, cp_resp;
       x_order_resp: cross cp_order, cp_resp;
     endgroup

     function new(string name, uvm_component parent);
       super.new(name, parent);
       cg_axi4l = new();                       // only here, in the constructor
     endfunction

     virtual function void write(axi4l_seq_item t);
       cg_axi4l.sample(t.write, t.resp, int'(t.order), t.strb, t.bready_delay, t.rready_delay, t.addr[11:0]);
     endfunction

     function void report_phase(uvm_phase phase);
       super.report_phase(phase);
       `uvm_info("AXI4L_COV", $sformatf("cg_axi4l coverage = %.2f%%", cg_axi4l.get_inst_coverage()), UVM_LOW)
     endfunction
   endclass
   ```
2. Create `tb/axi4l/axi4l_agent.sv`. The AXI agent has one role only (Manager), so there is no `role` knob:
   ```systemverilog
   class axi4l_agent extends uvm_agent;
     `uvm_component_utils(axi4l_agent)

     axi4l_config         cfg;          // the environment sets this before build_phase
     axi4l_monitor        monitor;
     axi4l_coverage       coverage;
     axi4l_sequencer      sequencer;    // active only
     axi4l_manager_driver driver;       // active only

     function new(string name, uvm_component parent);
       super.new(name, parent);
     endfunction

     function void build_phase(uvm_phase phase);
       super.build_phase(phase);
       if (cfg == null) `uvm_fatal("CFG", {get_full_name(), ": cfg is null; the environment must set agent.cfg before build"})
       is_active = cfg.is_active;   // keep uvm_agent's own flag (get_is_active) in step with the config object
       `uvm_info("AXI4L_AGENT", {"config: ", cfg.convert2string()}, UVM_LOW)
       monitor = axi4l_monitor::type_id::create("monitor", this);
       monitor.cfg = cfg;
       if (cfg.has_coverage) coverage = axi4l_coverage::type_id::create("coverage", this);
       if (cfg.is_active == UVM_ACTIVE) begin
         sequencer  = axi4l_sequencer::type_id::create("sequencer", this);
         driver     = axi4l_manager_driver::type_id::create("driver", this);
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
3. Create `tb/axi4l/axi4l_seq_lib.sv`:
   ```systemverilog
   class axi4l_base_seq extends uvm_sequence #(axi4l_seq_item);
     `uvm_object_utils(axi4l_base_seq)

     function new(string name = "axi4l_base_seq");
       super.new(name);
     endfunction

     // One transaction with all delays zero. Hands back the item, now holding rdata and resp.
     task do_transfer(input bit is_write, input bit [31:0] a, input bit [31:0] d, input bit [3:0] s,
                      output axi4l_seq_item result);
       axi4l_seq_item it = axi4l_seq_item::type_id::create("it");
       start_item(it);
       if (!it.randomize() with { aw_delay == 0; w_delay == 0; ar_delay == 0; bready_delay == 0; rready_delay == 0; })
         `uvm_fatal("RAND", "axi4l_seq_item randomize failed")
       it.write = is_write;
       it.addr  = a;
       it.wdata = is_write ? d : 32'h0;
       it.strb  = is_write ? s : 4'b0000;
       finish_item(it);
       result = it;
     endtask
   endclass

   class axi4l_write_seq extends axi4l_base_seq;
     `uvm_object_utils(axi4l_write_seq)
     bit [31:0]     addr;
     bit [31:0]     data;
     bit [3:0]      strb = 4'b1111;
     bit [1:0]      resp;      // filled by body
     axi4l_seq_item result;

     function new(string name = "axi4l_write_seq");
       super.new(name);
     endfunction

     task body();
       do_transfer(1'b1, addr, data, strb, result);
       resp = result.resp;
     endtask
   endclass

   class axi4l_read_seq extends axi4l_base_seq;
     `uvm_object_utils(axi4l_read_seq)
     bit [31:0]     addr;
     bit [31:0]     data;      // filled by body
     bit [1:0]      resp;      // filled by body
     axi4l_seq_item result;

     function new(string name = "axi4l_read_seq");
       super.new(name);
     endfunction

     task body();
       do_transfer(1'b0, addr, 32'h0, 4'b0000, result);
       data = result.rdata;
       resp = result.resp;
     endtask
   endclass

   // Random transactions in an address range, with an optional alternate range used for pct_alt
   // percent of them, random strobes on writes and random delays. This sequence checks no data:
   // the scoreboard owns that job in the bridge testbench.
   class axi4l_rand_seq extends axi4l_base_seq;
     `uvm_object_utils(axi4l_rand_seq)

     int        n_items       = 50;
     bit [31:0] addr_lo       = 32'h0000_0000;   // main range, inclusive
     bit [31:0] addr_hi       = 32'h0000_0FFF;
     bit [31:0] alt_lo        = 32'h0000_0000;   // alternate range
     bit [31:0] alt_hi        = 32'h0000_0000;
     int        pct_alt       = 0;
     int        max_req_delay = 3;               // upper bound for aw_delay, w_delay, ar_delay
     int        max_rsp_delay = 3;               // upper bound for bready_delay, rready_delay
     int        n_done        = 0;

     function new(string name = "axi4l_rand_seq");
       super.new(name);
     endfunction

     function bit [31:0] pick_addr();
       bit [31:0] a;
       bit is_alt = ($urandom_range(99, 0) < pct_alt);
       a = is_alt ? $urandom_range(alt_hi, alt_lo) : $urandom_range(addr_hi, addr_lo);
       a[1:0] = 2'b00;
       return a;
     endfunction

     task body();
       axi4l_seq_item it;
       for (int i = 0; i < n_items; i++) begin
         it = axi4l_seq_item::type_id::create($sformatf("it%0d", i));
         start_item(it);
         if (!it.randomize() with { aw_delay <= max_req_delay; w_delay <= max_req_delay; ar_delay <= max_req_delay;
                                    bready_delay <= max_rsp_delay; rready_delay <= max_rsp_delay; })
           `uvm_fatal("RAND", "axi4l_seq_item randomize failed")
         it.addr = pick_addr();
         if (!it.write) it.strb = 4'b0000;
         finish_item(it);
         if (it.aborted) continue;
         n_done++;
       end
       `uvm_info("AXI4L_RAND_SEQ", $sformatf("%0d items sent, %0d completed", n_items, n_done), UVM_LOW)
     endtask
   endclass
   ```
   The delay bounds are plain integers of the sequence, so `bridge_b2b_test` can set `max_rsp_delay = 0` without touching the item's own constraints. The item constraint `inside {[0:3]}` still applies, so a test can tighten the range but never widen it beyond 3 (`axi4l_config.max_delay` records that same bound for information only; nothing reads it in version 1).
4. In `tb/axi4l/axi4l_pkg.sv` uncomment the three remaining includes (`axi4l_coverage.sv`, `axi4l_agent.sv`, `axi4l_seq_lib.sv`), keeping the order shown there.
5. ```bash
   make compile TOP=tb_axi4l_bridge
   ```

**Check:** the build succeeds. If Verilator rejects a covergroup construct, the message names the line; compare it with `apb_coverage.sv`, which uses the same forms and compiled in step 2.10, before changing anything.

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add axi4l_coverage, axi4l_agent and the AXI4-Lite sequence library"
```

**Report:** the last 15 lines of the build output.

- [ ] 3.6 done

---

### Step 3.7: The shared APB requester RTL, and a plain testbench for it

**Goal:** `rtl/apb_requester.sv`, the APB state machine both bridges will instantiate, written once and seen working against your Phase 2 memory before any bridge exists.

**Read:** spec section 6.1 and the first paragraph of section 6; APB note, the sections on the three states and the completing edge and on the RTL requester inside both bridges; SV note section 3.

**Do:**

1. Create `rtl/apb_requester.sv`:
   ```systemverilog
   // APB4 requester state machine shared by both bridges (docs/architecture.md section 6.1).
   // A request is accepted when req_valid and req_ready are both high at a clock edge; the APB
   // transfer then takes one SETUP cycle and one or more ACCESS cycles; rsp_valid is a one-cycle
   // pulse in the first IDLE cycle after the completing edge.
   module apb_requester (
     input  logic        PCLK,
     input  logic        PRESETn,
     // request side, driven by the bridge
     input  logic        req_valid,
     output logic        req_ready,
     input  logic        req_write,
     input  logic [31:0] req_addr,
     input  logic [31:0] req_wdata,
     input  logic [3:0]  req_strb,
     input  logic [2:0]  req_prot,
     output logic        rsp_valid,
     output logic [31:0] rsp_rdata,
     output logic        rsp_slverr,
     // APB side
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
     typedef enum logic [1:0] {IDLE, SETUP, ACCESS} state_t;
     state_t state, state_n;

     // the request, captured at the handshake and held for the whole transfer
     logic [31:0] addr_r;
     logic        write_r;
     logic [31:0] wdata_r;
     logic [3:0]  strb_r;
     logic [2:0]  prot_r;

     assign req_ready = (state == IDLE);

     // next state
     always_comb begin
       state_n = state;
       case (state)
         IDLE:    if (req_valid && req_ready) state_n = SETUP;
         SETUP:   state_n = ACCESS;                    // SETUP lasts exactly one cycle
         ACCESS:  if (PREADY) state_n = IDLE;          // PREADY is looked at in ACCESS only
         default: state_n = IDLE;
       endcase
     end

     // state register and request capture
     always_ff @(posedge PCLK or negedge PRESETn) begin
       if (!PRESETn) begin
         state   <= IDLE;
         addr_r  <= '0;
         write_r <= 1'b0;
         wdata_r <= '0;
         strb_r  <= '0;
         prot_r  <= '0;
       end else begin
         state <= state_n;
         if (state == IDLE && req_valid) begin
           addr_r  <= req_addr;
           write_r <= req_write;
           wdata_r <= req_wdata;
           strb_r  <= req_strb;
           prot_r  <= req_prot;
         end
       end
     end

     // response: captured at the completing edge (PSEL, PENABLE and PREADY all high), valid for one cycle
     always_ff @(posedge PCLK or negedge PRESETn) begin
       if (!PRESETn) begin
         rsp_valid  <= 1'b0;
         rsp_rdata  <= '0;
         rsp_slverr <= 1'b0;
       end else begin
         rsp_valid <= (state == ACCESS) && PREADY;
         if (state == ACCESS && PREADY) begin
           rsp_rdata  <= PRDATA;
           rsp_slverr <= PSLVERR;
         end
       end
     end

     // APB outputs come from registers only, so nothing on the bus changes between SETUP and completion
     always_comb begin
       PSEL    = (state != IDLE);
       PENABLE = (state == ACCESS);
       PWRITE  = write_r;
       PADDR   = {addr_r[31:2], 2'b00};              // project rule 7.3: PADDR is always word aligned
       PWDATA  = wdata_r;
       PSTRB   = write_r ? strb_r : 4'b0000;         // APB rule: all strobes low on a read
       PPROT   = prot_r;
     end
   endmodule
   ```
2. Lint:
   ```bash
   verilator --lint-only -Wall -Wno-fatal --timescale 1ns/1ps rtl/apb_requester.sv --top-module apb_requester
   ```
   Fix every warning that names a line of yours; the file should lint clean.
3. A plain SystemVerilog testbench that drives the `req_*` ports with the posedge-plus-`<=` rule and lets `apb_mem_completer` answer:
   ```bash
   mkdir -p sandbox/06_apb_requester_tb
   ```
   Create `sandbox/06_apb_requester_tb/apb_requester_tb.sv`:
   ```systemverilog
   module apb_requester_tb;
     import bridge_map_pkg::*;

   `ifndef WS
     `define WS 0
   `endif

     clk_rst_if clk_rst ();
     apb_if     apb (.PCLK(clk_rst.clk), .PRESETn(clk_rst.rst_n));

     logic        req_valid, req_ready, req_write;
     logic [31:0] req_addr, req_wdata;
     logic [3:0]  req_strb;
     logic [2:0]  req_prot;
     logic        rsp_valid, rsp_slverr;
     logic [31:0] rsp_rdata;

     apb_requester u_req (
       .PCLK(clk_rst.clk), .PRESETn(clk_rst.rst_n),
       .req_valid(req_valid), .req_ready(req_ready), .req_write(req_write), .req_addr(req_addr),
       .req_wdata(req_wdata), .req_strb(req_strb), .req_prot(req_prot),
       .rsp_valid(rsp_valid), .rsp_rdata(rsp_rdata), .rsp_slverr(rsp_slverr),
       .PSEL(apb.PSEL), .PENABLE(apb.PENABLE), .PWRITE(apb.PWRITE), .PADDR(apb.PADDR),
       .PWDATA(apb.PWDATA), .PSTRB(apb.PSTRB), .PPROT(apb.PPROT),
       .PRDATA(apb.PRDATA), .PREADY(apb.PREADY), .PSLVERR(apb.PSLVERR)
     );

     apb_mem_completer #(.WAIT_STATES(`WS)) u_mem (
       .PCLK(clk_rst.clk), .PRESETn(clk_rst.rst_n),
       .PSEL(apb.PSEL), .PENABLE(apb.PENABLE), .PWRITE(apb.PWRITE), .PADDR(apb.PADDR),
       .PWDATA(apb.PWDATA), .PSTRB(apb.PSTRB), .PPROT(apb.PPROT),
       .PREADY(apb.PREADY), .PRDATA(apb.PRDATA), .PSLVERR(apb.PSLVERR)
     );

     int errors = 0;

     // One request through the req_* ports. cycles counts the edges between the request handshake
     // and the edge at which rsp_valid is sampled high: 2 with a zero-wait completer, 2 + WS otherwise.
     task automatic request(input bit write, input bit [31:0] addr, input bit [31:0] wdata, input bit [3:0] strb,
                            output bit [31:0] rdata, output bit slverr, output int cycles);
       cycles = 0;
       @(posedge clk_rst.clk);
       req_valid <= 1'b1;
       req_write <= write;
       req_addr  <= addr;
       req_wdata <= write ? wdata : 32'h0;
       req_strb  <= write ? strb  : 4'b0000;
       req_prot  <= 3'b000;
       @(posedge clk_rst.clk);                  // req_ready is 1 in IDLE, so this edge is the handshake
       req_valid <= 1'b0;
       @(posedge clk_rst.clk);
       while (!rsp_valid) begin
         cycles++;
         @(posedge clk_rst.clk);
       end
       rdata  = rsp_rdata;
       slverr = rsp_slverr;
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
       int        n;
       req_valid <= 1'b0; req_write <= 1'b0; req_addr <= '0; req_wdata <= '0; req_strb <= '0; req_prot <= '0;
       clk_rst.apply_reset(3);
       repeat (2) @(posedge clk_rst.clk);
       expect_eq("req_ready after reset", req_ready, 1);

       request(1'b1, APB_BASE + MEM_LO, 32'hA5A5_1234, 4'b1111, rd, err, n);
       expect_eq("write slverr", err, 0);
       expect_eq("write latency", n, 2 + `WS);
       request(1'b0, APB_BASE + MEM_LO, 32'h0, 4'b0000, rd, err, n);
       expect_eq("read data", rd, 32'hA5A5_1234);
       expect_eq("read slverr", err, 0);
       expect_eq("read latency", n, 2 + `WS);
       request(1'b1, APB_BASE + MEM_LO + 3, 32'h0000_00FF, 4'b0001, rd, err, n);   // unaligned request, one byte
       request(1'b0, APB_BASE + MEM_LO, 32'h0, 4'b0000, rd, err, n);
       expect_eq("strobed byte at aligned PADDR", rd, 32'hA5A5_12FF);
       request(1'b0, APB_BASE + HOLE_LO, 32'h0, 4'b0000, rd, err, n);
       expect_eq("hole slverr", err, 1);
       expect_eq("req_ready at the end", req_ready, 1);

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
   Create `sandbox/06_apb_requester_tb/apb_requester_tb.f`:
   ```
   tb/common/bridge_map_pkg.sv
   tb/common/clk_rst_if.sv
   tb/apb/apb_if.sv
   rtl/apb_mem_completer.sv
   rtl/apb_requester.sv
   sandbox/06_apb_requester_tb/apb_requester_tb.sv
   ```
4. ```bash
   make sim TOP=apb_requester_tb TEST=none FLIST=sandbox/06_apb_requester_tb/apb_requester_tb.f WAVES=1 UVM=0
   ```
   ```bash
   make sim TOP=apb_requester_tb TEST=ws2 FLIST=sandbox/06_apb_requester_tb/apb_requester_tb.f DEFINES=+define+WS=2 UVM=0
   ```
5. ```bash
   make waves TOP=apb_requester_tb TEST=none
   ```
   Add `apb_requester_tb.u_req` (all signals). Find the first write: the edge where `req_valid` and `req_ready` are both high, then `PSEL` rising with `PENABLE` low (SETUP), then `PENABLE` high (ACCESS), `PREADY` high in the same cycle, and `rsp_valid` high for exactly one cycle afterwards. Then find the unaligned request and confirm `PADDR` ends in `00`.
6. In `flist/tb_axi4l_bridge.f` uncomment the `rtl/apb_requester.sv` line, then:
   ```bash
   make compile TOP=tb_axi4l_bridge
   ```
   The requester is not instantiated by the stub top yet; a warning that it is an unused or extra top-level module is expected and goes away in step 3.10.

**Check:** both sandbox runs print `=== TEST PASSED ===`; the `WS=2` run prints `write latency: 0x00000004`; in Surfer you can point at the completing edge and at the `rsp_valid` pulse; the bridge top still compiles.

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add apb_requester RTL and its plain SystemVerilog testbench"
```

**Report:** the lint output, both run outputs, and one sentence on what `rsp_valid` did relative to `PREADY` in the `WS=2` run.

- [ ] 3.7 done

---

### Step 3.8: The AXI4-Lite-to-APB bridge RTL

**Goal:** `rtl/axi4l_to_apb_bridge.sv`, exactly the design of the spec section 6.2, built on the requester of step 3.7.

**Read:** spec section 6.2 and 6.5; AXI note, the sections on how this project's bridge behaves and on no combinational path from input to output.

**Do:**

1. Create `rtl/axi4l_to_apb_bridge.sv`:
   ```systemverilog
   // AXI4-Lite Subordinate to APB4 Requester, one transaction at a time (docs/architecture.md 6.2).
   // AW and W are captured independently, in either order; a complete write wins over a waiting read;
   // every output is decoded from registers only, so there is no combinational path from an AXI
   // input to an AXI output (IHI 0022H.c A3.1.1).
   module axi4l_to_apb_bridge (
     input  logic        ACLK,
     input  logic        ARESETn,
     // write address channel
     input  logic [31:0] AWADDR,
     input  logic [2:0]  AWPROT,
     input  logic        AWVALID,
     output logic        AWREADY,
     // write data channel
     input  logic [31:0] WDATA,
     input  logic [3:0]  WSTRB,
     input  logic        WVALID,
     output logic        WREADY,
     // write response channel
     output logic [1:0]  BRESP,
     output logic        BVALID,
     input  logic        BREADY,
     // read address channel
     input  logic [31:0] ARADDR,
     input  logic [2:0]  ARPROT,
     input  logic        ARVALID,
     output logic        ARREADY,
     // read data channel
     output logic [31:0] RDATA,
     output logic [1:0]  RRESP,
     output logic        RVALID,
     input  logic        RREADY,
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
     typedef enum logic [2:0] {IDLE, WRITE, READ, W_RESP, R_DATA} state_t;
     state_t state, state_n;

     // capture flags and payload
     logic        aw_cap, w_cap, ar_cap;
     logic [31:0] aw_addr_r, ar_addr_r;
     logic [2:0]  aw_prot_r, ar_prot_r;
     logic [31:0] w_data_r;
     logic [3:0]  w_strb_r;
     // response
     logic [31:0] rdata_r;
     logic        slverr_r;
     // choice
     logic        do_write, do_read;
     // requester interface
     logic        req_valid, req_ready, req_write;
     logic [31:0] req_addr, req_wdata;
     logic [3:0]  req_strb;
     logic [2:0]  req_prot;
     logic        rsp_valid, rsp_slverr;
     logic [31:0] rsp_rdata;

     // 1. accepting: a READY depends on registers only, never on a VALID
     assign AWREADY = (state == IDLE) && !aw_cap;
     assign WREADY  = (state == IDLE) && !w_cap;
     assign ARREADY = (state == IDLE) && !ar_cap;

     // 2. choosing: a complete write wins over a waiting read
     assign do_write  = aw_cap && w_cap;
     assign do_read   = ar_cap && !do_write;
     assign req_valid = (state == IDLE) && (do_write || do_read);
     assign req_write = do_write;
     assign req_addr  = do_write ? aw_addr_r : ar_addr_r;
     assign req_prot  = do_write ? aw_prot_r : ar_prot_r;
     assign req_wdata = w_data_r;
     assign req_strb  = do_write ? w_strb_r : 4'b0000;

     // next state
     always_comb begin
       state_n = state;
       case (state)
         IDLE:    if (req_valid && req_ready) state_n = do_write ? WRITE : READ;
         WRITE:   if (rsp_valid) state_n = W_RESP;
         READ:    if (rsp_valid) state_n = R_DATA;
         W_RESP:  if (BREADY) state_n = IDLE;
         R_DATA:  if (RREADY) state_n = IDLE;
         default: state_n = IDLE;
       endcase
     end

     // registers
     always_ff @(posedge ACLK or negedge ARESETn) begin
       if (!ARESETn) begin
         state     <= IDLE;
         aw_cap    <= 1'b0;
         w_cap     <= 1'b0;
         ar_cap    <= 1'b0;
         aw_addr_r <= '0;
         aw_prot_r <= '0;
         w_data_r  <= '0;
         w_strb_r  <= '0;
         ar_addr_r <= '0;
         ar_prot_r <= '0;
         rdata_r   <= '0;
         slverr_r  <= 1'b0;
       end else begin
         state <= state_n;
         // request handshakes store the payload and set the flag
         if (AWVALID && AWREADY) begin
           aw_cap    <= 1'b1;
           aw_addr_r <= AWADDR;
           aw_prot_r <= AWPROT;
         end
         if (WVALID && WREADY) begin
           w_cap    <= 1'b1;
           w_data_r <= WDATA;
           w_strb_r <= WSTRB;
         end
         if (ARVALID && ARREADY) begin
           ar_cap    <= 1'b1;
           ar_addr_r <= ARADDR;
           ar_prot_r <= ARPROT;
         end
         // the APB transfer completed in the previous cycle
         if ((state == WRITE || state == READ) && rsp_valid) begin
           slverr_r <= rsp_slverr;
           if (state == READ) rdata_r <= rsp_rdata;
         end
         // response handshakes clear the flags, which lets the READYs rise again in IDLE
         if (state == W_RESP && BREADY) begin
           aw_cap <= 1'b0;
           w_cap  <= 1'b0;
         end
         if (state == R_DATA && RREADY) ar_cap <= 1'b0;
       end
     end

     // 4 and 6. responses, held until the handshake because they come from registered state
     assign BVALID = (state == W_RESP);
     assign BRESP  = slverr_r ? 2'b10 : 2'b00;     // SLVERR or OKAY; never EXOKAY, never DECERR
     assign RVALID = (state == R_DATA);
     assign RDATA  = rdata_r;
     assign RRESP  = slverr_r ? 2'b10 : 2'b00;

     apb_requester u_apb_requester (
       .PCLK(ACLK), .PRESETn(ARESETn),
       .req_valid(req_valid), .req_ready(req_ready), .req_write(req_write), .req_addr(req_addr),
       .req_wdata(req_wdata), .req_strb(req_strb), .req_prot(req_prot),
       .rsp_valid(rsp_valid), .rsp_rdata(rsp_rdata), .rsp_slverr(rsp_slverr),
       .PSEL(PSEL), .PENABLE(PENABLE), .PWRITE(PWRITE), .PADDR(PADDR), .PWDATA(PWDATA),
       .PSTRB(PSTRB), .PPROT(PPROT), .PRDATA(PRDATA), .PREADY(PREADY), .PSLVERR(PSLVERR)
     );
   endmodule
   ```
   `req_ready` is always 1 when the bridge is in `IDLE` (the requester finished before the bridge did), so the `&& req_ready` in the `IDLE` branch changes nothing today; it keeps the bridge correct if the requester ever changes, and it keeps the port connected.
2. Lint the two RTL files together:
   ```bash
   verilator --lint-only -Wall -Wno-fatal --timescale 1ns/1ps rtl/apb_requester.sv rtl/axi4l_to_apb_bridge.sv --top-module axi4l_to_apb_bridge
   ```
3. In `flist/tb_axi4l_bridge.f` uncomment the `rtl/axi4l_to_apb_bridge.sv` line, then:
   ```bash
   make compile TOP=tb_axi4l_bridge
   ```
4. Trace one write on paper with the spec's timing line in 6.2: AW and W handshake at edge 0, `req_valid` high in cycle 0, requester SETUP in cycle 1, ACCESS in cycle 2, `rsp_valid` in cycle 3, `W_RESP` from cycle 4, B handshake at edge 5 when `BREADY` is already high. Write down which register changes at each edge.

**Check:** the lint prints no `%Error` and no warning that names your lines; the bridge top compiles; your trace reaches `IDLE` again with `aw_cap` and `w_cap` both 0 after edge 5.

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add axi4l_to_apb_bridge RTL"
```

**Report:** the lint output and your edge-by-edge trace.

- [ ] 3.8 done

---

### Step 3.9: Generic transaction, converter, project APB model, scoreboard, environment

**Goal:** everything the bridge testbench shares between the AXI and the AHB tops: `bus_txn`, `axi4l_to_bus_txn`, `bridge_apb_model`, `bridge_scoreboard`, `bridge_env_config` and `bridge_env`, all inside `bridge_env_pkg`.

**Read:** spec sections 5, 7.2, 8.3, 8.6 and 8.8; UVM note, the sections on two inputs with `uvm_analysis_imp_decl`, on the project model and on the environment; APB note, the section on PSLVERR on the far side of a bridge.

**Do:**

1. ```bash
   mkdir -p tb/env
   ```
   Create `tb/env/bus_txn.sv`:
   ```systemverilog
   // What the scoreboard sees from the upstream side, whatever the bus was.
   class bus_txn extends uvm_sequence_item;
     `uvm_object_utils(bus_txn)

     bit [31:0]      addr;
     bit             write;
     bit [31:0]      wdata;
     bit [3:0]       strb;
     bit [31:0]      rdata;
     bit             resp_err;     // 1: the upstream response was an error (SLVERR, or HRESP = 1 in Phase 5)
     upstream_kind_e src;
     time            start_time;
     time            end_time;

     function new(string name = "bus_txn");
       super.new(name);
     endfunction

     virtual function string convert2string();
       return $sformatf("%s %s addr=0x%08h wdata=0x%08h strb=%b rdata=0x%08h err=%0b",
                        src.name(), write ? "WR" : "RD", addr, wdata, strb, rdata, resp_err);
     endfunction
   endclass
   ```
2. Create `tb/env/axi4l_to_bus_txn.sv`:
   ```systemverilog
   // Subscribes to the AXI monitor and republishes every transaction as a bus_txn.
   class axi4l_to_bus_txn extends uvm_subscriber #(axi4l_seq_item);
     `uvm_component_utils(axi4l_to_bus_txn)

     uvm_analysis_port #(bus_txn) ap;

     function new(string name, uvm_component parent);
       super.new(name, parent);
       ap = new("ap", this);
     endfunction

     virtual function void write(axi4l_seq_item t);
       bus_txn b = bus_txn::type_id::create("b");
       b.addr       = t.addr;
       b.write      = t.write;
       b.wdata      = t.wdata;
       b.strb       = t.strb;
       b.rdata      = t.rdata;
       b.resp_err   = (t.resp != 2'b00);
       b.src        = UPSTREAM_AXI4L;
       b.start_time = t.start_time;
       b.end_time   = t.end_time;
       ap.write(b);
     endfunction
   endclass
   ```
3. Create `tb/env/bridge_apb_model.sv`. The registers live in the same byte memory as everything else; what makes them registers is what `write` does to them. The offsets, reset values and masks are package constants (item 7 puts them in `bridge_env_pkg.sv`), so Phase 4's register model can reuse them:
   ```systemverilog
   // The project's view of the APB completer: the seven registers of docs/architecture.md section 5
   // in the register region, plain byte memory in the memory region, PSLVERR everywhere else.
   class bridge_apb_model extends apb_completer_model;
     `uvm_object_utils(bridge_apb_model)

     function new(string name = "bridge_apb_model");
       super.new(name);
     endfunction

     // old with the strobed bytes replaced by those of data
     function bit [31:0] merge(bit [31:0] old, bit [31:0] data, bit [3:0] strb);
       bit [31:0] r = old;
       for (int i = 0; i < 4; i++)
         if (strb[i]) r[8*i +: 8] = data[8*i +: 8];
       return r;
     endfunction

     virtual function bit is_mapped(bit [31:0] addr);
       return bridge_map_pkg::is_mapped(addr);          // holes and the reserved region answer PSLVERR
     endfunction

     // Everything to its reset state: memory cleared, the seven registers reloaded.
     virtual function void reset();
       super.reset();
       super.write(APB_BASE + OFF_ID,         RST_ID,         4'b1111);
       super.write(APB_BASE + OFF_CTRL,       RST_CTRL,       4'b1111);
       super.write(APB_BASE + OFF_CONFIG,     RST_CONFIG,     4'b1111);
       super.write(APB_BASE + OFF_SCRATCH0,   RST_SCRATCH,    4'b1111);
       super.write(APB_BASE + OFF_SCRATCH1,   RST_SCRATCH,    4'b1111);
       super.write(APB_BASE + OFF_INT_EN,     RST_INT_EN,     4'b1111);
       super.write(APB_BASE + OFF_INT_STATUS, RST_INT_STATUS, 4'b1111);
     endfunction

     // Reads need no special case: the bytes in memory already hold the register's visible value.
     virtual function bit [31:0] read(bit [31:0] addr);
       return super.read(addr);
     endfunction

     virtual function void write(bit [31:0] addr, bit [31:0] data, bit [3:0] strb);
       bit [31:0] a   = {addr[31:2], 2'b00};
       bit [31:0] cur = super.read(a);
       if (!is_reg(a)) begin
         super.write(a, data, strb);                                   // memory region: plain bytes
         return;
       end
       case (a[11:0])
         OFF_ID:         ;                                             // RO: the write is ignored, OKAY
         OFF_CTRL:       super.write(a, merge(cur, data, strb) & MASK_CTRL,   4'b1111);
         OFF_CONFIG:     super.write(a, merge(cur, data, strb) & MASK_CONFIG, 4'b1111);
         OFF_SCRATCH0:   super.write(a, data, strb);                   // all 32 bits implemented
         OFF_SCRATCH1:   super.write(a, data, strb);
         OFF_INT_EN:     super.write(a, merge(cur, data, strb) & MASK_INT_EN, 4'b1111);
         OFF_INT_STATUS: super.write(a, cur & ~(merge(32'h0, data, strb) & MASK_INT_STATUS), 4'b1111);  // W1C
         default:        super.write(a, data, strb);                   // not reached: is_reg covers 0x000..0x01B
       endcase
     endfunction
   endclass
   ```
   The W1C line, read slowly: `merge(32'h0, data, strb)` is the written word with unstrobed bytes forced to 0, the mask keeps `PENDING[3:0]`, and every bit written as 1 is cleared from the current value. A write with `PSTRB = 4'b1110` therefore changes nothing, which is what the spec's rule 4 demands.
4. Create `tb/env/bridge_scoreboard.sv`. APB items always arrive first, because the APB transfer completes before the bridge answers upstream, so the APB side is queued and the upstream side does the comparing:
   ```systemverilog
   `uvm_analysis_imp_decl(_up)
   `uvm_analysis_imp_decl(_apb)

   class bridge_scoreboard extends uvm_component;
     `uvm_component_utils(bridge_scoreboard)

     uvm_analysis_imp_up  #(bus_txn,      bridge_scoreboard) up_imp;
     uvm_analysis_imp_apb #(apb_seq_item, bridge_scoreboard) apb_imp;

     virtual clk_rst_if clk_rst_vif;        // the environment sets this before build_phase
     bit [7:0]          default_byte = 8'h00;   // what a never-written memory byte reads; equals apb_config.default_byte

     apb_seq_item apb_q[$];                 // APB transfers waiting for their upstream transaction
     bit [7:0]    ref_mem [bit [31:0]];     // reference memory of the memory region, byte address -> byte

     int n_up, n_apb, n_match, n_mismatch;

     function new(string name, uvm_component parent);
       super.new(name, parent);
       up_imp  = new("up_imp", this);
       apb_imp = new("apb_imp", this);
     endfunction

     function void build_phase(uvm_phase phase);
       super.build_phase(phase);
       if (clk_rst_vif == null) `uvm_fatal("CFG", "bridge_scoreboard: clk_rst_vif is null; the environment must set it")
     endfunction

     // 1. every APB transfer is queued (as a copy, because the monitor's object may be shared)
     function void write_apb(apb_seq_item t);
       apb_seq_item c = apb_seq_item::type_id::create("c");
       c.copy(t);
       apb_q.push_back(c);
       n_apb++;
     endfunction

     // 2. every upstream transaction is paired with the oldest waiting APB transfer and compared
     function void write_up(bus_txn u);
       apb_seq_item a;
       bit ok = 1'b1;
       n_up++;
       if (apb_q.size() == 0) begin
         `uvm_error("SB_MISSING_APB", {"upstream transaction without an APB transfer: ", u.convert2string()})
         n_mismatch++;
         return;
       end
       a = apb_q.pop_front();
       if (u.addr[31:2] != a.addr[31:2]) begin
         ok = 1'b0;
         `uvm_error("SB_FIELD_MISMATCH", $sformatf("addr: upstream 0x%08h, APB 0x%08h", u.addr, a.addr))
       end
       if (u.write != a.write) begin
         ok = 1'b0;
         `uvm_error("SB_FIELD_MISMATCH", $sformatf("write: upstream %0b, APB %0b", u.write, a.write))
       end
       if (u.write && a.write) begin
         if (u.strb != a.strb) begin
           ok = 1'b0;
           `uvm_error("SB_FIELD_MISMATCH", $sformatf("strb: upstream %b, APB %b", u.strb, a.strb))
         end
         for (int i = 0; i < 4; i++)
           if (u.strb[i] && a.strb[i] && (u.wdata[8*i +: 8] != a.wdata[8*i +: 8])) begin
             ok = 1'b0;
             `uvm_error("SB_FIELD_MISMATCH", $sformatf("wdata byte %0d: upstream 0x%08h, APB 0x%08h", i, u.wdata, a.wdata))
           end
       end
       if (u.resp_err != a.slverr) begin
         ok = 1'b0;
         `uvm_error("SB_RESP_MISMATCH", $sformatf("upstream error=%0b but PSLVERR=%0b for %s", u.resp_err, a.slverr, a.convert2string()))
       end
       // an errored transfer carries no valid data and changed nothing: stop here
       if (!a.slverr) begin
         if (!a.write) begin
           if (u.rdata != a.rdata) begin
             ok = 1'b0;
             `uvm_error("SB_RDATA_MISMATCH", $sformatf("upstream rdata 0x%08h, APB PRDATA 0x%08h at 0x%08h", u.rdata, a.rdata, a.addr))
           end
           if (is_mem(a.addr)) begin
             bit [31:0] exp = ref_read(a.addr);
             if (a.rdata != exp) begin
               ok = 1'b0;
               `uvm_error("SB_REF_MEM_MISMATCH", $sformatf("read 0x%08h at 0x%08h, reference memory holds 0x%08h", a.rdata, a.addr, exp))
             end
           end
         end else if (is_mem(a.addr)) begin
           ref_write(a.addr, a.wdata, a.strb);
         end
       end
       if (ok) begin
         n_match++;
         `uvm_info("SB_MATCH", u.convert2string(), UVM_HIGH)
       end else begin
         n_mismatch++;
       end
     endfunction

     function bit [31:0] ref_read(bit [31:0] addr);
       bit [31:0] base = {addr[31:2], 2'b00};
       bit [31:0] data = '0;
       for (int i = 0; i < 4; i++) begin
         bit [31:0] b = base + i;
         data[8*i +: 8] = ref_mem.exists(b) ? ref_mem[b] : default_byte;
       end
       return data;
     endfunction

     function void ref_write(bit [31:0] addr, bit [31:0] data, bit [3:0] strb);
       bit [31:0] base = {addr[31:2], 2'b00};
       for (int i = 0; i < 4; i++) begin
         bit [31:0] b = base + i;
         if (strb[i]) ref_mem[b] = data[8*i +: 8];
       end
     endfunction

     // 5. reset clears everything in flight, in step with bridge_apb_model.reset()
     task run_phase(uvm_phase phase);
       forever begin
         wait (!clk_rst_vif.rst_n);
         apb_q.delete();
         ref_mem.delete();
         `uvm_info("SB_RESET", "reset seen: APB queue and reference memory cleared", UVM_LOW)
         wait (clk_rst_vif.rst_n);
       end
     endtask

     // 3. nothing may be left waiting
     function void check_phase(uvm_phase phase);
       super.check_phase(phase);
       foreach (apb_q[i])
         `uvm_error("SB_EXTRA_APB", {"APB transfer without an upstream transaction: ", apb_q[i].convert2string()})
     endfunction

     // 4.
     function void report_phase(uvm_phase phase);
       super.report_phase(phase);
       `uvm_info("SB_SUMMARY", $sformatf("upstream=%0d apb=%0d matches=%0d mismatches=%0d", n_up, n_apb, n_match, n_mismatch), UVM_LOW)
     endfunction
   endclass
   ```
5. Create `tb/env/bridge_env_config.sv`:
   ```systemverilog
   class bridge_env_config extends uvm_object;
     `uvm_object_utils(bridge_env_config)

     upstream_kind_e    upstream_kind = UPSTREAM_AXI4L;   // which upstream agent the env builds; set by the top
     bit                apb_passive   = 0;                // 1: the APB agent only watches (an RTL completer answers)
     bit                has_coverage  = 1;
     apb_config         apb_cfg;                          // created and filled by the test
     axi4l_config       axi4l_cfg;                        // created by the test when upstream_kind is UPSTREAM_AXI4L
     // Phase 5: ahb_config ahb_cfg;
     virtual clk_rst_if clk_rst_vif;

     function new(string name = "bridge_env_config");
       super.new(name);
     endfunction

     virtual function string convert2string();
       return $sformatf("upstream_kind=%s apb_passive=%0b has_coverage=%0b", upstream_kind.name(), apb_passive, has_coverage);
     endfunction
   endclass
   ```
6. Create `tb/env/bridge_env.sv`:
   ```systemverilog
   class bridge_env extends uvm_env;
     `uvm_component_utils(bridge_env)

     bridge_env_config cfg;           // the test sets this before build_phase
     apb_agent         apb_agt;       // completer role, active or passive
     axi4l_agent       axi4l_agt;     // built when cfg.upstream_kind == UPSTREAM_AXI4L
     axi4l_to_bus_txn  axi4l_conv;
     // Phase 5: AHB branch
     //   ahb_agent      ahb_agt;
     //   ahb_to_bus_txn ahb_conv;
     bridge_apb_model  apb_model;
     bridge_scoreboard scoreboard;
     // Phase 4: register model
     //   bridge_reg_block regmodel; axi4l_reg_adapter axi4l_adapter; apb_reg_adapter apb_adapter; bridge_reg_predictor predictor;

     function new(string name, uvm_component parent);
       super.new(name, parent);
     endfunction

     function void build_phase(uvm_phase phase);
       super.build_phase(phase);
       if (cfg == null)         `uvm_fatal("CFG", "bridge_env: cfg is null; the test must set env.cfg before build")
       if (cfg.apb_cfg == null) `uvm_fatal("CFG", "bridge_env: cfg.apb_cfg is null; the test must create it")
       `uvm_info("ENV", {"config: ", cfg.convert2string()}, UVM_LOW)

       // APB side: completer role, the project model plugged in before the agent exists
       apb_model = bridge_apb_model::type_id::create("apb_model");
       cfg.apb_cfg.role         = APB_COMPLETER;
       cfg.apb_cfg.is_active    = cfg.apb_passive ? UVM_PASSIVE : UVM_ACTIVE;
       cfg.apb_cfg.has_coverage = cfg.has_coverage;
       cfg.apb_cfg.model        = apb_model;
       apb_agt     = apb_agent::type_id::create("apb_agt", this);
       apb_agt.cfg = cfg.apb_cfg;

       // upstream side
       if (cfg.upstream_kind == UPSTREAM_AXI4L) begin
         if (cfg.axi4l_cfg == null) `uvm_fatal("CFG", "bridge_env: cfg.axi4l_cfg is null; the test must create it")
         cfg.axi4l_cfg.has_coverage = cfg.has_coverage;
         axi4l_agt     = axi4l_agent::type_id::create("axi4l_agt", this);
         axi4l_agt.cfg = cfg.axi4l_cfg;
         axi4l_conv    = axi4l_to_bus_txn::type_id::create("axi4l_conv", this);
       end else begin
         // Phase 5: AHB branch
         `uvm_fatal("CFG", "bridge_env: upstream_kind UPSTREAM_AHB arrives in Phase 5")
       end

       scoreboard              = bridge_scoreboard::type_id::create("scoreboard", this);
       scoreboard.clk_rst_vif  = cfg.clk_rst_vif;
       scoreboard.default_byte = cfg.apb_cfg.default_byte;

       // Phase 4: register model
     endfunction

     function void connect_phase(uvm_phase phase);
       super.connect_phase(phase);
       apb_agt.monitor.ap.connect(scoreboard.apb_imp);
       if (cfg.upstream_kind == UPSTREAM_AXI4L) begin
         axi4l_agt.monitor.ap.connect(axi4l_conv.analysis_export);
         axi4l_conv.ap.connect(scoreboard.up_imp);
       end
       // Phase 5: AHB branch
       // Phase 4: register model
     endfunction
   endclass
   ```
   The order in `build_phase` matters: the model goes into `cfg.apb_cfg.model` before `apb_agent::type_id::create`, because the agent's completer driver reads `cfg.model` in its own `build_phase`, which runs right after this one; had it found null, it would have created the plain byte memory and every register would have behaved like RAM.
7. Create `tb/env/bridge_env_pkg.sv`:
   ```systemverilog
   package bridge_env_pkg;
     import uvm_pkg::*;
     `include "uvm_macros.svh"
     import bridge_map_pkg::*;
     import apb_pkg::*;
     import axi4l_pkg::*;
     // Phase 5: import ahb_pkg::*;

     typedef enum {UPSTREAM_AXI4L, UPSTREAM_AHB} upstream_kind_e;

     // The register map of docs/architecture.md section 5, as constants: byte offsets inside the window,
     // reset values, and the mask of implemented bits. Phase 4 builds the register model from the same numbers.
     localparam logic [11:0] OFF_ID = 12'h000, OFF_CTRL = 12'h004, OFF_CONFIG = 12'h008, OFF_SCRATCH0 = 12'h00C,
                             OFF_SCRATCH1 = 12'h010, OFF_INT_EN = 12'h014, OFF_INT_STATUS = 12'h018;
     localparam bit [31:0]   RST_ID = 32'hA5B5_0001, RST_CTRL = 32'h0000_0000, RST_CONFIG = 32'h0000_FF00,
                             RST_SCRATCH = 32'h0000_0000, RST_INT_EN = 32'h0000_0000, RST_INT_STATUS = 32'h0000_000F;
     localparam bit [31:0]   MASK_CTRL = 32'h0000_0007, MASK_CONFIG = 32'h0000_FFFF,
                             MASK_INT_EN = 32'h0000_000F, MASK_INT_STATUS = 32'h0000_000F;

     `include "bus_txn.sv"
     `include "axi4l_to_bus_txn.sv"
     // Phase 5: `include "ahb_to_bus_txn.sv"
     `include "bridge_apb_model.sv"
     `include "bridge_scoreboard.sv"
     // Phase 4: `include "bridge_reg_block.sv"
     // Phase 4: `include "apb_reg_adapter.sv"
     // Phase 4: `include "axi4l_reg_adapter.sv"
     // Phase 5: `include "ahb_reg_adapter.sv"
     // Phase 4: `include "bridge_reg_predictor.sv"
     `include "bridge_env_config.sv"
     `include "bridge_env.sv"
   endpackage
   ```
8. In `flist/tb_axi4l_bridge.f` uncomment the `tb/env/bridge_env_pkg.sv` line, then:
   ```bash
   make compile TOP=tb_axi4l_bridge
   ```

**Check:** the build succeeds. Answer for yourself: after reset, what does a read of offset `0x018` return and why; what does a write of `0x0000_0003` with `PSTRB = 4'b0001` to offset `0x018` leave there; which of the six scoreboard ids fires when the bridge forwards a wrong strobe, and which one when the completer's memory and the reference memory disagree?

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add bus_txn, AXI converter, bridge_apb_model, bridge_scoreboard, bridge_env_config and bridge_env"
```

**Report:** the last 15 lines of the build output and your three answers.

- [ ] 3.9 done

---

### Step 3.10: Base test, smoke test, random test, the real top: the first passing bridge test

**Goal:** `=== TEST PASSED ===` on `tb_axi4l_bridge`, with the scoreboard checking every transaction end to end.

**Read:** spec sections 8.9, 9 (the paragraph on the tops) and 10; UVM note, the section on the test; the `apb_unit_base_test.sv` you typed in step 2.7, which the bridge base test mirrors.

**Do:**

1. ```bash
   mkdir -p tb/tests
   ```
   Create `tb/tests/bridge_base_test.sv`:
   ```systemverilog
   class bridge_base_test extends uvm_test;
     `uvm_component_utils(bridge_base_test)

     bridge_env         env;
     bridge_env_config  env_cfg;
     apb_config         apb_cfg;
     axi4l_config       axi4l_cfg;
     // Phase 5: ahb_config ahb_cfg;
     virtual clk_rst_if clk_rst_vif;

     // set by the top through the config db
     upstream_kind_e upstream_kind = UPSTREAM_AXI4L;
     bit             apb_passive   = 0;      // 1 when the top was built with +define+USE_RTL_COMPLETER

     // knobs, overridable from the command line; derived tests change the defaults before super.build_phase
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
       if (!uvm_config_db#(upstream_kind_e)::get(this, "", "upstream_kind", upstream_kind))
         `uvm_fatal("CFG", "upstream_kind not found; the top must set it")
       void'(uvm_config_db#(bit)::get(this, "", "apb_passive", apb_passive));
       void'($value$plusargs("n_items=%d", n_items));
       void'($value$plusargs("min_wait=%d", min_wait));
       void'($value$plusargs("max_wait=%d", max_wait));
       void'($value$plusargs("slverr_pct=%d", slverr_pct));
       void'($value$plusargs("pready_idle_random=%d", pready_idle_random));

       env_cfg = bridge_env_config::type_id::create("env_cfg");
       env_cfg.upstream_kind = upstream_kind;
       env_cfg.apb_passive   = apb_passive;
       env_cfg.clk_rst_vif   = clk_rst_vif;

       // APB side: the env sets role and is_active; the test sets the completer knobs
       apb_cfg = apb_config::type_id::create("apb_cfg");
       if (!uvm_config_db#(virtual apb_if)::get(this, "", "apb_vif", apb_cfg.vif))
         `uvm_fatal("CFG", "apb_vif not found; the top must set it")
       apb_cfg.min_wait_states    = min_wait;
       apb_cfg.max_wait_states    = max_wait;
       apb_cfg.slverr_pct         = slverr_pct;
       apb_cfg.pready_idle_random = pready_idle_random[0];
       env_cfg.apb_cfg = apb_cfg;

       // upstream side
       if (upstream_kind == UPSTREAM_AXI4L) begin
         axi4l_cfg = axi4l_config::type_id::create("axi4l_cfg");
         if (!uvm_config_db#(virtual axi4l_if)::get(this, "", "axi4l_vif", axi4l_cfg.vif))
           `uvm_fatal("CFG", "axi4l_vif not found; the top must set it")
         env_cfg.axi4l_cfg = axi4l_cfg;
       end
       // Phase 5: AHB branch

       env     = bridge_env::type_id::create("env", this);
       env.cfg = env_cfg;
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
       // Phase 4: regmodel.reset() goes here, while reset is still asserted
       clk_rst_vif.wait_cycles(1);      // A3.1.2: the first VALID may rise only at an edge after ARESETn was first sampled high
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
2. Create `tb/tests/bridge_smoke_test.sv`:
   ```systemverilog
   // One write and one read-back through the bridge, zero wait states, no errors.
   class bridge_smoke_test extends bridge_base_test;
     `uvm_component_utils(bridge_smoke_test)

     function new(string name, uvm_component parent);
       super.new(name, parent);
     endfunction

     virtual task main_seq();
       axi4l_write_seq wr = axi4l_write_seq::type_id::create("wr");
       axi4l_read_seq  rd = axi4l_read_seq::type_id::create("rd");

       wr.addr = APB_BASE + MEM_LO;                  // first memory word, 0x4000_0400
       wr.data = 32'hCAFE_F00D;
       wr.start(env.axi4l_agt.sequencer);
       if (wr.resp != 2'b00) `uvm_error("SMOKE", $sformatf("write returned BRESP=%b", wr.resp))

       rd.addr = wr.addr;
       rd.start(env.axi4l_agt.sequencer);
       if (rd.resp != 2'b00)
         `uvm_error("SMOKE", $sformatf("read returned RRESP=%b", rd.resp))
       else if (rd.data != wr.data)
         `uvm_error("SMOKE", $sformatf("read 0x%08h, expected 0x%08h", rd.data, wr.data))
       else
         `uvm_info("SMOKE", $sformatf("read back 0x%08h as expected", rd.data), UVM_LOW)

       rd.addr = APB_BASE + OFF_ID;                  // a register: ID must hold its reset value
       rd.start(env.axi4l_agt.sequencer);
       if (rd.resp != 2'b00 || rd.data != RST_ID)
         `uvm_error("SMOKE", $sformatf("ID read RRESP=%b data=0x%08h, expected OKAY 0x%08h", rd.resp, rd.data, RST_ID))
     endtask
   endclass
   ```
3. Create `tb/tests/bridge_rand_test.sv`. Twenty percent of the traffic goes to the register region, the rest anywhere in the window, so holes, memory and the reserved region are all visited; nothing in the sequence checks data, the scoreboard does:
   ```systemverilog
   class bridge_rand_test extends bridge_base_test;
     `uvm_component_utils(bridge_rand_test)

     function new(string name, uvm_component parent);
       super.new(name, parent);
     endfunction

     virtual task main_seq();
       axi4l_rand_seq seq = axi4l_rand_seq::type_id::create("seq");
       seq.n_items = n_items;
       seq.addr_lo = APB_BASE;                       // the whole window: holes, memory, reserved
       seq.addr_hi = APB_BASE + RSVD_HI;
       seq.alt_lo  = APB_BASE + REG_LO;              // and the register region, which is too small to hit by chance
       seq.alt_hi  = APB_BASE + REG_HI;
       seq.pct_alt = 20;
       seq.start(env.axi4l_agt.sequencer);
     endtask
   endclass
   ```
   In the AXI environment the register region is checked by the scoreboard for pairing, response and `rdata` equality only; the register values themselves are checked by the register layer in Phase 4.
4. Create `tb/tests/bridge_test_pkg.sv`:
   ```systemverilog
   package bridge_test_pkg;
     import uvm_pkg::*;
     `include "uvm_macros.svh"
     import bridge_map_pkg::*;
     import apb_pkg::*;
     import axi4l_pkg::*;
     // Phase 5: import ahb_pkg::*;
     import bridge_env_pkg::*;

     `include "bridge_base_test.sv"
     `include "bridge_smoke_test.sv"
     `include "bridge_rand_test.sv"
     // step 3.12: `include "bridge_wait_test.sv"
     // step 3.12: `include "bridge_err_test.sv"
     // step 3.12: `include "bridge_b2b_test.sv"
     // step 3.12: `include "bridge_passive_apb_test.sv"
     // Phase 4:   `include "bridge_reg_hw_reset_test.sv"
     // Phase 4:   `include "bridge_reg_bitbash_test.sv"
     // Phase 4:   `include "bridge_reg_access_test.sv"
     // Phase 6:   `include "bridge_reset_test.sv"
     // Phase 6:   `include "bridge_stress_test.sv"
   endpackage
   ```
5. Replace the whole of `tb/top/tb_axi4l_bridge.sv` with the real top:
   ```systemverilog
   module tb_axi4l_bridge;
     import uvm_pkg::*;
     `include "uvm_macros.svh"
     import bridge_map_pkg::*;
     import bridge_env_pkg::*;      // upstream_kind_e for the config db
     import bridge_test_pkg::*;     // compiles the tests so the factory knows them

   `ifndef APB_MEM_WS
     `define APB_MEM_WS 0
   `endif

     clk_rst_if clk_rst ();
     axi4l_if   axi4l_vif (.ACLK(clk_rst.clk), .ARESETn(clk_rst.rst_n));
     apb_if     apb_vif   (.PCLK(clk_rst.clk), .PRESETn(clk_rst.rst_n));

     axi4l_to_apb_bridge u_dut (
       .ACLK(clk_rst.clk), .ARESETn(clk_rst.rst_n),
       .AWADDR(axi4l_vif.AWADDR), .AWPROT(axi4l_vif.AWPROT), .AWVALID(axi4l_vif.AWVALID), .AWREADY(axi4l_vif.AWREADY),
       .WDATA(axi4l_vif.WDATA), .WSTRB(axi4l_vif.WSTRB), .WVALID(axi4l_vif.WVALID), .WREADY(axi4l_vif.WREADY),
       .BRESP(axi4l_vif.BRESP), .BVALID(axi4l_vif.BVALID), .BREADY(axi4l_vif.BREADY),
       .ARADDR(axi4l_vif.ARADDR), .ARPROT(axi4l_vif.ARPROT), .ARVALID(axi4l_vif.ARVALID), .ARREADY(axi4l_vif.ARREADY),
       .RDATA(axi4l_vif.RDATA), .RRESP(axi4l_vif.RRESP), .RVALID(axi4l_vif.RVALID), .RREADY(axi4l_vif.RREADY),
       .PSEL(apb_vif.PSEL), .PENABLE(apb_vif.PENABLE), .PWRITE(apb_vif.PWRITE), .PADDR(apb_vif.PADDR),
       .PWDATA(apb_vif.PWDATA), .PSTRB(apb_vif.PSTRB), .PPROT(apb_vif.PPROT),
       .PRDATA(apb_vif.PRDATA), .PREADY(apb_vif.PREADY), .PSLVERR(apb_vif.PSLVERR)
     );

   `ifdef USE_RTL_COMPLETER
     // Your Phase 2 memory answers the APB side; the APB agent is then passive (step 3.12).
     apb_mem_completer #(.WAIT_STATES(`APB_MEM_WS)) u_mem (
       .PCLK(clk_rst.clk), .PRESETn(clk_rst.rst_n),
       .PSEL(apb_vif.PSEL), .PENABLE(apb_vif.PENABLE), .PWRITE(apb_vif.PWRITE), .PADDR(apb_vif.PADDR),
       .PWDATA(apb_vif.PWDATA), .PSTRB(apb_vif.PSTRB), .PPROT(apb_vif.PPROT),
       .PREADY(apb_vif.PREADY), .PRDATA(apb_vif.PRDATA), .PSLVERR(apb_vif.PSLVERR)
     );
   `endif

     // step 3.11: bind module instance

     initial begin
       uvm_config_db#(virtual clk_rst_if)::set(null, "uvm_test_top", "clk_rst_vif", clk_rst);
       uvm_config_db#(virtual axi4l_if)::set(null, "uvm_test_top", "axi4l_vif", axi4l_vif);
       uvm_config_db#(virtual apb_if)::set(null, "uvm_test_top", "apb_vif", apb_vif);
       uvm_config_db#(upstream_kind_e)::set(null, "uvm_test_top", "upstream_kind", UPSTREAM_AXI4L);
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
   The top tells the environment which bus it has (`upstream_kind`) and whether an RTL completer is present (`apb_passive`); the test name alone selects the traffic. The same test classes run unchanged on `tb_ahb_bridge` in Phase 5.
6. In `flist/tb_axi4l_bridge.f` uncomment the `rtl/apb_mem_completer.sv` and `tb/tests/bridge_test_pkg.sv` lines. The memory is compiled in every build and instantiated only under `USE_RTL_COMPLETER`; a warning that it is an unused module in the other builds is harmless.
7. ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_smoke_test
   ```
8. ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_rand_test PLUSARGS="+n_items=200"
   ```
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_rand_test SEED=2 PLUSARGS="+n_items=200"
   ```
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_rand_test SEED=3 PLUSARGS="+n_items=200" VERB=UVM_HIGH
   ```
   `VERB=UVM_HIGH` sets the verbosity through the Makefile's `VERB` variable; a `+UVM_VERBOSITY` inside `PLUSARGS` would be ignored, because the Makefile's own `+UVM_VERBOSITY=$(VERB)` comes first on the command line and `$value$plusargs` takes the first match. In the third log find one `AXI4L_MON` line, the `APB_MON` line of the same transfer just before it, and the `SB_MATCH` line after it: that is one transaction travelling through the bridge, the two monitors and the scoreboard.
9. Look at one transaction end to end in Surfer:
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_smoke_test WAVES=1
   ```
   ```bash
   make waves TOP=tb_axi4l_bridge TEST=bridge_smoke_test
   ```
   Press Space and enter `scope_add tb_axi4l_bridge.axi4l_vif`, then Space and `scope_add tb_axi4l_bridge.apb_vif`, then Shift+F. Find the first write after reset: the edge where `AWVALID`, `AWREADY`, `WVALID` and `WREADY` are all high (the two handshakes, in the same cycle because both delays are zero), then `PSEL` rising with `PENABLE` low (SETUP), `PENABLE` high with `PREADY` high (ACCESS, completing), then `BVALID` high with `BRESP = 0` and the edge where `BREADY` is also high (the B handshake). Count the edges from the AW handshake to the B handshake: five, as the spec's timing line in 6.2 says. Then find the read: `ARVALID`/`ARREADY`, SETUP, ACCESS with `PRDATA = CAFEF00D`, `RVALID` with `RDATA = CAFEF00D`.

**Check:** the smoke log contains the topology table (one indented row per instance, leaf names only, no dotted paths): under `uvm_test_top` and `env`, `axi4l_agt` with `coverage`, `driver`, `monitor` and `sequencer`, `apb_agt` with `cmp_driver`, `coverage` and `monitor`, plus `axi4l_conv` and `scoreboard`; the `SMOKE` line `read back 0xcafef00d as expected`; an `SB_SUMMARY` line with `upstream=3 apb=3 matches=3 mismatches=0`; `UVM_ERROR :    0`; `=== TEST PASSED ===`. The three random runs end with `200 items sent, 200 completed`, `SB_SUMMARY ... upstream=200 apb=200 matches=200 mismatches=0` and `=== TEST PASSED ===`. In Surfer you counted five edges from the AW handshake to the B handshake.

If it fails: `ROADMAP.md` section 6 applies. The first-time mistakes specific to this step: a `uvm_config_db` get of `upstream_kind` with a type other than `upstream_kind_e` (fatal at build), a missing `+incdir+tb/env` or `+incdir+tb/tests` (file not found at compile), and `env.cfg` not set before `create` of the env's children (fatal naming `bridge_env`). A run that ends at time 0 means the objection was never raised; a run that ends with `PH_TIMEOUT` means a handshake never completed, and the waveform shows which VALID is still waiting.

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add bridge base test, smoke and random tests, and the real tb_axi4l_bridge top; first passing bridge test"
```

**Report:** the complete `sim.log` of the smoke run, the `SB_SUMMARY` and banner lines of the three random runs, and the three log lines of item 8 (one transaction through monitor, monitor and scoreboard).

- [ ] 3.10 done

---

### Step 3.11: The AXI checker, the bind module, and seeing both checkers fail

**Goal:** `axi4l_sva` with every rule of the spec section 8.10, both checkers bound into the design from outside, two `checker alive` lines in every log, and proof that each checker fires on a real bug.

**Read:** spec section 8.10 (the `axi4l_sva` table and the bind modules) and 7.4; SVA note, the sections on bookkeeping in `always_ff`, on the checker module skeleton, on reset-behavior rules without `disable iff`, and on attaching a checker with bind; AXI note, the section on the checker.

**Do:**

1. Create `tb/sva/axi4l_sva.sv`:
   ```systemverilog
   // AXI4-Lite protocol checker for axi4l_to_apb_bridge (IHI 0022H.c A3.1.2, A3.2.1, A3.3.1, B1.1.1).
   // Bound by module name, so the port names are the bridge's port names exactly.
   module axi4l_sva #(
     parameter int MAX_RESP = bridge_map_pkg::MAX_APB_WAIT_STATES + 8   // testbench bound, not a protocol rule
   ) (
     input logic        ACLK,
     input logic        ARESETn,
     input logic [31:0] AWADDR,
     input logic [2:0]  AWPROT,
     input logic        AWVALID,
     input logic        AWREADY,
     input logic [31:0] WDATA,
     input logic [3:0]  WSTRB,
     input logic        WVALID,
     input logic        WREADY,
     input logic [1:0]  BRESP,
     input logic        BVALID,
     input logic        BREADY,
     input logic [31:0] ARADDR,
     input logic [2:0]  ARPROT,
     input logic        ARVALID,
     input logic        ARREADY,
     input logic [31:0] RDATA,
     input logic [1:0]  RRESP,
     input logic        RVALID,
     input logic        RREADY
   );
     import uvm_pkg::*;
     `include "uvm_macros.svh"

     initial $display("checker alive: %m");

     // Bookkeeping: 1 from the AW, W or AR handshake until the matching B or R handshake.
     logic aw_done, w_done, ar_done;

     always_ff @(posedge ACLK or negedge ARESETn) begin
       if (!ARESETn) begin
         aw_done <= 1'b0;
         w_done  <= 1'b0;
         ar_done <= 1'b0;
       end else begin
         if (AWVALID && AWREADY) aw_done <= 1'b1;
         if (WVALID  && WREADY)  w_done  <= 1'b1;
         if (ARVALID && ARREADY) ar_done <= 1'b1;
         if (BVALID  && BREADY) begin
           aw_done <= 1'b0;
           w_done  <= 1'b0;
         end
         if (RVALID  && RREADY)  ar_done <= 1'b0;
       end
     end

     // Protocol rules (disabled during reset). A3.2.1: VALID stays high with a stable payload until the handshake.

     a_axi_awvalid_stable: assert property (@(posedge ACLK) disable iff (!ARESETn)
         (AWVALID && !AWREADY) |-> ##1 (AWVALID && $stable(AWADDR) && $stable(AWPROT)))
       else `uvm_error("AXI4L_SVA", $sformatf("%m a_axi_awvalid_stable: AWVALID=%0b AWADDR=0x%08h", $sampled(AWVALID), $sampled(AWADDR)))

     a_axi_wvalid_stable: assert property (@(posedge ACLK) disable iff (!ARESETn)
         (WVALID && !WREADY) |-> ##1 (WVALID && $stable(WDATA) && $stable(WSTRB)))
       else `uvm_error("AXI4L_SVA", $sformatf("%m a_axi_wvalid_stable: WVALID=%0b WDATA=0x%08h WSTRB=%b", $sampled(WVALID), $sampled(WDATA), $sampled(WSTRB)))

     a_axi_arvalid_stable: assert property (@(posedge ACLK) disable iff (!ARESETn)
         (ARVALID && !ARREADY) |-> ##1 (ARVALID && $stable(ARADDR) && $stable(ARPROT)))
       else `uvm_error("AXI4L_SVA", $sformatf("%m a_axi_arvalid_stable: ARVALID=%0b ARADDR=0x%08h", $sampled(ARVALID), $sampled(ARADDR)))
     // The three rules above check the Manager. With this project's one-transaction driver and READY-high-when-idle bridge they can never trigger (VALID is only raised when READY is already high); they are here for a Manager with outstanding requests, a stretch goal.

     a_axi_bvalid_stable: assert property (@(posedge ACLK) disable iff (!ARESETn)
         (BVALID && !BREADY) |-> ##1 (BVALID && $stable(BRESP)))
       else `uvm_error("AXI4L_SVA", $sformatf("%m a_axi_bvalid_stable: BVALID=%0b BREADY=%0b BRESP=%b", $sampled(BVALID), $sampled(BREADY), $sampled(BRESP)))

     a_axi_rvalid_stable: assert property (@(posedge ACLK) disable iff (!ARESETn)
         (RVALID && !RREADY) |-> ##1 (RVALID && $stable(RDATA) && $stable(RRESP)))
       else `uvm_error("AXI4L_SVA", $sformatf("%m a_axi_rvalid_stable: RVALID=%0b RREADY=%0b RDATA=0x%08h", $sampled(RVALID), $sampled(RREADY), $sampled(RDATA)))

     // A3.3.1: no response before the request handshakes

     a_axi_b_after_aw_w: assert property (@(posedge ACLK) disable iff (!ARESETn)
         BVALID |-> (aw_done && w_done))
       else `uvm_error("AXI4L_SVA", $sformatf("%m a_axi_b_after_aw_w: BVALID with aw_done=%0b w_done=%0b", $sampled(aw_done), $sampled(w_done)))

     a_axi_r_after_ar: assert property (@(posedge ACLK) disable iff (!ARESETn)
         RVALID |-> ar_done)
       else `uvm_error("AXI4L_SVA", $sformatf("%m a_axi_r_after_ar: RVALID without an outstanding AR"))

     // B1.1.1: EXOKAY does not exist on AXI4-Lite (both channels in one label)

     a_axi_no_exokay: assert property (@(posedge ACLK) disable iff (!ARESETn)
         !((BVALID && BRESP == 2'b01) || (RVALID && RRESP == 2'b01)))
       else `uvm_error("AXI4L_SVA", $sformatf("%m a_axi_no_exokay: BRESP=%b RRESP=%b", $sampled(BRESP), $sampled(RRESP)))

     // Testbench rules: a response within MAX_RESP cycles of a complete request

     a_axi_bounded_write: assert property (@(posedge ACLK) disable iff (!ARESETn)
         (aw_done && w_done && !BVALID) |-> ##[1:MAX_RESP] BVALID)
       else `uvm_error("AXI4L_SVA", $sformatf("%m a_axi_bounded_write: no BVALID within %0d cycles (testbench rule)", MAX_RESP))

     a_axi_bounded_read: assert property (@(posedge ACLK) disable iff (!ARESETn)
         (ar_done && !RVALID) |-> ##[1:MAX_RESP] RVALID)
       else `uvm_error("AXI4L_SVA", $sformatf("%m a_axi_bounded_read: no RVALID within %0d cycles (testbench rule)", MAX_RESP))

     // Reset rule (no disable iff). A3.1.2: every VALID low during reset; the bridge's two VALIDs
     // still low at the first edge where ARESETn is sampled high. One label, one property.

     a_axi_valid_low_in_reset: assert property (@(posedge ACLK)
         (!ARESETn || $rose(ARESETn)) |->
           (!BVALID && !RVALID && (ARESETn || (!AWVALID && !WVALID && !ARVALID))))
       else `uvm_error("AXI4L_SVA", $sformatf("%m a_axi_valid_low_in_reset: AW=%0b W=%0b AR=%0b B=%0b R=%0b ARESETn=%0b",
                       $sampled(AWVALID), $sampled(WVALID), $sampled(ARVALID), $sampled(BVALID), $sampled(RVALID), $sampled(ARESETn)))

     // Covers (counted with --coverage-user)

     c_axi_aw_before_w: cover property (@(posedge ACLK) disable iff (!ARESETn)
         (AWVALID && AWREADY && !w_done && !(WVALID && WREADY)));
     c_axi_w_before_aw: cover property (@(posedge ACLK) disable iff (!ARESETn)
         (WVALID && WREADY && !aw_done && !(AWVALID && AWREADY)));
     c_axi_same_cycle: cover property (@(posedge ACLK) disable iff (!ARESETn)
         (AWVALID && AWREADY && WVALID && WREADY));
     c_axi_bready_backpressure: cover property (@(posedge ACLK) disable iff (!ARESETn)
         (BVALID && !BREADY) ##1 (BVALID && BREADY));
     c_axi_rready_backpressure: cover property (@(posedge ACLK) disable iff (!ARESETn)
         (RVALID && !RREADY) ##1 (RVALID && RREADY));
     c_axi_slverr_b: cover property (@(posedge ACLK) disable iff (!ARESETn)
         (BVALID && BREADY && BRESP == 2'b10));
     c_axi_slverr_r: cover property (@(posedge ACLK) disable iff (!ARESETn)
         (RVALID && RREADY && RRESP == 2'b10));
   endmodule
   ```
2. Create `tb/sva/tb_axi4l_bridge_binds.sv`:
   ```systemverilog
   // Attaches the checkers to the design by module name: every apb_requester (there is one inside
   // the bridge) gets an apb_sva, every axi4l_to_apb_bridge gets an axi4l_sva. The RTL files are not edited.
   module tb_axi4l_bridge_binds;
     bind apb_requester       apb_sva   u_apb_sva   (.*);
     bind axi4l_to_apb_bridge axi4l_sva u_axi4l_sva (.*);
   endmodule
   ```
   `(.*)` connects each checker port to the signal of the same name in the target module. `apb_requester` has more ports than `apb_sva` (the `req_*` and `rsp_*` ones); those are simply not connected. A checker port with no matching name in the target is an elaboration error, which is how a typo in a port name is caught.
3. In `tb/top/tb_axi4l_bridge.sv` replace the line `// step 3.11: bind module instance` with:
   ```systemverilog
     tb_axi4l_bridge_binds u_binds ();
   ```
4. In `flist/tb_axi4l_bridge.f` uncomment the three lines `tb/sva/apb_sva.sv`, `tb/sva/axi4l_sva.sv` and `tb/sva/tb_axi4l_bridge_binds.sv` (they stay in that order, after the test package and before the top).
5. ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_smoke_test
   ```
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_rand_test SEED=4 PLUSARGS="+n_items=200"
   ```
   ```bash
   grep "checker alive" sim/runs/tb_axi4l_bridge/bridge_smoke_test/seed_1/sim.log
   ```
   Both runs must still pass, and the grep must print exactly two lines: `checker alive: tb_axi4l_bridge.u_dut.u_apb_requester.u_apb_sva` and `checker alive: tb_axi4l_bridge.u_dut.u_axi4l_sva`.
6. Prove the covers are reachable: run the random test with coverage and look at the report, using the `verilator_coverage` command of step 2.10 on `sim/runs/tb_axi4l_bridge/bridge_rand_test/seed_4/coverage.dat`:
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_rand_test SEED=4 COV=1 PLUSARGS="+n_items=200"
   ```
   `c_axi_aw_before_w`, `c_axi_w_before_aw`, `c_axi_same_cycle`, `c_axi_bready_backpressure`, `c_axi_rready_backpressure`, `c_axi_slverr_b` and `c_axi_slverr_r` must all have a count above zero (the errors come from holes and the reserved region).
7. First sabotage, in the bridge. In `rtl/axi4l_to_apb_bridge.sv` change the line
   ```systemverilog
         W_RESP:  if (BREADY) state_n = IDLE;
   ```
   to
   ```systemverilog
         W_RESP:  state_n = IDLE;
   ```
   so that `BVALID` is high for one cycle whether or not the Manager was ready. Run:
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_rand_test SEED=4 PLUSARGS="+n_items=200"
   ```
   The first write whose `bready_delay` is not zero makes `a_axi_bvalid_stable` fire. The capture flags are cleared only by a B handshake (spec section 6.2 rule 4), so the bridge then repeats the same APB write every few cycles until `BREADY` is high; the extra APB transfer shifts the scoreboard's queue, and the following transactions report `SB_FIELD_MISMATCH`. After ten errors the quit count set by the base test stops the run: the UVM summary appears, with no banner; that is the expected shape of this failure. Read which labels and ids fired before the quit count stopped the run.
8. Undo and rerun:
   ```bash
   git checkout -- rtl/axi4l_to_apb_bridge.sv
   ```
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_rand_test SEED=4 PLUSARGS="+n_items=200"
   ```
9. Second sabotage, in the shared requester. In `rtl/apb_requester.sv` change
   ```systemverilog
       PENABLE = (state == ACCESS);
   ```
   to
   ```systemverilog
       PENABLE = (state != IDLE);
   ```
   so that `PENABLE` rises together with `PSEL` and the SETUP cycle disappears. Run the smoke test:
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_smoke_test
   ```
   `a_apb_first_cycle_is_setup` fires at the first transfer. The UVM completer then never sees a SETUP cycle, so it never answers, `a_apb_bounded_wait` and `a_axi_bounded_write` fire some cycles later, and the run ends without a banner: with `PH_TIMEOUT`, or stopped by the quit count of ten errors if `a_axi_bounded_write` keeps failing at every following edge.
10. Undo and rerun:
    ```bash
    git checkout -- rtl/apb_requester.sv
    ```
    ```bash
    make sim TOP=tb_axi4l_bridge TEST=bridge_smoke_test
    ```

**Check:** the final smoke and random runs pass with two `checker alive` lines each and `git status --short` shows no change under `rtl/`; item 7 produced `UVM_ERROR` lines with id `AXI4L_SVA` whose text contains `a_axi_bvalid_stable`, followed by `SB_FIELD_MISMATCH` lines from the scoreboard; item 9 produced `UVM_ERROR` lines with id `APB_SVA` whose text contains `a_apb_first_cycle_is_setup`; the coverage report of item 6 shows all seven `c_axi_*` covers hit.

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add axi4l_sva and tb_axi4l_bridge_binds; bind both checkers into the bridge"
```

**Report:** the two `checker alive` lines, the first three `UVM_ERROR` lines of item 7 and of item 9, the cover lines of the coverage report, and the summary of the final passing smoke run.

- [ ] 3.11 done

---

### Step 3.12: Wait-state, error, back-to-back and passive-APB tests

**Goal:** the four remaining Phase 3 tests of the spec section 10, each passing on several seeds, including the one that proves the APB agent works as a pure observer.

**Read:** spec section 10 (the four rows) and 7.4, 7.5; UVM note, the section on a derived test.

**Do:**

1. Create `tb/tests/bridge_wait_test.sv`. The test only changes knob defaults; plusargs still override them because the base class reads the plusargs after these lines:
   ```systemverilog
   // Random APB wait states 0..8 and random PREADY while idle, on the random traffic of bridge_rand_test.
   class bridge_wait_test extends bridge_rand_test;
     `uvm_component_utils(bridge_wait_test)

     function new(string name, uvm_component parent);
       super.new(name, parent);
     endfunction

     function void build_phase(uvm_phase phase);
       max_wait           = 8;
       pready_idle_random = 1;
       super.build_phase(phase);
     endfunction
   endclass
   ```
2. Create `tb/tests/bridge_err_test.sv`:
   ```systemverilog
   // Holes, memory and the reserved region, plus twenty percent random PSLVERR on mapped addresses.
   class bridge_err_test extends bridge_rand_test;
     `uvm_component_utils(bridge_err_test)

     function new(string name, uvm_component parent);
       super.new(name, parent);
     endfunction

     function void build_phase(uvm_phase phase);
       slverr_pct = 20;
       super.build_phase(phase);
     endfunction

     virtual task main_seq();
       axi4l_rand_seq seq = axi4l_rand_seq::type_id::create("seq");
       seq.n_items = n_items;
       seq.addr_lo = APB_BASE + HOLE_LO;             // holes, then memory, then reserved
       seq.addr_hi = APB_BASE + RSVD_HI;
       seq.alt_lo  = APB_BASE + RSVD_LO;             // extra weight on the reserved region
       seq.alt_hi  = APB_BASE + RSVD_HI;
       seq.pct_alt = 30;
       seq.start(env.axi4l_agt.sequencer);
     endtask
   endclass
   ```
3. Create `tb/tests/bridge_b2b_test.sv`. Zero response delay and request delays of 0 or 1 give AW before W, W before AW and both together, with the next transaction offered as soon as the previous response is taken:
   ```systemverilog
   // Back-to-back: BREADY and RREADY already high, AW and W in every order, no gaps between transactions.
   class bridge_b2b_test extends bridge_rand_test;
     `uvm_component_utils(bridge_b2b_test)

     function new(string name, uvm_component parent);
       super.new(name, parent);
     endfunction

     virtual task main_seq();
       axi4l_rand_seq seq = axi4l_rand_seq::type_id::create("seq");
       seq.n_items       = n_items;
       seq.addr_lo       = APB_BASE;
       seq.addr_hi       = APB_BASE + RSVD_HI;
       seq.alt_lo        = APB_BASE + REG_LO;
       seq.alt_hi        = APB_BASE + REG_HI;
       seq.pct_alt       = 20;
       seq.max_req_delay = 1;
       seq.max_rsp_delay = 0;
       seq.start(env.axi4l_agt.sequencer);
     endtask
   endclass
   ```
4. Create `tb/tests/bridge_passive_apb_test.sv`:
   ```systemverilog
   // The APB agent only watches: your RTL memory from Phase 2 answers the bridge. Needs a build with
   // DEFINES=+define+USE_RTL_COMPLETER, which instantiates apb_mem_completer in the top and sets apb_passive.
   // The RTL memory implements the memory region only, so the traffic stays there plus a few holes.
   class bridge_passive_apb_test extends bridge_rand_test;
     `uvm_component_utils(bridge_passive_apb_test)

     function new(string name, uvm_component parent);
       super.new(name, parent);
     endfunction

     virtual task main_seq();
       axi4l_rand_seq seq = axi4l_rand_seq::type_id::create("seq");
       if (!apb_passive)
         `uvm_fatal("TEST", "bridge_passive_apb_test needs a build with DEFINES=+define+USE_RTL_COMPLETER")
       seq.n_items = n_items;
       seq.addr_lo = APB_BASE + MEM_LO;
       seq.addr_hi = APB_BASE + MEM_HI;
       seq.alt_lo  = APB_BASE + HOLE_LO;             // the RTL memory answers holes with PSLVERR
       seq.alt_hi  = APB_BASE + HOLE_HI;
       seq.pct_alt = 10;
       seq.start(env.axi4l_agt.sequencer);
     endtask
   endclass
   ```
5. In `tb/tests/bridge_test_pkg.sv` uncomment the four `step 3.12` includes.
6. Wait states and idle PREADY, two seeds, then one run with coverage:
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_wait_test PLUSARGS="+n_items=200"
   ```
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_wait_test SEED=2 PLUSARGS="+n_items=200"
   ```
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_wait_test SEED=3 COV=1 PLUSARGS="+n_items=300"
   ```
   Look at the coverage report of the third run (the `verilator_coverage` command of step 2.10, on this run's `coverage.dat`): `cg_apb.cp_wait.many`, `c_apb_pready_high_in_setup`, `c_apb_read_waited` and `cg_axi4l.cp_bready_delay.some` must be hit.
7. Errors, two seeds:
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_err_test PLUSARGS="+n_items=200"
   ```
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_err_test SEED=2 PLUSARGS="+n_items=200" VERB=UVM_HIGH
   ```
   In the second log find an `APB_MON` line with `slverr=1`, the `AXI4L_MON` line of the same transaction with `resp=10`, and confirm no `SB_` error follows it: the scoreboard saw the error on both sides and skipped the data checks.
8. Back-to-back, two seeds:
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_b2b_test PLUSARGS="+n_items=300"
   ```
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_b2b_test SEED=2 COV=1 PLUSARGS="+n_items=300"
   ```
   In the coverage report of the second run `cg_axi4l.cp_order` must show all three bins hit.
9. Passive APB agent with your RTL memory, two seeds, the second with wait states in the memory:
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_passive_apb_test DEFINES=+define+USE_RTL_COMPLETER PLUSARGS="+n_items=200"
   ```
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_passive_apb_test SEED=2 DEFINES="+define+USE_RTL_COMPLETER +define+APB_MEM_WS=3" PLUSARGS="+n_items=200"
   ```
   The build directory of these runs is `sim/build/tb_axi4l_bridge_USE_RTL_COMPLETER...`, separate from the normal build, because the define changes the binary.
10. Run the passive test once without the define, to see the guard:
    ```bash
    make sim TOP=tb_axi4l_bridge TEST=bridge_passive_apb_test PLUSARGS="+n_items=10"
    ```
    It must stop with the `UVM_FATAL` from the test naming `USE_RTL_COMPLETER`.

**Check:** the nine runs of items 6 to 9 print `=== TEST PASSED ===` with `mismatches=0` in `SB_SUMMARY`; no `AXI4L_SVA` or `APB_SVA` error appears in any of them (if a rule fires with `+pready_idle_random`, the rule is wrong, not the completer: report it); the topology of the passive runs shows `monitor` and `coverage` indented under `apb_agt` but no `cmp_driver`, and the `APB_AGENT` config line says `is_active=UVM_PASSIVE role=APB_COMPLETER`; the coverage bins of items 6 and 8 are hit; item 10 ends with the expected fatal.

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add bridge_wait_test, bridge_err_test, bridge_b2b_test and bridge_passive_apb_test"
```

**Report:** the `SB_SUMMARY` and banner lines of all nine passing runs, the topology table of one passive run, the three log lines of item 7, and the `cp_order` and `cp_wait` parts of the two coverage reports.

- [ ] 3.12 done

---

### Step 3.13: Changelog, pull request, tag v0.2.0

**Goal:** the phase is merged into `main` and released as `v0.2.0`.

**Read:** git note, the sections on pull requests, tags and the changelog.

**Do:**

1. Add to `CHANGELOG.md` under `## [Unreleased]` a `### Added` list with one line each: `axi4l_if` and the AXI4-Lite Manager agent (driver with independent AW and W threads and response back-pressure, monitor, coverage `cg_axi4l`, sequences); the shared RTL `apb_requester` with its plain testbench; the RTL `axi4l_to_apb_bridge`; `bus_txn`, `axi4l_to_bus_txn`, `bridge_apb_model` (registers of section 5, memory, PSLVERR on unmapped), `bridge_scoreboard` with reference memory, `bridge_env_config` and `bridge_env`; `bridge_base_test` and the six tests `bridge_smoke_test`, `bridge_rand_test`, `bridge_wait_test`, `bridge_err_test`, `bridge_b2b_test`, `bridge_passive_apb_test`; `axi4l_sva` and `tb_axi4l_bridge_binds`, with both checkers seen failing on injected mistakes. Add a `### Changed` line: the AXI response delays `bready_delay` and `rready_delay` count cycles of back-pressure after VALID is seen (step 3.4 explains why).
2. Tick every box of this file, then:
   ```bash
   git add -A
   ```
   ```bash
   git commit -m "Update the changelog, tick Phase 3"
   ```
   ```bash
   git push -u origin feat/phase3-axi4l-bridge
   ```
   ```bash
   gh pr create --fill
   ```
   ```bash
   gh pr view --web
   ```
   Read the diff once, top to bottom. It is the largest of the project so far; look especially at `rtl/`, because that is what the checkers will be trusted against in Phase 8. Then:
   ```bash
   gh pr merge --merge --delete-branch
   ```
   ```bash
   git switch main
   ```
   ```bash
   git pull
   ```
3. Tag and release:
   ```bash
   git tag -a v0.2.0 -m "AXI4-Lite VIP, apb_requester, axi4l_to_apb_bridge, generic scoreboard, bound checkers"
   ```
   ```bash
   git push origin v0.2.0
   ```
   ```bash
   gh release create v0.2.0 --generate-notes --title "v0.2.0 AXI4-Lite VIP and bridge"
   ```

**Check:** `git tag` lists `v0.1.0` and `v0.2.0`; the GitHub page shows the release; `gh pr list` is empty; `git log --oneline | head -3` on `main` shows the merge commit.

**Report:** the release URL and one paragraph in your own words: what the scoreboard can and cannot check today (think about the register region), and what the register model of Phase 4 will add.

- [ ] 3.13 done
