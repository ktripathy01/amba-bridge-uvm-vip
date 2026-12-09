# Phase 9: Documentation and release

Result when done: a recruiter-first `README.md` with the architecture diagram, the quick start, the test table, the coverage and bug-matrix results, the checker trust table and an honest limits section; the five documents in `docs/` complete and consistent with the spec, plus a short "as built" note in the spec itself; the scaffolding comments gone from packages and file lists; a `CHANGELOG.md` with one section per tag and a `1.0.0` section; an optional GitHub Actions workflow that builds Verilator 5.054 and runs the smoke tests; a final regression, coverage run and bug campaign from a clean clone, with the refreshed reports committed; tag `v1.0.0` with a GitHub release; repository description, topics and pin set; a bundle backup in Google Drive; and a table that maps every phrase of the resume text to the file that proves it.

Estimate: one week. Most of it is writing and waiting for regressions, not coding.

Naming reminder: the spec (`docs/architecture.md`) section 3 fixes every name below. This phase writes Markdown and YAML. The only edits to code are deletions or rewordings of scaffolding comments (step 9.2) and one Makefile line (step 9.3). Nothing under `rtl/` or `tb/` changes behavior, and after every edit the smoke test on each of the three tops must still pass. If you find a real bug while writing the documentation, fix it on this branch in its own commit, rerun the regression in step 9.4, and mention it in the changelog under `### Fixed`.

Phases 6 to 8 produced files this phase edits: `docs/reset_policy.md`, `docs/coverage_plan.md`, `docs/bug_injection.md`, `scripts/regress.py`, `scripts/testlist.json`, `scripts/bugs.json`, `scripts/cov_report.py`, `scripts/test_parse_log.py` and the four files under `reports/`. Where a step below quotes a line from one of them and your file says it differently, your file wins; adapt the command and say so in the report.

---

### Step 9.1: Branch, and the README

**Goal:** a `README.md` that a recruiter understands in one screen and an engineer can verify in one hour: what was built, how to run it, what the results are, and what it cannot show.

**Read:** git note, the section on the README recruiters will read and the section on profile polish; claims note, the claims table and the section on honest limits; spec sections 1, 9, 10, 11 and 12.

**Do:**

1. ```bash
   git switch main
   ```
   ```bash
   git pull
   ```
   ```bash
   git switch -c feat/phase9-release
   ```
2. Gather the numbers you will paste into the README. Keep the outputs in a scratch text file:
   ```bash
   verilator --version
   ```
   ```bash
   head -3 reports/regression_summary.md
   ```
   ```bash
   head -3 reports/bug_matrix.md
   ```
   ```bash
   grep -c 'CAUGHT_BY_EXPECTED' reports/bug_matrix.md
   ```
   ```bash
   grep -c '| NOT YET TRUSTED' docs/bug_injection.md
   ```
   The first `head` prints a line such as `78 runs, 78 as expected, 0 not` (78 is what the seed counts of the Phase 7 `scripts/testlist.json` add up to; your number is whatever your file sums to); the second prints `19 of 19 injected bugs caught by the expected checker`. The last command counts the trust-table rows that no bug reached (the leading `| ` keeps the prose of sections 1 and 6 of that document, which also says `NOT YET TRUSTED`, out of the count); the trust table has 39 rows, so the number of trusted checkers is 39 minus that count. If your trust table words its status cells differently, count by hand. Also find the build and run times you measured in Phase 1 (your step 1.4 report has the timing line ending in `total` of the first UVM build).
3. Replace the whole of `README.md` with the skeleton below. Every `<fill: ...>` is a placeholder you replace with a number, a date or your own words; nothing else changes. The Mermaid diagram and the directory tree are copied from the spec, sections 1 and 9, so the README and the spec never disagree. The outer fence of the skeleton uses four backticks only because the README itself contains three-backtick fences; type the README with three-backtick fences as shown inside.

   ````markdown
   # AMBA Bridge Verification with Reusable UVM VIP

   UVM verification of an AXI4-Lite-to-APB bridge and an AHB-Lite-to-APB bridge, written from
   scratch in SystemVerilog and simulated with the open-source Verilator on an Apple Silicon Mac.
   Three reusable agents (APB, AXI4-Lite, AHB-Lite) with config objects and active and passive
   modes; one environment that verifies both bridges with the same APB completer, register model
   and scoreboard; SVA checkers bound into the RTL; stress tests for wait states, slave errors,
   back-to-back transfers and mid-traffic reset; functional coverage closed over seeded regressions;
   and a bug-injection campaign of 19 deliberate RTL bugs, each caught by the checker written for it;
   the trust table below names the checkers no bug reaches.

   Arm's current documents say Requester and Completer for APB and Manager and Subordinate for AXI
   and AHB; older documents say master and slave. This README uses the current words, except in the
   phrase "slave errors", which is what the signal `PSLVERR` is named after.

   **Status (v1.0.0, <fill: date>):** <fill: N> regression runs, all passing, on Verilator 5.054
   with the Accellera uvm-core library at tag 2020.3.1 (IEEE 1800.2-2020, compiled with
   `+define+UVM_NO_DPI`); functional coverage closed on both bridge tops over the seeds listed in
   `scripts/testlist.json`; <fill: N> of 19 injected RTL bugs caught by the checker the plan named;
   <fill: N> of 39 checkers trusted (the rest are listed below with the reason).

   ## Architecture

   Three testbench tops share one set of source files. The two bridge tops are the same environment
   with a different upstream agent.

   ```mermaid
   flowchart LR
     subgraph T1["tb_axi4l_bridge"]
       A1[axi4l_agent<br/>manager, active] -- AXI4-Lite --> D1[axi4l_to_apb_bridge<br/>contains apb_requester]
       D1 -- APB4 --> P1[apb_agent<br/>completer, active or passive]
       A1 -. monitor .-> C1[axi4l_to_bus_txn] -.-> S1[bridge_scoreboard]
       P1 -. monitor .-> S1
       P1 -. monitor .-> R1[bridge_reg_predictor<br/>bridge_reg_block]
     end
     subgraph T2["tb_ahb_bridge"]
       A2[ahb_agent<br/>manager, active] -- AHB-Lite --> D2[ahb_to_apb_bridge<br/>contains apb_requester]
       D2 -- APB4 --> P2[apb_agent<br/>completer, active or passive]
       A2 -. monitor .-> C2[ahb_to_bus_txn] -.-> S2[bridge_scoreboard]
       P2 -. monitor .-> S2
       P2 -. monitor .-> R2[bridge_reg_predictor<br/>bridge_reg_block]
     end
   ```

   - `tb_apb_unit`: the APB agent as requester driving my own RTL memory `apb_mem_completer`, or
     (built with `+define+USE_UVM_COMPLETER`) a second APB agent in completer role, no RTL at all.
   - `tb_axi4l_bridge`: the AXI4-Lite-to-APB bridge, verified by `bridge_env` with
     `upstream_kind = UPSTREAM_AXI4L`.
   - `tb_ahb_bridge`: the AHB-Lite-to-APB bridge, verified by the same `bridge_env` with
     `upstream_kind = UPSTREAM_AHB`.

   Shared by both bridge tops, same source files instantiated twice: `apb_agent` (as completer),
   `bridge_apb_model`, `bridge_scoreboard`, `bridge_reg_block` with its adapters and predictor,
   `apb_sva`, `clk_rst_if`, `bus_txn`, the test library, the Makefile and the Python runner.

   ## Key features

   - Three reusable agents, `apb_agent`, `axi4l_agent` and `ahb_agent`, each configured by one
     object (`apb_config`, `axi4l_config`, `ahb_config`) holding the virtual interface, `is_active`
     and the knobs. The APB agent runs in three roles from the same files: requester
     (`tb_apb_unit`), completer (both bridge tops) and passive monitor (`bridge_passive_apb_test`).
   - One environment, `bridge_env`, verifies both bridges. The APB completer
     (`apb_completer_driver` with the pluggable `bridge_apb_model`), the reference-memory scoreboard
     (`bridge_scoreboard`) and the register model (`bridge_reg_block`, `bridge_reg_predictor`, the
     adapters) are instantiated unchanged under both tops.
   - Explicit register prediction: `set_auto_predict(0)`; the mirror changes only when the APB
     monitor observes the transfer on the far side of the bridge, and every observed register read is
     compared against the mirror (`set_check_on_read(1)`). Every register test is therefore also a
     bridge test.
   - SVA checkers bound by module name: `apb_sva` into the shared `apb_requester`, `axi4l_sva` and
     `ahb_sva` into the bridges. Action blocks call `uvm_error`, so assertion failures count in the
     UVM summary and fail the test banner.
   - Stress knobs that need no rebuild: `+n_items=`, `+min_wait=`, `+max_wait=`, `+slverr_pct=`,
     `+pready_idle_random=`, `+pipelined=`. Mid-traffic reset with one documented policy for every
     component (`docs/reset_policy.md`).
   - A seeded regression runner, `scripts/regress.py` (standard-library Python only), that judges a
     run from the log and never from the exit code, merges functional coverage per top, and has a
     bug-injection mode with a golden gate and a `BUG_ACTIVE` banner check.
   - 19 injected RTL bugs behind `ifdef` macros, each caught by the checker the plan named, and a
     hand-maintained checker trust table.

   ## The designs

   | Module | What it does |
   |--------|--------------|
   | `rtl/apb_requester.sv` | APB4 requester state machine (`IDLE`, `SETUP`, `ACCESS`), shared by both bridges |
   | `rtl/axi4l_to_apb_bridge.sv` | AXI4-Lite Subordinate, one transaction at a time, AW and W in any order, `SLVERR` from `PSLVERR` |
   | `rtl/ahb_to_apb_bridge.sv` | AHB-Lite Subordinate, byte and halfword lanes from `HSIZE` and `HADDR[1:0]`, two-cycle `ERROR` response |
   | `rtl/apb_mem_completer.sv` | my first design: a 512-word APB memory with wait states, used by `tb_apb_unit` and by the passive-mode test |

   The memory map is one 4 KB window at `0x4000_0000` with seven registers, a 2 KB memory and two
   unmapped regions that answer with `PSLVERR` (`docs/memory_map.md`).

   ## Directory layout

   ```
   amba-bridge-uvm-vip/
     README.md  LICENSE  .gitignore  CHANGELOG.md  Makefile  ROADMAP.md
     roadmap/                 phase0_setup.md ... phase9_release.md
     docs/                    architecture.md (the specification)  memory_map.md  reset_policy.md
                              coverage_plan.md  bug_injection.md  learn/*.md
     rtl/                     apb_requester.sv  axi4l_to_apb_bridge.sv  ahb_to_apb_bridge.sv  apb_mem_completer.sv
     tb/common/               bridge_map_pkg.sv  clk_rst_if.sv
     tb/apb/                  apb_if.sv  apb_pkg.sv  apb_seq_item.sv  apb_config.sv  apb_completer_model.sv
                              apb_requester_driver.sv  apb_completer_driver.sv  apb_monitor.sv
                              apb_coverage.sv  apb_agent.sv  apb_seq_lib.sv
     tb/axi4l/                axi4l_if.sv  axi4l_pkg.sv  axi4l_seq_item.sv  axi4l_config.sv
                              axi4l_manager_driver.sv  axi4l_monitor.sv  axi4l_coverage.sv  axi4l_agent.sv  axi4l_seq_lib.sv
     tb/ahb/                  ahb_if.sv  ahb_pkg.sv  ahb_seq_item.sv  ahb_config.sv
                              ahb_manager_driver.sv  ahb_monitor.sv  ahb_coverage.sv  ahb_agent.sv  ahb_seq_lib.sv
     tb/env/                  bridge_env_pkg.sv  bus_txn.sv  axi4l_to_bus_txn.sv  ahb_to_bus_txn.sv
                              bridge_apb_model.sv  bridge_scoreboard.sv  bridge_reg_block.sv
                              apb_reg_adapter.sv  axi4l_reg_adapter.sv  ahb_reg_adapter.sv  bridge_reg_predictor.sv
                              bridge_env_config.sv  bridge_env.sv
     tb/apb_unit/             apb_unit_pkg.sv  apb_unit_env.sv  apb_unit_base_test.sv  apb_smoke_test.sv  apb_rand_test.sv  apb_agent_pair_test.sv
     tb/tests/                bridge_test_pkg.sv  bridge_base_test.sv  bridge_<name>_test.sv ...  ahb_pipeline_test.sv
     tb/sva/                  apb_sva.sv  axi4l_sva.sv  ahb_sva.sv  tb_axi4l_bridge_binds.sv  tb_ahb_bridge_binds.sv
     tb/top/                  tb_apb_unit.sv  tb_axi4l_bridge.sv  tb_ahb_bridge.sv
     flist/                   tb_apb_unit.f  tb_axi4l_bridge.f  tb_ahb_bridge.f
     verilator/               uvm_waivers.vlt
     scripts/                 get_uvm.sh  regress.py  testlist.json  bugs.json  cov_report.py  test_parse_log.py
     reports/                 regression_summary.md  coverage_summary.md  bug_matrix.md  merged.dat  merged_<top>.dat
     sandbox/                 learning exercises (committed)
     .vscode/                 settings.json
     sim/                     build/  runs/        (ignored by git)
     uvm/                     uvm-core/            (ignored by git; fetched by scripts/get_uvm.sh)
   ```

   ## Quick start

   Developed and run on macOS (Apple Silicon) with Homebrew: `brew install verilator z3 lz4 python surfer`
   gives Verilator 5.054, the z3 constraint solver that `randomize()` needs, the lz4 library the
   waveform writer links against, Python 3 and the Surfer waveform viewer that `make waves` opens.
   On Linux, build Verilator 5.054 from source; the
   distribution packages are too old for covergroups and UVM (see `.github/workflows/ci.yml`).

   ```bash
   git clone git@github.com:<fill: your GitHub username>/amba-bridge-uvm-vip.git ~/dev/amba-bridge-uvm-vip
   cd ~/dev/amba-bridge-uvm-vip
   bash scripts/get_uvm.sh                                 # fetches uvm-core at tag 2020.3.1 into uvm/ (not committed)
   make sim TOP=tb_apb_unit TEST=apb_smoke_test            # one build, one run; ends with === TEST PASSED ===
   python3 scripts/regress.py --jobs 4                     # every test of scripts/testlist.json; reports/regression_summary.md
   python3 scripts/regress.py --cov --jobs 4               # the same with coverage; reports/coverage_summary.md
   python3 scripts/regress.py --bugs --jobs 4              # the bug campaign; reports/bug_matrix.md
   ```

   The last line of each runner invocation says what happened:
   `<fill: N> runs, 0 not as expected; see .../reports/regression_summary.md` and
   `19 of 19 bugs CAUGHT_BY_EXPECTED; see .../reports/bug_matrix.md`. The runner prints the absolute path of each report; `...` stands for your repository folder. It exits
   0 only when every run got its expected verdict. On an Apple Silicon Mac the first UVM build takes about
   <fill: minutes> minutes, a rebuild after an edit <fill: minutes> minutes, and the full regression
   with `--jobs 4` about <fill: minutes> minutes.

   One simulation by hand:

   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_wait_test SEED=7 PLUSARGS="+n_items=200 +max_wait=8" WAVES=1
   make waves TOP=tb_axi4l_bridge TEST=bridge_wait_test SEED=7
   ```

   | Make variable | Meaning |
   |---------------|---------|
   | `TOP` | `tb_apb_unit`, `tb_axi4l_bridge` or `tb_ahb_bridge`; selects `flist/<TOP>.f` |
   | `TEST` | a UVM test class from the table below, passed as `+UVM_TESTNAME` |
   | `SEED` | the Verilator seed (`+verilator+seed+N`); the same seed reproduces the same run |
   | `COV=1` | build with `--coverage-user`, write `coverage.dat` into the run directory |
   | `WAVES=1` | dump `waves.fst` into the run directory |
   | `DEFINES` | compile-time macros, for example `+define+USE_RTL_COMPLETER` or one `+define+BUG_*` |
   | `PLUSARGS` | run-time knobs read by the base test with `$value$plusargs` |
   | `VERB` | `+UVM_VERBOSITY` value, default `UVM_MEDIUM` |

   Run-time knobs: `+n_items=` (transfers per test), `+min_wait=` and `+max_wait=` (completer wait
   states, 0 to 16), `+slverr_pct=` (random `PSLVERR` on mapped addresses, percent),
   `+pready_idle_random=1` (random `PREADY` while `PENABLE` is low), `+pipelined=1` (AHB driver
   presents the next address phase during the current data phase), `+timeout_ns=`. Only
   `+UVM_TESTNAME` is read by the UVM library itself in a `UVM_NO_DPI` build; the base test reads
   everything else. Runs land in `sim/runs/<top>/<test>/seed_<N>/sim.log`.

   ## Tests

   Tests select the upstream bus through the top only: the same `bridge_*_test` class runs on both
   bridge tops. Seeds are the regression counts in `scripts/testlist.json`.

   | Top | Test | What it does | Seeds |
   |-----|------|--------------|-------|
   | `tb_apb_unit` | `apb_smoke_test` | one write and one read-back through the requester agent and `apb_mem_completer`; a hole address returns `PSLVERR` | 1 |
   | `tb_apb_unit` | `apb_rand_test` | `n_items` random transfers in the memory and hole regions, sequence-level read-after-write check | 3 |
   | `tb_apb_unit` | `apb_agent_pair_test` | built with `+define+USE_UVM_COMPLETER`: the APB agent in requester role drives the APB agent in completer role on one interface, random wait states, random idle `PREADY`, optional `slverr_pct`; no RTL | 3 |
   | both bridges | `bridge_smoke_test` | one write, one read-back of it, one read of `ID`; zero wait states, no errors | 1 |
   | both bridges | `bridge_rand_test` | `n_items` random transfers over all regions, zero wait states, `slverr_pct = 0` | 5 |
   | both bridges | `bridge_wait_test` | random wait states 0 to 8, `pready_idle_random = 1` | 5 |
   | both bridges | `bridge_err_test` | holes and reserved region plus `slverr_pct = 20` | 5 |
   | both bridges | `bridge_b2b_test` | response delays zero, request delays 0 to 1, `idle_cycles = 0`: AXI AW and W in every order back-to-back; AHB `pipelined = 1` | 3 |
   | both bridges | `bridge_reset_test` | traffic, three mid-traffic resets at random times, traffic | 5 |
   | both bridges | `bridge_reg_hw_reset_test` | `uvm_reg_hw_reset_seq` on `bridge_reg_block` | 1 |
   | both bridges | `bridge_reg_bitbash_test` | `uvm_reg_bit_bash_seq` | 1 |
   | both bridges | `bridge_reg_access_test` | write, read, mirror and update by name; W1C and RO behavior; `INT_STATUS` clearing | 2 |
   | both bridges | `bridge_passive_apb_test` | built with `+define+USE_RTL_COMPLETER`: `apb_mem_completer` is the completer and the APB agent is `UVM_PASSIVE`; the scoreboard still checks everything | 2 |
   | both bridges | `bridge_stress_test` | everything random, long: wait states, errors, back-to-back | 3 |
   | `tb_ahb_bridge` | `ahb_pipeline_test` | `pipelined = 1`, zero idle cycles, mixed sizes, wait states 0 to 4 | 5 |

   ## Results

   ### Regression

   `reports/regression_summary.md` has one row per run with its seed and a re-run command. Last
   refreshed from a clean clone on <fill: date>: <fill: paste the first line under the heading,
   for example "78 runs, 78 as expected, 0 not">.

   ### Functional coverage

   Functional coverage was closed on Verilator 5.054 (covergroups are supported since 5.050) with
   uvm-core 2020.3.1. Closed means: on the merged data of the seeded regression, separately for each
   bridge top, every bin of every covergroup and every `c_*` cover property is hit, or is listed in
   `docs/coverage_plan.md` with a reason written before the run. The complete tables are in
   `reports/coverage_summary.md`, written by `scripts/cov_report.py` from `reports/merged_<top>.dat`;
   `verilator_coverage --filter-type covergroup --report hier reports/merged.dat` prints the same
   numbers from the tool itself. Bug-injection runs are never merged.

   | Top | Covergroup | Bins hit | Bins total | Excluded bins (reason in `docs/coverage_plan.md`) |
   |-----|------------|----------|------------|-------------------------------------------------|
   | `tb_axi4l_bridge` | `cg_apb` | <fill> | <fill> | `cp_gap.b2b` and `cp_gap.one`: the shortest gap through the AXI bridge is 4 idle cycles; `x_region_err.<hole,okay>` and `<rsvd,okay>`: an unmapped offset always answers `PSLVERR` |
   | `tb_axi4l_bridge` | `cg_axi4l` | <fill> | <fill> | none |
   | `tb_ahb_bridge` | `cg_apb` | <fill> | <fill> | `cp_gap.b2b` and `cp_gap.one`: the shortest gap through the AHB bridge is 3 idle cycles; `x_region_err.<hole,okay>` and `<rsvd,okay>` as above (`cp_strb.other` is a `default` bin, never counted, and unreachable here because the AHB sizes never produce a pattern such as `4'b0101`) |
   | `tb_ahb_bridge` | `cg_ahb` | <fill> | <fill> | none |
   | `tb_apb_unit` | `cg_apb` | <fill> | <fill> | not a closure target (`docs/coverage_plan.md` section 1: the unit bench has no bridge and no registers); `cp_region.regs`, `cp_region.rsvd` and the register-region `x_region_err` tuples stay open and are reported for information |

   Cover properties (`c_apb_*`, `c_axi_*`, `c_ahb_*`): <fill: N> of <fill: N> hit on the bridge tops;
   `c_apb_back_to_back` is excluded on both bridge tops for the same reason as `cp_gap.b2b`; the counts are in
   `reports/coverage_summary.md`.

   ### Bug injection

   A checker is trusted only after it has caught a bug. A passing regression proves only that nothing
   fired, which is also what a broken checker does. Each of the 19 bugs below is one `ifdef` block in
   the RTL, default off; `scripts/regress.py --bugs` first runs the same test and seed on the golden
   RTL (the golden gate), greps `rtl/` for a real `ifdef` of the macro, builds with exactly one
   `+define+BUG_*`, requires the `BUG_ACTIVE: <macro>` banner in the log, and passes a row only when
   the run fails and one of the expected message ids appears. The generated table is
   `reports/bug_matrix.md`; the columns below are copied from it.

   | Macro | Module | Exposing test | Result | Checker that fired (label or id) |
   |-------|--------|---------------|--------|----------------------------------|
   | `BUG_APB_PENABLE_EARLY` | `apb_requester` | `bridge_smoke_test` | <fill> | <fill: for example `APB_SVA` `a_apb_first_cycle_is_setup`> |
   | `BUG_APB_ADDR_CHANGES_IN_ACCESS` | `apb_requester` | `bridge_smoke_test` | <fill> | <fill> |
   | `BUG_APB_IGNORE_PREADY` | `apb_requester` | `bridge_wait_test` | <fill> | <fill> |
   | `BUG_APB_PSTRB_ON_READ` | `apb_requester` | `bridge_smoke_test` | <fill> | <fill> |
   | `BUG_APB_IGNORE_PSLVERR` | `apb_requester` | `bridge_err_test` | <fill> | <fill> |
   | `BUG_APB_UNALIGNED_PADDR` | `apb_requester` | `ahb_pipeline_test` | <fill> | <fill> |
   | `BUG_APB_PSEL_NOT_RESET` | `apb_requester` | `bridge_reset_test` | <fill> | <fill> |
   | `BUG_AXI_BVALID_DROP` | `axi4l_to_apb_bridge` | `bridge_wait_test` | <fill> | <fill> |
   | `BUG_AXI_RDATA_UNSTABLE` | `axi4l_to_apb_bridge` | `bridge_wait_test` | <fill> | <fill> |
   | `BUG_AXI_B_BEFORE_W` | `axi4l_to_apb_bridge` | `bridge_rand_test` | <fill> | <fill> |
   | `BUG_AXI_RRESP_EXOKAY` | `axi4l_to_apb_bridge` | `bridge_err_test` | <fill> | <fill> |
   | `BUG_AXI_VALID_IN_RESET` | `axi4l_to_apb_bridge` | `bridge_reset_test` | <fill> | <fill> |
   | `BUG_AXI_STRB_ALL_ONES` | `axi4l_to_apb_bridge` | `bridge_rand_test` | <fill> | <fill> |
   | `BUG_AHB_ERROR_ONE_CYCLE` | `ahb_to_apb_bridge` | `bridge_err_test` | <fill> | <fill> |
   | `BUG_AHB_NO_HREADY_QUAL` | `ahb_to_apb_bridge` | `ahb_pipeline_test` | <fill> | <fill> |
   | `BUG_AHB_IDLE_STALL` | `ahb_to_apb_bridge` | `bridge_rand_test` | <fill> | <fill> |
   | `BUG_AHB_EARLY_READYOUT` | `ahb_to_apb_bridge` | `bridge_smoke_test` | <fill> | <fill> |
   | `BUG_AHB_PSTRB_IGNORES_HADDR` | `ahb_to_apb_bridge` | `ahb_pipeline_test` | <fill> | <fill> |
   | `BUG_AHB_READYOUT_LOW_IN_RESET` | `ahb_to_apb_bridge` | `bridge_smoke_test` | <fill> | <fill> |

   Some of these bugs need an assertion and are invisible to the scoreboard (for example `BUG_APB_PENABLE_EARLY`
   breaks the shape of the SETUP phase while the data stays right); others break no protocol rule on
   either bus and only the scoreboard can see them (for example `BUG_APB_IGNORE_PSLVERR`, caught by
   `SB_RESP_MISMATCH` comparing the upstream response with the `PSLVERR` the APB monitor observed).
   That is why the project has both kinds of checker.

   ### Checker trust table

   Copied from `docs/bug_injection.md`, which holds the evidence (macro, test, seed, log path) per
   row. <fill: N> of 39 checkers are `TRUSTED`. The checkers that are `NOT YET TRUSTED` fall into
   three groups: six rules that check the UVM drivers, which no RTL bug can reach
   (`a_axi_awvalid_stable`, `a_axi_wvalid_stable`, `a_axi_arvalid_stable`,
   `a_ahb_addr_stable_when_wait`, `a_ahb_hwdata_stable_when_wait`, `a_ahb_htrans_idle_in_reset`);
   four bounded-liveness rules that fire second at best (`a_apb_bounded_wait`,
   `a_axi_bounded_write`, `a_axi_bounded_read`, `a_ahb_bounded_wait`); and the rules for which the
   version-1 bug list has no bug (<fill: list them from your table>).

   <fill: paste the trust table from docs/bug_injection.md>

   ## Honest limits

   - **Two-state simulation.** Verilator has no X or Z at run time, so this project has no
     `$isunknown` or `=== 'x` checks; they could never fire. Reset bugs are caught by the reset-value
     rules `a_apb_idle_in_reset`, `a_axi_valid_low_in_reset` and `a_ahb_readyout_high_in_reset`
     instead. On a four-state simulator the same testbench would also need X checks.
   - **Bounded liveness is a testbench rule.** `a_apb_bounded_wait`, `a_axi_bounded_write`,
     `a_axi_bounded_read` and `a_ahb_bounded_wait` use bounds derived from
     `MAX_APB_WAIT_STATES = 16`. The protocols allow unlimited wait states; these rules catch a hang
     in this testbench, nothing more. `a_apb_addr_aligned` is a project rule, not an APB rule.
   - **Agent-side rules are not covered by the bug campaign.** Six assertions check the UVM drivers;
     an RTL bug cannot reach them, so they stay `NOT YET TRUSTED` by this method.
   - **Version-1 stretch goals, not implemented:** `DECERR` for AXI addresses outside the window and
     the AHB not-selected case (out-of-window addresses are never generated, so every upstream
     transaction has exactly one APB transfer); AHB bursts (`HBURST` is always `SINGLE`, `HTRANS`
     always `NONSEQ`); a sequence-driven APB responder (the completer is knob-driven); parameterized
     widths; `HPROT` to `PPROT` mapping (`PPROT` is `3'b000` on the AHB side); line coverage of
     `rtl/`.
   - **No clocking blocks.** Drivers and monitors use nonblocking assignments at `@(posedge CLK)`,
     because Verilator issue 7688 (clocking blocks through virtual interfaces) was open when this
     project was built.
   - **Design decisions a reader may question**, stated as decisions: one outstanding transaction per
     bridge; a complete write wins over a waiting read; `WSTRB` is forwarded to `PSTRB` although AXI
     lets a Subordinate ignore strobes; `PSTRB` and `PSLVERR` are optional in APB and this completer
     implements both; errored data is `0xDEAD_BEEF`, passed through unchanged and never compared;
     errored writes never change the memory or the register mirror.
   - **Reset clears the completer memory** (`clear_mem_on_reset = 1`) and the scoreboard's
     `ref_mem` at the same time, unlike real SRAM. The register model is reset by the test while
     reset is asserted. See `docs/reset_policy.md`.
   - **The bug set is hand-written:** 19 macros (7 in `apb_requester`, 6 in each bridge), one RTL decision each, not a mutation campaign.
   - **Tool facts are dated:** Verilator 5.054 (2026-11-01), uvm-core tag 2020.3.1 with
     `+define+UVM_NO_DPI`, under which only `+UVM_TESTNAME` reaches the library.

   ## Lessons learned

   <fill: five to eight bullets in your own words. Prompts: which bug in your own RTL did a checker
   catch first, and which checker; what was harder than you expected (the pipelined AHB driver, the
   reset handling in drivers, the scoreboard ordering); which "obviously right" assumption a seed
   broke; what you would do differently (write the coverage exclusions before coding, inject the
   first bug in Phase 2); what Verilator could not do and how you worked around it.>

   ## Documentation

   - `docs/architecture.md`: the specification every name comes from, with an "as built" section.
   - `docs/memory_map.md`, `docs/reset_policy.md`, `docs/coverage_plan.md`, `docs/bug_injection.md`.
   - `docs/learn/`: the notes I wrote while learning the tools, the protocols, UVM, SVA and Python.
   - `ROADMAP.md` and `roadmap/`: the step-by-step plan this project followed, with every step ticked.

   ## References

   - Arm IHI 0024E, AMBA APB Protocol Specification (APB4 signal set).
   - Arm IHI 0022H.c, AMBA AXI and ACE Protocol Specification, chapter B1 (AXI4-Lite). Later issues
     dropped the AXI4-Lite chapter.
   - Arm IHI 0033C, AMBA AHB Protocol Specification (AHB-Lite subset).
   - Accellera uvm-core, tag 2020.3.1 (IEEE 1800.2-2020 reference implementation).
   - Verilator 5.054, the only simulator used.

   ## License

   MIT, see `LICENSE`.
   ````

4. Fill every placeholder. The coverage numbers come from the whole-covergroup rows of
   `reports/coverage_summary.md` (the rows labeled `(whole covergroup)`); the bug rows from
   `reports/bug_matrix.md` (the `Result` and `Ids seen` columns, plus the label from the first
   `UVM_ERROR` line of each bug log under `sim/runs/bugs/<macro>/`); the trust table from
   `docs/bug_injection.md`. Then:
   ```bash
   grep -n '<fill' README.md
   ```
   must print nothing.
5. Check the rendering on GitHub, because VS Code's preview does not draw Mermaid. Push the branch and open the file in the browser:
   ```bash
   git add README.md
   ```
   ```bash
   git commit -m "Write the README for v1.0.0"
   ```
   ```bash
   git push -u origin feat/phase9-release
   ```
   ```bash
   gh browse README.md --branch feat/phase9-release
   ```
   If `gh browse` rejects the `--branch` flag on your version, run
   ```bash
   gh repo view --web
   ```
   switch the branch selector to `feat/phase9-release` and click `README.md`. The diagram must appear as boxes and arrows, the tables as tables, and the directory tree as a monospaced block. Raw text means a fence is wrong: check that each opening fence is three backticks followed by the language word, and each closing fence is three backticks alone on its line.

**Check:** `grep -n '<fill' README.md` prints nothing; the README states Verilator 5.054, uvm-core 2020.3.1 and `UVM_NO_DPI`, and says that functional coverage was closed on Verilator 5.054; GitHub renders the Mermaid diagram and every table; the Status paragraph's numbers equal the heads of `reports/regression_summary.md` and `reports/bug_matrix.md`.

**Commit:** done in item 5; if you fixed a fence afterwards:
```bash
git add README.md
```
```bash
git commit -m "Fix README formatting"
```
```bash
git push
```

**Report:** the Status paragraph and the Lessons learned section of your README, the output of `grep -n '<fill' README.md`, and one sentence on whether the diagram rendered.

- [ ] 9.1 done

---

### Step 9.2: Documentation pass

**Goal:** the spec stays the spec but says where the build deviated; the four companion documents are complete and agree with the spec and the code; the scaffolding comments are gone from packages and file lists; the changelog has one section per tag and a `1.0.0` section.

**Read:** git note, the section on the changelog; spec sections 4, 5, 7.1, 11 and 12; claims note, the section on the checker trust matrix and the section on filling and publishing it.

**Do:**

1. The "as built" note in `docs/architecture.md`. The spec is never rewritten; deviations are appended. Add these two lines after the line that begins `Frozen on 2026-11-06 after verifying` (the line just before the first `---`):
   ```markdown

   As built (v1.0.0, <fill: date>): the implementation follows this specification. Every place where the code differs from the text is listed in section 14 at the end of this file; the rest of the file is unchanged since it was frozen.
   ```
   Then add at the very end of the file, after section 13 rule 10:
   ```markdown

   ---

   ## 14. As built: deviations from the frozen specification

   Added in Phase 9. One row per place where the code differs from the text above, with the reason. A table that says "none" is a valid result; an empty table that hides a known difference is not.

   | Spec section | The spec says | What was built | Why |
   |--------------|---------------|----------------|-----|
   | <fill> | <fill> | <fill> | <fill> |
   ```
   Where the rows come from: every `### Changed` line in `CHANGELOG.md` (for example, a bin name or a knob default you changed while debugging, or a test you added: that is a row; the Phase 3 note that AXI response delays count from `VALID` is already what section 8.4 says, the Phase 4 partial-strobe predictor rule is already section 8.7 rule 2, and the five coverage exclusions per bridge top are already in the section 11 table: not rows; a table with the single line 'no deviations' is a valid outcome); every "verify when you run it" item whose outcome differed from the note that predicted it (for example the spelling of the covergroup type name in `reports/merged.dat`, or whether `--coverage-user` alone registered the covergroup bins); every bug whose seed in `scripts/bugs.json` is not the one section 12 implies; and every comment in the code that admits a workaround:
   ```bash
   grep -rn -i 'deviat\|workaround\|differs from the spec\|UNVERIFIED' rtl tb scripts Makefile
   ```
   Each hit is either a row in the table or a comment to delete because it is no longer true.
2. `docs/memory_map.md` (written in Phase 2). It must contain three parts: the region table of spec section 4, the `bridge_map_pkg` constants with one sentence on each of the four functions (`in_window`, `is_reg`, `is_mem`, `is_mapped`), and the register table of spec section 5 with its six rules. Open it and compare part by part; copy from the spec whatever is missing. Add this sentence under the title if it is not there: "Offsets are relative to `APB_BASE = 0x4000_0000`. The register model adds registers at offsets and looks them up by base plus offset, so a base of zero would silently break prediction."
3. `docs/reset_policy.md` (written in Phase 6). It must contain the `clk_rst_if` code of spec section 7.1, the reset table of 7.1, the paragraph on what `bridge_apb_model.reset()` and the scoreboard's `ref_mem` do, how `bridge_reset_test` applies its three resets, and the reset-value assertions with the bug that proves each. If any part is missing, use this layout and copy the code and the table from the spec:
   ```markdown
   # Reset policy

   Reset is asserted asynchronously at a random point inside a cycle and released synchronously just after a rising edge (`clk_rst_if.apply_reset`). The base test applies it once for five cycles before traffic; `bridge_reset_test` applies it three more times at random moments during traffic, then continues the traffic.

   ## clk_rst_if

   (the interface from docs/architecture.md section 7.1)

   ## What every component does

   (the table from docs/architecture.md section 7.1)

   ## Memories and mirrors

   `bridge_apb_model.reset()` reloads the seven register reset values and clears the memory (`clear_mem_on_reset = 1` always in this project). The scoreboard clears `apb_q` and `ref_mem` at the same moment, and the test calls `env.regmodel.reset()` while reset is asserted, so the completer, the scoreboard and the register mirror agree after every reset. Real SRAM would keep its contents; this project clears it so that the three cannot disagree.

   ## Partial transfers

   A driver interrupted by reset drives idle levels at once, finishes the in-flight item with `aborted = 1` and calls `item_done`; the sequence skips its checks for an aborted item. Monitors drop the partial transaction and publish nothing, so the scoreboard never sees half a transaction.

   ## Checked by

   | Rule | Checker | Proven by |
   |------|---------|-----------|
   | `a_apb_idle_in_reset` | `apb_sva` | `BUG_APB_PSEL_NOT_RESET` |
   | `a_axi_valid_low_in_reset` | `axi4l_sva` | `BUG_AXI_VALID_IN_RESET` |
   | `a_ahb_readyout_high_in_reset` | `ahb_sva` | `BUG_AHB_READYOUT_LOW_IN_RESET` |
   | `a_ahb_htrans_idle_in_reset` | `ahb_sva` | checks the AHB agent; no RTL bug can reach it |
   ```
4. `docs/coverage_plan.md` (written in Phase 7). It must contain: for each of `cg_apb`, `cg_axi4l` and `cg_ahb`, every coverpoint and cross with its bins and the test expected to reach each bin; the per-top exclusion table (the plan's section 4.4, five rows per bridge top: `cg_apb.cp_gap` `b2b` and `one`, `cg_apb.x_region_err` `<hole,okay>` and `<rsvd,okay>`, `apb_sva` `c_apb_back_to_back`), each with its derivation written before the run; the list of cover properties (`c_apb_*`, `c_axi_*`, `c_ahb_*`) with the test expected to hit each; a closure statement naming the date, the seed counts of `scripts/testlist.json` and the Verilator version; and the cross-check command `verilator_coverage --filter-type covergroup --report hier reports/merged.dat`. If the exclusion table is missing, rebuild it from the `EXCLUSIONS` table of `scripts/cov_report.py` (the plan and that table must agree) and add one row per bin that the final `reports/coverage_summary.md` shows unhit, each with a reason you can defend: "missing stimulus" is not a reason, it is a to-do. A bin you cannot defend is a closure gap; report it before publishing.
5. `docs/bug_injection.md` (written in Phase 8). It must contain: the method (`ifdef` / `else` with the golden code / `endif`, the `BUG_ACTIVE` banner, one macro per build, the golden gate, the `ifdef` grep, the four results `CAUGHT_BY_EXPECTED`, `CAUGHT_BY_OTHER`, `MISSED`, `CONFIG_ERROR`, and the rule that bug-run coverage is never merged); the 19-macro table of spec section 12; the trust table with 39 rows and a final status in every row; and a short list of the `NOT YET TRUSTED` rows grouped by reason (agent-side rules, bounded-liveness rules, no bug in version 1). Count:
   ```bash
   grep -c 'BUG_' docs/bug_injection.md
   ```
   ```bash
   grep -c 'TRUSTED' docs/bug_injection.md
   ```
   The first prints at least 19, the second at least 39. If any `NOT YET TRUSTED` cell lacks one of the three reasons of Phase 8 step 8.7, or the counts sentence at the top of section 6 is missing, Phase 8 is not finished; go back to its last step.
6. Remove the scaffolding comments. During Phases 2 to 8 the packages and file lists carried comment lines that named the step in which a line would be uncommented. Find what is left:
   ```bash
   grep -rn 'step [0-9]' tb flist rtl Makefile scripts verilator
   ```
   ```bash
   grep -rn 'Phase [0-9]' tb flist rtl Makefile scripts verilator
   ```
   Three rules. A whole line that is a comment naming only a step or a phase (`// step 3.11: ...`, `// Phase 5: import ahb_pkg::*;`) is deleted. A teaching comment that mentions a step or a phase is reworded so that it describes the code, not the plan: `// optional second agent in completer role (step 2.11); null = none` in `tb/apb_unit/apb_unit_env.sv` becomes `// optional second agent in completer role; null = none`, and the Phase 8 hook comments such as `// bug hooks (Phase 8): the three decisions a bug macro may change` in `rtl/apb_requester.sv` lose their `(Phase 8)`. `docs/`, `roadmap/`, `ROADMAP.md` and `sandbox/` are left alone; they are supposed to talk about steps. One warning: a commented-out file path in `flist/*.f` means that file is not compiled. If the file exists and the spec's section 9 lists it, that is a hole in your file list, not scaffolding; stop and report it. Then prove that nothing changed:
   ```bash
   make sim TOP=tb_apb_unit TEST=apb_smoke_test
   ```
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_smoke_test
   ```
   ```bash
   make sim TOP=tb_ahb_bridge TEST=bridge_smoke_test
   ```
   and run the two `grep` commands again; both print nothing.
7. `CHANGELOG.md`. Look at its structure:
   ```bash
   grep -n '^## ' CHANGELOG.md
   ```
   If it prints only `## [Unreleased]`, the earlier phases added their lists without renaming the section at each tag. Split it now: one `## [0.N.0] - YYYY-MM-DD` section per tag, newest first, each holding the lines its phase added (the changelog items of each phase file tell you which lines belong to which tag), and an empty `## [Unreleased]` above them. The dates:
   ```bash
   git tag -l --format='%(refname:short) %(creatordate:short)'
   ```
   Then add the `1.0.0` section directly under `## [Unreleased]`:
   ```markdown
   ## [Unreleased]

   ## [1.0.0] - <fill: the day you tag, YYYY-MM-DD>

   ### Added

   - `README.md` with the architecture diagram, quick start, test table, regression, coverage and bug-injection results, the checker trust table and an honest limits section.
   - `docs/architecture.md` section 14 ("as built"); `docs/reset_policy.md`, `docs/coverage_plan.md` and `docs/bug_injection.md` completed and cross-checked against the code.
   - Optional GitHub Actions workflow `.github/workflows/ci.yml`: cached Verilator 5.054 build, smoke test on each top, parser self-test, logs kept as an artifact. (Delete this line if you skip step 9.3.)
   - `reports/` refreshed from a regression, a coverage run and the bug campaign on a clean clone.

   ### Changed

   - Scaffolding comments removed from the packages and file lists.
   - `Makefile`: `LZ4_PREFIX` falls back to `/usr` when Homebrew is absent, so the project builds on Linux. (Delete this line if you skip step 9.3.)
   ```
   Leave the date as `<fill>` until step 9.5; the changelog date is the tag date.

**Check:** the three smoke tests print `=== TEST PASSED ===`; both `grep` sweeps print nothing; `grep -n '^## 14' docs/architecture.md` prints the new section; the four companion documents exist and the two counts of item 5 are at least 19 and 39; `grep -n '^## ' CHANGELOG.md` lists `[Unreleased]`, `[1.0.0]` and `[0.7.0]` down to `[0.1.0]`, every version with a date; `grep -n '<fill' CHANGELOG.md docs/architecture.md docs/memory_map.md docs/reset_policy.md docs/coverage_plan.md docs/bug_injection.md` prints only the two dates you set in step 9.5 (the as-built date and the 1.0.0 date).

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Complete the documentation set, remove scaffolding comments, add the 1.0.0 changelog section"
```
```bash
git push
```

**Report:** the three banner lines, the (empty) output of the two sweeps, the output of `grep -n '^## ' CHANGELOG.md`, and the rows of your section 14 table.

- [ ] 9.2 done

---

### Step 9.3 (optional): Continuous integration with GitHub Actions

**Goal:** every push to `main` and every pull request builds Verilator 5.054 once (later runs restore it from a cache), fetches the UVM library, runs the smoke test on each of the three tops and the parser self-test, and keeps the simulation logs as a downloadable artifact.

This step is optional. What it costs: the first run compiles Verilator from source on a four-core Linux runner, which the research did not time (expect 20 to 40 minutes), then compiles the UVM library three times, once per top, each taking longer than on your Mac. Plan on one to two hours of waiting for the first green run, during which you can do step 9.4 on your Mac. Later runs restore Verilator from the cache and take roughly the time of three UVM builds. What it buys: a reviewer sees a green check next to the latest commit and can download the logs without installing anything. What it does not buy: evidence. The regression, coverage and bug reports of step 9.4 are the evidence, with or without CI. If this step fails twice for a reason you cannot fix in ten minutes, skip it as described in item 5 and move on.

**Read:** Python note, the sections on day-to-day commands (the self-test line) and on how `regress.py` builds through the Makefile; toolchain note, the Makefile section. GitHub Actions itself is explained inside this step: a workflow is a YAML file under `.github/workflows/`; GitHub runs its jobs on a fresh Ubuntu virtual machine for each event; a job is a list of steps that either run shell commands or call a published action such as `actions/checkout`.

**Do:**

1. Ubuntu has no Homebrew, so the Makefile's lz4 line must not fail there. In `Makefile` replace the line
   ```make
   LZ4_PREFIX := $(shell brew --prefix lz4)
   ```
   with
   ```make
   LZ4_PREFIX := $(shell brew --prefix lz4 2>/dev/null || echo /usr)
   ```
   On your Mac `brew` answers and nothing changes. On Linux `brew` is missing, its error message goes to `/dev/null`, and the variable becomes `/usr`, where Ubuntu's `liblz4-dev` and `zlib1g-dev` put their headers and libraries. Prove the Mac side:
   ```bash
   make vars TOP=tb_apb_unit
   ```
   ```bash
   make sim TOP=tb_apb_unit TEST=apb_smoke_test
   ```
2. ```bash
   mkdir -p .github/workflows
   ```
   Create `.github/workflows/ci.yml`. YAML is indentation-sensitive like Python: two spaces per level, never tabs.
   ```yaml
   # Continuous integration for amba-bridge-uvm-vip (optional, roadmap step 9.3).
   # Ubuntu's packaged Verilator is too old for covergroups and UVM, so the verilator
   # job builds v5.054 from source once; later runs restore it from the cache.
   name: CI

   on:
     push:
       branches: [main]
     pull_request:

   env:
     VERILATOR_TAG: v5.054

   jobs:
     selftest:
       name: Python parser self-test
       runs-on: ubuntu-latest
       timeout-minutes: 10
       steps:
         - uses: actions/checkout@v7
         - name: Run the unittest self-test of regress.py
           run: python3 -m unittest -v scripts/test_parse_log.py

     verilator:
       name: Verilator 5.054 (cached build)
       runs-on: ubuntu-latest
       timeout-minutes: 90
       steps:
         - name: Restore Verilator from the cache
           id: cache
           uses: actions/cache@v6
           with:
             path: ~/verilator-install
             key: verilator-${{ runner.os }}-${{ env.VERILATOR_TAG }}
         - name: Build Verilator from source (only when the cache missed)
           if: steps.cache.outputs.cache-hit != 'true'
           run: |
             sudo apt-get update
             sudo apt-get install -y git help2man perl python3 make g++ autoconf automake flex bison libfl2 libfl-dev zlib1g zlib1g-dev
             git clone --depth 1 --branch "$VERILATOR_TAG" https://github.com/verilator/verilator "$HOME/verilator-src"
             cd "$HOME/verilator-src"
             autoconf
             ./configure --prefix="$HOME/verilator-install"
             make -j "$(nproc)"
             make install
         - name: Print the version
           run: $HOME/verilator-install/bin/verilator --version

     smoke:
       name: Smoke test on each top
       needs: verilator
       runs-on: ubuntu-latest
       timeout-minutes: 90
       steps:
         - uses: actions/checkout@v7
         - name: Restore Verilator from the cache
           uses: actions/cache@v6
           with:
             path: ~/verilator-install
             key: verilator-${{ runner.os }}-${{ env.VERILATOR_TAG }}
         - name: Stop early if the cache did not restore
           run: test -x "$HOME/verilator-install/bin/verilator"
         - name: Install the z3 solver and what the generated model links against
           run: |
             sudo apt-get update
             sudo apt-get install -y make g++ perl python3 zlib1g-dev liblz4-dev z3
         - name: Fetch the UVM library (tag 2020.3.1)
           run: bash scripts/get_uvm.sh
         - name: Smoke test on the three tops
           run: |
             export PATH="$HOME/verilator-install/bin:$PATH"
             verilator --version
             python3 scripts/regress.py --top tb_apb_unit     --test apb_smoke_test    --seeds 1 --jobs 1 --timeout 1800
             python3 scripts/regress.py --top tb_axi4l_bridge --test bridge_smoke_test --seeds 1 --jobs 1 --timeout 1800
             python3 scripts/regress.py --top tb_ahb_bridge   --test bridge_smoke_test --seeds 1 --jobs 1 --timeout 1800
         - name: Keep the logs even when a step failed
           if: always()
           uses: actions/upload-artifact@v7
           with:
             name: sim-runs
             path: |
               sim/runs/**/sim.log
               sim/runs/**/cmd.txt
               reports/regression_summary.md
             if-no-files-found: ignore
   ```
   How to read it:
   - `on:` names the events. `push` to `main` and every `pull_request` start the three jobs.
   - `selftest` runs the `unittest` file of the Python note with the runner's own Python 3; the runner has `python3` preinstalled, and the runner script needs no third-party package.
   - `verilator` asks `actions/cache` for a saved copy of `~/verilator-install` under a key that contains the tag. On the first run the key does not exist, `cache-hit` is not `true`, and the build step runs the installation steps from Verilator's own install guide (`autoconf`, `./configure --prefix`, `make`, `make install`); at the end of the job the action saves the directory under that key. On later runs the key matches, the build step is skipped, and the job takes a minute. The key must change whenever the thing cached changes, which is why it contains `VERILATOR_TAG`.
   - `smoke` waits for `verilator` (`needs:`), restores the same cache, checks that the binary is really there, installs the development libraries the generated C++ model links against, and the `z3` package: Verilator runs an external SMT solver for every `randomize()` with constraints, and the smoke sequences use `randomize() with {...}` (toolchain note section 2.4), fetches the UVM library with the same script the README names (the Makefile defaults `UVM_HOME` to `uvm/uvm-core` under the repository, so no `export` is needed), and runs the smallest test of each top through `regress.py` exactly as a user would. `--jobs 1` keeps one simulation at a time on a small machine; `--timeout 1800` is the wall-clock limit per simulation in seconds.
   - `if: always()` makes the upload step run even when an earlier step failed, so a red run still leaves you the logs. The artifact appears on the run's page under "Artifacts".
   - `timeout-minutes` is GitHub's limit per job. The default is 360; the values here fail fast instead of burning the free minutes of a public repository.
   Two things to verify when you run it, because the research could not: that a cache saved by the `verilator` job is visible to the `smoke` job of the same run on the very first run (if the "Stop early" step fails on the first run only, rerun the workflow once; the cache exists from then on), and that the runner has enough memory for Verilator's `-j 0` C++ compile of the UVM library (item 5 says what to do if not).
3. Commit, push, and open a draft pull request so that the `pull_request` event runs the workflow before the real review in step 9.5:
   ```bash
   git add -A
   ```
   ```bash
   git commit -m "Add GitHub Actions workflow: cached Verilator build, smoke tests, parser self-test"
   ```
   ```bash
   git push
   ```
   ```bash
   gh pr create --draft --fill
   ```
   ```bash
   gh pr checks --watch
   ```
   `--watch` refreshes until every check has finished; it can take over an hour the first time. Control-C stops watching without stopping the run. To look later:
   ```bash
   gh run list --workflow=ci.yml --limit 3
   ```
4. When a check is red, read the failing step's log first:
   ```bash
   gh run view --log-failed
   ```
   (it asks which run if there are several; pick the newest). Then the fallbacks of item 5.
5. Fallbacks, in this order. If the `verilator` job fails inside `apt-get`, `configure` or `make` with a message about a missing program or header, the fix is one package name added to the `apt-get install` line; try once. If the `verilator` job hits its 90-minute limit, raise its `timeout-minutes` to `180` once; if it still does not finish, skip CI. If the `smoke` job hits its limit, delete the two bridge lines so that only `tb_apb_unit` runs, which still proves that the flow builds on Linux; if even that times out, skip CI. If the smoke log ends with `Killed` or `virtual memory exhausted`, the UVM C++ compile needs more memory than the runner has with `-j 0`; skip CI rather than change the spec's build line. If any step fails twice for a reason you cannot name, skip CI. Skipping CI means:
   ```bash
   git rm .github/workflows/ci.yml
   ```
   then delete the two "(Delete this line if you skip step 9.3.)" lines from `CHANGELOG.md`, delete the `(see .github/workflows/ci.yml)` reference from the README's quick start, keep the Makefile fallback of item 1 (it is harmless and correct), and commit:
   ```bash
   git add -A
   ```
   ```bash
   git commit -m "Remove the CI workflow; the runner cannot build the project in time"
   ```
   ```bash
   git push
   ```
   Write the reason in your report. The local reports of step 9.4 remain the evidence and the README does not depend on CI.
6. Only when all three checks are green: add the status badge under the README title, replacing `<you>` with your GitHub username:
   ```markdown
   [![CI](https://github.com/<you>/amba-bridge-uvm-vip/actions/workflows/ci.yml/badge.svg)](https://github.com/<you>/amba-bridge-uvm-vip/actions/workflows/ci.yml)
   ```
   The badge shows the latest run on the default branch, so it turns green after the merge in step 9.5. Also add the line `  .github/workflows/       ci.yml` to the README's directory layout block, under the `.vscode/` line. Commit both:
   ```bash
   git add README.md
   ```
   ```bash
   git commit -m "Add the CI badge"
   ```
   ```bash
   git push
   ```
   The push to the pull request branch runs the workflow once more, this time with the Verilator cache warm, which is your second check below.

**Check:** `gh pr checks` shows the three checks `Python parser self-test`, `Verilator 5.054 (cached build)` and `Smoke test on each top` passing; the run page lists the artifact `sim-runs`; the second run's `verilator` job log contains `Cache restored from key: verilator-Linux-v5.054` and the job finished in about a minute; the smoke job log prints `Verilator 5.054` and three `1 runs, 0 not as expected` lines. If you skipped the step: `ls .github` prints nothing, the changelog has no CI lines and `grep -c 'ci.yml' README.md` prints `0`.

**Commit:** items 3 and 6, or the skip commit of item 5.

**Report:** the output of `gh pr checks`, the run URL, the `verilator --version` line and the three runner lines from the smoke log, and the durations of the two runs (`gh run view <id>` prints them); or the one-line skip reason.

- [ ] 9.3 done (or skipped, with the reason in the report)

---

### Step 9.4: Final regression, coverage run and bug campaign from a clean clone

**Goal:** prove that the README's quick start works on a machine that has never seen the project: a fresh clone, the UVM fetch script, the full regression, the coverage run and the bug campaign, each exiting 0. Then commit the refreshed reports, because the README quotes their numbers.

**Read:** Python note, the sections on day-to-day commands, on judging a run and on coverage mode; your own README quick start.

**Do:**

1. The clone comes from GitHub, not from your folder, so everything must be pushed first:
   ```bash
   git status --short
   ```
   ```bash
   git push
   ```
   `git status --short` prints nothing.
2. Clone the phase branch into a new folder outside the repository:
   ```bash
   git clone --branch feat/phase9-release git@github.com:<you>/amba-bridge-uvm-vip.git ~/dev/release-check
   ```
   ```bash
   cd ~/dev/release-check
   ```
   Replace `<you>` with your GitHub username. From here to item 9 every command runs inside `~/dev/release-check`, not in `$REPO`.
3. Point `UVM_HOME` at the clone's own copy, in this Terminal window only. Your `~/.zprofile` exports `UVM_HOME` to the library under `~/dev/amba-bridge-uvm-vip`, and `make` takes variables from the environment, so without this line the clone would silently use the other folder's library and prove less than the README claims:
   ```bash
   export UVM_HOME=$PWD/uvm/uvm-core
   ```
   ```bash
   bash scripts/get_uvm.sh
   ```
   ```bash
   ls uvm/uvm-core/src/uvm_pkg.sv
   ```
4. The README's first command, exactly as written there:
   ```bash
   make sim TOP=tb_apb_unit TEST=apb_smoke_test
   ```
5. The regression, timed. `time` prints the wall-clock seconds at the end; `echo $?` prints the exit status of the last command, which the README promises is 0:
   ```bash
   time python3 scripts/regress.py --jobs 4
   ```
   ```bash
   echo $?
   ```
   The runner's last line is `<N> runs, 0 not as expected; see .../reports/regression_summary.md` (the runner prints the report's full path) and the status is `0`. If a run fails, it is a real failure or a seed-dependent one, and neither may be published. Reproduce it with the Re-run column of `reports/regression_summary.md`, apply the debugging protocol of `ROADMAP.md` section 6, fix on the branch in `$REPO` (never in the clone), push, run `git pull` in the clone, and start item 5 again.
6. Coverage:
   ```bash
   time python3 scripts/regress.py --cov --jobs 4
   ```
   ```bash
   echo $?
   ```
   ```bash
   ls reports/
   ```
   Expect `merged.dat`, one `merged_<top>.dat` per top and a fresh `coverage_summary.md`. The closure check: in `reports/coverage_summary.md`, in the tables for `merged_tb_axi4l_bridge.dat` and `merged_tb_ahb_bridge.dat`, every coverpoint and cross row has Bins hit equal to Bins total, except rows whose missing bins `docs/coverage_plan.md` excludes with a reason (the five rows of its section 4.4 per bridge top: `cg_apb.cp_gap` `b2b` and `one`, `cg_apb.x_region_err` `<hole,okay>` and `<rsvd,okay>`, and the cover `c_apb_back_to_back`), and every other `c_*` row has Hits above zero. Any other row with Bins hit below Bins total is a closure gap: stop and report, because the README says closed. Cross-check one table against the tool itself:
   ```bash
   verilator_coverage --filter-type covergroup --report hier reports/merged_tb_ahb_bridge.dat
   ```
   The percentages per coverpoint must equal the script's table.
7. The bug campaign. It builds the golden tops, then one build per macro, so it is the longest of the three; builds run one after another and only the simulations use `--jobs`:
   ```bash
   time python3 scripts/regress.py --bugs --jobs 4
   ```
   ```bash
   echo $?
   ```
   The last line is `19 of 19 bugs CAUGHT_BY_EXPECTED; see .../reports/bug_matrix.md` and the status is `0`. A `MISSED`, `CAUGHT_BY_OTHER` or `CONFIG_ERROR` row is a Phase 8 problem: read the claims note's section on classifying bug runs, fix in `$REPO`, and rerun this item. Never edit `expect_ids` to turn a row green without a reason written in the commit message.
8. Copy the refreshed reports into the main repository and look at what changed. The per-top `merged_<top>.dat` files are copied too: the README's coverage table is per top, and a reader must be able to reproduce it with `scripts/cov_report.py`:
   ```bash
   cp reports/regression_summary.md reports/coverage_summary.md reports/bug_matrix.md reports/merged*.dat ~/dev/amba-bridge-uvm-vip/reports/
   ```
   ```bash
   cd ~/dev/amba-bridge-uvm-vip
   ```
   ```bash
   git status --short
   ```
   ```bash
   git diff --stat reports/
   ```
   If `git status` shows a `merged_<top>.dat` as untracked, Phase 7 committed only `merged.dat`; add the per-top files now with the rest.
9. Update the README with the new facts: the date and the run count in the Status paragraph and in the Regression section come from the first lines of the new `reports/regression_summary.md` and `reports/bug_matrix.md` (seeds are drawn afresh on every run, so the counts stay and the date changes); the coverage numbers from the whole-covergroup rows of the new `reports/coverage_summary.md`; the three `time` results into the quick-start paragraph (the `total` seconds, rounded to minutes). Then:
   ```bash
   grep -n '<fill' README.md
   ```
   prints nothing.
10. Remove the clone, typing the path exactly, because `rm -rf` deletes without asking. Then close this Terminal window: its `UVM_HOME` points at the folder you just deleted, and a new window takes the value from `~/.zprofile` again.
    ```bash
    rm -rf ~/dev/release-check
    ```

**Check:** the three `echo $?` printed `0`; the runner's last lines read `<N> runs, 0 not as expected` (twice, once with coverage) and `19 of 19 bugs CAUGHT_BY_EXPECTED`; the closure check of item 6 found no row without a written reason; `git diff --stat reports/` lists the changed reports; the README's Status paragraph equals the report heads; `grep -n '<fill' README.md` prints nothing; `make sim TOP=tb_apb_unit TEST=apb_smoke_test` in a new Terminal window in `$REPO` still passes (proof that `UVM_HOME` is back to normal).

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Refresh reports from a clean-clone regression, coverage run and bug campaign"
```
```bash
git push
```

**Report:** the three final runner lines, the three exit codes, the three `time` results, the first three lines of each of the three reports, and the output of `git diff --stat reports/`.

- [ ] 9.4 done

---

### Step 9.5: Release v1.0.0

**Goal:** the phase merged, the tag and the GitHub release published, the repository presented (description, topics, pin) and a bundle backup in Google Drive.

**Read:** git note, the sections on tags and releases, on the bundle backup and on profile polish.

**Do:**

1. Fill the two remaining dates with today's date in `YYYY-MM-DD` form: the `1.0.0` heading in `CHANGELOG.md` and the as-built line in `docs/architecture.md`. Today's date in that form:
   ```bash
   date +%Y-%m-%d
   ```
   Then:
   ```bash
   grep -n '<fill' README.md CHANGELOG.md docs/architecture.md docs/memory_map.md docs/reset_policy.md docs/coverage_plan.md docs/bug_injection.md
   ```
   must print nothing.
2. Tick the boxes 9.1 to 9.5 in this file (9.6 is ticked after the release, in that step). Commit and push:
   ```bash
   git add -A
   ```
   ```bash
   git commit -m "Set the release date, tick Phase 9"
   ```
   ```bash
   git push
   ```
3. The pull request. If you opened a draft in step 9.3:
   ```bash
   gh pr ready
   ```
   otherwise:
   ```bash
   gh pr create --fill
   ```
   Then:
   ```bash
   gh pr view --web
   ```
   Read the diff once more, top to bottom. It is the last review before the tag. Open the rendered README on the branch as in step 9.1 (`gh browse README.md --branch feat/phase9-release`) and check the diagram and every table; open `docs/architecture.md` the same way and read section 14. If CI exists, wait for it:
   ```bash
   gh pr checks --watch
   ```
   Merge, return to `main`:
   ```bash
   gh pr merge --merge --delete-branch
   ```
   ```bash
   git switch main
   ```
   ```bash
   git pull
   ```
4. Tag and release. The tag message describes what works at this tag; `--generate-notes` writes the release notes from the merged pull requests:
   ```bash
   git tag -a v1.0.0 -m "Release 1.0.0: AXI4-Lite-to-APB and AHB-Lite-to-APB bridges verified with reusable UVM VIP, closed functional coverage, 19 injected bugs caught"
   ```
   ```bash
   git push origin v1.0.0
   ```
   ```bash
   gh release create v1.0.0 --generate-notes --title "v1.0.0 AMBA bridge verification with reusable UVM VIP"
   ```
   ```bash
   git tag -l
   ```
   The list runs from `v0.1.0` to `v0.7.0` and ends with `v1.0.0`.
5. Description and topics. Topics are lower-case words with hyphens, at most 50 characters each and at most 20 per repository:
   ```bash
   gh repo edit --description "UVM verification of AXI4-Lite-to-APB and AHB-Lite-to-APB bridges on Verilator: reusable APB, AXI4-Lite and AHB-Lite agents, shared scoreboard and register model, bound SVA, closed functional coverage, 19 injected bugs caught"
   ```
   ```bash
   gh repo edit --add-topic uvm --add-topic systemverilog --add-topic amba --add-topic axi4-lite --add-topic ahb-lite --add-topic apb --add-topic verilator --add-topic functional-coverage --add-topic sva
   ```
   ```bash
   gh repo view --web
   ```
   On the page the description and the nine topics stand under "About" on the right, the release under "Releases", and the README renders below with the diagram.
6. Pin the repository, in the browser: click your profile picture, then "Your profile"; click "Customize your pins"; tick `amba-bridge-uvm-vip`; click "Save pins". Pinned repositories are the first thing on a profile page, right after the resume in a recruiter's reading order.
7. The bundle backup. A bundle is one file holding the whole history, so syncing it through Google Drive is harmless, unlike syncing a repository. Find the exact Drive folder name first:
   ```bash
   ls ~/Library/CloudStorage
   ```
   With the name it prints (the Phase 0 setup used `GoogleDrive-kapil.r.tripathy@gmail.com`; use yours), write the bundle next to the plan files and verify it:
   ```bash
   git bundle create "$HOME/Library/CloudStorage/GoogleDrive-kapil.r.tripathy@gmail.com/My Drive/ClaudeAMBA/amba-bridge-uvm-vip-v1.0.0.bundle" --all
   ```
   ```bash
   git bundle verify "$HOME/Library/CloudStorage/GoogleDrive-kapil.r.tripathy@gmail.com/My Drive/ClaudeAMBA/amba-bridge-uvm-vip-v1.0.0.bundle"
   ```
   The quotes are there because the path contains spaces and an `@`. `verify` lists the refs the bundle contains and ends with a line saying the file `is okay`. A backup you never restored is a hope, so try the restore once into a scratch folder (the git note marks this clone form as unverified by the research; if it fails, say so in the report and rely on GitHub as the restore path):
   ```bash
   git clone "$HOME/Library/CloudStorage/GoogleDrive-kapil.r.tripathy@gmail.com/My Drive/ClaudeAMBA/amba-bridge-uvm-vip-v1.0.0.bundle" ~/dev/bundle-test
   ```
   ```bash
   git -C ~/dev/bundle-test tag -l
   ```
   ```bash
   rm -rf ~/dev/bundle-test
   ```

**Check:** `gh pr list` prints nothing; `git log --oneline | head -3` on `main` shows the merge commit; `git tag -l` lists eight tags ending in `v1.0.0`; the release page shows generated notes; the repository page shows the description, nine topics and the release, and renders the README diagram; your profile shows the pin; `git bundle verify` ended with `is okay`; the bundle clone listed the same tags.

**Commit:** none after the merge; the tag is the record.

**Report:** the release URL, the output of `git tag -l`, the last line of `git bundle verify`, and whether the bundle clone listed the tags.

- [ ] 9.5 done

---

### Step 9.6: Resume alignment and interview rehearsal

**Goal:** you can point from every phrase of the resume text to the file or report that proves it, and you can answer the ten standard questions in two sentences each, naming the artifact.

**Read:** the resume text at the top of `ROADMAP.md`; claims note, the claims table and the ten interview questions.

**Do:**

1. The table. Each row quotes a phrase of the resume text word for word, names the artifact that makes it true, and names the proof you open when asked. Read it with the repository open in VS Code and click into every file it names; a phrase whose proof you cannot find in two clicks is a phrase you must either prove or remove from the resume.

   | Resume phrase | Artifact (file or class) | Proof you open |
   |---------------|--------------------------|----------------|
   | "reusable UVM agents for AXI4-Lite, AHB-Lite and APB" | `apb_pkg` in `tb/apb/`, `axi4l_pkg` in `tb/axi4l/`, `ahb_pkg` in `tb/ahb/`; the APB agent in three roles: requester (`tb_apb_unit`), completer (both bridge tops), passive (`bridge_passive_apb_test`) | the same `tb/apb/*.sv` lines in all three `flist/*.f`; the `print_topology` block of the three tops' logs; the `apb_agent_pair_test` log (two APB agents, no RTL) |
   | "config objects" | `apb_config`, `axi4l_config`, `ahb_config`, `bridge_env_config`; knobs read by the base test with `$value$plusargs` and stored in the config | one run with `PLUSARGS="+max_wait=8 +slverr_pct=20"` changes behavior with no rebuild; `grep -rn plusargs tb/apb tb/axi4l tb/ahb` prints nothing, because agents read knobs only from their config |
   | "active and passive modes" | `is_active` in every config; `apb_agent.build_phase` builds only `apb_monitor` and `apb_coverage` when `UVM_PASSIVE` | `bridge_passive_apb_test` on both tops (`+define+USE_RTL_COMPLETER`): the topology shows the monitor and coverage and no `cmp_driver`, and `SB_SUMMARY` still counts every transfer |
   | "verified AXI4-Lite-to-APB and AHB-Lite-to-APB bridges" | `rtl/axi4l_to_apb_bridge.sv`, `rtl/ahb_to_apb_bridge.sv`, both instantiating `rtl/apb_requester.sv` | `reports/regression_summary.md` (every test of spec section 10 on both tops, several seeds), `reports/coverage_summary.md`, `reports/bug_matrix.md`: "verified" is the three together |
   | "share one APB responder, register model and scoreboard" | `apb_agent` in completer role with `apb_completer_driver` and `bridge_apb_model`; `bridge_reg_block` with `bridge_reg_predictor` and the adapters; `bridge_scoreboard`; all built once by `bridge_env` | the same class names in both tops' topology; `tb/env/bridge_env.sv` has one build path with `upstream_kind` branches only for the upstream agent, its converter and the `set_sequencer` adapter choice |
   | "Checked data end to end with a reference-memory scoreboard" | `ref_mem` in `bridge_scoreboard`, byte-strobed, memory region; ids `SB_RDATA_MISMATCH`, `SB_REF_MEM_MISMATCH`, `SB_FIELD_MISMATCH` | the `BUG_AXI_STRB_ALL_ONES`, `BUG_AHB_EARLY_READYOUT` and `BUG_AHB_PSTRB_IGNORES_HADDR` rows of `reports/bug_matrix.md` |
   | "an explicitly predicted UVM register model" | `set_auto_predict(0)` and `set_check_on_read(1)` in `bridge_env.build_phase`, `bridge_reg_predictor` connected to `apb_agent.monitor.ap` in `bridge_env.connect_phase`; `docs/architecture.md` section 8.7 | `grep -n 'set_auto_predict' tb/env/bridge_env.sv`; the three register tests passing on both tops in `reports/regression_summary.md` |
   | "bound SVA checkers for handshake stability" | `a_axi_awvalid_stable`, `a_axi_wvalid_stable`, `a_axi_arvalid_stable`, `a_axi_bvalid_stable`, `a_axi_rvalid_stable` in `tb/sva/axi4l_sva.sv`; `a_apb_stable_ctrl`, `a_apb_stable_wdata` in `tb/sva/apb_sva.sv`; the `bind` lines in `tb/sva/tb_axi4l_bridge_binds.sv` and `tb_ahb_bridge_binds.sv` | the `checker alive:` lines at the top of every bridge log; the `BUG_AXI_BVALID_DROP`, `BUG_AXI_RDATA_UNSTABLE` and `BUG_APB_ADDR_CHANGES_IN_ACCESS` rows |
   | "APB setup/access phases" | `a_apb_first_cycle_is_setup`, `a_apb_setup_one_cycle`, `a_apb_access_holds_until_ready`, `a_apb_penable_drops_after_ready`, `a_apb_no_penable_without_psel` | the `BUG_APB_PENABLE_EARLY` and `BUG_APB_IGNORE_PREADY` rows |
   | "AHB pipelining" | `pipelined = 1` in `ahb_manager_driver`; `a_ahb_pipelining_lockstep` in `tb/sva/ahb_sva.sv`; cover `c_ahb_back_to_back`; bin `cg_ahb.cp_gap.b2b`; `ahb_pipeline_test` | the `BUG_AHB_NO_HREADY_QUAL` row; `c_ahb_back_to_back` and `cg_ahb.cp_gap` with counts above zero in `reports/coverage_summary.md` |
   | "Stressed random APB wait states" | `min_wait_states`, `max_wait_states` (`+min_wait=`, `+max_wait=`); `bridge_wait_test`, `bridge_stress_test`; the `MAX_APB_WAIT_STATES = 16` bound | `cg_apb.cp_wait` bins `zero`, `one`, `few`, `many` all hit in `reports/coverage_summary.md`; `c_apb_read_waited` above zero |
   | "slave errors" | `slverr_pct`, `err_on_unmapped`, `err_rdata`; `bridge_err_test`; `SB_RESP_MISMATCH`; covers `c_apb_slverr`, `c_axi_slverr_b`, `c_axi_slverr_r`, `c_ahb_error` | the `BUG_APB_IGNORE_PSLVERR`, `BUG_AXI_RRESP_EXOKAY` and `BUG_AHB_ERROR_ONE_CYCLE` rows; the cover counts |
   | "back-to-back transfers" | `bridge_b2b_test` (AXI: response delays zero, request delays 0 to 1, AW and W in every order; AHB: `pipelined = 1`); covers `c_axi_aw_before_w`, `c_axi_w_before_aw`, `c_axi_same_cycle`, `c_ahb_back_to_back` | the cover counts in `reports/coverage_summary.md`; `cg_apb.cp_gap.b2b` excluded with its reason in `docs/coverage_plan.md` (a bridge needs cycles between two APB transfers) |
   | "mid-traffic reset" | `clk_rst_if.apply_reset`, `bridge_reset_test`, the reset table in `docs/reset_policy.md`; `a_apb_idle_in_reset`, `a_axi_valid_low_in_reset`, `a_ahb_readyout_high_in_reset`; `aborted = 1` in the drivers | the `BUG_APB_PSEL_NOT_RESET`, `BUG_AXI_VALID_IN_RESET` and `BUG_AHB_READYOUT_LOW_IN_RESET` rows |
   | "closed functional coverage over seeded regressions" | `scripts/regress.py --cov`, the seed counts in `scripts/testlist.json`, `reports/merged_<top>.dat`, `scripts/cov_report.py`, `reports/coverage_summary.md`, `docs/coverage_plan.md` | every bin hit or excluded with a reason, per bridge top, in `reports/coverage_summary.md`; the exclusion table written before the run |
   | "confirmed each checker catches deliberately injected RTL bugs" | the 19 `BUG_*` blocks in `rtl/`, `scripts/bugs.json`, `scripts/regress.py --bugs`, `reports/bug_matrix.md`, the trust table in `docs/bug_injection.md` | 19 rows `CAUGHT_BY_EXPECTED`; the trust count in the README with the `NOT YET TRUSTED` rows listed and explained. In an interview say "each checker the campaign could reach"; the README says which it could not and why |

2. Prove three rows live, the way you would in an interview, from a new Terminal window in `$REPO`. The passive agent:
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_passive_apb_test DEFINES=+define+USE_RTL_COMPLETER PLUSARGS="+n_items=100"
   ```
   In the topology table the APB agent has `monitor` and `coverage` and no `cmp_driver`; the banner is `=== TEST PASSED ===`. One injected bug:
   ```bash
   python3 scripts/regress.py --bug BUG_APB_PENABLE_EARLY
   ```
   The runner prints `1 of 1 bugs CAUGHT_BY_EXPECTED`; the log under `sim/runs/bugs/BUG_APB_PENABLE_EARLY/bridge_smoke_test/seed_1/sim.log` contains `BUG_ACTIVE: BUG_APB_PENABLE_EARLY`, a `UVM_ERROR` line with `[APB_SVA]` and `a_apb_first_cycle_is_setup`, and ends with `=== TEST FAILED ===` or, when the quit count of ten errors stops the run first (Phase 8 step 8.2 item 7), with the UVM summary alone. The explicit prediction:
   ```bash
   grep -n 'set_auto_predict\|set_check_on_read\|predictor.bus_in' tb/env/bridge_env.sv
   ```
   Three lines: auto-prediction off, check on read on, the APB monitor feeding the predictor. Then put the reports back as committed: a single-bug run rewrites `reports/bug_matrix.md` with one row, and the committed reports come only from the full runs of step 9.4:
   ```bash
   git checkout -- reports/
   ```
   ```bash
   git status --short
   ```
   prints nothing.
3. The ten questions. Write your answers, two sentences each, naming the artifact, in a private text file outside the repository (your Google Drive folder is fine for this one), without opening the claims note. Then open the note's section on the ten questions and compare; fix yours where they differ in substance, not in wording.
   1. How do you know your checkers actually work? (name `reports/bug_matrix.md` and the trust table)
   2. What is the golden gate and why do you need it? (name `regress.py --bugs` and the order it enforces)
   3. How do you know the bug you measured was really in the binary? (name the `ifdef` grep, the one-macro build directory and the `BUG_ACTIVE` banner)
   4. Name a bug only an assertion can catch, and one only the scoreboard can catch. (`BUG_APB_PENABLE_EARLY` and `BUG_APB_IGNORE_PSLVERR`)
   5. Why is the register model predicted from the APB monitor instead of auto-predicted? (name `set_auto_predict(0)` and `bridge_reg_predictor`)
   6. Why does the scoreboard never predict `PSLVERR`? (name `SB_RESP_MISMATCH` and spec section 7.2)
   7. What does "AHB pipelining" mean and how did you verify it? (name `pipelined = 1`, `a_ahb_pipelining_lockstep`, `c_ahb_back_to_back`, `BUG_AHB_NO_HREADY_QUAL`)
   8. Your scoreboard receives the APB item before the upstream item. Why, and what if you had assumed the opposite? (name `apb_q`, `SB_MISSING_APB`, `SB_EXTRA_APB`)
   9. How did you handle a reset in the middle of traffic? (name `docs/reset_policy.md`, `aborted = 1`, the three reset-value assertions)
   10. What can your setup not show? (name the honest limits section of the README)
4. Tick the box below and commit it directly on `main`. This is the one exception to the branch rule in this project: a one-character change to a plan file, after the release, with nothing else in the commit.
   ```bash
   git add roadmap/phase9_release.md
   ```
   ```bash
   git commit -m "Tick step 9.6; project complete"
   ```
   ```bash
   git push
   ```

**Check:** every file and class named in the table exists in the repository (`ls` the paths, `grep -rn` the class names); the three live proofs behaved as described; `git status --short` is clean after `git checkout -- reports/`; you answered the ten questions without the note and your answers name the same artifacts as the note's.

**Report:** your ten answers, and the rows of the table you could not prove from the repository alone (the expected answer is none).

- [ ] 9.6 done

---

Phase 9 and the project are complete when every box in this file is ticked and pushed, `git tag -l` ends with `v1.0.0`, and the repository is pinned on your profile. Every phrase of the resume text at the top of `ROADMAP.md` now has a file behind it; for its last phrase say 'each checker the campaign could reach' (step 9.6), because the trust table leaves the agent-side, bounded-liveness and un-bugged rules `NOT YET TRUSTED`.

A version 1.1, if you ever want one, starts with a spec update and a `CHANGELOG.md` entry, never with a quiet edit: the stretch goals listed in the README's honest limits (`DECERR` and out-of-window addresses, AHB bursts, a sequence-driven APB responder, parameterized widths, `HPROT` to `PPROT`, line coverage of `rtl/`), and seven one-line bug macros for the RTL-facing rules that version 1 left `NOT YET TRUSTED` (`a_apb_setup_one_cycle`, `a_apb_penable_drops_after_ready`, `a_apb_no_penable_without_psel`, `a_apb_stable_wdata`, `a_axi_r_after_ar`, `a_ahb_error_two_cycles`, `a_ahb_error_ends`), which would change the frozen table of spec section 12.
