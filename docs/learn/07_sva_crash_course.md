# SystemVerilog Assertions crash course

Read this before the SVA phase of the roadmap. It teaches the small subset of SystemVerilog Assertions (SVA) that docs/architecture.md section 13 rule 3 allows, the `bind` statement that attaches a checker to a design module, and the reporting pattern of section 8.10. Everything here runs on Verilator 5.054. Every name, label and id comes from docs/architecture.md; when a tutorial on the web uses different ones, the specification wins.

Terms are defined the first time they appear. "SV note 4.2" means section 4.2 of docs/learn/02_systemverilog_essentials.md. The roadmap tells you when to type each file.

---

## 1. What an assertion is

An assertion is a statement that something must always be true. The simulator checks it while the test runs and reports every violation. A scoreboard compares transactions after they finish; an assertion catches a protocol mistake in the exact cycle it happens, with the signal values that caused it. The two kinds of check complement each other, and this project uses both.

SystemVerilog has two kinds of assertion.

An **immediate assertion** is a procedural statement that works like an `if`. It runs when the surrounding `always`, `initial`, task or function reaches it, and it looks at the values at that instant.

```systemverilog
assert (count < 16) else $display("count overflow");
```

This project writes no immediate assertions. You will meet the syntax inside the UVM library, so recognize it.

A **concurrent assertion** is evaluated once per clock edge, using the values sampled just before that edge, and it can describe behavior that spans several cycles, for example "one cycle after SETUP comes ACCESS". Every protocol rule in this project is a concurrent assertion.

```systemverilog
a_apb_no_penable_without_psel: assert property (@(posedge PCLK) disable iff (!PRESETn)
  PENABLE |-> PSEL)
  else $display("PENABLE without PSEL");
```

Read it as: at every rising edge of `PCLK`, unless reset is active, if `PENABLE` is high then `PSEL` must be high too. The name before the colon is the **label**. The statement after `else` is the **action block**, which runs when the check fails. Section 3 takes this line apart piece by piece, and section 4 replaces the `$display` with the project's real action block.

Three statements use the same property syntax:

| Statement | What it does | In this project |
|-----------|--------------|-----------------|
| `assert property (p)` | checks `p` at every clock edge, runs the action block on failure | every protocol rule |
| `cover property (p)` | counts how often `p` completed; never fails | proof that a rule was exercised (section 5) |
| `assume property (p)` | a constraint for formal tools; simulators treat it like `assert` | not used |

Vocabulary for the buses: on APB the **Requester** starts a transfer and the **Completer** answers it; on AXI and AHB the **Manager** starts and the **Subordinate** answers. Older documents, and many tutorials, say master and slave for the same roles.

Where the checkers live: `tb/sva/apb_sva.sv`, `tb/sva/axi4l_sva.sv` and `tb/sva/ahb_sva.sv` are plain modules. They are attached to the RTL with `bind` (section 10), never written inside the RTL files. The RTL stays clean, a synthesis or lint tool never sees the checkers, and a change to a checker never touches a design file. This is Cummings' advice in his DVCon paper on bind files: use bind files, avoid inline SVA.

---

## 2. When a checker looks: the sampling model

A concurrent assertion does not read a signal at a random moment. The simulator divides every time step, which is everything that happens at one simulated time, into ordered **regions**. The ones that matter here, in order:

1. **Preponed**: the values that concurrent assertions use are sampled. Nothing has changed yet in this time step, so these are the values from just before the clock edge.
2. **Active**: the RTL `always_ff` blocks react to the edge, blocking assignments and `assign` statements execute.
3. **NBA**: nonblocking assignments take effect. This is when a flip-flop output, or a driver's `vif.PSEL <= 1`, actually changes.
4. **Observed**: the assertions are evaluated with the sampled values.
5. **Reactive**: action blocks run.

IEEE 1800-2017 clause 16.5.1 states the rule: assertion variables are sampled in the Preponed region of the time step in which the clock event occurs. The consequences shape every piece of code in this project.

**A checker sees what a flip-flop sees.** A flip-flop clocked by `posedge PCLK` captures the value its input had just before the edge. The assertion samples the same value. So when the RTL writes a register with `<=` at an edge, the checker sees the old value in this tick and the new value in the next tick. This is the cycle-accurate view you draw in a timing diagram, and it is why `$past(sig)` at tick N is exactly the value sampled at tick N minus 1.

**This is why drivers use nonblocking assignments.** If a driver wrote `vif.PSEL = 1` with a blocking assignment right after `@(posedge vif.PCLK)`, the change would happen in the Active region of the same time step. The assertion has already sampled the old value, but the DUT's flip-flops might see the old value or the new one depending on which process the simulator ran first. That is a race, and it can differ from one simulator to the next. With `vif.PSEL <= 1` the change lands in the NBA region, after every reader of this edge has seen the old value, and every flip-flop sees the new value only at the next edge. The driver, the DUT, the monitor and the checker then agree on what each cycle contained. SV note 4.2 gives the same rule from the driver's side.

**This is why checkers live on `posedge`.** Textbooks offer clocking blocks for the same purpose; this project does not use them, because Verilator 5.054 still has an open issue with clocking blocks reached through virtual interfaces. The drivers write with `<=` at `@(posedge CLK)`, the monitors read at `@(posedge CLK)`, and every assertion is clocked `@(posedge CLK)`. Keep that symmetry and you never debug a sampling race.

**Action blocks run later than the sample.** By the Reactive region the nonblocking assignments have landed, so a plain signal name inside an action block shows the value after the edge, not the value the assertion judged. Print `$sampled(sig)` instead; it returns the sampled value. Section 4 shows the pattern.

**`disable iff` is not sampled.** The reset expression in `disable iff (!PRESETn)` is read with its current value, so an asynchronous reset switches a check off the moment it is asserted. That is exactly what an asynchronous reset needs.

**Exercise 2.** Reread SV note 4.2's two code fragments. For the driver fragment, write down in which region each `vif.PENABLE <= 1'b1` becomes visible, and at which edge a checker clocked on `PCLK` first samples it as 1. Expected answer: NBA region of the edge where the driver statement runs; sampled as 1 at the following edge.

---

## 3. The building blocks of a rule

### 3.1 The clock

Every concurrent assertion needs a clocking event. In this project it is always written inside the property, as `@(posedge PCLK)`, `@(posedge ACLK)` or `@(posedge HCLK)`. One evaluation **attempt** starts at every such edge. Writing `@(PCLK)` instead samples on both edges and makes every multi-cycle rule wrong, so always type `posedge`.

SystemVerilog also lets you declare a default clock once per module. This project does not, so that each rule can be read top to bottom with nothing hidden elsewhere.

### 3.2 disable iff

`disable iff (!PRESETn)` abandons every attempt of the property the moment `PRESETn` goes low. An abandoned attempt is neither a pass nor a fail. Without it, every rule would fire during reset, when the Requester has not driven anything sensible yet. It may appear only at the front of a property, right after the clock, never inside an operator.

Every protocol rule in this project carries `disable iff (!<RESETn>)`. The reset-behavior rules of section 7 are the only exception, because a rule that says "during reset PSEL is low" would switch itself off during reset.

### 3.3 property and sequence declarations

A **sequence** is a pattern over consecutive clock ticks. A **property** is a sequence or a statement about sequences, such as an implication. Both can be declared with a name and formal arguments and then used in several assertions:

```systemverilog
property p_hold_until_accepted(valid, ready);
  @(posedge ACLK) disable iff (!ARESETn)
  (valid && !ready) |-> ##1 valid;
endproperty

a_axi_awvalid_stable: assert property (p_hold_until_accepted(AWVALID, AWREADY));
a_axi_wvalid_stable:  assert property (p_hold_until_accepted(WVALID,  WREADY));
```

The arguments are substituted textually, so one property can serve all five AXI channels. This project nevertheless writes every rule inline inside its `assert property (...)`, as in section 1, because a beginner can then see the clock, the reset and the rule in one place and the Verilator subset stays small. Recognize the declared form when you read other people's code.

### 3.4 Implication, and why the project writes `a |-> ##1 b`

`a |-> b` is the **overlapping implication**: if `a` is true at a tick, `b` must hold starting at that same tick. `a` is the **antecedent**, `b` the **consequent**. When `a` is false the attempt passes without checking anything; this is a **vacuous pass**, and section 6 explains why it is dangerous.

`a |=> b` is the **non-overlapping implication**: `b` must hold starting at the next tick. It means exactly the same as `a |-> ##1 b`.

This project never writes `|=>`. Three reasons. The two symbols differ by one character and are easy to confuse, which gives off-by-one-cycle bugs that are hard to see; Cummings' Guideline 10 recommends `|-> ##1` for this reason. Verilator fixed a bug in `|=>` only in 5.054, so an older installation would misjudge rules written with it. And one habit means every rule in the repository reads the same way: the delay is always visible as `##1`.

```systemverilog
// "SETUP lasts one cycle, then ACCESS": antecedent now, consequent one tick later
a_apb_setup_one_cycle: assert property (@(posedge PCLK) disable iff (!PRESETn)
  (PSEL && !PENABLE) |-> ##1 (PSEL && PENABLE))
```

### 3.5 Delays and windows: `##n` and `##[m:n]`

`##n` waits exactly `n` ticks: `##1` is the next tick, `##0` the same tick. `##[m:n]` is a **window**: the consequent may come anywhere between `m` and `n` ticks later, and the attempt fails only when the whole window has passed without it. Verilator supports `##n` and `##[m:n]` since 5.048, and `m` and `n` must be constants; a module parameter is a constant.

A **liveness** rule says that something good eventually happens, for example that `PREADY` eventually comes. SVA offers unbounded forms: `##[1:$]` means one or more ticks, `s_eventually b` means `b` must happen before the simulation ends. This project uses neither. A weak unbounded window such as `valid |-> ##[1:$] ready` can never fail during simulation: if `ready` never comes, the attempt is still pending when the run ends and the tool reports at most "not finished". A strong form such as `s_eventually` fails only at the end of the simulation, with no useful time stamp, and tool support for end-of-run reporting varies. A bounded window fails at a definite time with a clear message:

```systemverilog
// testbench rule: PREADY must arrive within MAX_WAIT cycles of PENABLE rising
a_apb_bounded_wait: assert property (@(posedge PCLK) disable iff (!PRESETn)
  $rose(PENABLE) |-> ##[0:MAX_WAIT] PREADY)
```

The bounds come from docs/architecture.md section 7.4: `apb_sva` has `MAX_WAIT = bridge_map_pkg::MAX_APB_WAIT_STATES + 1`, `axi4l_sva` has `MAX_RESP = MAX_APB_WAIT_STATES + 8`, `ahb_sva` has `MAX_WAIT_AHB = MAX_APB_WAIT_STATES + 8`. These are testbench rules, not protocol rules: the protocols allow unlimited wait states, but a completer in this testbench never inserts more than `MAX_APB_WAIT_STATES`, so a longer wait is a bug somewhere.

Verilator 5.052 added the `NEVERMATCH` warning for a sequence that can never match. If you see it, your window or your boolean is wrong, not the tool.

### 3.6 Sampled value functions

These functions compare the value sampled at this tick with the value sampled at the previous tick of the same clock.

| Function | True when |
|----------|-----------|
| `$rose(e)` | the least significant bit of `e` went from 0 to 1 |
| `$fell(e)` | it went from 1 to 0 |
| `$stable(e)` | the whole expression is unchanged |
| `$past(e)` | not a Boolean: returns the value of `e` at the previous tick |

`$rose` and `$fell` look at one bit only, so use them on single-bit signals such as `PSEL`, `PENABLE`, `HRESP` and `ARESETn`. `$stable` works on whole vectors and is how the stability rules are written:

```systemverilog
// address, direction, strobes and protection must not change during ACCESS
a_apb_stable_ctrl: assert property (@(posedge PCLK) disable iff (!PRESETn)
  (PSEL && PENABLE) |-> $stable(PADDR) && $stable(PWRITE) && $stable(PSTRB) && $stable(PPROT))
```

At an ACCESS tick, `$stable(PADDR)` compares the ACCESS value with the value of the tick before, which was the SETUP cycle or an earlier ACCESS cycle. That is precisely what IHI 0024E section 4.1 requires.

`$past(e)` has a trap at time zero. At the very first tick there is no previous value, so `$past` returns the default of the type: X in a four-state simulator, 0 in two-state Verilator. `$rose(sig)` is true at the first tick whenever `sig` is 1, and `$stable(sig)` is false there. In this project reset is asserted at time zero and every protocol rule has `disable iff`, so the first ticks are never judged. If you ever write a rule that looks back with `$past` and has no `disable iff`, structure it forward in time instead, as `A ##1 B`. Verilator's own tests cover `$past(e)` and `$past(e, 2)`; the form with a gating expression, `$past(e, 1, enable)`, is UNVERIFIED on Verilator and this project does not use it.

`$sampled(e)` returns the sampled value of `e`. It is only needed inside action blocks, where plain names show post-edge values, and section 4 uses it there.

### 3.7 Booleans inside properties

A property's Boolean parts are ordinary SystemVerilog expressions. Two habits avoid most mistakes.

Compare vectors explicitly. `PSEL |-> PSTRB` means "PSTRB is non-zero", because a multi-bit vector used as a Boolean is true when any bit is 1. The rule you mean is `PSEL && !PWRITE |-> PSTRB == 4'b0000`.

Put parentheses around each Boolean that stands next to a sequence operator. `&&` binds tighter than `##1`, so `PSEL && PENABLE && PREADY ##1 PSEL && !PENABLE` already means `(PSEL && PENABLE && PREADY) ##1 (PSEL && !PENABLE)`, but the parentheses make the two cycles visible at a glance. `|->` binds weaker than `##`, so `a |-> ##1 b` needs none.

**Exercise 3.** Write, on paper, a rule that says "one tick after `HRESP` is high with `HREADYOUT` low, `HRESP` is still high and `HREADYOUT` is high". Then compare with `a_ahb_error_two_cycles` in docs/architecture.md section 8.10.

---

## 4. Action blocks: reporting a failure through UVM

### 4.1 The project pattern

A checker is a module, not a UVM component, but the UVM library provides report functions at package scope exactly for module code: they delegate to the top-level reporter, `uvm_top`, and their errors are counted by the same report server as every `uvm_error` in a class. The project therefore writes, inside every checker module:

```systemverilog
module apb_sva ... ;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
```

and ends every assertion with this action block, from docs/architecture.md section 8.10:

```systemverilog
a_apb_setup_one_cycle: assert property (@(posedge PCLK) disable iff (!PRESETn)
  (PSEL && !PENABLE) |-> ##1 (PSEL && PENABLE))
  else `uvm_error("APB_SVA", $sformatf("%m a_apb_setup_one_cycle: PSEL=%0b PENABLE=%0b",
                                        $sampled(PSEL), $sampled(PENABLE)))
```

Piece by piece:

- `` `uvm_error(id, message) `` is the UVM macro. It expands to a `begin ... end` block that checks whether the message is enabled and then calls `uvm_report_error` with the file name and line number filled in. The expansion already contains its own statement, so do not type a semicolon after the closing parenthesis.
- The id is one of `APB_SVA`, `AXI4L_SVA`, `AHB_SVA` (section 3.3 of the specification). One id per checker, never per rule: the Python runner and the bug table (section 12 of the specification) identify a checker by its id.
- `%m` prints the hierarchical name of the scope the statement runs in, so the message says which instance of the checker fired. Follow it with the label, because the id alone does not say which rule failed.
- Every value is printed through `$sampled(...)`. Section 2 explained why: the action block runs after the nonblocking assignments of this edge landed, so a bare `PSEL` would show the value of the next cycle and the message would seem to contradict the failure. Verilator support for `$sampled` inside action blocks was not confirmed by the research, so it is UNVERIFIED until your first checker builds. If the build stops with an unsupported-construct error at a `$sampled` call, remove `$sampled` from the message text and read the printed values as post-edge values; the label still names the failing rule.

In the log such a failure looks like this, with the file and line of the assertion and the time of the failing tick:

```text
UVM_ERROR tb/sva/apb_sva.sv(41) @ 155: reporter [APB_SVA] tb_apb_unit.u_apb_sva a_apb_setup_one_cycle: PSEL=1 PENABLE=0
```

The reporter name is `reporter`, which is how `uvm_top` prints itself. The error raises the `UVM_ERROR` count in the end-of-test summary, the base test's `report_phase` sees the count and prints `=== TEST FAILED ===`, and the runner reads both.

### 4.2 Why `$error` is not used

Most SVA tutorials write `else $error("...")`. That counts the failure in the simulator, not in UVM. The UVM report server would still show `UVM_ERROR :    0`, the banner would say `=== TEST PASSED ===`, and only a reader of the whole log would notice the failure. The runner would also have no id to attribute the failure to a checker. One more reason, labeled UNVERIFIED by the research: whether a `$error` inside an action block counts toward Verilator's run-time error limit, and therefore ends the run before the UVM summary is printed, was not confirmed. The project avoids the question by never using `$error` in a checker.

### 4.3 What Verilator does when an assertion fails

The research read Verilator's assertion code, V3Assert.cpp, and found two different behaviors.

Without an action block, Verilator supplies its own: it prints a line of the form `[time] %Error: file.sv:line: Assertion failed in <hierarchy>: <message>` and calls `$stop`. The `--no-stop-fail` build option removes only that automatic `$stop`. The run-time option `+verilator+error+limit+<n>`, default 1, sets how many such non-fatal errors, including `$stop` calls, the simulation survives before it exits. With the defaults a run without action blocks ends at the first failure.

With an explicit `else` action block, Verilator runs only your block. There is no `%Error` line and no `$stop`.

Every assertion in this project has an action block, so neither `--no-stop-fail` nor `+verilator+error+limit` ever comes into play here. The failure count lives in the UVM report server instead, where the base test's `set_max_quit_count(10)` stops a runaway test after ten errors, and the UVM summary is printed in every case. If you ever see a `%Error ... Assertion failed` line in a log, you forgot an action block; the runner fails the run anyway, because it rejects any `%Error` line, but the UVM count would be wrong.

**Exercise 4.** Take the `$display` action block of the example in section 1 and rewrite it as the project pattern. Check your text against the first rule of the full `apb_sva` module in section 11.

---

## 5. cover property: proving that a rule was exercised

A `cover property` has the same shape as an assertion but no action block. It never fails. Each time the sequence completes, a counter for the label increments.

```systemverilog
c_apb_slverr: cover property (@(posedge PCLK) disable iff (!PRESETn)
  PSEL && PENABLE && PREADY && PSLVERR);

c_apb_back_to_back: cover property (@(posedge PCLK) disable iff (!PRESETn)
  (PSEL && PENABLE && PREADY) ##1 (PSEL && !PENABLE));
```

The first counts completed transfers with an error response. The second counts a transfer that completes and is followed, in the very next cycle, by the SETUP cycle of another one. Labels follow the scheme `c_<bus>_<event>` of section 3.3 of the specification, and section 8.10 lists the covers each checker must have.

Verilator reports these counts through its coverage database. The facts, verified against the Verilator manual:

- With `--coverage-user`, Verilator translates every `cover property` into a user coverage point. The Makefile adds the option when coverage is wanted. Without it the covers compile and are silent; nothing is recorded.
- At the end of a run the model writes `coverage.dat`, or the file named by `+verilator+coverage+file+<path>`. The directory must already exist. The run line of section 13 rule 9 puts each seed's file in its own directory, `sim/runs/<top>/<test>/seed_<N>/coverage.dat`, so files never collide.
- `verilator_coverage` reads one or more such files. `--write <file>` merges them into one file, `--report summary` prints a table by coverage type, and `--annotate <dir>` writes copies of the source files with the hit count next to each covered line. The default minimum count for a line to be flagged as covered is 10; pass `--annotate-min 1` so that a single hit counts.
- Verilator does not report how many times an assertion was attempted or passed. A `cover property` is therefore the only way, on Verilator, to prove that a rule was exercised. Section 6 builds on this.

To look at one run's covers by hand, from the repository root, after a run built with coverage:

```bash
verilator_coverage --report summary sim/runs/tb_apb_unit/apb_smoke_test/seed_1/coverage.dat
```

```bash
verilator_coverage --annotate-min 1 --annotate sim/cov_annotated sim/runs/tb_apb_unit/apb_smoke_test/seed_1/coverage.dat
```

Then open `sim/cov_annotated/apb_sva.sv` and find the `c_apb_*` lines: each shows its count. The project's `scripts/cov_report.py` does the merging and reporting for whole regressions; the cover properties appear in the same merged data as the covergroups, as docs/architecture.md section 11 says.

---

## 6. Vacuous passes, and why every important rule gets a cover and an injected bug

`a |-> b` passes whenever `a` is false. A rule whose antecedent never becomes true therefore passes at every tick of every test and proves nothing. This happens more often than a beginner expects: a misspelled signal in the antecedent, a condition that the design can never produce, a bind that silently attached nothing, or a test that never drives the situation. The log looks perfect in all four cases.

Two defenses, and the project uses both for every rule that matters.

**A cover on the event.** When `a_apb_access_holds_until_ready` has `c_apb_read_waited` next to it, a regression in which the cover count stays at zero tells you that no wait state was ever seen, so the rule was never tested. Section 8.10 of the specification pairs each checker's rules with covers for exactly this purpose: zero-wait writes, waited reads, error responses, back-to-back transfers, `PREADY` high during SETUP.

**An injected bug that the rule must catch.** A checker that has never been seen failing is untested code. Section 12 of the specification lists compile-time macros such as `BUG_APB_PENABLE_EARLY`, each wrapping one `` `ifdef BUG_x `` / `` `else `` / `` `endif `` in the RTL, with the id and label that must fire and the test that exposes it. The runner compiles with exactly one `+define+BUG_x`, requires the golden build to pass first, and passes a bug run only when the run fails and the expected id appears. A checker counts as trusted only after it has caught at least one injected bug, and the published bug matrix is the evidence.

For `apb_sva` the pairs are, from section 12: `BUG_APB_PENABLE_EARLY` for `a_apb_first_cycle_is_setup`, `BUG_APB_ADDR_CHANGES_IN_ACCESS` for `a_apb_stable_ctrl`, `BUG_APB_IGNORE_PREADY` for `a_apb_access_holds_until_ready`, `BUG_APB_PSTRB_ON_READ` for `a_apb_pstrb_zero_on_read`, `BUG_APB_UNALIGNED_PADDR` for `a_apb_addr_aligned`, `BUG_APB_PSEL_NOT_RESET` for `a_apb_idle_in_reset`. The roadmap tells you when to add each macro; this note only explains why the procedure exists.

Re-prove after every change to a checker or a bind file. The negative runs belong in the regression, not in a one-off experiment.

---

## 7. Reset-behavior rules, written without disable iff

Some protocol rules exist only during reset. AXI requires, in IHI 0022H.c section A3.1.2, that a Manager drives `ARVALID`, `AWVALID` and `WVALID` low and a Subordinate drives `RVALID` and `BVALID` low while `ARESETn` is low, and that a VALID may first go high at a rising clock edge after `ARESETn` is high. AHB requires, in IHI 0033A section 7.1.2, that a Manager keeps `HTRANS` at IDLE and a Subordinate keeps `HREADYOUT` high during reset. For APB the project's own reset policy applies: the requester's outputs are 0 in reset, and the drivers drive idle levels as soon as reset asserts, per docs/architecture.md sections 6.1 and 7.1.

A `disable iff (!PRESETn)` on such a rule would switch it off at the only time it has something to check. These rules are therefore the only assertions in the project without `disable iff`:

```systemverilog
// apb_sva: the Requester is idle while reset is held (project reset policy)
a_apb_idle_in_reset: assert property (@(posedge PCLK)
  !PRESETn |-> !PSEL && !PENABLE)
  else `uvm_error("APB_SVA", $sformatf("%m a_apb_idle_in_reset: PSEL=%0b PENABLE=%0b",
                                        $sampled(PSEL), $sampled(PENABLE)))

// ahb_sva: the Subordinate keeps HREADYOUT high in reset (IHI 0033A 7.1.2)
a_ahb_readyout_high_in_reset: assert property (@(posedge HCLK)
  !HRESETn |-> HREADYOUT)
  else `uvm_error("AHB_SVA", $sformatf("%m a_ahb_readyout_high_in_reset: HREADYOUT=%0b",
                                        $sampled(HREADYOUT)))

// ahb_sva: the Manager, that is the UVM agent, keeps HTRANS at IDLE in reset
a_ahb_htrans_idle_in_reset: assert property (@(posedge HCLK)
  !HRESETn |-> HTRANS == 2'b00)
  else `uvm_error("AHB_SVA", $sformatf("%m a_ahb_htrans_idle_in_reset: HTRANS=%0b",
                                        $sampled(HTRANS)))
```

Three things to know about them.

They judge from the first tick. In this project `rst_n` is 0 at time zero, so at the first rising edge the antecedent is already true and the consequent is checked against the reset values. The RTL's asynchronous reset holds `PSEL`, `PENABLE`, the VALIDs at 0 and `HREADYOUT` at 1, so the rules pass. A register that is not reset reads 0 in two-state Verilator, which is how `BUG_AHB_READYOUT_LOW_IN_RESET` and `BUG_APB_PSEL_NOT_RESET` are caught. Section 3.6 explained that `$past` and `$rose` have no previous value at the first tick; these rules use neither, so they need no guard. The research suggests starting such rules from the second consecutive reset cycle on four-state simulators to avoid start-up X noise; Verilator has no X, and the specification writes the direct form, so type the direct form.

They check the testbench too. In `tb_apb_unit` there is no RTL requester; the UVM requester driver drives `apb_if`, so `a_apb_idle_in_reset` checks your driver's reset handling of section 7.1. `a_ahb_htrans_idle_in_reset` checks the AHB agent. A checker does not care who drives a signal.

They matter most in `bridge_reset_test`, which asserts reset asynchronously in the middle of traffic. The AXI rule, `a_axi_valid_low_in_reset`, adds a second part for the release: `$rose(ARESETn) |-> !BVALID && !RVALID`, which says the bridge may not present a response in the first cycle after reset ends. Section 9 shows the two parts folded into one property.

---

## 8. Bookkeeping inside a checker: flags and counters in always_ff

Some rules talk about history that no single-cycle expression can see. "BVALID may be high only after both the AW and the W handshake happened" needs to remember two past events; "accepted address phases never run more than one ahead of completed data phases" needs two counts. A checker module is an ordinary module, so it may hold its own variables and update them in `always_ff` blocks; the assertions then read them like any other signal.

Rules for this bookkeeping:

- Clock it with the target's clock and reset it with the target's reset, in the same `always_ff @(posedge CLK or negedge RESETn)` shape as the RTL.
- Write the variables with nonblocking assignments only. A flag written with `<=` at edge N is sampled by the assertions from edge N plus 1 on, which is exactly the flip-flop timing of section 2.
- The checker never drives a target signal. Its ports are all inputs; it writes only its own variables.

The AXI flags of section 8.10, set on the address or data handshake and cleared on the response handshake:

```systemverilog
  // 1 from the AW, W or AR handshake until the matching B or R handshake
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

  a_axi_b_after_aw_w: assert property (@(posedge ACLK) disable iff (!ARESETn)
    BVALID |-> aw_done && w_done)
    else `uvm_error("AXI4L_SVA", $sformatf("%m a_axi_b_after_aw_w: aw_done=%0b w_done=%0b",
                                            $sampled(aw_done), $sampled(w_done)))
```

Walk through the timing once. The AW handshake is the edge at which `AWVALID` and `AWREADY` are both sampled high; `aw_done` becomes 1 just after that edge. The bridge of section 6.2 needs several cycles before it raises `BVALID`, so when the checker first samples `BVALID` high, both flags have been 1 for a while and the rule passes. At the B handshake edge the flags are still sampled as 1, and they clear just after. With `BUG_AXI_B_BEFORE_W`, the bridge starts the write when AW alone is captured, `BVALID` rises while `w_done` is still 0, and the rule fires.

The AHB bookkeeping of section 8.10, with the flag `accepted` for a pending data phase, `dphase_write` for its direction, and the two counters:

```systemverilog
  logic accepted;      // an address phase was accepted and its data phase is pending
  logic dphase_write;  // the pending data phase is a write
  int   acc_cnt;       // AHB address phases accepted since reset
  int   apb_cnt;       // APB transfers completed since reset, seen on the bridge's APB ports

  always_ff @(posedge HCLK or negedge HRESETn) begin
    if (!HRESETn) begin
      accepted     <= 1'b0;
      dphase_write <= 1'b0;
      acc_cnt      <= 0;
      apb_cnt      <= 0;
    end else begin
      if (HREADY) begin
        // an HREADY-high edge ends the pending data phase and, in the same edge,
        // accepts the next address phase if there is one
        if (HSEL && HTRANS[1]) begin
          accepted     <= 1'b1;
          dphase_write <= HWRITE;
          acc_cnt      <= acc_cnt + 1;
        end else begin
          accepted     <= 1'b0;
        end
      end
      if (PSEL && PENABLE && PREADY) apb_cnt <= apb_cnt + 1;   // one APB transfer finished
    end
  end

  a_ahb_hwdata_stable_when_wait: assert property (@(posedge HCLK) disable iff (!HRESETn)
    (!HREADY && dphase_write) |-> ##1 $stable(HWDATA))
    else `uvm_error("AHB_SVA", $sformatf("%m a_ahb_hwdata_stable_when_wait: HWDATA=%08h",
                                          $sampled(HWDATA)))

  a_ahb_pipelining_lockstep: assert property (@(posedge HCLK) disable iff (!HRESETn)
    (acc_cnt - apb_cnt) inside {0, 1})
    else `uvm_error("AHB_SVA", $sformatf("%m a_ahb_pipelining_lockstep: acc_cnt=%0d apb_cnt=%0d",
                                          $sampled(acc_cnt), $sampled(apb_cnt)))
```

Only `HTRANS[1]` is tested, because NONSEQ is `2'b10` and SEQ is `2'b11` while IDLE and BUSY have bit 1 clear, as IHI 0033A Table 3-1 defines them. `HREADY` is the bus-wide ready that every component sees; `HREADYOUT` is this Subordinate's own output, and the top wires one to the other. The acceptance bookkeeping keys on `HREADY`, because that is what defines the end of a data phase on the bus. The second counter deliberately counts completed APB transfers, which the checker sees because the bind connects the bridge's APB ports too: every accepted address phase must produce exactly one APB transfer, so the difference is 1 while a transfer is in flight and 0 otherwise. Counting AHB completions instead would make the difference equal to `accepted` by construction, and the rule could never fail; with APB completions it fails the moment the bridge issues a transfer that no accepted phase asked for, which is exactly what `BUG_AHB_NO_HREADY_QUAL` does.

One label, UNVERIFIED: the research did not compile a bound module that contains `always_ff` blocks and cover properties on Verilator 5.054, although each piece is supported on its own. If your first bind stops at an `always_ff`, rewrite that block as `always @(posedge ACLK or negedge ARESETn)`; if it stops at a cover property or at the bind itself, instantiate the checker directly in the top with explicit connections, as `tb_apb_unit` does in section 10, and report the exact message in the repository's CHANGELOG so the fallback is recorded.

---

## 9. The checker module skeleton

Every checker in `tb/sva/` has the same shape, in this order: the port list, the UVM import and include, the "alive" line, the bookkeeping, the protocol rules, the reset rules, the covers. The ports are named exactly like the signals of the module the checker is bound to, in Arm's UPPERCASE spelling, so that the bind can use `(.*)`. All ports are inputs. Widths are fixed at 32 bits of address and data, like everything in version 1; the only parameter is the liveness bound of section 7.4.

Here is `axi4l_sva` reduced to one rule of each kind. It compiles as it stands; the remaining rules of docs/architecture.md section 8.10 are added in the same shape when the roadmap says so.

```systemverilog
// tb/sva/axi4l_sva.sv : AXI4-Lite protocol checker for axi4l_to_apb_bridge (IHI 0022H.c B1)
module axi4l_sva #(
  parameter int MAX_RESP = bridge_map_pkg::MAX_APB_WAIT_STATES + 8   // section 7.4 bound
) (
  input logic        ACLK,
  input logic        ARESETn,
  // write address channel
  input logic [31:0] AWADDR,
  input logic [2:0]  AWPROT,
  input logic        AWVALID,
  input logic        AWREADY,
  // write data channel
  input logic [31:0] WDATA,
  input logic [3:0]  WSTRB,
  input logic        WVALID,
  input logic        WREADY,
  // write response channel
  input logic [1:0]  BRESP,
  input logic        BVALID,
  input logic        BREADY,
  // read address channel
  input logic [31:0] ARADDR,
  input logic [2:0]  ARPROT,
  input logic        ARVALID,
  input logic        ARREADY,
  // read data channel
  input logic [31:0] RDATA,
  input logic [1:0]  RRESP,
  input logic        RVALID,
  input logic        RREADY
);
  import uvm_pkg::*;
  `include "uvm_macros.svh"

  // proves in the log that the bind took effect
  initial $display("checker alive: %m");

  // 1. bookkeeping: the aw_done, w_done, ar_done block of section 8 goes here

  // 2. protocol rules, every one with disable iff
  // IHI 0022H.c A3.2.1: once VALID is high it stays high, with a stable payload, until the handshake
  a_axi_awvalid_stable: assert property (@(posedge ACLK) disable iff (!ARESETn)
    (AWVALID && !AWREADY) |-> ##1 (AWVALID && $stable(AWADDR) && $stable(AWPROT)))
    else `uvm_error("AXI4L_SVA", $sformatf("%m a_axi_awvalid_stable: AWVALID=%0b AWADDR=%08h",
                                            $sampled(AWVALID), $sampled(AWADDR)))
  // ... the other rules of section 8.10 follow the same shape

  // 3. reset rules, no disable iff. The table row has two parts; one label can hold only one
  //    property, so both are folded into one implication: during reset every VALID is low, and
  //    in the first cycle after reset the two Subordinate VALIDs are still low.
  a_axi_valid_low_in_reset: assert property (@(posedge ACLK)
    (!ARESETn || $rose(ARESETn)) |->
      !BVALID && !RVALID && (ARESETn || (!AWVALID && !WVALID && !ARVALID)))
    else `uvm_error("AXI4L_SVA", $sformatf("%m a_axi_valid_low_in_reset: AW=%0b W=%0b AR=%0b B=%0b R=%0b",
                                            $sampled(AWVALID), $sampled(WVALID), $sampled(ARVALID),
                                            $sampled(BVALID), $sampled(RVALID)))

  // 4. covers
  // a write response with SLVERR, accepted by the Manager
  c_axi_slverr_b: cover property (@(posedge ACLK) disable iff (!ARESETn)
    BVALID && BREADY && BRESP == 2'b10);

endmodule
```

Points worth a second look:

- `import uvm_pkg::*;` and the include sit inside the module, after the port list. The include file has its own guard, so including it in every checker is harmless.
- The parameter default reads `bridge_map_pkg::MAX_APB_WAIT_STATES`, so the package must be compiled before the checker. The file list order of section 13 rule 10 guarantees that.
- `RDATA`, `RRESP` and friends are ports even where this reduced version has no rule for them yet. With `(.*)` a port that exists in the target is simply connected, and the full module uses them.
- Nothing here is driven. A checker only reads.

---

## 10. Attaching a checker: bind, the bind modules, and the alive line

### 10.1 What bind does

`bind` instantiates one module inside another without editing the target's source file. The bound instance behaves exactly as if you had typed its instantiation at the end of the target module: it sees every signal of the target by name, it appears under the target in the hierarchy, and synthesis tools never see it because the bind lives in a testbench file.

```systemverilog
bind apb_requester apb_sva u_apb_sva (.*);
```

Read it as: inside every instance of module `apb_requester`, create an instance of `apb_sva` named `u_apb_sva`, and connect each of its ports to the signal of the same name in `apb_requester`. The names in the connection list are resolved in the target's scope, which is why the checker's ports carry the target's exact spelling. `(.*)` saves only the connection list; the port declarations in the checker are still required, and a port name that does not exist in the target is an elaboration error, which is a good thing, because it catches a typo before any test runs.

Verilator supports bind only to a module name, never to an instance path; the Verilator manual says so, and it is also Cummings' Guideline 4. Binding by module name means the checker lands in every instance of `apb_requester`, which is exactly what the project wants: the module is shared by both bridges and the APB checker follows it wherever it is instantiated.

### 10.2 The bind modules and the tops

The bind statements live in two small modules, one per bridge top, with the exact content of docs/architecture.md section 8.10:

```systemverilog
// tb/sva/tb_axi4l_bridge_binds.sv
module tb_axi4l_bridge_binds;
  bind apb_requester       apb_sva   u_apb_sva   (.*);
  bind axi4l_to_apb_bridge axi4l_sva u_axi4l_sva (.*);
endmodule
```

```systemverilog
// tb/sva/tb_ahb_bridge_binds.sv
module tb_ahb_bridge_binds;
  bind apb_requester     apb_sva u_apb_sva (.*);
  bind ahb_to_apb_bridge ahb_sva u_ahb_sva (.*);
endmodule
```

Each top instantiates its bind module once, with one line such as `tb_axi4l_bridge_binds u_binds ();`. Because the bind targets a module name, the statement could sit anywhere, but a bind module that is never instantiated contributes nothing, and a bind to a module that is never elaborated is ignored without a message. Verilator also wants a single top module, so the bind module is instantiated inside the top rather than elaborated as a second top. Bind statements written at file scope outside any module are UNVERIFIED on Verilator; the research recommends the module wrapper, and the specification uses it.

In the file list the SVA files come after the packages and the RTL, the bind module after the SVA files, and the top last; see section 13 rule 10 of the specification.

In the hierarchy the bound APB checker appears under the requester instance of the bridge, for example `tb_axi4l_bridge.<bridge instance>.u_apb_requester.u_apb_sva`, and the AXI checker under the bridge instance. The alive line prints the exact path.

### 10.3 Direct instantiation in tb_apb_unit

`tb_apb_unit` contains no `apb_requester`: the UVM requester driver drives `apb_if` and your `apb_mem_completer` answers. The checker is therefore instantiated in the top directly, with its ports connected to the interface signals. `(.*)` does not work here, because the signals live inside the interface instance, not in the top's own scope. Assuming the top names its APB interface instance `apb_vif`, as `tb_ahb_bridge` names its AHB one `ahb_vif` in docs/architecture.md section 9:

```systemverilog
  apb_sva u_apb_sva (
    .PCLK    (apb_vif.PCLK),
    .PRESETn (apb_vif.PRESETn),
    .PSEL    (apb_vif.PSEL),
    .PENABLE (apb_vif.PENABLE),
    .PWRITE  (apb_vif.PWRITE),
    .PADDR   (apb_vif.PADDR),
    .PWDATA  (apb_vif.PWDATA),
    .PSTRB   (apb_vif.PSTRB),
    .PPROT   (apb_vif.PPROT),
    .PRDATA  (apb_vif.PRDATA),
    .PREADY  (apb_vif.PREADY),
    .PSLVERR (apb_vif.PSLVERR)
  );
```

The roadmap gives the top's exact text. The same checker module serves both uses without any change, which is the point of making it a plain module with plain input ports. The research also notes a Verilator issue with virtual interfaces inside bound instances, one more reason to keep interface handles out of checkers.

### 10.4 The alive line

Every checker contains `initial $display("checker alive: %m");`. `%m` prints the hierarchical name of the instance, so the line proves that the bind happened and shows where the checker sits. After the first build of a bridge top, look at the start of the run output: expect one line per bound instance, two for `tb_axi4l_bridge`, two for `tb_ahb_bridge`, one for `tb_apb_unit`. Missing lines mean a bind module that was not instantiated or a target module name that does not match. The runner's logs sit under `sim/runs/<top>/<test>/seed_<N>/`; from the repository root:

```bash
grep "checker alive" sim/runs/tb_axi4l_bridge/bridge_smoke_test/seed_1/*.log
```

**Exercise 10.** Write down, before you build anything, the two paths you expect those lines to print for `tb_axi4l_bridge`, using the bridge instance name your top uses. Compare with the log after the build.

---

## 11. The complete apb_sva module

This is the one checker this note gives in full; the roadmap has you type it. Every label and rule is the one in docs/architecture.md section 8.10; the comments name the APB specification section each rule comes from, in IHI 0024E. Section 3.2 of that document is the source of the strobe rule: "For read transfers, the Requester must drive all bits of PSTRB LOW."

```systemverilog
// tb/sva/apb_sva.sv : APB4 protocol checker for apb_requester (Arm IHI 0024E).
// Bound into apb_requester by tb_axi4l_bridge_binds and tb_ahb_bridge_binds;
// instantiated directly in tb_apb_unit. All ports are inputs; it drives nothing.
module apb_sva #(
  parameter int MAX_WAIT = bridge_map_pkg::MAX_APB_WAIT_STATES + 1   // section 7.4 bound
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
  input logic [31:0] PRDATA,     // no rule needs it yet; kept so the port list matches the bus
  input logic        PREADY,
  input logic        PSLVERR
);
  import uvm_pkg::*;
  `include "uvm_macros.svh"

  // proves in the log that the bind, or the direct instance, exists
  initial $display("checker alive: %m");

  // ------------------------------------------------------------- protocol rules

  // 4.1: a transfer starts with a SETUP cycle, PSEL high and PENABLE low.
  // PSEL may stay high between back-to-back transfers, so this rule sees only the
  // first transfer of a run; the next two rules cover the rest.
  a_apb_first_cycle_is_setup: assert property (@(posedge PCLK) disable iff (!PRESETn)
    $rose(PSEL) |-> !PENABLE)
    else `uvm_error("APB_SVA", $sformatf("%m a_apb_first_cycle_is_setup: PENABLE=%0b",
                                          $sampled(PENABLE)))

  // 4.1: SETUP lasts exactly one cycle; the next edge moves to ACCESS.
  a_apb_setup_one_cycle: assert property (@(posedge PCLK) disable iff (!PRESETn)
    (PSEL && !PENABLE) |-> ##1 (PSEL && PENABLE))
    else `uvm_error("APB_SVA", $sformatf("%m a_apb_setup_one_cycle: PSEL=%0b PENABLE=%0b",
                                          $sampled(PSEL), $sampled(PENABLE)))

  // 4.1: while the Completer holds PREADY low the interface stays in ACCESS.
  a_apb_access_holds_until_ready: assert property (@(posedge PCLK) disable iff (!PRESETn)
    (PSEL && PENABLE && !PREADY) |-> ##1 (PSEL && PENABLE))
    else `uvm_error("APB_SVA", $sformatf("%m a_apb_access_holds_until_ready: PSEL=%0b PENABLE=%0b",
                                          $sampled(PSEL), $sampled(PENABLE)))

  // 3.1.1: PENABLE is deasserted at the end of the transfer.
  a_apb_penable_drops_after_ready: assert property (@(posedge PCLK) disable iff (!PRESETn)
    (PSEL && PENABLE && PREADY) |-> ##1 !PENABLE)
    else `uvm_error("APB_SVA", $sformatf("%m a_apb_penable_drops_after_ready: PENABLE=%0b",
                                          $sampled(PENABLE)))

  // PENABLE is only meaningful while a Completer is selected.
  a_apb_no_penable_without_psel: assert property (@(posedge PCLK) disable iff (!PRESETn)
    PENABLE |-> PSEL)
    else `uvm_error("APB_SVA", $sformatf("%m a_apb_no_penable_without_psel: PSEL=%0b",
                                          $sampled(PSEL)))

  // 4.1: address, direction, strobes and protection do not change between SETUP and
  // ACCESS, nor between ACCESS cycles.
  a_apb_stable_ctrl: assert property (@(posedge PCLK) disable iff (!PRESETn)
    (PSEL && PENABLE) |-> $stable(PADDR) && $stable(PWRITE) && $stable(PSTRB) && $stable(PPROT))
    else `uvm_error("APB_SVA", $sformatf("%m a_apb_stable_ctrl: PADDR=%08h PWRITE=%0b PSTRB=%b PPROT=%b",
                                          $sampled(PADDR), $sampled(PWRITE), $sampled(PSTRB), $sampled(PPROT)))

  // 4.1: write data is stable over the same span, on writes only.
  a_apb_stable_wdata: assert property (@(posedge PCLK) disable iff (!PRESETn)
    (PSEL && PENABLE && PWRITE) |-> $stable(PWDATA))
    else `uvm_error("APB_SVA", $sformatf("%m a_apb_stable_wdata: PWDATA=%08h",
                                          $sampled(PWDATA)))

  // 3.2: on reads the Requester drives every PSTRB bit low.
  a_apb_pstrb_zero_on_read: assert property (@(posedge PCLK) disable iff (!PRESETn)
    (PSEL && !PWRITE) |-> PSTRB == 4'b0000)
    else `uvm_error("APB_SVA", $sformatf("%m a_apb_pstrb_zero_on_read: PSTRB=%b",
                                          $sampled(PSTRB)))

  // project rule, docs/architecture.md 7.3: PADDR is always word aligned
  a_apb_addr_aligned: assert property (@(posedge PCLK) disable iff (!PRESETn)
    PSEL |-> PADDR[1:0] == 2'b00)
    else `uvm_error("APB_SVA", $sformatf("%m a_apb_addr_aligned: PADDR=%08h",
                                          $sampled(PADDR)))

  // testbench rule, docs/architecture.md 7.4: no completer holds PREADY low beyond MAX_WAIT
  a_apb_bounded_wait: assert property (@(posedge PCLK) disable iff (!PRESETn)
    $rose(PENABLE) |-> ##[0:MAX_WAIT] PREADY)
    else `uvm_error("APB_SVA", $sformatf("%m a_apb_bounded_wait: no PREADY within %0d cycles",
                                          MAX_WAIT))

  // ---------------------------------------------------- reset rule, no disable iff

  // project reset policy, docs/architecture.md 6.1 and 7.1: idle while reset is held
  a_apb_idle_in_reset: assert property (@(posedge PCLK)
    !PRESETn |-> !PSEL && !PENABLE)
    else `uvm_error("APB_SVA", $sformatf("%m a_apb_idle_in_reset: PSEL=%0b PENABLE=%0b",
                                          $sampled(PSEL), $sampled(PENABLE)))

  // --------------------------------------------------------------------- covers

  // a write that completes in its first ACCESS cycle
  c_apb_write_zero_wait: cover property (@(posedge PCLK) disable iff (!PRESETn)
    (PSEL && !PENABLE && PWRITE) ##1 (PSEL && PENABLE && PREADY));

  // a read with at least one wait state
  c_apb_read_waited: cover property (@(posedge PCLK) disable iff (!PRESETn)
    PSEL && PENABLE && !PWRITE && !PREADY);

  // a transfer that completes with an error response
  c_apb_slverr: cover property (@(posedge PCLK) disable iff (!PRESETn)
    PSEL && PENABLE && PREADY && PSLVERR);

  // a completion followed in the next cycle by the SETUP cycle of another transfer
  c_apb_back_to_back: cover property (@(posedge PCLK) disable iff (!PRESETn)
    (PSEL && PENABLE && PREADY) ##1 (PSEL && !PENABLE));

  // 3.1.2 allows any PREADY value while PENABLE is low; prove the testbench exercised it
  c_apb_pready_high_in_setup: cover property (@(posedge PCLK) disable iff (!PRESETn)
    PSEL && !PENABLE && PREADY);

endmodule
```

Notes for the reader who types it:

- There is no `PREADY` rule outside ACCESS and no `PSLVERR` rule at all. IHI 0024E section 3.1.2 says `PREADY` can take any value when `PENABLE` is low, and section 3.4 says `PSLVERR` is only valid in the last cycle of a transfer and is merely recommended to be low otherwise. A checker that fails on either would flag legal traffic, and `bridge_wait_test` with `pready_idle_random = 1` produces exactly that traffic on purpose.
- There is no X check. Tutorials add a rule that `PSLVERR` is a known 0 or 1 at completion; Verilator is two-state and such a rule can never fire, so section 13 rule 2 of the specification forbids it.
- The first rule fires for `BUG_APB_PENABLE_EARLY`, the stability rule for `BUG_APB_ADDR_CHANGES_IN_ACCESS`, and so on down the table in section 12 of the specification. Each pair is how the checker earns trust.
- The message formats are `%0b` for single bits, `%08h` for 32-bit values and `%b` for the 4-bit strobe and the 3-bit protection. The label is spelled out in every message, because the id `APB_SVA` only names the checker.

---

## 12. Unit-testing a checker on its own

A checker is code, and code has typos. The fastest way to find them is a tiny testbench that drives the checker's inputs directly, with no DUT and no UVM test, and walks through one legal and one illegal transaction. The error count must be 0 after the legal one and exactly 1 after the illegal one. Put it in `sandbox/`, the folder for learning exercises.

```systemverilog
// sandbox/apb_sva_tb.sv : drives apb_sva directly; one legal and one illegal transfer
module apb_sva_tb;
  import uvm_pkg::*;

  logic        PCLK = 1'b0;
  logic        PRESETn = 1'b0;
  logic        PSEL = 1'b0, PENABLE = 1'b0, PWRITE = 1'b0, PREADY = 1'b0, PSLVERR = 1'b0;
  logic [31:0] PADDR = '0, PWDATA = '0, PRDATA = '0;
  logic [3:0]  PSTRB = '0;
  logic [2:0]  PPROT = '0;

  always #5ns PCLK = ~PCLK;

  apb_sva u_apb_sva (.*);   // every checker port has a signal of the same name above

  uvm_report_server svr;
  int errs;

  initial begin
    svr = uvm_report_server::get_server();
    repeat (3) @(posedge PCLK);
    PRESETn <= 1'b1;
    repeat (2) @(posedge PCLK);

    // legal write: one SETUP cycle, then ACCESS with PREADY high
    @(posedge PCLK);
    PSEL <= 1'b1; PENABLE <= 1'b0; PWRITE <= 1'b1;
    PADDR <= 32'h4000_0400; PWDATA <= 32'h1234_5678; PSTRB <= 4'b1111;
    @(posedge PCLK);
    PENABLE <= 1'b1; PREADY <= 1'b1;
    @(posedge PCLK);
    PSEL <= 1'b0; PENABLE <= 1'b0; PREADY <= 1'b0;
    repeat (3) @(posedge PCLK);
    errs = svr.get_severity_count(UVM_ERROR);
    $display("after legal transfer: %0d errors (expect 0)", errs);

    // illegal write: PENABLE already high in the first cycle; address and data unchanged
    @(posedge PCLK);
    PSEL <= 1'b1; PENABLE <= 1'b1; PREADY <= 1'b1;
    @(posedge PCLK);
    PSEL <= 1'b0; PENABLE <= 1'b0; PREADY <= 1'b0;
    repeat (3) @(posedge PCLK);
    errs = svr.get_severity_count(UVM_ERROR);
    $display("after illegal transfer: %0d errors (expect 1)", errs);

    if (errs == 1) $display("=== TEST PASSED ===");
    else           $display("=== TEST FAILED ===");
    $finish;
  end
endmodule
```

Why the illegal transfer keeps the address and data of the legal one: `a_apb_stable_ctrl` compares the ACCESS cycle with the cycle before it, and a changed `PADDR` would add a second error. Keeping them unchanged isolates the one rule under test, `a_apb_first_cycle_is_setup`. Changing one thing at a time is the whole method of a negative test.

Why there is no `run_test()`: the package-scope report functions work without UVM phasing. `uvm_report_server::get_server()` returns the same server that counts every `uvm_error`, so the testbench can read the count itself.

The checker uses the `uvm_error` macro, so the UVM package must be compiled with it. The project's Makefile owns the build line of docs/architecture.md section 13 rule 8, and project tops are always built through it; for this sandbox experiment, type the same line once with the top and the file list replaced and the trace options dropped. `UVM_HOME` is the uvm-core checkout fetched by `scripts/get_uvm.sh`, at `uvm/uvm-core`. From the repository root:

```bash
export UVM_HOME=$PWD/uvm/uvm-core
```

```bash
mkdir -p sim/build/apb_sva_tb
```

```bash
verilator --binary -j 0 --timescale 1ns/1ps -Wno-fatal +define+UVM_NO_DPI +incdir+$UVM_HOME/src verilator/uvm_waivers.vlt $UVM_HOME/src/uvm_pkg.sv tb/common/bridge_map_pkg.sv tb/sva/apb_sva.sv sandbox/apb_sva_tb.sv --top-module apb_sva_tb --Mdir sim/build/apb_sva_tb
```

```bash
sim/build/apb_sva_tb/Vapb_sva_tb
```

The build takes as long as any UVM build, because the library is compiled too. Expected output, in this order: the line `checker alive: apb_sva_tb.u_apb_sva`; `after legal transfer: 0 errors (expect 0)`; one `UVM_ERROR` line with `[APB_SVA]` and `a_apb_first_cycle_is_setup` in it; `after illegal transfer: 1 errors (expect 1)`; `=== TEST PASSED ===`. No `%Error` line appears, because the assertion has an action block.

Two variations are worth the five minutes. Change the illegal transfer so that `PENABLE` stays high after `PREADY`, and predict which label fires before you run. Then change `4'b1111` to a read with a non-zero strobe, `PWRITE <= 1'b0` with `PSTRB <= 4'b0001`, and check that `a_apb_pstrb_zero_on_read` is the rule that answers.

---

## 13. Pitfalls

1. **No `disable iff` on a protocol rule.** It fires during reset, while nothing on the bus means anything yet. Every protocol rule carries `disable iff (!<RESETn>)`.
2. **`disable iff` on a reset-behavior rule.** It silently disables the only thing the rule checks. The reset rules of section 7 have none.
3. **Blocking assignments in a driver at the clock edge.** The checker sampled the old value, the DUT may see the new one, and the two disagree. Drive with `<=` after `@(posedge CLK)`, as SV note 4.2 says.
4. **`$past`, `$rose` or `$stable` at the first tick.** There is no previous value, so the result is the type's default. Reset at time zero plus `disable iff` hides it; a rule without `disable iff` must not look back.
5. **A vacuous rule.** `a |-> b` with an antecedent that never happens passes forever. Pair the rule with a cover and with an injected bug, as section 6 describes.
6. **Forgetting the clock or writing `@(PCLK)`.** The second samples on both edges. Type `@(posedge PCLK)` in every property.
7. **A bind that attached nothing.** Wrong target module name, a bind module never instantiated, or a port name that does not exist in the target. Count the `checker alive` lines after every build.
8. **`|=>` instead of `|-> ##1`.** Same meaning, one character apart, and a Verilator bug fixed only in 5.054. The project writes `|-> ##1` everywhere.
9. **A vector used as a Boolean.** `PSEL |-> PSTRB` means "PSTRB is not zero". Compare explicitly: `PSTRB == 4'b0000`.
10. **Unbounded liveness.** `##[1:$]` never fails in simulation and `s_eventually` fails only at the end of the run. Use `##[m:n]` with the section 7.4 parameters.
11. **`$error` in an action block.** UVM does not count it, so the banner says passed while the log shows failures. Call the `uvm_error` macro with the checker's id.
12. **A semicolon after the macro.** The macro already expands to a complete `begin ... end` block. Whether every tool accepts a stray `;` after it is UNVERIFIED; do not type one.
13. **Printing current values in the action block.** They are post-edge values and seem to contradict the failure. Print `$sampled(x)`.
14. **Duplicate or drifting labels.** Labels must be unique within a module, and the runner greps for the ids and labels of section 3.3 of the specification. Use `a_<bus>_<rule>` and `c_<bus>_<event>` exactly.
15. **Checking `PREADY` outside ACCESS, or `PSLVERR` outside the last cycle.** Both are legal values per IHI 0024E sections 3.1.2 and 3.4, and `bridge_wait_test` generates them on purpose.
16. **Forgetting the AHB ERROR exception.** During a waited transfer with an ERROR response the Manager may change the address while `HREADY` is low, per IHI 0033A section 3.6.2. That is why `a_ahb_addr_stable_when_wait` has `!HRESP` in its antecedent.
17. **X checks.** `$isunknown` always returns 0 in two-state Verilator, so such a rule passes vacuously. The specification forbids them; do not copy them from tutorials.
18. **No `--coverage-user`.** The covers compile and count nothing; the coverage file has no cover-property records and the coverage step shows nothing. The Makefile adds the option when coverage is wanted.
19. **A coverage file in a directory that does not exist.** The model cannot write `+verilator+coverage+file+<dir>/coverage.dat` into a missing directory. The runner creates the run directory first; do the same by hand.
20. **An old Verilator.** An "unsupported" error on an SVA operator usually means a version before 5.054. Print the version and expect `Verilator 5.054 2026-11-01`:

    ```bash
    verilator --version
    ```

21. **Assertions written inside the RTL.** Every checker edit then touches a design file, and lint or synthesis scripts break. Keep every rule in `tb/sva/` and attach it with `bind`.

---

## 14. Checklist before the SVA phase

You should be able to, without looking anything up:

- [ ] say in which region a concurrent assertion samples, and why a driver's `<=` at the edge is therefore race-free;
- [ ] write a rule with a clock, `disable iff`, an antecedent, `|-> ##1` and a consequent, and say when it passes vacuously;
- [ ] write a bounded window with a parameter and explain why `##[1:$]` is useless in simulation;
- [ ] use `$rose`, `$stable` and `$sampled` correctly, and name the time-zero trap of `$past`;
- [ ] write the project's action block from memory: the `uvm_error` macro, the checker's id, `%m`, the label, `$sampled` values, no trailing semicolon;
- [ ] write a `cover property`, and say what `--coverage-user` does with it;
- [ ] write a reset-behavior rule without `disable iff` and explain why it must not have one;
- [ ] write a bind statement by module name with `(.*)`, say where the bind module is instantiated, and say how the alive line proves it worked;
- [ ] drive a checker from a sandbox testbench and make exactly one rule fire on purpose.

If any box is unchecked, redo the section that covers it, then come back to the `apb_sva` module and read it once more from top to bottom.
