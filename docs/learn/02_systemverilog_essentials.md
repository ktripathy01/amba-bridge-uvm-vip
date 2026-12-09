# SystemVerilog essentials for this project

Read this before Phase 1. Everything here is used later; nothing here is optional. Each section ends with a tiny exercise. Do the exercises; they are the fastest way to learn the syntax.

Terms are defined the first time they appear. When a later document says "see SV note 4.2", it means section 4.2 of this file.

---

## 1. What SystemVerilog is

SystemVerilog (SV) is one language with two halves:

- **Design (RTL) subset.** Describes hardware: registers, wires, state machines. The bridges you verify are written in this subset. RTL stands for register-transfer level: you describe what happens to registers on every clock edge.
- **Verification subset.** Classes, randomization, queues, assertions. Your UVM testbench uses this subset. It never becomes hardware; a simulator executes it.

A **simulator** compiles all your `.sv` files, builds the design plus testbench, and runs it in simulated time. Time in a simulation is fake: `#10ns` means "advance simulated time by 10 ns" (this project always writes the unit), nothing to do with wall-clock seconds.

Files end in `.sv`. Compile order matters: a package must be compiled before anything that imports it, and a module must be compiled before it is instantiated (most simulators are lenient on module order, strict on packages).

---

## 2. Data types and literals

### 2.1 Four-state versus two-state

| Type | States | Use for |
|------|--------|---------|
| `logic` | 0, 1, X (unknown), Z (high-impedance) | Every design signal and every interface signal |
| `bit` | 0, 1 | Testbench variables where X is impossible or unwanted |
| `int` | 32-bit signed, two-state | Counters, loop variables, sizes |
| `byte` | 8-bit signed, two-state | Rarely; prefer `bit [7:0]` |
| `integer` | 32-bit signed, four-state | Old Verilog; avoid |
| `string` | text | Names, messages |
| `real` | floating point | Almost never in this project |

X matters in commercial simulators: an uninitialized `logic` is X, and an X on a DUT output after reset is a reset bug. Verilator, the simulator this project uses, is **two-state**: it has no X or Z at run time (uninitialized values become 0, or random values when you ask for it). That is why this project keeps `logic` for every signal (the code stays correct on four-state simulators) but writes no X checks: they could never fire. Reset bugs are caught instead by assertions on the reset values themselves.

### 2.2 Vectors

```systemverilog
logic [31:0] addr;      // 32 bits, bit 31 is the most significant
logic [3:0]  strb;      // 4 bits
logic        valid;     // 1 bit
```

`addr[1:0]` selects the two lowest bits. `addr[31:2]` is the word address.

### 2.3 Literals

```systemverilog
32'h0000_1000   // 32-bit hexadecimal; underscores are ignored, use them for readability
4'b1010         // 4-bit binary
8'd255          // 8-bit decimal
'0  '1  'x  'z  // fill all bits with 0, 1, X or Z (width taken from context)
```

An unsized literal such as `5` is 32 bits. Mixing widths silently truncates or zero-extends; the simulator usually warns, so read warnings.

### 2.4 typedef, enum, struct, parameters

```systemverilog
typedef logic [31:0] word_t;                 // a name for a type

typedef enum logic [1:0] { IDLE = 2'b00,     // enumerated type with an explicit base type and encodings
                           SETUP = 2'b01,
                           ACCESS = 2'b10 } apb_state_e;

typedef struct packed {                       // packed struct: behaves like a vector with named slices
  logic [31:0] addr;
  logic        write;
} req_t;

parameter  int ADDR_W = 32;                   // module parameter: can be overridden at instantiation
localparam int STRB_W = ADDR_W / 8;           // derived constant: cannot be overridden
```

Enum values print by name with `%s` when you use `.name()`: `$display("%s", state.name());` Enums are the standard way to write a state machine's state.

**Exercise 2.** Write a file `sandbox/01_sv/types_demo.sv` with a module `types_demo` containing an `initial` block that declares one variable of each type above, assigns a value, and prints it with `$display`. Compile and run it (the toolchain note gives the command).

---

## 3. Modules: the unit of hardware

### 3.1 Declaration with ANSI-style ports

```systemverilog
module counter #(
  parameter int WIDTH = 8
) (
  input  logic             clk,
  input  logic             rst_n,     // _n suffix = active low: reset is active when the signal is 0
  input  logic             en,
  output logic [WIDTH-1:0] count
);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)      count <= '0;          // asynchronous active-low reset
    else if (en)     count <= count + 1'b1;
  end

endmodule
```

Rules you will use constantly:

- `always_ff @(posedge clk or negedge rst_n)` describes flip-flops. Inside it use **nonblocking** assignment `<=`. Every register is written in exactly one `always_ff`.
- `always_comb` describes combinational logic (no clock). Inside it use **blocking** assignment `=`. Every output of an `always_comb` must be assigned on every path, or you create an unintended latch; give defaults at the top of the block.
- `assign y = a & b;` is the one-line form of combinational logic.
- Never mix `<=` and `=` in the same block.

### 3.2 Instantiation with named connections

```systemverilog
counter #(.WIDTH(16)) u_counter (
  .clk   (clk),
  .rst_n (rst_n),
  .en    (count_en),
  .count (count_val)
);
```

Always connect ports by name (`.port(signal)`), never by position. `.*` connects every port to a signal of the same name in the enclosing scope; it is convenient in testbench tops but hides mistakes in RTL.

### 3.3 The state machine pattern used by both bridges

```systemverilog
typedef enum logic [1:0] { S_IDLE, S_SETUP, S_ACCESS } state_e;
state_e state, state_nxt;

// 1. state register
always_ff @(posedge clk or negedge rst_n)
  if (!rst_n) state <= S_IDLE;
  else        state <= state_nxt;

// 2. next-state logic (combinational)
always_comb begin
  state_nxt = state;                 // default: stay
  case (state)
    S_IDLE:   if (start)  state_nxt = S_SETUP;
    S_SETUP:              state_nxt = S_ACCESS;
    S_ACCESS: if (pready) state_nxt = S_IDLE;
    default:              state_nxt = S_IDLE;
  endcase
end

// 3. outputs (combinational, decoded from state)
assign psel    = (state != S_IDLE);
assign penable = (state == S_ACCESS);
```

Three blocks: state register, next-state logic, output decode. You will write exactly this shape for the APB side of both bridges.

**Exercise 3.** Write `counter` as above and a testbench module `counter_tb` (section 6) that resets it, enables it for 10 clocks, and prints the count each cycle. Expected final value: 10.

---

## 4. Interfaces: bundling a bus

### 4.1 Why

An APB bus is nine signals. Passing nine ports through every module and every class is error-prone. An **interface** is a named bundle of signals that you instantiate once in the testbench top and pass around as a single handle.

```systemverilog
interface apb_if (input logic PCLK, input logic PRESETn);
  logic [31:0] PADDR;
  logic        PSEL;
  logic        PENABLE;
  logic        PWRITE;
  logic [31:0] PWDATA;
  logic [3:0]  PSTRB;
  logic [2:0]  PPROT;
  logic [31:0] PRDATA;
  logic        PREADY;
  logic        PSLVERR;
endinterface
```

Instantiate in the top: `apb_if apb (.PCLK(clk), .PRESETn(rst_n));` and connect the DUT ports to `apb.PADDR`, `apb.PSEL`, and so on.

### 4.2 Driving and sampling at the clock edge without races

The testbench and the DUT both react to the same rising clock edge. If the testbench writes a signal at the edge with a blocking assignment (`=`) and the DUT reads it at the same edge, which value does the DUT see? That is a **race**, and the answer can differ between simulators and even between runs. The project uses one simple rule everywhere, in every driver and every monitor:

- **Drive** interface signals only with nonblocking assignments (`<=`) in a statement that follows `@(posedge CLK)`.
- **Sample** interface signals only in a statement that follows `@(posedge CLK)`, reading them with ordinary expressions.

```systemverilog
// driver side (inside a class task; vif is a virtual interface handle)
@(posedge vif.PCLK);
vif.PSEL    <= 1'b1;           // visible to everyone from just after this edge
vif.PENABLE <= 1'b0;
vif.PADDR   <= addr;
@(posedge vif.PCLK);
vif.PENABLE <= 1'b1;

// monitor side
@(posedge vif.PCLK);
if (vif.PSEL && vif.PENABLE && vif.PREADY) begin   // the values that were on the wires before this edge
  ...
end
```

Why this is race-free: at a clock edge the simulator first runs every process that was waiting for the edge (the DUT's `always_ff` blocks, your monitor, your driver). All of them read the values the wires had **before** the edge. Only after all of them have run does the simulator apply the nonblocking assignments, so the new values appear "just after" the edge, exactly like a flip-flop output. The DUT and the monitor therefore always agree on what a cycle contained.

Textbooks also describe **clocking blocks** (`clocking cb @(posedge clk); default input #1step output #1; ... endclocking`) for the same purpose. This project does not use them: on Verilator 5.054 a clocking block accessed through a virtual interface can drop data (Verilator issue 7688, still open on 2026-11-06). The posedge-plus-`<=` rule gives the same safety with plainer code. If you read a UVM tutorial that writes `vif.cb.psel <= 1`, translate it to `@(posedge vif.PCLK); vif.PSEL <= 1;`.

### 4.3 Virtual interfaces

Classes cannot contain interface instances, but they can hold a **handle** (pointer) to one: `virtual apb_if vif;`. The testbench top puts the real interface into a database; the driver fetches it (UVM note on `uvm_config_db`). Forgetting to set it gives a null handle and a runtime crash that reads like "null object access" at the first `vif.` use.

**Exercise 4.** Put `apb_if` (4.1) in a file, instantiate it in a top module with a clock generator (`always #5ns clk = ~clk;`), and from an `initial` block drive `PSEL` high for exactly one cycle using the posedge-plus-`<=` rule. Add an `always @(posedge clk)` block that prints `$time` and `PSEL`. Observe that the printing block sees `PSEL` high in exactly one print, the one at the edge after the drive, which is the cycle the hardware would also see.

---

## 5. Packages and includes

A **package** groups types, classes and functions under one name so other files can import them.

```systemverilog
package apb_agent_pkg;
  import uvm_pkg::*;             // packages can import other packages
  `include "uvm_macros.svh"      // macros must be included, not imported
  `include "apb_seq_item.sv"     // class files are textually included into the package
  `include "apb_driver.sv"
endpackage
```

Rules:

- One package per agent. Classes live in separate files that are `` `include``d into the package body. The class files have no `package` statement of their own.
- `import pkg::*;` makes everything in the package visible. Importing in a module or another package is fine; you can also import inside a class file if the package wrapper does not already.
- The simulator finds `` `include`` files through include directories passed on the command line (`+incdir+<dir>`). Compile errors like "cannot find include file" mean a missing `+incdir`.
- An **interface** is not put in a package; it is compiled as its own top-level unit.
- A **file list** (`.f` file) lists `+incdir+` options and the files in compile order. Every simulator accepts `-f <file>`.

**Exercise 5.** Create `my_pkg.sv` declaring a `typedef enum {RED, GREEN} color_e;` and a function `function automatic string describe(color_e c); return c.name(); endfunction`. Create `pkg_tb.sv` with a module that imports the package and prints `describe(GREEN)`. Compile both (package first) and run.

---

## 6. Testbench procedural code

### 6.1 Time and events

```systemverilog
module tb;
  logic clk = 0;
  logic rst_n;
  always #5ns clk = ~clk;            // 10 ns clock period (toggle every 5 ns)

  initial begin                      // runs once from time 0
    rst_n = 0;
    repeat (3) @(posedge clk);       // wait three rising edges
    rst_n = 1;
    #100ns;                          // wait 100 ns
    $display("[%0t] done", $time);
    $finish;                         // end the simulation
  end
endmodule
```

This project puts no `timescale` directive in any file (spec section 2 and section 13 rule 10): the time unit comes from Verilator's `--timescale 1ns/1ps` option, and every delay literal carries its own unit, as in `#5ns`. A bare `#5` would mean 5 ns only because of that option, so write the unit.

Waiting constructs: `@(posedge clk)`, `@(negedge rst_n)`, `wait (ready == 1)`, `#10ns` (a delay, always with its unit in this project).

### 6.2 fork and join

```systemverilog
fork
  drive_request();          // all branches start at the same simulated time
  watch_for_reset();
join_any                    // continue when ANY branch finishes
disable fork;               // kill the branches still running
```

| Keyword | Continues when |
|---------|----------------|
| `join` | all branches finish |
| `join_any` | the first branch finishes |
| `join_none` | immediately (branches run in the background) |

The `fork ... join_any; disable fork;` shape is how a driver abandons a transfer when reset arrives mid-transfer (Phase 6).

### 6.3 Tasks and functions

```systemverilog
function automatic int add(int a, int b);   // functions take zero simulated time; cannot wait
  return a + b;
endfunction

task automatic wait_cycles(int n);         // tasks can consume time
  repeat (n) @(posedge clk);
endtask
```

Always write `automatic`: it gives each call its own variables, which is required when a task is called from several places at once (common in testbenches). Class methods are automatic by default.

### 6.4 Printing

```systemverilog
$display("addr=0x%08h data=0x%08h write=%0d", addr, data, write);
string s = $sformatf("count=%0d", count);    // format into a string
```

`%0d` means decimal with no padding, `%08h` eight hex digits, `%b` binary, `%s` string, `%0t` time, `%p` prints a whole struct or array.

### 6.5 Random numbers without classes

`$urandom` returns a 32-bit random value. `$urandom_range(10, 2)` returns a value between 2 and 10 inclusive. Both are seeded by the simulator seed, so a run is repeatable from its seed. UVM randomization (section 7) is preferred inside the testbench; these are fine in quick experiments.

**Exercise 6.** Write a testbench that forks two branches: one waits 50 ns (`#50ns`) and prints "A", the other waits 30 ns and prints "B". Use `join_any` then `disable fork`. Expected output: only "B". Change to `join` and expect both.

---

## 7. Classes: the testbench building block

### 7.1 Handles versus objects

```systemverilog
class packet;
  bit [31:0] addr;
  bit [31:0] data;

  function new(bit [31:0] a = 0);   // constructor with a default argument
    addr = a;
  endfunction

  function void show();
    $display("addr=%08h data=%08h", addr, data);
  endfunction
endclass

packet p;            // a handle (pointer); currently null
p = new(32'h100);    // creates an object and points p at it
p.show();
packet q = p;        // q points at the SAME object; no copy happened
```

Using a null handle (`p.show()` before `new`) is a runtime fatal error. UVM objects are created with the factory (`packet::type_id::create("p")`) instead of `new`, for reasons the UVM note explains; the handle rules are identical.

### 7.2 Inheritance and virtual methods

```systemverilog
class base_item;
  virtual function string convert2string();
    return "base";
  endfunction
endclass

class apb_item extends base_item;
  function string convert2string();          // overrides the base version
    return "apb";
  endfunction
endclass

base_item h = apb_item::new();               // handle of base type pointing at a derived object
$display(h.convert2string());                // prints "apb" because the method is virtual
```

Every UVM class you write extends a UVM base class and overrides virtual methods (`build_phase`, `run_phase`, `body`). Always call `super.<method>(...)` first inside an override of a phase method.

### 7.3 Parameterized classes

```systemverilog
class fifo #(type T = int, int DEPTH = 8);
  T q[$];
endclass

fifo #(.T(apb_item), .DEPTH(16)) f;
```

UVM uses this everywhere: `uvm_sequencer #(apb_item)`, `uvm_driver #(apb_item)`, `uvm_config_db #(virtual apb_if)`.

### 7.4 Randomization and constraints

```systemverilog
class apb_item;
  rand bit [31:0] addr;
  rand bit [31:0] data;
  rand bit        write;
  rand int        wait_states;

  constraint c_addr_aligned { addr[1:0] == 2'b00; }                 // word aligned
  constraint c_addr_range   { addr inside {[32'h1000:32'h1FFC]}; }
  constraint c_waits        { wait_states inside {[0:4]}; }
  constraint c_read_strb    { !write -> wait_states <= 2; }                  // implication: "if read then ..."
endclass

apb_item it = new();
if (!it.randomize())                  // randomize returns 0 on failure; ALWAYS check
  $fatal(1, "randomize failed");
if (!it.randomize() with { write == 1; })   // inline constraint for this call only
  $fatal(1, "randomize failed");
```

- `rand` variables get new values on each `randomize()`; `randc` cycles through all values before repeating.
- `inside {...}` is a set membership; `a -> b` inside a constraint means "if a then b must hold". Textbooks also show `dist` (weighted values), `solve ... before` and `unique`; this project does not use them: spec section 13 rule 5 keeps constraints to `inside`, relational operators and implication, which every simulator handles alike and which are easy to debug. To make one value more likely, pick a range with `$urandom_range` first and then call `randomize() with { addr inside {[lo:hi]}; }`.
- Constraints combine: all `constraint` blocks and the inline `with` must hold at once. Contradictory constraints make `randomize()` return 0, and the simulator does nothing else, so an unchecked call silently leaves old values. This is the most common beginner bug in constrained-random testbenches.
- Turn a constraint off: `it.c_addr_range.constraint_mode(0);`. Turn a variable's randomization off: `it.addr.rand_mode(0);`.
- `pre_randomize()` and `post_randomize()` run automatically before and after each randomize call.

**Exercise 7.** Write `apb_item` as above with a `convert2string()` that returns a one-line description. In an `initial` block randomize it 20 times and print each. Confirm every address is word aligned and inside the range, and that every read has at most 2 wait states. Run it twice with two different seeds (`+verilator+seed+1`, `+verilator+seed+2`) and confirm the values differ.

---

## 8. Data structures

```systemverilog
bit [7:0]  fixed[16];            // fixed-size array
int        dyn[];                // dynamic array: dyn = new[8];  dyn.size()
apb_item   q[$];                 // queue: unbounded, ordered
bit [31:0] mem[bit [31:0]];      // associative array keyed by a 32-bit address: sparse memory
```

Queue operations: `q.push_back(x)`, `x = q.pop_front()`, `q.size()`, `q.delete()`, `q[0]` (peek front), `q.delete(i)`.

Associative array operations: `mem[addr] = data;`, `if (mem.exists(addr))`, `mem.delete(addr)`, `mem.delete()` (all), `foreach (mem[a]) $display("%h: %h", a, mem[a]);`, `mem.num()`.

Why these matter here: the scoreboard's expected transactions sit in a queue (first in, first out, exactly the order the bridge must preserve); the reference memory and the responder memory are associative arrays keyed by word address (sparse, so a 4 GB address space costs nothing).

Strings: `string s = "abc"; s.len(); s.toupper(); {s, "def"}` concatenates; `s.substr(0, 1)`.

**Exercise 8.** Write `sandbox/01_sv/mem_demo.sv` (module `mem_demo`) that pushes five randomized `apb_item`s into a queue, writes each one's data into an associative array at its address, pops them back out in order, and checks that reading the array gives the same data. Print PASS or FAIL.

---

## 9. Pitfalls that cost beginners hours

1. **Unchecked `randomize()`.** Always `if (!x.randomize()) `uvm_fatal(...)`.
2. **Blocking assignments in `always_ff`.** Use `<=`. Using `=` compiles and simulates "almost" right, then breaks on the day a signal is read in another block.
3. **Testbench and DUT racing at the clock edge.** Drive with `<=` after `@(posedge clk)` and sample after `@(posedge clk)` (4.2). Never drive a DUT input with a blocking assignment exactly at `@(posedge clk)`.
4. **Comparing with X.** `if (a == 1'bx)` is never true; `==` returns X when either side has X, and `if (X)` is false. Use `===` or `$isunknown(a)`. Note that Verilator is a two-state simulator: X and Z become 0 (or random values with `--x-initial unique`), so X checks never fire there; this project writes none.
5. **Missing `automatic`** on tasks called concurrently: calls share variables and corrupt each other.
6. **Forgetting `begin ... end`** around multi-statement `if` bodies.
7. **Width mismatch** in assignments and comparisons: `4'hF == 32'h0000_000F` is true, but `addr[1:0] == 2'b100` is a width error that the tool may only warn about (and the comparison can never be true).
8. **Null handle** before `new` or `create`.
9. **`case` without `default`** in combinational logic creates latches.
10. **Forgetting `$finish`** so the simulation runs forever (your `always` clock never stops). In UVM, `run_test()` ends the simulation when all objections drop; without objections it ends at time 0.
11. **Integer division** truncates: `7/2` is 3.
12. **Include-file paths.** "File not found" almost always means a missing `+incdir+`.

---

## 10. Checklist before starting Phase 2

You should be able to, without looking anything up:

- [ ] write a module with an asynchronous active-low reset and a state machine in the three-block style;
- [ ] write an interface and drive one of its signals with `<=` after `@(posedge clk)` from an `initial` block, and watch it from an `always @(posedge clk)` block;
- [ ] write a package that includes two class files, and compile it from a file list;
- [ ] write a class with `rand` fields and constraints, randomize it with a checked return value, and print it;
- [ ] use a queue and an associative array;
- [ ] use `fork ... join_any; disable fork;`.

If any box is unchecked, redo that section's exercise.
