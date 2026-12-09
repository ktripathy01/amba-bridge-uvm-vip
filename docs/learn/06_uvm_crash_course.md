# UVM crash course for this project

UVM is the Universal Verification Methodology: a library of SystemVerilog classes plus a set of conventions for building testbenches that can be reused. This note covers the part of UVM this project uses, with the project's own names. The roadmap tells you when to read each section. Read sections 1 to 4 before you type your first component.

**Code in this note versus code in the roadmap:** the listings here teach the shape of each class. Message texts, comments and small details can differ from the files the roadmap has you type; where they differ, the roadmap's phase files win, because later steps, the checkers and the Python runner depend on their exact text.

Every class below extends a UVM base class. The SystemVerilog note explains the language features this note takes for granted: handles, inheritance, virtual methods, parameterized classes, constraints, queues and associative arrays. When a term is new, it is defined where it first appears.

The library is the Accellera reference implementation of IEEE 1800.2-2020, tag `2020.3.1`, compiled with `+define+UVM_NO_DPI` on Verilator 5.054. Three consequences run through the whole note. The code follows the IEEE 1800.2 API and not the older UVM 1.2 API that most tutorials show (section 15). The library reads only `+UVM_TESTNAME` from the command line, so the base test reads every other plusarg itself (section 12.2). Every snippet obeys docs/architecture.md section 13.

Terminology: on APB the side that starts a transfer is the Requester and the side that answers is the Completer. On AXI and AHB the two sides are the Manager and the Subordinate. Older documents, and the UVM library itself, say master and slave.

---

## 1. What UVM is and how a run unfolds

### 1.1 Structure and data

A testbench has structure and data. Structure is the fixed tree of components: the test at the top, the environment under it, agents under the environment, a driver and a monitor inside each agent. Data is what flows through the tree: transactions, configuration objects, the register model. UVM gives one base class for each kind, `uvm_component` for structure and `uvm_object` for data, and a factory that creates both so that a test can swap one class for another without editing the environment.

The component tree of a bridge testbench, with the instance names this note uses (docs/architecture.md section 1 gives the picture):

```
uvm_test_top                  the test class named by +UVM_TESTNAME
  env                         bridge_env
    axi4l_agt  or  ahb_agt    the upstream agent: sequencer, manager driver, monitor, coverage
    axi4l_conv or  ahb_conv   converter from the upstream item to bus_txn
    apb_agt                   apb_agent in completer role: cmp_driver, monitor, coverage
    scoreboard                bridge_scoreboard
    predictor                 bridge_reg_predictor
```

`regmodel` (the `bridge_reg_block`) is a `uvm_object` owned by the environment, so it is not in the tree. The spec fixes the class names; the instance names above are the ones every message path in your log will show.

### 1.2 From run_test to the summary

The testbench top module publishes the virtual interfaces in the configuration database and calls `run_test()`. That one call reads `+UVM_TESTNAME=<class>`, asks the factory for an object of that class under the fixed instance name `uvm_test_top`, runs every phase, prints the UVM Report Summary and calls `$finish`. The top never calls `$finish` itself.

```systemverilog
module tb_axi4l_bridge;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import bridge_env_pkg::*;
  import bridge_test_pkg::*;

  clk_rst_if clk_rst ();
  apb_if     apb_vif   (.PCLK(clk_rst.clk), .PRESETn(clk_rst.rst_n));
  axi4l_if   axi4l_vif (.ACLK(clk_rst.clk), .ARESETn(clk_rst.rst_n));
  // the DUT, the bind module and the optional apb_mem_completer: docs/architecture.md section 9

  initial begin
    uvm_config_db #(virtual clk_rst_if)::set(null, "uvm_test_top", "clk_rst_vif", clk_rst);
    uvm_config_db #(virtual apb_if)::set(null, "uvm_test_top", "apb_vif", apb_vif);
    uvm_config_db #(virtual axi4l_if)::set(null, "uvm_test_top", "axi4l_vif", axi4l_vif);
    uvm_config_db #(upstream_kind_e)::set(null, "uvm_test_top", "upstream_kind", UPSTREAM_AXI4L);
    run_test();
  end
endmodule
```

The summary at the end of the log has the header `--- UVM Report Summary ---` and one line per severity, for example `UVM_ERROR :    0`. The Python runner reads those two lines and the `=== TEST PASSED ===` banner of section 11.2. If the test class is unknown, `run_test` stops with the fatal `INVTST` ("Requested test from command line +UVM_TESTNAME=<name> not found"), which almost always means a typo or a test package the top does not import.

### 1.3 The phases

A phase is a method that UVM calls on every component in the tree, in a fixed order. You override the phases you need and leave the rest alone.

| Phase | Kind | Order | What you do in it |
|-------|------|-------|-------------------|
| `build_phase` | function | top-down | create children with the factory, read the config db |
| `connect_phase` | function | bottom-up | connect ports to exports, wire the register model |
| `end_of_elaboration_phase` | function | bottom-up | print the topology, last structural tweaks |
| `start_of_simulation_phase` | function | bottom-up | set verbosity, timeout, quit count |
| `run_phase` | task | all at once | everything that consumes simulated time |
| `extract_phase` | function | bottom-up | pull data out of components |
| `check_phase` | function | bottom-up | end-of-test consistency checks |
| `report_phase` | function | bottom-up | print results and the banner |
| `final_phase` | function | top-down | close files |

Top-down means a parent's `build_phase` runs before its children's, so a parent can create its children and publish their configuration before they look for it. Bottom-up means children finish `connect_phase` before their parent, so a parent can connect ports that its children created.

`run_phase` is the only phase that is a task and the only one in which time passes. UVM also has twelve run-time sub-phases (`reset_phase`, `main_phase` and so on) that run in parallel with `run_phase`. This project never uses them: every component puts its activity in `run_phase`, and the test coordinates reset and traffic with `fork` (section 14).

The exact signatures, which you copy into every component:

```systemverilog
class my_component extends uvm_component;
  `uvm_component_utils(my_component)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);          // always first: the base class applies configuration
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
  endfunction

  virtual task run_phase(uvm_phase phase);
  endtask

  virtual function void report_phase(uvm_phase phase);
    super.report_phase(phase);
  endfunction
endclass
```

Always call `super.build_phase(phase)` as the first statement of `build_phase`. In `uvm_agent` the base class reads the `is_active` resource there; skipping the call makes an agent ignore settings silently. Calling `super` in the other phases is harmless and conventional.

---

## 2. Objects, components and the two utils macros

| Base class | Used for | Constructor you write | Macro |
|------------|----------|-----------------------|-------|
| `uvm_object` | sequence items, sequences, config objects, completer models, registers, adapters | `function new(string name = "<class>"); super.new(name); endfunction` | `` `uvm_object_utils(T) `` |
| `uvm_component` | drivers, monitors, agents, environments, tests, sequencers, subscribers, scoreboards, predictors | `function new(string name, uvm_component parent); super.new(name, parent); endfunction` | `` `uvm_component_utils(T) `` |

The macro registers the class with the factory and generates `get_type_name()` and `type_id::create()`. The two macros differ because the factory must know which constructor to call: a component needs a parent, an object does not. Using the wrong macro gives a compile error about the constructor arguments or about `create` not matching. A class with type parameters uses `` `uvm_object_param_utils(T #(P)) `` or `` `uvm_component_param_utils(T #(P)) ``. In this project every class has fixed types, so the plain macros are the only ones you type.

In this project `apb_seq_item`, `apb_config`, `apb_completer_model`, `bridge_apb_model`, `bus_txn`, every sequence, every register class, `bridge_reg_block`, the three adapters and `bridge_env_config` are objects. Everything else is a component.

The default argument of an object constructor matters: the factory calls `new()` with the name it was given, and `uvm_object` subclasses must accept a call with no arguments as well. Give every object constructor the default shown in the table, and never give a component constructor defaults.

The IEEE 1800.2 library also offers field macros (`` `uvm_field_int `` and friends) that generate copy, compare and print code. This project does not use them: `apb_seq_item` and the other items write `do_copy`, `do_compare` and `convert2string` by hand (section 5), which is shorter to debug and avoids a 1800.2 trap listed in section 15.

---

## 3. The factory

The factory is a registry of classes that creates objects by type. You never write `new` for a component, an item, a sequence or a config object:

```systemverilog
apb_agent     agt  = apb_agent::type_id::create("apb_agt", this);   // component: name and parent
apb_seq_item  req  = apb_seq_item::type_id::create("req");          // object: name only
apb_rand_seq  seq  = apb_rand_seq::type_id::create("seq");
```

Why: a test can tell the factory to build a subclass wherever the environment asks for the base class, without touching the environment. That is how a buggy driver, a different completer model or an extended sequence is dropped into an existing testbench. The override is one line in the test's `build_phase`, before the environment is created:

```systemverilog
set_type_override_by_type(apb_completer_model::get_type(), bridge_apb_model::get_type());
```

`set_type_override_by_type` is a method every component inherits. If you need the factory itself, call `uvm_factory::get()`. The global variable `factory` of UVM 1.2 does not exist in IEEE 1800.2 (section 15).

Plain `new` bypasses the factory, so an override of that class silently does nothing. `new` is still correct for the things that are never overridden: analysis ports, implementations, exports, TLM fifos and covergroups.

In this project the environment does not override the completer model. It creates `bridge_apb_model` and stores the handle in `apb_config.model` before it builds the APB agent (section 8). Both ways work; the config handle is used because the model is data the environment owns, not structure.

---

## 4. uvm_config_db

The configuration database is how a component gets something it did not create: in this project, a virtual interface or a knob from the top module. All its methods are static, and the class is parameterized by the type of the value:

```systemverilog
static function void set(uvm_component cntxt, string inst_name, string field_name, T value);
static function bit  get(uvm_component cntxt, string inst_name, string field_name, inout T value);
static function bit  exists(uvm_component cntxt, string inst_name, string field_name, bit spell_chk = 0);
```

A setting lives at the path `cntxt.get_full_name()` joined with `inst_name` by a dot. With `cntxt == null`, as in the top module, `inst_name` is the whole path and starts with `uvm_test_top`. A `get(this, "", "apb_vif", apb_cfg.vif)` searches for a setting whose path matches the caller's own full name. `inst_name` may contain `*`, which matches any characters including dots, so a set from the top with `"uvm_test_top.env.apb_agt*"` would be visible to `uvm_test_top.env.apb_agt` and to every component below it. This project needs no pattern. The top sets every key with the exact path `uvm_test_top`: the virtual interfaces (`clk_rst_vif`, `apb_vif`, and `axi4l_vif` or `ahb_vif`) and the knobs `upstream_kind` (type `upstream_kind_e`), `apb_passive` and `use_uvm_completer` (type `bit`). The test fetches each of them once with `get(this, "", "<key>", var)` in its `build_phase`, before it creates the environment, and puts the interfaces into the config objects. Config objects themselves never enter the database: a parent hands them down by plain assignment, `child.cfg = cfg`, right after `type_id::create` (section 9 shows the agent doing it, section 10 the environment).

### 4.1 The three rules that make get fail silently

`get` returns 1 when it found the setting and 0 when it did not. It prints nothing on failure. Three things must match exactly:

1. The type parameter. `uvm_config_db #(virtual apb_if)` and `uvm_config_db #(virtual axi4l_if)` are two different databases, and so are `#(int)` and `#(bit)`: the top sets `apb_passive` with `#(bit)`, so a get with `#(int)` finds nothing, and a get of `upstream_kind` with any type other than `upstream_kind_e` fails the same way. A virtual interface type must be spelled identically everywhere, which is why this project writes `virtual apb_if` and never a parameterized form.
2. The path. The getter's full name must match the setter's path. The top sets every key under `"uvm_test_top"`, which is exactly the test's full name, so the test can get them and a component deeper in the tree cannot: a set with `"uvm_test_top.env.apb_agt"` would not be seen by `uvm_test_top.env.apb_agt.monitor` either, only a pattern such as `"uvm_test_top.env.apb_agt*"` reaches both. This project avoids the question by reading every key in the test.
3. The field name string, including case.

Order matters too. A set must happen before the get. Sets in the top's `initial` block run before `run_test`, and sets in a parent's `build_phase` run before the children's `build_phase` because build is top-down. Among several matching sets made during build, the one made higher in the tree wins; after build, the latest set wins.

Because of the silent failure, every get of a key the top always publishes is checked and a miss is fatal:

```systemverilog
if (!uvm_config_db #(virtual apb_if)::get(this, "", "apb_vif", req_cfg.vif))
  `uvm_fatal("CFG", "apb_vif not found; the top must set it")
```

An unchecked get leaves the variable at its old value, usually null, and the first use of `vif` crashes with a null-object error at run time, far from the cause. The two optional knobs are the exception: the top sets `apb_passive` and `use_uvm_completer` only under an `` `ifdef ``, the test's variable defaults to 0, and the get is wrapped in `void'()` so that a miss simply keeps the default.

### 4.2 Debugging a missing setting

- Read the fatal: it names the component and the key. Compare the component's full name with the setter's path character by character.
- `uvm_root::get().print_topology()` in `end_of_elaboration_phase` prints the tree as an indented table of leaf names and types (not dotted full names); the base test does this in every run (section 11.2). If a component is missing from the tree, the problem is in `build_phase`, not in the database.
- `uvm_config_db #(T)::exists(this, "", "apb_vif")` returns 1 when a setting of that type and path is present, so you can test a path in a message without stopping.
- The plusarg `+UVM_CONFIG_DB_TRACE` that tutorials recommend does nothing in this build, because the library does not see plusargs other than `+UVM_TESTNAME` (section 12.2). UNVERIFIED: the static call `uvm_config_db_options::turn_on_tracing()` placed in the test's constructor should print every set and get instead; if it does not compile against `2020.3.1`, delete the line and rely on the three checks above.

Patterns such as `"uvm_test_top.env.apb_agt*"` are matched by the library's pattern matcher. The regular-expression form of a pattern, written between slashes, is implemented in the DPI C code that this build leaves out, so only the plain `*` wildcard could be used here. UNVERIFIED: that the no-DPI build matches `*` patterns on Verilator; the Antmicro recipe this project follows runs testbenches that use them. This project never relies on it: every set names the exact path `uvm_test_top` and nothing below the test reads the database.

---

## 5. The sequence item

A sequence item is the transaction: one object that describes one bus transfer. `uvm_sequence_item` extends `uvm_object` and adds the bookkeeping the sequencer needs. The APB item of docs/architecture.md section 8.2, complete:

```systemverilog
class apb_seq_item extends uvm_sequence_item;
  `uvm_object_utils(apb_seq_item)

  // stimulus fields: the sequence randomizes them
  rand bit [31:0]   addr;
  rand bit          write;         // PWRITE: 1 = write, 0 = read
  rand bit [31:0]   wdata;
  rand bit [3:0]    strb;          // PSTRB, one bit per byte lane
  rand bit [2:0]    prot;
  rand int unsigned idle_cycles;   // cycles with PSEL = 0 before the transfer

  // observed fields: the driver or the monitor fills them
  bit [31:0] rdata;
  bit        slverr;
  int        wait_states;
  int        idle_before;
  bit        aborted;              // set when a reset cut the transfer short
  time       start_time, end_time;

  constraint c_aligned   { addr[1:0] == 2'b00; }
  constraint c_read_strb { !write -> strb == 4'b0000; }
  constraint c_idle      { idle_cycles inside {[0:3]}; }

  function new(string name = "apb_seq_item");
    super.new(name);
  endfunction

  virtual function void do_copy(uvm_object rhs);
    apb_seq_item rhs_;
    if (!$cast(rhs_, rhs)) `uvm_fatal("APB_ITEM", "do_copy: rhs is not an apb_seq_item")
    super.do_copy(rhs);
    addr        = rhs_.addr;
    write       = rhs_.write;
    wdata       = rhs_.wdata;
    strb        = rhs_.strb;
    prot        = rhs_.prot;
    idle_cycles = rhs_.idle_cycles;
    rdata       = rhs_.rdata;
    slverr      = rhs_.slverr;
    wait_states = rhs_.wait_states;
    idle_before = rhs_.idle_before;
    aborted     = rhs_.aborted;
    start_time  = rhs_.start_time;
    end_time    = rhs_.end_time;
  endfunction

  virtual function bit do_compare(uvm_object rhs, uvm_comparer comparer);
    apb_seq_item rhs_;
    if (!$cast(rhs_, rhs)) return 0;
    return super.do_compare(rhs, comparer) &&
           addr == rhs_.addr && write == rhs_.write && wdata == rhs_.wdata &&
           strb == rhs_.strb && prot == rhs_.prot && rdata == rhs_.rdata &&
           slverr == rhs_.slverr;
  endfunction

  virtual function string convert2string();
    return $sformatf("%s addr=0x%08h wdata=0x%08h strb=%b prot=%b rdata=0x%08h slverr=%0b wait=%0d idle=%0d%s",
                     write ? "WR" : "RD", addr, wdata, strb, prot, rdata, slverr,
                     wait_states, idle_before, aborted ? " ABORTED" : "");
  endfunction
endclass
```

How the hooks are used: you never call `do_copy` or `do_compare` yourself. `t2.copy(t1)` calls `do_copy`, `t1.compare(t2)` calls `do_compare` and returns 1 when equal, `t1.clone()` creates a new object and copies into it, and `convert2string()` is what you put in messages. `do_compare` compares only the protocol content; the timing fields are observations that legitimately differ between two views of the same transfer.

The `$cast` is needed because the hook receives a plain `uvm_object` handle; the cast checks at run time that the object really is an `apb_seq_item`. The `rhs_` name with the underscore is the usual way to avoid clashing with the argument.

The constraints use only `inside`, relational operators and implication, which is the subset docs/architecture.md section 13 allows. Random fields are prefixed `rand`; observed fields are not, so `randomize()` never disturbs them.

The scoreboard must keep copies of what the monitor publishes, because a monitor's object may be read later by several subscribers at once. That is why `do_copy` exists even though the item is never "copied" on the bus.

---

## 6. Sequencer, sequence and driver

A sequence is an object whose `body` task produces items. A sequencer is the component that hands those items to one driver. A driver is the component that turns an item into pin activity and writes the response back into the same item. The three are connected by one handshake.

### 6.1 The handshake

```
sequence                         sequencer                    driver
--------                         ---------                    ------
req = create("req")
start_item(req)      ------>     waits for its turn   <------ get_next_item(req)  (blocks until an item is offered)
randomize req
finish_item(req)     ------>     delivers req         ------> drive the pins, fill req.rdata and req.slverr
   (blocks)                                           <------ item_done()
   (returns)
```

`start_item` waits until the sequencer grants this sequence the driver. You randomize after `start_item`, so the values are chosen at the last moment. `finish_item` sends the item and blocks until the driver calls `item_done`. Because the sequence and the driver hold the same object, the driver writes the read data and the error flag into `req` before `item_done`, and the sequence sees them when `finish_item` returns. No separate response object is needed anywhere in this project. The one exception is the AHB driver's pipelined mode (Phase 5 step 5.10, AHB note section 10.3): there `item_done` comes at the accepting edge and `rdata`/`resp` are written into the item only when its data phase completes, so sequences run in that mode read neither, and the register adapter is never used with it.

Two rules enforced by the library: every `get_next_item` must be followed by exactly one `item_done` before the next `get_next_item`, or you get the error "Get_next_item called twice without item_done or get in between"; and an `item_done` with no outstanding request stops the run with the fatal `SQRBADITMDN`.

The APB sequencer is a plain typedef in `apb_pkg.sv`, because nothing project-specific needs to live in it:

```systemverilog
typedef uvm_sequencer #(apb_seq_item) apb_sequencer;
```

### 6.2 A sequence

```systemverilog
class apb_base_seq extends uvm_sequence #(apb_seq_item);
  `uvm_object_utils(apb_base_seq)
  function new(string name = "apb_base_seq");
    super.new(name);
  endfunction
endclass

class apb_write_seq extends apb_base_seq;
  `uvm_object_utils(apb_write_seq)
  bit [31:0] addr;
  bit [31:0] data;
  bit [3:0]  strb = 4'b1111;

  function new(string name = "apb_write_seq");
    super.new(name);
  endfunction

  virtual task body();
    bit [31:0] a = addr;        // local copies: inside the "with" block, a bare "addr" would mean the item's field
    bit [31:0] d = data;
    bit [3:0]  s = strb;
    req = apb_seq_item::type_id::create("req");
    start_item(req);
    if (!req.randomize() with { write == 1; addr == a; wdata == d; strb == s; })
      `uvm_fatal("APB_SEQ", "randomize failed in apb_write_seq")
    finish_item(req);
  endtask
endclass
```

`req` is a member that `uvm_sequence #(apb_seq_item)` declares for you. `randomize()` returns 0 when the constraints cannot be met and changes nothing, so the return value is always checked and a failure is fatal.

The random sequence picks one of two address ranges (`addr_lo..addr_hi`, or `alt_lo..alt_hi` for `pct_alt` percent of the items) with `$urandom_range` and writes the aligned address into the item after `randomize()`, because `dist` is not in the allowed constraint subset; the AXI4-Lite and AHB-Lite random sequences use the same knob names:

```systemverilog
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

The tests set the ranges from the `bridge_map_pkg` constants (`APB_BASE + MEM_LO` and so on); no address literal appears in the sequence. A test starts a sequence on a sequencer with `seq.start(env.req_agent.sequencer);` on the unit bench (on the bridge tops a test starts its sequences on `env.axi4l_agt.sequencer` or `env.ahb_agt.sequencer`, section 10), and `start` returns when `body` has finished.

Tutorials written for UVM 1.2 use `` `uvm_do_with(req, {...}) `` and its relatives. That family (`uvm_do`, `uvm_do_with`, `uvm_do_on`, `uvm_do_on_with`) does not exist in the IEEE 1800.2 library, so such code does not compile here. Where another library still provides a `uvm_do` macro, it hides the three steps; worse, when randomization fails it only prints the warning `RNDFLD` and sends the unrandomized item anyway. Write the three steps out, always.

### 6.3 The requester driver

`uvm_driver #(apb_seq_item)` provides `seq_item_port`, which the agent connects to the sequencer's `seq_item_export`. The requester driver of docs/architecture.md section 8.2, with the reset handling of section 7.1 built in:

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

Every pin is driven with `<=` after `@(posedge vif.PCLK)` and every pin is read after `@(posedge vif.PCLK)`, the race-free rule of the SystemVerilog note. There is no clocking block anywhere in this project.

The reset branch of the fork sets `req.aborted`; `item_done()` follows in every case, so the sequence's `finish_item` returns and nothing is left hanging. Section 14 explains why this replaces `stop_sequences`.

---

## 7. Monitor, analysis ports and subscribers

### 7.1 The monitor and its analysis port

A monitor watches pins and publishes what it saw. It publishes through an analysis port, a one-to-many broadcast: `ap.write(item)` delivers the item to every connected receiver, and zero receivers is allowed. `uvm_monitor` itself adds nothing to `uvm_component`; the useful part is the port.

```systemverilog
class apb_monitor extends uvm_monitor;
  `uvm_component_utils(apb_monitor)
  apb_config     cfg;
  virtual apb_if vif;
  uvm_analysis_port #(apb_seq_item) ap;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap = new("ap", this);                         // ports are created with new, not the factory
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (cfg == null) `uvm_fatal("CFG", "apb_monitor: cfg is null; the parent must set it before build_phase")
    vif = cfg.vif;
    if (vif == null) `uvm_fatal("APB_MON", "cfg.vif is null")
  endfunction

  virtual task run_phase(uvm_phase phase);
    forever begin
      wait (vif.PRESETn == 1'b1);
      fork
        begin : ACTIVE
          collect_forever();
        end
        begin : RESET_WATCH
          @(negedge vif.PRESETn);
        end
      join_any
      disable fork;                               // a partial transfer is dropped, nothing is published
    end
  endtask

  virtual task collect_forever();
    apb_seq_item tr;
    int idle = 0;
    forever begin
      @(posedge vif.PCLK);
      if (vif.PSEL && !vif.PENABLE) begin                   // SETUP cycle
        tr = apb_seq_item::type_id::create("tr");           // a new object for every transfer
        tr.addr        = vif.PADDR;
        tr.write       = vif.PWRITE;
        tr.wdata       = vif.PWDATA;
        tr.strb        = vif.PSTRB;
        tr.prot        = vif.PPROT;
        tr.idle_before = idle;
        tr.start_time  = $time;
        tr.wait_states = 0;
        idle = 0;
      end else if (vif.PSEL && vif.PENABLE) begin          // ACCESS cycle
        if (tr == null) continue;                          // ACCESS without SETUP: apb_sva reports it
        if (vif.PREADY) begin
          tr.rdata    = vif.PRDATA;
          tr.slverr   = vif.PSLVERR;
          tr.end_time = $time;
          ap.write(tr);
          tr = null;
        end else begin
          tr.wait_states++;
        end
      end else begin
        idle++;
      end
    end
  endtask
endclass
```

Create a new item for every transfer. Receivers keep the handle they were given, so reusing one object would make the scoreboard see the last transfer's values in every queued entry.

The monitors you type in the roadmap (steps 2.6, 3.5 and 5.5) use a shorter form of the same rule: one `forever begin @(posedge vif.PCLK); if (!vif.PRESETn) begin ... continue; end ... end` loop and no fork. A monitor wakes at every edge anyway, so the `if` at the top of the loop sees the reset within one cycle and drops the partial transfer; only a driver, which blocks inside one transfer for many cycles, needs the `fork ... join_any` watcher. Phase 6 step 6.2 asks you to explain this difference.

### 7.2 uvm_subscriber: one input

`uvm_subscriber #(T)` is a component with one built-in receiver named `analysis_export` and one pure virtual function `write(T t)` that you must implement. It is the home of covergroups and of the two converters `axi4l_to_bus_txn` and `ahb_to_bus_txn`:

```systemverilog
class apb_coverage extends uvm_subscriber #(apb_seq_item);
  `uvm_component_utils(apb_coverage)

  covergroup cg_apb with function sample(bit is_write, bit slverr, int wait_states,
                                         bit [3:0] strb, bit [11:0] offset, int idle_before);
    cp_dir : coverpoint is_write { bins rd = {0}; bins wr = {1}; }
    cp_err : coverpoint slverr { bins okay = {0}; bins err = {1}; }
    // the remaining coverpoints and crosses: docs/architecture.md section 8.2
  endgroup

  function new(string name, uvm_component parent);
    super.new(name, parent);
    cg_apb = new();                               // only here, in the constructor
  endfunction

  virtual function void write(apb_seq_item t);
    cg_apb.sample(t.write, t.slverr, t.wait_states, t.strb, t.addr[11:0], t.idle_before);
  endfunction
endclass
```

The agent connects it with `monitor.ap.connect(coverage.analysis_export)`. A converter has the same shape plus its own `uvm_analysis_port #(bus_txn) ap`; its `write` builds a fresh `bus_txn` from the upstream item and calls `ap.write`.

### 7.3 Two inputs: uvm_analysis_imp_decl

A component can have only one function named `write`, so a scoreboard that receives two kinds of items needs two differently named receivers. The macro `` `uvm_analysis_imp_decl(_sfx) `` defines a class `uvm_analysis_imp_sfx` whose incoming `write` calls `write_sfx` on the owner. The macro is invoked once per suffix, at file scope inside the package, outside the class:

```systemverilog
`uvm_analysis_imp_decl(_up)
`uvm_analysis_imp_decl(_apb)

class bridge_scoreboard extends uvm_component;
  `uvm_component_utils(bridge_scoreboard)
  uvm_analysis_imp_up  #(bus_txn,      bridge_scoreboard) up_imp;
  uvm_analysis_imp_apb #(apb_seq_item, bridge_scoreboard) apb_imp;
  apb_seq_item apb_q[$];
  bit [7:0]    ref_mem [bit [31:0]];
  int n_up, n_apb, n_match, n_mismatch;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    up_imp  = new("up_imp", this);
    apb_imp = new("apb_imp", this);
  endfunction

  virtual function void write_apb(apb_seq_item t);
    apb_seq_item c = apb_seq_item::type_id::create("c");
    c.copy(t);                                   // keep a copy, not the monitor's handle
    apb_q.push_back(c);
    n_apb++;
  endfunction

  virtual function void write_up(bus_txn u);
    apb_seq_item a;
    n_up++;
    if (apb_q.size() == 0) begin
      `uvm_error("SB_MISSING_APB", {"no APB transfer for ", u.convert2string()})
      return;
    end
    a = apb_q.pop_front();
    // the comparisons of docs/architecture.md section 8.6, with the ids of section 3.3
  endfunction
endclass
```

The APB transfer always completes before the bridge returns the upstream response, so the APB item arrives first and `write_up` pops it. The `check_phase` reports leftovers with `SB_EXTRA_APB`, and `report_phase` prints `SB_SUMMARY`.

---

## 8. The APB completer driver and its pluggable model

The reusable agent answers APB transfers with a `uvm_component`, not with a driver fed by sequences: there is nothing to randomize per transfer that a knob cannot express, and a reactive sequence would add a request fifo and a forever sequence that must be killed on reset. The component reads its knobs from `apb_config` and asks a model object for the data. The agent never knows what the model contains.

### 8.1 The model base class

```systemverilog
class apb_completer_model extends uvm_object;
  `uvm_object_utils(apb_completer_model)
  bit [7:0] mem [bit [31:0]];                 // sparse: byte address to byte
  bit [7:0] default_byte = 8'h00;             // what a never-written byte reads

  function new(string name = "apb_completer_model");
    super.new(name);
  endfunction

  virtual function void reset();
    mem.delete();
  endfunction

  virtual function bit is_mapped(bit [31:0] addr);
    return 1;                                  // the plain memory answers every address
  endfunction

  virtual function bit [31:0] read(bit [31:0] addr);
    bit [31:0] base = {addr[31:2], 2'b00};
    bit [31:0] r;
    for (int i = 0; i < 4; i++) begin
      bit [31:0] b = base + i;
      r[8*i +: 8] = mem.exists(b) ? mem[b] : default_byte;
    end
    return r;
  endfunction

  virtual function void write(bit [31:0] addr, bit [31:0] data, bit [3:0] strb);
    bit [31:0] base = {addr[31:2], 2'b00};
    for (int i = 0; i < 4; i++)
      if (strb[i]) mem[base + i] = data[8*i +: 8];
  endfunction
endclass
```

Every method is `virtual`, so a subclass can change what an address means while the driver keeps calling `model.read` and `model.write`. The memory is keyed by byte address, so byte strobes are a one-line loop.

### 8.2 The completer driver

```systemverilog
class apb_completer_driver extends uvm_component;
  `uvm_component_utils(apb_completer_driver)
  apb_config          cfg;
  virtual apb_if      vif;
  apb_completer_model model;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (cfg == null) `uvm_fatal("CFG", "apb_completer_driver: cfg is null; the parent must set it before build_phase")
    vif = cfg.vif;
    if (vif == null) `uvm_fatal("APB_CDRV", "cfg.vif is null")
    if (cfg.model == null) begin                              // null: plain byte memory
      cfg.model = apb_completer_model::type_id::create("model");
      cfg.model.default_byte = cfg.default_byte;
    end
    model = cfg.model;
  endfunction

  virtual task run_phase(uvm_phase phase);
    forever begin
      drive_idle();
      model.reset();                            // registers and memory reload while reset is low
      wait (vif.PRESETn == 1'b1);
      fork
        begin : ACTIVE
          forever respond_one();
        end
        begin : RESET_WATCH
          @(negedge vif.PRESETn);
        end
      join_any
      disable fork;                             // the in-flight transfer is dropped
    end
  endtask

  virtual task respond_one();
    int        n_wait;
    bit        slverr;
    bit [31:0] rdata;
    @(posedge vif.PCLK);
    if (!(vif.PSEL && !vif.PENABLE)) begin                 // not a SETUP cycle: drive the idle value
      vif.PREADY <= cfg.pready_idle_random ? 1'($urandom) : 1'b0;
      return;
    end
    n_wait = $urandom_range(cfg.min_wait_states, cfg.max_wait_states);
    slverr = (cfg.err_on_unmapped && !model.is_mapped(vif.PADDR)) ||
             ($urandom_range(1, 100) <= cfg.slverr_pct);
    rdata  = slverr ? cfg.err_rdata : model.read(vif.PADDR);
    repeat (n_wait) begin
      vif.PREADY <= 1'b0;
      @(posedge vif.PCLK);
    end
    vif.PREADY  <= 1'b1;
    vif.PRDATA  <= rdata;
    vif.PSLVERR <= slverr;
    @(posedge vif.PCLK);                                     // the completing edge
    if (vif.PWRITE && !slverr) model.write(vif.PADDR, vif.PWDATA, vif.PSTRB);
    vif.PREADY  <= 1'b0;
    vif.PSLVERR <= 1'b0;
  endtask

  virtual task drive_idle();
    vif.PREADY  <= 1'b0;
    vif.PSLVERR <= 1'b0;
    vif.PRDATA  <= '0;
  endtask
endclass
```

The decision for a transfer is taken at the edge that ends the SETUP cycle, from the pins as they were during SETUP. An errored transfer returns `err_rdata` and changes nothing, which is the policy of docs/architecture.md section 7.2. The write happens at the completing edge because that is when the Requester considers the transfer done.

### 8.3 The project model

`bridge_apb_model` lives in `bridge_env_pkg`, not in the agent, and overrides the four methods: `is_mapped` calls `bridge_map_pkg::is_mapped`; `reset` calls `super.reset()` and reloads the seven register values of docs/architecture.md section 5; `read` and `write` handle `bridge_map_pkg::is_reg(addr)` with a `case (addr[11:0])` over the seven offsets and pass everything else to the base class. The rules it must follow are listed under the register table: RW registers store the strobed bytes and mask unimplemented bits, RO registers ignore writes, W1C clears the bits written as 1 in the strobed bytes, and nothing changes by itself. The W1C line, which is the only non-obvious one: the registers live in the base class's byte memory, `cur = super.read(a)` is the current value, and the offsets, reset values and masks are the `OFF_*`, `RST_*` and `MASK_*` constants of `bridge_env_pkg`:

```systemverilog
OFF_INT_STATUS: super.write(a, cur & ~(merge(32'h0, data, strb) & MASK_INT_STATUS), 4'b1111);  // W1C
```

where `merge(old, data, strb)` returns `old` with the strobed bytes replaced by those of `data`. The environment creates the model and stores it in `apb_config.model` before it creates the agent (section 10), so the driver's `build_phase` finds it and never creates the default one. Use a plain `for` loop over the four bytes, as the base class does.

---

## 9. The agent

An agent is the container for one bus: sequencer, driver, monitor, coverage. Two knobs in `apb_config` decide what it builds. `is_active` is UVM's own knob of type `uvm_active_passive_enum` (`UVM_ACTIVE` or `UVM_PASSIVE`): active agents drive, passive agents only watch. `role` is the project's knob of type `apb_role_e` (`APB_REQUESTER` or `APB_COMPLETER`): it selects which driver an active agent gets. Two driver classes are used instead of one driver with a mode switch because the two behaviors share no code, and each can be read top to bottom.

```systemverilog
class apb_agent extends uvm_agent;
  `uvm_component_utils(apb_agent)
  apb_config           cfg;
  apb_sequencer        sequencer;
  apb_requester_driver req_driver;
  apb_completer_driver cmp_driver;
  apb_monitor          monitor;
  apb_coverage         coverage;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (cfg == null) `uvm_fatal("CFG", "apb_agent: cfg is null; the parent must set it before build_phase")
    is_active = cfg.is_active;                        // one source of truth: the config object
    monitor = apb_monitor::type_id::create("monitor", this);
    monitor.cfg = cfg;
    if (cfg.has_coverage) coverage = apb_coverage::type_id::create("coverage", this);
    if (is_active == UVM_ACTIVE) begin
      if (cfg.role == APB_REQUESTER) begin
        sequencer  = apb_sequencer::type_id::create("sequencer", this);
        req_driver = apb_requester_driver::type_id::create("req_driver", this);
        req_driver.cfg = cfg;
      end else begin
        cmp_driver = apb_completer_driver::type_id::create("cmp_driver", this);
        cmp_driver.cfg = cfg;
      end
    end
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    if (coverage != null) monitor.ap.connect(coverage.analysis_export);
    if (req_driver != null) req_driver.seq_item_port.connect(sequencer.seq_item_export);
  endfunction
endclass
```

Passive mode builds only the monitor and the coverage. `bridge_passive_apb_test` uses it: the RTL `apb_mem_completer` answers the bus, the agent only watches, and the scoreboard still checks everything. In this project the parent hands `cfg` to each child by direct assignment (`monitor.cfg = cfg;`, `req_driver.cfg = cfg;`) right after `type_id::create` and before the child's `build_phase` runs; the config db carries only what the top publishes (the virtual interfaces, `upstream_kind`, `apb_passive`, `use_uvm_completer`).

`apb_config` itself is a plain object with the fields of docs/architecture.md section 8.2 and no methods:

```systemverilog
class apb_config extends uvm_object;
  `uvm_object_utils(apb_config)
  virtual apb_if          vif;
  uvm_active_passive_enum is_active = UVM_ACTIVE;
  apb_role_e              role      = APB_REQUESTER;
  bit                     has_coverage = 1;
  // completer knobs
  int        min_wait_states    = 0;
  int        max_wait_states    = 0;
  int        slverr_pct         = 0;
  bit        err_on_unmapped    = 1;
  bit        pready_idle_random = 0;
  bit        clear_mem_on_reset = 1;
  bit [7:0]  default_byte       = 8'h00;
  bit [31:0] err_rdata          = 32'hDEAD_BEEF;
  apb_completer_model model;              // null: the completer driver creates the default model

  function new(string name = "apb_config");
    super.new(name);
  endfunction
endclass
```

---

## 10. The environment

`uvm_env` adds nothing to `uvm_component`; it marks the container that holds agents, checkers and the register layer. `bridge_env` serves both bridges: `bridge_env_config.upstream_kind` selects which upstream agent and converter it builds, and everything else is shared.

```systemverilog
class bridge_env extends uvm_env;
  `uvm_component_utils(bridge_env)
  bridge_env_config    cfg;
  apb_agent            apb_agt;
  axi4l_agent          axi4l_agt;
  ahb_agent            ahb_agt;
  axi4l_to_bus_txn     axi4l_conv;
  ahb_to_bus_txn       ahb_conv;
  bridge_apb_model     apb_model;
  bridge_scoreboard    scoreboard;
  bridge_reg_block     regmodel;
  axi4l_reg_adapter    axi4l_adapter;
  ahb_reg_adapter      ahb_adapter;
  apb_reg_adapter      apb_adapter;
  bridge_reg_predictor predictor;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (cfg == null) `uvm_fatal("CFG", "bridge_env: cfg is null; the parent must set it before build_phase")

    // APB side: completer role, project model plugged in before the agent exists
    apb_model = bridge_apb_model::type_id::create("apb_model");
    cfg.apb_cfg.role      = APB_COMPLETER;
    cfg.apb_cfg.is_active = cfg.apb_passive ? UVM_PASSIVE : UVM_ACTIVE;
    cfg.apb_cfg.model     = apb_model;
    apb_agt = apb_agent::type_id::create("apb_agt", this);
    apb_agt.cfg = cfg.apb_cfg;

    // upstream side
    if (cfg.upstream_kind == UPSTREAM_AXI4L) begin
      axi4l_agt  = axi4l_agent::type_id::create("axi4l_agt", this);
      axi4l_agt.cfg = cfg.axi4l_cfg;
      axi4l_conv = axi4l_to_bus_txn::type_id::create("axi4l_conv", this);
    end else begin
      ahb_agt  = ahb_agent::type_id::create("ahb_agt", this);
      ahb_agt.cfg = cfg.ahb_cfg;
      ahb_conv = ahb_to_bus_txn::type_id::create("ahb_conv", this);
    end

    scoreboard = bridge_scoreboard::type_id::create("scoreboard", this);
    scoreboard.clk_rst_vif = cfg.clk_rst_vif;        // for its reset watcher

    // register layer
    regmodel = bridge_reg_block::type_id::create("regmodel");
    regmodel.build();                                  // registers, map, lock_model()
    regmodel.default_map.set_auto_predict(0);
    regmodel.default_map.set_check_on_read(1);
    axi4l_adapter = axi4l_reg_adapter::type_id::create("axi4l_adapter");
    ahb_adapter   = ahb_reg_adapter::type_id::create("ahb_adapter");
    apb_adapter   = apb_reg_adapter::type_id::create("apb_adapter");
    predictor     = bridge_reg_predictor::type_id::create("predictor", this);
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    apb_agt.monitor.ap.connect(scoreboard.apb_imp);
    apb_agt.monitor.ap.connect(predictor.bus_in);
    if (cfg.upstream_kind == UPSTREAM_AXI4L) begin
      axi4l_agt.monitor.ap.connect(axi4l_conv.analysis_export);
      axi4l_conv.ap.connect(scoreboard.up_imp);
      regmodel.default_map.set_sequencer(axi4l_agt.sequencer, axi4l_adapter);
    end else begin
      ahb_agt.monitor.ap.connect(ahb_conv.analysis_export);
      ahb_conv.ap.connect(scoreboard.up_imp);
      regmodel.default_map.set_sequencer(ahb_agt.sequencer, ahb_adapter);
    end
    predictor.map     = regmodel.default_map;
    predictor.adapter = apb_adapter;
  endfunction
endclass
```

The order in `build_phase` is deliberate. The model goes into `cfg.apb_cfg.model` before `apb_agent::type_id::create`, and `apb_agt.cfg` is assigned right after the create, because the agent and its children read `cfg` in their own `build_phase`, which runs right after the environment's. Connections happen in `connect_phase` because the ports being connected are created in the children's `build_phase`.

There is no virtual sequencer in version 1. Tests start sequences directly on `env.axi4l_agt.sequencer` or `env.ahb_agt.sequencer` and coordinate reset with `fork`.

---

## 11. The test

### 11.1 Objections, drain time, timeout, quit count

`run_phase` ends when nobody objects to its ending. An objection is a counter on the phase: `phase.raise_objection(this)` increments it, `phase.drop_objection(this)` decrements it, and when it returns to zero the phase ends after the drain time. If no component raises an objection in the first time step, `run_phase` ends at time zero and the log shows an immediate summary with no traffic. If an objection is never dropped, the run continues until the timeout and dies with the fatal `PH_TIMEOUT`.

In this project only the test touches objections: raise before the traffic, drop after it. Sequences never raise objections, and no sequence uses `set_automatic_phase_objection`.

The drain time is set through the phase's objection object, which is the IEEE 1800.2 way:

```systemverilog
phase.get_objection().set_drain_time(this, 200ns);
```

200 ns gives the last APB transfer and the last upstream response time to be observed after the final `finish_item` returns.

The timeout and the quit count are set in code, because the plusargs `+UVM_TIMEOUT` and `+UVM_MAX_QUIT_COUNT` never reach the library in this build (section 12.2). `uvm_root::get().set_timeout(t, 0)` sets the time after which `PH_TIMEOUT` fires; the second argument 0 means no later call may change it. `uvm_report_server::get_server().set_max_quit_count(10)` stops the run after ten `UVM_ERROR` messages instead of printing thousands, since the default quit count is unlimited.

### 11.2 The base test

`bridge_base_test` does everything that every test shares. Each derived test overrides only `main_seq`.

```systemverilog
class bridge_base_test extends uvm_test;
  `uvm_component_utils(bridge_base_test)
  bridge_env_config  env_cfg;
  bridge_env         env;
  bridge_reg_block   regmodel;
  virtual clk_rst_if clk_rst_vif;
  int                n_items = 20;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    env_cfg           = bridge_env_config::type_id::create("env_cfg");
    env_cfg.apb_cfg   = apb_config::type_id::create("apb_cfg");
    env_cfg.axi4l_cfg = axi4l_config::type_id::create("axi4l_cfg");
    env_cfg.ahb_cfg   = ahb_config::type_id::create("ahb_cfg");
    if (!uvm_config_db #(virtual clk_rst_if)::get(this, "", "clk_rst_vif", clk_rst_vif))
      `uvm_fatal("TEST", "clk_rst_vif not found in uvm_config_db")
    if (!uvm_config_db #(virtual apb_if)::get(this, "", "apb_vif", env_cfg.apb_cfg.vif))
      `uvm_fatal("TEST", "apb_vif not found in uvm_config_db")
    if (!uvm_config_db #(upstream_kind_e)::get(this, "", "upstream_kind", env_cfg.upstream_kind))
      `uvm_fatal("TEST", "upstream_kind not found in uvm_config_db")
    if (env_cfg.upstream_kind == UPSTREAM_AXI4L) begin
      if (!uvm_config_db #(virtual axi4l_if)::get(this, "", "axi4l_vif", env_cfg.axi4l_cfg.vif))
        `uvm_fatal("TEST", "axi4l_vif not found in uvm_config_db")
    end else begin
      if (!uvm_config_db #(virtual ahb_if)::get(this, "", "ahb_vif", env_cfg.ahb_cfg.vif))
        `uvm_fatal("TEST", "ahb_vif not found in uvm_config_db")
    end
    env_cfg.clk_rst_vif = clk_rst_vif;
    read_knobs();
    env = bridge_env::type_id::create("env", this);
    env.cfg = env_cfg;
  endfunction

  virtual function void read_knobs();           // project plusargs, read with $value$plusargs
    int v;
    if ($value$plusargs("n_items=%d", v))            n_items = v;
    if ($value$plusargs("min_wait=%d", v))           env_cfg.apb_cfg.min_wait_states = v;
    if ($value$plusargs("max_wait=%d", v))           env_cfg.apb_cfg.max_wait_states = v;
    if ($value$plusargs("slverr_pct=%d", v))         env_cfg.apb_cfg.slverr_pct = v;
    if ($value$plusargs("pready_idle_random=%d", v)) env_cfg.apb_cfg.pready_idle_random = v[0];
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    regmodel = env.regmodel;
  endfunction

  virtual function void end_of_elaboration_phase(uvm_phase phase);
    super.end_of_elaboration_phase(phase);
    uvm_root::get().print_topology();
  endfunction

  virtual function void start_of_simulation_phase(uvm_phase phase);
    string          s;
    longint unsigned timeout_ns = 1_000_000;    // 1 ms
    super.start_of_simulation_phase(phase);
    if ($value$plusargs("UVM_VERBOSITY=%s", s))
      uvm_root::get().set_report_verbosity_level_hier(verbosity_from_string(s));
    uvm_report_server::get_server().set_max_quit_count(10);
    void'($value$plusargs("timeout_ns=%d", timeout_ns));
    uvm_root::get().set_timeout(timeout_ns * 1ns, 0);
  endfunction

  virtual function uvm_verbosity verbosity_from_string(string s);
    case (s)
      "UVM_NONE":   return UVM_NONE;
      "UVM_LOW":    return UVM_LOW;
      "UVM_MEDIUM": return UVM_MEDIUM;
      "UVM_HIGH":   return UVM_HIGH;
      "UVM_FULL":   return UVM_FULL;
      "UVM_DEBUG":  return UVM_DEBUG;
      default: begin
        `uvm_warning("TEST", {"unknown +UVM_VERBOSITY value ", s, ", keeping UVM_MEDIUM"})
        return UVM_MEDIUM;
      end
    endcase
  endfunction

  virtual task reset_dut();
    fork
      clk_rst_vif.apply_reset(5);
      begin
        wait (clk_rst_vif.rst_n == 1'b0);      // true at once at time zero, where rst_n starts low
        if (regmodel != null) regmodel.reset();  // the mirror returns to the reset values
      end
    join
  endtask

  virtual task main_seq();                       // each test overrides this
  endtask

  virtual task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    reset_dut();
    main_seq();
    phase.get_objection().set_drain_time(this, 200ns);
    phase.drop_objection(this);
  endtask

  virtual function void report_phase(uvm_phase phase);
    uvm_report_server svr = uvm_report_server::get_server();
    if (svr.get_severity_count(UVM_ERROR) == 0 && svr.get_severity_count(UVM_FATAL) == 0)
      $display("=== TEST PASSED ===");
    else
      $display("=== TEST FAILED ===");
  endfunction
endclass
```

The banner is a `$display`, not a UVM message, and it is the only place in the project that prints either string. The counts come from the report server, so an `SVA` failure reported through `uvm_error` and a register mismatch reported by the library both fail the banner. A `uvm_fatal` ends the simulation at once, before `report_phase`, so no banner appears, and the runner treats a missing banner as a failure too.

`apb_unit_base_test` has the same shape with `apb_unit_env` (agents `req_agent` and, under `USE_UVM_COMPLETER`, `cmp_agent`), no register model and no `env_cfg`: it creates `req_cfg` (role `APB_REQUESTER`) and, under `USE_UVM_COMPLETER`, `cmp_cfg` (role `APB_COMPLETER`), and assigns them to `env.req_cfg` and `env.cmp_cfg` before the env is built.

### 11.3 A derived test

```systemverilog
class apb_rand_test extends apb_unit_base_test;
  `uvm_component_utils(apb_rand_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task main_seq();
    apb_rand_seq seq = apb_rand_seq::type_id::create("seq");
    seq.n_items = n_items;
    seq.start(env.req_agent.sequencer);
  endtask
endclass
```

A bridge test that mixes traffic and a mid-run reset forks the two: one branch starts the upstream random sequence, the other waits a random number of cycles with `clk_rst_vif.wait_cycles(n)` and calls `reset_dut()` (the roadmap's `bridge_reset_test` names this task `do_reset(hold)`, holds reset for a random 2 to 6 cycles and waits for `@(negedge clk_rst_vif.rst_n)` instead of `wait (rst_n == 0)` before `env.regmodel.reset()`; the two forms are equivalent for a reset applied while `rst_n` is high; at time zero, where `rst_n` starts low, only the `wait` form returns at once). Section 14 explains what every component does at that moment.

---

## 12. Reporting

### 12.1 Macros, ids and verbosity

```systemverilog
`uvm_info("APB_DRV", $sformatf("drove %s", req.convert2string()), UVM_HIGH)
`uvm_warning("APB_MON", "transfer left ACCESS without PREADY; the APB checker reports the violation")
`uvm_error("SB_RDATA_MISMATCH", $sformatf("addr=0x%08h up=0x%08h apb=0x%08h", a.addr, u.rdata, a.rdata))
`uvm_fatal("CFG", "apb_agent: cfg is null; the environment must set agent.cfg before build")
```

The first argument is the id, a short tag you choose; the second is the message. The macros are statements and need no semicolon. `uvm_info` prints only when its verbosity argument is at or below the component's verbosity level; the other three always print. Every line in the log shows the severity, the file and line, the simulation time, the full name of the reporting component, the id in square brackets and the message, so a good id is what lets you grep.

| Level | Value | Use for |
|-------|-------|---------|
| `UVM_NONE` | 0 | messages that must always show |
| `UVM_LOW` | 100 | one line per test or per phase, summaries |
| `UVM_MEDIUM` | 200 | the default level; one line per sequence |
| `UVM_HIGH` | 300 | one line per transaction |
| `UVM_FULL` | 400 | per-cycle detail |
| `UVM_DEBUG` | 500 | library internals |

The default level is `UVM_MEDIUM`, so a `uvm_info` at `UVM_HIGH` is silent unless the run is started with `+UVM_VERBOSITY=UVM_HIGH`. Put per-transaction messages at `UVM_HIGH`: a regression log must stay small, and you raise the level only when a seed fails.

Default actions: an info or warning is displayed; an error is displayed and counted; a fatal is displayed and ends the run. The counts are what the banner and the Python runner read, which is why checkers report through `uvm_error` and never through `$error` or `$display`. The ids fixed by docs/architecture.md section 3.3 (`SB_*`, `APB_SVA`, `AXI4L_SVA`, `AHB_SVA`) are part of the contract with the runner; ids for ordinary component messages (`APB_DRV`, `APB_MON`, `APB_AGT`, `ENV`, `TEST`) are yours to choose, as long as each component uses one consistently.

### 12.2 Why the base test reads +UVM_VERBOSITY itself

The library's command-line processing is part of the DPI C code, together with regular-expression matching and backdoor register access. This project compiles with `+define+UVM_NO_DPI` because Verilator does not build that C code, and the replacement hands the library only `+UVM_TESTNAME`. Every other `+UVM_*` plusarg, `+UVM_VERBOSITY`, `+UVM_TIMEOUT`, `+UVM_MAX_QUIT_COUNT`, `+UVM_CONFIG_DB_TRACE`, `+UVM_OBJECTION_TRACE` and `+uvm_set_verbosity`, is silently ignored, and so is every project knob.

So the base test reads them with SystemVerilog's own `$value$plusargs`, which does not depend on the library, and applies them in code: `set_report_verbosity_level_hier` on `uvm_root::get()` for the verbosity, `set_timeout` for the timeout, `set_max_quit_count` for the quit count (section 11.2). One consequence: messages printed during `build_phase` and `connect_phase` still use the default level, because the test applies the verbosity in `start_of_simulation_phase`.

The run line therefore looks the same as on any simulator, and the Makefile passes it; only who reads each argument differs:

```bash
sim/build/tb_axi4l_bridge/Vtb_axi4l_bridge +UVM_TESTNAME=bridge_smoke_test +verilator+seed+1 +UVM_VERBOSITY=UVM_HIGH
```

`+verilator+seed+<N>` is read by Verilator, `+UVM_TESTNAME` by the library, everything else by the base test.

---

## 13. The register layer

The register layer, often called RAL, is a set of classes that mirror the design's registers so a test can write `regmodel.CTRL.write(status, 5)` without knowing addresses, and so the library can check every read against what it believes the register holds. Four pieces: registers with fields, a block with an address map, adapters that translate between the generic register operation and a bus item, and a predictor that updates the mirror from observed bus traffic.

### 13.1 Registers and fields

A `uvm_reg` holds `uvm_reg_field` objects. The field's `configure` has nine arguments and no defaults:

```systemverilog
function void configure(uvm_reg parent, int unsigned size, int unsigned lsb_pos, string access,
                        bit volatile, uvm_reg_data_t reset, bit has_reset, bit is_rand,
                        bit individually_accessible);
```

This project passes `volatile = 0`, `has_reset = 1`, `is_rand = 0`, `individually_accessible = 1` for every field, and `access` is `"RO"`, `"RW"` or `"W1C"` as in docs/architecture.md section 5. The access strings are case sensitive. `volatile = 0` tells the library the hardware never changes the field by itself, which makes the compare on read meaningful; with `volatile = 1` the library would skip the compare for that field.

```systemverilog
class id_reg extends uvm_reg;
  `uvm_object_utils(id_reg)
  uvm_reg_field VALUE;

  function new(string name = "id_reg");
    super.new(name, 32, UVM_NO_COVERAGE);        // name, width in bits, coverage model
  endfunction

  virtual function void build();                 // a project convention, not a UVM phase
    VALUE = uvm_reg_field::type_id::create("VALUE");
    //              parent size lsb access volatile reset          has_reset is_rand individually_accessible
    VALUE.configure(this,  32,  0,  "RO",  0,       32'hA5B5_0001, 1,        0,      1);
  endfunction
endclass

class ctrl_reg extends uvm_reg;
  `uvm_object_utils(ctrl_reg)
  uvm_reg_field EN;
  uvm_reg_field MODE;

  function new(string name = "ctrl_reg");
    super.new(name, 32, UVM_NO_COVERAGE);
  endfunction

  virtual function void build();
    EN   = uvm_reg_field::type_id::create("EN");
    MODE = uvm_reg_field::type_id::create("MODE");
    EN.configure  (this, 1, 0, "RW", 0, 1'b0,  1, 0, 1);
    MODE.configure(this, 2, 1, "RW", 0, 2'b00, 1, 0, 1);
  endfunction
endclass
```

`config_reg` (`THRESH` 8 bits at 8 with reset `8'hFF`, `PRESCALE` 8 bits at 0 with reset 0), `scratch_reg` (`DATA`, 32 bits, `"RW"`), `int_en_reg` (`EN`, 4 bits, `"RW"`) and `int_status_reg` (`PENDING`, 4 bits, `"W1C"`, reset `4'hF`) follow the same pattern. Bits that belong to no field, such as `CTRL[31:3]`, are reserved: the library reads them as 0 and the bit bash sequence writes them as read-only bits and expects them to read 0, which is why the completer model masks them on write (spec section 5 rule 2).

### 13.2 The block, the map and the offset trap

```systemverilog
class bridge_reg_block extends uvm_reg_block;
  `uvm_object_utils(bridge_reg_block)
  id_reg         ID;
  ctrl_reg       CTRL;
  config_reg     CONFIG;
  scratch_reg    SCRATCH0;
  scratch_reg    SCRATCH1;
  int_en_reg     INT_EN;
  int_status_reg INT_STATUS;

  function new(string name = "bridge_reg_block");
    super.new(name, UVM_NO_COVERAGE);
  endfunction

  virtual function void build();
    ID         = id_reg::type_id::create("ID");                 ID.configure(this);         ID.build();
    CTRL       = ctrl_reg::type_id::create("CTRL");             CTRL.configure(this);       CTRL.build();
    CONFIG     = config_reg::type_id::create("CONFIG");         CONFIG.configure(this);     CONFIG.build();
    SCRATCH0   = scratch_reg::type_id::create("SCRATCH0");      SCRATCH0.configure(this);   SCRATCH0.build();
    SCRATCH1   = scratch_reg::type_id::create("SCRATCH1");      SCRATCH1.configure(this);   SCRATCH1.build();
    INT_EN     = int_en_reg::type_id::create("INT_EN");         INT_EN.configure(this);     INT_EN.build();
    INT_STATUS = int_status_reg::type_id::create("INT_STATUS"); INT_STATUS.configure(this); INT_STATUS.build();

    default_map = create_map("default_map", bridge_map_pkg::APB_BASE, 4, UVM_LITTLE_ENDIAN, 1);
    default_map.add_reg(ID,         'h000, "RO");
    default_map.add_reg(CTRL,       'h004, "RW");
    default_map.add_reg(CONFIG,     'h008, "RW");
    default_map.add_reg(SCRATCH0,   'h00C, "RW");
    default_map.add_reg(SCRATCH1,   'h010, "RW");
    default_map.add_reg(INT_EN,     'h014, "RW");
    default_map.add_reg(INT_STATUS, 'h018, "RW");
    lock_model();
  endfunction
endclass
```

`create_map(name, base_addr, n_bytes, endian, byte_addressing)`: the base address of the window, the bus width in bytes (4), little endian, and byte addressing so that consecutive addresses are one byte apart. `add_reg(rg, offset, rights)` places a register at a byte offset from the base; the rights string is the map-level access, `"RO"` for `ID` and `"RW"` for everything else, including the W1C register whose policy lives in its field. `lock_model()` freezes the structure and builds the lookup tables; before it, the predictor's lookup fails with "Cannot get register by offset: Block regmodel is not locked."

The trap that breaks register models on this project: the map keys its lookup table by base plus offset, and the predictor looks a register up by the full address the APB monitor observed, for example `0x4000_0004`. If the map is created with base 0, `0x4000_0004` matches nothing, the predictor says so only at `UVM_FULL` verbosity (`REG_PREDICT_NOT_FOR_ME`), the mirror never changes, and every frontdoor access goes to base plus offset, an address outside the window, so register tests fail with `UVM_NOT_OK` statuses. The opposite mistake is `add_reg(CTRL, 32'h4000_0004)` with the base already set, which puts `CTRL` at `0x8000_0004`. Rule: the base goes into `create_map` once, offsets go into `add_reg`, and the adapters pass addresses through unchanged in both directions.

The environment calls `regmodel.build()` once right after creating the block (section 10). `regmodel.reset()` later sets every mirror back to its reset value; the test calls it whenever the DUT is in reset.

### 13.3 Adapters

A `uvm_reg_adapter` translates between `uvm_reg_bus_op`, the library's generic description of one access, and your bus item. The struct has `kind` (`UVM_READ` or `UVM_WRITE`), `addr`, `data`, `n_bits`, `byte_en` and `status` (`UVM_IS_OK` or `UVM_NOT_OK`). `reg2bus` creates a new bus item from the struct; `bus2reg` fills the struct from a bus item.

```systemverilog
class axi4l_reg_adapter extends uvm_reg_adapter;
  `uvm_object_utils(axi4l_reg_adapter)

  function new(string name = "axi4l_reg_adapter");
    super.new(name);
    supports_byte_enable = 1;     // WSTRB exists, so rw.byte_en is meaningful
    provides_responses   = 0;     // the driver writes rdata and resp into the request item
  endfunction

  virtual function uvm_sequence_item reg2bus(const ref uvm_reg_bus_op rw);
    axi4l_seq_item t = axi4l_seq_item::type_id::create("reg2bus_item");
    t.write = (rw.kind == UVM_WRITE);
    t.addr  = rw.addr[31:0];
    t.wdata = rw.data[31:0];
    t.strb  = rw.byte_en[3:0];
    t.prot  = 3'b000;
    t.aw_delay = 0; t.w_delay = 0; t.ar_delay = 0; t.bready_delay = 0; t.rready_delay = 0;
    return t;
  endfunction

  virtual function void bus2reg(uvm_sequence_item bus_item, ref uvm_reg_bus_op rw);
    axi4l_seq_item t;
    if (!$cast(t, bus_item)) begin
      `uvm_fatal("AXI4L_ADAPTER", "bus_item is not an axi4l_seq_item")
      return;
    end
    rw.kind    = t.write ? UVM_WRITE : UVM_READ;
    rw.addr    = t.addr;
    rw.data    = t.write ? t.wdata : t.rdata;
    rw.byte_en = t.strb;
    rw.n_bits  = 32;
    rw.status  = (t.resp == 2'b00 && !t.aborted) ? UVM_IS_OK : UVM_NOT_OK;
  endfunction
endclass
```

`provides_responses = 0` means: after `finish_item` returns, the map calls `bus2reg` on the very item it sent. That works only because every driver in this project fills `rdata` and the response into the request before `item_done`. `ahb_reg_adapter` is the same with `size = 3'b010` (a word) in `reg2bus`, `rw.byte_en = 4'b1111` in `bus2reg` (an `ahb_seq_item` carries no strobe field; a word covers all four lanes), and `rw.status = (!t.resp && !t.aborted) ? UVM_IS_OK : UVM_NOT_OK` (an item cut by a reset never completed, so it is not OK either). `apb_reg_adapter` is used backwards, by the predictor, so only its `bus2reg` matters:

```systemverilog
  virtual function void bus2reg(uvm_sequence_item bus_item, ref uvm_reg_bus_op rw);
    apb_seq_item t;
    if (!$cast(t, bus_item)) begin
      `uvm_fatal("APB_ADAPTER", "bus_item is not an apb_seq_item")
      return;
    end
    rw.kind    = t.write ? UVM_WRITE : UVM_READ;
    rw.addr    = t.addr;
    rw.data    = t.write ? t.wdata : t.rdata;
    rw.byte_en = t.write ? t.strb : 4'b1111;      // PSTRB is zero on reads; all lanes are read
    rw.n_bits  = 32;
    rw.status  = t.slverr ? UVM_NOT_OK : UVM_IS_OK;
  endfunction
```

`reg2bus` is pure virtual, so `apb_reg_adapter` implements it too, even though nothing calls it in version 1.

### 13.4 The predictor

`uvm_reg_predictor #(apb_seq_item)` has a receiver `bus_in`, a `map` and an `adapter`. Its `write` converts the observed item with `adapter.bus2reg`, looks the register up by address, compares the read data with the mirror when `set_check_on_read(1)` is on, and then updates the mirror. It updates the mirror even when the status is `UVM_NOT_OK`, which would record a write the completer refused, so the project subclasses it:

```systemverilog
class bridge_reg_predictor extends uvm_reg_predictor #(apb_seq_item);
  `uvm_component_utils(bridge_reg_predictor)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void write(apb_seq_item t);
    if (t.slverr) return;          // the completer changed nothing, so the mirror must not change either
    super.write(t);
  endfunction
endclass
```

The wiring of section 10 is the whole point of the design: `set_auto_predict(0)` stops the map from updating the mirror from the request, so the mirror changes only when the APB monitor sees the access arrive on the far side of the bridge. Every register test therefore tests the bridge, and every observed read is compared against the mirror. A mismatch is reported by the library with the id `RegModel`: "Register "regmodel.CTRL" value read from DUT (0x...) does not match mirrored value (0x...) (valid bit mask = 0x...)". If `predictor.adapter` is left null, the first observed transfer dies with the fatal `REG/WRITE/NULL`. If `set_sequencer` was never called, the first register access dies with the fatal `SEQ` (`neither the item's sequencer nor dedicated sequencer has been supplied`) or with `RegModel` errors about a missing adapter or sequencer.

### 13.5 Access by name

```systemverilog
virtual task main_seq();
  uvm_status_e   status;
  uvm_reg_data_t value;
  regmodel.CTRL.write(status, 32'h0000_0005);          // bus write: EN = 1, MODE = 2
  if (status != UVM_IS_OK) `uvm_error("TEST", "CTRL write returned an error")
  regmodel.CTRL.read(status, value);                   // bus read; the predictor compares it with the mirror
  regmodel.CTRL.mirror(status, UVM_CHECK);             // read and compare again, explicitly
  regmodel.INT_STATUS.write(status, 32'h0000_0003);    // W1C: clears PENDING[1:0]
  regmodel.INT_STATUS.mirror(status, UVM_CHECK);       // the mirror expects 0xC
  regmodel.SCRATCH0.set(32'hCAFE_0001);                // desired value only, no bus traffic
  regmodel.SCRATCH0.update(status);                    // writes because desired differs from mirrored
  regmodel.ID.write(status, 32'hFFFF_FFFF);            // RO: the completer ignores it
  regmodel.ID.mirror(status, UVM_CHECK);               // and the mirror still holds 0xA5B5_0001
endtask
```

`write` sends a bus write and also records the value as desired; the mirror follows only when the predictor sees the transfer. `read` returns the bus value. `mirror` with `UVM_CHECK` reads the register and compares against the mirror as it was before the read. `set` changes the desired value, `update` writes every register whose desired value differs from its mirror, and `get_mirrored_value()` returns what the library believes. `uvm_reg_data_t` is 64 bits wide, so assign a 32-bit result with a part select.

These calls take further optional arguments, the first of which is the access path. Never name its type: it is `uvm_path_e` in UVM 1.2 and `uvm_door_e` in IEEE 1800.2. Pass nothing, or the constant `UVM_FRONTDOOR` positionally, as in `mirror(status, UVM_CHECK, UVM_FRONTDOOR)`. Backdoor access needs DPI and does not exist in this build.

### 13.6 Built-in sequences

Two library sequences check the whole block through the front door. Both need only `model` and are started with a null sequencer, because the register operations use the map's sequencer:

```systemverilog
virtual task main_seq();
  uvm_reg_hw_reset_seq rst_seq = uvm_reg_hw_reset_seq::type_id::create("rst_seq");
  rst_seq.model = regmodel;
  rst_seq.start(null);
endtask
```

`uvm_reg_hw_reset_seq` calls `regmodel.reset()` and then mirrors every register that has a reset value with `UVM_CHECK`. Its hook for resetting the DUT is empty, so run it first after the test's own reset, when the completer model also holds its reset values. `uvm_reg_bit_bash_seq` flips every bit of every register, writes, reads back and compares with the expected value computed from the field's access policy; bits outside any field are bashed as read-only bits that must read back 0 (only fields marked `UVM_NO_CHECK` or write-only are skipped). Its error text begins with "Writing a ... in bit #... of register". Both must run with `slverr_pct = 0`, because a random error on a register write would otherwise be dropped by the predictor while the sequence expects the write to have happened.

To exclude one register from a built-in sequence, set a bit resource under the `REG::` namespace with the register's full name, before the sequence starts:

```systemverilog
uvm_resource_db #(bit)::set({"REG::", regmodel.ID.get_full_name()}, "NO_REG_BIT_BASH_TEST", 1, this);
```

The names are `NO_REG_TESTS`, `NO_REG_HW_RESET_TEST`, `NO_REG_BIT_BASH_TEST`, `NO_REG_ACCESS_TEST`, `NO_REG_SHARED_ACCESS_TEST`, `NO_MEM_TESTS`, `NO_MEM_ACCESS_TEST` and `NO_MEM_WALK_TEST`. No register of this project needs an exclusion; the mechanism matters when a reader adds a register the completer model cannot mirror. A whole block can be excluded with the scope pattern `{"REG::", regmodel.get_full_name(), ".*"}`; UNVERIFIED whether that pattern form matches in the no-DPI build, so prefer one exact-name resource per register.

---

## 14. Reset in the middle of traffic

`bridge_reset_test` asserts reset while transfers are in flight, three times at random moments. docs/architecture.md section 7.1 fixes what every component does; the code in sections 6.3, 7.1 and 8.2 implements it. In one table:

| Component | At the falling edge of `rst_n` | After the rising edge |
|-----------|--------------------------------|-----------------------|
| requester and manager drivers | `disable fork` kills the pin activity; idle levels at once; the in-flight item gets `aborted = 1` and `item_done` | `item_done` for the aborted item, `get_next_item`, then `wait_for_reset_release()` (which waits for `rst_n` high plus one clock edge) before driving |
| `apb_completer_driver` | `PREADY`, `PSLVERR`, `PRDATA` to 0; the transfer in progress is dropped; `model.reset()` | normal |
| monitors | the partial transaction is dropped; nothing is published | normal |
| `bridge_scoreboard` | `apb_q` and `ref_mem` cleared by its `wait (!clk_rst_vif.rst_n)` watcher | normal |
| `bridge_reg_block` | the test calls `regmodel.reset()` while `rst_n` is low | normal |

The shape is always the same: inside the driver's `forever`, `wait_for_reset_release()` after `get_next_item`, then a `fork` with the item's pin activity in one branch and `@(negedge vif.<RESETn>)` setting `req.aborted` in the other, `join_any`, `disable fork`, `drive_idle()` if aborted, `item_done()`. The completer model and the scoreboard's reference memory are cleared at the same moment, so they agree after the reset; the register model and the model's registers both return to the section 5 reset values.

Two things tutorials do that this project does not. It does not call `stop_sequences()` on the sequencers: the driver completes the interrupted handshake itself with `item_done`, so no sequence is left blocked in `finish_item`, and the sequence simply continues with its next item once the driver is back. It does not jump phases: everything runs in `run_phase`, a jump would kill only the run-time sub-phase processes and leave `run_phase` activity and objections untouched, and the library offers no safeguard that components end up consistent.

If `stop_sequences` and the driver's `item_done` are ever combined, order matters: an `item_done` after the sequencer has already emptied its fifo is the fatal `SQRBADITMDN`. Keeping the handshake entirely inside the driver is what avoids the question.

---

## 15. UVM 1.2 versus IEEE 1800.2

Most tutorials and EDA Playground examples use UVM 1.2. The library here is IEEE 1800.2-2020. Code written to the rules below compiles on both, which is what you want when you spot-check a snippet elsewhere.

| UVM 1.2 habit | What happens on 1800.2 | Write instead |
|---------------|------------------------|---------------|
| the member variable `starting_phase` in a sequence | removed; only kept as a compatibility item | `get_starting_phase()` and `set_starting_phase()`; this project does not need either |
| `` `uvm_do ``, `` `uvm_do_with ``, `` `uvm_do_on ``, `` `uvm_do_on_with `` | not defined; compile error | `start_item`, checked `randomize() with {...}`, `finish_item` |
| `uvm_path_e`, `UVM_DEFAULT_PATH` in register calls | the type is `uvm_door_e` with `UVM_DEFAULT_DOOR`; the old names exist only as compatibility typedefs | never name the type; pass the constant `UVM_FRONTDOOR` or nothing |
| field macros with a flag such as `UVM_NOCOMPARE` alone | treated as a no-op with a warning, so the field is not copied or printed | `UVM_DEFAULT \| UVM_NOCOMPARE`; this project uses no field macros at all |
| `uvm_test_done`, `global_stop_request()` | do not exist | the phase objection of `run_phase` |
| `set_config_int`, `get_config_string` and friends | deprecated in 1.2, gone here | `uvm_config_db` |
| the global `factory` variable | gone | `uvm_factory::get()` or a component's `set_type_override_by_type` |
| the global `uvm_top` | gone except as a compatibility item | `uvm_root::get()` |
| `phase.phase_done.set_drain_time(...)` | still exists as compatibility | `phase.get_objection().set_drain_time(this, t)` |

`run_test()`, `uvm_report_server::get_server()`, `uvm_config_db`, report catchers and the phase methods are identical in both.

---

## 16. Messages you will meet

| Message or id | Severity | Cause | Fix |
|---------------|----------|-------|-----|
| `INVTST` "Requested test from command line +UVM_TESTNAME=... not found" | fatal | typo, or the test package is not imported by the top | import `bridge_test_pkg` or `apb_unit_pkg` in the top; spell the class exactly |
| `NOCOMP` "No components instantiated" | fatal | `run_test()` with no `+UVM_TESTNAME` and no component | pass `+UVM_TESTNAME=<test>` |
| null object access at the first `vif.` use | simulator crash | a `uvm_config_db::get` failed and its return value was ignored, or `cfg.vif` was never set | check every get (section 4.1); set `vif` in the top for the interface the test needs |
| "Get_next_item called twice without item_done or get in between" | error | a driver called `get_next_item` again before `item_done` | one `item_done` per `get_next_item` |
| `SQRBADITMDN` "Item_done() called with no outstanding requests" | fatal | `item_done` without a matching `get_next_item`, usually from a reset path that calls it twice | call `item_done` only while an item is in flight (exactly one `item_done` per `get_next_item`, as the drivers of steps 2.6 and 3.4 do) |
| `PH_TIMEOUT` "Default timeout of ... hit" or "Explicit timeout of ... hit" | fatal | an objection is never dropped, a driver never calls `item_done`, or the DUT never answers | find who holds the objection; check `PREADY`, `BVALID`, `HREADYOUT` in the waves |
| summary printed at time zero with no traffic | none | nobody raised an objection in `run_phase` | raise in the test before `main_seq`, drop after |
| `DCLPSQ` "Error casting p_sequencer" | fatal | a sequence with `` `uvm_declare_p_sequencer `` was started on a sequencer of another type | start it on the right sequencer; this project declares no `p_sequencer` |
| `RNDFLD` "Randomization failed in uvm_rand_send action" | warning | a `uvm_do` style macro met an unsatisfiable constraint and sent the item anyway | you copied a macro; write the three steps with a checked `randomize()` |
| `RegModel` "value read from DUT (0x...) does not match mirrored value (0x...)" | error | the bridge corrupted or dropped a register access, the completer model disagrees with the field's access policy, the map base is wrong, or a `slverr_pct` run reached a register | compare the APB item in the log with the register's offset; run register tests with `slverr_pct = 0` |
| `SEQ` "neither the item's sequencer nor dedicated sequencer has been supplied", or `RegModel` "does not have an adapter registered", "... sequencer registered" | fatal (`SEQ`) or error (`RegModel`) | `set_sequencer(sqr, adapter)` missing or called with null | wire the map in `connect_phase` (section 10) |
| "Cannot get register by offset: Block regmodel is not locked" | error | `lock_model()` never called | end `build()` with `lock_model()` |
| `REG/WRITE/NULL` | fatal | `predictor.adapter` is null when the first transfer arrives | assign `predictor.adapter` in `connect_phase` |
| `REG_PREDICT_NOT_FOR_ME` | info at `UVM_FULL` | an observed transfer targets no register: memory, hole or reserved region | expected; if it appears for a register address, the map base is wrong |
| `PENDING REG ITEMS` | error in `check_phase` | the predictor received part of a multi-beat access | a monitor published a transfer that reset interrupted; drop partial transfers |
| "Response queue overflow, response was dropped" | warning | a driver sends separate response objects and the sequence never collects them | this project fills the request item instead; never call `item_done(rsp)` |

---

## 17. Pitfalls

1. **Unchecked `uvm_config_db::get`.** The variable stays null and the crash happens elsewhere. Every get is `if (!...) `uvm_fatal`.
2. **A different type in set and get.** `#(virtual apb_if)` on one side and anything else on the other is a different database. Copy the type spelling, do not retype it.
3. **Forgetting to set a child's `cfg` handle.** The parent assigns `child.cfg = cfg` right after `create`; the child's `build_phase` runs after the parent's, so the handle is there in time, and a child whose `cfg` is still null stops with the `CFG` fatal. `uvm_config_db` is used only for what the top publishes (virtual interfaces, `upstream_kind`, `apb_passive`, `use_uvm_completer`).
4. **`new` instead of `type_id::create`.** Compiles, runs, and quietly disables every factory override.
5. **Object macro on a component or the other way round.** The compile error talks about constructor arguments; check which base class you extended.
6. **Reusing one item object in a monitor.** Every subscriber then holds the same handle. Create a new item per transfer.
7. **Missing `item_done` or a second `get_next_item`.** The sequence hangs in `finish_item` and the run dies with `PH_TIMEOUT`.
8. **Unchecked `randomize()`.** The old values are used silently. Always `if (!req.randomize() with {...}) `uvm_fatal`.
9. **Register map with base 0.** The predictor never finds a register and every frontdoor access targets base plus offset, outside the window, so register tests fail with `UVM_NOT_OK` statuses. The base goes into `create_map`, offsets into `add_reg`.
10. **Full addresses in `add_reg`.** `add_reg(CTRL, 32'h4000_0004)` with the base set lands at `0x8000_0004`.
11. **Register tests with random errors on.** The predictor drops errored transfers, the sequence expects them to have happened, and `RegModel` fires. `slverr_pct = 0` for every register test.
12. **Expecting `+UVM_VERBOSITY` or `+UVM_TIMEOUT` to work by themselves.** Under `UVM_NO_DPI` the library sees only `+UVM_TESTNAME`; the base test reads the rest.
13. **Chatty messages at `UVM_MEDIUM`.** A thousand-transfer regression log becomes unreadable. Per-transaction messages go at `UVM_HIGH`.
14. **Copying `vif.cb.psel <= 1` from a tutorial.** No clocking blocks here; write `@(posedge vif.PCLK); vif.PSEL <= 1'b1;`.
15. **Copying `` `uvm_do_with `` from a tutorial.** It does not exist in this library; write the three steps.
16. **Calling `item_done` from both the reset path and `stop_sequences` cleanup.** The second one is `SQRBADITMDN`. This project keeps the handshake inside the driver and never calls `stop_sequences`.
17. **Forgetting `super.build_phase(phase)`.** The agent ignores its configuration and tutorials' `is_active` resources do nothing.
18. **A `uvm_fatal` where an error would do.** Fatal ends the run before `report_phase`, so the banner is missing and nothing after the fatal is checked. Use fatal only for conditions that make the rest of the test meaningless, such as a missing config object.

---

## 18. Checklist

You should be able to, without looking anything up:

- [ ] write a component with the constructor, the utils macro and a `build_phase` that calls `super` first and creates a child with the factory;
- [ ] publish a virtual interface from the top and fetch it in the test with a checked `get`, and say which three things must match;
- [ ] write a sequence item with hand-written `do_copy`, `do_compare` and `convert2string`;
- [ ] write a sequence body with `start_item`, a checked `randomize() with`, and `finish_item`, and say what `finish_item` waits for;
- [ ] write a driver loop with `get_next_item`, pin driving at `@(posedge CLK)` with `<=`, and `item_done`, inside the fork/join_any reset shape;
- [ ] write a monitor that creates a new item per transfer and publishes it on an analysis port, and connect that port to a `uvm_subscriber` and to a two-input scoreboard;
- [ ] explain what `is_active` and `role` build in `apb_agent`;
- [ ] write the base test's `run_phase` with objection, reset, `main_seq`, drain time, and the `report_phase` banner;
- [ ] say why `+UVM_VERBOSITY` is read by the base test and how `set_timeout` and `set_max_quit_count` are applied;
- [ ] write a register class with `configure` and the block with `create_map` at `APB_BASE`, `add_reg` at offsets and `lock_model()`;
- [ ] explain `set_auto_predict(0)`, `set_check_on_read(1)` and why `bridge_reg_predictor` drops errored transfers;
- [ ] use `write`, `read`, `mirror(status, UVM_CHECK)`, `set` and `update` on a register by name, and start `uvm_reg_hw_reset_seq`;
- [ ] name five UVM 1.2 habits that break on IEEE 1800.2 and what replaces each.

If any box is unchecked, reread that section and type its code again.
