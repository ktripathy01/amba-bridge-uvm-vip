# ROADMAP: AMBA Bridge Verification with Reusable UVM VIP

A step-by-step build plan for someone starting from zero. You type every line of code and run every command yourself. This plan tells you what to type, in what order, how to check it, and what to send back for review after each step.

The resume text this project proves (its last phrase as qualified in Phase 9 step 9.6: each checker the campaign could reach):

> Built reusable UVM agents for AXI4-Lite, AHB-Lite and APB (config objects, active and passive modes), and verified AXI4-Lite-to-APB and AHB-Lite-to-APB bridges that share one APB responder, register model and scoreboard. Checked data end to end with a reference-memory scoreboard and an explicitly predicted UVM register model, plus bound SVA checkers for handshake stability, APB setup/access phases and AHB pipelining. Stressed random APB wait states, slave errors, back-to-back transfers and mid-traffic reset; closed functional coverage over seeded regressions and confirmed each checker catches deliberately injected RTL bugs.

## 1. How this plan works

1. Work top to bottom, one phase file at a time (the `roadmap/` folder). Never skip a step or a Check.
2. Every step has the same shape: **Goal**, **Read** (which note to read first), **Do** (numbered micro-actions), **Check** (what must be true before you move on), **Commit** (the git command), **Report** (what to paste back for review).
3. When a Check fails, stop and report using the template in section 5. Do not "fix forward" into the next step.
4. When a Check passes, change that step's `- [ ]` to `- [x]` in the phase file and commit the tick together with the step's work. The ticked files are your progress record and let any later conversation resume exactly where you stopped.
5. Names are not suggestions. Every file, module, class, signal, message id and macro name comes from `docs/architecture.md` and must match exactly, because later steps, the checkers and the Python runner refer back to them.
6. Code in the steps is meant to be typed, not pasted, and read while typing. Where a step gives complete code, type it exactly; where it gives a skeleton, finish it from the referenced note and the specification.
7. Time estimates assume a complete beginner working about ten hours a week. Taking longer is normal; skipping Checks is not.

### Conventions

- `$REPO` means your local repository folder `~/dev/amba-bridge-uvm-vip` (created in Phase 0). Commands are typed in Terminal from `$REPO` unless the step says otherwise.
- Shell commands are in `bash` blocks, one command per block. Type them one at a time and read the output of each before the next.
- "The spec" is `docs/architecture.md`. "The toolchain note" is `docs/learn/01_toolchain_setup.md`; "the SV note" is `02_systemverilog_essentials.md`; "the APB note" is `03_apb_cheatsheet.md`; "the AHB note" is `04_ahb_lite_cheatsheet.md`; "the AXI note" is `05_axi4_lite_cheatsheet.md`; "the UVM note" is `06_uvm_crash_course.md`; "the SVA note" is `07_sva_crash_course.md`; "the Python note" is `08_python_regression.md`; "the git note" is `09_git_github.md`; "the claims note" is `10_bug_injection_and_claims.md`.
- `make sim TOP=... TEST=...` (build and run), `make compile` (build only) and `make run` (rerun an existing build with another `SEED` or `PLUSARGS`) are the only ways you run a simulation after Phase 1. The Makefile owns the long Verilator command line.

## 2. Tools in one line each

Verilator 5.054 is the simulator (already installed on your Mac). The UVM library is Accellera uvm-core 2020.3.1, fetched by a script, never committed. Surfer shows waveforms. Homebrew Python 3 runs the regression script. git and the GitHub CLI (`gh`) publish the work. Visual Studio Code is the editor, with verible as its formatter and linter; z3 (the constraint solver) and lz4 (the waveform library) are the only other installs. The toolchain note explains what was rejected and why.

## 3. Phase map

| Phase | File | Result when done | Estimate |
|-------|------|------------------|----------|
| 0 Setup | `roadmap/phase0_setup.md` | tools verified or installed, GitHub account and SSH login, repository created and pushed, first Verilator run | 1 weekend |
| 1 Foundations | `roadmap/phase1_foundations.md` | SystemVerilog exercises done, UVM hello world runs on Verilator, Makefile and file lists work, waveforms open, coverage and assertion probes pass | 2 weeks |
| 2 APB VIP | `roadmap/phase2_apb_vip.md` | your own RTL APB memory, the APB agent as requester and as completer, monitor, sequences, the APB checker seen failing, APB coverage; first real UVM test passes | 3 weeks |
| 3 AXI4-Lite VIP, bridge, scoreboard | `roadmap/phase3_axi4l_bridge.md` | the AXI4-Lite agent, the shared APB requester module, the first bridge, the generic scoreboard, bound AXI and APB checkers, wait-state, error, back-to-back and passive-mode tests | 3 weeks |
| 4 Register model | `roadmap/phase4_register_model.md` | register block, adapters, explicit predictor, built-in and custom register tests on the AXI bridge | 2 weeks |
| 5 AHB-Lite VIP and bridge | `roadmap/phase5_ahb_bridge.md` | the AHB-Lite agent (non-pipelined, then pipelined), the second bridge, AHB checker, every test of Phase 3 and 4 passing on it | 3 weeks |
| 6 Stress and reset | `roadmap/phase6_stress_reset.md` | mid-traffic reset test and stress test on both bridges, the wait, error, back-to-back, reset and stress tests at five seeds each; reset policy document | 1 to 2 weeks |
| 7 Coverage and regressions | `roadmap/phase7_coverage_regressions.md` | full coverage model, Python runner, seeded regressions, merged coverage at closure with a documented exclusion list | 2 weeks |
| 8 Bug injection | `roadmap/phase8_bug_injection.md` | 19 injected bugs, bug matrix, checker trust table | 1 to 2 weeks |
| 9 Documentation and release | `roadmap/phase9_release.md` | README with diagram and result tables, optional CI, tag v1.0.0, repository pinned | 1 week |

Total: about five months at ten hours a week. The resume bullets become true one by one; the claims note tells you which bullet each phase unlocks.

Tags: `v0.1.0` after Phase 2, `v0.2.0` after Phase 3, `v0.3.0` after Phase 4, `v0.4.0` after Phase 5, `v0.5.0` after Phase 6, `v0.6.0` after Phase 7, `v0.7.0` after Phase 8, `v1.0.0` after Phase 9.

## 4. Order of reading

Read the notes when a step says **Read**, not all at once. The order in which the plan introduces them: toolchain note and git note (Phase 0), SV note (Phase 1), UVM note sections 1 to 8, APB note and a first skim of the SVA note (Phase 1, steps 1.8 and 1.9, before Phase 2 builds on them), SVA note in full (Phase 2), git note sections on pull requests, tags and the changelog (end of Phase 2 and of every later phase), AXI note (Phase 3), UVM note register sections (Phase 4), AHB note (Phase 5), Python note (Phase 7), claims note (Phase 7 step 7.5, then all of it in Phase 8), git note release and backup sections (Phase 9).

## 5. How to report

After every step, paste this, filled in:

```
Step: <phase.step, for example 2.6>
Status: done | stuck | question
Command: <the exact command you ran last>
Output (last 30 lines):
<paste>
File (only if the step asks, or if an error names a file): <path>
<paste the file, or the 20 lines around the line the error names>
What I think is wrong: <one sentence, even if unsure>
```

Paste text, not screenshots. Paste the first error in a log, not the last.

## 6. Debugging protocol

1. Read the **first** error in the log, not the last. Fix it. Re-run. Repeat.
2. A compile error names a file and a line. Open that line. If it looks right, the real mistake is usually one line above (a missing semicolon, `end` or comma).
3. `%Error` lines from Verilator come before any UVM output; fix them first. `%Warning` lines are not fatal in this project's build but read them once.
4. A `UVM_FATAL` about `uvm_config_db`, a null handle or "null object access" means a `set` and a `get` disagree on type, name or path. Check the exact spelling of the virtual interface type and the string names; look at the topology table printed at the start of the run.
5. A simulation that ends at time 0 has no objection raised. One that never ends has an objection never dropped, a driver that never calls `item_done`, or a `forever` loop with no time advance; the timeout set in the base test will stop it with `PH_TIMEOUT`.
6. A scoreboard mismatch: re-run the same seed with `WAVES=1`, open the waveform at the APB transfer's completing cycle, then at the upstream response. Decide which side is wrong before changing anything.
7. An assertion failure: the message gives the time and the label. Open the waveform there, read the rule in the protocol note, and decide whether the RTL or the testbench broke it.
8. Changed something and the result is confusing? `git diff` shows exactly what you changed since the last commit. `git stash` puts it aside; `git stash pop` brings it back.
9. Stuck for more than 45 minutes on one problem: report (section 5).

## 7. Glossary

- **DUT**: design under test; here one of the two bridges (or your APB memory in Phase 2).
- **RTL**: the hardware description (your bridges), as opposed to the testbench.
- **VIP**: verification IP; a reusable bundle (an agent) that drives and watches one protocol.
- **Agent**: UVM container holding a sequencer, a driver and a monitor for one interface, configured by a config object.
- **Active / passive**: an active agent drives the bus; a passive agent only watches it.
- **Requester / Completer** (APB) and **Manager / Subordinate** (AXI, AHB): the side that starts a transfer and the side that answers. Older documents say master and slave.
- **Sequence / sequence item**: a sequence generates items (transactions); the driver turns items into signal changes.
- **Monitor**: watches the signals, rebuilds transactions, publishes them on an analysis port.
- **Scoreboard**: compares observed transactions against expectations (here: APB transfer versus upstream transaction, plus a reference memory).
- **Register model (RAL)**: a class model of the DUT's registers used to read and write them by name and to predict their contents.
- **Explicit prediction**: the register model's mirror is updated from monitored bus traffic (here the APB monitor), not from the sequence's own calls.
- **SVA**: SystemVerilog Assertions, declarative checks of signal relationships over clock cycles.
- **Bind**: attaching a checker module to a design module from outside, without editing the design.
- **Functional coverage**: counting which interesting situations (bins) were exercised; closure means every bin was hit or has a written reason.
- **Seed**: the number that fixes a run's random choices; the same seed reproduces the same run.
- **Regression**: running many tests with many seeds and summarizing the results.
- **Wait state**: a cycle in which the completer is not ready, extending the transfer.
- **Back-to-back**: a new transfer starting in the cycle right after the previous one ends.
- **Injected bug**: a deliberate RTL mistake behind a compile-time macro, used to prove a checker can catch it.
