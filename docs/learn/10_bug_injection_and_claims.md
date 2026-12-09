# Bug injection and the resume claims

Read this before Phase 10 of the roadmap (the bug campaign) and again before you write the README. It explains how each phrase of the resume text is backed by a file, a test or a report in the repository, how deliberate bugs are put into the RTL and taken out again, how the results are classified and published, and what the README must admit. Every name comes from `docs/architecture.md`, called "the spec" below; when the research notes or a tutorial use a different name, the spec wins.

Terms are defined the first time they appear. "SV note 3.3" means section 3.3 of `02_systemverilog_essentials.md`, "SVA note 8" means section 8 of `07_sva_crash_course.md`, "Python note 3.2" means section 3.2 of `08_python_regression.md`, and "spec 12" means section 12 of `docs/architecture.md`.

---

## 1. What this note is for

The text being proven (its last phrase as qualified in Phase 9 step 9.6: each checker the campaign could reach):

> Built reusable UVM agents for AXI4-Lite, AHB-Lite and APB (config objects, active and passive modes), and verified AXI4-Lite-to-APB and AHB-Lite-to-APB bridges that share one APB responder, register model and scoreboard. Checked data end to end with a reference-memory scoreboard and an explicitly predicted UVM register model, plus bound SVA checkers for handshake stability, APB setup/access phases and AHB pipelining. Stressed random APB wait states, slave errors, back-to-back transfers and mid-traffic reset; closed functional coverage over seeded regressions and confirmed each checker catches deliberately injected RTL bugs.

Three words carry this note:

- An **artifact** is a thing in the repository a reviewer can open: a source file, a test class, a log, a generated report. A resume phrase without an artifact is a question you cannot answer in an interview.
- A **checker** is any component that can declare a failure: an assertion in `apb_sva`, `axi4l_sva` or `ahb_sva` (reported under the ids `APB_SVA`, `AXI4L_SVA`, `AHB_SVA`), a scoreboard check with an `SB_*` id, or the register model's mirror compare (the library's own id, `RegModel`).
- An **injected bug** is a deliberate mistake in the RTL, switched on by a compile-time macro and switched off by default. A checker is **trusted** only after it has caught at least one injected bug (spec 12). Until then it is untested code that happens not to fire.

Why the last point matters: a passing regression proves only that no checker fired. It cannot tell a checker that works from one that is vacuous, mis-wired or looking at the wrong signal. The functional-qualification literature states the requirement in three steps: a test must activate the bug, the design must propagate its effect to a signal the testbench watches, and a checker must detect it. The campaign in this note walks each of the 19 bugs of spec 12 through those three steps and records the result. Commercial fault-injection tools and the open-source mutation tool MCY do the same thing automatically; they are out of scope here (a Yosys netlist flow and a commercial license respectively), and the README says so: hand-written bugs behind macros teach the same discipline at a size you can finish.

Sections 2 and 3 are the method, section 4 is the complete bug list with code, sections 5 to 7 are how to read the results and publish them honestly, and sections 8 to 10 prepare you for questions.

---

## 2. The claims table

Spec 3.2 names the files, spec 8 the classes, spec 8.10 the checkers, spec 10 the tests and spec 12 the bugs; those tables are not repeated. The columns here are the ones a resume reviewer needs: the phrase, the artifact that makes it true, the evidence you can open, and whether the phrase needs extra care.

| Phrase | Artifact (spec names) | Evidence a reviewer can open | Care |
|--------|-----------------------|------------------------------|------|
| reusable UVM agents for AXI4-Lite, AHB-Lite and APB | `apb_pkg` in `tb/apb/`, `axi4l_pkg` in `tb/axi4l/`, `ahb_pkg` in `tb/ahb/`; the APB agent in three roles: requester (`tb_apb_unit`), completer (both bridge tops), passive (`bridge_passive_apb_test`) | `apb_agent_pair_test` log (two APB agents, no RTL); `print_topology` output of all three tops | the same files appear in all three `flist/*.f` lists; no copies |
| config objects | `apb_config`, `axi4l_config`, `ahb_config`, `bridge_env_config` (spec 8.2, 8.4, 8.5, 8.8); knobs read by the base test with `$value$plusargs` and stored in the config | `+max_wait=8 +slverr_pct=20` on a run line changes behavior with no rebuild | agents read knobs from their config, never from plusargs |
| active and passive modes | `is_active` in every config; `apb_agent` builds only `apb_monitor` and `apb_coverage` when `UVM_PASSIVE` (spec 8.2) | `bridge_passive_apb_test` on both tops, built with `+define+USE_RTL_COMPLETER` | yes, 2.1 |
| verified AXI4-Lite-to-APB and AHB-Lite-to-APB bridges | `rtl/axi4l_to_apb_bridge.sv`, `rtl/ahb_to_apb_bridge.sv`, both instantiating `rtl/apb_requester.sv` | `reports/regression_summary.md`: every test of spec 10 on both tops, several seeds | "verified" is the regression, the coverage report and the bug matrix together |
| share one APB responder | `apb_agent` in completer role (`apb_completer_driver` with `bridge_apb_model`), built by the one `bridge_env` under both tops | the same class names in both tops' `print_topology` | responder is the plain word for Completer |
| register model | `bridge_reg_block`, `apb_reg_adapter`, `axi4l_reg_adapter`, `ahb_reg_adapter`, `bridge_reg_predictor` (spec 8.7) | `bridge_reg_hw_reset_test`, `bridge_reg_bitbash_test`, `bridge_reg_access_test` passing on both tops | one register block, two upstream adapters |
| scoreboard | `bridge_scoreboard` fed by `axi4l_to_bus_txn` or `ahb_to_bus_txn` (spec 8.6) | the `SB_SUMMARY` line of every log; `SB_*` rows of the bug matrix | no |
| reference-memory scoreboard | `ref_mem` in `bridge_scoreboard`, byte-strobed, memory region only; `SB_REF_MEM_MISMATCH` | the `BUG_AXI_STRB_ALL_ONES` row of `reports/bug_matrix.md` | the register region is checked by the register layer, not by `ref_mem` |
| explicitly predicted UVM register model | `set_auto_predict(0)`, `bridge_reg_predictor` on `apb_agent.monitor.ap`, `set_check_on_read(1)` (spec 8.7) | `bridge_env.build_phase` (the two map policies) and `bridge_env.connect_phase` (the predictor wiring); register tests passing with auto-prediction off | yes, 2.4 |
| bound SVA checkers | `apb_sva`, `axi4l_sva`, `ahb_sva` in `tb/sva/`; `tb_axi4l_bridge_binds`, `tb_ahb_bridge_binds` (spec 8.10) | `checker alive:` lines at the top of every bridge log | Verilator binds by module name only |
| handshake stability | `a_axi_awvalid_stable`, `a_axi_wvalid_stable`, `a_axi_arvalid_stable`, `a_axi_bvalid_stable`, `a_axi_rvalid_stable`, `a_apb_stable_ctrl`, `a_apb_stable_wdata` | `BUG_AXI_BVALID_DROP`, `BUG_AXI_RDATA_UNSTABLE`, `BUG_APB_ADDR_CHANGES_IN_ACCESS` rows | the AW, W and AR rules check the agent; no RTL bug reaches them (section 6) |
| APB setup/access phases | `a_apb_first_cycle_is_setup`, `a_apb_setup_one_cycle`, `a_apb_access_holds_until_ready`, `a_apb_penable_drops_after_ready`, `a_apb_no_penable_without_psel` | `BUG_APB_PENABLE_EARLY`, `BUG_APB_IGNORE_PREADY` rows | no |
| AHB pipelining | `pipelined = 1` mode of `ahb_manager_driver`, `a_ahb_pipelining_lockstep`, cover `c_ahb_back_to_back`, bin `cg_ahb.cp_gap.b2b`, `ahb_pipeline_test` | `BUG_AHB_NO_HREADY_QUAL` row; `c_ahb_back_to_back` count above zero in `reports/coverage_summary.md` | yes, 2.3 |
| random APB wait states | `min_wait_states`, `max_wait_states` (`+min_wait=`, `+max_wait=`); `bridge_wait_test`, `bridge_stress_test` | `cg_apb.cp_wait` bins `zero`, `one`, `few`, `many` all hit; `c_apb_read_waited` | the bound is `MAX_APB_WAIT_STATES = 16` |
| slave errors | `slverr_pct`, `err_on_unmapped`, `err_rdata`; `bridge_err_test`; `SB_RESP_MISMATCH`; covers `c_apb_slverr`, `c_axi_slverr_b`, `c_axi_slverr_r`, `c_ahb_error` | `BUG_APB_IGNORE_PSLVERR`, `BUG_AXI_RRESP_EXOKAY`, `BUG_AHB_ERROR_ONE_CYCLE` rows | wording, see below |
| back-to-back transfers | `bridge_b2b_test` (AXI: response delays zero, request delays 0 to 1 so that AW and W arrive in every order; AHB: `pipelined = 1`); covers `c_axi_aw_before_w`, `c_axi_w_before_aw`, `c_axi_same_cycle`, `c_ahb_back_to_back` | cover counts in `reports/coverage_summary.md` | `cg_apb.cp_gap.b2b` is unreachable through a bridge and excluded in `docs/coverage_plan.md` |
| mid-traffic reset | `clk_rst_if.apply_reset`, `bridge_reset_test`, the reset table of spec 7.1 (`docs/reset_policy.md`); `a_apb_idle_in_reset`, `a_axi_valid_low_in_reset`, `a_ahb_readyout_high_in_reset` | `BUG_APB_PSEL_NOT_RESET`, `BUG_AXI_VALID_IN_RESET`, `BUG_AHB_READYOUT_LOW_IN_RESET` rows | drivers finish the in-flight item with `aborted = 1` |
| closed functional coverage over seeded regressions | `scripts/regress.py` with seeds, `verilator_coverage --write` into `reports/merged.dat`, `scripts/cov_report.py` into `reports/coverage_summary.md`, `docs/coverage_plan.md` | every bin hit or excluded with a reason, per top | yes, 2.2 |
| confirmed each checker catches deliberately injected RTL bugs | the 19 macros of spec 12, `scripts/bugs.json`, `regress.py --bugs`, `reports/bug_matrix.md`, the trust table in `docs/bug_injection.md` | every row `CAUGHT_BY_EXPECTED`; the trust count in the README | yes, sections 5 and 6 |

On wording: the resume says "slave errors" because that is the older word and the one most readers search for. Arm's current documents say Requester and Completer for APB and Manager and Subordinate for AXI and AHB; the signal keeps its historical name `PSLVERR`. The README mentions master and slave once, in exactly this sentence, and uses the current words everywhere else.

### 2.1 Passive mode

An agent in passive mode drives nothing; it only watches. The claim is empty unless a test uses it against real traffic. That test is `bridge_passive_apb_test`: the top is built with `+define+USE_RTL_COMPLETER`, which puts your own `apb_mem_completer` on the APB interface instead of the UVM completer, and the environment sets `apb_passive = 1`, so `apb_agent` is `UVM_PASSIVE`. The scoreboard, the predictor and `apb_coverage` keep working, because all of them hang off `apb_monitor`, which a passive agent still builds.

```bash
make sim TOP=tb_axi4l_bridge TEST=bridge_passive_apb_test DEFINES=+define+USE_RTL_COMPLETER
```

Proof in the log: `print_topology` lists `apb_agent` with its monitor and coverage only, no `apb_completer_driver`; the `SB_SUMMARY` line counts as many APB transfers as upstream transactions. Stimulus stays in the memory region because `apb_mem_completer` implements only that region (spec 6.4). Run it on `tb_ahb_bridge` as well; the claim is about the agent, not about one bridge.

### 2.2 Closed functional coverage

"Closed" has a precise meaning here (spec 11): on the merged data of the seeded regression, separately for each top, every bin of every covergroup and every `c_*` cover property is either hit or listed in `docs/coverage_plan.md` with a reason, and the list is written before the run, not after. The known exclusions, five per bridge top, are `cg_apb.cp_gap.b2b` and `.one`, `cg_apb.x_region_err.<hole,okay>` and `.<rsvd,okay>`, and the cover `c_apb_back_to_back` (`docs/coverage_plan.md` section 4.4; `cp_strb.other` is a `default` bin that is never counted). The merged file is `reports/merged.dat`; the readable result is `reports/coverage_summary.md` from `scripts/cov_report.py`. Coverage from bug runs is never part of the merge (section 3.6).

### 2.3 AHB pipelining

Pipelining is the AHB property that the address phase of transfer N+1 happens during the data phase of transfer N. A driver that waits for each data phase to finish before presenting the next address never pipelines, and then the words "AHB pipelining" are backed by nothing. The artifacts are the `pipelined = 1` mode of `ahb_manager_driver` (spec 8.5), the tests `ahb_pipeline_test` and `bridge_b2b_test` that use it, the checker `a_ahb_pipelining_lockstep`, the cover `c_ahb_back_to_back` and the bin `cg_ahb.cp_gap.b2b` (both must show a count above zero in `reports/coverage_summary.md`), and the bug `BUG_AHB_NO_HREADY_QUAL`, which only a pipelined Manager can activate (section 4.3).

### 2.4 Explicitly predicted

The UVM register model keeps a mirror of every register. With auto-prediction, the library updates the mirror from the register sequence's own write, so a bridge that mangled the write on its way to APB would never be noticed by the mirror. This project calls `set_auto_predict(0)` and connects `bridge_reg_predictor` to `apb_agent.monitor.ap` (spec 8.7): the mirror changes only when the APB monitor observes the transfer on the far side of the bridge, and `set_check_on_read(1)` compares every observed read against it. The proof is indirect but strong: with auto-prediction off and no working predictor, every register test would fail its first mirror check. The predictor drops errored transfers, which is one reason register tests run with `slverr_pct = 0` (spec 7.2).

---

## 3. The bug-injection method

### 3.1 The shape of one bug

A **macro** is a name known to the preprocessor, the stage that runs before compilation. `+define+NAME` on the Verilator command line defines it; `` `ifdef NAME `` ... `` `else `` ... `` `endif `` compiles the first block when the name is defined and the second when it is not. Every bug in this project has exactly this shape, with the wrong code in the `ifdef` branch and the correct (**golden**) code in the `else` branch, so that both are visible side by side:

```systemverilog
`ifdef BUG_APB_PENABLE_EARLY
  assign PENABLE = (state != IDLE);            // BUG: PENABLE already high in SETUP
  initial $display("BUG_ACTIVE: BUG_APB_PENABLE_EARLY");
`else
  assign PENABLE = (state == ACCESS);          // golden: IHI 0024E section 4.1
`endif
```

Build the golden RTL by passing nothing; build the bug by passing one macro:

```bash
make sim TOP=tb_axi4l_bridge TEST=bridge_smoke_test DEFINES=+define+BUG_APB_PENABLE_EARLY
```

### 3.2 The eight rules

1. **One `ifdef`/`else`/`endif` per macro.** Never two blocks for one macro, never one block for two macros, never one block nested inside another's.
2. **Default off.** No file in the repository contains `` `define BUG_ ``. The golden build is the plain build.
3. **RTL only.** Blocks live in `rtl/apb_requester.sv`, `rtl/axi4l_to_apb_bridge.sv` and `rtl/ahb_to_apb_bridge.sv` and nowhere else: not in `apb_mem_completer.sv`, not under `tb/`. Testbench bugs are a different exercise.
4. **Exactly one macro per build.** `DEFINES` carries one `+define+BUG_*`; the Makefile's build key puts the macro name into the build directory (`sim/build/tb_axi4l_bridge_BUG_APB_PENABLE_EARLY`), so bug and golden binaries never overwrite each other.
5. **Minimal diff.** A bug changes one continuous assignment or one `always_ff`, never a port, a parameter, an interface or a file list, so every test compiles with every bug.
6. **A banner at time zero.** Inside the `ifdef` branch, `initial $display("BUG_ACTIVE: <macro>");` prints once. A misspelled macro compiles the golden RTL silently; the banner is the proof that the bug was in the binary. This `initial` is the one exception to the "no `initial` blocks in RTL" rule of spec 6: it exists only in bug builds, and the golden build still contains none.
7. **Golden code in the `else` branch**, never moved somewhere else, so a reader sees the exact difference.
8. **The names of spec 12**, `BUG_<AREA>_<WHAT>`, unchanged, because they are the keys in `scripts/bugs.json`, the rows of `reports/bug_matrix.md` and the grep pattern of the runner.

Check rules 2 and 3 from the repository root. The first command must print nothing but comments; the second must print 7, 6 and 6:

```bash
grep -rn 'define BUG_' rtl/ tb/ flist/
```

```bash
grep -c 'ifdef BUG_' rtl/apb_requester.sv rtl/axi4l_to_apb_bridge.sv rtl/ahb_to_apb_bridge.sv
```

### 3.3 Bug hooks: where a block can sit

A block can hold an `initial` banner only where an `initial` is legal: at module level, next to `assign` statements and `always` blocks, not inside a `case` arm or an `if`. Several bugs of spec 12 are naturally one `case` arm (`BUG_APB_IGNORE_PREADY` changes how `ACCESS` ends). Write the golden RTL so that every such decision is a one-line continuous assignment of a named helper signal, and let the state machine read the helper. The block then wraps one `assign` plus the banner, and the `always_comb` and `always_ff` blocks never change. This note calls those helpers **bug hooks**; section 4 names them per module (`access_done`, `slverr_in`, `paddr_base` in `apb_requester`; `do_write`, `b_done` in the AXI bridge; `trans_ok`, `accept`, `err_first`, `wait_done` in the AHB bridge). Two bugs that shape the same output (`BUG_APB_UNALIGNED_PADDR` and `BUG_APB_ADDR_CHANGES_IN_ACCESS` both shape `PADDR`) get two chained helpers, so their blocks never nest. The two bugs that remove a reset branch wrap the whole state register, which is two lines either way.

### 3.4 The golden gate

A bug run means something only if the same test with the same seed passes on the golden RTL; otherwise a failure that has nothing to do with the bug is counted as a catch. The runner's `--bugs` mode therefore builds the golden binary of each needed top first and runs every (top, test, seed) listed in `scripts/bugs.json`; one golden failure stops the campaign (Python note 4, exit status 2). The definition comes from the functional-qualification literature: a fault is detected if the test fails with the fault inserted and passes without it.

### 3.5 The macro grep and the banner

Before building a bug, the runner looks for a real `` `ifdef <macro> `` in `rtl/*.sv`. Not found: the row reads `CONFIG_ERROR` and nothing is built. This catches the typo that would otherwise produce a golden binary and a false `MISSED`. After the run, the log must contain `BUG_ACTIVE: <macro>`; if your runner does not look for the banner yet, add that check with the same verdict, because a build that somehow lost the define is the same mistake.

### 3.6 Why bug-run coverage is never merged

A bug run is a failing run of wrong hardware. Its coverage data would mark bins as hit by behavior the design must never show, and it would hide gaps in the real stimulus. Bug runs therefore write no `coverage.dat` into the merge set: the runner refuses `--cov` together with `--bugs` or `--bug`, bug runs live under `sim/runs/bugs/<macro>/`, and `verilator_coverage` is only ever pointed at `sim/runs/<top>/` (Python note 4; last line of spec 12).

### 3.7 Running one bug by hand, and reading the log

```bash
python3 scripts/regress.py --bug BUG_APB_PENABLE_EARLY
```

A hand `make sim ... DEFINES=+define+BUG_X` is fine for a look, but its log lands in the run directory of the same top, test and seed as the golden run (UNVERIFIED: this depends on how your Makefile names run directories); keep anything you will cite under `sim/runs/bugs/` by using the runner. In the log of a caught bug, in this order:

```text
BUG_ACTIVE: BUG_APB_PENABLE_EARLY
checker alive: tb_axi4l_bridge.<dut>.u_apb_requester.u_apb_sva
checker alive: tb_axi4l_bridge.<dut>.u_axi4l_sva
UVM_ERROR tb/sva/apb_sva.sv(<line>) @ <time>: reporter [APB_SVA] tb_axi4l_bridge.<dut>.u_apb_requester.u_apb_sva a_apb_first_cycle_is_setup: PSEL=1 PENABLE=1
UVM_ERROR :    1
=== TEST FAILED ===
```

`<dut>` is whatever your top named the bridge instance. The id in square brackets is what `expect_ids` in `scripts/bugs.json` matches; the label after the instance path is what the trust matrix of section 6 records. Both matter, and they are not the same thing (section 5.1).

---

## 4. The nineteen macros

Spec 12 gives, for every macro, the module, the effect, the expected id and label, and the exposing test; `scripts/bugs.json` (Python note 3.2) fixes the top and the seed. This section adds what that table cannot hold: the buggy line against the golden line, the stimulus that activates the bug, and the checkers that are blind to it. The code is written against the state machines of spec 6; no bridge RTL exists at the time of writing, so when a later roadmap phase names a helper differently, keep the roadmap's file and this note's method.

Every snippet obeys spec 6 and spec 13: `always_ff @(posedge CLK or negedge RESETn)`, `always_comb`, `logic`, `typedef enum logic`, no `initial` except the banner, no delays, no clocking blocks. "Activated" names the stimulus that makes the wrong line matter in the exposing test of spec 12. "Blind" names what cannot catch the bug, which is the lesson of each row.

### 4.1 `apb_requester` (7 macros, shared, so each is tested under both bridge tops)

Golden skeleton with its three hooks (`access_done`, `slverr_in`, `paddr_base`):

```systemverilog
typedef enum logic [1:0] {IDLE, SETUP, ACCESS} state_t;
state_t      state, state_nxt;
logic        access_done, slverr_in;         // bug hooks (section 3.3)
logic [31:0] paddr_base;

always_comb begin
  state_nxt = state;
  case (state)
    IDLE:    if (req_valid)   state_nxt = SETUP;
    SETUP:                    state_nxt = ACCESS;
    ACCESS:  if (access_done) state_nxt = IDLE;
    default:                  state_nxt = IDLE;
  endcase
end

assign req_ready = (state == IDLE);
assign PSEL      = (state != IDLE);
assign PWRITE    = write_r;
assign PWDATA    = wdata_r;
assign PPROT     = prot_r;
```

The request registers (`addr_r`, `write_r`, `wdata_r`, `strb_r`, `prot_r`) load when `req_valid && req_ready`. The response block sets `rsp_valid <= (state == ACCESS) && access_done` and, at that same edge, `rsp_rdata <= PRDATA` and `rsp_slverr <= slverr_in`. Neither block carries a bug. `PENABLE`, `PADDR`, `PSTRB`, the two hooks and the state register carry the seven macros.

**`BUG_APB_PENABLE_EARLY`** (expected `APB_SVA`, `a_apb_first_cycle_is_setup`; `bridge_smoke_test`)

```systemverilog
`ifdef BUG_APB_PENABLE_EARLY
  assign PENABLE = (state != IDLE);            // BUG: high in SETUP as well
  initial $display("BUG_ACTIVE: BUG_APB_PENABLE_EARLY");
`else
  assign PENABLE = (state == ACCESS);
`endif
```

Activated by the first transfer of any test: `$rose(PSEL)` arrives with `PENABLE` already high. Blind: every `SB_*` check and the register model, because a Completer that answered anyway would return the right data; the UVM Completer never sees a SETUP cycle and never answers, so without this assertion the run would end as a hang reported by `a_apb_bounded_wait`, which is the wrong reason.

**`BUG_APB_ADDR_CHANGES_IN_ACCESS`** (`APB_SVA`, `a_apb_stable_ctrl`; `bridge_smoke_test`)

```systemverilog
`ifdef BUG_APB_ADDR_CHANGES_IN_ACCESS
  assign PADDR = paddr_base + ((state == ACCESS) ? 32'd4 : 32'd0);   // BUG: moves in ACCESS
  initial $display("BUG_ACTIVE: BUG_APB_ADDR_CHANGES_IN_ACCESS");
`else
  assign PADDR = paddr_base;
`endif
```

Activated by the first transfer: in the ACCESS cycle `PADDR` differs from the SETUP cycle, so `$stable(PADDR)` is false even with zero wait states. Blind: `SB_FIELD_MISMATCH`, because `apb_monitor` captures `PADDR` in the SETUP cycle, where it is still right; the Completer writes at the completing edge and therefore to the wrong word, which only a later read-back could reveal through `SB_REF_MEM_MISMATCH`, long after the assertion fired.

**`BUG_APB_IGNORE_PREADY`** (`APB_SVA`, `a_apb_access_holds_until_ready`; `bridge_wait_test`)

```systemverilog
`ifdef BUG_APB_IGNORE_PREADY
  assign access_done = 1'b1;                   // BUG: ACCESS always ends after one cycle
  initial $display("BUG_ACTIVE: BUG_APB_IGNORE_PREADY");
`else
  assign access_done = PREADY;
`endif
```

Activated by the first transfer that gets at least one wait state (`+max_wait=8` in `bridge_wait_test`): `PSEL && PENABLE && !PREADY` is followed by a cycle with `PSEL` low. Blind: every zero-wait test (`bridge_smoke_test`, `bridge_rand_test`, `bridge_b2b_test`, the register tests), because leaving ACCESS after one cycle is correct when `PREADY` is already high.

**`BUG_APB_PSTRB_ON_READ`** (`APB_SVA`, `a_apb_pstrb_zero_on_read`; `bridge_smoke_test`)

```systemverilog
`ifdef BUG_APB_PSTRB_ON_READ
  assign PSTRB = write_r ? strb_r : 4'b1111;   // BUG: strobes driven on a read
  initial $display("BUG_ACTIVE: BUG_APB_PSTRB_ON_READ");
`else
  assign PSTRB = write_r ? strb_r : 4'b0000;
`endif
```

Activated by the first read. Blind: the scoreboard, which compares strobes for writes only; the Completer, which ignores `PSTRB` on reads; and any write-only sequence.

**`BUG_APB_IGNORE_PSLVERR`** (`SB_RESP_MISMATCH`; `bridge_err_test`)

```systemverilog
`ifdef BUG_APB_IGNORE_PSLVERR
  assign slverr_in = 1'b0;                     // BUG: the Completer's error is dropped
  initial $display("BUG_ACTIVE: BUG_APB_IGNORE_PSLVERR");
`else
  assign slverr_in = PSLVERR;
`endif
```

Activated by the first errored transfer (`+slverr_pct=20`, or any hole or reserved address with `err_on_unmapped = 1`): `apb_monitor` records `slverr = 1` and the upstream response says OKAY. Blind: every assertion, because no handshake or phase rule is broken on either bus; and every run with `slverr_pct = 0` that stays in the register and memory regions.

**`BUG_APB_UNALIGNED_PADDR`** (`APB_SVA`, `a_apb_addr_aligned`; `ahb_pipeline_test`)

```systemverilog
`ifdef BUG_APB_UNALIGNED_PADDR
  assign paddr_base = addr_r;                  // BUG: PADDR[1:0] passed through
  initial $display("BUG_ACTIVE: BUG_APB_UNALIGNED_PADDR");
`else
  assign paddr_base = {addr_r[31:2], 2'b00};
`endif
```

Activated by the first byte or halfword transfer on a non-zero lane (`size` 0 or 1 with `addr[1:0] != 0`, which `ahb_pipeline_test` mixes in). Blind: every test on `tb_axi4l_bridge`, because AXI addresses are constrained to `addr[1:0] == 0`; and the scoreboard, which compares `addr[31:2]` only (spec 7.3).

**`BUG_APB_PSEL_NOT_RESET`** (`APB_SVA`, `a_apb_idle_in_reset`, or `SB_*`; `bridge_reset_test`)

```systemverilog
`ifdef BUG_APB_PSEL_NOT_RESET
  always_ff @(posedge PCLK) state <= state_nxt;          // BUG: no reset branch
  initial $display("BUG_ACTIVE: BUG_APB_PSEL_NOT_RESET");
`else
  always_ff @(posedge PCLK or negedge PRESETn)
    if (!PRESETn) state <= IDLE; else state <= state_nxt;
`endif
```

Activated only by a reset that arrives while the state is SETUP or ACCESS: `PSEL` stays high during reset and `!PRESETn |-> !PSEL && !PENABLE` fails on the first reset edge. Blind: the time-zero reset of every test and every test without a mid-traffic reset, because two-state Verilator starts every register at 0 and 0 is `IDLE`; a reset that lands in `IDLE` leaves the bug invisible for that seed (section 5.3).

### 4.2 `axi4l_to_apb_bridge` (6 macros)

Golden skeleton with its hooks (`do_write`, `b_done`). `aw_cap`, `w_cap`, `ar_cap` and the payload registers load on their handshakes (spec 6.2 rule 1); `slverr_r` and `rdata_r` load in `WRITE` and `READ` when `rsp_valid` is high.

```systemverilog
typedef enum logic [2:0] {IDLE, WRITE, READ, W_RESP, R_DATA} state_t;
state_t state, state_nxt;
logic   do_write, do_read, b_done;           // do_write and b_done are bug hooks

assign do_read   = ar_cap && !do_write;
assign req_valid = (state == IDLE) && (do_write || do_read);
assign req_write = do_write;
assign AWREADY   = (state == IDLE) && !aw_cap;   // WREADY and ARREADY alike
assign BVALID    = (state == W_RESP);
assign RVALID    = (state == R_DATA);
assign BRESP     = slverr_r ? 2'b10 : 2'b00;

always_comb begin
  state_nxt = state;
  case (state)
    IDLE:    if (do_write) state_nxt = WRITE; else if (do_read) state_nxt = READ;
    WRITE:   if (rsp_valid) state_nxt = W_RESP;
    W_RESP:  if (b_done)    state_nxt = IDLE;
    READ:    if (rsp_valid) state_nxt = R_DATA;
    R_DATA:  if (RREADY)    state_nxt = IDLE;
    default:                state_nxt = IDLE;
  endcase
end
```

**`BUG_AXI_BVALID_DROP`** (`AXI4L_SVA`, `a_axi_bvalid_stable`; `bridge_wait_test`)

```systemverilog
`ifdef BUG_AXI_BVALID_DROP
  assign b_done = 1'b1;                        // BUG: W_RESP lasts one cycle, BREADY ignored
  initial $display("BUG_ACTIVE: BUG_AXI_BVALID_DROP");
`else
  assign b_done = BREADY;
`endif
```

Activated by the first write whose item has `bready_delay > 0`: the driver sees `BVALID`, waits, raises `BREADY`, and `BVALID` is gone, so `BVALID && !BREADY |-> ##1 BVALID` fails (the driver then waits forever and `a_axi_bounded_write` fires later). Blind: every run with `bready_delay = 0` (`bridge_smoke_test`, `bridge_b2b_test`, the register adapters), because `BREADY` is already high when `BVALID` rises and the handshake completes in that one cycle; and the scoreboard, because the APB side was right.

**`BUG_AXI_RDATA_UNSTABLE`** (`AXI4L_SVA`, `a_axi_rvalid_stable`; `bridge_wait_test`)

```systemverilog
`ifdef BUG_AXI_RDATA_UNSTABLE
  assign RDATA = RREADY ? rdata_r : 32'h0000_0000;   // BUG: data shown only once RREADY is high
  initial $display("BUG_ACTIVE: BUG_AXI_RDATA_UNSTABLE");
`else
  assign RDATA = rdata_r;
`endif
```

Activated by the first read with `rready_delay > 0`: `RDATA` is zero while `RVALID && !RREADY` and jumps to the real value when `RREADY` rises, so `$stable(RDATA)` fails in that cycle. Blind: the scoreboard, because the Manager samples `RDATA` at the handshake edge, where it is already right; and every run with `rready_delay = 0`. A pure protocol violation that only an assertion can see.

**`BUG_AXI_B_BEFORE_W`** (`AXI4L_SVA`, `a_axi_b_after_aw_w`; `bridge_rand_test`)

```systemverilog
`ifdef BUG_AXI_B_BEFORE_W
  assign do_write = aw_cap;                    // BUG: the W handshake is not required
  initial $display("BUG_ACTIVE: BUG_AXI_B_BEFORE_W");
`else
  assign do_write = aw_cap && w_cap;
`endif
```

Activated by the first item whose `aw_delay` is smaller than its `w_delay`: the write launches with stale `w_data_r`, and `BVALID` rises while the checker's `w_done` flag is still 0. Blind: any run where AW and W always handshake in the same cycle (`bridge_smoke_test` with zero delays), because `aw_cap` and `w_cap` are then set together and the missing term never matters.

**`BUG_AXI_RRESP_EXOKAY`** (`AXI4L_SVA`, `a_axi_no_exokay`, and `SB_RESP_MISMATCH`; `bridge_err_test`)

```systemverilog
`ifdef BUG_AXI_RRESP_EXOKAY
  assign RRESP = slverr_r ? 2'b01 : 2'b00;     // BUG: EXOKAY where SLVERR belongs
  initial $display("BUG_ACTIVE: BUG_AXI_RRESP_EXOKAY");
`else
  assign RRESP = slverr_r ? 2'b10 : 2'b00;
`endif
```

Activated by the first errored read (a hole or reserved address, or `slverr_pct`). Blind: every run whose reads stay in mapped regions with `slverr_pct = 0`; and, in practice, the scoreboard too, because `axi4l_to_bus_txn` sets `resp_err = (resp != 2'b00)` (spec 8.6), so EXOKAY counts as an error and `SB_RESP_MISMATCH` stays silent (UNVERIFIED until run; expect the catch from `a_axi_no_exokay` alone).

**`BUG_AXI_VALID_IN_RESET`** (`AXI4L_SVA`, `a_axi_valid_low_in_reset`; `bridge_reset_test`)

```systemverilog
`ifdef BUG_AXI_VALID_IN_RESET
  always_ff @(posedge ACLK) state <= state_nxt;           // BUG: W_RESP and R_DATA survive reset
  initial $display("BUG_ACTIVE: BUG_AXI_VALID_IN_RESET");
`else
  always_ff @(posedge ACLK or negedge ARESETn)
    if (!ARESETn) state <= IDLE; else state <= state_nxt;
`endif
```

Activated by a reset that lands in `W_RESP` or `R_DATA`: the driver drops `BREADY` and `RREADY` at reset, the state stays, and `!ARESETn |-> !BVALID && !RVALID` fails. Blind: the time-zero reset (two-state zero is `IDLE`) and any seed whose three resets land elsewhere; a reset in `WRITE` or `READ` leaves the bridge waiting for a `rsp_valid` that never comes, which `a_axi_bounded_write` or `a_axi_bounded_read` reports instead (`CAUGHT_BY_OTHER`, section 5).

**`BUG_AXI_STRB_ALL_ONES`** (`SB_FIELD_MISMATCH`, `SB_REF_MEM_MISMATCH`; `bridge_rand_test`)

```systemverilog
`ifdef BUG_AXI_STRB_ALL_ONES
  assign req_strb = do_write ? 4'b1111 : 4'b0000;   // BUG: WSTRB not forwarded
  initial $display("BUG_ACTIVE: BUG_AXI_STRB_ALL_ONES");
`else
  assign req_strb = do_write ? w_strb_r : 4'b0000;
`endif
```

Activated by the first write whose `strb` has a zero bit (the random `strb` of `axi4l_rand_seq`): the APB monitor sees `4'b1111`, the upstream item carries the real strobes, and the later read-back finds bytes in the DUT that `ref_mem` never wrote. Blind: every assertion (`4'b1111` is a legal, stable strobe) and every full-word-only test (`bridge_smoke_test`, the register tests).

### 4.3 `ahb_to_apb_bridge` (6 macros)

Golden skeleton with its hooks (`trans_ok`, `accept`, `err_first`, `wait_done`). The accept line is applied after the `case`, which is legal because the golden `accept` already requires `free`:

```systemverilog
typedef enum logic [2:0] {IDLE, REQ, WAIT, DONE, ERR1, ERR2} state_t;
state_t state, state_n, err_first;
logic   free, trans_ok, accept, wait_done;

assign free = (state == IDLE) || (state == DONE) || (state == ERR2);
assign HRESP      = (state == ERR1) || (state == ERR2);
assign HRDATA     = rdata_r;
assign req_valid  = (state == REQ);

always_comb begin
  state_n = state;
  case (state)
    REQ:     state_n = WAIT;
    WAIT:    if (wait_done) state_n = rsp_slverr ? err_first : DONE;
    ERR1:    state_n = ERR2;
    default: state_n = IDLE;                 // IDLE, DONE, ERR2 with nothing to accept
  endcase
  if (accept) state_n = REQ;
end

always_ff @(posedge HCLK or negedge HRESETn)
  if (!HRESETn) rdata_r <= '0;
  else if ((state == WAIT) && wait_done) rdata_r <= rsp_rdata;
```

`addr_r`, `write_r`, `size_r` and `prot_r` load when `accept` is high. `lane_strb(size, addr_lo)` is a `function automatic` that returns the strobe table of spec 6.3.

**`BUG_AHB_ERROR_ONE_CYCLE`** (`AHB_SVA`, `a_ahb_error_first_cycle_ready_low`; `bridge_err_test`)

```systemverilog
`ifdef BUG_AHB_ERROR_ONE_CYCLE
  assign err_first = ERR2;                     // BUG: ERR1 skipped, HRESP rises with HREADYOUT high
  initial $display("BUG_ACTIVE: BUG_AHB_ERROR_ONE_CYCLE");
`else
  assign err_first = ERR1;
`endif
```

Activated by the first errored transfer: `$rose(HRESP)` arrives with `HREADYOUT = 1`. Blind: the scoreboard, because the driver still reads `HRESP = 1` and `resp_err` matches the observed `PSLVERR`; and every run without errors.

**`BUG_AHB_NO_HREADY_QUAL`** (`AHB_SVA`, `a_ahb_pipelining_lockstep`, and `SB_EXTRA_APB`; `ahb_pipeline_test`)

```systemverilog
`ifdef BUG_AHB_NO_HREADY_QUAL
  assign accept = HSEL && trans_ok;           // BUG: neither HREADY nor the state qualifies it
  initial $display("BUG_ACTIVE: BUG_AHB_NO_HREADY_QUAL");
`else
  assign accept = HSEL && HREADY && trans_ok && free;
`endif
```

Activated only by a pipelined Manager (`pipelined = 1`) that holds the next address phase while `HREADYOUT` is low: the bridge re-captures it every cycle and is forced back to `REQ`, the current data phase never completes, and `apb_requester` is handed the next request as soon as it is idle, so APB transfers run ahead of accepted address phases. Blind: the non-pipelined driver (nothing is presented during a wait); and a lockstep checker that counts AHB completions instead of APB completions, which can never fire (section 6.1). In `tb_ahb_bridge`, `HREADY` is `HREADYOUT` fed back, so the `HREADY` term and the `free` term are the same condition; dropping only `HREADY` would change nothing, which is why the bug drops both.

**`BUG_AHB_IDLE_STALL`** (`AHB_SVA`, `a_ahb_idle_busy_zero_wait`, and `SB_EXTRA_APB`; `bridge_rand_test`)

```systemverilog
`ifdef BUG_AHB_IDLE_STALL
  assign trans_ok = 1'b1;                      // BUG: IDLE and BUSY captured like NONSEQ
  initial $display("BUG_ACTIVE: BUG_AHB_IDLE_STALL");
`else
  assign trans_ok = HTRANS[1];
`endif
```

Activated by the first IDLE address phase presented with `HSEL` high, which the non-pipelined driver's `idle_cycles` gaps provide as long as `HADDR` stays inside the window (the top decodes `HSEL` from `HADDR`): the bridge starts an APB transfer for it and holds `HREADYOUT` low in the IDLE transfer's data phase. Blind: `ahb_pipeline_test` and `bridge_b2b_test` (zero idle cycles); and a driver that drives `HADDR` to zero in idle cycles, because then `HSEL` drops and nothing is captured.

**`BUG_AHB_EARLY_READYOUT`** (`SB_RDATA_MISMATCH`; `bridge_smoke_test`)

```systemverilog
`ifdef BUG_AHB_EARLY_READYOUT
  assign wait_done = PSEL && PENABLE && PREADY;   // BUG: one cycle before rsp_valid
  initial $display("BUG_ACTIVE: BUG_AHB_EARLY_READYOUT");
`else
  assign wait_done = rsp_valid;
`endif
```

Activated by the first read of a word that holds a non-zero value (the read-back in `bridge_smoke_test`): `WAIT` ends in the APB completing cycle, `rdata_r` loads the previous `rsp_rdata`, and the Manager samples stale `HRDATA` while the APB monitor saw the right data. Blind: every assertion (the response is one legal cycle early and no IDLE transfer is stalled); writes; and a read of a never-written word, which returns the same zero the stale register holds. Spec 12 words the effect as "HREADYOUT = 1 in WAIT before rsp_valid"; here the bridge leaves `WAIT` one cycle early, which is the same thing seen from the bus.

**`BUG_AHB_PSTRB_IGNORES_HADDR`** (`SB_FIELD_MISMATCH`; `ahb_pipeline_test`)

```systemverilog
`ifdef BUG_AHB_PSTRB_IGNORES_HADDR
  assign req_strb = write_r ? 4'b1111 : 4'b0000;        // BUG: HSIZE and HADDR[1:0] ignored
  initial $display("BUG_ACTIVE: BUG_AHB_PSTRB_IGNORES_HADDR");
`else
  assign req_strb = write_r ? lane_strb(size_r, addr_r[1:0]) : 4'b0000;
`endif
```

Activated by the first byte or halfword write (`size` 0 or 1): `ahb_to_bus_txn` computes the lane strobes from `size` and `addr[1:0]`, and the APB monitor sees `4'b1111`. Blind: every assertion and every word-only test (the register tests, and `bridge_smoke_test` when its one write is a word).

**`BUG_AHB_READYOUT_LOW_IN_RESET`** (`AHB_SVA`, `a_ahb_readyout_high_in_reset`; `bridge_smoke_test`)

```systemverilog
`ifdef BUG_AHB_READYOUT_LOW_IN_RESET
  assign HREADYOUT = HRESETn && free;    // BUG: low while in reset
  initial $display("BUG_ACTIVE: BUG_AHB_READYOUT_LOW_IN_RESET");
`else
  assign HREADYOUT = free;
`endif
```

Activated at the first clock edge of every test, because `rst_n` is 0 at time zero and `!HRESETn |-> HREADYOUT` has no `disable iff`. Blind: everything else; no transfer happens in reset, so the scoreboard and the driver have nothing to see. This is the one bug the smoke test catches before any traffic.

---

## 5. Classifying bug runs

Every row of `reports/bug_matrix.md` gets one of four verdicts (Python note 4). The verdict is computed from the log only; exit codes are never trusted (spec 8.9).

| Verdict | Meaning | What it asks you to do |
|---------|---------|------------------------|
| `CAUGHT_BY_EXPECTED` | the run failed and one id of `expect_ids` appears among its `UVM_ERROR` and `UVM_FATAL` lines | read the label too (5.1); then record the catch in the trust matrix |
| `CAUGHT_BY_OTHER` | the run failed, but only through ids the table did not predict; a UVM timeout (`UVM_FATAL` from the 1 ms phase timeout of spec 8.9), a Verilator `%Error` or a crash count here | the expected checker is still unproven: find out why it stayed silent, fix it, or change `expect_ids` with the reason in the commit message |
| `MISSED` | every listed run passed with the banner present | a finding about the testbench: diagnose with 5.2, add stimulus or a check, rerun `--bug` for that macro |
| `CONFIG_ERROR` | no real `` `ifdef <macro> `` in `rtl/*.sv`, a failed build, a test that is not in `scripts/testlist.json` for that top, or no `BUG_ACTIVE` banner | a finding about the campaign setup: fix the name, the build or the list; nothing was measured |

The runner exits non-zero unless every row is `CAUGHT_BY_EXPECTED`, so the campaign can gate a release. Two verdicts are tempting to misread. `CAUGHT_BY_OTHER` is not a pass: the design did fail, but the checker that was supposed to be proven was not. A timeout is never a catch unless a bounded-liveness rule (`a_apb_bounded_wait`, `a_axi_bounded_write`, `a_axi_bounded_read`, `a_ahb_bounded_wait`) is itself the expected id, and the table of spec 12 never lists one.

### 5.1 Ids versus labels

`expect_ids` holds ids: `APB_SVA`, `AXI4L_SVA`, `AHB_SVA`, `SB_*`. One id covers many labels: `APB_SVA` is shared by eleven rules. The runner can therefore print `CAUGHT_BY_EXPECTED` for `BUG_AHB_NO_HREADY_QUAL` because `a_ahb_bounded_wait` fired with id `AHB_SVA`, while the rule the row exists for, `a_ahb_pipelining_lockstep`, never fired. The matrix row is green and the checker is still untrusted. So, for every green row, open the log under `sim/runs/bugs/<macro>/<test>/seed_<N>/sim.log`, read the first `UVM_ERROR` line, and write its label (the word after the instance path, as in `a_apb_first_cycle_is_setup`) into the trust matrix of section 6. If the label is not the one spec 12 names, treat the row as `CAUGHT_BY_OTHER` for trust purposes, whatever the runner printed. A "first label" column in `reports/bug_matrix.md`, filled by parsing the text after the instance path, is a small and worthwhile addition to `scripts/regress.py`.

### 5.2 Diagnosing a MISSED row

Ask the three questions of section 1 in order, and stop at the first "no":

1. **Was the bug activated?** The banner proves the bug was compiled in, not that the stimulus reached it. Rerun the same test and seed on the golden build with `COV=1` and read the cover that matches the bug: `c_apb_read_waited` for `BUG_APB_IGNORE_PREADY`, `c_axi_bready_backpressure` for `BUG_AXI_BVALID_DROP`, `c_axi_rready_backpressure` for `BUG_AXI_RDATA_UNSTABLE`, `c_axi_w_before_aw` or `c_axi_aw_before_w` for `BUG_AXI_B_BEFORE_W`, `c_apb_slverr` for `BUG_APB_IGNORE_PSLVERR`, `c_ahb_back_to_back` for `BUG_AHB_NO_HREADY_QUAL`, `c_ahb_byte` or `c_ahb_halfword` for the two strobe bugs. A zero count means the stimulus never created the condition: raise `+n_items`, change the knob, or pick the test spec 12 names.
2. **Did the effect reach a bus?** Run both builds with `WAVES=1` and the same seed and compare `waves.fst` side by side; the first cycle in which an APB, AXI or AHB signal differs is the propagation point. If nothing on any bus ever differs, the bug is unobservable by every black-box checker, which is a finding about the bug, not about the testbench; the bugs of spec 12 were chosen to be observable, so look again at the knobs first.
3. **Did a checker see it?** A bus signal differed and nobody fired: a checker is blind. Add the missing rule or widen the one that should have fired, and never weaken a different check to make the row green.

### 5.3 Trouble spots this note already predicts (UNVERIFIED until the campaign runs)

- `BUG_AHB_NO_HREADY_QUAL`: with the second counter advanced on AHB `HREADY` edges instead of APB completions the lockstep rule cannot fail (6.1); the hang is then reported by `a_ahb_bounded_wait`, same id, wrong label.
- `BUG_AXI_RRESP_EXOKAY`: `SB_RESP_MISMATCH` stays silent because `resp_err = (resp != 2'b00)` already treats EXOKAY as an error; `a_axi_no_exokay` carries the row.
- `BUG_APB_PSEL_NOT_RESET` and `BUG_AXI_VALID_IN_RESET`: the catch depends on where the three random resets of `bridge_reset_test` land. A `MISSED` with seed 1 is not a testbench defect; try seeds 2 to 5, put the catching seed into `scripts/bugs.json`, and say why in the commit message.
- `BUG_AHB_EARLY_READYOUT`: needs a read of a word that holds something other than zero; a smoke test that reads an unwritten word misses it.
- `BUG_AHB_IDLE_STALL`: needs `HSEL` high during idle cycles, which means the driver holds `HADDR` inside the window while it drives `HTRANS = IDLE`.
- `BUG_AXI_B_BEFORE_W`: needs an item with `aw_delay < w_delay`; with few items a seed may never produce one.
- Any hang: the bounded-liveness rules fire about 17 to 24 cycles after the stall and the UVM timeout at 1 ms; both are `CAUGHT_BY_OTHER` unless the expected label fired first.

---

## 6. The checker trust matrix

The trust matrix is the hand-maintained table spec 12 asks for. It lives in `docs/bug_injection.md` (the spec's layout in section 9 has no `docs/checkers.md`, the name the research used) and is copied into the README next to the generated `reports/bug_matrix.md`. One row per assertion label of spec 8.10 and per scoreboard id of spec 3.3, plus the register layer's `RegModel`. A row is `TRUSTED` only when a bug log shows that label or id firing; the cell then holds the macro, the test, the seed and the relative log path. Everything else stays `NOT YET TRUSTED`, in those words. The table below is the state before the campaign, with the bug spec 12 expects to earn each row; after the campaign, replace "pending" with `TRUSTED` plus the evidence, or leave `NOT YET TRUSTED`.

| Checker | Kind | Bug expected to earn trust | Status before the campaign |
|---------|------|----------------------------|----------------------------|
| `a_apb_first_cycle_is_setup` | protocol, IHI 0024E 4.1 | `BUG_APB_PENABLE_EARLY` | NOT YET TRUSTED, pending |
| `a_apb_setup_one_cycle` | protocol | none in spec 12 | NOT YET TRUSTED, none planned |
| `a_apb_access_holds_until_ready` | protocol | `BUG_APB_IGNORE_PREADY` | NOT YET TRUSTED, pending |
| `a_apb_penable_drops_after_ready` | protocol | none in spec 12 | NOT YET TRUSTED, none planned |
| `a_apb_no_penable_without_psel` | protocol | none in spec 12 | NOT YET TRUSTED, none planned |
| `a_apb_stable_ctrl` | protocol | `BUG_APB_ADDR_CHANGES_IN_ACCESS` | NOT YET TRUSTED, pending |
| `a_apb_stable_wdata` | protocol | none in spec 12 | NOT YET TRUSTED, none planned |
| `a_apb_pstrb_zero_on_read` | protocol | `BUG_APB_PSTRB_ON_READ` | NOT YET TRUSTED, pending |
| `a_apb_addr_aligned` | project rule | `BUG_APB_UNALIGNED_PADDR` | NOT YET TRUSTED, pending |
| `a_apb_bounded_wait` | testbench rule | none planned; fires second in hangs | record only if seen |
| `a_apb_idle_in_reset` | reset rule | `BUG_APB_PSEL_NOT_RESET` | NOT YET TRUSTED, pending |
| `a_axi_awvalid_stable` | protocol, checks the agent | none: no RTL bug can reach it | NOT YET TRUSTED, none planned |
| `a_axi_wvalid_stable` | protocol, checks the agent | none | NOT YET TRUSTED, none planned |
| `a_axi_arvalid_stable` | protocol, checks the agent | none | NOT YET TRUSTED, none planned |
| `a_axi_bvalid_stable` | protocol, IHI 0022H.c A3.2 | `BUG_AXI_BVALID_DROP` | NOT YET TRUSTED, pending |
| `a_axi_rvalid_stable` | protocol | `BUG_AXI_RDATA_UNSTABLE` | NOT YET TRUSTED, pending |
| `a_axi_b_after_aw_w` | protocol, A3.3.1 | `BUG_AXI_B_BEFORE_W` | NOT YET TRUSTED, pending |
| `a_axi_r_after_ar` | protocol | none in spec 12 | NOT YET TRUSTED, none planned |
| `a_axi_no_exokay` | protocol, B1.1.1 | `BUG_AXI_RRESP_EXOKAY` | NOT YET TRUSTED, pending |
| `a_axi_bounded_write` | testbench rule | none planned; second in hangs | record only if seen |
| `a_axi_bounded_read` | testbench rule | none planned; second in hangs | record only if seen |
| `a_axi_valid_low_in_reset` | reset rule, A3.1.2 | `BUG_AXI_VALID_IN_RESET` | NOT YET TRUSTED, pending |
| `a_ahb_addr_stable_when_wait` | protocol, checks the agent | none | NOT YET TRUSTED, none planned |
| `a_ahb_hwdata_stable_when_wait` | protocol, checks the agent | none | NOT YET TRUSTED, none planned |
| `a_ahb_idle_busy_zero_wait` | protocol, IHI 0033C Table 3-1 | `BUG_AHB_IDLE_STALL` | NOT YET TRUSTED, pending |
| `a_ahb_error_first_cycle_ready_low` | protocol, 5.1.3 | `BUG_AHB_ERROR_ONE_CYCLE` | NOT YET TRUSTED, pending |
| `a_ahb_error_two_cycles` | protocol | none in spec 12 | NOT YET TRUSTED, none planned |
| `a_ahb_error_ends` | protocol | none in spec 12 | NOT YET TRUSTED, none planned |
| `a_ahb_pipelining_lockstep` | protocol, bridge level | `BUG_AHB_NO_HREADY_QUAL` | NOT YET TRUSTED, pending, see 6.1 |
| `a_ahb_bounded_wait` | testbench rule | none planned; second in hangs | record only if seen |
| `a_ahb_readyout_high_in_reset` | reset rule | `BUG_AHB_READYOUT_LOW_IN_RESET` | NOT YET TRUSTED, pending |
| `a_ahb_htrans_idle_in_reset` | reset rule, checks the agent | none | NOT YET TRUSTED, none planned |
| `SB_MISSING_APB` | scoreboard | none expected first; possible second for the reset bugs (`SB_*`) | record only if seen |
| `SB_EXTRA_APB` | scoreboard, `check_phase` | `BUG_AHB_NO_HREADY_QUAL`, `BUG_AHB_IDLE_STALL` | NOT YET TRUSTED, pending |
| `SB_FIELD_MISMATCH` | scoreboard | `BUG_AXI_STRB_ALL_ONES`, `BUG_AHB_PSTRB_IGNORES_HADDR` | NOT YET TRUSTED, pending |
| `SB_RESP_MISMATCH` | scoreboard | `BUG_APB_IGNORE_PSLVERR` (`BUG_AXI_RRESP_EXOKAY` is listed but likely silent, 5.3) | NOT YET TRUSTED, pending |
| `SB_RDATA_MISMATCH` | scoreboard | `BUG_AHB_EARLY_READYOUT` | NOT YET TRUSTED, pending |
| `SB_REF_MEM_MISMATCH` | scoreboard | `BUG_AXI_STRB_ALL_ONES` on the read-back | NOT YET TRUSTED, pending |
| `RegModel` | register layer, library id | none in spec 12 | NOT YET TRUSTED, see 6.2 |

Count before the campaign: 39 rows, 20 with a planned catch, 6 that check the agents and can never be reached by an RTL bug, 4 testbench liveness rules that fire second at best, and 9 others with no bug in spec 12.

### 6.1 What `a_ahb_pipelining_lockstep` must count

A tempting way to write the checker advances both counters at `HREADY`-high edges: `acc_cnt` when `HSEL && HTRANS[1]`, the other counter when a data phase was pending. Counted that way the difference is simply the pending flag, 0 or 1 at every edge by construction, and the rule can never fail, which `BUG_AHB_NO_HREADY_QUAL` would show as a `MISSED` label. The spec (section 8.10) therefore defines the second counter, `apb_cnt`, on the APB side. The pipelining property worth checking ties the two sides of the bridge together: accepted AHB address phases never run more than one ahead of completed APB transfers, and APB transfers never run ahead of accepted address phases. The checker sees both buses, because the bridge's APB ports come through the same `(.*)` bind:

```systemverilog
always_ff @(posedge HCLK or negedge HRESETn) begin
  if (!HRESETn) begin
    acc_cnt  <= 0;
    apb_cnt  <= 0;
  end else begin
    if (HSEL && HREADY && HTRANS[1]) acc_cnt  <= acc_cnt + 1;    // AHB address phase accepted
    if (PSEL && PENABLE && PREADY)   apb_cnt  <= apb_cnt + 1;    // APB transfer completed
  end
end
```

The assertion is `(acc_cnt - apb_cnt) inside {0, 1}`. In golden operation the difference is 1 from acceptance to APB completion and 0 from there to the next acceptance; with `BUG_AHB_NO_HREADY_QUAL` it reaches minus one when `apb_requester` completes the re-issued request while the first data phase is still open. Whether the bug really reaches the label is UNVERIFIED until the bug row shows `a_ahb_pipelining_lockstep`. Let the matrix decide: if the first label in the log is `a_ahb_bounded_wait`, the lockstep has not earned trust and the stimulus or the counting must change.

### 6.2 Filling the matrix and publishing it

1. Run the campaign and get every row of `reports/bug_matrix.md` to `CAUGHT_BY_EXPECTED` by the rules of section 5; never by weakening a checker or deleting a bug quietly.

   ```bash
   python3 scripts/regress.py --bugs
   ```

2. For every bug, read the first failing label or id from its log and write `TRUSTED` plus the evidence into the matching row of `docs/bug_injection.md`. Secondary catches seen in the same log (a bounded-liveness rule, `SB_EXTRA_APB` from `check_phase`) earn their rows too, with the same evidence.
3. `RegModel` has no bug in spec 12. A hand run of `bridge_reg_access_test` on `tb_ahb_bridge` with `BUG_AHB_EARLY_READYOUT` returns stale `HRDATA` on a register read and should produce a `RegModel` mirror error (UNVERIFIED; `SB_RDATA_MISMATCH` may be reported first). If it does, record it as a hand-run row with the log path; if not, the row stays `NOT YET TRUSTED`.

   ```bash
   make sim TOP=tb_ahb_bridge TEST=bridge_reg_access_test DEFINES=+define+BUG_AHB_EARLY_READYOUT
   ```

4. Put two numbers in the README status section: "N of 39 checkers trusted" and "19 of 19 bugs caught by the expected checker", with the date, the output of `verilator --version` and the UVM tag `2020.3.1`.
5. The resume says "each checker". Make the README specific about what that means: every checker that is counted has at least one catch recorded; the agent-side rules and the liveness rules are listed as not covered by RTL bugs, with the reason. If you want the seven uncovered RTL-facing rules (`a_apb_setup_one_cycle`, `a_apb_penable_drops_after_ready`, `a_apb_no_penable_without_psel`, `a_apb_stable_wdata`, `a_axi_r_after_ar`, `a_ahb_error_two_cycles`, `a_ahb_error_ends`) covered, that takes seven more one-line macros, which changes the frozen table of spec 12 and belongs in a later version with a `CHANGELOG.md` entry, not in a quiet edit.

---

## 7. Honest limits to state in the README

A reviewer trusts a project more when its limits are written down by its author. Put these in a "Limits" section, in plain words:

1. **Two-state simulation.** Verilator 5.054 has no X or Z at run time. The project writes no `$isunknown` or `=== 'x` checks because they could never fire (spec 13 rule 2); reset bugs are caught by the reset-value rules `a_apb_idle_in_reset`, `a_axi_valid_low_in_reset` and `a_ahb_readyout_high_in_reset` instead. On a four-state simulator the same RTL and testbench would also need X checks.
2. **Bounded liveness is a testbench rule.** `a_apb_bounded_wait`, `a_axi_bounded_write`, `a_axi_bounded_read` and `a_ahb_bounded_wait` use bounds derived from `MAX_APB_WAIT_STATES = 16` (spec 7.4). The protocols allow unlimited wait states; these rules catch a hang in this testbench, nothing more.
3. **Project rules are labeled.** `a_apb_addr_aligned` is a project rule (the agents only generate aligned addresses); the APB specification does not require it.
4. **Agent-side rules are not covered by the bug campaign.** `a_axi_awvalid_stable`, `a_axi_wvalid_stable`, `a_axi_arvalid_stable`, `a_ahb_addr_stable_when_wait`, `a_ahb_hwdata_stable_when_wait` and `a_ahb_htrans_idle_in_reset` check the UVM drivers; an RTL bug cannot reach them, so they are `NOT YET TRUSTED` by this method.
5. **Version-1 stretch goals, not implemented:** `DECERR` (`2'b11`) for AXI addresses outside the window and the AHB not-selected case; out-of-window addresses are never generated, so every upstream transaction has exactly one APB transfer. AHB bursts: `HBURST` is always `SINGLE` and `HTRANS` always `NONSEQ`. A sequence-driven APB responder: the Completer is knob-driven (`apb_completer_driver` with `apb_completer_model`). Parameterized widths, `HPROT` to `PPROT` mapping (`req_prot = 3'b000` on the AHB side), line coverage of `rtl/`.
6. **No clocking blocks.** Drivers and monitors use `<=` at `@(posedge CLK)` because Verilator issue 7688 (clocking blocks through virtual interfaces) was open on 2026-11-06. Revisit when it closes.
7. **Design decisions a reader may question**, stated as decisions: one outstanding transaction per bridge; a complete write wins over a waiting read; `WSTRB` is forwarded to `PSTRB` although AXI lets a Subordinate ignore strobes; `PSTRB` and `PSLVERR` are optional in APB and this Completer implements both; errored data is `0xDEAD_BEEF`, passed through unchanged, and never compared; errored writes never change memory or the register mirror.
8. **Reset clears the Completer memory** (`clear_mem_on_reset = 1`) and the scoreboard's `ref_mem` at the same time, unlike real SRAM. The register model is reset by the test while reset is asserted.
9. **Coverage exclusions are listed before the run** in `docs/coverage_plan.md`: five per bridge top (`cg_apb.cp_gap.b2b` and `.one`, `cg_apb.x_region_err.<hole,okay>` and `.<rsvd,okay>`, the cover `c_apb_back_to_back`), each with a cycle-count reason. Bug runs never enter the merge.
10. **The bug set is hand-written**, 19 macros (7 in `apb_requester`, 6 in each bridge), one RTL decision each, not a mutation campaign; MCY and commercial fault-injection tools are out of scope.
11. **Wording.** Requester and Completer (APB), Manager and Subordinate (AXI, AHB); the older words master and slave appear once, to help search.
12. **Tool facts are dated.** Verilator 5.054 of 2026-11-01, UVM tag `2020.3.1` built with `+define+UVM_NO_DPI`; EDA Playground only for spot checks.

---

## 8. Ten interview questions

Each answer is two sentences and names the artifact. Say the names; interviewers notice when a candidate can point at a file.

1. **How do you know your checkers actually work?** Each checker is trusted only after it has caught an injected RTL bug from the table in spec 12, and `reports/bug_matrix.md` plus the trust table in `docs/bug_injection.md` show which bug, which test and which seed. A passing regression on its own only shows that nothing fired, which is also what a broken checker does.

2. **What is the golden gate and why do you need it?** Before any bug is measured, the same test with the same seed must pass on the golden RTL, otherwise an unrelated failure would be counted as a catch. The definition comes from functional qualification: a fault is detected if the test fails with it inserted and passes without it.

3. **How do you know the bug you measured was really in the binary?** The runner greps `rtl/` for a real `ifdef` of the macro before building, exactly one `+define+BUG_*` goes into its own build directory, and the bug block prints `BUG_ACTIVE: <macro>` at time zero. A row without the banner is `CONFIG_ERROR`, never `MISSED`.

4. **Name a bug only an assertion can catch, and one only the scoreboard can catch.** `BUG_APB_PENABLE_EARLY` breaks the shape of the SETUP phase, which the scoreboard cannot see because the data would still be right, so `a_apb_first_cycle_is_setup` catches it. `BUG_APB_IGNORE_PSLVERR` breaks no handshake rule on either bus, so only `SB_RESP_MISMATCH`, comparing the upstream response with the `PSLVERR` the APB monitor observed, can catch it.

5. **Why is the register model predicted from the APB monitor instead of auto-predicted?** With `set_auto_predict(0)` and `bridge_reg_predictor` on `apb_agent.monitor.ap`, the mirror changes only when the transfer is observed on the far side of the bridge, so every register test also checks the bridge and the adapters. The predictor drops errored transfers, and register tests run with `slverr_pct = 0`.

6. **Why does the scoreboard never predict `PSLVERR`?** The Completer decides errors (an unmapped address or `slverr_pct`), so the scoreboard takes the `PSLVERR` the APB monitor observed as the truth and checks only that the upstream response encodes it, `SLVERR` or `HRESP = 1`, skipping the data compare and the memory update. The APB specification leaves errored data unspecified, so comparing it would create false failures.

7. **What does "AHB pipelining" mean and how did you verify it?** The address phase of transfer N+1 is presented during the data phase of transfer N, which the `pipelined = 1` mode of `ahb_manager_driver` does and the cover `c_ahb_back_to_back` proves happened. `a_ahb_pipelining_lockstep` keeps accepted address phases and APB completions within one of each other, and `BUG_AHB_NO_HREADY_QUAL`, the bridge sampling the address phase while `HREADY` is low, is the bug it must catch.

8. **Your scoreboard receives the APB item before the upstream item. Why, and what if you had assumed the opposite?** The APB transfer completes before the bridge raises `BVALID`, `RVALID` or `HREADYOUT`, so `apb_monitor` publishes first and the item waits in `apb_q` for its upstream partner. A scoreboard that expected the upstream item first would report `SB_MISSING_APB` on every transaction and `SB_EXTRA_APB` at the end.

9. **How did you handle a reset in the middle of traffic?** Spec 7.1 has one table for every component: drivers go to idle levels at `negedge rst_n` and finish the in-flight item with `aborted = 1`, monitors drop partial transactions, the scoreboard clears `apb_q` and `ref_mem`, the Completer model reloads its reset values, and the test calls `regmodel.reset()` while reset is asserted. `BUG_APB_PSEL_NOT_RESET`, `BUG_AXI_VALID_IN_RESET` and `BUG_AHB_READYOUT_LOW_IN_RESET` prove the three reset-value assertions.

10. **What can your setup not show?** Verilator is two-state, so there are no X checks and reset bugs are caught by reset-value rules; the bounded-liveness rules are testbench rules with bounds derived from `MAX_APB_WAIT_STATES`; and version 1 generates no out-of-window addresses, no `DECERR` and no AHB bursts. The README lists these limits and the checkers that are `NOT YET TRUSTED`.

---

## 9. Pitfalls

1. **A misspelled macro compiles the golden RTL.** The campaign then reports `MISSED` for a bug that was never there. The runner's `ifdef` grep and the `BUG_ACTIVE` banner exist for this; never skip either.
2. **Measuring bugs without the golden gate.** A test that fails for an unrelated reason is counted as a catch. The runner refuses to continue after a golden failure; do not work around it.
3. **Counting a timeout as a catch.** A `UVM_FATAL` from the phase timeout is `CAUGHT_BY_OTHER`. The bounded-liveness rules exist so that a hang gets a named label before the timeout, and even that label is only a catch when spec 12 expects it.
4. **A cooperative Completer hides timing bugs.** With zero wait states `BUG_APB_IGNORE_PREADY` is invisible; with a read of an unwritten word `BUG_AHB_EARLY_READYOUT` is invisible. Wait states (`+max_wait=`), `pready_idle_random = 1` and read-after-write are part of the checking, not decoration.
5. **READY tied high, or AW and W always together.** `BUG_AXI_BVALID_DROP`, `BUG_AXI_RDATA_UNSTABLE` and `BUG_AXI_B_BEFORE_W` cannot be activated by a driver whose `bready_delay` and `rready_delay` are always zero and whose `aw_delay` and `w_delay` are always equal. The constraints of spec 8.4 keep them in `[0:3]`; `bridge_b2b_test` zeroes the response delays and keeps the request delays at 0 or 1, which is why it cannot expose the two response bugs.
6. **A non-pipelined AHB driver.** `BUG_AHB_NO_HREADY_QUAL` becomes untestable and `a_ahb_pipelining_lockstep` unprovable while the resume still says "AHB pipelining". `ahb_pipeline_test` must run with `pipelined = 1`.
7. **Sampling `PSLVERR` whenever `PENABLE` is high.** It is valid only when `PSEL`, `PENABLE` and `PREADY` are all high (IHI 0024E 3.4); a monitor that samples it earlier reports phantom `SB_RESP_MISMATCH` errors in every waited transfer.
8. **Comparing data after an error.** Spec 7.2 skips the data compare and the memory update for an errored transaction, because the APB specification allows the Completer to return anything and to have updated or not updated its state. The research's "mark the address unknown until the next good write" is a different mechanism; the spec's rule is simpler and is the one to implement.
9. **Expecting the predictor to track memory.** `bridge_reg_predictor` handles the seven registers of spec 5 only; the memory region is the scoreboard's `ref_mem`. Do not look for memory in the register model.
10. **Volatile fields.** A field configured `volatile = 1` is excluded from the mirror compare, so a wrong read would pass silently. Every field in this project is `volatile = 0` (spec 5 rule 5).
11. **Assuming upstream-first ordering in the scoreboard.** The APB item arrives first, always; a scoreboard that pops the upstream side first reports false `SB_MISSING_APB` errors.
12. **Merging bug-run coverage.** It inflates or corrupts the closure report. The runner refuses `--cov` with `--bugs`; by hand, point `verilator_coverage` only at `sim/runs/<top>/`.
13. **Clocking blocks through virtual interfaces.** Verilator issue 7688 can drop data; the project drives with `<=` at `@(posedge CLK)` instead (SV note 4.2).
14. **Reading IHI 0022 Issue L for AXI4-Lite.** Issue J removed the AXI4-Lite chapter; read IHI 0022H.c chapter B1.
15. **Matching an id and recording a label.** `expect_ids` matches `APB_SVA`, which eleven rules share. The trust matrix is filled from the label in the `UVM_ERROR` line, never from the runner's verdict alone (section 5.1).
16. **Two bugs on one line.** Two macros that shape the same output tempt you to nest `ifdef` blocks. Chain two bug hooks instead, as `paddr_base` and `PADDR` do (section 3.3).
17. **One seed for the reset bugs.** `BUG_APB_PSEL_NOT_RESET` and `BUG_AXI_VALID_IN_RESET` depend on where the random resets land; a `MISSED` on one seed is a reason to try another seed and to record the one that works, not a reason to drop the bug.
18. **Weakening a checker to turn a row green.** If a bug is caught by the wrong label, fix the checker that should have fired, or change `expect_ids` with a written reason. Never relax the rule that fired.
19. **Using the research's names.** `BUG_APB_01_PENABLE_WITH_PSEL`, `APB_SETUP_PENABLE_LOW`, `SB_DATA_MISMATCH`, `SB_ORPHAN_APB`, `MAP_PSTRB_EQ_UPSTREAM` and `docs/checkers.md` appear in the research and nowhere in the repository. The names are `BUG_APB_PENABLE_EARLY`, `a_apb_first_cycle_is_setup`, `SB_RDATA_MISMATCH` and `SB_REF_MEM_MISMATCH`, `SB_EXTRA_APB`, the scoreboard's strobe compare, and `docs/bug_injection.md`.

---

## 10. Checklist

Before you call the bug campaign done and copy its tables into the README, you should be able to, without looking anything up:

- [ ] say which artifact proves each of the 19 phrases of the resume text, and which four phrases need extra care and why;
- [ ] write one bug block from memory in the `ifdef`/`else`/`endif` form with the golden code in `else` and the `BUG_ACTIVE` banner inside the `ifdef`;
- [ ] explain why the banner is the one `initial` block the RTL may contain, and why only in bug builds;
- [ ] name the three bug hooks of `apb_requester` and say why hooks exist;
- [ ] run `grep -rn 'define BUG_' rtl/ tb/ flist/` and `grep -c 'ifdef BUG_'` on the three RTL files and know what each must print;
- [ ] run `python3 scripts/regress.py --bug BUG_APB_PENABLE_EARLY` and find, in its log, the banner, the two `checker alive` lines, the first `UVM_ERROR` with its id and label, and the banner line `=== TEST FAILED ===`;
- [ ] state the golden gate in one sentence and say what exit status 2 from `--bugs` means;
- [ ] define `CAUGHT_BY_EXPECTED`, `CAUGHT_BY_OTHER`, `MISSED` and `CONFIG_ERROR` and say what each asks you to do next;
- [ ] explain the difference between the id the runner matches and the label the trust matrix records;
- [ ] diagnose a `MISSED` row with the three questions (activated, propagated, detected) and name the cover property that answers the first one for at least three bugs;
- [ ] say what `apb_cnt` in `a_ahb_pipelining_lockstep` counts and why an AHB-only count can never fail;
- [ ] list the checkers that no RTL bug can reach and say how the README words that;
- [ ] recite the limits of section 7 that concern two-state simulation, bounded liveness and the version-1 stretch goals;
- [ ] answer the ten questions of section 8 in two sentences each, naming files, labels and ids.

If any box is unchecked, reread that section, then rerun the command or the bug it refers to.
