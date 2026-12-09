# Phase 7: Coverage and regressions

Result when done: `docs/coverage_plan.md` lists every covergroup, coverpoint, cross and cover property of the project with the per-top exclusion list, written before the regression runs; the three covergroups are reviewed against it and confirmed free of `COVERIGN` warnings; `scripts/testlist.json` names every test of the spec section 10 on both tops with seeds and plusargs; `scripts/regress.py` builds once per configuration through the Makefile, runs the seeds four at a time, judges every run from its `sim.log` alone and writes `reports/regression_summary.md`; its parser has a self-test; `scripts/cov_report.py` turns the merged Verilator coverage of each top into `reports/coverage_summary.md` with a closure verdict per bridge top; the full seeded regression passes; functional coverage is closed on `tb_axi4l_bridge` and on `tb_ahb_bridge`, every defined bin hit or excluded with a reason; the reports and the merged `.dat` files are committed; tag `v0.6.0`.

Estimate: two weeks. Most of the wall-clock time is the simulator's, not yours: a full regression builds six binaries (three tops, with and without a define) and runs about eighty simulations, and the coverage regression builds six more.

Naming reminder: the spec (`docs/architecture.md`) section 3 fixes every name below. Phase 6 (tag `v0.5.0`) must be merged before you start: `bridge_reset_test` and `bridge_stress_test` are in the test list, and nothing here edits them. No file under `tb/apb/`, `tb/axi4l/`, `tb/ahb/`, `tb/env/`, `tb/sva/`, `tb/tests/` or `rtl/` changes in this phase. The covergroups of Phases 2, 3 and 5 are reviewed, not rewritten, and the only SystemVerilog you touch is a sabotage that `git checkout --` undoes. Everything new is Python, JSON and Markdown.

Two words you will read in every step. A **bin** is one bucket of a coverpoint (or one combination of a cross); it is **hit** when the regression counted it at least `option.at_least` times, which is once everywhere in this project. **Closed** has the exact meaning of the spec section 11: on the merged data of the seeded regression, separately for each bridge top, every bin and every cover property is hit or listed in `docs/coverage_plan.md` with a reason.

---

### Step 7.1: Branch, read, and write the coverage plan

**Goal:** start the phase branch; derive on paper why two bins cannot be hit through a bridge; write `docs/coverage_plan.md`, the list the whole phase closes against.

**Read:** toolchain note, the coverage section (how the data flows through `--coverage-user`, `coverage.dat` and `verilator_coverage`, and why reports are per covergroup type); Python note, the opening section on what the runner is for and the section on the coverage data format (what a `.dat` record contains); spec sections 11, 3.3 (the covergroup naming row), 8.2, 8.4 and 8.5 (the coverage paragraphs), 8.10 (the covers rows of the three tables) and the last sentence of section 12. Keep your own `tb/apb/apb_coverage.sv`, `tb/axi4l/axi4l_coverage.sv`, `tb/ahb/ahb_coverage.sv` and the three `tb/sva/*_sva.sv` files open while you type the plan: every bin name in the plan must be spelled as the code spells it.

**Do:**

1. ```bash
   git switch main
   ```
   ```bash
   git pull
   ```
   ```bash
   git switch -c feat/phase7-coverage-regressions
   ```
2. The paper exercise, before reading the answer in the plan below. Call E the rising edge at which an APB transfer completes (PSEL, PENABLE and PREADY all sampled high). The requester goes back to `IDLE` at E, so PSEL is low from E on, and the APB monitor counts one idle edge at every rising edge where PSEL is low (`apb_monitor.sv`, the `else if (!vif.PSEL) idle++` line). Using `rtl/axi4l_to_apb_bridge.sv`, `rtl/apb_requester.sv` and the Phase 3 driver with `bready_delay = 0`, write down what happens at E+1, E+2, E+3, E+4 and E+5, and the value of `idle_before` the monitor records for the next transfer. Then do the same for `rtl/ahb_to_apb_bridge.sv` with the pipelined driver (the next address phase already on the bus).
3. Create `docs/coverage_plan.md` (the text follows; it is long because it is the contract everything else checks against):
   ````markdown
   # Coverage plan

   This file is the coverage contract of `docs/architecture.md` section 11. It lists every covergroup, coverpoint, bin and cross of `cg_apb`, `cg_axi4l` and `cg_ahb`, every cover property of `apb_sva`, `axi4l_sva` and `ahb_sva`, the test expected to hit each one, and, written before the regression runs, every bin a testbench top cannot reach and why. `scripts/cov_report.py` carries the same exclusion list in its `EXCLUSIONS` table; the two must agree, and a change to one is a change to both in the same commit.

   ## 1. What closed means

   Closure is judged on the merged data of the seeded regression (`python3 scripts/regress.py --cov`), separately for `tb_axi4l_bridge` (`reports/merged_tb_axi4l_bridge.dat`) and `tb_ahb_bridge` (`reports/merged_tb_ahb_bridge.dat`). A top is closed when every countable bin of every covergroup instantiated on it and every cover property bound into it is either hit (count at least `option.at_least`, which is 1 everywhere in this project) or listed in section 4 with a reason. `tb_apb_unit` is the learning bench: its data is merged and reported for information and is not closed (it has no bridge, no register region and no AXI or AHB covergroup).

   Four facts about the data decide how the tables read (toolchain note, the coverage section; Python note, the section on `cov_report.py`):

   - Verilator keeps one record per covergroup type, not per instance. The per-top files are what keeps the two bridges apart; `reports/merged.dat`, the file over all tops, adds the three copies of `cg_apb` together and is informational.
   - A `bins other = default` bin is never in the denominator. The tool marks it with the bin type `default`, and `cov_report.py` skips it.
   - A cross without explicit bins has one automatic bin per combination, named from the bin names of its coverpoints in declaration order inside angle brackets, for example `<hole,okay>` for `cross cp_region, cp_err`.
   - Coverage data is written only when a run completes normally. A run killed by the wall-clock limit or ended by a fatal contributes nothing, and bug-injection runs are never merged (spec 12).

   Sanity numbers for the report: `cg_apb` has 42 countable bins (22 in coverpoints, 20 in crosses), `cg_axi4l` has 32 (22 and 10), `cg_ahb` has 32 (22 and 10); `apb_sva` has 5 cover properties, `axi4l_sva` 7, `ahb_sva` 5. A `tb_axi4l_bridge` section of the report therefore lists 74 bins and 12 covers; a `tb_ahb_bridge` section 74 bins and 10 covers.

   ## 2. Covergroups

   ### 2.1 `cg_apb` in `apb_coverage` (`tb/apb/apb_coverage.sv`)

   Sampled once per completed APB transfer by `apb_monitor` through the agent's subscriber: `cg_apb.sample(write, slverr, wait_states, strb, addr[11:0], idle_before)`. Present on all three tops: on the APB side of each bridge and on the unit bench's bus. The APB agent knows nothing about this project's registers, so the region bins are offsets inside the 4 KB window, and the exclusions of section 4 are per top rather than `ignore_bins` in the agent.

   | Coverpoint | Bins | What it proves | Hit by |
   |------------|------|----------------|--------|
   | `cp_dir` | `rd {0}`, `wr {1}` | both directions cross the bridge | every test |
   | `cp_err` | `okay {0}`, `slverr {1}` | both completer answers | `bridge_rand_test` (holes), `bridge_err_test` |
   | `cp_wait` | `zero {0}`, `one {1}`, `few {2:4}`, `many {5:16}` | wait states from none to the `MAX_APB_WAIT_STATES` bound | `bridge_wait_test` (0 to 8), `bridge_stress_test` (0 to 16) |
   | `cp_strb iff (is_write)` | `b0001`, `b0010`, `b0100`, `b1000`, `b0011`, `b1100`, `b1111`, `other = default` | every lane pattern a bridge produces | AXI top: random `WSTRB` in `bridge_rand_test`; AHB top: byte, halfword and word sizes in `bridge_rand_test` |
   | `cp_region` | `regs {000:01B}`, `hole {01C:3FF}`, `mem {400:BFF}`, `rsvd {C00:FFF}` | all four regions of the map | `bridge_rand_test` (whole window, 20 percent registers) |
   | `cp_gap` | `b2b {0}`, `one {1}`, `more {2:100}` | idle cycles between two transfers | `more`: every bridge test; `b2b` and `one`: unreachable through a bridge, section 4.1 |

   | Cross | Of | Bins | What it proves | Hit by |
   |-------|----|------|----------------|--------|
   | `x_dir_err` | `cp_dir`, `cp_err` | 4 | errored reads and errored writes | `bridge_err_test` |
   | `x_dir_wait` | `cp_dir`, `cp_wait` | 8 | waited reads and waited writes of every length | `bridge_wait_test` |
   | `x_region_err` | `cp_region`, `cp_err` | 8 | errors and successes per region | `<regs,slverr>` and `<mem,slverr>`: `bridge_stress_test` (`slverr_pct` 10 over the whole window); `<hole,okay>` and `<rsvd,okay>`: unreachable, section 4.2 |

   ### 2.2 `cg_axi4l` in `axi4l_coverage` (`tb/axi4l/axi4l_coverage.sv`)

   Sampled once per completed AXI4-Lite transaction by `axi4l_monitor`: `cg_axi4l.sample(write, resp, int'(order), strb, bready_delay, rready_delay, addr[11:0])`. Present on `tb_axi4l_bridge` only; the class is compiled on `tb_ahb_bridge` but never constructed there, so no `cg_axi4l` record exists in that top's data.

   | Coverpoint | Bins | What it proves | Hit by |
   |------------|------|----------------|--------|
   | `cp_dir` | `rd`, `wr` | both directions | every test |
   | `cp_resp` | `okay {2'b00}`, `slverr {2'b10}` | both legal AXI4-Lite responses (EXOKAY and DECERR are never generated) | `bridge_rand_test`, `bridge_err_test` |
   | `cp_order iff (is_write)` | `aw_first {0}`, `w_first {1}`, `same_cycle {2}` | AW and W in every order | `bridge_rand_test` (random delays), `bridge_b2b_test` |
   | `cp_strb iff (is_write)` | `b0001`, `b0010`, `b0100`, `b1000`, `b0011`, `b1100`, `b1111`, `other = default` | every strobe pattern the Manager drives | `bridge_rand_test` (random `WSTRB`) |
   | `cp_bready_delay iff (is_write)` | `zero {0}`, `some {1:3}` | B channel with and without back-pressure | `bridge_rand_test` |
   | `cp_rready_delay iff (!is_write)` | `zero {0}`, `some {1:3}` | R channel with and without back-pressure | `bridge_rand_test` |
   | `cp_region` | `regs`, `hole`, `mem`, `rsvd` | all four regions, seen from the AXI side | `bridge_rand_test` |

   | Cross | Of | Bins | What it proves | Hit by |
   |-------|----|------|----------------|--------|
   | `x_dir_resp` | `cp_dir`, `cp_resp` | 4 | SLVERR on reads and on writes | `bridge_err_test` |
   | `x_order_resp` | `cp_order`, `cp_resp` | 6 | an errored write in every AW/W order | `bridge_rand_test`, `bridge_err_test` |

   ### 2.3 `cg_ahb` in `ahb_coverage` (`tb/ahb/ahb_coverage.sv`)

   Sampled once per completed AHB-Lite transfer by `ahb_monitor`: `cg_ahb.sample(write, size, resp, wait_states, idle_before, addr[1:0], size != 2, addr[11:0])`. Present on `tb_ahb_bridge` only. The bin `byte_t` is spelled that way because `byte` is a SystemVerilog keyword (spec 8.5; Phase 5, step 5.6).

   | Coverpoint | Bins | What it proves | Hit by |
   |------------|------|----------------|--------|
   | `cp_dir` | `rd`, `wr` | both directions | every test |
   | `cp_size` | `byte_t {3'b000}`, `half {3'b001}`, `word {3'b010}` | all three legal sizes | `bridge_rand_test` |
   | `cp_resp` | `okay {0}`, `error {1}` | OKAY and the two-cycle ERROR | `bridge_rand_test` (holes), `bridge_err_test` |
   | `cp_wait` | `four {4}`, `five {5}`, `few {6:8}`, `many {9:24}` | the bridge's minimum of 4 wait states, the extra ERROR cycle, APB wait states on top | `four`: every test; `five`: `bridge_rand_test` (an ERROR adds one); `few`, `many`: `bridge_wait_test` |
   | `cp_gap` | `b2b {0}`, `one {1}`, `more {2:100}` | pipelined back to back, one idle accepting edge, longer gaps | `b2b`: `ahb_pipeline_test`, `bridge_b2b_test`; `one`: non-pipelined tests with `idle_cycles = 0`; `more`: non-pipelined tests |
   | `cp_lane iff (narrow)` | `l0`, `l1`, `l2`, `l3` | byte and halfword transfers on every lane | `bridge_rand_test` |
   | `cp_region` | `regs`, `hole`, `mem`, `rsvd` | all four regions, seen from the AHB side | `bridge_rand_test` |

   | Cross | Of | Bins | What it proves | Hit by |
   |-------|----|------|----------------|--------|
   | `x_dir_resp` | `cp_dir`, `cp_resp` | 4 | ERROR on reads and on writes | `bridge_err_test` |
   | `x_size_dir` | `cp_size`, `cp_dir` | 6 | every size in both directions | `bridge_rand_test` |

   ## 3. Cover properties

   Counted with `--coverage-user`; one record per instance, under the checker module's name.

   ### 3.1 `apb_sva` (bound into the `apb_requester` of both bridges; a direct instance in `tb_apb_unit`)

   | Label | Situation | Hit by |
   |-------|-----------|--------|
   | `c_apb_write_zero_wait` | a write completes with no wait state | every bridge test |
   | `c_apb_read_waited` | a read completes after at least one wait state | `bridge_wait_test` |
   | `c_apb_slverr` | a completion with PSLVERR | `bridge_rand_test` (holes) |
   | `c_apb_back_to_back` | a SETUP cycle in the cycle right after a completing cycle | unreachable through a bridge, section 4.1 |
   | `c_apb_pready_high_in_setup` | PREADY high while PENABLE is low | `bridge_wait_test` (`pready_idle_random`) |

   ### 3.2 `axi4l_sva` (bound into `axi4l_to_apb_bridge`)

   | Label | Situation | Hit by |
   |-------|-----------|--------|
   | `c_axi_aw_before_w` | AW handshake with W still outstanding | `bridge_rand_test` |
   | `c_axi_w_before_aw` | W handshake with AW still outstanding | `bridge_rand_test` |
   | `c_axi_same_cycle` | AW and W handshake at the same edge | `bridge_rand_test`, `bridge_b2b_test` |
   | `c_axi_bready_backpressure` | BVALID held while BREADY is low, then accepted | `bridge_rand_test` |
   | `c_axi_rready_backpressure` | RVALID held while RREADY is low, then accepted | `bridge_rand_test` |
   | `c_axi_slverr_b` | a B handshake with SLVERR | `bridge_rand_test` (holes) |
   | `c_axi_slverr_r` | an R handshake with SLVERR | `bridge_rand_test` (holes) |

   ### 3.3 `ahb_sva` (bound into `ahb_to_apb_bridge`)

   | Label | Situation | Hit by |
   |-------|-----------|--------|
   | `c_ahb_back_to_back` | an address phase accepted at the edge that completes a data phase | `ahb_pipeline_test`, `bridge_b2b_test` |
   | `c_ahb_wait_states` | a data phase with HREADYOUT low | every test |
   | `c_ahb_error` | the two-cycle ERROR response | `bridge_rand_test` (holes) |
   | `c_ahb_byte` | a byte transfer accepted | `bridge_rand_test` |
   | `c_ahb_halfword` | a halfword transfer accepted | `bridge_rand_test` |

   ## 4. Exclusions

   ### 4.1 Back-to-back and one-cycle gaps through a bridge

   Call E the completing edge of an APB transfer (PSEL, PENABLE and PREADY sampled high). `apb_requester` returns to `IDLE` at E, so PSEL is low from E on, and `apb_monitor` counts one idle edge at every rising edge with PSEL low.

   Through `axi4l_to_apb_bridge`, with the Manager driver's fastest shape (`bready_delay = 0`, so BREADY is already high; AW and W of the next transaction in the same cycle):

   - E+1: the bridge samples `rsp_valid` and enters `W_RESP` (or `R_DATA`). Idle count 1.
   - E+2: the earliest B (or R) handshake; the bridge returns to `IDLE` and clears the capture flags. Idle count 2.
   - E+3: the earliest AW and W (or AR) handshake, because the READYs are high only in `IDLE` with the flags clear. Idle count 3.
   - E+4: `req_valid` was high during the cycle before this edge; the requester enters `SETUP`. Idle count 4.
   - E+5: the monitor sees the SETUP cycle and records `idle_before = 4`.

   Through `ahb_to_apb_bridge` with the pipelined driver (the next address phase already on the bus): E+1 the bridge enters `DONE`; E+2 the data phase completes and the next address phase is accepted (`REQ`); E+3 the requester enters `SETUP`; E+4 the monitor records `idle_before = 3`.

   So the smallest gap is 4 idle cycles on the AXI top and 3 on the AHB top: the bins `cg_apb.cp_gap.b2b` and `cg_apb.cp_gap.one` cannot be hit on either bridge top, and `c_apb_back_to_back`, which asks for a SETUP cycle in the very cycle after a completing cycle, cannot either. All three are reachable on `tb_apb_unit`, where `apb_requester_driver` with `idle_cycles = 0` starts the next SETUP in the cycle after completion, which is why they stay normal bins in the agent. The spec section 11 table lists all three exclusions; the cycle count above is the reason for `cp_gap.one`.

   ### 4.2 Unmapped regions never answer OKAY

   `bridge_apb_model.is_mapped` returns 0 for offsets `0x01C` to `0x3FF` and `0xC00` to `0xFFF`, `err_on_unmapped` is 1 in every bridge test (no test changes it), and `apb_mem_completer` in the passive test answers every non-memory offset with PSLVERR as well. An APB transfer in the hole or reserved region therefore always completes with PSLVERR on a bridge top, and the tuples `<hole,okay>` and `<rsvd,okay>` of `cg_apb.x_region_err` cannot occur there. On `tb_apb_unit` with `USE_UVM_COMPLETER` the plain model maps every address, so there they are reachable: another reason the exclusions are per top.

   ### 4.3 The default bin

   `cg_apb.cp_strb.other` and `cg_axi4l.cp_strb.other` are `default` bins: never in the denominator, so they need no exclusion. On `tb_ahb_bridge` the APB one is also unreachable (the sizes produce only the seven listed patterns), as the spec section 11 table says; on `tb_axi4l_bridge` it collects the nine `WSTRB` patterns not listed, `4'b0000` and `4'b0101` among them.

   ### 4.4 The list

   | Top | Item | Bin | Reason |
   |-----|------|-----|--------|
   | `tb_axi4l_bridge` | `cg_apb.cp_gap` | `b2b` | 4.1: the shortest gap through the AXI bridge is 4 idle cycles |
   | `tb_axi4l_bridge` | `cg_apb.cp_gap` | `one` | 4.1: same |
   | `tb_axi4l_bridge` | `cg_apb.x_region_err` | `<hole,okay>` | 4.2 |
   | `tb_axi4l_bridge` | `cg_apb.x_region_err` | `<rsvd,okay>` | 4.2 |
   | `tb_axi4l_bridge` | `apb_sva` | `c_apb_back_to_back` | 4.1 |
   | `tb_ahb_bridge` | `cg_apb.cp_gap` | `b2b` | 4.1: the shortest gap through the AHB bridge is 3 idle cycles |
   | `tb_ahb_bridge` | `cg_apb.cp_gap` | `one` | 4.1: same |
   | `tb_ahb_bridge` | `cg_apb.x_region_err` | `<hole,okay>` | 4.2 |
   | `tb_ahb_bridge` | `cg_apb.x_region_err` | `<rsvd,okay>` | 4.2 |
   | `tb_ahb_bridge` | `apb_sva` | `c_apb_back_to_back` | 4.1 |

   Five exclusions per bridge top. Nothing of `cg_axi4l`, `cg_ahb`, `axi4l_sva` or `ahb_sva` is excluded: every one of their bins is reachable with the tests of spec section 10.

   ## 5. Holes to watch for after the first coverage regression

   - `cg_apb.x_region_err.<regs,slverr>` needs register-region traffic with `slverr_pct` above 0; only `bridge_stress_test` provides it. If it is open, add `"+slverr_pct=20"` to the `bridge_b2b_test` entries of `scripts/testlist.json` (whole window, 20 percent registers, nothing in spec 10 forbids errors there).
   - Any single bin with a small probability per run (a strobe pattern, an AW/W order with an error) is a seed-count problem: raise `seeds` for the test that produces it.
   - If `cg_apb.cp_gap.one` is hit on a bridge top, the derivation in 4.1 is wrong for your RTL: remove its two rows here and in `EXCLUSIONS`, rerun that test and seed by hand with `make run TOP=<top> TEST=<test> SEED=<seed> VERB=UVM_HIGH` (the runner's logs are at UVM_MEDIUM and carry no `APB_MON` lines) and report the `APB_MON` line with `idle=1`.

   ## 6. How to regenerate

   ```bash
   python3 scripts/regress.py --cov --jobs 4
   ```

   ```bash
   verilator_coverage --filter-type covergroup --report hier reports/merged_tb_axi4l_bridge.dat
   ```

   ```bash
   verilator_coverage --filter-type user --report hier reports/merged_tb_ahb_bridge.dat
   ```

   The first command writes `reports/merged.dat`, one `reports/merged_<top>.dat` per top, `reports/regression_summary.md` and, through `scripts/cov_report.py`, `reports/coverage_summary.md`. The other two print the tool's own numbers, which the report's rows must equal.
   ````
4. Verify the plan against the code. Each count must match the plan's tables:
   ```bash
   grep -c "coverpoint" tb/apb/apb_coverage.sv tb/axi4l/axi4l_coverage.sv tb/ahb/ahb_coverage.sv
   ```
   ```bash
   grep -c "cross" tb/apb/apb_coverage.sv tb/axi4l/axi4l_coverage.sv tb/ahb/ahb_coverage.sv
   ```
   ```bash
   grep -c "cover property" tb/sva/apb_sva.sv tb/sva/axi4l_sva.sv tb/sva/ahb_sva.sv
   ```
   Then read each `bins` line of the three coverage files against section 2 of the plan, bin name by bin name, and each `c_` label of the three checkers against section 3.

**Check:** `git branch --show-current` prints `feat/phase7-coverage-regressions`; your paper derivation of item 2 gives `idle_before = 4` for the AXI bridge and 3 for the AHB bridge (if you got a different number, find which edge you skipped before reading the plan's 4.1 again); the three greps print `6 7 7`, `3 2 2` and `5 7 5` (one number per file); every bin name in the plan appears in the code with the same spelling, `byte_t` included.

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add the coverage plan with per-top exclusions"
```

**Report:** your edge-by-edge derivation for both bridges, the three grep outputs, and one sentence: why are the exclusions per top instead of `ignore_bins` inside `apb_coverage`?

- [ ] 7.1 done

---

### Step 7.2: Review the three covergroups against the plan, and prove the build has no COVERIGN

**Goal:** confirm that every bin the plan lists exists in the code with the exact spelling, that the covergroups use only the constructs of the spec section 13 rule 4, that a coverage build prints no `COVERIGN` warning for any top, and learn how Verilator spells covergroup types, bins and cross tuples in the data, because `cov_report.py` in step 7.4 must match that spelling.

**Read:** spec section 13 rule 4; toolchain note, section 11.1 (the COVERIGN sentence of the probe), the COVERIGN row of the section 13 table and pitfall 13 (a COVERIGN warning means that construct is parsed but not counted; with `-Wno-fatal` the build still succeeds and the bin simply never appears); Phase 2 step 2.10, Phase 3 step 3.6 and Phase 5 step 5.6, the three places the covergroups were typed.

**Do:**

1. Open `tb/apb/apb_coverage.sv` next to section 2.1 of the plan and check line by line: six coverpoints with the bins listed, `iff (is_write)` on `cp_strb` only, `bins other = default` in `cp_strb` only, three crosses of labels, `cg_apb = new();` in the constructor and nowhere else. Then `tb/axi4l/axi4l_coverage.sv` against 2.2 (seven coverpoints, `iff` on `cp_order`, `cp_strb`, `cp_bready_delay` and `cp_rready_delay`, two crosses) and `tb/ahb/ahb_coverage.sv` against 2.3 (seven coverpoints, `iff (narrow)` on `cp_lane`, two crosses). No edit is expected: the Phase 2, 3 and 5 files contain every bin the spec names, `byte_t` included. If a bin is missing or misspelled in your copy, add or fix that one line exactly as the step that introduced the file prints it, and note the fix in the report.
2. `option.per_instance = 1` appears in all three covergroups. Verilator parses it and ignores it (toolchain note), so every report is per covergroup type. It stays, because the classes are written to be reusable on simulators that honor it; nothing in this project reads per-instance data.
3. A coverage build of each top, with the build output saved so that it can be searched. `sim/` is ignored by git:
   ```bash
   mkdir -p sim
   ```
   ```bash
   make compile TOP=tb_apb_unit COV=1 2>&1 | tee sim/compile_tb_apb_unit_cov.txt
   ```
   ```bash
   make compile TOP=tb_axi4l_bridge COV=1 2>&1 | tee sim/compile_tb_axi4l_bridge_cov.txt
   ```
   ```bash
   make compile TOP=tb_ahb_bridge COV=1 2>&1 | tee sim/compile_tb_ahb_bridge_cov.txt
   ```
   ```bash
   grep -c "COVERIGN" sim/compile_tb_apb_unit_cov.txt sim/compile_tb_axi4l_bridge_cov.txt sim/compile_tb_ahb_bridge_cov.txt
   ```
   The build directories are `sim/build/tb_apb_unit_cov/`, `sim/build/tb_axi4l_bridge_cov/` and `sim/build/tb_ahb_bridge_cov/`: the same keys the Python runner computes for a coverage build without defines, so the runner's `make compile` in step 7.4 refreshes these directories instead of creating new ones.
4. One coverage run on each bridge top, to see the data's spelling. `make run` reuses the binaries of item 3:
   ```bash
   make run TOP=tb_axi4l_bridge TEST=bridge_rand_test SEED=4 COV=1 PLUSARGS="+n_items=300"
   ```
   ```bash
   make run TOP=tb_ahb_bridge TEST=bridge_rand_test SEED=4 COV=1 PLUSARGS="+n_items=300"
   ```
   ```bash
   grep -a -c "v_covergroup" sim/runs/tb_axi4l_bridge/bridge_rand_test/seed_4/coverage.dat
   ```
   `grep -a` is needed because the file carries raw separator bytes between the fields of each record (Python note, the section on the coverage data format). A count above zero proves that `--coverage-user` published the covergroup bins, which the research left unverified; zero means the Makefile's `COV` branch is wrong, and that is a report, not something to patch in the runner.
   ```bash
   grep -a -o "v_covergroup/[A-Za-z0-9_:.]*" sim/runs/tb_axi4l_bridge/bridge_rand_test/seed_4/coverage.dat | sort -u
   ```
   This prints the covergroup type names as Verilator spells them, probably `apb_pkg::apb_coverage::cg_apb` and `axi4l_pkg::axi4l_coverage::cg_axi4l`. Whatever the exact spelling, `cov_report.py` uses only the text after the last `::`.
   ```bash
   grep -a -m1 "v_covergroup" sim/runs/tb_axi4l_bridge/bridge_rand_test/seed_4/coverage.dat | tr '\001\002' '\n='
   ```
   One record, one `key=value` per line. `cov_report.py` (step 7.4) reads the keys `page`, `h`, `B` (bin name), `Bt` (bin type, present only on `default` and `ignore_bins` bins), `C` (set on cross bins), `s` (`at_least`) and `w` (weight); if your record spells one of them differently, use your spelling in the script's `keys.get(...)` calls when you type it and say so in the report.
   ```bash
   verilator_coverage --filter-type covergroup --report hier sim/runs/tb_axi4l_bridge/bridge_rand_test/seed_4/coverage.dat
   ```
   Read the `Covergroup Coverage Summary:` block. There is one row per covergroup, one per coverpoint or cross, and one per bin, each as `<percent> (<hit>/<total>)`. Find the rows of `x_region_err`: the cross bins are spelled `<regs,okay>`, `<hole,slverr>` and so on, the bin names of `cp_region` and `cp_err` in declaration order inside angle brackets. Copy the exact spelling of `<hole,okay>` and `<rsvd,okay>` into your notes; step 7.4 types them into `EXCLUSIONS`. Also find `cp_strb`: its `other` bin has no row, because a default bin is not countable, and the `cp_strb` row says `(x/7)`.
   ```bash
   verilator_coverage --filter-type covergroup --report hier sim/runs/tb_ahb_bridge/bridge_rand_test/seed_4/coverage.dat
   ```
   On this top there is no `cg_axi4l` row at all (the class is compiled but never constructed), `cg_ahb.cp_size.byte_t` is spelled as the code spells it, and `cg_apb.cp_gap.b2b` and `.one` show `0.0% (0/1)`.
   ```bash
   verilator_coverage --filter-type user --report hier sim/runs/tb_ahb_bridge/bridge_rand_test/seed_4/coverage.dat
   ```
   The cover properties appear under their instance paths, `tb_ahb_bridge.u_dut.u_apb_requester.u_apb_sva` and `tb_ahb_bridge.u_dut.u_ahb_sva`, one `user` row each with `(hit/total)` over that instance's covers.

**Check:** item 1 found every bin of the plan in the code; the grep of item 3 prints `0` for all three files (a nonzero count means a construct outside rule 4 crept in: find the line Verilator names and compare it with the Phase 2, 3 or 5 text); the `v_covergroup` count of item 4 is above zero; the hier report of the AXI run shows the `cg_apb` row with 42 bins in its total (`(.../42)`), the `cg_axi4l` row with 32, and the AHB run shows `cg_apb` with 42 and `cg_ahb` with 32; you wrote down the spelling of the `x_region_err` tuples.

**Commit:** nothing to commit when item 1 needed no fix (the build outputs live under `sim/`, which git ignores). If you fixed a bin, commit that file with the message `Fix a coverage bin against the coverage plan` and say so in the report. Tick the box either way.

**Report:** the three `grep -c COVERIGN` numbers, the `grep -a -c` count, the `sort -u` list of covergroup type names, the `x_region_err` rows of the AXI hier report, and the `cg_apb` and `cg_ahb` group rows of the AHB report.

- [ ] 7.2 done

---

### Step 7.3: The test list, the Python runner, its self-test, and the first seeded regression

**Goal:** `scripts/testlist.json` with every test of the spec section 10 on both tops; `scripts/regress.py` and `scripts/test_parse_log.py` typed from the Python note; the parser proven right by its self-test and proven to fail when broken; the runner proven to report a failing run as `FAIL`; the whole list passing four simulations at a time, with `reports/regression_summary.md` to read.

**Read:** the Python note, everything except its section on `cov_report.py`, which is for step 7.4: what the runner is for, the Python lesson, the two input files, how the runner is designed, the complete runner, the self-test and the day-to-day commands. The Python lesson is sized to these scripts; do its three small exercises before typing the runner, so that the runner's lines mean something when you type them. Spec sections 8.9 (the run contract), 10 and 13 rules 8 and 9 (the build and run lines the runner reproduces through the Makefile).

**Do:**

1. Which Python you have:
   ```bash
   which python3
   ```
   ```bash
   python3 --version
   ```
   The scripts need 3.9 or newer. Apple's `/usr/bin/python3` is 3.9.6 and works; Homebrew's (installed in Phase 0, under `/opt/homebrew/bin`) is newer and is the one to use so that every error message comes from one interpreter. If `which` prints `/usr/bin/python3`, open a new Terminal window; if it still does, go back to the toolchain note's Homebrew Python section.
2. The three exercises of the Python note's Python lesson, in a committed sandbox folder:
   ```bash
   mkdir -p sandbox/python
   ```
   Create `sandbox/python/hello.py` exactly as the lesson's first example shows and run it:
   ```bash
   python3 sandbox/python/hello.py
   ```
   Create `sandbox/python/pool.py` with the lesson's thread-pool snippet and run it; the eight results appear in two bursts of four, which is what `--jobs 4` will do with simulations:
   ```bash
   python3 sandbox/python/pool.py
   ```
   Create `sandbox/python/regex.py` with the lesson's regular-expression snippet plus the extra `print` line its "Try it" paragraph tells you to add, and run it; the extra line must print a list with exactly one element, because `^UVM_(?:ERROR|FATAL)\s[^:]` matches a message line and not a summary line:
   ```bash
   python3 sandbox/python/regex.py
   ```
3. Create `scripts/testlist.json`. One entry per (top, test) of the spec section 10; the same test name appears once per bridge top, and the run directory `sim/runs/<top>/<test>/seed_<N>/` keeps them apart. The plusargs follow the spec: register tests with `+slverr_pct=0` (they also force it themselves), the wait tests with `+max_wait=8`, the stress tests with `+max_wait=16`, the passive test with its define. A define selects a separate build, so the three `USE_` entries each cost one more build. JSON allows no comments and no trailing comma after the last element of a list; a mistake there is reported by Python with a line and column number:
   ```json
   {
     "_comment": "Regression list for scripts/regress.py: one entry per (top, test) of docs/architecture.md section 10. name = the UVM test class (+UVM_TESTNAME); top = the testbench top, which selects flist/<top>.f and the build; seeds = how many random seeds the runner draws (it records every one in sim/runs/results.json and in the report) or a list of exact seeds; plusargs = run-time knobs the base test reads with $value$plusargs; defines = compile-time macros, each one selecting a separate build; expect = the verdict every run must get. JSON has no comments, so notes live in _comment keys.",
     "tests": [
       {"name": "apb_smoke_test",           "top": "tb_apb_unit",     "seeds": 1, "plusargs": [],                                                                          "defines": [],                    "expect": "PASS"},
       {"name": "apb_rand_test",            "top": "tb_apb_unit",     "seeds": 3, "plusargs": ["+n_items=200"],                                                            "defines": [],                    "expect": "PASS"},
       {"name": "apb_agent_pair_test",      "top": "tb_apb_unit",     "seeds": 3, "plusargs": ["+n_items=200", "+max_wait=8", "+pready_idle_random=1", "+slverr_pct=20"],  "defines": ["USE_UVM_COMPLETER"], "expect": "PASS"},

       {"name": "bridge_smoke_test",        "top": "tb_axi4l_bridge", "seeds": 1, "plusargs": [],                                                                          "defines": [],                    "expect": "PASS"},
       {"name": "bridge_rand_test",         "top": "tb_axi4l_bridge", "seeds": 5, "plusargs": ["+n_items=300"],                                                            "defines": [],                    "expect": "PASS"},
       {"name": "bridge_wait_test",         "top": "tb_axi4l_bridge", "seeds": 5, "plusargs": ["+n_items=300", "+max_wait=8"],                                             "defines": [],                    "expect": "PASS"},
       {"name": "bridge_err_test",          "top": "tb_axi4l_bridge", "seeds": 5, "plusargs": ["+n_items=300", "+slverr_pct=20"],                                          "defines": [],                    "expect": "PASS"},
       {"name": "bridge_b2b_test",          "top": "tb_axi4l_bridge", "seeds": 3, "plusargs": ["+n_items=300"],                                                            "defines": [],                    "expect": "PASS"},
       {"name": "bridge_reset_test",        "top": "tb_axi4l_bridge", "seeds": 5, "plusargs": ["+n_items=300"],                                                            "defines": [],                    "expect": "PASS"},
       {"name": "bridge_reg_hw_reset_test", "top": "tb_axi4l_bridge", "seeds": 1, "plusargs": ["+slverr_pct=0"],                                                           "defines": [],                    "expect": "PASS"},
       {"name": "bridge_reg_bitbash_test",  "top": "tb_axi4l_bridge", "seeds": 1, "plusargs": ["+slverr_pct=0"],                                                           "defines": [],                    "expect": "PASS"},
       {"name": "bridge_reg_access_test",   "top": "tb_axi4l_bridge", "seeds": 2, "plusargs": ["+slverr_pct=0"],                                                           "defines": [],                    "expect": "PASS"},
       {"name": "bridge_passive_apb_test",  "top": "tb_axi4l_bridge", "seeds": 2, "plusargs": ["+n_items=300"],                                                            "defines": ["USE_RTL_COMPLETER"], "expect": "PASS"},
       {"name": "bridge_stress_test",       "top": "tb_axi4l_bridge", "seeds": 3, "plusargs": ["+n_items=1000", "+max_wait=16", "+slverr_pct=10", "+pready_idle_random=1"], "defines": [],                    "expect": "PASS"},

       {"name": "bridge_smoke_test",        "top": "tb_ahb_bridge",   "seeds": 1, "plusargs": [],                                                                          "defines": [],                    "expect": "PASS"},
       {"name": "bridge_rand_test",         "top": "tb_ahb_bridge",   "seeds": 5, "plusargs": ["+n_items=300"],                                                            "defines": [],                    "expect": "PASS"},
       {"name": "bridge_wait_test",         "top": "tb_ahb_bridge",   "seeds": 5, "plusargs": ["+n_items=300", "+max_wait=8"],                                             "defines": [],                    "expect": "PASS"},
       {"name": "bridge_err_test",          "top": "tb_ahb_bridge",   "seeds": 5, "plusargs": ["+n_items=300", "+slverr_pct=20"],                                          "defines": [],                    "expect": "PASS"},
       {"name": "bridge_b2b_test",          "top": "tb_ahb_bridge",   "seeds": 3, "plusargs": ["+n_items=300"],                                                            "defines": [],                    "expect": "PASS"},
       {"name": "bridge_reset_test",        "top": "tb_ahb_bridge",   "seeds": 5, "plusargs": ["+n_items=300"],                                                            "defines": [],                    "expect": "PASS"},
       {"name": "bridge_reg_hw_reset_test", "top": "tb_ahb_bridge",   "seeds": 1, "plusargs": ["+slverr_pct=0"],                                                           "defines": [],                    "expect": "PASS"},
       {"name": "bridge_reg_bitbash_test",  "top": "tb_ahb_bridge",   "seeds": 1, "plusargs": ["+slverr_pct=0"],                                                           "defines": [],                    "expect": "PASS"},
       {"name": "bridge_reg_access_test",   "top": "tb_ahb_bridge",   "seeds": 2, "plusargs": ["+slverr_pct=0"],                                                           "defines": [],                    "expect": "PASS"},
       {"name": "bridge_passive_apb_test",  "top": "tb_ahb_bridge",   "seeds": 2, "plusargs": ["+n_items=300"],                                                            "defines": ["USE_RTL_COMPLETER"], "expect": "PASS"},
       {"name": "bridge_stress_test",       "top": "tb_ahb_bridge",   "seeds": 3, "plusargs": ["+n_items=1000", "+max_wait=16", "+slverr_pct=10", "+pready_idle_random=1"], "defines": [],                    "expect": "PASS"},
       {"name": "ahb_pipeline_test",        "top": "tb_ahb_bridge",   "seeds": 5, "plusargs": ["+n_items=300", "+max_wait=4"],                                             "defines": [],                    "expect": "PASS"}
     ]
   }
   ```
   Why these knobs reach the tests: the base test reads every plusarg after a derived test has set its own defaults (`bridge_wait_test` sets `max_wait = 8` and then calls `super.build_phase`, which reads `+max_wait=`), so a plusarg in this list wins over a test's default, and a plusarg equal to the default changes nothing. The register tests are the one exception: they force `slverr_pct` to 0 after the plusargs are read (spec 7.2), so `+slverr_pct=0` there only documents the rule. The stress entries carry the three stress knobs explicitly even if `bridge_stress_test` sets them itself: the list should say what each run does without opening the test.
4. Create `scripts/regress.py` by typing the complete script from the Python note's section "scripts/regress.py, complete", exactly as printed there (about 350 lines, eight numbered sections). Read each comment as you type it. Two things to know while typing: the `build()` function's command list is the whole contract with the Makefile (`make compile TOP=... KEY=... DEFINES=... COV=...`), and `parse_log()` and `verdict()` in section 1 are the only place the pass/fail rules live. Then:
   ```bash
   python3 scripts/regress.py --help
   ```
   A syntax error prints a traceback with the line number; `--help` prints the options list when the file parses.
5. Create `scripts/test_parse_log.py` by typing the self-test from the Python note's section on the self-test for `parse_log`, exactly. Run it from the repository root:
   ```bash
   python3 -m unittest -v scripts/test_parse_log.py
   ```
   The output ends with `Ran 5 tests` and `OK`. A failing method prints its name, the line and the two values that differed; the usual cause is a regex typed with a character missing, so compare the five `RE_` lines of `regress.py` with the note character by character. Importing the runner created `scripts/__pycache__/`; `.gitignore` already lists `__pycache__/`, which `git status --short` confirms by not showing it.
6. See every command the runner would issue without running anything:
   ```bash
   python3 scripts/regress.py --dry-run 2>&1 | tee sim/dry_run.txt
   ```
   ```bash
   grep -c "BUILD" sim/dry_run.txt
   ```
   ```bash
   grep -c "DRY " sim/dry_run.txt
   ```
   Six builds (three tops, each once without and once with its define) and 78 runs (7 on `tb_apb_unit`, 33 on `tb_axi4l_bridge`, 38 on `tb_ahb_bridge`). Open one `BUILD` line and one `RUN` line and match them against the spec section 13 rules 8 and 9: the build goes through `make compile` with `TOP`, `KEY`, `DEFINES` and `COV`, the run is `<your repository>/sim/build/<key>/V<top> +UVM_TESTNAME=<test> +verilator+seed+<seed> <plusargs>` (an absolute path, because the runner starts the binary from inside the run directory); the `DRY` line of each run names its top, test and seed. The same command is written into each run directory's `cmd.txt` by the dry run; look at one:
   ```bash
   cat sim/runs/tb_axi4l_bridge/bridge_stress_test/seed_*/cmd.txt
   ```
7. First light, one real run through the runner:
   ```bash
   python3 scripts/regress.py --top tb_apb_unit --test apb_smoke_test --seeds 1
   ```
   ```bash
   echo $?
   ```
   The runner builds `tb_apb_unit` (minutes; the time of Phase 1 step 1.4 is a good guess), runs one seed, prints a verdict line reading `PASS     tb_apb_unit      apb_smoke_test ...` after the time stamp and `INFO`, writes `reports/regression_summary.md` and `sim/runs/results.json`, and exits with status 0. Open the report: one row, with the seed the runner drew and a re-run command in the last column.
8. Commit the scripts and the exercises. The reports are committed in step 7.5, from the final full run, so they are not added here:
   ```bash
   git add scripts/testlist.json scripts/regress.py scripts/test_parse_log.py sandbox/python
   ```
   ```bash
   git commit -m "Add the test list, the regression runner and its parser self-test"
   ```
9. See the self-test fail. In `scripts/regress.py` change the line
   ```python
   RE_BANNER = re.compile(r"^=== TEST (PASSED|FAILED) ===$", re.M)
   ```
   to
   ```python
   RE_BANNER = re.compile(r"^=== TEST (PASSED|FAILED) ===$")
   ```
   so that `^` and `$` match only the start and the end of the whole log instead of each line. Run the self-test:
   ```bash
   python3 -m unittest -v scripts/test_parse_log.py
   ```
   `test_clean_pass` and `test_error_with_id` fail (the banner is no longer found: `None != 'PASSED'` in the first, `None != 'FAILED'` in the second), and the last line reads `FAILED (failures=2)`. This is the mistake the self-test exists for: without `re.M` every real log would be judged `FAIL` for a missing banner. Undo and rerun:
   ```bash
   git checkout -- scripts/regress.py
   ```
   ```bash
   python3 -m unittest -v scripts/test_parse_log.py
   ```
10. See the runner report a failing simulation. Break the shared requester the way Phase 3 step 3.11 did: in `rtl/apb_requester.sv` change
    ```systemverilog
        PENABLE = (state == ACCESS);
    ```
    to
    ```systemverilog
        PENABLE = (state != IDLE);
    ```
    and run one seed of the smoke test through the runner (it rebuilds the top, because the RTL changed):
    ```bash
    python3 scripts/regress.py --top tb_axi4l_bridge --test bridge_smoke_test --seed 1
    ```
    ```bash
    echo $?
    ```
    The run ends without a banner, as it did in Phase 3: either stopped by the quit count of ten errors (`a_axi_bounded_write` fails at every edge once the response is overdue) or with `UVM_FATAL ... [PH_TIMEOUT]`; the runner's verdict line reads `FAIL` after the time stamp, the exit status is 1, and `reports/regression_summary.md` shows the row with a `UVM_ERROR` count above zero (and a `UVM_FATAL` count of 1 when it timed out). Open the log the row points at and find what the parser saw:
    ```bash
    grep -n "APB_SVA\|PH_TIMEOUT\|=== TEST\|UVM_ERROR :\|UVM_FATAL :" sim/runs/tb_axi4l_bridge/bridge_smoke_test/seed_1/sim.log
    ```
    Up to three things make this run a `FAIL`, and any one of them would be enough: `UVM_ERROR` message lines with the id `APB_SVA`, a `UVM_FATAL` count of 1 in the summary when the run timed out, and no `=== TEST PASSED ===` line. Undo, rerun, and watch the same row turn into `PASS`:
    ```bash
    git checkout -- rtl/apb_requester.sv
    ```
    ```bash
    python3 scripts/regress.py --top tb_axi4l_bridge --test bridge_smoke_test --seed 1
    ```
    ```bash
    echo $?
    ```
11. The whole list, four simulations at a time. Expect well over an hour the first time: five more builds, then 78 runs. Leave the Mac alone while it runs, or lower `--jobs` if it becomes sluggish:
    ```bash
    python3 scripts/regress.py --jobs 4
    ```
    ```bash
    echo $?
    ```
    ```bash
    head -5 reports/regression_summary.md
    ```
    ```bash
    grep -c "| PASS |" reports/regression_summary.md
    ```
    ```bash
    grep -v "| PASS |" reports/regression_summary.md
    ```
    The header line says `78 runs, 78 as expected, 0 not`, the count is 78, and the last command prints only the header and the two table-heading lines. If a row is `FAIL` or `TIMEOUT`, copy its re-run command from the last column, run it, and debug that seed with `ROADMAP.md` section 6; a failure in a Phase 6 test under a seed you never ran before is a real finding, not a runner problem. Fix the cause, then run the whole list again.

The verdict rules, so that you can defend every row of the report (Python note, the section on judging a run; spec 8.9):

| Verdict | When |
|---------|------|
| `PASS` | the UVM summary was found with `UVM_ERROR :    0` and `UVM_FATAL :    0`, there is no `UVM_ERROR` or `UVM_FATAL` message line, there is no `%Error` line from Verilator, and the banner `=== TEST PASSED ===` is present |
| `FAIL` | anything else, including a log with no summary (the simulation died early) and a log whose summary is clean but whose banner is missing (the quit count stopped the run before `report_phase`) |
| `TIMEOUT` | the wall-clock limit (1800 s unless `--timeout` says otherwise) killed the simulator and everything it started |

The exit status of the simulator is never consulted. A `UVM_FATAL` ends the simulation through `$finish`, which is a normal end as far as the operating system knows, so the exit status is 0 for a run that failed badly. Only the log says what happened. The runner's own exit status is a different thing: 0 when every row got its expected verdict, 1 when any did not, 2 when it could not even start (no matching entry, a failed build); that is what `echo $?` printed.

**Check:** the three exercises of item 2 printed what the note says (the regex exercise printed a one-element list); item 5 ended with `Ran 5 tests` and `OK`; item 6 printed `6` and `78`; item 7 printed a `PASS` line and status 0; item 9 showed `FAILED (failures=2)` and then `OK` again; item 10 showed a `FAIL` line with status 1 and then a `PASS` line with status 0, and `git status --short` shows nothing under `rtl/` or `scripts/`; item 11 ended with `78 runs, 78 as expected, 0 not`, status 0, and `reports/regression_summary.md` has 78 `PASS` rows.

**Commit:** item 8 already committed the scripts; the sabotages left no change. If item 11 made you fix a test or the RTL, commit that fix on its own with a message that names the failing test and seed.

**Report:** the output of item 5, the two counts of item 6, the `PASS` line and status of item 7, the last three lines of item 9's failing run, the `FAIL` line and the grep output of item 10, the header line of `reports/regression_summary.md` after item 11, and the five slowest rows of the table (the `Seconds` column).

- [ ] 7.3 done

---

### Step 7.4: Coverage regressions, the coverage report, and closure

**Goal:** `scripts/cov_report.py` typed from the Python note and extended with the plan's exclusion list and a per-top closure verdict; the report seen saying `NOT CLOSED` on a single run before it says `CLOSED` on the regression; the full seeded regression with coverage; every unhit bin either given stimulus or excluded with a reason; both bridge tops closed.

**Read:** Python note, the section on coverage mode and the section on `cov_report.py` (the data format, the script, the cross-check); toolchain note, the coverage section (the three facts about `verilator_coverage`: silent with `--write`, per type not per instance, weighted percentages); spec section 11; your `docs/coverage_plan.md`, sections 4 and 5.

**Do:**

1. Create `scripts/cov_report.py` by typing the complete script from the Python note's section on `cov_report.py`, exactly as printed there. Run it once before changing anything:
   ```bash
   python3 scripts/cov_report.py
   ```
   It prints `no reports/merged*.dat; run scripts/regress.py --cov first` and exits with status 2: there is no merged data yet. That is the right answer, and it proves the file parses.
2. Four edits turn the note's report into the closure report. The note's script knows nothing about exclusions; this project judges closure per top against the plan, so the plan's list goes into the script and every unhit bin is printed with its status.

   Edit A. Replace the line
   ```python
   from typing import Dict, List, Tuple
   ```
   with
   ```python
   from typing import Dict, List, Optional, Tuple
   ```

   Edit B. After the line
   ```python
   Point = Tuple[Dict[str, str], int]          # (keys, count)
   ```
   add the closure contract, the exclusion table and two small helpers. The bin spellings must be the ones you copied from the hier report in step 7.2; if your Verilator spelled the cross tuples differently, use its spelling here and in the plan:
   ```python


   # Closure contract of docs/architecture.md section 11: the two bridge tops are closed; every other
   # data file (tb_apb_unit, the all-tops merged.dat, a single run's coverage.dat) is reported only.
   CLOSED_TOPS = ("tb_axi4l_bridge", "tb_ahb_bridge")

   # Bins a top cannot reach, copied from docs/coverage_plan.md section 4.4; the two lists must agree.
   # Key: (top, item, bin). item is "<covergroup>.<coverpoint or cross>" for a covergroup bin and the
   # checker module name for a cover property. bin is the bin name exactly as the data file spells it
   # (an automatic cross bin reads "<hole,okay>": the bin names of the crossed coverpoints in
   # declaration order) or the cover property's label.
   EXCLUSIONS: Dict[Tuple[str, str, str], str] = {
       ("tb_axi4l_bridge", "cg_apb.cp_gap", "b2b"):
           "the AXI bridge keeps PSEL low for at least 4 cycles between two APB transfers (plan 4.1)",
       ("tb_axi4l_bridge", "cg_apb.cp_gap", "one"):
           "same reason: the shortest gap through the AXI bridge is 4 idle cycles (plan 4.1)",
       ("tb_axi4l_bridge", "cg_apb.x_region_err", "<hole,okay>"):
           "a hole always answers PSLVERR: err_on_unmapped is 1 in every bridge test (plan 4.2)",
       ("tb_axi4l_bridge", "cg_apb.x_region_err", "<rsvd,okay>"):
           "the reserved region always answers PSLVERR (plan 4.2)",
       ("tb_axi4l_bridge", "apb_sva", "c_apb_back_to_back"):
           "a SETUP cycle never follows a completing cycle directly through a bridge (plan 4.1)",
       ("tb_ahb_bridge", "cg_apb.cp_gap", "b2b"):
           "the AHB bridge keeps PSEL low for at least 3 cycles between two APB transfers (plan 4.1)",
       ("tb_ahb_bridge", "cg_apb.cp_gap", "one"):
           "same reason: the shortest gap through the AHB bridge is 3 idle cycles (plan 4.1)",
       ("tb_ahb_bridge", "cg_apb.x_region_err", "<hole,okay>"):
           "a hole always answers PSLVERR: err_on_unmapped is 1 in every bridge test (plan 4.2)",
       ("tb_ahb_bridge", "cg_apb.x_region_err", "<rsvd,okay>"):
           "the reserved region always answers PSLVERR (plan 4.2)",
       ("tb_ahb_bridge", "apb_sva", "c_apb_back_to_back"):
           "a SETUP cycle never follows a completing cycle directly through a bridge (plan 4.1)",
   }


   def short_name(group: str) -> str:
       """cg_apb from apb_pkg::apb_coverage::cg_apb, whatever spelling Verilator uses for the type."""
       return group.split("::")[-1].split(".")[-1]


   def top_of(path: Path) -> str:
       """The top a data file belongs to: reports/merged_<top>.dat, or sim/runs/<top>/<test>/seed_<N>/
       coverage.dat for a single run. Empty for reports/merged.dat, which holds every top."""
       if path.name.startswith("merged_") and path.suffix == ".dat":
           return path.name[len("merged_"):-len(".dat")]
       parts = path.parts
       if "runs" in parts and parts.index("runs") + 1 < len(parts):
           return parts[parts.index("runs") + 1]
       return ""
   ```

   Edit C. After the last line of `cover_property_rows`, which is
   ```python
       return sorted(rows)
   ```
   add the function that finds the unhit bins and looks each one up in the exclusion table:
   ```python


   def unhit_rows(points: List[Point], top: str) -> List[tuple]:
       """(item, bin, status, reason) for every countable bin hit fewer than at_least times and
       every cover property with zero hits. item is "<covergroup>.<coverpoint or cross>" or the
       checker module; status is EXCLUDED when EXCLUSIONS names the bin for this top, else OPEN."""
       table: Dict[Tuple[str, str], Tuple[int, int]] = {}      # (item, bin) -> (count, thresh)
       for keys, count in points:
           page = keys.get("page", "")
           if page.startswith("v_covergroup/") and not keys.get("Bt"):
               group = short_name(page[len("v_covergroup/"):])
               hier, bin_name = keys.get("h", ""), keys.get("B", "")
               if bin_name and hier.endswith("." + bin_name):
                   hier = hier[: -(len(bin_name) + 1)]
               else:
                   hier, _, bin_name = hier.rpartition(".")
               item, thresh = group + "." + hier.split(".")[-1], int(keys.get("s", "1"))
           elif page.startswith("v_user/"):
               item, bin_name, thresh = page[len("v_user/"):], keys.get("o", ""), 1
           else:
               continue
           old = table.get((item, bin_name), (0, 1))
           table[(item, bin_name)] = (old[0] + count, max(old[1], thresh))
       rows = []
       for (item, bin_name), (count, thresh) in sorted(table.items()):
           if count >= thresh:
               continue
           reason = EXCLUSIONS.get((top, item, bin_name))
           rows.append((item, bin_name, "EXCLUDED" if reason else "OPEN",
                        reason or "no exclusion in docs/coverage_plan.md: add stimulus or a reason"))
       return rows
   ```

   Edit D. Delete everything from the line `def section(path: Path) -> str:` down to the line just above `if __name__ == "__main__":` (the whole `section` function and the whole `main` function), and type these two functions in their place. `section` now returns the text and a verdict; `main` writes the committed report only in the default mode, so that a report of a single run never overwrites it, and its exit status says whether every judged top is closed:
   ````python
   def section(path: Path) -> Tuple[str, Optional[bool]]:
       """The markdown of one data file and its closure verdict: True when closed, False when open
       holes remain, None when the file is not one of CLOSED_TOPS."""
       points = read_dat(path)
       top = top_of(path)
       rel = os.path.relpath(path, ROOT)
       out = [f"## {rel}", "",
              "| Covergroup | Coverpoint or cross | Kind | Bins hit | Bins total | Percent |",
              "|---|---|---|---|---|---|"]
       for group, item, kind, hit, total, pct in covergroup_rows(points):
           out.append(f"| {group} | {item} | {kind} | {hit} | {total} | {pct:.1f}% |")
       props = cover_property_rows(points)
       hit = sum(1 for p in props if p[3] > 0)
       out += ["", f"Cover properties hit: {hit} of {len(props)}", "",
               "| Checker | Label | Instance | Hits |", "|---|---|---|---|"]
       out += [f"| {mod} | {label} | {inst} | {count} |" for mod, label, inst, count in props]
       holes = unhit_rows(points, top)
       open_holes = [h for h in holes if h[2] == "OPEN"]
       out += ["", f"Unhit bins and cover properties: {len(holes)} "
                   f"({len(open_holes)} open, {len(holes) - len(open_holes)} excluded)", "",
               "| Item | Bin | Status | Reason |", "|---|---|---|---|"]
       out += [f"| {item} | `{b}` | {status} | {reason} |" for item, b, status, reason in holes]
       closed: Optional[bool] = None
       if top in CLOSED_TOPS:
           closed = not open_holes
           if closed:
               out += ["", f"Closure of {top}: CLOSED. Every defined bin and cover property is hit "
                           "or excluded with a reason."]
           else:
               out += ["", f"Closure of {top}: NOT CLOSED. {len(open_holes)} open hole(s): add stimulus "
                           "in scripts/testlist.json or an exclusion with a reason in docs/coverage_plan.md "
                           "and EXCLUSIONS."]
       else:
           out += ["", "Closure is judged per bridge top (spec section 11); this file is reported for "
                       "information, so every unhit bin shows as OPEN here."]
       out += ["", "Cross-check:", "", "```bash",
               f"verilator_coverage --filter-type covergroup --report hier {rel}", "```", ""]
       return "\n".join(out), closed


   def main(argv: List[str]) -> int:
       files = [Path(a).resolve() for a in argv] or sorted(REPORTS.glob("merged*.dat"))
       if not files:
           print("no reports/merged*.dat; run scripts/regress.py --cov first", file=sys.stderr)
           return 2
       parts = [section(f) for f in files]
       text = ("# Coverage summary\n\nWritten by scripts/cov_report.py from Verilator coverage "
               "data. Bins hit / bins total per coverpoint and cross; the whole-covergroup "
               "percent is the weighted average that verilator_coverage prints. Bug-injection "
               "runs are never merged into these files. Exclusions come from docs/coverage_plan.md.\n\n"
               + "\n".join(t for t, _ in parts))
       if not argv:                      # the default report is the one the repository commits
           REPORTS.mkdir(exist_ok=True)
           (REPORTS / "coverage_summary.md").write_text(text)
       print(text)
       return 1 if any(c is False for _, c in parts) else 0
   ````
   Two things to notice while typing. `unhit_rows` mirrors the rules of `covergroup_rows`: a point with a `Bt` key (a `default` or an `ignore_bins` bin) is never counted, a bin is hit when its summed count reaches its `s` key (the `at_least`, absent when 1), and the same bin seen twice in one file (two instances of a checker in `merged.dat`, for example) has its counts added. And the exclusion lookup uses the file's top, so the same unhit bin is `EXCLUDED` in `merged_tb_axi4l_bridge.dat` and `OPEN` in `merged.dat`, which is why only the per-top files carry a verdict.
3. See the report fail before it can pass. One coverage run of the smoke test through the runner; it issues `make compile` for `tb_axi4l_bridge_cov` again (the runner builds every key it needs on every invocation; the key is the one step 7.2 built, so the same directory is refreshed), merges that single run, and calls `cov_report.py`:
   ```bash
   python3 scripts/regress.py --cov --top tb_axi4l_bridge --test bridge_smoke_test --seed 1
   ```
   ```bash
   grep -n "Closure\|Unhit bins" reports/coverage_summary.md
   ```
   The `merged_tb_axi4l_bridge.dat` section says `NOT CLOSED` with dozens of open holes: three transfers cannot hit wait states, strobes, errors or the hole region. The `merged.dat` section says it is informational. Now look at the whole report once, slowly:
   ```bash
   cat reports/coverage_summary.md
   ```
   In the `merged_tb_axi4l_bridge.dat` section find: the `cg_apb` rows (`cp_dir` 2 of 2 hit, `cp_wait` 1 of 4, `cp_region` 2 of 4: memory and registers), the `(whole covergroup)` row with `42` in `Bins total`, the `cg_axi4l` rows with `32`, the cover table with 12 rows (`c_apb_write_zero_wait` and `c_axi_same_cycle` above zero, most others zero), and in the unhit table the five `EXCLUDED` rows of the plan among the many `OPEN` ones. If an `EXCLUDED` row is missing although its bin is unhit, the bin's spelling in `EXCLUSIONS` differs from the file's; compare it with the hier report of step 7.2 and fix the key.
4. Cross-check the numbers against the tool itself, on the same small file:
   ```bash
   verilator_coverage --filter-type covergroup --report hier reports/merged_tb_axi4l_bridge.dat
   ```
   Every coverpoint and cross row of the tool (`<hit>/<total>`) must equal the `Bins hit` and `Bins total` of the same row in the report. One cosmetic difference is allowed: the tool's covergroup row shows a weighted percentage next to plain bin sums, and so does the report's `(whole covergroup)` row. Any numeric difference means the parser and the tool disagree, which must be understood before anything is published; report it.
   ```bash
   verilator_coverage --filter-type user --report hier reports/merged_tb_axi4l_bridge.dat
   ```
   The `user` row of each checker instance (`<hit>/<total>`) must equal the number of nonzero rows of that checker in the report's cover table.
5. The direct form of the script, on a file you name, prints and does not write:
   ```bash
   python3 scripts/cov_report.py sim/runs/tb_axi4l_bridge/bridge_smoke_test/seed_1/coverage.dat
   ```
   ```bash
   echo $?
   ```
   ```bash
   git status --short reports
   ```
   The exit status is 1 (the file belongs to a closed top and has open holes) and `reports/coverage_summary.md` was not touched by this call (it is still the one the runner wrote in item 3, so `git status` shows it as an untracked file, not as something this command changed). Commit the script now; the plan and the script carry the same ten exclusions:
   ```bash
   git add scripts/cov_report.py
   ```
   ```bash
   git commit -m "Add cov_report.py with the per-top exclusion list and closure verdict"
   ```
6. The full regression with coverage. Three more coverage builds (`USE_RTL_COMPLETER` on both bridge tops and `tb_apb_unit`'s pair build), then 78 runs; expect more than an hour. Every `--cov` invocation rewrites `reports/merged*.dat`, `reports/regression_summary.md` and `reports/coverage_summary.md` from that invocation's runs only, so from here on run `--cov` only on the whole list:
   ```bash
   python3 scripts/regress.py --cov --jobs 4
   ```
   ```bash
   echo $?
   ```
   ```bash
   head -5 reports/regression_summary.md
   ```
   Status 0 and `78 runs, 78 as expected, 0 not`. If a row is not `PASS`, treat it as in step 7.3 item 11 before reading coverage: a failing run writes no `coverage.dat` and leaves a hole that is not a coverage problem.
   ```bash
   ls -la reports/
   ```
   Four `.dat` files: `merged.dat`, `merged_tb_apb_unit.dat`, `merged_tb_axi4l_bridge.dat`, `merged_tb_ahb_bridge.dat`. They are text files with two raw separator bytes in every record; never open and save them in an editor, read them with `grep -a` or through the tools.
7. Read the verdicts:
   ```bash
   grep -n "Closure\|Unhit bins" reports/coverage_summary.md
   ```
   The expected first result: both bridge sections say `CLOSED`, each with `Unhit bins and cover properties: 5 (0 open, 5 excluded)`. Then confirm the exclusions are real exclusions and not misspellings: the five `EXCLUDED` rows of each bridge section are exactly the plan's 4.4 rows for that top, `cg_apb.cp_gap` `b2b` and `one`, `cg_apb.x_region_err` `<hole,okay>` and `<rsvd,okay>`, `apb_sva` `c_apb_back_to_back`. If `cg_apb.cp_gap | one` is not in the list, the bin was hit and the derivation of the plan's 4.1 is wrong for your RTL: remove the two `one` rows from the plan and from `EXCLUSIONS`, find the run that hit it (run `python3 scripts/cov_report.py` on the single `coverage.dat` of the `bridge_rand_test` and `bridge_err_test` runs until one lists `cp_gap.one` as hit), rerun that test and seed with `make run ... VERB=UVM_HIGH`, find an `APB_MON` line with `idle=1` in that log, and report it with the test and seed.
8. If a bridge section says `NOT CLOSED`, work through its `OPEN` rows one at a time with the plan's section 5. For each row decide which of three things it is, and do only that:
   - Missing stimulus with a known test: the plan's "Hit by" column names a test whose entry needs a knob. The one case the plan predicts is `cg_apb.x_region_err | <regs,slverr>`: in `scripts/testlist.json`, on the two `bridge_b2b_test` lines, change `"plusargs": ["+n_items=300"],` to `"plusargs": ["+n_items=300", "+slverr_pct=20"],`.
   - Bad luck: the bin has a small probability per run (a particular strobe pattern, an errored write in one AW/W order). On the entry the plan names, raise `"seeds": 5` to `"seeds": 10`.
   - Unreachable: you can derive, edge by edge as in the plan's 4.1, why no test can produce it. Add a row to the plan's 4.4 with the derivation in a new numbered subsection, and the same key and reason to `EXCLUSIONS`, in the same commit. An exclusion without a derivation is not allowed; "it did not happen in 78 runs" is a seed-count problem, not a reason.
   A bin that is `OPEN` on one top and hit on the other is usually the first kind. After the edits, run the whole list again (item 6) and read the verdicts again (item 7). Repeat until both bridge sections say `CLOSED`. Each round costs the full regression; think before each one.
9. The report on its own, from the merged files of the last full run, and its exit status:
   ```bash
   python3 scripts/cov_report.py
   ```
   ```bash
   echo $?
   ```
   Status 0: every judged top is closed. The `tb_apb_unit` section may list unhit bins (`cp_region.regs`, `cp_region.rsvd`, the register-region tuples: the unit bench has no registers), all marked `OPEN` and all harmless, because that section carries no verdict. Then the last cross-check, on the committed data, three rows per bridge top picked at random from the report against:
   ```bash
   verilator_coverage --filter-type covergroup --report hier reports/merged_tb_ahb_bridge.dat
   ```
   ```bash
   verilator_coverage --filter-type covergroup --report hier reports/merged_tb_axi4l_bridge.dat
   ```
10. Commit whatever closure needed (nothing, if the first full run closed both tops):
    ```bash
    git status --short
    ```
    ```bash
    git add scripts/testlist.json scripts/cov_report.py docs/coverage_plan.md
    ```
    ```bash
    git commit -m "Close coverage on both bridge tops: stimulus and exclusions per the coverage plan"
    ```
    If `git status` showed none of the three files changed, skip the two commands; the reports themselves are committed in step 7.5.

**Check:** item 3 produced `NOT CLOSED` with the five `EXCLUDED` rows present; item 4 found the tool's rows equal to the report's; item 5 printed status 1 and left the report untouched; after the last full run of item 6 the regression header says `78 runs, 78 as expected, 0 not`; item 7 shows `CLOSED` for `tb_axi4l_bridge` and for `tb_ahb_bridge`, each with exactly 5 excluded and 0 open, `cg_apb` with 42 bins total and `cg_axi4l` or `cg_ahb` with 32 in each bridge section, 12 covers all nonzero but `c_apb_back_to_back` on the AXI top and 10 covers all nonzero but `c_apb_back_to_back` on the AHB top; item 9 printed status 0 and the cross-check matched; every exclusion in `EXCLUSIONS` has a row in the plan's 4.4 and a derivation.

**Report:** the `grep -n "Closure\|Unhit bins"` output of item 3 and of item 7, the `Unhit bins` tables of both bridge sections, the `(whole covergroup)` rows of all three covergroups, the number of full regressions you needed and what each round changed (the exact `testlist.json` or `EXCLUSIONS` edit), and the three cross-checked rows per top with the tool's lines next to them.

- [ ] 7.4 done

---

### Step 7.5: Commit the reports, changelog, pull request, tag v0.6.0

**Goal:** the regression summary, the coverage summary and the merged coverage data of the closing run are in the repository; the phase is merged into `main` and released as `v0.6.0`.

**Read:** git note, the sections on pull requests, on tags and releases, and on the changelog; the claims note, the row of the claims table about closed functional coverage, so that you know which resume sentence this step makes true.

**Do:**

1. The committed reports must come from one complete run of the whole list with coverage, with every row `PASS` and both bridge tops `CLOSED`. If the last thing you ran in step 7.4 was that run, item 9 of 7.4 already showed the verdicts; otherwise run it once more now:
   ```bash
   python3 scripts/regress.py --cov --jobs 4
   ```
   ```bash
   head -5 reports/regression_summary.md
   ```
   ```bash
   grep -n "Closure" reports/coverage_summary.md
   ```
2. See what will be committed. `sim/` is ignored, so only the reports and the ticked phase file appear:
   ```bash
   git status --short
   ```
   Expected: `reports/regression_summary.md`, `reports/coverage_summary.md`, `reports/merged.dat`, `reports/merged_tb_apb_unit.dat`, `reports/merged_tb_axi4l_bridge.dat` and `reports/merged_tb_ahb_bridge.dat` as new files. The spec section 3.2 names `reports/merged.dat`; the three per-top files are what the closure verdicts are computed from, so they are committed with it. If `reports/.gitkeep` from Phase 0 is still there, it may stay.
3. Add to `CHANGELOG.md` under `## [Unreleased]` a `### Added` list with one line each: `docs/coverage_plan.md`, every covergroup, coverpoint, cross and cover property with the per-top exclusion list (five exclusions per bridge top) and the cycle derivations behind them; `scripts/testlist.json`, every test of spec section 10 on both tops with seeds and plusargs; `scripts/regress.py`, which builds once per configuration through the Makefile, runs seeds in parallel, judges each run from its log alone (banner, UVM counts, no `%Error`, never the exit code), writes `reports/regression_summary.md` and merges coverage per top with `verilator_coverage --write`; `scripts/test_parse_log.py`, the unittest self-test of the log parser; `scripts/cov_report.py`, which writes `reports/coverage_summary.md` with bins hit over bins total per coverpoint and cross, cover property counts, the unhit bins with their exclusion reasons and a closure verdict per bridge top; `reports/regression_summary.md`, `reports/coverage_summary.md`, `reports/merged.dat` and `reports/merged_<top>.dat` from the closing regression (78 runs). Add a `### Changed` line: functional coverage is closed on `tb_axi4l_bridge` and `tb_ahb_bridge`, every defined bin hit or excluded with a reason in `docs/coverage_plan.md`; no SystemVerilog file changed in this phase.
4. Tick every box of this file, then:
   ```bash
   git add -A
   ```
   ```bash
   git commit -m "Add the regression and coverage reports of the closing run, update the changelog, tick Phase 7"
   ```
   ```bash
   git push -u origin feat/phase7-coverage-regressions
   ```
   ```bash
   gh pr create --fill
   ```
   ```bash
   gh pr view --web
   ```
   Read the diff once, top to bottom. GitHub shows the `.dat` files as binary or as text with odd characters; that is the separator bytes, not damage. Read `reports/coverage_summary.md` in the diff as an interviewer would: the two `CLOSED` lines, the five `EXCLUDED` rows under each, and whether each reason would convince you. Then:
   ```bash
   gh pr merge --merge --delete-branch
   ```
   ```bash
   git switch main
   ```
   ```bash
   git pull
   ```
5. Tag and release:
   ```bash
   git tag -a v0.6.0 -m "Coverage plan, Python regression runner, seeded regressions, coverage closed on both bridge tops"
   ```
   ```bash
   git push origin v0.6.0
   ```
   ```bash
   gh release create v0.6.0 --generate-notes --title "v0.6.0 Coverage and regressions"
   ```

**Check:** `git tag` lists `v0.1.0` to `v0.6.0`; the GitHub page shows the release; `gh pr list` is empty; `git log --oneline | head -3` on `main` shows the merge commit; on `main`, `python3 scripts/cov_report.py` still prints both `CLOSED` lines and exits 0 (it reads the committed `.dat` files), and `python3 -m unittest -v scripts/test_parse_log.py` still says `OK`.

**Report:** the release URL, the header line of `reports/regression_summary.md`, the two `Closure` lines, and one paragraph in your own words: what the runner trusts and what it never trusts when it judges a run, why the coverage report is per top, and what a reader of `reports/coverage_summary.md` can verify alone with `verilator_coverage` and the committed `.dat` files. Phase 8 reuses the runner unchanged: its `--bugs` mode compiles one injected bug at a time and expects the named checker to catch it.

- [ ] 7.5 done
