# Phase 8: Bug injection

Result when done: the nineteen bug macros of the spec section 12 live in the three RTL modules, each as one `` `ifdef ``/`` `else ``/`` `endif `` block with the golden code in the `else` branch and a `BUG_ACTIVE` banner inside the `ifdef`; `scripts/bugs.json` names the top, test, seed and expected ids of every bug; `python3 scripts/regress.py --bugs` passes the golden gate, compiles every bug into its own build and writes `reports/bug_matrix.md` with every row `CAUGHT_BY_EXPECTED`; `docs/bug_injection.md` explains the method and holds the checker trust table, every checker `TRUSTED` with its evidence or `NOT YET TRUSTED` with the reason; tag `v0.7.0`. This is the phase that turns "I wrote checkers" into "I proved my checkers catch bugs", the last claim of the resume text.

Estimate: one to two weeks. Most of the calendar time is simulator builds: the campaign compiles two golden tops and nineteen bug variants, two to three minutes each. Start a build, then read the next step while it runs.

Naming reminder: the spec (`docs/architecture.md`) section 3 fixes every name below, and section 12 fixes the nineteen macro names, their modules, their expected ids and their exposing tests. Nothing under `tb/apb/`, `tb/axi4l/`, `tb/ahb/`, `tb/sva/`, `tb/tests/` or `tb/top/` changes in this phase. The RTL changes twice per module: first a refactor that creates named one-line decisions ("bug hooks") and changes no behavior, then the bug blocks around those lines. One line of `tb/env/bridge_scoreboard.sv` changes in step 8.5, for a reason that step explains. The runner of Phase 7 gets a small extension (three edits) in step 8.5.

Two warnings before you start. First, the golden build must stay golden: no file in the repository may ever contain `` `define BUG_ ``, and `DEFINES` carries at most one `+define+BUG_*` at a time. Second, a hand run such as `make sim TOP=tb_axi4l_bridge TEST=bridge_smoke_test DEFINES=+define+BUG_APB_PENABLE_EARLY` builds into its own directory (`sim/build/tb_axi4l_bridge_BUG_APB_PENABLE_EARLY`, the Makefile's build key includes the define) but writes its log into `sim/runs/tb_axi4l_bridge/bridge_smoke_test/seed_1/`, the same directory as the golden run of seed 1. Hand runs are for looking. Anything you cite comes from the runner, which keeps bug runs under `sim/runs/bugs/<macro>/<test>/seed_<N>/`.

---

### Step 8.1: Branch, read, and the method on one page

**Goal:** start the phase branch; have the whole method in your head before touching the RTL: what a bug block looks like, what the runner does with it, and what each of the four verdicts means.

**Read:** claims note, all of it (the method, the nineteen macros, the classifications, the trust matrix, the pitfalls); spec section 12; Python note, the section on `scripts/bugs.json` and the section on bug mode; SVA note, sections 5 and 6 (cover properties, vacuous passes, and why every important rule gets an injected bug).

**Do:**

1. ```bash
   git switch main
   ```
   ```bash
   git pull
   ```
   ```bash
   git switch -c feat/phase8-bug-injection
   ```
2. Read this page twice. It is the whole method; the rest of the phase is typing.

   **A bug is a macro.** `+define+BUG_X` on the Verilator command line defines the name `BUG_X` for the preprocessor. In the RTL, `` `ifdef BUG_X `` compiles the lines up to `` `else `` when the name is defined and the lines between `` `else `` and `` `endif `` when it is not. The wrong code goes first, the correct (golden) code goes in the `else` branch, so that a reader sees both side by side and the golden build (nothing defined) is the plain build:
   ```systemverilog
   `ifdef BUG_APB_PENABLE_EARLY
     assign PENABLE = (state != IDLE);              // BUG: high in SETUP as well
     initial $display("BUG_ACTIVE: BUG_APB_PENABLE_EARLY");
   `else
     assign PENABLE = (state == ACCESS);            // golden: IHI 0024E 4.1
   `endif
   ```
   **The rules.** One block per macro: never two blocks for one name, never one block for two names, never a block nested in another block. Default off: no file contains `` `define BUG_ ``. RTL only: blocks live in `rtl/apb_requester.sv`, `rtl/axi4l_to_apb_bridge.sv` and `rtl/ahb_to_apb_bridge.sv`, never in `apb_mem_completer.sv` and never under `tb/`. Exactly one macro per build: the Makefile's build key puts the macro name into the build directory, so a bug binary never overwrites the golden one. Minimal and plausible: a bug changes one continuous assignment or one register block, the kind of slip a designer makes, never a port, a parameter or a file list, so every test compiles with every bug. Golden code stays in the `else` branch, never moved elsewhere. The spec's names, unchanged, because they are the keys of `scripts/bugs.json`, the rows of `reports/bug_matrix.md` and the grep pattern of the runner.

   **The banner.** Inside the `ifdef` branch, `initial $display("BUG_ACTIVE: BUG_X");` prints once at time zero. A misspelled macro on the command line compiles the golden RTL silently and the campaign would report `MISSED` for a bug that was never there; the banner is the proof that the bug was in the binary. This `initial` is the one exception to "no `initial` blocks in RTL" (spec section 6): it exists only in bug builds.

   **Bug hooks.** An `initial` block is legal at module level only, next to `assign` statements and `always` blocks, not inside a `case` arm or an `always_comb`. Several bugs of spec 12 are naturally one `case` arm: `BUG_APB_IGNORE_PREADY` changes how `ACCESS` ends. So before a block can wrap such a decision, the decision becomes a one-line `assign` of a named helper signal, and the state machine reads the helper. The claims note calls those helpers bug hooks. Steps 8.2 to 8.4 therefore each begin with a refactor that adds the hooks and changes no behavior, proven by the golden tests, and only then add the blocks. Two bugs that shape the same output (`BUG_APB_UNALIGNED_PADDR` and `BUG_APB_ADDR_CHANGES_IN_ACCESS` both shape `PADDR`) get two chained hooks, so their blocks never nest.

   **The golden gate.** A bug run proves something only if the same test with the same seed passes on the golden RTL; otherwise a failure that has nothing to do with the bug would count as a catch. The runner's `--bugs` mode builds the golden tops first and runs every (top, test, seed) of `scripts/bugs.json` without any macro; one golden failure stops the campaign with exit status 2.

   **The macro grep and the banner check.** Before building a bug, the runner looks for a real `` `ifdef <macro> `` in `rtl/*.sv`; a comment that only names the macro does not count. Not found: `CONFIG_ERROR`, nothing is built. After the run, the log must contain the banner; your runner may not check it yet, and step 8.5 adds that check with the same verdict.

   **The four verdicts**, computed from `sim.log` only, never from exit codes (spec 8.9):

   | Verdict | Meaning | What it asks of you |
   |---------|---------|---------------------|
   | `CAUGHT_BY_EXPECTED` | the run failed and one id of `expect_ids` appears among its `UVM_ERROR` and `UVM_FATAL` lines | read the label too (an id such as `APB_SVA` is shared by eleven rules); record the catch in the trust table |
   | `CAUGHT_BY_OTHER` | the run failed, but only through ids the table did not predict; a `UVM_FATAL` from the phase timeout, a `TIMEOUT` of the wall clock or a Verilator `%Error` count here | the expected checker is unproven: find out why it stayed silent, fix the stimulus or the expectation, never weaken a checker |
   | `MISSED` | every listed run passed, banner present | a finding about the testbench: the bug was not activated, or not propagated, or not detected (step 8.6) |
   | `CONFIG_ERROR` | no `` `ifdef <macro> `` in `rtl/*.sv`, a failed build, a test that is not in `scripts/testlist.json` for that top, or no banner | a finding about the campaign setup; nothing was measured |

3. Prove the two "default off" facts about the repository as it is today. The first command must print nothing (no file defines a bug macro); the second must print `0` three times (no blocks yet):
   ```bash
   grep -rn 'define BUG_' rtl/ tb/ flist/
   ```
   ```bash
   grep -c 'ifdef BUG_' rtl/apb_requester.sv rtl/axi4l_to_apb_bridge.sv rtl/ahb_to_apb_bridge.sv
   ```
4. See how the Makefile keeps a bug build apart from the golden build (nothing is built; `vars` only prints names):
   ```bash
   make vars TOP=tb_axi4l_bridge DEFINES=+define+BUG_APB_PENABLE_EARLY
   ```
5. Confirm the runner of Phase 7 has its bug mode:
   ```bash
   python3 scripts/regress.py --help
   ```
6. Answer in writing, two sentences each: why does the banner live inside the `ifdef` and not next to the block; why must the golden gate run before any bug; why is a `CAUGHT_BY_OTHER` row not a pass; what is the difference between the id the runner matches and the label the trust table records; why is coverage from a bug run never merged.

**Check:** `git branch --show-current` prints `feat/phase8-bug-injection`; the first grep prints nothing; the second prints `rtl/apb_requester.sv:0`, `rtl/axi4l_to_apb_bridge.sv:0`, `rtl/ahb_to_apb_bridge.sv:0`; `make vars` prints `BUILD_KEY = tb_axi4l_bridge_BUG_APB_PENABLE_EARLY` and `RUN_DIR   = sim/runs/tb_axi4l_bridge/apb_smoke_test/seed_1` (the run directory does not know about the define, which is the second warning above); the help text lists `--bugs` and `--bug MACRO`.

**Report:** the output of items 3 to 5 and your five answers.

- [ ] 8.1 done

---

### Step 8.2: `apb_requester`: bug hooks, then the seven APB macros

**Goal:** `rtl/apb_requester.sv` carries the seven `BUG_APB_*` macros of spec 12 in exactly the form of step 8.1, the golden build behaves exactly as before on both bridge tops, and one bug build prints its banner and fails the expected rule.

**Read:** spec section 6.1 and the seven `BUG_APB_*` rows of section 12; claims note, the section on bug hooks and the `apb_requester` part of the macro list; your `rtl/apb_requester.sv` from step 3.7, open beside this page.

**Do:**

1. First the refactor, with no bugs yet. Four things move in the Phase 3 file, none of them changes what the module does: the output `always_comb` becomes seven `assign` statements (an `initial` banner can sit next to an `assign`, not inside an `always_comb`); the `ACCESS` exit and the response capture read a new hook `access_done` instead of `PREADY` directly; the captured error flag comes through a new hook `slverr_in`; `PADDR` is built from a new hook `paddr_base`, so that the two `PADDR` bugs chain instead of nesting; and the state register gets its own `always_ff`, so that one block can later remove its reset branch without touching the request registers. Replace the whole of `rtl/apb_requester.sv` with this golden version (the port list is unchanged from step 3.7; type it again anyway and compare):
   ```systemverilog
   // APB4 requester state machine shared by both bridges (docs/architecture.md section 6.1).
   // A request is accepted when req_valid and req_ready are both high at a clock edge; the APB
   // transfer then takes one SETUP cycle and one or more ACCESS cycles; rsp_valid is a one-cycle
   // pulse in the first IDLE cycle after the completing edge.
   //
   // Phase 8: every decision an injected bug of docs/architecture.md section 12 may change is a
   // one-line continuous assignment (a "bug hook": access_done, slverr_in, paddr_base, the APB
   // output assigns) or the state register on its own. A BUG_* block wraps exactly one of them,
   // with the golden code in its else branch. Without a +define+BUG_* this file is the golden RTL.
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

     // bug hooks (Phase 8): the three decisions a bug macro may change
     logic        access_done;   // 1: this ACCESS cycle is the completing one
     logic        slverr_in;     // the error flag captured at the completing edge
     logic [31:0] paddr_base;    // the address put on PADDR

     assign req_ready = (state == IDLE);

     assign access_done = PREADY;                   // golden: stay in ACCESS while PREADY is low
     assign slverr_in   = PSLVERR;                  // golden: the Completer's error flag
     assign paddr_base  = {addr_r[31:2], 2'b00};    // golden: project rule 7.3, PADDR word aligned

     // next state
     always_comb begin
       state_n = state;
       case (state)
         IDLE:    if (req_valid && req_ready) state_n = SETUP;
         SETUP:   state_n = ACCESS;                    // SETUP lasts exactly one cycle
         ACCESS:  if (access_done) state_n = IDLE;     // PREADY is looked at in ACCESS only
         default: state_n = IDLE;
       endcase
     end

     // state register, on its own so that one bug macro can wrap it
     always_ff @(posedge PCLK or negedge PRESETn) begin
       if (!PRESETn) state <= IDLE;
       else          state <= state_n;
     end

     // request capture
     always_ff @(posedge PCLK or negedge PRESETn) begin
       if (!PRESETn) begin
         addr_r  <= '0;
         write_r <= 1'b0;
         wdata_r <= '0;
         strb_r  <= '0;
         prot_r  <= '0;
       end else if (state == IDLE && req_valid) begin
         addr_r  <= req_addr;
         write_r <= req_write;
         wdata_r <= req_wdata;
         strb_r  <= req_strb;
         prot_r  <= req_prot;
       end
     end

     // response: captured at the completing edge (PSEL, PENABLE and PREADY all high), valid for one cycle
     always_ff @(posedge PCLK or negedge PRESETn) begin
       if (!PRESETn) begin
         rsp_valid  <= 1'b0;
         rsp_rdata  <= '0;
         rsp_slverr <= 1'b0;
       end else begin
         rsp_valid <= (state == ACCESS) && access_done;
         if (state == ACCESS && access_done) begin
           rsp_rdata  <= PRDATA;
           rsp_slverr <= slverr_in;
         end
       end
     end

     // APB outputs come from registers only, so nothing on the bus changes between SETUP and completion
     assign PSEL    = (state != IDLE);
     assign PENABLE = (state == ACCESS);            // golden: IHI 0024E 4.1, PENABLE marks ACCESS only
     assign PWRITE  = write_r;
     assign PADDR   = paddr_base;
     assign PWDATA  = wdata_r;
     assign PSTRB   = write_r ? strb_r : 4'b0000;   // golden: IHI 0024E 3.2, all strobes low on a read
     assign PPROT   = prot_r;
   endmodule
   ```
2. Lint, then prove the refactor changed nothing, first with the plain testbench of step 3.7 (fast, no UVM), then on both bridge tops:
   ```bash
   verilator --lint-only -Wall -Wno-fatal --timescale 1ns/1ps rtl/apb_requester.sv --top-module apb_requester
   ```
   ```bash
   make sim TOP=apb_requester_tb TEST=none FLIST=sandbox/06_apb_requester_tb/apb_requester_tb.f UVM=0
   ```
   ```bash
   make sim TOP=apb_requester_tb TEST=ws2 FLIST=sandbox/06_apb_requester_tb/apb_requester_tb.f DEFINES=+define+WS=2 UVM=0
   ```
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_smoke_test
   ```
   ```bash
   make run TOP=tb_axi4l_bridge TEST=bridge_wait_test SEED=4 PLUSARGS="+n_items=200"
   ```
   ```bash
   make sim TOP=tb_ahb_bridge TEST=bridge_smoke_test
   ```
   ```bash
   make run TOP=tb_ahb_bridge TEST=ahb_pipeline_test SEED=4 PLUSARGS="+n_items=200"
   ```
   All six runs must pass exactly as before. Then commit the refactor on its own, so that the bug blocks are a separate, readable diff:
   ```bash
   git add -A
   ```
   ```bash
   git commit -m "Refactor apb_requester: bug hooks and a separate state register, no behavior change"
   ```
3. Now the seven blocks. Each one replaces exactly one line (or, for the state register, one block) of the file you just typed; the table says which, and the edits follow. Read the table against spec section 12 once before typing:

   | Macro | Wraps | Bug | Expected id and label | Exposing test (top) |
   |-------|-------|-----|-----------------------|---------------------|
   | `BUG_APB_PENABLE_EARLY` | `assign PENABLE` | `PENABLE` high from SETUP on | `APB_SVA`, `a_apb_first_cycle_is_setup` | `bridge_smoke_test` (AXI) |
   | `BUG_APB_ADDR_CHANGES_IN_ACCESS` | `assign PADDR` | `PADDR` plus 4 in ACCESS | `APB_SVA`, `a_apb_stable_ctrl` | `bridge_smoke_test` (AXI) |
   | `BUG_APB_IGNORE_PREADY` | `assign access_done` | ACCESS ends after one cycle | `APB_SVA`, `a_apb_access_holds_until_ready` | `bridge_wait_test` (AXI), wait states 0 to 8 |
   | `BUG_APB_PSTRB_ON_READ` | `assign PSTRB` | `4'b1111` on reads | `APB_SVA`, `a_apb_pstrb_zero_on_read` | `bridge_smoke_test` (AXI) |
   | `BUG_APB_IGNORE_PSLVERR` | `assign slverr_in` | the error is dropped | `SB_RESP_MISMATCH` | `bridge_err_test` (AXI), `slverr_pct = 20` |
   | `BUG_APB_UNALIGNED_PADDR` | `assign paddr_base` | `PADDR[1:0]` passed through | `APB_SVA`, `a_apb_addr_aligned` | `ahb_pipeline_test` (AHB), byte and halfword lanes |
   | `BUG_APB_PSEL_NOT_RESET` | the state register | no reset branch | `APB_SVA`, `a_apb_idle_in_reset` (or `SB_*`) | `bridge_reset_test` (AXI), a reset inside a transfer |

   Edit 1. Replace the line
   ```systemverilog
     assign access_done = PREADY;                   // golden: stay in ACCESS while PREADY is low
   ```
   with
   ```systemverilog
   `ifdef BUG_APB_IGNORE_PREADY
     assign access_done = 1'b1;                     // BUG: ACCESS always ends after one cycle
     initial $display("BUG_ACTIVE: BUG_APB_IGNORE_PREADY");
   `else
     assign access_done = PREADY;                   // golden: stay in ACCESS while PREADY is low
   `endif
   ```
   With the bug, a completer that inserts a wait state sees the requester leave ACCESS while `PREADY` is still low; `a_apb_access_holds_until_ready` fires at the next edge. With zero wait states the bug is invisible: leaving after one cycle is right when `PREADY` is already high. That is why spec 12 names `bridge_wait_test`.

   Edit 2. Replace the line
   ```systemverilog
     assign slverr_in   = PSLVERR;                  // golden: the Completer's error flag
   ```
   with
   ```systemverilog
   `ifdef BUG_APB_IGNORE_PSLVERR
     assign slverr_in   = 1'b0;                     // BUG: the Completer's error is dropped
     initial $display("BUG_ACTIVE: BUG_APB_IGNORE_PSLVERR");
   `else
     assign slverr_in   = PSLVERR;                  // golden: the Completer's error flag
   `endif
   ```
   No handshake rule is broken on either bus, so no assertion can see this one. The APB monitor records `slverr = 1`, the upstream response says OKAY, and `SB_RESP_MISMATCH` is the only checker that compares the two.

   Edit 3. Replace the line
   ```systemverilog
     assign paddr_base  = {addr_r[31:2], 2'b00};    // golden: project rule 7.3, PADDR word aligned
   ```
   with
   ```systemverilog
   `ifdef BUG_APB_UNALIGNED_PADDR
     assign paddr_base  = addr_r;                   // BUG: PADDR[1:0] passed through
     initial $display("BUG_ACTIVE: BUG_APB_UNALIGNED_PADDR");
   `else
     assign paddr_base  = {addr_r[31:2], 2'b00};    // golden: project rule 7.3, PADDR word aligned
   `endif
   ```
   Every AXI address is constrained to `addr[1:0] == 0`, so every test on `tb_axi4l_bridge` is blind to this bug; a byte or halfword transfer on a non-zero lane in `ahb_pipeline_test` is what activates it, and `a_apb_addr_aligned` (a project rule, not an APB rule) is what sees it. The scoreboard compares `addr[31:2]` only (spec 7.3), so it stays silent.

   Edit 4. Replace the four lines of the state register
   ```systemverilog
     always_ff @(posedge PCLK or negedge PRESETn) begin
       if (!PRESETn) state <= IDLE;
       else          state <= state_n;
     end
   ```
   with
   ```systemverilog
   `ifdef BUG_APB_PSEL_NOT_RESET
     always_ff @(posedge PCLK) state <= state_n;    // BUG: the state register has no reset branch
     initial $display("BUG_ACTIVE: BUG_APB_PSEL_NOT_RESET");
   `else
     always_ff @(posedge PCLK or negedge PRESETn) begin
       if (!PRESETn) state <= IDLE;
       else          state <= state_n;
     end
   `endif
   ```
   Verilator is two-state and the Makefile sets no random initialization, so an unreset register starts at 0, which is `IDLE`: the time-zero reset of every test is blind to this bug. It shows only when a reset lands while the state is `SETUP` or `ACCESS`; `PSEL` then stays high through the reset and `a_apb_idle_in_reset`, the one APB rule without `disable iff`, fires on the first reset edge. Whether a given seed of `bridge_reset_test` lands a reset inside a transfer is luck, which is why spec 12 asks for several seeds and step 8.6 has a procedure for it.

   Edit 5. Replace the line
   ```systemverilog
     assign PENABLE = (state == ACCESS);            // golden: IHI 0024E 4.1, PENABLE marks ACCESS only
   ```
   with
   ```systemverilog
   `ifdef BUG_APB_PENABLE_EARLY
     assign PENABLE = (state != IDLE);              // BUG: high in SETUP as well
     initial $display("BUG_ACTIVE: BUG_APB_PENABLE_EARLY");
   `else
     assign PENABLE = (state == ACCESS);            // golden: IHI 0024E 4.1, PENABLE marks ACCESS only
   `endif
   ```
   You saw this exact mistake in step 3.11, typed by hand and undone with git; now it is a switch.

   Edit 6. Replace the line
   ```systemverilog
     assign PADDR   = paddr_base;
   ```
   with
   ```systemverilog
   `ifdef BUG_APB_ADDR_CHANGES_IN_ACCESS
     assign PADDR   = paddr_base + ((state == ACCESS) ? 32'd4 : 32'd0);   // BUG: PADDR moves in ACCESS
     initial $display("BUG_ACTIVE: BUG_APB_ADDR_CHANGES_IN_ACCESS");
   `else
     assign PADDR   = paddr_base;
   `endif
   ```
   In the first ACCESS cycle `PADDR` differs from the SETUP cycle, so `$stable(PADDR)` is false and `a_apb_stable_ctrl` fires even with zero wait states. The UVM completer and the APB monitor both capture the address in the SETUP cycle, where it is still right, so the scoreboard is blind: a protocol-shape bug that only an assertion sees.

   Edit 7. Replace the line
   ```systemverilog
     assign PSTRB   = write_r ? strb_r : 4'b0000;   // golden: IHI 0024E 3.2, all strobes low on a read
   ```
   with
   ```systemverilog
   `ifdef BUG_APB_PSTRB_ON_READ
     assign PSTRB   = write_r ? strb_r : 4'b1111;   // BUG: strobes driven on a read
     initial $display("BUG_ACTIVE: BUG_APB_PSTRB_ON_READ");
   `else
     assign PSTRB   = write_r ? strb_r : 4'b0000;   // golden: IHI 0024E 3.2, all strobes low on a read
   `endif
   ```
   The completer ignores `PSTRB` on reads and the scoreboard compares strobes for writes only, so again only the assertion, `a_apb_pstrb_zero_on_read`, can see it.

4. After the seven edits the body of the module, from the hook declarations to `endmodule`, reads exactly like this (compare line by line; the port list above it is unchanged):
   ```systemverilog
     // bug hooks (Phase 8): the three decisions a bug macro may change
     logic        access_done;   // 1: this ACCESS cycle is the completing one
     logic        slverr_in;     // the error flag captured at the completing edge
     logic [31:0] paddr_base;    // the address put on PADDR

     assign req_ready = (state == IDLE);

   `ifdef BUG_APB_IGNORE_PREADY
     assign access_done = 1'b1;                     // BUG: ACCESS always ends after one cycle
     initial $display("BUG_ACTIVE: BUG_APB_IGNORE_PREADY");
   `else
     assign access_done = PREADY;                   // golden: stay in ACCESS while PREADY is low
   `endif
   `ifdef BUG_APB_IGNORE_PSLVERR
     assign slverr_in   = 1'b0;                     // BUG: the Completer's error is dropped
     initial $display("BUG_ACTIVE: BUG_APB_IGNORE_PSLVERR");
   `else
     assign slverr_in   = PSLVERR;                  // golden: the Completer's error flag
   `endif
   `ifdef BUG_APB_UNALIGNED_PADDR
     assign paddr_base  = addr_r;                   // BUG: PADDR[1:0] passed through
     initial $display("BUG_ACTIVE: BUG_APB_UNALIGNED_PADDR");
   `else
     assign paddr_base  = {addr_r[31:2], 2'b00};    // golden: project rule 7.3, PADDR word aligned
   `endif

     // next state
     always_comb begin
       state_n = state;
       case (state)
         IDLE:    if (req_valid && req_ready) state_n = SETUP;
         SETUP:   state_n = ACCESS;                    // SETUP lasts exactly one cycle
         ACCESS:  if (access_done) state_n = IDLE;     // PREADY is looked at in ACCESS only
         default: state_n = IDLE;
       endcase
     end

     // state register, on its own so that one bug macro can wrap it
   `ifdef BUG_APB_PSEL_NOT_RESET
     always_ff @(posedge PCLK) state <= state_n;    // BUG: the state register has no reset branch
     initial $display("BUG_ACTIVE: BUG_APB_PSEL_NOT_RESET");
   `else
     always_ff @(posedge PCLK or negedge PRESETn) begin
       if (!PRESETn) state <= IDLE;
       else          state <= state_n;
     end
   `endif

     // request capture
     always_ff @(posedge PCLK or negedge PRESETn) begin
       if (!PRESETn) begin
         addr_r  <= '0;
         write_r <= 1'b0;
         wdata_r <= '0;
         strb_r  <= '0;
         prot_r  <= '0;
       end else if (state == IDLE && req_valid) begin
         addr_r  <= req_addr;
         write_r <= req_write;
         wdata_r <= req_wdata;
         strb_r  <= req_strb;
         prot_r  <= req_prot;
       end
     end

     // response: captured at the completing edge (PSEL, PENABLE and PREADY all high), valid for one cycle
     always_ff @(posedge PCLK or negedge PRESETn) begin
       if (!PRESETn) begin
         rsp_valid  <= 1'b0;
         rsp_rdata  <= '0;
         rsp_slverr <= 1'b0;
       end else begin
         rsp_valid <= (state == ACCESS) && access_done;
         if (state == ACCESS && access_done) begin
           rsp_rdata  <= PRDATA;
           rsp_slverr <= slverr_in;
         end
       end
     end

     // APB outputs come from registers only, so nothing on the bus changes between SETUP and completion
     assign PSEL    = (state != IDLE);
   `ifdef BUG_APB_PENABLE_EARLY
     assign PENABLE = (state != IDLE);              // BUG: high in SETUP as well
     initial $display("BUG_ACTIVE: BUG_APB_PENABLE_EARLY");
   `else
     assign PENABLE = (state == ACCESS);            // golden: IHI 0024E 4.1, PENABLE marks ACCESS only
   `endif
     assign PWRITE  = write_r;
   `ifdef BUG_APB_ADDR_CHANGES_IN_ACCESS
     assign PADDR   = paddr_base + ((state == ACCESS) ? 32'd4 : 32'd0);   // BUG: PADDR moves in ACCESS
     initial $display("BUG_ACTIVE: BUG_APB_ADDR_CHANGES_IN_ACCESS");
   `else
     assign PADDR   = paddr_base;
   `endif
     assign PWDATA  = wdata_r;
   `ifdef BUG_APB_PSTRB_ON_READ
     assign PSTRB   = write_r ? strb_r : 4'b1111;   // BUG: strobes driven on a read
     initial $display("BUG_ACTIVE: BUG_APB_PSTRB_ON_READ");
   `else
     assign PSTRB   = write_r ? strb_r : 4'b0000;   // golden: IHI 0024E 3.2, all strobes low on a read
   `endif
     assign PPROT   = prot_r;
   endmodule
   ```
5. Lint the golden file, then lint every bug branch (a bug branch that does not compile would become a `CONFIG_ERROR` in the campaign, so catch it now). The loop is one command; type it on one line:
   ```bash
   verilator --lint-only -Wall -Wno-fatal --timescale 1ns/1ps rtl/apb_requester.sv --top-module apb_requester
   ```
   ```bash
   for m in BUG_APB_PENABLE_EARLY BUG_APB_ADDR_CHANGES_IN_ACCESS BUG_APB_IGNORE_PREADY BUG_APB_PSTRB_ON_READ BUG_APB_IGNORE_PSLVERR BUG_APB_UNALIGNED_PADDR BUG_APB_PSEL_NOT_RESET; do echo "== $m"; verilator --lint-only -Wall -Wno-fatal --timescale 1ns/1ps +define+$m rtl/apb_requester.sv --top-module apb_requester; done
   ```
   The golden lint prints nothing. A bug lint may print one `%Warning-UNUSEDSIGNAL` for the input the bug ignores (`PREADY` under `BUG_APB_IGNORE_PREADY`, `PSLVERR` under `BUG_APB_IGNORE_PSLVERR`): that is the bug's nature, not a typo. A `%Error` in any branch is a typo to fix before going on.
6. The two shape checks of step 8.1, now with the expected numbers (nothing, then `7`, `0`, `0`):
   ```bash
   grep -rn 'define BUG_' rtl/ tb/ flist/
   ```
   ```bash
   grep -c 'ifdef BUG_' rtl/apb_requester.sv rtl/axi4l_to_apb_bridge.sv rtl/ahb_to_apb_bridge.sv
   ```
7. Golden build and golden run, then one bug build and run. Seed 99 for the bug run keeps its log out of the golden `seed_1` directory (the second warning at the top of this phase):
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_smoke_test
   ```
   ```bash
   grep -c BUG_ACTIVE sim/runs/tb_axi4l_bridge/bridge_smoke_test/seed_1/sim.log
   ```
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_smoke_test SEED=99 DEFINES=+define+BUG_APB_PENABLE_EARLY
   ```
   ```bash
   grep -n 'BUG_ACTIVE\|checker alive\|a_apb_first_cycle_is_setup' sim/runs/tb_axi4l_bridge/bridge_smoke_test/seed_99/sim.log | head
   ```
   ```bash
   ls sim/build/
   ```
   The golden grep prints `0` (and exits with status 1, which is grep's way of saying "no match"). The bug log starts with `BUG_ACTIVE: BUG_APB_PENABLE_EARLY`, has both `checker alive` lines, and its first `UVM_ERROR` carries `[APB_SVA]` and `a_apb_first_cycle_is_setup`; the run ends with `UVM_ERROR :   10` or a `PH_TIMEOUT` fatal, as it did in step 3.11, because the UVM completer never sees a SETUP cycle and never answers. `ls` shows `tb_axi4l_bridge` and `tb_axi4l_bridge_BUG_APB_PENABLE_EARLY` side by side: two binaries, never confused.
8. The AHB top must still build and pass with the golden requester (it compiles the same file):
   ```bash
   make sim TOP=tb_ahb_bridge TEST=bridge_smoke_test
   ```

**Check:** the golden lint is silent and no bug lint prints a `%Error`; the grep counts read `7`, `0`, `0` and the `define` grep prints nothing; the golden smoke logs of both tops have no `BUG_ACTIVE` line and end with `=== TEST PASSED ===`; the seed-99 bug log has the banner and the expected label; `git status --short` shows only `rtl/apb_requester.sv` as modified since the refactor commit.

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add the seven BUG_APB_* macros to apb_requester (spec section 12)"
```

**Report:** the output of the bug-lint loop (all seven headings and whatever followed each), the two grep counts, the first five lines of the seed-99 bug log and its first `UVM_ERROR` line, and the `=== TEST PASSED ===` line of the golden AHB smoke run.

- [ ] 8.2 done

---

### Step 8.3: `axi4l_to_apb_bridge`: bug hooks, then the six AXI macros

**Goal:** `rtl/axi4l_to_apb_bridge.sv` carries the six `BUG_AXI_*` macros of spec 12, the golden build behaves exactly as before, and one bug build prints its banner and fails the expected checker.

**Read:** spec section 6.2 and the six `BUG_AXI_*` rows of section 12; claims note, the `axi4l_to_apb_bridge` part of the macro list; your `rtl/axi4l_to_apb_bridge.sv` from step 3.8, open beside this page.

**Do:**

1. The refactor, no bugs yet: two things move. The end of `W_RESP` becomes a hook `b_done` (the `case` arm and the flag-clearing `if` both read it), and the state register gets its own `always_ff`. Five edits, each quoting the Phase 3 line.

   Edit A. After the line
   ```systemverilog
     logic        do_write, do_read;
   ```
   add
   ```systemverilog
     logic        b_done;                     // bug hook (Phase 8): what ends W_RESP
   ```
   Edit B. After the line
   ```systemverilog
     assign req_strb  = do_write ? w_strb_r : 4'b0000;
   ```
   add
   ```systemverilog

     // the write response is taken when the Manager is ready (bug hook, Phase 8)
     assign b_done = BREADY;
   ```
   Edit C. In the next-state `always_comb`, replace the line
   ```systemverilog
         W_RESP:  if (BREADY) state_n = IDLE;
   ```
   with
   ```systemverilog
         W_RESP:  if (b_done) state_n = IDLE;
   ```
   Edit D. Replace the first five lines of the register block
   ```systemverilog
     // registers
     always_ff @(posedge ACLK or negedge ARESETn) begin
       if (!ARESETn) begin
         state     <= IDLE;
         aw_cap    <= 1'b0;
   ```
   with
   ```systemverilog
     // state register, on its own so that one bug macro can wrap it (Phase 8)
     always_ff @(posedge ACLK or negedge ARESETn) begin
       if (!ARESETn) state <= IDLE;
       else          state <= state_n;
     end

     // capture flags, payload and response registers
     always_ff @(posedge ACLK or negedge ARESETn) begin
       if (!ARESETn) begin
         aw_cap    <= 1'b0;
   ```
   and, a few lines further down in the same block, replace
   ```systemverilog
       end else begin
         state <= state_n;
         // request handshakes store the payload and set the flag
   ```
   with
   ```systemverilog
       end else begin
         // request handshakes store the payload and set the flag
   ```
   Edit E. Still in that block, replace the line
   ```systemverilog
         if (state == W_RESP && BREADY) begin
   ```
   with
   ```systemverilog
         if (state == W_RESP && b_done) begin
   ```
2. Lint and prove the refactor changed nothing:
   ```bash
   verilator --lint-only -Wall -Wno-fatal --timescale 1ns/1ps rtl/apb_requester.sv rtl/axi4l_to_apb_bridge.sv --top-module axi4l_to_apb_bridge
   ```
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_smoke_test
   ```
   ```bash
   make run TOP=tb_axi4l_bridge TEST=bridge_rand_test SEED=4 PLUSARGS="+n_items=200"
   ```
   ```bash
   make run TOP=tb_axi4l_bridge TEST=bridge_wait_test SEED=4 PLUSARGS="+n_items=200"
   ```
   ```bash
   make run TOP=tb_axi4l_bridge TEST=bridge_reg_access_test
   ```
   All four pass as before. Commit the refactor on its own:
   ```bash
   git add -A
   ```
   ```bash
   git commit -m "Refactor axi4l_to_apb_bridge: b_done hook and a separate state register, no behavior change"
   ```
3. The six blocks:

   | Macro | Wraps | Bug | Expected id and label | Exposing test (top) |
   |-------|-------|-----|-----------------------|---------------------|
   | `BUG_AXI_BVALID_DROP` | `assign b_done` | `W_RESP` lasts one cycle whatever `BREADY` is | `AXI4L_SVA`, `a_axi_bvalid_stable` | `bridge_wait_test` (AXI), items with `bready_delay > 0` |
   | `BUG_AXI_RDATA_UNSTABLE` | `assign RDATA` | `RDATA` is 0 until `RREADY` is high | `AXI4L_SVA`, `a_axi_rvalid_stable` | `bridge_wait_test` (AXI), items with `rready_delay > 0` |
   | `BUG_AXI_B_BEFORE_W` | `assign do_write` | the write starts on AW alone | `AXI4L_SVA`, `a_axi_b_after_aw_w` | `bridge_rand_test` (AXI), items with `aw_delay < w_delay` |
   | `BUG_AXI_RRESP_EXOKAY` | `assign RRESP` | `2'b01` instead of `2'b10` | `AXI4L_SVA`, `a_axi_no_exokay` | `bridge_err_test` (AXI), an errored read |
   | `BUG_AXI_VALID_IN_RESET` | the state register | no reset branch | `AXI4L_SVA`, `a_axi_valid_low_in_reset` | `bridge_reset_test` (AXI), a reset while a response is pending |
   | `BUG_AXI_STRB_ALL_ONES` | `assign req_strb` | `4'b1111` on every write | `SB_FIELD_MISMATCH`, `SB_REF_MEM_MISMATCH` | `bridge_rand_test` (AXI), a write with a zero strobe bit |

   Edit 1. Replace the line
   ```systemverilog
     assign do_write  = aw_cap && w_cap;
   ```
   with
   ```systemverilog
   `ifdef BUG_AXI_B_BEFORE_W
     assign do_write  = aw_cap;                         // BUG: the W handshake is not required
     initial $display("BUG_ACTIVE: BUG_AXI_B_BEFORE_W");
   `else
     assign do_write  = aw_cap && w_cap;
   `endif
   ```
   With AW accepted and W still pending, the bridge launches the write with stale `w_data_r`, leaves `IDLE`, and `WREADY` drops to 0: the Manager's W thread can never finish, the B response rises with the checker's `w_done` still 0, and `a_axi_b_after_aw_w` fires at every `W_RESP` edge until the quit count stops the run. When AW and W arrive in the same cycle the two flags are set together and the missing term never matters, which is why `bridge_smoke_test` (all delays zero) is blind and the random delays of `bridge_rand_test` are needed.

   Edit 2. Replace the line
   ```systemverilog
     assign req_strb  = do_write ? w_strb_r : 4'b0000;
   ```
   with
   ```systemverilog
   `ifdef BUG_AXI_STRB_ALL_ONES
     assign req_strb  = do_write ? 4'b1111 : 4'b0000;   // BUG: WSTRB not forwarded
     initial $display("BUG_ACTIVE: BUG_AXI_STRB_ALL_ONES");
   `else
     assign req_strb  = do_write ? w_strb_r : 4'b0000;
   `endif
   ```
   `4'b1111` is a legal, stable strobe, so every assertion is blind. The scoreboard pairs the APB transfer (strobes `1111`) with the upstream transaction (the real `WSTRB`) and reports `SB_FIELD_MISMATCH` on the first write with a zero strobe bit; on the later read-back the completer's memory holds bytes the reference memory never wrote, `SB_REF_MEM_MISMATCH` (after the one-line scoreboard change of step 8.5).

   Edit 3. Replace the line
   ```systemverilog
     assign b_done = BREADY;
   ```
   with
   ```systemverilog
   `ifdef BUG_AXI_BVALID_DROP
     assign b_done = 1'b1;                              // BUG: W_RESP lasts one cycle, BREADY ignored
     initial $display("BUG_ACTIVE: BUG_AXI_BVALID_DROP");
   `else
     assign b_done = BREADY;
   `endif
   ```
   You typed this mistake by hand in step 3.11. With `bready_delay = 0` the Manager's `BREADY` is already high when `BVALID` rises and the handshake completes in that one cycle, so the smoke test, the back-to-back test and the register tests are blind; the first item with `bready_delay > 0` sees `BVALID` vanish and `a_axi_bvalid_stable` fires.

   Edit 4. Replace the four lines of the state register
   ```systemverilog
     always_ff @(posedge ACLK or negedge ARESETn) begin
       if (!ARESETn) state <= IDLE;
       else          state <= state_n;
     end
   ```
   with
   ```systemverilog
   `ifdef BUG_AXI_VALID_IN_RESET
     always_ff @(posedge ACLK) state <= state_n;        // BUG: W_RESP and R_DATA survive a reset
     initial $display("BUG_ACTIVE: BUG_AXI_VALID_IN_RESET");
   `else
     always_ff @(posedge ACLK or negedge ARESETn) begin
       if (!ARESETn) state <= IDLE;
       else          state <= state_n;
     end
   `endif
   ```
   A reset that lands in `W_RESP` or `R_DATA` leaves `BVALID` or `RVALID` high through the reset, and `a_axi_valid_low_in_reset` (no `disable iff`) fires on the first reset edge. A reset that lands in `WRITE` or `READ` instead leaves the bridge waiting for a `rsp_valid` that never comes (the requester did reset), the traffic after reset hangs on a low `AWREADY`, and the run ends with the phase timeout: `CAUGHT_BY_OTHER`, not what the row is for. Step 8.6 picks the seed.

   Edit 5. Replace the line
   ```systemverilog
     assign RDATA  = rdata_r;
   ```
   with
   ```systemverilog
   `ifdef BUG_AXI_RDATA_UNSTABLE
     assign RDATA  = RREADY ? rdata_r : 32'h0000_0000;  // BUG: data shown only once RREADY is high
     initial $display("BUG_ACTIVE: BUG_AXI_RDATA_UNSTABLE");
   `else
     assign RDATA  = rdata_r;
   `endif
   ```
   The Manager samples `RDATA` at the handshake edge, where `RREADY` is high and the value is right, so the scoreboard is blind; with `rready_delay > 0` the value jumps from 0 to `rdata_r` while `RVALID` is high, and `a_axi_rvalid_stable` fires at the edge after the jump, as long as the data is not itself 0 (the first read of a register or a hole settles that).

   Edit 6. Replace the line
   ```systemverilog
     assign RRESP  = slverr_r ? 2'b10 : 2'b00;
   ```
   with
   ```systemverilog
   `ifdef BUG_AXI_RRESP_EXOKAY
     assign RRESP  = slverr_r ? 2'b01 : 2'b00;     // BUG: EXOKAY where SLVERR belongs
     initial $display("BUG_ACTIVE: BUG_AXI_RRESP_EXOKAY");
   `else
     assign RRESP  = slverr_r ? 2'b10 : 2'b00;
   `endif
   ```
   `axi4l_to_bus_txn` maps every non-OKAY response to `resp_err = 1`, so the scoreboard sees a consistent error and stays silent; `a_axi_no_exokay` is the one checker that knows EXOKAY does not exist on AXI4-Lite (IHI 0022H.c B1.1.1). Spec 12 therefore expects `AXI4L_SVA` alone for this row.
4. After the six edits the module, from the `typedef` to `endmodule`, reads exactly like this (the header comment and the port list are unchanged from step 3.8):
   ```systemverilog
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
     logic        b_done;                     // bug hook (Phase 8): what ends W_RESP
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
   `ifdef BUG_AXI_B_BEFORE_W
     assign do_write  = aw_cap;                         // BUG: the W handshake is not required
     initial $display("BUG_ACTIVE: BUG_AXI_B_BEFORE_W");
   `else
     assign do_write  = aw_cap && w_cap;
   `endif
     assign do_read   = ar_cap && !do_write;
     assign req_valid = (state == IDLE) && (do_write || do_read);
     assign req_write = do_write;
     assign req_addr  = do_write ? aw_addr_r : ar_addr_r;
     assign req_prot  = do_write ? aw_prot_r : ar_prot_r;
     assign req_wdata = w_data_r;
   `ifdef BUG_AXI_STRB_ALL_ONES
     assign req_strb  = do_write ? 4'b1111 : 4'b0000;   // BUG: WSTRB not forwarded
     initial $display("BUG_ACTIVE: BUG_AXI_STRB_ALL_ONES");
   `else
     assign req_strb  = do_write ? w_strb_r : 4'b0000;
   `endif

     // the write response is taken when the Manager is ready (bug hook, Phase 8)
   `ifdef BUG_AXI_BVALID_DROP
     assign b_done = 1'b1;                              // BUG: W_RESP lasts one cycle, BREADY ignored
     initial $display("BUG_ACTIVE: BUG_AXI_BVALID_DROP");
   `else
     assign b_done = BREADY;
   `endif

     // next state
     always_comb begin
       state_n = state;
       case (state)
         IDLE:    if (req_valid && req_ready) state_n = do_write ? WRITE : READ;
         WRITE:   if (rsp_valid) state_n = W_RESP;
         READ:    if (rsp_valid) state_n = R_DATA;
         W_RESP:  if (b_done) state_n = IDLE;
         R_DATA:  if (RREADY) state_n = IDLE;
         default: state_n = IDLE;
       endcase
     end

     // state register, on its own so that one bug macro can wrap it (Phase 8)
   `ifdef BUG_AXI_VALID_IN_RESET
     always_ff @(posedge ACLK) state <= state_n;        // BUG: W_RESP and R_DATA survive a reset
     initial $display("BUG_ACTIVE: BUG_AXI_VALID_IN_RESET");
   `else
     always_ff @(posedge ACLK or negedge ARESETn) begin
       if (!ARESETn) state <= IDLE;
       else          state <= state_n;
     end
   `endif

     // capture flags, payload and response registers
     always_ff @(posedge ACLK or negedge ARESETn) begin
       if (!ARESETn) begin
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
         if (state == W_RESP && b_done) begin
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
   `ifdef BUG_AXI_RDATA_UNSTABLE
     assign RDATA  = RREADY ? rdata_r : 32'h0000_0000;  // BUG: data shown only once RREADY is high
     initial $display("BUG_ACTIVE: BUG_AXI_RDATA_UNSTABLE");
   `else
     assign RDATA  = rdata_r;
   `endif
   `ifdef BUG_AXI_RRESP_EXOKAY
     assign RRESP  = slverr_r ? 2'b01 : 2'b00;     // BUG: EXOKAY where SLVERR belongs
     initial $display("BUG_ACTIVE: BUG_AXI_RRESP_EXOKAY");
   `else
     assign RRESP  = slverr_r ? 2'b10 : 2'b00;
   `endif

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
5. Lint the golden file, then every bug branch (one line):
   ```bash
   verilator --lint-only -Wall -Wno-fatal --timescale 1ns/1ps rtl/apb_requester.sv rtl/axi4l_to_apb_bridge.sv --top-module axi4l_to_apb_bridge
   ```
   ```bash
   for m in BUG_AXI_BVALID_DROP BUG_AXI_RDATA_UNSTABLE BUG_AXI_B_BEFORE_W BUG_AXI_RRESP_EXOKAY BUG_AXI_VALID_IN_RESET BUG_AXI_STRB_ALL_ONES; do echo "== $m"; verilator --lint-only -Wall -Wno-fatal --timescale 1ns/1ps +define+$m rtl/apb_requester.sv rtl/axi4l_to_apb_bridge.sv --top-module axi4l_to_apb_bridge; done
   ```
   Expected: the golden lint is silent; `BUG_AXI_BVALID_DROP` may warn that `BREADY` is unused and `BUG_AXI_STRB_ALL_ONES` that `w_strb_r` is unused. No `%Error` line anywhere (with `-Wno-fatal` the predicted warnings do not end the lint).
6. Shape checks (nothing, then `7`, `6`, `0`):
   ```bash
   grep -rn 'define BUG_' rtl/ tb/ flist/
   ```
   ```bash
   grep -c 'ifdef BUG_' rtl/apb_requester.sv rtl/axi4l_to_apb_bridge.sv rtl/ahb_to_apb_bridge.sv
   ```
7. Golden run, then one bug build and run with a scoreboard-caught bug, so that you see the other kind of catch:
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_rand_test PLUSARGS="+n_items=200"
   ```
   ```bash
   grep -c BUG_ACTIVE sim/runs/tb_axi4l_bridge/bridge_rand_test/seed_1/sim.log
   ```
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_rand_test SEED=99 DEFINES=+define+BUG_AXI_STRB_ALL_ONES PLUSARGS="+n_items=200"
   ```
   ```bash
   grep -n 'BUG_ACTIVE\|SB_FIELD_MISMATCH' sim/runs/tb_axi4l_bridge/bridge_rand_test/seed_99/sim.log | head -5
   ```
   The golden grep prints `0`; the bug log opens with `BUG_ACTIVE: BUG_AXI_STRB_ALL_ONES` and its first `UVM_ERROR` reads `[SB_FIELD_MISMATCH] strb: upstream <four bits with a zero>, APB 1111`. No `AXI4L_SVA` or `APB_SVA` line appears: a legal bus carrying the wrong strobes is invisible to every assertion.

**Check:** the golden lint is silent and no bug lint prints a `%Error`; the grep counts read `7`, `6`, `0`; the golden random run passes with `mismatches=0`; the seed-99 log has the banner and `SB_FIELD_MISMATCH`; `git status --short` shows only `rtl/axi4l_to_apb_bridge.sv` modified since the refactor commit.

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add the six BUG_AXI_* macros to axi4l_to_apb_bridge (spec section 12)"
```

**Report:** the output of the bug-lint loop, the two grep counts, the first five lines of the seed-99 bug log and its first `UVM_ERROR` line.

- [ ] 8.3 done

---

### Step 8.4: `ahb_to_apb_bridge`: bug hooks, then the six AHB macros

**Goal:** `rtl/ahb_to_apb_bridge.sv` carries the six `BUG_AHB_*` macros of spec 12, the golden build behaves exactly as before, and one bug build prints its banner and fails the expected checker.

**Read:** spec section 6.3 and the six `BUG_AHB_*` rows of section 12; claims note, the `ahb_to_apb_bridge` part of the macro list and the section on what `a_ahb_pipelining_lockstep` must count; your `rtl/ahb_to_apb_bridge.sv` from step 5.7, open beside this page.

**Do:**

1. The refactor, no bugs yet. Three hooks appear (`trans_ok`, `wait_done`, `err_first`), `accept` reads `trans_ok`, and the capture decision moves out of the `case` arm to a line after the `case`. That last move is the one to understand: in the golden RTL `accept` already contains `free`, so `if (accept) state_n = REQ;` after the `case` can only act in `IDLE`, `DONE` and `ERR2`, exactly what the old arm did. It is written this way so that a bug which drops the `free` term (`BUG_AHB_NO_HREADY_QUAL`) really does re-capture during a data phase, which is what the spec's "capture ignores `HREADY`" means in a system where the Subordinate's own stall is the only reason `HREADY` is ever low. Five edits, each quoting the Phase 5 line.

   Edit A. Replace the three lines
   ```systemverilog
     logic free, accept;
     assign free   = (state == IDLE) || (state == DONE) || (state == ERR2);
     assign accept = free && HSEL && HREADY && HTRANS[1];
   ```
   with
   ```systemverilog
     logic   free, accept, trans_ok, wait_done;      // trans_ok, accept, wait_done: bug hooks (Phase 8)
     state_t err_first;                              // bug hook: the state an error enters first
     assign free      = (state == IDLE) || (state == DONE) || (state == ERR2);
     assign trans_ok  = HTRANS[1];                   // NONSEQ or SEQ: a real transfer
     assign accept    = free && HSEL && HREADY && trans_ok;
     assign wait_done = rsp_valid;                   // the APB transfer completed in the previous cycle
     assign err_first = ERR1;                        // IHI 0033C 5.1.3: HRESP high with HREADYOUT low first
   ```
   `err_first` is a variable of the enum type driven by a continuous assignment, which SystemVerilog allows when nothing else drives it. If the lint of item 2 rejects that line (verify when you run it), write `always_comb err_first = ERR1;` instead, here and later in both branches of its bug block; the meaning is the same.

   Edit B. In the next-state `always_comb`, replace the line
   ```systemverilog
         IDLE, DONE, ERR2: state_n = accept ? REQ : IDLE;
   ```
   with
   ```systemverilog
         IDLE, DONE, ERR2: state_n = IDLE;           // a capture (the line after the case) overrides this
   ```
   Edit C. Replace the line
   ```systemverilog
         WAIT:    if (rsp_valid) state_n = rsp_slverr ? ERR1 : DONE;
   ```
   with
   ```systemverilog
         WAIT:    if (wait_done) state_n = rsp_slverr ? err_first : DONE;
   ```
   Edit D. Replace the three lines that close the same `always_comb` (the `strb_of` function also has an `endcase`; this is the one after `default`)
   ```systemverilog
         default: state_n = IDLE;
       endcase
     end
   ```
   with
   ```systemverilog
         default: state_n = IDLE;
       endcase
       if (accept) state_n = REQ;                    // golden accept requires free, so this acts in IDLE, DONE, ERR2 only
     end
   ```
   Edit E. In the register block, replace the line
   ```systemverilog
         if (state == WAIT && rsp_valid) rdata_r <= rsp_rdata;   // PRDATA passed through, even on an error
   ```
   with
   ```systemverilog
         if (state == WAIT && wait_done) rdata_r <= rsp_rdata;   // PRDATA passed through, even on an error
   ```
2. Lint and prove the refactor changed nothing:
   ```bash
   verilator --lint-only -Wall -Wno-fatal --timescale 1ns/1ps rtl/apb_requester.sv rtl/ahb_to_apb_bridge.sv --top-module ahb_to_apb_bridge
   ```
   ```bash
   make sim TOP=tb_ahb_bridge TEST=bridge_smoke_test
   ```
   ```bash
   make run TOP=tb_ahb_bridge TEST=bridge_rand_test SEED=4 PLUSARGS="+n_items=200"
   ```
   ```bash
   make run TOP=tb_ahb_bridge TEST=bridge_err_test SEED=4 PLUSARGS="+n_items=200"
   ```
   ```bash
   make run TOP=tb_ahb_bridge TEST=ahb_pipeline_test SEED=4 PLUSARGS="+n_items=300"
   ```
   ```bash
   make run TOP=tb_ahb_bridge TEST=bridge_reg_access_test
   ```
   The lint prints the same three `UNUSEDSIGNAL` warnings as in step 5.7 (`HTRANS[0]`, `HBURST`, `prot_r`) and nothing else; the five runs pass as before. Commit the refactor on its own:
   ```bash
   git add -A
   ```
   ```bash
   git commit -m "Refactor ahb_to_apb_bridge: trans_ok, wait_done and err_first hooks, capture after the case, no behavior change"
   ```
3. The six blocks:

   | Macro | Wraps | Bug | Expected id and label | Exposing test (top) |
   |-------|-------|-----|-----------------------|---------------------|
   | `BUG_AHB_ERROR_ONE_CYCLE` | `assign err_first` | `ERR1` skipped | `AHB_SVA`, `a_ahb_error_first_cycle_ready_low` | `bridge_err_test` (AHB), an errored transfer |
   | `BUG_AHB_NO_HREADY_QUAL` | `assign accept` | capture needs neither `HREADY` nor a free bridge | `AHB_SVA`, `a_ahb_pipelining_lockstep` (then `SB_EXTRA_APB`) | `ahb_pipeline_test` (AHB), `pipelined = 1` |
   | `BUG_AHB_IDLE_STALL` | `assign trans_ok` | IDLE and BUSY captured like NONSEQ | `AHB_SVA`, `a_ahb_idle_busy_zero_wait` (then `SB_EXTRA_APB`) | `bridge_rand_test` (AHB), an IDLE with `HSEL` high |
   | `BUG_AHB_EARLY_READYOUT` | `assign wait_done` | `WAIT` ends in the APB completing cycle, one cycle before `rsp_valid` | `SB_RDATA_MISMATCH` | `bridge_smoke_test` (AHB), the read-back |
   | `BUG_AHB_PSTRB_IGNORES_HADDR` | `assign req_strb` | `4'b1111` on every write | `SB_FIELD_MISMATCH` | `ahb_pipeline_test` (AHB), a byte or halfword write |
   | `BUG_AHB_READYOUT_LOW_IN_RESET` | `assign HREADYOUT` | low while in reset | `AHB_SVA`, `a_ahb_readyout_high_in_reset` | `bridge_smoke_test` (AHB), the reset itself |

   Edit 1. Replace the line
   ```systemverilog
     assign trans_ok  = HTRANS[1];                   // NONSEQ or SEQ: a real transfer
   ```
   with
   ```systemverilog
   `ifdef BUG_AHB_IDLE_STALL
     assign trans_ok  = 1'b1;                        // BUG: IDLE and BUSY captured like NONSEQ
     initial $display("BUG_ACTIVE: BUG_AHB_IDLE_STALL");
   `else
     assign trans_ok  = HTRANS[1];                   // NONSEQ or SEQ: a real transfer
   `endif
   ```
   The non-pipelined driver drives `HTRANS = IDLE` in every data phase and in its idle cycles while `HADDR` keeps the last address, so `HSEL` stays high (the top decodes it from `HADDR`). At the first `DONE` cycle the bridge captures that IDLE as a transfer, starts an APB transfer nobody asked for and holds `HREADYOUT` low in the IDLE's data phase: `a_ahb_idle_busy_zero_wait` fires one edge later, the lockstep rule follows (an APB completion with no accepted phase), and the phantom APB item has no upstream partner for the scoreboard. `ahb_pipeline_test` is blind: with zero idle cycles `HTRANS` is `NONSEQ` almost all the time.

   Edit 2. Replace the line
   ```systemverilog
     assign accept    = free && HSEL && HREADY && trans_ok;
   ```
   with
   ```systemverilog
   `ifdef BUG_AHB_NO_HREADY_QUAL
     assign accept    = HSEL && trans_ok;            // BUG: neither HREADY nor the bridge's own state qualifies the capture
     initial $display("BUG_ACTIVE: BUG_AHB_NO_HREADY_QUAL");
   `else
     assign accept    = free && HSEL && HREADY && trans_ok;
   `endif
   ```
   In this bench `HREADY` is `HREADYOUT` fed back, which is `free`, so dropping `HREADY` alone would change nothing; the bug drops both terms, which is what a designer who "samples the address whenever it is selected" writes. A pipelined Manager holds the next address phase while the bridge stalls; the bug re-captures it at every edge and forces the state back to `REQ`, so the current data phase never completes while `apb_requester` is handed the next request as soon as it is idle. APB completions then run ahead of accepted address phases and `a_ahb_pipelining_lockstep` reports an APB count one above the accepted count (`accepted=1 APB completed=2`; the numbers may differ by run) a few cycles later, well before `a_ahb_bounded_wait` would. The non-pipelined driver presents nothing during a stall, so every other test is blind.

   Edit 3. Replace the line
   ```systemverilog
     assign wait_done = rsp_valid;                   // the APB transfer completed in the previous cycle
   ```
   with
   ```systemverilog
   `ifdef BUG_AHB_EARLY_READYOUT
     assign wait_done = PSEL && PENABLE && PREADY;   // BUG: one cycle before rsp_valid
     initial $display("BUG_ACTIVE: BUG_AHB_EARLY_READYOUT");
   `else
     assign wait_done = rsp_valid;                   // the APB transfer completed in the previous cycle
   `endif
   ```
   `PSEL`, `PENABLE` and `PREADY` are ports of this module (outputs of the requester instance and an input), so the bridge may read them. With the bug, `WAIT` ends at the APB completing edge, `rdata_r` loads the previous transfer's `rsp_rdata`, and `HREADYOUT` rises one cycle early with stale `HRDATA`: the Manager reads the value of the transfer before. No handshake is broken, so only the scoreboard sees it, as `SB_RDATA_MISMATCH` (upstream `rdata` against the APB monitor's `PRDATA`). A read of a never-written word returns the same zero the stale register holds, which is why the smoke test's read-back of `CAFE_F00D` is the exposing stimulus.

   Edit 4. Replace the line
   ```systemverilog
     assign err_first = ERR1;                        // IHI 0033C 5.1.3: HRESP high with HREADYOUT low first
   ```
   with
   ```systemverilog
   `ifdef BUG_AHB_ERROR_ONE_CYCLE
     assign err_first = ERR2;                        // BUG: ERR1 skipped, HRESP rises with HREADYOUT high
     initial $display("BUG_ACTIVE: BUG_AHB_ERROR_ONE_CYCLE");
   `else
     assign err_first = ERR1;                        // IHI 0033C 5.1.3: HRESP high with HREADYOUT low first
   `endif
   ```
   You typed this mistake by hand in step 5.9. The driver and the monitor still sample `HRESP = 1` at the single completing edge and the scoreboard is content; only `a_ahb_error_first_cycle_ready_low` knows an ERROR takes two cycles.

   Edit 5. Replace the line
   ```systemverilog
     assign req_strb  = strb_of(write_r, size_r, addr_r[1:0]);
   ```
   with
   ```systemverilog
   `ifdef BUG_AHB_PSTRB_IGNORES_HADDR
     assign req_strb  = write_r ? 4'b1111 : 4'b0000;        // BUG: HSIZE and HADDR[1:0] ignored
     initial $display("BUG_ACTIVE: BUG_AHB_PSTRB_IGNORES_HADDR");
   `else
     assign req_strb  = strb_of(write_r, size_r, addr_r[1:0]);
   `endif
   ```
   `ahb_to_bus_txn` computes the lanes from `size` and `addr[1:0]` with the same table the bridge should use; the APB monitor sees `1111`; `SB_FIELD_MISMATCH` names the `strb` field at the first byte or halfword write. Every assertion and every word-only test (the register tests, the smoke test's word write) is blind.

   Edit 6. Replace the line
   ```systemverilog
     assign HREADYOUT = free;                        // IDLE, DONE, ERR2: the transfer in the data phase completes
   ```
   with
   ```systemverilog
   `ifdef BUG_AHB_READYOUT_LOW_IN_RESET
     assign HREADYOUT = free && HRESETn;             // BUG: low while in reset
     initial $display("BUG_ACTIVE: BUG_AHB_READYOUT_LOW_IN_RESET");
   `else
     assign HREADYOUT = free;                        // IDLE, DONE, ERR2: the transfer in the data phase completes
   `endif
   ```
   You typed this one in step 5.9 too. `a_ahb_readyout_high_in_reset` has no `disable iff` and fires at every reset edge from time zero, before any traffic; everything after reset is correct, so the test's own checks look normal and only the error count turns the banner.
4. After the six edits the module, from the `typedef` to `endmodule`, reads exactly like this (the header comment and the port list are unchanged from step 5.7):
   ```systemverilog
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
     logic   free, accept, trans_ok, wait_done;      // trans_ok, accept, wait_done: bug hooks (Phase 8)
     state_t err_first;                              // bug hook: the state an error enters first
     assign free      = (state == IDLE) || (state == DONE) || (state == ERR2);
   `ifdef BUG_AHB_IDLE_STALL
     assign trans_ok  = 1'b1;                        // BUG: IDLE and BUSY captured like NONSEQ
     initial $display("BUG_ACTIVE: BUG_AHB_IDLE_STALL");
   `else
     assign trans_ok  = HTRANS[1];                   // NONSEQ or SEQ: a real transfer
   `endif
   `ifdef BUG_AHB_NO_HREADY_QUAL
     assign accept    = HSEL && trans_ok;            // BUG: neither HREADY nor the bridge's own state qualifies the capture
     initial $display("BUG_ACTIVE: BUG_AHB_NO_HREADY_QUAL");
   `else
     assign accept    = free && HSEL && HREADY && trans_ok;
   `endif
   `ifdef BUG_AHB_EARLY_READYOUT
     assign wait_done = PSEL && PENABLE && PREADY;   // BUG: one cycle before rsp_valid
     initial $display("BUG_ACTIVE: BUG_AHB_EARLY_READYOUT");
   `else
     assign wait_done = rsp_valid;                   // the APB transfer completed in the previous cycle
   `endif
   `ifdef BUG_AHB_ERROR_ONE_CYCLE
     assign err_first = ERR2;                        // BUG: ERR1 skipped, HRESP rises with HREADYOUT high
     initial $display("BUG_ACTIVE: BUG_AHB_ERROR_ONE_CYCLE");
   `else
     assign err_first = ERR1;                        // IHI 0033C 5.1.3: HRESP high with HREADYOUT low first
   `endif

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
         IDLE, DONE, ERR2: state_n = IDLE;           // a capture (the line after the case) overrides this
         REQ:     if (req_ready) state_n = WAIT;     // the requester is idle here, so this is one cycle
         WAIT:    if (wait_done) state_n = rsp_slverr ? err_first : DONE;
         ERR1:    state_n = ERR2;
         default: state_n = IDLE;
       endcase
       if (accept) state_n = REQ;                    // golden accept requires free, so this acts in IDLE, DONE, ERR2 only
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
         if (state == WAIT && wait_done) rdata_r <= rsp_rdata;   // PRDATA passed through, even on an error
       end
     end

     // 2. the request to the APB requester: offered in REQ, the first data-phase cycle, when HWDATA is valid.
     //    HWDATA is passed straight through: the Manager must hold it while HREADYOUT is low, and the
     //    requester copies every req_* field into its own registers at the handshake edge.
     assign req_valid = (state == REQ);
     assign req_write = write_r;
     assign req_addr  = addr_r;
     assign req_wdata = HWDATA;
   `ifdef BUG_AHB_PSTRB_IGNORES_HADDR
     assign req_strb  = write_r ? 4'b1111 : 4'b0000;        // BUG: HSIZE and HADDR[1:0] ignored
     initial $display("BUG_ACTIVE: BUG_AHB_PSTRB_IGNORES_HADDR");
   `else
     assign req_strb  = strb_of(write_r, size_r, addr_r[1:0]);
   `endif
     assign req_prot  = 3'b000;                      // fixed; mapping HPROT to PPROT is a documented stretch

     // 3. AHB outputs, from the state register only
   `ifdef BUG_AHB_READYOUT_LOW_IN_RESET
     assign HREADYOUT = free && HRESETn;             // BUG: low while in reset
     initial $display("BUG_ACTIVE: BUG_AHB_READYOUT_LOW_IN_RESET");
   `else
     assign HREADYOUT = free;                        // IDLE, DONE, ERR2: the transfer in the data phase completes
   `endif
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
5. Lint the golden file, then every bug branch (one line):
   ```bash
   verilator --lint-only -Wall -Wno-fatal --timescale 1ns/1ps rtl/apb_requester.sv rtl/ahb_to_apb_bridge.sv --top-module ahb_to_apb_bridge
   ```
   ```bash
   for m in BUG_AHB_ERROR_ONE_CYCLE BUG_AHB_NO_HREADY_QUAL BUG_AHB_IDLE_STALL BUG_AHB_EARLY_READYOUT BUG_AHB_PSTRB_IGNORES_HADDR BUG_AHB_READYOUT_LOW_IN_RESET; do echo "== $m"; verilator --lint-only -Wall -Wno-fatal --timescale 1ns/1ps +define+$m rtl/apb_requester.sv rtl/ahb_to_apb_bridge.sv --top-module ahb_to_apb_bridge; done
   ```
   Expected: the golden lint prints the same three warnings as before; a bug lint may add `UNUSEDSIGNAL` for what the bug ignores (`HREADY` under `BUG_AHB_NO_HREADY_QUAL`, the whole `HTRANS` under `BUG_AHB_IDLE_STALL`, `rsp_valid` under `BUG_AHB_EARLY_READYOUT`, `size_r` and the function under `BUG_AHB_PSTRB_IGNORES_HADDR`). No `%Error` line anywhere (with `-Wno-fatal` the predicted warnings do not end the lint).
6. Shape checks (nothing, then `7`, `6`, `6`):
   ```bash
   grep -rn 'define BUG_' rtl/ tb/ flist/
   ```
   ```bash
   grep -c 'ifdef BUG_' rtl/apb_requester.sv rtl/axi4l_to_apb_bridge.sv rtl/ahb_to_apb_bridge.sv
   ```
7. Golden run, then one bug build and run; this one fails before any traffic:
   ```bash
   make sim TOP=tb_ahb_bridge TEST=bridge_smoke_test
   ```
   ```bash
   grep -c BUG_ACTIVE sim/runs/tb_ahb_bridge/bridge_smoke_test/seed_1/sim.log
   ```
   ```bash
   make sim TOP=tb_ahb_bridge TEST=bridge_smoke_test SEED=99 DEFINES=+define+BUG_AHB_READYOUT_LOW_IN_RESET
   ```
   ```bash
   grep -n 'BUG_ACTIVE\|a_ahb_readyout_high_in_reset\|=== TEST' sim/runs/tb_ahb_bridge/bridge_smoke_test/seed_99/sim.log | head -10
   ```
   The golden grep prints `0`; the bug log opens with the banner, shows five or six `[AHB_SVA] ... a_ahb_readyout_high_in_reset: HREADYOUT=0 during reset` lines at the reset edges, then the normal `SMOKE` and `SB_SUMMARY` lines, and ends with `=== TEST FAILED ===`.
8. The AXI top still builds and passes (it does not compile this file, but it shares the requester and this is the last RTL edit of the phase):
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_smoke_test
   ```

**Check:** the golden lint shows only the three known warnings and no bug lint prints a `%Error`; the grep counts read `7`, `6`, `6` and the `define` grep prints nothing; both golden smoke runs pass without a banner line; the seed-99 log has the banner and the expected label; `git status --short` shows only `rtl/ahb_to_apb_bridge.sv` modified since the refactor commit.

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add the six BUG_AHB_* macros to ahb_to_apb_bridge (spec section 12)"
```

**Report:** the output of the bug-lint loop, the two grep counts, the first eight lines of the seed-99 bug log and its banner line.

- [ ] 8.4 done

---

### Step 8.5: `scripts/bugs.json`, three runner edits, `docs/bug_injection.md`, one scoreboard line

**Goal:** the campaign's input file with the nineteen entries of spec 12; the runner carrying per-bug plusargs and checking the banner; the method document with the expected-checker table and the empty trust table; and the one testbench line that must change so that `SB_REF_MEM_MISMATCH` means what spec 12 expects.

**Read:** spec sections 8.6 (item 2, the reference memory) and 12; Python note, the sections on `scripts/bugs.json` and on bug mode; claims note, the sections on classifying bug runs and on the trust matrix.

**Do:**

1. Create `scripts/bugs.json`. The fields are the six of the brief (`macro`, `module`, `description`, `expect_ids`, `test`, `seed`) plus `top`, because `bridge_smoke_test` exists on two tops and the runner must know which build to compile, and `plusargs`, the run-time knobs this bug needs on top of the testlist entry's own (empty for most bugs; a knob that is already a default of the test class is still written here, so that the file says what activates each bug). Every seed starts at 1; step 8.6 changes a seed only where the catch depends on where a random reset lands, and says why in the commit message. JSON has no comments and no trailing commas; a stray comma produces `JSONDecodeError` with a line and column:
   ```json
   {
     "_comment": "Injected bugs of docs/architecture.md section 12. macro = the +define the RTL wraps with ifdef; module = where it lives; top and test = the build and the UVM test that exposes it; seed = a fixed seed so the result is reproducible; plusargs = run-time knobs placed before the testlist entry's own plusargs, so a bug may override a testlist knob (the first occurrence of a knob wins); expect_ids = message ids, one of which must appear in a failing run (a trailing * matches any id with that prefix); description = the effect, for the matrix.",
     "bugs": [
       {"macro": "BUG_APB_PENABLE_EARLY", "module": "apb_requester", "top": "tb_axi4l_bridge",
        "test": "bridge_smoke_test", "seed": 1, "plusargs": [],
        "expect_ids": ["APB_SVA"], "description": "PENABLE = 1 already in SETUP"},
       {"macro": "BUG_APB_ADDR_CHANGES_IN_ACCESS", "module": "apb_requester", "top": "tb_axi4l_bridge",
        "test": "bridge_smoke_test", "seed": 1, "plusargs": [],
        "expect_ids": ["APB_SVA"], "description": "PADDR incremented by 4 during ACCESS"},
       {"macro": "BUG_APB_IGNORE_PREADY", "module": "apb_requester", "top": "tb_axi4l_bridge",
        "test": "bridge_wait_test", "seed": 1, "plusargs": ["+max_wait=8"],
        "expect_ids": ["APB_SVA"], "description": "leaves ACCESS after one cycle regardless of PREADY"},
       {"macro": "BUG_APB_PSTRB_ON_READ", "module": "apb_requester", "top": "tb_axi4l_bridge",
        "test": "bridge_smoke_test", "seed": 1, "plusargs": [],
        "expect_ids": ["APB_SVA"], "description": "PSTRB = 4'b1111 on reads"},
       {"macro": "BUG_APB_IGNORE_PSLVERR", "module": "apb_requester", "top": "tb_axi4l_bridge",
        "test": "bridge_err_test", "seed": 1, "plusargs": ["+slverr_pct=20"],
        "expect_ids": ["SB_RESP_MISMATCH"], "description": "rsp_slverr always 0"},
       {"macro": "BUG_APB_UNALIGNED_PADDR", "module": "apb_requester", "top": "tb_ahb_bridge",
        "test": "ahb_pipeline_test", "seed": 1, "plusargs": ["+pipelined=1"],
        "expect_ids": ["APB_SVA"], "description": "PADDR[1:0] passed through"},
       {"macro": "BUG_APB_PSEL_NOT_RESET", "module": "apb_requester", "top": "tb_axi4l_bridge",
        "test": "bridge_reset_test", "seed": 1, "plusargs": ["+max_wait=8"],
        "expect_ids": ["APB_SVA", "SB_*"], "description": "state register not reset"},

       {"macro": "BUG_AXI_BVALID_DROP", "module": "axi4l_to_apb_bridge", "top": "tb_axi4l_bridge",
        "test": "bridge_wait_test", "seed": 1, "plusargs": [],
        "expect_ids": ["AXI4L_SVA"], "description": "BVALID dropped after one cycle without BREADY"},
       {"macro": "BUG_AXI_RDATA_UNSTABLE", "module": "axi4l_to_apb_bridge", "top": "tb_axi4l_bridge",
        "test": "bridge_wait_test", "seed": 1, "plusargs": [],
        "expect_ids": ["AXI4L_SVA"], "description": "RDATA changes while RVALID && !RREADY"},
       {"macro": "BUG_AXI_B_BEFORE_W", "module": "axi4l_to_apb_bridge", "top": "tb_axi4l_bridge",
        "test": "bridge_rand_test", "seed": 1, "plusargs": [],
        "expect_ids": ["AXI4L_SVA"], "description": "write starts when AW alone is captured"},
       {"macro": "BUG_AXI_RRESP_EXOKAY", "module": "axi4l_to_apb_bridge", "top": "tb_axi4l_bridge",
        "test": "bridge_err_test", "seed": 1, "plusargs": ["+slverr_pct=20"],
        "expect_ids": ["AXI4L_SVA"], "description": "RRESP = 2'b01 on error"},
       {"macro": "BUG_AXI_VALID_IN_RESET", "module": "axi4l_to_apb_bridge", "top": "tb_axi4l_bridge",
        "test": "bridge_reset_test", "seed": 1, "plusargs": [],
        "expect_ids": ["AXI4L_SVA"], "description": "BVALID/RVALID not cleared by reset"},
       {"macro": "BUG_AXI_STRB_ALL_ONES", "module": "axi4l_to_apb_bridge", "top": "tb_axi4l_bridge",
        "test": "bridge_rand_test", "seed": 1, "plusargs": [],
        "expect_ids": ["SB_FIELD_MISMATCH", "SB_REF_MEM_MISMATCH"], "description": "req_strb = 4'b1111"},

       {"macro": "BUG_AHB_ERROR_ONE_CYCLE", "module": "ahb_to_apb_bridge", "top": "tb_ahb_bridge",
        "test": "bridge_err_test", "seed": 1, "plusargs": ["+slverr_pct=20"],
        "expect_ids": ["AHB_SVA"], "description": "ERR1 skipped"},
       {"macro": "BUG_AHB_NO_HREADY_QUAL", "module": "ahb_to_apb_bridge", "top": "tb_ahb_bridge",
        "test": "ahb_pipeline_test", "seed": 1, "plusargs": ["+pipelined=1"],
        "expect_ids": ["AHB_SVA", "SB_EXTRA_APB"], "description": "capture ignores HREADY and the bridge's own state (free)"},
       {"macro": "BUG_AHB_IDLE_STALL", "module": "ahb_to_apb_bridge", "top": "tb_ahb_bridge",
        "test": "bridge_rand_test", "seed": 1, "plusargs": [],
        "expect_ids": ["AHB_SVA", "SB_EXTRA_APB"], "description": "IDLE transfers captured like NONSEQ"},
       {"macro": "BUG_AHB_EARLY_READYOUT", "module": "ahb_to_apb_bridge", "top": "tb_ahb_bridge",
        "test": "bridge_smoke_test", "seed": 1, "plusargs": [],
        "expect_ids": ["SB_RDATA_MISMATCH"], "description": "HREADYOUT = 1 in WAIT before rsp_valid"},
       {"macro": "BUG_AHB_PSTRB_IGNORES_HADDR", "module": "ahb_to_apb_bridge", "top": "tb_ahb_bridge",
        "test": "ahb_pipeline_test", "seed": 1, "plusargs": ["+pipelined=1"],
        "expect_ids": ["SB_FIELD_MISMATCH"], "description": "req_strb = 4'b1111 for every write"},
       {"macro": "BUG_AHB_READYOUT_LOW_IN_RESET", "module": "ahb_to_apb_bridge", "top": "tb_ahb_bridge",
        "test": "bridge_smoke_test", "seed": 1, "plusargs": [],
        "expect_ids": ["AHB_SVA"], "description": "HREADYOUT = 0 in reset"}
     ]
   }
   ```
   Two expectations differ from the Python note's draft of this file, on purpose: `BUG_AXI_RRESP_EXOKAY` expects `AXI4L_SVA` alone, as spec 12 says, because the converter maps every non-OKAY response to `resp_err = 1` and the scoreboard sees a consistent error; and the `plusargs` field is new. Validate the file before anything reads it:
   ```bash
   python3 -c "import json; d = json.load(open('scripts/bugs.json')); print(len(d['bugs']), 'bugs')"
   ```
2. Three small edits to `scripts/regress.py` from Phase 7. If your runner spells a line differently from the Python note, find the equivalent line with the `grep` shown and apply the same change there.

   Edit 1, per-bug plusargs. In `bug_mode`, the loop that builds one job per bug creates the job from the testlist entry. Find it:
   ```bash
   grep -n "make_job(dict(t, defines=defines)" scripts/regress.py
   ```
   Replace the line
   ```python
           job = make_job(dict(t, defines=defines), b["seed"], False,
   ```
   with
   ```python
           job = make_job(dict(t, defines=defines, plusargs=b.get("plusargs", []) + t.get("plusargs", [])), b["seed"], False,
   ```
   The bug's knobs come first, and `$value$plusargs` returns the first match, so a bug may override a knob the testlist sets (a larger `+n_items`, for example); the file above repeats a testlist knob only with the testlist's own value (`+max_wait=8` for `bridge_wait_test`, `+slverr_pct=20` for `bridge_err_test`) and adds `+max_wait=8` to `bridge_reset_test` for `BUG_APB_PSEL_NOT_RESET`; Edit 1b gives every golden gate the knobs of its own bug.

   Edit 1b, one golden gate per bug. The golden gate must run with exactly the knobs of the bug it protects, so each bug gets its own gate run in its own directory. In the golden-gate loop a few lines above, replace the three lines
   ```python
           golden[(b["top"], b["test"], b["seed"])] = make_job(
               tests[(b["top"], b["test"])], b["seed"], False,
               RUNS / b["top"] / b["test"] / f"seed_{b['seed']}",
   ```
   with
   ```python
           golden[b["macro"]] = make_job(
               dict(tests[(b["top"], b["test"])], plusargs=b.get("plusargs", []) + tests[(b["top"], b["test"])].get("plusargs", [])), b["seed"], False,
               RUNS / "gate" / b["macro"] / b["test"] / f"seed_{b['seed']}",
   ```
   The gate runs land under `sim/runs/gate/<macro>/`, one per bug (nineteen), so two bugs that share a test and a seed but not their knobs never overwrite each other's baseline, and the regression's own run directories stay untouched.

   Edit 2, the banner check. A build that somehow lost the define produces a golden binary and a false `MISSED`; the runner must refuse to measure it. In the same function, the rows loop classifies each result. Find it:
   ```bash
   grep -n 'status\[b\["macro"\]\] = (classify' scripts/regress.py
   ```
   Replace the two lines
   ```python
           if r:
               status[b["macro"]] = (classify(r, b["expect_ids"]), ", ".join(r["ids"]) or f"none ({r['verdict']})")
   ```
   with
   ```python
           if r:
               logfile = Path(r["rdir"]) / "sim.log"
               text = logfile.read_text(errors="replace") if logfile.exists() else ""
               if f"BUG_ACTIVE: {b['macro']}" not in text:
                   status[b["macro"]] = ("CONFIG_ERROR", "no BUG_ACTIVE banner in sim.log: the macro did not reach the binary")
               else:
                   status[b["macro"]] = (classify(r, b["expect_ids"]), ", ".join(r["ids"]) or f"none ({r['verdict']})")
   ```
   Then the parser self-test and a dry run of the campaign (nothing is built; the dry run prints the nineteen bug builds and a `DRY` line per run, writes each run's command into its `cmd.txt`, and stops before reading any log):
   ```bash
   python3 -m unittest -v scripts/test_parse_log.py
   ```
   ```bash
   python3 scripts/regress.py --bugs --dry-run
   ```
   ```bash
   cat sim/runs/bugs/BUG_APB_IGNORE_PREADY/bridge_wait_test/seed_1/cmd.txt
   ```
   In the dry-run output find the build line for `BUG_APB_IGNORE_PREADY` (`DEFINES=+define+BUG_APB_IGNORE_PREADY`) and the `DRY` line of its run; the `cmd.txt` must carry `+max_wait=8 +n_items=300 +max_wait=8`: the bug's knob first, then the two of the testlist entry (Phase 7 gave `bridge_wait_test` `+n_items=300 +max_wait=8`). Also confirm that the golden gate builds `tb_axi4l_bridge` and `tb_ahb_bridge` once each before any bug build.
3. One line of `tb/env/bridge_scoreboard.sv`. In step 3.9 the reference memory was written from the APB-side item: in `write_up`, the memory-region write reads
   ```systemverilog
         end else if (is_mem(a.addr)) begin
           ref_write(a.addr, a.wdata, a.strb);
         end
   ```
   Spec 12 expects `BUG_AXI_STRB_ALL_ONES` to be caught by `SB_FIELD_MISMATCH` and by `SB_REF_MEM_MISMATCH`, and the second is only possible if the reference memory holds what the upstream side wrote: with the APB-side update, `ref_mem` would receive the same four bytes the buggy bridge wrote, and the read-back would compare equal. A reference memory is the upstream's view of the memory; the APB side is what the bridge did. Replace the middle line with
   ```systemverilog
           ref_write(a.addr, u.wdata, u.strb);     // the reference is what the upstream side wrote; the APB side is what the bridge did
   ```
   Golden behavior is identical: the compare just above this line has already established that `u.strb == a.strb` and that every byte strobed on both sides is equal, so the two versions write the same bytes. Only a bridge that mangles strobes or data on the way to APB makes them differ, and then `SB_REF_MEM_MISMATCH` fires on the next read of that word, which is exactly the check the resume phrase "reference-memory scoreboard" names. Prove the golden runs unchanged on both tops, including the passive one whose RTL memory makes the reference memory the only data check in the memory region:
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_rand_test SEED=4 PLUSARGS="+n_items=200"
   ```
   ```bash
   make run TOP=tb_axi4l_bridge TEST=bridge_b2b_test SEED=4 PLUSARGS="+n_items=300"
   ```
   ```bash
   make sim TOP=tb_ahb_bridge TEST=ahb_pipeline_test SEED=4 PLUSARGS="+n_items=300"
   ```
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_passive_apb_test SEED=4 DEFINES=+define+USE_RTL_COMPLETER PLUSARGS="+n_items=200"
   ```
   ```bash
   make sim TOP=tb_ahb_bridge TEST=bridge_passive_apb_test SEED=4 DEFINES=+define+USE_RTL_COMPLETER PLUSARGS="+n_items=200"
   ```
   All five pass with `mismatches=0`.
4. Create `docs/bug_injection.md`. It is the document a reviewer opens after `reports/bug_matrix.md`; it explains the method, lists every bug with its hook, its stimulus and its blind spots, and holds the trust table that step 8.7 fills. Type it in full; the trust table's last column reads `NOT YET TRUSTED` everywhere for now:
   ````markdown
   # Bug injection

   How this project proves that its checkers work: nineteen deliberate RTL bugs behind compile-time macros (`docs/architecture.md` section 12), one build per bug, a runner that classifies every run from its log, and a trust table that lists what each checker has caught. The campaign is `python3 scripts/regress.py --bugs` over `scripts/bugs.json`; its output is `reports/bug_matrix.md`. Terms: Requester and Completer on APB, Manager and Subordinate on AXI and AHB (Arm's current words; older documents say master and slave).

   ## 1. Why

   A passing regression proves only that no checker fired. It cannot tell a checker that works from one that is vacuous, mis-wired or watching the wrong signal. A checker is therefore **trusted** only after it has caught at least one injected bug, and until then it is `NOT YET TRUSTED`, in those words. For every bug three things must happen, and the campaign records all three: a test **activates** it (the stimulus reaches the wrong line), the design **propagates** it to a bus signal the testbench watches, and a checker **detects** it. Commercial fault-injection tools and the open-source mutation tool MCY automate this; here the bugs are hand-written, one per checker family, at a size one person can finish.

   ## 2. The method

   1. One `ifdef`/`else`/`endif` block per macro; the wrong code in the `ifdef` branch, the golden code in the `else` branch, so both are visible side by side.
   2. Default off: no file contains `` `define BUG_ ``. The golden build is the plain build.
   3. RTL only: `rtl/apb_requester.sv` (7 macros), `rtl/axi4l_to_apb_bridge.sv` (6), `rtl/ahb_to_apb_bridge.sv` (6). Never in `apb_mem_completer.sv`, never under `tb/`.
   4. Exactly one macro per build. The Makefile's build key puts the macro into the build directory (`sim/build/tb_axi4l_bridge_BUG_APB_PENABLE_EARLY`), so a bug binary never overwrites a golden one.
   5. Minimal and plausible: one continuous assignment or one register block, never a port, a parameter, an interface or a file list, so every test compiles with every bug.
   6. A banner at time zero inside the `ifdef` branch: `initial $display("BUG_ACTIVE: <macro>");`, the only `initial` block the RTL may contain, and only in bug builds. A misspelled macro compiles the golden RTL silently; the banner proves the bug was in the binary.
   7. Bug hooks: a decision that lives inside a `case` arm or an `always_comb` is first made a one-line `assign` of a named helper (`access_done`, `slverr_in`, `paddr_base`; `b_done`; `trans_ok`, `wait_done`, `err_first`), because an `initial` is legal at module level only. Two bugs that shape one output chain two hooks instead of nesting blocks.
   8. The spec's names, unchanged: they are the keys of `scripts/bugs.json`, the rows of the matrix and the runner's grep pattern.

   The runner (`scripts/regress.py --bugs`): looks for a real `` `ifdef <macro> `` in `rtl/*.sv` (missing: `CONFIG_ERROR`, nothing built); builds the golden tops and runs every (top, test, seed) of the bug list without any macro (the **golden gate**: one golden failure stops the campaign with exit status 2); builds each bug with `DEFINES=+define+<macro>` into its own directory; runs each bug under `sim/runs/bugs/<macro>/<test>/seed_<N>/`; requires the banner in the log; classifies from the log only; writes `reports/bug_matrix.md`; exits 0 only when every row is `CAUGHT_BY_EXPECTED`.

   Shape checks, from the repository root. The first prints nothing; the second prints `7`, `6`, `6`:

   ```bash
   grep -rn 'define BUG_' rtl/ tb/ flist/
   ```

   ```bash
   grep -c 'ifdef BUG_' rtl/apb_requester.sv rtl/axi4l_to_apb_bridge.sv rtl/ahb_to_apb_bridge.sv
   ```

   ## 3. The nineteen bugs

   Ids are what the runner matches (`expect_ids`); labels are what the trust table records. "Blind" names what cannot see the bug, which is the lesson of each row.

   | Macro | Module, hook | Effect | Exposing test, top | What activates it | Expected id, label | Blind |
   |-------|--------------|--------|--------------------|-------------------|--------------------|-------|
   | `BUG_APB_PENABLE_EARLY` | `apb_requester`, `assign PENABLE` | `PENABLE` high in SETUP | `bridge_smoke_test`, AXI | the first transfer | `APB_SVA`, `a_apb_first_cycle_is_setup` | scoreboard, register model |
   | `BUG_APB_ADDR_CHANGES_IN_ACCESS` | `apb_requester`, `assign PADDR` | `PADDR` plus 4 in ACCESS | `bridge_smoke_test`, AXI | the first transfer | `APB_SVA`, `a_apb_stable_ctrl` | scoreboard (address captured in SETUP) |
   | `BUG_APB_IGNORE_PREADY` | `apb_requester`, `assign access_done` | ACCESS ends after one cycle | `bridge_wait_test`, AXI | a wait state (`+max_wait=8`) | `APB_SVA`, `a_apb_access_holds_until_ready` | every zero-wait test |
   | `BUG_APB_PSTRB_ON_READ` | `apb_requester`, `assign PSTRB` | `1111` on reads | `bridge_smoke_test`, AXI | the first read | `APB_SVA`, `a_apb_pstrb_zero_on_read` | scoreboard (strobes compared on writes only), completer |
   | `BUG_APB_IGNORE_PSLVERR` | `apb_requester`, `assign slverr_in` | the error is dropped | `bridge_err_test`, AXI | an errored transfer (`+slverr_pct=20`, holes) | `SB_RESP_MISMATCH` | every assertion; runs with no errors |
   | `BUG_APB_UNALIGNED_PADDR` | `apb_requester`, `assign paddr_base` | `PADDR[1:0]` passed through | `ahb_pipeline_test`, AHB | a byte or halfword on a non-zero lane | `APB_SVA`, `a_apb_addr_aligned` | every AXI test (aligned addresses only), scoreboard (`addr[31:2]`) |
   | `BUG_APB_PSEL_NOT_RESET` | `apb_requester`, state register | no reset branch | `bridge_reset_test`, AXI | a reset inside a transfer (`+max_wait=8` lengthens transfers) | `APB_SVA`, `a_apb_idle_in_reset` (or `SB_*`) | the time-zero reset, seeds whose resets land in IDLE |
   | `BUG_AXI_BVALID_DROP` | `axi4l_to_apb_bridge`, `assign b_done` | `W_RESP` is one cycle | `bridge_wait_test`, AXI | an item with `bready_delay > 0` | `AXI4L_SVA`, `a_axi_bvalid_stable` | `bready_delay = 0` tests, scoreboard |
   | `BUG_AXI_RDATA_UNSTABLE` | `axi4l_to_apb_bridge`, `assign RDATA` | `RDATA` 0 until `RREADY` | `bridge_wait_test`, AXI | an item with `rready_delay > 0` and non-zero data | `AXI4L_SVA`, `a_axi_rvalid_stable` | scoreboard (samples at the handshake), `rready_delay = 0` |
   | `BUG_AXI_B_BEFORE_W` | `axi4l_to_apb_bridge`, `assign do_write` | write starts on AW alone | `bridge_rand_test`, AXI | an item with `aw_delay < w_delay` | `AXI4L_SVA`, `a_axi_b_after_aw_w` | AW and W in the same cycle (smoke test; register tests, whose adapter fills zero delays) |
   | `BUG_AXI_RRESP_EXOKAY` | `axi4l_to_apb_bridge`, `assign RRESP` | `01` instead of `10` | `bridge_err_test`, AXI | an errored read | `AXI4L_SVA`, `a_axi_no_exokay` | scoreboard (`resp_err = (resp != 0)`), error-free runs |
   | `BUG_AXI_VALID_IN_RESET` | `axi4l_to_apb_bridge`, state register | no reset branch | `bridge_reset_test`, AXI | a reset in `W_RESP` or `R_DATA` | `AXI4L_SVA`, `a_axi_valid_low_in_reset` | the time-zero reset; a reset in `WRITE`/`READ` hangs instead (`CAUGHT_BY_OTHER`) |
   | `BUG_AXI_STRB_ALL_ONES` | `axi4l_to_apb_bridge`, `assign req_strb` | `1111` on every write | `bridge_rand_test`, AXI | a write with a zero strobe bit, then a read of that word | `SB_FIELD_MISMATCH`, `SB_REF_MEM_MISMATCH` | every assertion, word-only tests |
   | `BUG_AHB_ERROR_ONE_CYCLE` | `ahb_to_apb_bridge`, `assign err_first` | `ERR1` skipped | `bridge_err_test`, AHB | an errored transfer | `AHB_SVA`, `a_ahb_error_first_cycle_ready_low` | scoreboard, driver, error-free runs |
   | `BUG_AHB_NO_HREADY_QUAL` | `ahb_to_apb_bridge`, `assign accept` | capture ignores `HREADY` and the bridge's state | `ahb_pipeline_test`, AHB | a pipelined Manager (`+pipelined=1`) holding the next address during a stall | `AHB_SVA`, `a_ahb_pipelining_lockstep`; then `SB_EXTRA_APB` | the non-pipelined driver |
   | `BUG_AHB_IDLE_STALL` | `ahb_to_apb_bridge`, `assign trans_ok` | IDLE captured like NONSEQ | `bridge_rand_test`, AHB | an IDLE with `HSEL` high (every data phase of the non-pipelined driver) | `AHB_SVA`, `a_ahb_idle_busy_zero_wait`; then `SB_EXTRA_APB` | pipelined tests (no IDLE) |
   | `BUG_AHB_EARLY_READYOUT` | `ahb_to_apb_bridge`, `assign wait_done` | `WAIT` ends one cycle early, stale `HRDATA` | `bridge_smoke_test`, AHB | a read of a word holding non-zero data | `SB_RDATA_MISMATCH` | every assertion, writes, reads of unwritten words |
   | `BUG_AHB_PSTRB_IGNORES_HADDR` | `ahb_to_apb_bridge`, `assign req_strb` | `1111` on every write | `ahb_pipeline_test`, AHB | a byte or halfword write | `SB_FIELD_MISMATCH` | every assertion, word-only tests |
   | `BUG_AHB_READYOUT_LOW_IN_RESET` | `ahb_to_apb_bridge`, `assign HREADYOUT` | low in reset | `bridge_smoke_test`, AHB | the reset at time zero | `AHB_SVA`, `a_ahb_readyout_high_in_reset` | everything else (no traffic in reset) |

   ## 4. Running the campaign

   ```bash
   python3 scripts/regress.py --bugs --jobs 4
   ```

   One bug, after a change to its entry or to the testbench:

   ```bash
   python3 scripts/regress.py --bug BUG_APB_IGNORE_PSLVERR
   ```

   A bug log, in `sim/runs/bugs/<macro>/<test>/seed_<N>/sim.log`, reads in this order: the `BUG_ACTIVE: <macro>` banner, the two `checker alive` lines, the first `UVM_ERROR` with its id in square brackets and, for an assertion, its label after the instance path, then the UVM summary and `=== TEST FAILED ===` (or no banner when the quit count or the phase timeout ended the run). A hand run with `make sim ... DEFINES=+define+<macro>` writes its log into the golden run directory of that top, test and seed; use hand runs to look and the runner for anything you cite.

   ## 5. Verdicts

   | Verdict | Meaning | Next action |
   |---------|---------|-------------|
   | `CAUGHT_BY_EXPECTED` | the run failed and one id of `expect_ids` appears among its `UVM_ERROR` and `UVM_FATAL` lines | read the label; record the catch in section 6 |
   | `CAUGHT_BY_OTHER` | the run failed through ids the table did not predict (a phase-timeout `UVM_FATAL`, a wall-clock `TIMEOUT`, a `%Error`, another checker) | the expected checker is unproven: change the stimulus or the seed, or correct the expectation with a written reason; never weaken a checker |
   | `MISSED` | every listed run passed, banner present | the bug was not activated, not propagated or not detected: diagnose in that order |
   | `CONFIG_ERROR` | no `` `ifdef `` of the macro, a failed build, a test missing from `scripts/testlist.json` for that top, or no banner | fix the setup; nothing was measured |

   A timeout is never a catch. The bounded-liveness rules (`a_apb_bounded_wait`, `a_axi_bounded_write`, `a_axi_bounded_read`, `a_ahb_bounded_wait`) exist so that a hang gets a named label before the phase timeout, and even that label is a catch only where the table above names it, which it never does.

   ## 6. Checker trust table

   One row per assertion label of `docs/architecture.md` section 8.10, per scoreboard id of section 3.3, and for the register layer's `RegModel`. `TRUSTED` means a bug log shows that label or id firing, and the row names the macro, the test, the seed and the log. Anything else is `NOT YET TRUSTED`, with the reason. Filled in step 8.7 of the roadmap; copied into the README in Phase 9.

   | Checker | Kind | Bug expected to earn trust | Status |
   |---------|------|----------------------------|--------|
   | `a_apb_first_cycle_is_setup` | protocol, IHI 0024E 4.1 | `BUG_APB_PENABLE_EARLY` | NOT YET TRUSTED |
   | `a_apb_setup_one_cycle` | protocol | none in spec 12 | NOT YET TRUSTED |
   | `a_apb_access_holds_until_ready` | protocol | `BUG_APB_IGNORE_PREADY` | NOT YET TRUSTED |
   | `a_apb_penable_drops_after_ready` | protocol | none in spec 12 | NOT YET TRUSTED |
   | `a_apb_no_penable_without_psel` | protocol | none in spec 12 | NOT YET TRUSTED |
   | `a_apb_stable_ctrl` | protocol | `BUG_APB_ADDR_CHANGES_IN_ACCESS` | NOT YET TRUSTED |
   | `a_apb_stable_wdata` | protocol | none in spec 12 | NOT YET TRUSTED |
   | `a_apb_pstrb_zero_on_read` | protocol, IHI 0024E 3.2 | `BUG_APB_PSTRB_ON_READ` | NOT YET TRUSTED |
   | `a_apb_addr_aligned` | project rule | `BUG_APB_UNALIGNED_PADDR` | NOT YET TRUSTED |
   | `a_apb_bounded_wait` | testbench rule | none planned; fires second in hangs | NOT YET TRUSTED |
   | `a_apb_idle_in_reset` | reset rule | `BUG_APB_PSEL_NOT_RESET` | NOT YET TRUSTED |
   | `a_axi_awvalid_stable` | protocol, checks the agent | none: no RTL bug can reach it | NOT YET TRUSTED |
   | `a_axi_wvalid_stable` | protocol, checks the agent | none | NOT YET TRUSTED |
   | `a_axi_arvalid_stable` | protocol, checks the agent | none | NOT YET TRUSTED |
   | `a_axi_bvalid_stable` | protocol, IHI 0022H.c A3.2.1 | `BUG_AXI_BVALID_DROP` | NOT YET TRUSTED |
   | `a_axi_rvalid_stable` | protocol | `BUG_AXI_RDATA_UNSTABLE` | NOT YET TRUSTED |
   | `a_axi_b_after_aw_w` | protocol, A3.3.1 | `BUG_AXI_B_BEFORE_W` | NOT YET TRUSTED |
   | `a_axi_r_after_ar` | protocol | none in spec 12 | NOT YET TRUSTED |
   | `a_axi_no_exokay` | protocol, B1.1.1 | `BUG_AXI_RRESP_EXOKAY` | NOT YET TRUSTED |
   | `a_axi_bounded_write` | testbench rule | none planned; fires second in hangs | NOT YET TRUSTED |
   | `a_axi_bounded_read` | testbench rule | none planned; fires second in hangs | NOT YET TRUSTED |
   | `a_axi_valid_low_in_reset` | reset rule, A3.1.2 | `BUG_AXI_VALID_IN_RESET` | NOT YET TRUSTED |
   | `a_ahb_addr_stable_when_wait` | protocol, checks the agent | none | NOT YET TRUSTED |
   | `a_ahb_hwdata_stable_when_wait` | protocol, checks the agent | none | NOT YET TRUSTED |
   | `a_ahb_idle_busy_zero_wait` | protocol, IHI 0033C Table 3-1 | `BUG_AHB_IDLE_STALL` | NOT YET TRUSTED |
   | `a_ahb_error_first_cycle_ready_low` | protocol, 5.1.3 | `BUG_AHB_ERROR_ONE_CYCLE` | NOT YET TRUSTED |
   | `a_ahb_error_two_cycles` | protocol | none in spec 12 | NOT YET TRUSTED |
   | `a_ahb_error_ends` | protocol | none in spec 12 | NOT YET TRUSTED |
   | `a_ahb_pipelining_lockstep` | protocol, bridge level | `BUG_AHB_NO_HREADY_QUAL`, `BUG_AHB_IDLE_STALL` | NOT YET TRUSTED |
   | `a_ahb_bounded_wait` | testbench rule | none planned; fires second in hangs | NOT YET TRUSTED |
   | `a_ahb_readyout_high_in_reset` | reset rule, 7.1.2 | `BUG_AHB_READYOUT_LOW_IN_RESET` | NOT YET TRUSTED |
   | `a_ahb_htrans_idle_in_reset` | reset rule, checks the agent | none | NOT YET TRUSTED |
   | `SB_MISSING_APB` | scoreboard | none expected first | NOT YET TRUSTED |
   | `SB_EXTRA_APB` | scoreboard, `check_phase` | `BUG_AHB_NO_HREADY_QUAL`, `BUG_AHB_IDLE_STALL` | NOT YET TRUSTED |
   | `SB_FIELD_MISMATCH` | scoreboard | `BUG_AXI_STRB_ALL_ONES`, `BUG_AHB_PSTRB_IGNORES_HADDR` | NOT YET TRUSTED |
   | `SB_RESP_MISMATCH` | scoreboard | `BUG_APB_IGNORE_PSLVERR` | NOT YET TRUSTED |
   | `SB_RDATA_MISMATCH` | scoreboard | `BUG_AHB_EARLY_READYOUT` | NOT YET TRUSTED |
   | `SB_REF_MEM_MISMATCH` | scoreboard | `BUG_AXI_STRB_ALL_ONES`, `BUG_AHB_PSTRB_IGNORES_HADDR` | NOT YET TRUSTED |
   | `RegModel` | register layer, library id | none in spec 12; a hand run (section 7) | NOT YET TRUSTED |

   Before the campaign: 39 rows, 20 with a planned catch, 6 that check the agents and that no RTL bug can reach, 4 testbench liveness rules that fire second at best, 9 others with no bug in spec 12 (seven protocol rules, `SB_MISSING_APB` and `RegModel`). Adding bugs for the uncovered rules would change the frozen table of spec 12 and belongs in a later version with a changelog entry, not in a quiet edit.

   ## 7. Rules that never bend

   - Coverage from a bug run is never merged into the published coverage (`docs/architecture.md` section 12, last line). The runner refuses `--cov` with `--bugs` or `--bug`; bug runs live under `sim/runs/bugs/`, and `verilator_coverage` is only ever pointed at `sim/runs/<top>/`. A bug run is a failing run of wrong hardware; its bins would mark behavior the design must never show as covered.
   - Never weaken a checker to turn a row green. A bug caught by the wrong label means the expected checker or its stimulus needs work, or the expectation was wrong and is corrected with a written reason.
   - Never record a hand run as evidence except where this document says so (the `RegModel` row).
   - The golden gate runs first, always. A bug matrix measured on a failing baseline means nothing.
   ````
5. Commit:
   ```bash
   git add -A
   ```
   ```bash
   git commit -m "Add scripts/bugs.json, per-bug plusargs and the banner check in regress.py, docs/bug_injection.md; reference memory written from the upstream side"
   ```

**Check:** the JSON check prints `19 bugs`; the self-test ends with `Ran 5 tests` and `OK`; the dry run lists two golden builds and nineteen bug builds, and the `cmd.txt` of `BUG_APB_IGNORE_PREADY` carries `+max_wait=8 +n_items=300 +max_wait=8`; the five golden runs of item 3 pass with `mismatches=0`; `docs/bug_injection.md` has nineteen rows in section 3 and thirty-nine in section 6.

**Report:** the JSON check output, the last five lines of the self-test, the build line of `BUG_APB_IGNORE_PREADY` from the dry run and its `cmd.txt`, and the `SB_SUMMARY` lines of the five golden runs.

- [ ] 8.5 done

---

### Step 8.6: Run the campaign, then diagnose every row that is not green

**Goal:** `python3 scripts/regress.py --bugs` exits 0 with every row of `reports/bug_matrix.md` at `CAUGHT_BY_EXPECTED`, or, for a row that stays `CAUGHT_BY_OTHER`, a written explanation in `docs/bug_injection.md` of why the expected checker cannot fire first. Every change you make on the way is a stimulus change, a seed change or a corrected expectation; a checker is never weakened.

**Read:** claims note, the sections on classifying bug runs (ids versus labels, diagnosing a `MISSED` row, the predicted trouble spots); Python note, the section on bug mode; `ROADMAP.md` section 6, the debugging protocol.

**Do:**

1. The campaign. It builds the two golden tops, runs one golden gate per bug with that bug's knobs (nineteen runs, under `sim/runs/gate/<macro>/`), builds nineteen bug binaries and runs them: about an hour, mostly builds. Start it, then read items 3 to 6 while it runs:
   ```bash
   python3 scripts/regress.py --bugs --jobs 4
   ```
   ```bash
   echo $?
   ```
   If it stops after the golden gate with `golden run failed`, that run is a Phase 6 or Phase 7 problem, not a bug-campaign problem: fix it on this branch only if it is a one-line slip of this phase (the scoreboard line of step 8.5 is the only testbench edit so far), otherwise stop and report. A `CONFIG_ERROR` for a build names `sim/build/<key>/build.log`; read its first `%Error`.
2. Read the matrix, then the first error line of every bug log in one go:
   ```bash
   cat reports/bug_matrix.md
   ```
   ```bash
   for f in sim/runs/bugs/*/*/seed_*/sim.log; do echo "== $f"; grep -m1 -E '^UVM_(ERROR|FATAL)' "$f"; done
   ```
   For a green row the first line must carry the id the table expects, and, for an assertion id, the label spec 12 names. An id such as `APB_SVA` is shared by eleven rules, so a green row with the wrong label is a `CAUGHT_BY_OTHER` for trust purposes whatever the runner printed; treat it with item 5. Two more commands show everything one log reported, by label and by id (replace the path):
   ```bash
   grep -oE ' a_(apb|axi|ahb)_[a-z0-9_]+:' sim/runs/bugs/BUG_APB_PENABLE_EARLY/bridge_smoke_test/seed_1/sim.log | sort | uniq -c
   ```
   ```bash
   grep -E '^UVM_(ERROR|FATAL)' sim/runs/bugs/BUG_APB_PENABLE_EARLY/bridge_smoke_test/seed_1/sim.log | grep -oE '\[[^]]+\]' | sort | uniq -c
   ```
3. The diagnosis, for any row that is `MISSED`, `CAUGHT_BY_OTHER` or green with the wrong label. Ask three questions in this order and stop at the first "no":

   **Was the bug activated?** The banner proves the bug was in the binary, not that the stimulus reached it. Rerun the same test and seed on the golden build with coverage and read the cover that matches the bug: `c_apb_read_waited` for `BUG_APB_IGNORE_PREADY`, `c_axi_bready_backpressure` for `BUG_AXI_BVALID_DROP`, `c_axi_rready_backpressure` for `BUG_AXI_RDATA_UNSTABLE`, `c_axi_aw_before_w` for `BUG_AXI_B_BEFORE_W`, `c_apb_slverr` for `BUG_APB_IGNORE_PSLVERR`, `c_axi_slverr_r` for `BUG_AXI_RRESP_EXOKAY`, `c_ahb_error` for `BUG_AHB_ERROR_ONE_CYCLE`, `c_ahb_back_to_back` for `BUG_AHB_NO_HREADY_QUAL`, `c_ahb_byte` or `c_ahb_halfword` for `BUG_APB_UNALIGNED_PADDR` and `BUG_AHB_PSTRB_IGNORES_HADDR`. For example:
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_wait_test SEED=1 COV=1 PLUSARGS="+n_items=300 +max_wait=8"
   ```
   ```bash
   python3 scripts/cov_report.py sim/runs/tb_axi4l_bridge/bridge_wait_test/seed_1/coverage.dat | grep -E 'c_(apb|axi|ahb)_'
   ```
   The report's cover table prints one row per label with its count in the last column (step 7.4 item 4 already cross-checked that table against the tool). A count of zero means the stimulus never created the condition: more items, another knob through the bug's `plusargs`, or the test spec 12 names.

   **Did the effect reach a bus?** Run the bug build and the golden build of the same seed with `WAVES=1` (the bug run with a seed nobody else uses, because its log lands in the golden tree), open both in Surfer and find the first cycle in which an APB, AXI or AHB signal differs. If nothing on any bus ever differs, the bug is unobservable to a black-box testbench, which the bugs of spec 12 were chosen not to be: look at the knobs again.

   **Did a checker see it?** A bus signal differed and nobody fired: a checker is blind. Widen the rule that should have fired, or add the missing rule, and never relax a different rule to make the row green. If the catch is right but the expectation was wrong, correct `expect_ids` and write the reason into the commit message and into section 3 of `docs/bug_injection.md`.
4. The rows this roadmap expects to need attention, with their fix. Nothing here is certain until you run it.

   **`BUG_APB_PSEL_NOT_RESET` is `MISSED`.** The reset must land while the requester is in `SETUP` or `ACCESS`; with seed 1 it may not. Hunt a seed by hand. Build the bug once, then run seeds 2 to 6 (one command each; each run writes into the golden tree, which the runner's golden gate overwrites again later):
   ```bash
   make compile TOP=tb_axi4l_bridge DEFINES=+define+BUG_APB_PSEL_NOT_RESET
   ```
   ```bash
   make run TOP=tb_axi4l_bridge TEST=bridge_reset_test SEED=2 DEFINES=+define+BUG_APB_PSEL_NOT_RESET PLUSARGS="+max_wait=8 +n_items=300"
   ```
   ```bash
   grep -c a_apb_idle_in_reset sim/runs/tb_axi4l_bridge/bridge_reset_test/seed_2/sim.log
   ```
   Repeat with `SEED=3`, `4`, `5`, `6` until the count is above zero, write that seed into the bug's entry in `scripts/bugs.json`, and rerun only that bug:
   ```bash
   python3 scripts/regress.py --bug BUG_APB_PSEL_NOT_RESET
   ```
   Say in the commit message which seeds missed and why ("the three resets landed in IDLE"). A `MISSED` on one seed is not a testbench defect; a `MISSED` on five seeds is: then look at whether `bridge_reset_test` really resets during traffic (Phase 6) and whether `+max_wait=8` reached the completer (the `APB_AGENT` config line of the log says `waits=0..8`).

   **`BUG_AXI_VALID_IN_RESET` is `CAUGHT_BY_OTHER`** with `PH_TIMEOUT` or a bounded-liveness label first: the reset landed in `WRITE` or `READ`, where the unreset state register produces a hang instead of a VALID held through reset. Same hunt, on the same build pattern, looking for `a_axi_valid_low_in_reset` in the log:
   ```bash
   make compile TOP=tb_axi4l_bridge DEFINES=+define+BUG_AXI_VALID_IN_RESET
   ```
   ```bash
   make run TOP=tb_axi4l_bridge TEST=bridge_reset_test SEED=2 DEFINES=+define+BUG_AXI_VALID_IN_RESET PLUSARGS="+n_items=300"
   ```
   ```bash
   grep -m1 -E '^UVM_(ERROR|FATAL)' sim/runs/tb_axi4l_bridge/bridge_reset_test/seed_2/sim.log
   ```
   The first error line must name `a_axi_valid_low_in_reset`. Seeds whose first error is `PH_TIMEOUT` or `a_axi_bounded_write` are real catches of the hang, but they do not earn the row; keep hunting, then fix the seed in `scripts/bugs.json` and rerun `--bug BUG_AXI_VALID_IN_RESET`.

   **`BUG_AXI_B_BEFORE_W` is `MISSED`.** No item of seed 1 had `aw_delay < w_delay` in its first three hundred items, which is unlikely but possible. Check `c_axi_aw_before_w` as in item 3; the fix is `"plusargs": ["+n_items=500"]` in the bug's entry (the bug's knob comes first and overrides the testlist's `+n_items=300`), or another seed.

   **`BUG_AXI_RDATA_UNSTABLE` is `MISSED`.** The rule fires only when a read with `rready_delay > 0` returns non-zero data. `bridge_wait_test` reads registers (`ID` is `0xA5B5_0001`) and holes (`0xDEAD_BEEF`), so seed 1 should produce one; if not, check `c_axi_rready_backpressure`, then raise `+n_items` as above.

   **`BUG_AHB_NO_HREADY_QUAL` is green with the label `a_ahb_bounded_wait`** instead of `a_ahb_pipelining_lockstep`: the lockstep rule did not fire first, which means the APB side completed no extra transfer before the hang was reported. Read the log around the first error and check `apb_cnt` against `acc_cnt` in the message of the first `a_ahb_pipelining_lockstep` line if there is one later. The claims note's section on what the lockstep rule must count is the reference; the rule in `ahb_sva` counts APB completions (`PSEL && PENABLE && PREADY`), which is the version that can fail. If it still fires second, open the waveform of the bug run and count how many cycles pass between the first re-capture and the second APB completion; with `max_wait = 4` that must be under the 24-cycle bound.

   **`BUG_AXI_STRB_ALL_ONES` shows only `SB_FIELD_MISMATCH`** in the ids column. The row is green either way; `SB_REF_MEM_MISMATCH` is the second expected id and it earns a trust row only if it fires. If it does not appear, check that the scoreboard line of step 8.5 is in place (`grep -n "ref_write(a.addr" tb/env/bridge_scoreboard.sv` must show `u.wdata, u.strb`), and that the three hundred items contain a read of a word written earlier with a partial strobe (the `SB_REF_MEM_MISMATCH` message names the address). The quit count of ten errors may stop the run before such a read: that is a legitimate reason for the id to be missing, and the trust table then says so.

   **`BUG_AXI_RRESP_EXOKAY` shows `SB_RESP_MISMATCH` too.** Spec 12 predicts silence from the scoreboard because the converter maps every non-OKAY response to `resp_err = 1`. If the id appears anyway, read the message: it is a finding about the converter or the completer, not about the bug, and belongs in the report.

   **`BUG_AHB_EARLY_READYOUT` is `MISSED`.** The read-back of the smoke test must return the stale value of the previous transfer (0, from the write). If the AHB smoke branch were ever changed to read an unwritten word first, the bug would hide. Check the first `SMOKE` line of the bug log; it should say `read 0x00000000, expected 0xcafef00d`.

   **Any `CONFIG_ERROR`.** The detail column says which of the four causes it was. "no `ifdef`": a typo between `scripts/bugs.json` and the RTL; `grep -n "ifdef BUG_" rtl/*.sv` lists what the RTL really has. "test is not in testlist.json": the (top, test) pair of the entry is missing from `scripts/testlist.json`. "build failed": read `build.log`; a bug branch that does not compile was missed by the lint loops of steps 8.2 to 8.4. "no BUG_ACTIVE banner": the define did not reach the build; `make vars` with that `DEFINES` shows the key, and the runner's build line in `sim/runs/regress.log` shows what it passed.

   **A wall-clock `TIMEOUT` (1800 seconds).** Not expected for any bug: the phase timeout of 1 ms simulated time ends a hang long before. Read the tail of `sim.log`; a run that prints nothing for half an hour is a build that produced a binary without the UVM library or an infinite zero-time loop, both of which are reported with the log.
5. After each fix, rerun that one bug with `--bug`, and when every row is right, run the whole campaign once more so that `reports/bug_matrix.md` comes from one consistent run:
   ```bash
   python3 scripts/regress.py --bugs --jobs 4
   ```
   ```bash
   echo $?
   ```
   ```bash
   for f in sim/runs/bugs/*/*/seed_*/sim.log; do echo "== $f"; grep -m1 -E '^UVM_(ERROR|FATAL)' "$f"; done
   ```
6. For a row that must stay `CAUGHT_BY_OTHER` because its expected checker cannot fire first for a reason you can state (this roadmap predicts none, but the campaign decides), write the reason into section 3 of `docs/bug_injection.md` in the row's "Blind" cell and into the commit message, and leave `expect_ids` as spec 12 has it. The runner then exits 1 and the README of Phase 9 says "18 of 19" with the reason next to it. That is honest; a green row bought by a weaker checker is not.
7. Commit the matrix and every change you made on the way, with the reasons:
   ```bash
   git add -A
   ```
   ```bash
   git commit -m "Run the bug campaign: reports/bug_matrix.md; seeds for the two reset bugs chosen so that the reset lands inside a transfer"
   ```
   Adapt the message to what you actually changed.

**Check:** the header of `reports/bug_matrix.md` reads `19 of 19 injected bugs caught by the expected checker` (or the number you can justify in writing); `echo $?` after the final campaign printed `0` (or `1` with every non-green row explained); for every green row the first error line of its log carries the label spec 12 names; `scripts/bugs.json` still has nineteen entries and `python3 -c "import json; json.load(open('scripts/bugs.json'))"` prints nothing; no file under `tb/sva/` changed in this step (`git diff --stat main -- tb/sva/` prints nothing).

**Report:** the whole `reports/bug_matrix.md`, the first-error-line output for all nineteen logs, and, for every row whose seed, plusargs or expectation changed, the one-sentence reason.

- [ ] 8.6 done

---

### Step 8.7: The checker trust table

**Goal:** section 6 of `docs/bug_injection.md` says, for every one of the thirty-nine checkers, `TRUSTED` with the bug, test, seed and label line that proves it, or `NOT YET TRUSTED` with the reason; the `RegModel` row is settled by one hand run; and the two rules about bug runs and coverage are shown to hold on your machine.

**Read:** claims note, the sections on the trust matrix and on filling and publishing it; spec section 12, the sentence on trusted checkers.

**Do:**

1. Collect the evidence from the final campaign of step 8.6: for every bug log, the labels and ids it reported. One command prints them all, grouped per log:
   ```bash
   for f in sim/runs/bugs/*/*/seed_*/sim.log; do echo "== $f"; grep -oE ' a_(apb|axi|ahb)_[a-z0-9_]+:' "$f" | sort | uniq -c; grep -E '^UVM_(ERROR|FATAL)' "$f" | grep -oE '\[[^]]+\]' | sort | uniq -c; done
   ```
   Save that output; it is the raw material of the table and part of your report.
2. Fill section 6 of `docs/bug_injection.md`. For each checker that appears in at least one bug log, replace `NOT YET TRUSTED` in its Status cell with `TRUSTED` followed by the evidence: the macro, the test and seed, and the first line that names the label, copied from the log, for example
   ```
   TRUSTED: BUG_APB_PENABLE_EARLY, bridge_smoke_test seed 1 on tb_axi4l_bridge; "UVM_ERROR tb/sva/apb_sva.sv(<line>) @ <time>: reporter [APB_SVA] ... a_apb_first_cycle_is_setup: PENABLE=1 in the first PSEL cycle"
   ```
   Secondary catches count: a bounded-liveness rule that fired after the expected label in the same log earns its own row (`a_axi_bounded_write` in the `BUG_AXI_BVALID_DROP` log, for example), and so does `SB_EXTRA_APB` wherever a run reached `check_phase`. A checker that no bug log names stays `NOT YET TRUSTED`, with one of three reasons written into the cell: "checks the agent; no RTL bug can reach it", "no bug in spec 12", or "fires second in hangs only". Keep the table honest even where it looks thin; the README of Phase 9 publishes the count as it is.
3. The `RegModel` row. Spec 12 plans no bug for the register layer, but one bug of the list returns stale data on a register read, and the register tests compare every read against the mirror (`set_check_on_read(1)`, step 4.4). One hand run, with a seed that keeps its log away from the golden runs:
   ```bash
   make sim TOP=tb_ahb_bridge TEST=bridge_reg_access_test SEED=99 DEFINES=+define+BUG_AHB_EARLY_READYOUT
   ```
   ```bash
   grep -m3 -E '^UVM_(ERROR|FATAL)' sim/runs/tb_ahb_bridge/bridge_reg_access_test/seed_99/sim.log
   ```
   Expected (verify when you run it): `UVM_ERROR` lines with the id `RegModel` saying a register value read from the DUT does not match the mirrored value, next to `SB_RDATA_MISMATCH` lines from the scoreboard, because the AHB side received the previous transfer's data while the APB monitor saw the right value. If the `RegModel` id appears, the row reads `TRUSTED (hand run): BUG_AHB_EARLY_READYOUT, bridge_reg_access_test seed 99 on tb_ahb_bridge; rerun with the make command of docs/bug_injection.md section 7` and the command goes into section 7 of the document. If only `SB_RDATA_MISMATCH` appears, the row stays `NOT YET TRUSTED` with "no bug in spec 12 reaches the mirror compare before the scoreboard" and that is also the truth. Delete the hand run's directory afterwards so that it is never mistaken for a golden run:
   ```bash
   rm -rf sim/runs/tb_ahb_bridge/bridge_reg_access_test/seed_99
   ```
4. Count the rows and write the counts at the top of section 6, in one sentence: "After the campaign of <date>: N of 39 checkers TRUSTED; 6 agent-side rules, 4 liveness rules and K others NOT YET TRUSTED." Then the two rules of section 7, shown to hold:
   ```bash
   python3 scripts/regress.py --bugs --cov --dry-run
   ```
   ```bash
   echo $?
   ```
   ```bash
   find sim/runs/bugs -name coverage.dat | wc -l
   ```
   The runner refuses the combination with one error line about coverage from bug runs and exits with status 2; the `find` prints `0`: no bug run ever wrote a coverage file, so nothing under `sim/runs/bugs/` could enter a merge even by accident.
5. Commit:
   ```bash
   git add -A
   ```
   ```bash
   git commit -m "Fill the checker trust table from the bug campaign; RegModel hand run"
   ```

**Check:** every row of section 6 is either `TRUSTED` with a macro, a test, a seed and a copied label line, or `NOT YET TRUSTED` with one of the three reasons; the counts at the top of the section add up to 39; the `--cov --bugs` dry run exits 2; the `find` prints `0`; `git status --short` is empty after the commit.

**Report:** the grouped output of item 1 (all nineteen logs), the three lines of item 3, the counts sentence, and section 6 of `docs/bug_injection.md` as committed.

- [ ] 8.7 done

---

### Step 8.8: Changelog, pull request, tag v0.7.0

**Goal:** the phase is merged into `main` and released as `v0.7.0`, with a changelog that lets a reader find every bug block, the runner changes and the one testbench change.

**Read:** git note, the sections on pull requests, tags and the changelog.

**Do:**

1. Add to `CHANGELOG.md` under `## [Unreleased]` a `### Added` list with one line each: the nineteen `BUG_*` macros of spec section 12 in `rtl/apb_requester.sv` (7), `rtl/axi4l_to_apb_bridge.sv` (6) and `rtl/ahb_to_apb_bridge.sv` (6), each one `ifdef`/`else`/`endif` block with the golden code in the `else` branch and a `BUG_ACTIVE` banner; `scripts/bugs.json` with top, test, seed, plusargs and expected ids per bug; `reports/bug_matrix.md` from `scripts/regress.py --bugs` (state the count, "19 of 19 CAUGHT_BY_EXPECTED" or what you have); `docs/bug_injection.md` with the method, the expected-checker table and the checker trust table (state "N of 39 checkers TRUSTED"). Add a `### Changed` list: the three RTL modules refactored around bug hooks (`access_done`, `slverr_in`, `paddr_base`; `b_done`; `trans_ok`, `wait_done`, `err_first`) and separate state registers, with no behavior change; the scoreboard's reference memory now written from the upstream transaction (`u.wdata`, `u.strb`) instead of the APB item, identical in golden runs and able to catch a bridge that mangles strobes; `regress.py` bug mode takes per-bug `plusargs` and reports a missing `BUG_ACTIVE` banner as `CONFIG_ERROR`.
2. Tick every box of this file, then:
   ```bash
   git add -A
   ```
   ```bash
   git commit -m "Update the changelog, tick Phase 8"
   ```
   ```bash
   git push -u origin feat/phase8-bug-injection
   ```
   ```bash
   gh pr create --fill
   ```
   ```bash
   gh pr view --web
   ```
   Read the diff once, top to bottom. For each of the three RTL files, read every `ifdef` block and check with your own eyes that the `else` branch is the line you had before this phase: `git diff v0.6.0 -- rtl/` shows exactly that. Then:
   ```bash
   gh pr merge --merge --delete-branch
   ```
   ```bash
   git switch main
   ```
   ```bash
   git pull
   ```
3. One last proof on `main` that the golden build is the plain build, exactly the two commands of step 8.1, with the numbers they must print now (nothing; `7`, `6`, `6`):
   ```bash
   grep -rn 'define BUG_' rtl/ tb/ flist/
   ```
   ```bash
   grep -c 'ifdef BUG_' rtl/apb_requester.sv rtl/axi4l_to_apb_bridge.sv rtl/ahb_to_apb_bridge.sv
   ```
4. Tag and release:
   ```bash
   git tag -a v0.7.0 -m "Bug injection: 19 injected RTL bugs, bug matrix, checker trust table"
   ```
   ```bash
   git push origin v0.7.0
   ```
   ```bash
   gh release create v0.7.0 --generate-notes --title "v0.7.0 Bug injection"
   ```

**Check:** `git tag` lists `v0.1.0` to `v0.7.0`; the GitHub page shows the release; `gh pr list` is empty; the two greps on `main` print nothing and `7`, `6`, `6`.

**Report:** the release URL, the `### Added` and `### Changed` lists as committed, and one paragraph in your own words: which bug could only an assertion catch, which bug could only the scoreboard catch, which checkers remain `NOT YET TRUSTED` and why that is stated rather than hidden.

- [ ] 8.8 done
