# Phase 1: Foundations

Result when done: you can write a module, an interface, a package and a class in SystemVerilog; the UVM library compiles and a UVM hello world runs on Verilator; the Makefile and file lists work; you can open a waveform; the coverage and assertion probes behave as the toolchain note predicts.

Everything in this phase lives in `sandbox/`, which is committed so that your learning trail is part of the repository.

Estimate: two weeks.

---

### Step 1.1: Branch, then SystemVerilog types and modules

**Goal:** start the phase on its own branch; write and run the first two exercises of the SV note.

**Read:** SV note, sections 1 to 3 (read them fully before typing).

**Do:**

1. From `$REPO`:
   ```bash
   git switch -c feat/phase1-foundations
   ```
2. ```bash
   mkdir -p sandbox/01_sv
   ```
3. Exercise 2 of the SV note: create `sandbox/01_sv/types_demo.sv` as the note describes (module `types_demo`, one variable of each type, printed with `$display`). Compile and run from inside the folder:
   ```bash
   cd sandbox/01_sv
   ```
   ```bash
   verilator --binary -j 0 --timescale 1ns/1ps -Wall -Wno-fatal types_demo.sv --top-module types_demo
   ```
   ```bash
   ./obj_dir/Vtypes_demo
   ```
   `-Wall` turns on every lint warning and `-Wno-fatal` keeps them from stopping the build; read each warning and fix the ones that are about your code.
4. Exercise 3: create `sandbox/01_sv/counter.sv` (module `counter`, asynchronous active-low reset, enable, 8-bit count, three-block style from SV note section 3.3) and `sandbox/01_sv/counter_tb.sv` (module `counter_tb`: clock generator `always #5ns clk = ~clk;`, reset for two cycles, enable for ten cycles, print the count at every rising edge, then `$finish`). Compile both in one command and run:
   ```bash
   verilator --binary -j 0 --timescale 1ns/1ps -Wall -Wno-fatal counter.sv counter_tb.sv --top-module counter_tb
   ```
   ```bash
   ./obj_dir/Vcounter_tb
   ```
   ```bash
   cd ../..
   ```

**Check:** `types_demo` prints one line per type with the expected values; `counter_tb` prints counts 0 to 10 and the last printed count is 10.

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add SV exercises: types and counter"
```

**Report:** the two run outputs and the text of `counter.sv`.

- [ ] 1.1 done

---

### Step 1.2: Interfaces and packages

**Goal:** an interface driven with the posedge-plus-`<=` rule, and a package compiled from two files.

**Read:** SV note, sections 4 and 5.

**Do:**

1. Exercise 4: create `sandbox/01_sv/apb_if_demo.sv` containing the `apb_if` interface from SV note section 4.1 and a top module `apb_if_demo` that instantiates a clock, the interface, drives `PSEL` high for exactly one cycle from an `initial` block using `@(posedge clk); apb.PSEL <= 1'b1; @(posedge clk); apb.PSEL <= 1'b0;`, and has an `always @(posedge clk)` block containing `$display("%0t PSEL = %0d", $time, apb.PSEL);`. End with `$finish` after a few cycles.
   ```bash
   cd sandbox/01_sv
   ```
   ```bash
   verilator --binary -j 0 --timescale 1ns/1ps -Wall -Wno-fatal apb_if_demo.sv --top-module apb_if_demo
   ```
   ```bash
   ./obj_dir/Vapb_if_demo
   ```
2. Exercise 5: create `sandbox/01_sv/my_pkg.sv` and `sandbox/01_sv/pkg_tb.sv` as the note describes. The package file must come first on the command line:
   ```bash
   verilator --binary -j 0 --timescale 1ns/1ps -Wall -Wno-fatal my_pkg.sv pkg_tb.sv --top-module pkg_tb
   ```
   ```bash
   ./obj_dir/Vpkg_tb
   ```
   ```bash
   cd ../..
   ```
3. Swap the two file names in the command of item 2 and run it again, only to see the error a wrong compile order produces. Then put them back.

**Check:** in exercise 4 the monitor block prints `PSEL = 1` in exactly one line, the line one edge after the drive; exercise 5 prints `GREEN`; the swapped order in item 3 produced an error mentioning the package.

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add SV exercises: interface and package"
```

**Report:** the three outputs (including the error from item 3) and your one-sentence explanation of why `PSEL` appears high in exactly one print.

- [ ] 1.2 done

---

### Step 1.3: Procedural code, classes, randomization, data structures

**Goal:** fork/join, a randomized class (which also proves z3 works and that seeds change results), queues and associative arrays.

**Read:** SV note, sections 6 to 8.

**Do:**

1. Exercise 6 (`sandbox/01_sv/fork_demo.sv`, module `fork_demo`): compile and run as in 1.1. Then change `join_any` to `join` and run again.
2. Exercise 7 (`sandbox/01_sv/rand_demo.sv`, module `rand_demo` containing class `apb_item` from SV note section 7.4 and an `initial` block that randomizes it 20 times and prints each). Run it twice with different seeds:
   ```bash
   cd sandbox/01_sv
   ```
   ```bash
   verilator --binary -j 0 --timescale 1ns/1ps -Wall -Wno-fatal rand_demo.sv --top-module rand_demo
   ```
   ```bash
   ./obj_dir/Vrand_demo +verilator+seed+1 | tee seed1.txt
   ```
   ```bash
   ./obj_dir/Vrand_demo +verilator+seed+2 | tee seed2.txt
   ```
   ```bash
   diff seed1.txt seed2.txt | head
   ```
   ```bash
   rm seed1.txt seed2.txt
   ```
   If the build or the run complains about a solver or `z3`, go back to step 0.2 item 1.
3. Exercise 8 (`sandbox/01_sv/mem_demo.sv`, module `mem_demo`): compile and run.
   ```bash
   cd ../..
   ```

**Check:** exercise 6 prints only `B` with `join_any` and both letters with `join`; exercise 7 prints 20 lines per run, every address is word aligned and inside the range, and `diff` shows differences between the two seeds; exercise 8 prints `PASS`.

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add SV exercises: fork, randomization, data structures"
```

**Report:** the outputs. If `diff` printed nothing (the two seeds gave identical values), say so clearly: that changes how seeds are handled later.

- [ ] 1.3 done

---

### Step 1.4: Fetch the UVM library and run the UVM hello world

**Goal:** the UVM library compiles on Verilator and a one-component UVM test runs. This is the gate for everything that follows.

**Read:** toolchain note, sections 3, 4 and 6; UVM note, section 1 (what UVM is) only.

**Do:**

1. Create `scripts/get_uvm.sh` with the exact text from the toolchain note, section 3 (it clones the Accellera `uvm-core` repository at tag `2020.3.1` into `uvm/uvm-core`). Make it executable and run it:
   ```bash
   chmod +x scripts/get_uvm.sh
   ```
   ```bash
   ./scripts/get_uvm.sh
   ```
   ```bash
   ls uvm/uvm-core/src/uvm_pkg.sv uvm/uvm-core/src/uvm_macros.svh
   ```
   ```bash
   git status --short
   ```
   The status must show `scripts/get_uvm.sh` and nothing under `uvm/` (it is ignored).
2. Create `verilator/uvm_waivers.vlt` with the exact text from the toolchain note, section 4.
3. ```bash
   mkdir -p sandbox/02_uvm_hello
   ```
   Create `sandbox/02_uvm_hello/tb_hello.sv` with the hello world from the toolchain note, section 6, typed exactly as shown there: the test class `hello_test` (raises an objection, prints `UVM is alive` with `uvm_info`, drops the objection) and the module `tb_hello` whose `initial` block calls `run_test()`.
4. Build with the exact command from the toolchain note, section 6 (it is the long form of the spec's section 13 rule 8, with `UVM_HOME` pointing at `uvm/uvm-core`). Time it:
   ```bash
   export UVM_HOME=$PWD/uvm/uvm-core
   ```
   ```bash
   mkdir -p sim/build/tb_hello
   ```
   Verilator may create only the last folder of `--Mdir`, so make the parents first.
   ```bash
   time verilator --binary -j 0 --timescale 1ns/1ps -Wno-fatal --trace-fst +define+UVM_NO_DPI +incdir+$UVM_HOME/src verilator/uvm_waivers.vlt $UVM_HOME/src/uvm_pkg.sv sandbox/02_uvm_hello/tb_hello.sv --top-module tb_hello --Mdir sim/build/tb_hello -CFLAGS -I$(brew --prefix lz4)/include -LDFLAGS -L$(brew --prefix lz4)/lib
   ```
5. Run:
   ```bash
   sim/build/tb_hello/Vtb_hello +UVM_TESTNAME=hello_test
   ```
6. Run it once more without `+UVM_TESTNAME=hello_test` to see what UVM says when no test is named.

**Check:** the log of item 5 contains `UVM_INFO` with `[HELLO] UVM is alive`, then `--- UVM Report Summary ---` with `UVM_ERROR :    0` and `UVM_FATAL :    0`. Item 6 ends with a `UVM_FATAL` or `UVM_ERROR` about the missing test, which is expected. `sim/` is ignored by git, so `git status --short` shows only your new files.

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add UVM fetch script, Verilator waivers and UVM hello world"
```

**Report:** the full build output of item 4 (including the timing line that ends in `total`), the full log of item 5, and the last 10 lines of item 6.

- [ ] 1.4 done

---

### Step 1.5: Makefile and file lists

**Goal:** one `make sim` command replaces the long Verilator line forever.

**Read:** toolchain note, sections 7 and 8.

**Do:**

1. Create `$REPO/Makefile` with the exact text from the toolchain note, section 7. Recipe lines (the indented command lines under a target) must start with a tab character, not spaces; VS Code shows which when you select a line. Check with:
   ```bash
   grep -nE '^ +[^[:space:]]' Makefile
   ```
   This prints every line that starts with spaces. The four variable continuation lines of `UVM_ARGS` and `VFLAGS` (the ones ending in `uvm_pkg.sv`, `\`, `\` and `$(LZ4_PREFIX)/lib`) are expected there; no command line under `compile`, `run`, `waves`, `clean` or `vars` may appear, because those must start with a tab.
2. Create `sandbox/02_uvm_hello/tb_hello.f` containing one line: `sandbox/02_uvm_hello/tb_hello.sv` (paths in file lists are relative to `$REPO`, where `make` runs).
3. ```bash
   make compile TOP=tb_hello FLIST=sandbox/02_uvm_hello/tb_hello.f
   ```
   ```bash
   make run TOP=tb_hello TEST=hello_test FLIST=sandbox/02_uvm_hello/tb_hello.f
   ```
   ```bash
   ls sim/runs/tb_hello/hello_test/seed_1/
   ```
   ```bash
   make sim TOP=tb_hello TEST=hello_test SEED=7 FLIST=sandbox/02_uvm_hello/tb_hello.f
   ```
   ```bash
   make clean
   ```
   ```bash
   git status --short
   ```

**Check:** both runs print the hello message and the summary; `sim/runs/tb_hello/hello_test/seed_1/sim.log` exists; after `make clean`, `ls sim` prints nothing (`sim/build` and `sim/runs` are gone; the empty `sim/` folder itself stays and is ignored by git); `git status` never shows anything under `sim/`.

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add Makefile and first file list"
```

**Report:** the output of item 1 (exactly the four continuation lines named in item 1 and nothing else), of the second `make` command in item 3, and the `ls` output.

- [ ] 1.5 done

---

### Step 1.6: Waveforms

**Goal:** dump a waveform from a simulation and open it in Surfer.

**Read:** toolchain note, section 9.

**Do:**

1. Add to `sandbox/01_sv/counter_tb.sv`, inside the module, the block from the toolchain note:
   ```systemverilog
   initial begin
     if ($test$plusargs("WAVES")) begin
       $dumpfile("waves.fst");
       $dumpvars;
     end
   end
   ```
2. Create `sandbox/01_sv/counter.f` with two lines: `sandbox/01_sv/counter.sv` then `sandbox/01_sv/counter_tb.sv`.
3. ```bash
   make sim TOP=counter_tb TEST=none FLIST=sandbox/01_sv/counter.f WAVES=1 UVM=0
   ```
   `TEST=none` only names the run folder and `UVM=0` leaves the UVM library out of the build, because the module has no UVM in it.
   ```bash
   ls -la sim/runs/counter_tb/none/seed_1/
   ```
4. ```bash
   make waves TOP=counter_tb TEST=none
   ```
   Surfer opens. In the left pane click the scope `counter_tb`, then click `clk`, `rst_n`, `en` and the `count` signal of the instance to add them. Press the key that fits the view to the whole run (the toolchain note names it). Close Surfer when done.

**Check:** `waves.fst` exists in the run folder and is not empty; Surfer shows `count` stepping from 0 to 10 while `en` is high.

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add waveform dump to the counter testbench"
```

**Report:** the `ls -la` output and one sentence describing what you saw in Surfer (which signals, what `count` did).

- [ ] 1.6 done

---

### Step 1.7: Coverage probe

**Goal:** prove which covergroup constructs Verilator 5.054 supports before you design any coverage, using the probe from the toolchain note.

**Read:** toolchain note, section 11.

**Do:**

1. ```bash
   mkdir -p sandbox/03_cg_probe
   ```
   Create `sandbox/03_cg_probe/cg_probe.sv` with the exact probe code from the toolchain note (type it; it is long, and typing it teaches the covergroup syntax).
2. Create `sandbox/03_cg_probe/cg_probe.f` with the one file name.
3. ```bash
   make sim TOP=cg_probe TEST=none FLIST=sandbox/03_cg_probe/cg_probe.f COV=1 UVM=0
   ```
4. ```bash
   verilator_coverage --annotate-min 1 --report summary sim/runs/cg_probe/none/seed_1/coverage.dat
   ```

**Check:** the printed percentages match the ones the toolchain note lists for the probe, and the `verilator_coverage` summary shows a covergroup row.

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add covergroup probe"
```

**Report:** the full run output and the `verilator_coverage` output.

- [ ] 1.7 done

---

### Step 1.8: Assertion probe

**Goal:** see what a failing concurrent assertion looks like when its action block reports through UVM, and confirm a passing one is silent.

**Read:** toolchain note, section 12; SVA note, sections 1 to 3 (skim; you return to it in Phase 2).

**Do:**

1. ```bash
   mkdir -p sandbox/04_sva_probe
   ```
   Create `sandbox/04_sva_probe/sva_probe.sv` with the probe from the toolchain note, section 12, and `sandbox/04_sva_probe/sva_probe.f` listing it.
2. ```bash
   make sim TOP=sva_probe TEST=sva_probe_test FLIST=sandbox/04_sva_probe/sva_probe.f
   ```
   (Use the test name the toolchain note gives if it differs.)

**Check:** the log shows exactly one `UVM_ERROR` from the deliberately failing assertion, with the time and the label in the message, nothing from the passing assertion, and the summary line `UVM_ERROR :    1`.

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add assertion probe"
```

**Report:** the full log.

- [ ] 1.8 done

---

### Step 1.9: Read before building

**Goal:** the concepts of Phase 2 in your head before you type the first agent.

**Read:** UVM note, sections 1 to 8 (components, factory, config db, items, sequences, driver, monitor, agent, env, test, reporting). APB note, all of it.

**Do:** answer these in your own words, two or three sentences each, in your report:

1. What does `uvm_config_db` do, and what are the three things a `set` and a `get` must agree on?
2. Why does a driver call `item_done()`, and what happens if it never does?
3. In APB, what exactly is the SETUP cycle and what exactly is the completing edge?
4. Why may `PREADY` be anything while `PENABLE` is low, and what does that mean for your APB completer driver?
5. Which three signals must stay stable from SETUP to completion on a write, and who is responsible?
6. What is the difference between `is_active` and `role` in `apb_config`?

**Check:** you can answer all six without opening the notes again.

**Report:** the six answers.

- [ ] 1.9 done

---

### Step 1.10: Phase 1 pull request

**Goal:** merge the phase into `main` through a pull request, the way every later phase ends.

**Read:** git note, section on branches and pull requests.

**Do:**

1. ```bash
   git status --short
   ```
   Everything must be committed. Tick the boxes 1.1 to 1.9 in this file first and commit the tick:
   ```bash
   git add roadmap/phase1_foundations.md
   ```
   ```bash
   git commit -m "Tick Phase 1 steps"
   ```
2. ```bash
   git push -u origin feat/phase1-foundations
   ```
3. ```bash
   gh pr create --fill
   ```
4. ```bash
   gh pr view --web
   ```
   Read your own diff on GitHub once, top to bottom. This is the review habit.
5. ```bash
   gh pr merge --merge --delete-branch
   ```
6. ```bash
   git switch main
   ```
   ```bash
   git pull
   ```
   ```bash
   git log --oneline | head -5
   ```

**Check:** `git log` on `main` shows the merge commit and your Phase 1 commits; `gh pr list` prints nothing (no open pull requests).

**Report:** the pull request URL and the `git log` lines.

- [ ] 1.10 done
