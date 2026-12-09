# Phase 6: Stress and mid-traffic reset

Result when done: `docs/reset_policy.md` written from the spec; every component's reset handling audited line by line against the spec section 7.1; `bridge_reset_test`, which asserts reset asynchronously three times while random traffic is running on both regions, resets the register model inside each reset window and continues the traffic afterwards, passing on both tops with several seeds; the register layer, the scoreboard and the four reset assertions each seen failing on a deliberate one-line mistake; `bridge_stress_test` with everything random at once (wait states 0 to 16, random idle `PREADY`, ten percent `PSLVERR`, all regions, back-to-back traffic, the pipelined AHB driver, a thousand items); the wait, error, back-to-back, reset and stress tests passing on both tops with five seeds each; tag `v0.5.0`.

Estimate: one to two weeks.

Naming reminder: the spec (`docs/architecture.md`) section 3 fixes every name below. No file under `tb/apb/`, `tb/axi4l/`, `tb/ahb/`, `tb/env/` or `rtl/` changes permanently in this phase; step 6.4 edits some of them for a few minutes and `git checkout --` puts them back. The permanent additions are `docs/reset_policy.md`, `tb/tests/bridge_reset_test.sv`, `tb/tests/bridge_stress_test.sv`, two uncommented lines in `tb/tests/bridge_test_pkg.sv` and the changelog. The file lists do not change, because the test package includes the new files.

Two facts you will use in every step. Reset **assertion** is asynchronous: `rst_n` falls at a random point inside a clock cycle, and the RTL and the drivers react at that moment. Reset **release** is synchronous: `rst_n` rises with a nonblocking assignment made in the time step of a rising edge, so the first edge that samples it high is the next one, and nothing may start a transfer before the edge after that.

---

### Step 6.1: Branch, reset policy document, read

**Goal:** start the phase branch; have the reset rules of all three protocols and the project's reset policy in one document and in your head.

**Read:** spec section 7.1 (the interface, the table and the paragraph after it) and section 0 (the Reset row); UVM note, the section on reset in the middle of traffic; SVA note, the section on reset-behavior rules written without `disable iff`; AXI note, the section on reset; AHB note, the section on reset.

**Do:**

1. ```bash
   git switch main
   ```
   ```bash
   git pull
   ```
   ```bash
   git switch -c feat/phase6-stress-reset
   ```
2. Create `docs/reset_policy.md`. The table is the spec's table, copied; the three numbered rules are the sentences the brief of this phase asks for, written for a reader who has not read the spec:
   ```markdown
   # Reset policy

   One active-low reset, `rst_n` in `clk_rst_if`, is `PRESETn`, `ARESETn` and `HRESETn` at the same time. It resets both sides of a bridge and every testbench component. The rules below are `docs/architecture.md` section 7.1; this page repeats them for readers of the repository.

   ## How reset is driven

   `tb/common/clk_rst_if.sv` owns the clock (10 ns period) and the reset. `rst_n` is 0 at time zero. `apply_reset(cycles)` waits a random 1 to 9 ns, pulls `rst_n` low, holds it for `cycles` rising edges and releases it with a nonblocking assignment at the last of those edges. `wait_cycles(n)` waits `n` rising edges. `bridge_base_test` calls `apply_reset(5)` and then `wait_cycles(1)` at the start of `run_phase`, so traffic begins one edge after the release; `bridge_reset_test` calls `apply_reset` again, three times, while traffic is running.

   ## Three rules

   1. **Assertion is asynchronous.** `rst_n` may fall at any point inside a clock cycle. Every RTL register is written as `always_ff @(posedge CLK or negedge RESETn)` and takes its reset value at that moment, not at the next edge; the drivers watch `@(negedge rst_n)` and drive their idle levels in the same time step. This matches the AXI rule that `ARESETn` can be asserted asynchronously (IHI 0022H.c A3.1.2) and the AHB rule that `HRESETn` can be asserted asynchronously (IHI 0033C 7.1.2).
   2. **Release is synchronous.** `rst_n` rises through a nonblocking assignment made in the time step of a rising edge, so the first edge that samples it high is the following one. Through that edge every VALID, `PSEL` and `PENABLE` is still low and `HREADYOUT` is still high. A driver may raise a VALID or present an address phase one edge later at the earliest, which is what the drivers' `wait_for_reset_release` (wait for `rst_n`, then one more edge) enforces after a mid-traffic reset. At the start of a test the base test's `clk_rst_vif.wait_cycles(1)` after `apply_reset` (`bridge_base_test`) provides that extra edge, because an item that arrives in the time step of the release already sees the reset released and the driver's own wait is skipped.
   3. **Memory is cleared.** `bridge_apb_model.reset()` empties the byte memory and reloads the seven register reset values of section 5; `clear_mem_on_reset` is always 1 in this project. The scoreboard clears `ref_mem` in the same time step, and the test resets the register model while `rst_n` is low, so the three places that hold expected data agree after every reset. A real SRAM would keep its contents through a reset; this project clears, because a write whose APB transfer completed but whose upstream response was cut off by the reset exists in the completer memory and not in `ref_mem`, and clearing both is the only rule that needs no second bookkeeping.

   ## What every component does

   | Component | During reset | After release |
   |-----------|--------------|---------------|
   | RTL | all state registers to their reset values (`IDLE`, flags 0, VALIDs 0, `HREADYOUT = 1`) | normal |
   | `apb_requester_driver`, `axi4l_manager_driver`, `ahb_manager_driver` | drive idle levels immediately (fork/join_any on `negedge rst_n`), finish the in-flight item with `aborted = 1` and `item_done` | wait for `rst_n` high and a clock edge before driving the next item |
   | `apb_completer_driver` | drive `PREADY = 0`, `PSLVERR = 0`, `PRDATA = 0`; drop the in-flight transfer; call `model.reset()` | normal |
   | monitors | drop the partial transaction, publish nothing | normal |
   | `bridge_scoreboard` | clear `apb_q`, clear `ref_mem` | normal |
   | `bridge_reg_block` | the test calls `regmodel.reset()` while reset is asserted | normal |
   | coverage | nothing sampled | normal |

   ## What is not checked

   A transaction cut by a reset is never checked. The monitors publish nothing for it, the drivers return it to the sequence with `aborted = 1`, the scoreboard discards the APB transfers that were waiting for a partner, and the register layer never sees it. The reset rules of the checkers (`a_apb_idle_in_reset`, `a_axi_valid_low_in_reset`, `a_ahb_readyout_high_in_reset`, `a_ahb_htrans_idle_in_reset`) run without `disable iff` and are the only checks active while `rst_n` is low.

   ## What the project does not do

   No sequencer's `stop_sequences()` is ever called and no phase is ever jumped. The driver that holds the interrupted item completes its own handshake with `item_done`, so the sequence is never left waiting in `finish_item`, and everything runs in `run_phase`.
   ```
3. Read `tb/common/clk_rst_if.sv` (you typed it in step 2.2) next to rule 1 and rule 2 of the document, and answer in writing: which statement of `apply_reset` is the asynchronous assertion, which one is the synchronous release, and why does `apply_reset` return while `rst_n` still reads 0?

**Check:** `git branch --show-current` prints `feat/phase6-stress-reset`; `docs/reset_policy.md` exists with the table and the three rules; your answers say: `#($urandom_range(1, 9) * 1ns); rst_n = 1'b0;` is the assertion (a blocking assignment at a random point of the cycle); `rst_n <= 1'b1;` after `repeat (cycles) @(posedge clk);` is the release (a nonblocking assignment in the time step of an edge); the task returns right after scheduling that assignment, and the value changes later in the same time step, so code that runs right after `apply_reset` still sees reset asserted (Phase 4 relied on this for `env.regmodel.reset()`).

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add docs/reset_policy.md"
```

**Report:** your three answers.

- [ ] 6.1 done

---

### Step 6.2: Audit the reset handling already in the code

**Goal:** every row of the spec's reset table is matched with the exact lines that implement it, in every component you typed in Phases 2 to 5, before any reset test runs. You will find that the components are complete and that one row is not a component's job at all.

**Read:** spec section 7.1 (the table) and the component paragraphs of 8.2, 8.4, 8.5 and 8.6 (rule 5); UVM note, the sections on the requester driver, the completer driver and reset in the middle of traffic; the files named below, open in the editor.

**Do:**

1. Work through the table below row by row. For every row open the file, find the quoted lines, and tick the row on paper. The lines are quoted from the Phase 2, 3 and 5 files exactly as you typed them.

   **`tb/apb/apb_requester_driver.sv` (step 2.6), row "drivers"**

   | Rule | Lines that implement it |
   |------|-------------------------|
   | drive idle levels immediately on `negedge rst_n` | in `run_phase`: the fork's second branch `@(negedge vif.PRESETn);        // reset in the middle of a transfer` followed by `req.aborted = 1'b1;`, then `join_any`, `disable fork;` and `if (req.aborted) drive_idle();`. `drive_idle()` sets `PSEL`, `PENABLE`, `PWRITE`, `PADDR`, `PWDATA`, `PSTRB`, `PPROT` to 0 with `<=` in the same time step as the falling edge |
   | finish the in-flight item with `aborted = 1` and `item_done` | `req.aborted = 1'b1;` in the reset branch, `seq_item_port.item_done();` after the `APB_DRV` info line, reached whether the item completed or was aborted |
   | wait for `rst_n` high and a clock edge before the next item | `wait_for_reset_release();` right after `seq_item_port.get_next_item(req);`, whose body is `if (!vif.PRESETn) begin drive_idle(); wait (vif.PRESETn); @(posedge vif.PCLK); end` |

   **`tb/apb/apb_completer_driver.sv` (step 2.11), row "`apb_completer_driver`"**

   | Rule | Lines that implement it |
   |------|-------------------------|
   | drive `PREADY = 0`, `PSLVERR = 0`, `PRDATA = 0` | the top of the `forever` loop: `if (!vif.PRESETn) begin drive_idle(); if (cfg.clear_mem_on_reset) model.reset(); wait (vif.PRESETn); end`; `drive_idle()` is `vif.PREADY <= 1'b0; vif.PRDATA <= '0; vif.PSLVERR <= 1'b0;` |
   | drop the in-flight transfer | `fork serve_one(); @(negedge vif.PRESETn); join_any disable fork;`: the falling edge ends the fork, `disable fork` kills `serve_one` wherever it was, and the loop comes back to the `if (!vif.PRESETn)` line in the same time step |
   | call `model.reset()` | `if (cfg.clear_mem_on_reset) model.reset();` on the same line as above. Note that this is also how the seven registers get their reset values at time zero: `rst_n` is 0 when `run_phase` starts, so the first pass through the loop calls `model.reset()` before any traffic |

   **`tb/apb/apb_monitor.sv` (step 2.6), row "monitors"**

   | Rule | Lines that implement it |
   |------|-------------------------|
   | drop the partial transaction, publish nothing | in `run_phase`: `if (!vif.PRESETn) begin idle = 0; continue; end` at every edge; in `collect_access`: `if (!vif.PRESETn) return;                    // partial transfer: publish nothing`, checked before `PSEL`, `PENABLE` and `PREADY` are looked at, so an aborted ACCESS phase never produces the `APB_MON` warning either |

   **`tb/axi4l/axi4l_manager_driver.sv` (step 3.4), row "drivers"**

   | Rule | Lines that implement it |
   |------|-------------------------|
   | drive idle levels immediately | the fork's second branch `@(negedge vif.ARESETn);        // reset in the middle of a transaction` and `req.aborted = 1'b1;`, then `disable fork;                      // kills drive_item and its AW and W threads` and `if (req.aborted) drive_idle();`. `drive_idle()` drops all three VALIDs and both READYs with `<=` |
   | finish the in-flight item | `seq_item_port.item_done();         // the response fields are already in req (Phase 4 relies on this)` |
   | wait for `rst_n` high and a clock edge | `wait_for_reset_release();` after `get_next_item`, body `if (!vif.ARESETn) begin drive_idle(); wait (vif.ARESETn); @(posedge vif.ACLK); end`. The comment above it says why the extra edge exists: a Manager may raise a VALID at the earliest one edge after `ARESETn` is sampled high |

   **`tb/axi4l/axi4l_monitor.sv` (step 3.5), row "monitors"**

   | Rule | Lines that implement it |
   |------|-------------------------|
   | drop the partial transaction | `if (!vif.ARESETn) begin clear_partial();                     // a transaction cut by reset is never published` and `continue; end`; `clear_partial()` forgets a pending AW or W without a partner and the back-pressure counters |

   **`tb/ahb/ahb_manager_driver.sv` (steps 5.4 and 5.10), row "drivers"**

   | Rule | Lines that implement it |
   |------|-------------------------|
   | non-pipelined mode, all three rules | `run_serial` has the same shape as the APB requester driver: `@(negedge vif.HRESETn);        // reset in the middle of a transfer`, `req.aborted = 1'b1;`, `disable fork;`, `if (req.aborted) drive_idle();`, `seq_item_port.item_done();`, and `wait_for_reset_release();` after `get_next_item`. `drive_idle()` sets `HTRANS <= 2'b00` (IDLE) and valid levels on every other address-phase signal, which is what IHI 0033C 7.1.2 demands of a Manager in reset |
   | pipelined mode, idle levels and the two items in flight | in `run_pipelined`: `fork fetch_stage(); clock_stage(); @(negedge vif.HRESETn); join_any`, `disable fork;`, `drive_idle();`, then `if (dp != null) begin dp.aborted = 1'b1; dp = null; end` (its `item_done` was already called at the accepting edge) and `if (fetched != null) begin fetched.aborted = 1'b1; seq_item_port.item_done(); fetched = null; ap = null; end` (the handshake that was still open is completed) |
   | wait for `rst_n` high and a clock edge | `wait_for_reset_release();` is the first line of the `forever` loop of `run_pipelined`, so after a reset the stages restart only one edge after release |

   **`tb/ahb/ahb_monitor.sv` (step 5.5), row "monitors"**

   | Rule | Lines that implement it |
   |------|-------------------------|
   | drop the partial transaction | `if (!vif.HRESETn) begin                  // a transfer cut by reset is never published` followed by `in_data_phase = 1'b0; first_data_edge = 1'b0; gap = 0; continue; end`: the data phase in flight is forgotten and the pipelined address phase with it |

   **`tb/env/bridge_scoreboard.sv` (step 3.9), row "`bridge_scoreboard`"**

   | Rule | Lines that implement it |
   |------|-------------------------|
   | clear `apb_q`, clear `ref_mem` | the whole `run_phase`: `forever begin wait (!clk_rst_vif.rst_n); apb_q.delete(); ref_mem.delete();` then the `SB_RESET` info line `"reset seen: APB queue and reference memory cleared"` and `wait (clk_rst_vif.rst_n); end`. The `wait` wakes in the time step of the falling edge, the same one in which the completer driver calls `model.reset()` |

   **`rtl/`, row "RTL"**

   | Module | Lines that implement it |
   |--------|-------------------------|
   | `apb_requester` (step 3.7) | reset branch `state   <= IDLE;` and `rsp_valid  <= 1'b0;`; the outputs are decoded from `state`: `PSEL    = (state != IDLE);` and `PENABLE = (state == ACCESS);`, so both are 0 while `state` is `IDLE` |
   | `axi4l_to_apb_bridge` (step 3.8) | reset branch `state     <= IDLE;`, `aw_cap    <= 1'b0;`, `w_cap     <= 1'b0;`, `ar_cap    <= 1'b0;`; `assign BVALID = (state == W_RESP);` and `assign RVALID = (state == R_DATA);` are therefore 0 in reset, and the READYs are 1 (a READY has no reset rule in A3.1.2) |
   | `ahb_to_apb_bridge` (step 5.7) | reset branch `state   <= IDLE;`; `assign HREADYOUT = free;` with `assign free   = (state == IDLE) || (state == DONE) || (state == ERR2);` is 1, `assign HRESP     = (state == ERR1) || (state == ERR2);` is 0 |

   **Row "`bridge_reg_block`"**: `tb/tests/bridge_base_test.sv` (step 4.4) has `env.regmodel.reset();          // every mirror and desired value to the reset column of spec section 5` right after `clk_rst_vif.apply_reset(5);`. That covers the reset at the start of every test. A reset in the middle of traffic is applied by a test, so the same test must reset the mirror again inside that reset window. No component can do it: only the test knows when it pulls `rst_n`. Step 6.3 writes that code.

   **Row "coverage"**: `apb_coverage::write`, `axi4l_coverage::write` and `ahb_coverage::write` are called only through the monitors' `ap.write(tr)`, which happens only at a completion. A reset produces no completion, so nothing is sampled. No code is needed.

2. Prove the lines are there with grep. Each command must print the lines named in its comment:
   ```bash
   grep -n "negedge vif.PRESETn\|wait (vif.PRESETn)\|if (req.aborted) drive_idle\|model.reset()" tb/apb/apb_requester_driver.sv tb/apb/apb_completer_driver.sv
   ```
   Six lines: the two `negedge` watchers, the two `wait (vif.PRESETn)` lines, the `if (req.aborted) drive_idle();` of the requester and the `model.reset()` of the completer.
   ```bash
   grep -n "PRESETn\|ARESETn\|HRESETn" tb/apb/apb_monitor.sv tb/axi4l/axi4l_monitor.sv tb/ahb/ahb_monitor.sv
   ```
   One `if (!vif.PRESETn)` in the monitor's `run_phase` and one in `collect_access`; one `if (!vif.ARESETn)`; one `if (!vif.HRESETn)`.
   ```bash
   grep -n "negedge vif.ARESETn\|negedge vif.HRESETn\|wait (vif.ARESETn)\|wait (vif.HRESETn)\|aborted = 1'b1\|item_done" tb/axi4l/axi4l_manager_driver.sv tb/ahb/ahb_manager_driver.sv
   ```
   The AXI driver: one watcher, one wait, one `aborted = 1'b1`, one `item_done`. The AHB driver: two watchers (serial and pipelined), one wait, three `aborted = 1'b1` (serial, `dp`, `fetched`), three `item_done` calls (serial, `clock_stage`, the `fetched` cleanup), plus the three comment lines that mention `item_done` (above `run_serial`, above the three pipelined handles and above `run_pipelined`). The dp cleanup line (`dp.aborted = 1'b1;                 // its item_done was already called: the sequence has moved on`) matches both patterns and is printed once, so grep prints twelve lines for this file.
   ```bash
   grep -n "rst_n)\|apply_reset\|regmodel.reset" tb/env/bridge_scoreboard.sv tb/tests/bridge_base_test.sv
   ```
   The scoreboard's two `wait` lines (`wait (!clk_rst_vif.rst_n);` and `wait (clk_rst_vif.rst_n);`); the base test's `clk_rst_vif.apply_reset(5);` and `env.regmodel.reset();`.
   ```bash
   grep -n "<= IDLE\|<= 1'b0;" rtl/apb_requester.sv rtl/axi4l_to_apb_bridge.sv rtl/ahb_to_apb_bridge.sv
   ```
   The reset-branch assignments of the three state machines (`state <= IDLE;` once per module, plus the flag and `rsp_valid` lines), and in the AXI bridge also the two places where a response handshake clears `aw_cap`, `w_cap` and `ar_cap`.
3. Answer in writing, two or three sentences each:
   1. The requester and Manager drivers call `drive_idle()` only `if (req.aborted)`. A reset can also arrive while a driver is blocked in `get_next_item` with no item in flight. Why are the pins already idle then?
   2. Why do the monitors need no `fork ... join_any` while the drivers do?
   3. What would go wrong in `bridge_reset_test` if the scoreboard's `run_phase` watcher did not exist: which id would fire, and on which transaction after a reset?
   4. The register model is reset by the test and the completer model by the completer driver. Why must `clear_mem_on_reset` stay at 1, and what would the first `bridge_reg_hw_reset_test` run show if it were 0?

**Check:** every row of the table is ticked; the five greps print the lines described; `git status --short` prints nothing (this step changes no file). Your answers say: after a completed item the driver has already dropped `PSEL` and `PENABLE` (APB), every VALID and READY (AXI) or set `HTRANS` to IDLE for the data phase (AHB), so between items the pins are at the levels the reset rules require, and `wait_for_reset_release` catches the case where an item arrives while reset is still low; a monitor's loop wakes at every edge anyway, so one `if (!vif.PRESETn)` at the top of the loop sees the reset within one cycle and needs no second process, while a driver blocks inside a transfer for many cycles and must be interrupted; an APB transfer that completed just before the reset would stay in `apb_q`, the first upstream transaction after the reset would be paired with it, and `SB_FIELD_MISMATCH` (address) would fire, followed by one mismatch per transaction because every pairing is now off by one; the completer's `model.reset()` is the only place the seven register reset values are loaded, at time zero and after every reset, so with the knob at 0 every register would read 0 (`default_byte`: `bridge_apb_model` keeps the registers in the byte memory that `reset()` fills) and the hardware reset test would report `RegModel` mismatches on the three registers whose reset value is not zero (`ID` read 0 against mirror `0xa5b50001`, `CONFIG` 0 against `0xff00`, `INT_STATUS` 0 against `0xf`); `CTRL`, `SCRATCH0`, `SCRATCH1` and `INT_EN` would pass only because their reset value happens to be 0.

**Commit:** nothing to commit; tick the box after the greps and the answers.

**Report:** the output of the five greps and your four answers.

- [ ] 6.2 done

---

### Step 6.3: `bridge_reset_test`: traffic, three asynchronous resets, traffic

**Goal:** the test of the spec section 10 row `bridge_reset_test`: random traffic over the whole window including the registers, three resets at random moments while transfers are in flight, the register model reset inside each window, the sequences continuing with their next item, and a final burst of traffic after the last reset; passing on both tops with several seeds.

**Read:** spec sections 7.1, 8.9 (`run_phase` of the base test) and 10; UVM note, the sections on the test, on a derived test and on reset in the middle of traffic; the `bridge_rand_test.sv` and `bridge_wait_test.sv` you typed in Phase 3, whose shape this test extends.

**Do:**

1. Create `tb/tests/bridge_reset_test.sv`:
   ```systemverilog
   // Traffic, three asynchronous resets at random moments, traffic (docs/architecture.md 7.1 and 10).
   // Each reset lands while a transfer is in flight. The drivers finish the interrupted item with
   // aborted = 1, the monitors drop the partial transfer, the completer model, the scoreboard and the
   // register model go back to their reset state in the same time step, and the sequences continue with
   // their next item. No stop_sequences, no phase jump: everything happens in run_phase.
   class bridge_reset_test extends bridge_base_test;
     `uvm_component_utils(bridge_reset_test)

     // knobs, overridable from the command line
     int n_resets        = 3;      // mid-traffic resets
     int reset_after_min = 20;     // clock cycles of traffic before each reset, lower bound
     int reset_after_max = 100;    // upper bound
     int chunk_items     = 20;     // items per traffic chunk while the resets are running

     // bookkeeping
     bit resets_done = 1'b0;       // set by reset_process after the last release
     int n_sent      = 0;          // items handed to the drivers
     int n_completed = 0;          // items that came back without aborted = 1

     function new(string name, uvm_component parent);
       super.new(name, parent);
     endfunction

     function void build_phase(uvm_phase phase);
       super.build_phase(phase);
       void'($value$plusargs("n_resets=%d", n_resets));
       void'($value$plusargs("reset_after_min=%d", reset_after_min));
       void'($value$plusargs("reset_after_max=%d", reset_after_max));
       if (reset_after_min < 1 || reset_after_max < reset_after_min)
         `uvm_fatal("TEST", $sformatf("+reset_after_min=%0d +reset_after_max=%0d: need 1 <= min <= max",
                                      reset_after_min, reset_after_max))
     endfunction

     // Two processes: traffic in chunks, and the resets. join waits for both, so the final burst starts
     // only after the last reset has been released and the chunk it interrupted has finished.
     virtual task main_seq();
       fork
         traffic_until_resets_done();
         reset_process();
       join
       `uvm_info("RESET_TEST", $sformatf("all %0d resets released; final burst of %0d items", n_resets, n_items), UVM_LOW)
       run_rand(n_items);
       `uvm_info("RESET_TEST", $sformatf("items sent=%0d completed=%0d aborted=%0d",
                                         n_sent, n_completed, n_sent - n_completed), UVM_LOW)
     endtask

     // Chunks of random traffic, back to back, until the last reset has been released. The next chunk
     // starts in zero simulation time after the previous one, so a reset never finds the bus idle: the
     // driver always holds an item, and every reset aborts exactly one.
     task traffic_until_resets_done();
       while (!resets_done) run_rand(chunk_items);
     endtask

     // n random items over the whole window plus the register region, on whichever upstream agent the top
     // has. The sequences check nothing; the scoreboard and the register layer do. n_done counts the items
     // that completed; an item cut by a reset comes back with aborted = 1 and is not counted.
     task run_rand(int n);
       if (upstream_kind == UPSTREAM_AXI4L) begin
         axi4l_rand_seq seq = axi4l_rand_seq::type_id::create("seq");
         seq.n_items = n;
         seq.addr_lo = APB_BASE;                       // the whole window: holes, memory, reserved
         seq.addr_hi = APB_BASE + RSVD_HI;
         seq.alt_lo  = APB_BASE + REG_LO;              // and the register region, so the mirror is exercised
         seq.alt_hi  = APB_BASE + REG_HI;
         seq.pct_alt = 20;
         seq.start(env.axi4l_agt.sequencer);
         n_sent      += seq.n_items;
         n_completed += seq.n_done;
       end else begin
         ahb_rand_seq seq = ahb_rand_seq::type_id::create("seq");
         seq.n_items = n;
         seq.addr_lo = APB_BASE;
         seq.addr_hi = APB_BASE + RSVD_HI;
         seq.alt_lo  = APB_BASE + REG_LO;
         seq.alt_hi  = APB_BASE + REG_HI;
         seq.pct_alt = 20;
         seq.start(env.ahb_agt.sequencer);
         n_sent      += seq.n_items;
         n_completed += seq.n_done;
       end
     endtask

     // n_resets times: a random stretch of traffic, then a reset held for 2 to 6 cycles.
     task reset_process();
       for (int i = 1; i <= n_resets; i++) begin
         int gap  = $urandom_range(reset_after_max, reset_after_min);
         int hold = $urandom_range(6, 2);
         clk_rst_vif.wait_cycles(gap);
         `uvm_info("RESET_TEST", $sformatf("reset %0d of %0d: asserting at %0t after %0d cycles, holding %0d cycles",
                                           i, n_resets, $time, gap, hold), UVM_LOW)
         do_reset(hold);
         `uvm_info("RESET_TEST", $sformatf("reset %0d of %0d: released at %0t", i, n_resets, $time), UVM_LOW)
       end
       resets_done = 1'b1;
     endtask

     // The reset itself. apply_reset pulls rst_n low at a random point inside a cycle (asynchronous
     // assertion), holds it for hold rising edges and releases it with a nonblocking assignment at the last
     // of them (synchronous release). The second branch waits for that falling edge and resets the register
     // model's mirror and desired values while rst_n is low: the same time step in which the completer
     // driver calls model.reset() and the scoreboard clears apb_q and ref_mem.
     task do_reset(int hold);
       fork
         clk_rst_vif.apply_reset(hold);
         begin
           @(negedge clk_rst_vif.rst_n);
           env.regmodel.reset();
         end
       join
     endtask
   endclass
   ```
   Four things to understand before you run it.

   First, the ordering at the falling edge. `apply_reset` executes `rst_n = 1'b0` somewhere inside a cycle. In that same time step four things happen, in whatever order the simulator picks, and the order does not matter because none of them depends on another: the RTL's asynchronous reset branches put every state machine in `IDLE` (`PSEL`, `PENABLE`, `BVALID`, `RVALID` drop, `HREADYOUT` rises); the drivers' `@(negedge ...)` watchers kill the pin activity and drive the idle levels; the completer driver calls `model.reset()` and the scoreboard clears `apb_q` and `ref_mem`; and this test calls `env.regmodel.reset()`. The mirror must go back to the reset values while `rst_n` is low because that is the only time nothing can be observed on the APB bus: the requester is held in `IDLE` by the reset, so no `APB_MON` item can reach the predictor between the reset and the mirror reset. If the test reset the mirror after the release instead, a register write observed in the gap would be lost from the mirror, and the first read of that register would be a `RegModel` mismatch.

   Second, why `ref_mem` and the completer memory must clear together. Consider a write whose APB transfer completed at the edge just before the reset: the completer wrote its memory at that edge (`model.write` in `serve_one`), the APB monitor published the transfer and the scoreboard queued it, but the B or `HREADYOUT` handshake upstream never happened, so `write_up` never ran and `ref_mem` was never updated. The two memories now disagree about that word. Clearing both at the falling edge removes the disagreement without anyone having to know which transfers were cut. That is the whole reason the policy clears memory, and why `clear_mem_on_reset` is always 1.

   Third, what the sequences see. `axi4l_rand_seq` and `ahb_rand_seq` do `finish_item(it); if (it.aborted) continue;`: the interrupted item comes back marked, is not counted in `n_done`, and the next item is sent at once. The driver takes it, finds `rst_n` low in `wait_for_reset_release`, drives idle, and starts it one edge after the release. Nothing is killed and nothing restarted; that is why no `stop_sequences` and no phase jump are needed.

   Fourth, why the traffic runs in chunks. A reset that lands on an idle bus proves little. Each chunk follows the previous one in zero simulation time, so the driver always holds an item when `rst_n` falls, and every reset aborts exactly one item. On the AHB top with `+pipelined=1` the driver may hold two items (one in its data phase, one presented), and the one whose `item_done` was already called is marked `aborted` only after the sequence has moved on, so the `aborted=` count printed at the end may be lower than the number of resets in that mode; the scoreboard, not that count, is the check.
2. In `tb/tests/bridge_test_pkg.sv` uncomment the line `// Phase 6:   `` `include "bridge_reset_test.sv" `` (remove the `// Phase 6:   ` prefix; leave the `bridge_stress_test.sv` line as a comment until step 6.5).
3. Three seeds on the AXI top, the third at `UVM_HIGH`:
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_reset_test PLUSARGS="+n_items=200"
   ```
   ```bash
   make run TOP=tb_axi4l_bridge TEST=bridge_reset_test SEED=2 PLUSARGS="+n_items=200"
   ```
   ```bash
   make run TOP=tb_axi4l_bridge TEST=bridge_reset_test SEED=3 PLUSARGS="+n_items=200" VERB=UVM_HIGH
   ```
   ```bash
   grep "RESET_TEST\|SB_RESET" sim/runs/tb_axi4l_bridge/bridge_reset_test/seed_1/sim.log
   ```
   Four `SB_RESET` lines (one at time 0, one per mid-traffic reset), three `asserting` lines, three `released` lines, the `final burst` line and the `items sent=` line, in that order of time.
   ```bash
   grep -c " ABORTED" sim/runs/tb_axi4l_bridge/bridge_reset_test/seed_3/sim.log
   ```
   `3`: one `AXI4L_DRV` line per reset carries the `ABORTED` mark, the item that was in flight.
4. In the `UVM_HIGH` log find the first `asserting` line, then read backwards to the last `AXI4L_MON` line before it and forwards to the first `AXI4L_DRV ... ABORTED` line: that is the transaction the reset cut, which the monitor never published. Then find the first `APB_MON` and `AXI4L_MON` lines after the `released` line and check that an `SB_MATCH` line follows them: traffic resumed and the scoreboard paired it.
5. The same on the AHB top, the third seed with the pipelined driver (the `ENV` warning about the register layer is expected in that run; the register layer is not used by this test):
   ```bash
   make sim TOP=tb_ahb_bridge TEST=bridge_reset_test PLUSARGS="+n_items=200"
   ```
   ```bash
   make run TOP=tb_ahb_bridge TEST=bridge_reset_test SEED=2 PLUSARGS="+n_items=200"
   ```
   ```bash
   make run TOP=tb_ahb_bridge TEST=bridge_reset_test SEED=3 PLUSARGS="+n_items=200 +pipelined=1"
   ```
6. Look at one reset in Surfer:
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_reset_test SEED=4 WAVES=1 PLUSARGS="+n_items=20 +reset_after_min=30 +reset_after_max=60"
   ```
   ```bash
   make waves TOP=tb_axi4l_bridge TEST=bridge_reset_test SEED=4
   ```
   Add `tb_axi4l_bridge.clk_rst`, `tb_axi4l_bridge.axi4l_vif` and `tb_axi4l_bridge.apb_vif` (Space, then `scope_add <name>`, for each). Find the first falling edge of `rst_n` after time 100 ns. Four things to see: `rst_n` falls between two rising edges of `clk`, not at one (asynchronous assertion); `PSEL`, `PENABLE`, `BVALID`, `RVALID` and the Manager's VALIDs are all low from that moment, without waiting for an edge; `rst_n` rises just after a rising edge of `clk` (synchronous release); the first `AWVALID` or `ARVALID` after the release goes high one full cycle after the first edge at which `rst_n` is high.

**Check:** the six runs of items 3 and 5 print `=== TEST PASSED ===` with `UVM_ERROR :    0`; each log has four `SB_RESET` lines, three `asserting` and three `released` lines and the `final burst` line; `SB_SUMMARY` shows `mismatches=0`, `upstream=` equal to the `completed=` count of the `items sent=` line (in the `+pipelined=1` run `completed=` may be larger than `upstream=` by at most 3: the item in its data phase when a reset fell was counted by the sequence, whose `finish_item` had already returned, and never published by the monitor, as item 1 explains), and `apb=` equal to `upstream=` or larger by at most 3 (an APB transfer that completed just before a reset whose upstream handshake was cut off); no line carries the id `RegModel`, `APB_SVA`, `AXI4L_SVA`, `AHB_SVA` or an `SB_` error id; the `ABORTED` count of item 3 is 3; the AHB `+pipelined=1` run passes too; in Surfer you saw the four things of item 6.

If it fails: `ROADMAP.md` section 6 applies. The mistakes specific to this step: a `RegModel` error right after a `released` line means `env.regmodel.reset()` did not run inside the window (check the fork in `do_reset`); an `SB_REF_MEM_MISMATCH` whose expected value is nonzero right after a reset means `ref_mem` and the completer memory disagree (the scoreboard watcher of Phase 3); a `PH_TIMEOUT` with the last `RESET_TEST` line being an `asserting` line means a driver never came back after reset (its `wait_for_reset_release` or the reset branch of its fork); an `SQRBADITMDN` fatal means a driver called `item_done` twice for one item.

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add bridge_reset_test: traffic, three asynchronous mid-traffic resets, traffic"
```

**Report:** the `RESET_TEST`, `SB_RESET`, `SB_SUMMARY` and banner lines of the seed 1 runs on both tops, the `ABORTED` count, the five log lines of item 4, and one sentence on what you saw at the falling edge of `rst_n` in Surfer.

- [ ] 6.3 done

---

### Step 6.4: See every reset check fail: register layer, scoreboard, and the four reset assertions

**Goal:** proof that each piece of the reset policy is checked by something: the register layer catches a mirror that was not reset, the scoreboard catches a reference memory that was not cleared, and each of the four reset assertions (`a_apb_idle_in_reset`, `a_axi_valid_low_in_reset`, `a_ahb_readyout_high_in_reset`, `a_ahb_htrans_idle_in_reset`) fires on the mistake it exists for. Every sabotage is one line, undone with `git checkout --`.

**Read:** SVA note, the section on reset-behavior rules written without `disable iff`; spec section 8.10 (the reset rows of the three tables) and section 12 (the rows `BUG_APB_PSEL_NOT_RESET`, `BUG_AXI_VALID_IN_RESET`, `BUG_AHB_READYOUT_LOW_IN_RESET`, which Phase 8 wraps in macros; three of the sabotages below are exactly those bugs); `ROADMAP.md` section 6, points 7 and 8.

**Do:**

1. First, see the four assertions pass. They have no `disable iff`, so they were evaluated at every rising edge of every reset window in step 6.3: the five or six edges of the initial reset and the two to six edges of each mid-traffic reset, plus, for the AXI rule, the first edge after each release (`$rose(ARESETn)`). They stayed silent, which is what a passing assertion looks like. Confirm that they were there to be evaluated:
   ```bash
   grep -c "checker alive" sim/runs/tb_axi4l_bridge/bridge_reset_test/seed_1/sim.log
   ```
   ```bash
   grep -c "checker alive" sim/runs/tb_ahb_bridge/bridge_reset_test/seed_1/sim.log
   ```
   `2` and `2`. The rest of this step makes each rule speak.
2. **The register layer: a mirror that is not reset.** In `tb/tests/bridge_reset_test.sv`, inside `do_reset`, delete the line
   ```systemverilog
           env.regmodel.reset();
   ```
   so that the mirror keeps its pre-reset values while the completer model goes back to the reset values. Run (`make sim`, because a test file changed):
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_reset_test PLUSARGS="+n_items=200"
   ```
   After the first reset that follows a register write, the first register read reports `UVM_ERROR ... [RegModel] Register "regmodel.<NAME>" value read from DUT (0x00000000<reset value>) does not match mirrored value (0x00000000<old value>)`, where the DUT value is the register's reset value (the completer model was reset) and the mirrored value is what was written before the reset. The scoreboard stays silent throughout: register values are the register layer's job, and the bridge delivered the read unchanged. If seed 1 passes (no register was written before any reset, or only with bits the register ignores), run seeds 2 and 3 with `make run`. Undo and rerun:
   ```bash
   git checkout -- tb/tests/bridge_reset_test.sv
   ```
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_reset_test PLUSARGS="+n_items=200"
   ```
3. **The scoreboard: a reference memory that is not cleared.** In `tb/env/bridge_scoreboard.sv`, inside the `run_phase` watcher, delete the line
   ```systemverilog
         ref_mem.delete();
   ```
   so that `ref_mem` keeps pre-reset data while the completer memory is cleared. Run:
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_reset_test PLUSARGS="+n_items=200"
   ```
   The first read after a reset of a memory word that was written before it reports `UVM_ERROR ... [SB_REF_MEM_MISMATCH] read 0x00000000 at 0x40000xxx, reference memory holds 0x<old data>`: the completer answered from its cleared memory (`default_byte` is `0x00`), the reference still had the old word. No `SB_RDATA_MISMATCH` accompanies it, because upstream and APB agree with each other; only the reference is stale. A later write to the same word re-synchronizes that word, so the errors come in ones and twos rather than in a flood. If seed 1 passes (no word written before a reset was read after it), run seeds 2 and 3 with `make run`. Undo and rerun:
   ```bash
   git checkout -- tb/env/bridge_scoreboard.sv
   ```
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_reset_test PLUSARGS="+n_items=200"
   ```
4. **`a_axi_valid_low_in_reset`: the bridge's VALIDs are not cleared by reset.** `BVALID` and `RVALID` are decoded from `state`, so the mistake is a state register that reset does not touch. In `rtl/axi4l_to_apb_bridge.sv`, in the reset branch of the register block, delete the line
   ```systemverilog
         state     <= IDLE;
   ```
   (keep the `aw_cap`, `w_cap`, `ar_cap` and payload lines). This is `BUG_AXI_VALID_IN_RESET` of the spec section 12. At time zero the register starts at 0, which happens to be `IDLE`, so the initial reset hides the mistake; only a reset that lands while a response is pending exposes it, which is why the spec names `bridge_reset_test` with a hunted seed as its exposing test (Phase 8 step 8.6). Run with more resets and shorter gaps, three seeds:
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_reset_test PLUSARGS="+n_items=100 +n_resets=8 +reset_after_min=5 +reset_after_max=40"
   ```
   ```bash
   make run TOP=tb_axi4l_bridge TEST=bridge_reset_test SEED=2 PLUSARGS="+n_items=100 +n_resets=8 +reset_after_min=5 +reset_after_max=40"
   ```
   ```bash
   make run TOP=tb_axi4l_bridge TEST=bridge_reset_test SEED=3 PLUSARGS="+n_items=100 +n_resets=8 +reset_after_min=5 +reset_after_max=40"
   ```
   Each run ends in one of three ways, and which one depends on where the first reset that does not land in `IDLE` falls:
   - The label fires. The reset landed while the bridge was in `W_RESP` or `R_DATA`, so `BVALID` or `RVALID` stayed high through the reset: `UVM_ERROR ... [AXI4L_SVA] ... a_axi_valid_low_in_reset: AW=0 W=0 AR=0 B=1 R=0 ARESETn=0` (or `R=1`) at every edge of the window and once more at the release edge. After the release the bridge still presents the response, the checker's `aw_done`/`w_done` (or `ar_done`) were cleared by the reset, so `a_axi_b_after_aw_w` (or `a_axi_r_after_ar`) fires at every edge until the quit count of 10 stops the run; the summary shows `UVM_ERROR :   10` and there is no banner. This is the outcome you are after.
   - `PH_TIMEOUT` with no `AXI4L_SVA` line. The reset landed while the bridge was in `WRITE` or `READ`, waiting for `rsp_valid`. The requester was reset to `IDLE` and the bridge was not, so it waits forever; its READYs stay low, the next transaction is never accepted, and the run dies at the 1 ms timeout. The VALIDs were low throughout, so the reset rule had nothing to say: a different checker (the Phase 8 runner would call this `CAUGHT_BY_OTHER` for this seed: the run failed, but through `PH_TIMEOUT` and not through the expected id) is needed, or another seed.
   - `=== TEST PASSED ===`. Every one of the eight resets landed in `IDLE`, where a missing reset changes nothing. Rare with eight resets; possible.

   Keep running seeds (4, 5, ...) with `make run` until you have seen the first outcome at least once; three seeds are normally enough. Then undo and rerun:
   ```bash
   git checkout -- rtl/axi4l_to_apb_bridge.sv
   ```
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_reset_test PLUSARGS="+n_items=200"
   ```
5. **`a_ahb_readyout_high_in_reset`: `HREADYOUT` low in reset.** In `rtl/ahb_to_apb_bridge.sv` change the line
   ```systemverilog
     assign HREADYOUT = free;                        // IDLE, DONE, ERR2: the transfer in the data phase completes
   ```
   to
   ```systemverilog
     assign HREADYOUT = free && HRESETn;             // IDLE, DONE, ERR2: the transfer in the data phase completes
   ```
   This is `BUG_AHB_READYOUT_LOW_IN_RESET` of the spec section 12, the same change you made in step 5.9 on the smoke test; now the mid-traffic resets are watched too. Run:
   ```bash
   make sim TOP=tb_ahb_bridge TEST=bridge_reset_test PLUSARGS="+n_items=200"
   ```
   `UVM_ERROR ... [AHB_SVA] ... a_ahb_readyout_high_in_reset: HREADYOUT=0 during reset` at every edge of the initial reset (five or six lines at times 5 ns to 55 ns) and then at every edge of the first mid-traffic reset, whose time you can read from the `RESET_TEST ... asserting` line just before them. The quit count stops the run at the tenth error, during the first or second mid-traffic reset: `UVM_ERROR :   10`, no banner. Undo and rerun:
   ```bash
   git checkout -- rtl/ahb_to_apb_bridge.sv
   ```
   ```bash
   make sim TOP=tb_ahb_bridge TEST=bridge_reset_test PLUSARGS="+n_items=200"
   ```
6. **`a_ahb_htrans_idle_in_reset`: the Manager does not drive IDLE in reset.** This rule checks the agent, not the bridge, so the sabotage goes into the driver. In `tb/ahb/ahb_manager_driver.sv`, inside `drive_idle`, change the line
   ```systemverilog
       vif.HTRANS <= 2'b00;        // IDLE
   ```
   to
   ```systemverilog
       vif.HTRANS <= 2'b01;        // IDLE
   ```
   (`2'b01` is BUSY, which a Manager may only present inside a burst). `drive_idle` runs at time zero and in every reset path, so the wrong value is on the bus exactly when the rule looks. Run:
   ```bash
   make sim TOP=tb_ahb_bridge TEST=bridge_reset_test PLUSARGS="+n_items=200"
   ```
   `UVM_ERROR ... [AHB_SVA] ... a_ahb_htrans_idle_in_reset: HTRANS=01 during reset (the agent must drive IDLE)` at every edge of the initial reset and of the first mid-traffic reset, until the quit count stops the run. Between items the driver sets `HTRANS` to IDLE in `drive_item` itself (the data phase line `vif.HTRANS <= 2'b00;`), so the traffic in between is unaffected and no other label fires. Undo and rerun:
   ```bash
   git checkout -- tb/ahb/ahb_manager_driver.sv
   ```
   ```bash
   make sim TOP=tb_ahb_bridge TEST=bridge_reset_test PLUSARGS="+n_items=200"
   ```
7. **`a_apb_idle_in_reset`: the requester's state is not reset.** In `rtl/apb_requester.sv`, in the reset branch of the state register block, delete the line
   ```systemverilog
         state   <= IDLE;
   ```
   (keep the `addr_r`, `write_r`, `wdata_r`, `strb_r` and `prot_r` lines). This is `BUG_APB_PSEL_NOT_RESET` of the spec section 12. Like the AXI mistake it needs a reset that lands inside an APB transfer, so run it with the eight short-gap resets, up to three seeds, on the AXI top (the shared requester sits inside both bridges, so either top would do):
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_reset_test PLUSARGS="+n_items=100 +n_resets=8 +reset_after_min=5 +reset_after_max=40"
   ```
   ```bash
   make run TOP=tb_axi4l_bridge TEST=bridge_reset_test SEED=2 PLUSARGS="+n_items=100 +n_resets=8 +reset_after_min=5 +reset_after_max=40"
   ```
   ```bash
   make run TOP=tb_axi4l_bridge TEST=bridge_reset_test SEED=3 PLUSARGS="+n_items=100 +n_resets=8 +reset_after_min=5 +reset_after_max=40"
   ```
   Two shapes of failure, both starting with `UVM_ERROR ... [APB_SVA] ... a_apb_idle_in_reset: PSEL=1 PENABLE=0 during reset` (reset landed in `SETUP`) or `PSEL=1 PENABLE=1 during reset` (reset landed in `ACCESS`), at every edge of that window. In the `SETUP` case the requester continues the transfer after the release although the bridge above it was reset to `IDLE`: the completer answers, the APB monitor publishes a transfer that no upstream transaction asked for, and the scoreboard pairs it with the next upstream transaction, so `SB_FIELD_MISMATCH` and `SB_RESP_MISMATCH` lines follow until the quit count stops the run (the spec's bug table says "`APB_SVA` (`a_apb_idle_in_reset`) or `SB_*`" for this reason). In the `ACCESS` case the completer, which was reset, never sees a `SETUP` cycle and never answers; the bridge waits for `rsp_valid` forever, `a_axi_bounded_write` or `a_axi_bounded_read` fires after `MAX_RESP` cycles, and the run ends with `PH_TIMEOUT`. A seed in which every reset landed in `IDLE` passes; run another. Undo and rerun on both tops:
   ```bash
   git checkout -- rtl/apb_requester.sv
   ```
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_reset_test PLUSARGS="+n_items=200"
   ```
   ```bash
   make sim TOP=tb_ahb_bridge TEST=bridge_reset_test PLUSARGS="+n_items=200"
   ```
8. ```bash
   git status --short
   ```
   Nothing may be printed: every sabotage is undone.

**Check:** `git status --short` prints nothing; the final reruns of items 4, 5, 6 and 7 pass with `=== TEST PASSED ===`; you saw `UVM_ERROR` lines with the id `RegModel` in item 2, `SB_REF_MEM_MISMATCH` in item 3, `AXI4L_SVA` with `a_axi_valid_low_in_reset` in item 4 (on at least one seed), `AHB_SVA` with `a_ahb_readyout_high_in_reset` in item 5, `AHB_SVA` with `a_ahb_htrans_idle_in_reset` in item 6, and `APB_SVA` with `a_apb_idle_in_reset` in item 7 (on at least one seed).

**Commit:** nothing to commit; the sabotages leave no change. Tick the box only after `git status --short` is empty.

**Report:** the first two `UVM_ERROR` lines of items 2, 3, 5 and 6; for items 4 and 7 the seed numbers with their outcome (label, timeout or pass) and the first two `UVM_ERROR` lines of a run in which the label fired; the banner lines of the final reruns.

- [ ] 6.4 done

---

### Step 6.5: `bridge_stress_test` and the five-seed matrix on both tops

**Goal:** the test of the spec section 10 row `bridge_stress_test`, everything random at once, passing on both tops; then the wait, error, back-to-back, reset and stress tests run with five seeds each on both tops, by hand with a small shell loop. The Python runner of Phase 7 will do this loop for you; running it once by hand teaches what the runner automates.

**Read:** spec sections 7.4 (the checker bounds and `MAX_APB_WAIT_STATES`), 7.5, 10 (the `bridge_stress_test` row) and 11; UVM note, the section on a derived test; the `bridge_wait_test.sv` and `bridge_b2b_test.sv` you typed, whose knobs this test combines.

**Do:**

1. Create `tb/tests/bridge_stress_test.sv`. The knobs are set as defaults before `super.build_phase`, so a plusarg still overrides each of them:
   ```systemverilog
   // Everything at once: APB wait states 0 to 16 (the bound every checker knows), random PREADY while idle,
   // ten percent PSLVERR on mapped addresses, traffic over the whole window including the registers, random
   // request and response delays on AXI, the pipelined driver on AHB, and a thousand items.
   class bridge_stress_test extends bridge_base_test;
     `uvm_component_utils(bridge_stress_test)

     function new(string name, uvm_component parent);
       super.new(name, parent);
     endfunction

     function void build_phase(uvm_phase phase);
       n_items            = 1000;
       max_wait           = MAX_APB_WAIT_STATES;   // 16: the largest value the checker bounds of spec 7.4 allow
       pready_idle_random = 1;
       slverr_pct         = 10;
       pipelined          = 1;                     // AHB top only; the AXI top ignores it
       super.build_phase(phase);
       if (apb_cfg.max_wait_states > MAX_APB_WAIT_STATES)
         `uvm_fatal("TEST", $sformatf("+max_wait=%0d exceeds MAX_APB_WAIT_STATES=%0d: the bounded-liveness rules would fire",
                                      apb_cfg.max_wait_states, MAX_APB_WAIT_STATES))
     endfunction

     virtual task main_seq();
       if (upstream_kind == UPSTREAM_AXI4L) stress_axi4l();
       else                                 stress_ahb();
     endtask

     // Request delays 0 to 3 and response delays 0 to 3 stay at the sequence defaults: a delay of 0 gives the
     // back-to-back shapes, delays of 1 to 3 give every AW/W order and real back-pressure on B and R.
     task stress_axi4l();
       axi4l_rand_seq seq = axi4l_rand_seq::type_id::create("seq");
       seq.n_items = n_items;
       seq.addr_lo = APB_BASE;                       // the whole window: holes, memory, reserved
       seq.addr_hi = APB_BASE + RSVD_HI;
       seq.alt_lo  = APB_BASE + REG_LO;              // and the register region
       seq.alt_hi  = APB_BASE + REG_HI;
       seq.pct_alt = 20;
       seq.start(env.axi4l_agt.sequencer);
     endtask

     // Pipelined driver, idle cycles 0 or 1: the next address phase is presented during the current data
     // phase and waits for HREADY, so it is accepted at the completing edge either way; the idle cycle only
     // changes when HTRANS shows IDLE on the bus, not the gap the monitor measures.
     task stress_ahb();
       ahb_rand_seq seq = ahb_rand_seq::type_id::create("seq");
       seq.n_items  = n_items;
       seq.addr_lo  = APB_BASE;
       seq.addr_hi  = APB_BASE + RSVD_HI;
       seq.alt_lo   = APB_BASE + REG_LO;
       seq.alt_hi   = APB_BASE + REG_HI;
       seq.pct_alt  = 20;
       seq.max_idle = 1;
       seq.start(env.ahb_agt.sequencer);
       // pipelined mode: finish_item returned at the last accepting edge; let that data phase
       // (up to 5 + 16 + 1 cycles) complete before the drain time starts
       clk_rst_vif.wait_cycles(MAX_APB_WAIT_STATES + 8);
     endtask
   endclass
   ```
   Why 16 and not more: `apb_sva` allows `MAX_WAIT = 17` edges from `$rose(PENABLE)` to `PREADY`, `axi4l_sva` allows `MAX_RESP = 24` cycles from the request to the response and `ahb_sva` allows `MAX_WAIT_AHB = 24` cycles of `HREADYOUT` low. With 16 wait states a transfer uses 16 of the 17, 20 of the 24 and 20 of the 24 (21 when the response is the two-cycle ERROR). A knob above 16 would make the testbench rules fire on a correct bridge, which is why the test refuses it.

   The extra wait at the end of `stress_ahb` exists because in pipelined mode `finish_item` returns at the accepting edge, so without it the objection would drop while the last data phase is still running, and with 16 wait states that phase (210 or 220 ns) outlasts the 200 ns drain time: the AHB monitor would never publish the last transfer and the scoreboard would report `SB_EXTRA_APB`.
2. In `tb/tests/bridge_test_pkg.sv` uncomment the line `// Phase 6:   `` `include "bridge_stress_test.sv" `` (remove the `// Phase 6:   ` prefix).
3. The AXI top, seed 1, then a second seed at `UVM_HIGH` to see the stress in the monitor lines:
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_stress_test
   ```
   ```bash
   make run TOP=tb_axi4l_bridge TEST=bridge_stress_test SEED=2 VERB=UVM_HIGH
   ```
   ```bash
   grep -o "waits=[0-9]*" sim/runs/tb_axi4l_bridge/bridge_stress_test/seed_2/sim.log | sort -t= -k2 -n | uniq -c
   ```
   Seventeen lines, `waits=0` to `waits=16`, each with a count (both the `APB_MON` and the `APB_CMP` lines carry a `waits=` field, so every count is even, except `waits=0`, which the `APB_AGENT` config line's `waits=0..16` raises by one). Then:
   ```bash
   grep -c "APB_MON.*slverr=1" sim/runs/tb_axi4l_bridge/bridge_stress_test/seed_2/sim.log
   ```
   Roughly half of the thousand transfers: about half of the window is unmapped (holes and the reserved region), plus ten percent random errors on the mapped half.
4. The AHB top, seed 1. The `UVM_WARNING` from `ENV` about `pipelined = 1` is expected (this test does not use the register layer's frontdoor; the predictor still watches the APB side):
   ```bash
   make sim TOP=tb_ahb_bridge TEST=bridge_stress_test
   ```
5. One coverage run per top, to see what the stress reaches (closure, with the exclusion list, is Phase 7's job; `COV=1` builds into its own directory, so these builds take a few minutes):
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_stress_test SEED=3 COV=1
   ```
   ```bash
   verilator_coverage --annotate-min 1 --report summary,hier sim/runs/tb_axi4l_bridge/bridge_stress_test/seed_3/coverage.dat
   ```
   In the report: `cg_apb.cp_wait.many`, `cg_apb.cp_err.slverr`, every bin of `cg_apb.cp_region`, six of the eight bins of `x_region_err` (`<hole,okay>` and `<rsvd,okay>` cannot be hit on a bridge: an unmapped offset always answers PSLVERR, spec section 4), `c_apb_pready_high_in_setup`, `c_apb_read_waited`, `c_apb_slverr`, all three bins of `cg_axi4l.cp_order`, `cp_bready_delay.some`, `cp_rready_delay.some`, `c_axi_bready_backpressure`, `c_axi_slverr_b` and `c_axi_slverr_r` are hit. `cg_apb.cp_gap.b2b` is not, and never will be on a bridge (spec section 11 lists it as excluded).
   ```bash
   make sim TOP=tb_ahb_bridge TEST=bridge_stress_test SEED=3 COV=1
   ```
   ```bash
   verilator_coverage --annotate-min 1 --report summary,hier sim/runs/tb_ahb_bridge/bridge_stress_test/seed_3/coverage.dat
   ```
   In the report: `cg_ahb.cp_wait.many`, `cp_gap.b2b`, all three `cp_size` bins, all four `cp_lane` bins, `cp_resp.error`, `c_ahb_back_to_back`, `c_ahb_error`, `c_ahb_wait_states`, `c_ahb_byte` and `c_ahb_halfword` are hit. `cp_gap.one` and `cp_gap.more` are not expected here (beyond at most one hit from the first transfer after reset): with the pipelined driver the next address phase is already waiting when a data phase completes, so every transfer but the first after reset is back to back; the non-pipelined tests fill those two bins (Phase 7 coverage plan).
6. The matrix. Old run folders from steps 6.3 and 6.4 hold logs of sabotaged runs, so clear the run folders first (the builds in `sim/build/` stay, so nothing is recompiled):
   ```bash
   rm -rf sim/runs
   ```
   Each loop below is one command: it runs one test with seeds 1 to 5 and keeps the terminal quiet with `> /dev/null`; every run still writes its `sim.log`, which is what you read afterwards. The AXI top first:
   ```bash
   for s in 1 2 3 4 5; do make run TOP=tb_axi4l_bridge TEST=bridge_stress_test SEED=$s > /dev/null; done
   ```
   ```bash
   for s in 1 2 3 4 5; do make run TOP=tb_axi4l_bridge TEST=bridge_wait_test SEED=$s PLUSARGS="+n_items=300" > /dev/null; done
   ```
   ```bash
   for s in 1 2 3 4 5; do make run TOP=tb_axi4l_bridge TEST=bridge_err_test SEED=$s PLUSARGS="+n_items=300" > /dev/null; done
   ```
   ```bash
   for s in 1 2 3 4 5; do make run TOP=tb_axi4l_bridge TEST=bridge_b2b_test SEED=$s PLUSARGS="+n_items=300" > /dev/null; done
   ```
   ```bash
   for s in 1 2 3 4 5; do make run TOP=tb_axi4l_bridge TEST=bridge_reset_test SEED=$s PLUSARGS="+n_items=200" > /dev/null; done
   ```
   Then the AHB top:
   ```bash
   for s in 1 2 3 4 5; do make run TOP=tb_ahb_bridge TEST=bridge_stress_test SEED=$s > /dev/null; done
   ```
   ```bash
   for s in 1 2 3 4 5; do make run TOP=tb_ahb_bridge TEST=bridge_wait_test SEED=$s PLUSARGS="+n_items=300" > /dev/null; done
   ```
   ```bash
   for s in 1 2 3 4 5; do make run TOP=tb_ahb_bridge TEST=bridge_err_test SEED=$s PLUSARGS="+n_items=300" > /dev/null; done
   ```
   ```bash
   for s in 1 2 3 4 5; do make run TOP=tb_ahb_bridge TEST=bridge_b2b_test SEED=$s PLUSARGS="+n_items=300" > /dev/null; done
   ```
   ```bash
   for s in 1 2 3 4 5; do make run TOP=tb_ahb_bridge TEST=bridge_reset_test SEED=$s PLUSARGS="+n_items=200" > /dev/null; done
   ```
7. Read the fifty results in three commands:
   ```bash
   grep -l "=== TEST PASSED ===" sim/runs/*/*/seed_*/sim.log | wc -l
   ```
   `50`.
   ```bash
   grep -L "=== TEST PASSED ===" sim/runs/*/*/seed_*/sim.log
   ```
   Nothing: `-L` lists the files that do not contain the banner.
   ```bash
   grep -h "SB_SUMMARY" sim/runs/*/*/seed_*/sim.log | grep -v "mismatches=0"
   ```
   Nothing: every summary has zero mismatches. If a run failed, open its `sim.log`, apply the debugging protocol of `ROADMAP.md` section 6, and rerun that test and seed alone with `make run` (the seed reproduces it exactly).

**Check:** items 3 and 4 print `1000 items sent, 1000 completed`, `SB_SUMMARY ... upstream=1000 apb=1000 matches=1000 mismatches=0`, `UVM_ERROR :    0` and `=== TEST PASSED ===` (the AHB run also `UVM_WARNING :    1`, the pipelined warning); the `waits=` histogram of item 3 has all seventeen values; the two coverage reports of item 5 show the bins named; item 7 prints `50`, nothing, and nothing.

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add bridge_stress_test; wait, error, back-to-back, reset and stress tests pass with five seeds on both tops"
```

**Report:** the `SB_SUMMARY` and banner lines of items 3 and 4, the `waits=` histogram, the `cp_wait` rows and the `c_*` rows of the two coverage reports, and the three outputs of item 7.

- [ ] 6.5 done

---

### Step 6.6: Changelog, pull request, tag v0.5.0

**Goal:** the phase is merged into `main` and released as `v0.5.0`.

**Read:** git note, the sections on pull requests, on tags and releases, and on the changelog.

**Do:**

1. Add to `CHANGELOG.md` under `## [Unreleased]` a `### Added` list with one line each: `docs/reset_policy.md` (the reset table of the spec with the three rules: asynchronous assertion, synchronous release, memory cleared); `bridge_reset_test` (random traffic over all regions, three asynchronous mid-traffic resets at random moments with `+n_resets`, `+reset_after_min` and `+reset_after_max`, register model reset inside each window, traffic after the last reset; passes on both tops, also with the pipelined AHB driver); `bridge_stress_test` (wait states 0 to 16, random idle `PREADY`, ten percent `PSLVERR`, all regions, random delays, pipelined AHB driver, a thousand items); the reset audit of every agent, the scoreboard and the RTL against spec section 7.1 (no code change was needed); the register layer, the scoreboard and the four reset assertions each seen failing on an injected one-line mistake; five-seed runs of the wait, error, back-to-back, reset and stress tests on both tops.
2. Tick every box of this file, then:
   ```bash
   git add -A
   ```
   ```bash
   git commit -m "Update the changelog, tick Phase 6"
   ```
   ```bash
   git push -u origin feat/phase6-stress-reset
   ```
   ```bash
   gh pr create --fill
   ```
   ```bash
   gh pr view --web
   ```
   Read the diff once, top to bottom. It is short: two test files, one document, two uncommented lines and the changelog. Check that nothing under `rtl/`, `tb/apb/`, `tb/axi4l/`, `tb/ahb/` or `tb/env/` appears in it; if a sabotage of step 6.4 survived, `git checkout --` it now and amend. Then:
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
   git tag -a v0.5.0 -m "Stress and mid-traffic reset tests on both bridges; reset policy"
   ```
   ```bash
   git push origin v0.5.0
   ```
   ```bash
   gh release create v0.5.0 --generate-notes --title "v0.5.0 Stress and reset"
   ```

**Check:** `git tag` lists `v0.1.0` to `v0.5.0`; the GitHub page shows the release; `gh pr list` is empty; `git log --oneline | head -3` on `main` shows the merge commit; `git diff v0.4.0 v0.5.0 --stat` lists only `CHANGELOG.md`, `docs/reset_policy.md`, `roadmap/phase6_stress_reset.md`, `tb/tests/bridge_reset_test.sv`, `tb/tests/bridge_stress_test.sv` and `tb/tests/bridge_test_pkg.sv`.

**Report:** the release URL, the `--stat` output, and one paragraph in your own words: what the three places that hold expected data (the completer model, the scoreboard's `ref_mem`, the register model's mirror) each know, and why all three go back to their reset state in the same time step; which checks are the only ones alive while `rst_n` is low, and what each would miss if it had a `disable iff`; and what the Python runner of Phase 7 will do with the loop you typed by hand in step 6.5.

- [ ] 6.6 done
