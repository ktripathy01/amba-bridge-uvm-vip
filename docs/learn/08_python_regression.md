# Python regression runner

Read this before the roadmap asks you to write `scripts/regress.py`. It teaches exactly as much Python as the three scripts in `scripts/` need, then gives the scripts and their two input files in full, ready to type. Every file name, directory, message id and command here follows `docs/architecture.md`; when this note and the spec disagree, the spec wins. The roadmap tells you when to type each piece.

Terms are defined the first time they appear. "SV note 6.3" means section 6.3 of `02_systemverilog_essentials.md`; "spec 8.9" means section 8.9 of `docs/architecture.md`. Facts carry the labels of the research they come from: VERIFIED means read in a primary source, UNVERIFIED means you must check it on your own machine.

---

## 1. What the runner is for

A **regression** is one set of tests run many times with different seeds, several at once, with one summary at the end. A **seed** is the starting number of the simulator's pseudo-random generator. The same seed, with the same code and the same tool version, gives the same run, so any failure in the summary can be reproduced one run at a time.

The runner is one Python program, `scripts/regress.py`, that builds each testbench once, starts the simulations, reads every log, and writes the reports listed in spec 3.2. A second program, `scripts/cov_report.py`, turns merged coverage data into a table. Both use only Python's standard library: nothing to install beyond Python itself.

Five rules shape the design. Each one comes from a verified fact and each one prevents a specific wrong result.

1. **Never trust the exit code.** A `UVM_FATAL` stops the run through `$finish`, and `$finish` is a normal end for the simulator, so the exit status is 0 (VERIFIED in the UVM source). The runner reads `sim.log` and nothing else (spec 8.9).
2. **Always pass the seed.** Verilator uses seed 1 when `+verilator+seed+N` is missing, so ten "random" runs without it are ten identical runs (VERIFIED, Verilator manual). The runner draws the seeds itself and records every one, so a run is reproducible from the results table.
3. **One directory per run.** A Verilator model writes its coverage file into the current directory when the test completes, and two runs in one directory overwrite each other (VERIFIED). Each run gets `sim/runs/<top>/<test>/seed_<N>/`.
4. **Build once per configuration.** Coverage is a build option, and a `+define+` is a build option, so one binary cannot serve a coverage run and a plain run, or a golden run and a bug run. The build directory name encodes the top, the defines and the coverage flag.
5. **A bug counts only when the expected checker fired.** In bug-injection mode a run that merely failed proves nothing; the log must contain one of the message ids listed for that bug (spec 12). Otherwise a broken testbench would be reported as a caught bug.

Bus words used below: on APB the bridge is the **Requester** and the memory or model is the **Completer**; on AXI and AHB the agent is the **Manager** and the bridge is the **Subordinate**. Arm's older documents call these master and slave; this project uses the current words everywhere.

---

## 2. Python, just enough

### 2.1 Which Python, and how to run a script

Open a terminal and check what `python3` is:

```bash
which python3
```

```bash
python3 --version
```

Apple's Command Line Tools install Python 3.9.6 as `/usr/bin/python3` (VERIFIED, Apple developer forums). Homebrew installs a current Python and links it as `python3` under `/opt/homebrew/bin`; the formula was at 3.14 when this note was researched. If `which python3` prints `/usr/bin/python3`, install Homebrew's and open a new terminal:

```bash
brew install python
```

The scripts in this note are written for Python 3.9 and newer, so they also run on Apple's copy, but use Homebrew's and keep using the same one, so that an error message always comes from one interpreter. Two language features are deliberately avoided for that reason: the `match` statement and the `X | Y` type union, which need Python 3.10.

A Python program is a text file ending in `.py`. You run it by handing it to the interpreter. Create `sandbox/python/hello.py` in the repository:

```python
"""hello.py: the smallest useful script."""
name = "APB"
count = 3
print(f"{name} has {count} wait states")
```

```bash
python3 sandbox/python/hello.py
```

Three things to notice. The first line is a **docstring**, a string that documents the file; every script in this project starts with one. A `#` starts a comment to the end of the line. Indentation is part of the syntax: the body of an `if`, a `for` or a `def` is the block of lines indented by four spaces under it, and the block ends where the indentation goes back. Mixing tabs and spaces is an error, so set your editor to insert spaces.

### 2.2 Values, strings and f-strings

```python
seed = 7                       # int
top = "tb_apb_unit"            # str
cov = True                     # bool: True or False
limit = None                   # None: "no value"; used for "not given"

print(f"+verilator+seed+{seed}")          # f-string: {expression} is replaced by its value
print(f"{12.3456:.1f}")                   # a format spec after the colon: one decimal
print(f"{'PASS':<8}|")                    # left aligned in a field of 8 characters
line = "UVM_ERROR :    0"
print(line.startswith("UVM_"))            # True
print(line.split())                       # ['UVM_ERROR', ':', '0']
print(" ".join(["make", "compile"]))      # 'make compile'
```

An **f-string** is a string with an `f` before the opening quote; anything inside braces is evaluated and inserted. The runner builds every command and every report line with f-strings.

Truth values: `0`, `None`, an empty string, an empty list and an empty dict all count as false in an `if`; everything else counts as true. The runner uses this when it writes `if not tests:` to mean "if the list is empty".

### 2.3 Lists and dicts

A **list** is an ordered sequence in square brackets. A **dict** is a set of key-value pairs in braces; keys are usually strings.

```python
seeds = [1, 2, 3]
seeds.append(4)                            # [1, 2, 3, 4]
for s in seeds:
    print(s)
plusargs = ["+n_items=100"]
cmd = ["./Vtb_apb_unit", f"+verilator+seed+{seeds[0]}", *plusargs]   # * splices a list in
odd = [s for s in seeds if s % 2 == 1]     # comprehension: a new list from an old one

job = {"top": "tb_apb_unit", "test": "apb_smoke_test", "seed": 1}
job["seed"] = 5                            # change or add a key
print(job["top"])                          # KeyError if the key is missing
print(job.get("defines", []))              # the default when the key is missing
for key, value in job.items():
    print(key, value)
```

Why `.get` matters: an entry of `testlist.json` may leave out `plusargs` or `defines`, and `.get("defines", [])` turns a missing key into an empty list instead of a crash.

A set, written `{a, b}`, keeps each value once; the runner uses one to find the distinct builds it needs: `{(t["top"], tuple(t.get("defines", []))) for t in tests}`. A tuple, written `(a, b)`, is an unchangeable list; it is used there because a list cannot be a set member.

### 2.4 Functions and type hints

```python
def verdict_word(errors: int, fatals: int) -> str:
    """One sentence that says what the function does."""
    if errors == 0 and fatals == 0:
        return "PASS"
    return "FAIL"

print(verdict_word(0, 0))
```

`def` defines a function; `return` hands a value back. The `: int` and `-> str` parts are **type hints**: notes for the reader that the interpreter ignores. The scripts start with `from __future__ import annotations`, which tells Python to treat every hint as text, so the hints never cost anything at run time.

A function that reads its inputs and returns a value, without touching files or the screen, is easy to test. `parse_log` in the runner is written that way on purpose; section 7 tests it.

### 2.5 Paths and files: pathlib

```python
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent        # the directory above scripts/
rdir = ROOT / "sim" / "runs" / "tb_apb_unit" / "apb_smoke_test" / "seed_1"
rdir.mkdir(parents=True, exist_ok=True)              # like mkdir -p
(rdir / "cmd.txt").write_text("hello\n")             # opens, writes, closes
text = (rdir / "cmd.txt").read_text()
print(rdir.exists(), rdir.name)
print(list(ROOT.glob("rtl/*.sv")))                   # files matching a pattern
```

A `Path` object is a file name you can build with `/`. `__file__` is the running script's own file name, so `Path(__file__).resolve().parent.parent` is the repository root wherever you started the script from. That is why you can type `python3 scripts/regress.py` from the root and the script still finds `scripts/testlist.json`, `rtl/` and `reports/`.

`Path.read_text()` returns the whole file as one string; `write_text()` replaces the file. Both open and close the file for you.

### 2.6 Running programs: subprocess

```python
import subprocess

result = subprocess.run(["verilator", "--version"], capture_output=True, text=True)
print(result.returncode)
print(result.stdout.strip())
```

The command is a **list of strings**: the program, then each argument as its own element. Never build one long string and pass `shell=True`. The Python documentation says a sequence of arguments is preferred because the module does the quoting, and that with `shell=True` it is the application's responsibility to quote every whitespace and metacharacter to avoid shell injection (VERIFIED). With a list there is nothing to quote: the element `"DEFINES=+define+A +define+B"` reaches `make` as exactly one argument, space included, and `make` sets the variable `DEFINES` to `+define+A +define+B`.

`subprocess.run` waits for the program to finish and gives back its exit status in `returncode`. Section 2.12 shows `Popen`, the lower-level form the runner uses for simulations, because it needs a wall-clock limit that also kills child processes.

### 2.7 JSON

**JSON** is a text format for lists, dicts, strings, numbers, `true`, `false` and `null`. Python's `json` module turns a JSON text into dicts and lists and back (VERIFIED, Python documentation): a JSON object becomes a dict, an array a list, `true` becomes `True`, `null` becomes `None`.

```python
import json
from pathlib import Path

data = json.loads(Path("scripts/testlist.json").read_text())
for t in data["tests"]:
    print(t["name"], t["top"], t.get("seeds", 1))
Path("copy.json").write_text(json.dumps(data, indent=2))
```

JSON has no comments and no trailing commas. A stray comma after the last list element produces `json.JSONDecodeError` with the line and column of the problem (VERIFIED), which is the first thing to read when the runner refuses to start. This project keeps notes inside the file in a `"_comment"` key that the runner never reads.

### 2.8 Regular expressions: re

A **regular expression** is a pattern that describes text. The runner uses five to read `sim.log`.

```python
import re

RE_COUNT = re.compile(r"^UVM_(ERROR|FATAL)\s*:\s*(\d+)\s*$", re.M)
text = "UVM_ERROR :    2\nUVM_FATAL :    0\n"
print(RE_COUNT.findall(text))            # [('ERROR', '2'), ('FATAL', '0')]

m = re.search(r"\[([^\]]+)\]", "UVM_ERROR x.sv(1) @ 10: reporter [APB_SVA] message")
print(m.group(1))                        # APB_SVA
```

The pieces you need:

| Pattern | Meaning |
|---------|---------|
| `^` and `$` | start and end of a line, when the flag `re.M` is given; of the whole text otherwise |
| `\s` | one whitespace character; `\s*` zero or more of them |
| `\d+` | one or more digits |
| `[^:]` | one character that is not a colon |
| `[^\]]+` | one or more characters that are not `]` |
| `(...)` | a group whose text `findall` and `group(1)` hand back |
| `(?:...)` | a group that is not handed back |
| `A|B` | A or B |
| `r"..."` | a raw string: a backslash is a backslash, so `\s` reaches the regex engine unchanged |

`re.compile` builds the pattern once; `.findall(text)` returns every match, `.search(text)` the first match or `None`, `.match(line)` a match only at the start of the string.

One trick is worth memorising. A UVM message line looks like `UVM_ERROR file.sv(42) @ 1500: path [ID] text` (VERIFIED in `uvm_report_server.svh`), and the summary line looks like `UVM_ERROR :    0`. A pattern `^UVM_ERROR` matches both. The pattern `^UVM_(?:ERROR|FATAL)\s[^:]` matches only message lines: after the severity comes a space, and then any character except a colon. The summary line has a colon there, so it is excluded. OpenTitan's public regression configuration uses the same trick.

### 2.9 Command-line options: argparse

```python
import argparse

ap = argparse.ArgumentParser(description="demo")
ap.add_argument("--seed", type=int, help="run exactly this seed")
ap.add_argument("--cov", action="store_true", help="build with coverage")
ap.add_argument("--dry-run", action="store_true", help="print commands only")
args = ap.parse_args()
print(args.seed, args.cov, args.dry_run)
```

`type=int` converts and checks the value; `action="store_true"` makes a flag that is `False` unless given; dashes in an option name become underscores in the attribute, so `--dry-run` is read as `args.dry_run` (VERIFIED, Python documentation). Every `argparse` program answers `--help` for free.

### 2.10 Several simulations at once: ThreadPoolExecutor

```python
import time
from concurrent.futures import ThreadPoolExecutor, as_completed

def work(n):
    time.sleep(0.2)
    return n * n

with ThreadPoolExecutor(max_workers=4) as pool:
    futures = [pool.submit(work, n) for n in range(8)]
    for fut in as_completed(futures):
        print(fut.result())
```

A **thread pool** runs at most `max_workers` calls at the same time; `submit` queues a call and returns a **future**, a handle to its eventual result; `as_completed` yields each future as soon as it finishes (VERIFIED, Python documentation). Threads are enough here because the heavy work happens in the simulator, a separate process; the Python thread only waits for it. Because results arrive in completion order, the runner sorts them before writing the table.

### 2.11 logging

```python
import logging

log = logging.getLogger("demo")
logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s",
                    datefmt="%H:%M:%S")
log.info("BUILD %s", "make compile TOP=tb_apb_unit")
log.error("build failed; read %s", "sim/build/tb_apb_unit/build.log")
```

`logging` is `print` with a timestamp, a level and a choice of destinations. The runner sends the same lines to the terminal and to `sim/runs/regress.log`, so you can read afterwards what happened while you were away. The `%s` placeholders are filled from the extra arguments.

### 2.12 A wall-clock limit that kills the whole process group

```python
import os
import signal
import subprocess

with open("sim.log", "w") as f:
    proc = subprocess.Popen(cmd, cwd=str(rdir), stdout=f, stderr=subprocess.STDOUT,
                            start_new_session=True)
    try:
        rc = proc.wait(timeout=1800)
    except subprocess.TimeoutExpired:
        os.killpg(proc.pid, signal.SIGKILL)
        proc.wait()
        rc = None
```

`subprocess.Popen` starts the program and returns at once; `proc.wait(timeout=...)` waits at most that many seconds and raises `TimeoutExpired` otherwise. The simple `subprocess.run(timeout=...)` kills only the direct child, but a build is `make` starting `verilator` starting a C++ compiler, so the runner needs more. `start_new_session=True` makes the child call `setsid()`, which puts it in a new process group whose id equals its pid (VERIFIED, Python documentation), and `os.killpg` sends the signal to every process in that group. The documentation's deadlock warning about `wait` concerns pipes; here the output goes to a file, so `wait` is safe (VERIFIED).

`stderr=subprocess.STDOUT` sends error output into the same file, so a Verilator `%Error` line lands in `sim.log` next to the UVM lines.

**Try it.** Save the snippet of 2.10 as `sandbox/python/pool.py`, run it, and watch the eight results appear in bursts of four. Then save the snippet of 2.8 as `sandbox/python/regex.py`, add the line `print(re.findall(r"^UVM_(?:ERROR|FATAL)\s[^:]", "UVM_ERROR :    1\nUVM_ERROR @ 5: x [A] y\n", re.M))` and confirm that exactly one line matches.

---

## 3. The two input files

### 3.1 `scripts/testlist.json`

One entry per (top, test) of spec 10. The same UVM test name appears once per bridge top; the top distinguishes them, and the run directory `sim/runs/<top>/<test>/seed_<N>/` keeps them apart.

| Field | Meaning |
|-------|---------|
| `name` | the UVM test class, passed as `+UVM_TESTNAME=` |
| `top` | the testbench top module; it selects `flist/<top>.f` and the build |
| `seeds` | either a count (that many random seeds, drawn by the runner and recorded) or a list of exact seeds |
| `plusargs` | run-time arguments appended to the command as written; the base test reads them with `$value$plusargs` (spec 8.9) |
| `defines` | compile-time macros; each one changes the build key, so `USE_RTL_COMPLETER` gets its own binary |
| `expect` | the verdict the run must produce; `PASS` for every entry in version 1 |

Only `+UVM_TESTNAME` is read by UVM itself in this project's `UVM_NO_DPI` build; `+n_items=`, `+UVM_VERBOSITY=` and the other knobs are read by the base test (spec 13.7), which is why they work. The `+n_items` values below are starting points; the roadmap may change them.

The file as the research drafted it; Phase 7 step 7.3 gives the version you type, with that step's seed counts and knobs:

```json
{
  "_comment": "Regression list for scripts/regress.py. JSON has no comments, so notes live in _comment keys. name = the UVM test class (+UVM_TESTNAME); top = the testbench top; seeds = a count (random seeds, recorded in results.json) or a list of exact seeds; plusargs are passed to the simulation as written; defines are compile-time macros and select a separate build; expect is the verdict the run must get.",
  "tests": [
    {"name": "apb_smoke_test",           "top": "tb_apb_unit",     "seeds": 1, "plusargs": [],                 "defines": [],                     "expect": "PASS"},
    {"name": "apb_rand_test",            "top": "tb_apb_unit",     "seeds": 5, "plusargs": ["+n_items=100"],   "defines": [],                     "expect": "PASS"},
    {"name": "apb_agent_pair_test",      "top": "tb_apb_unit",     "seeds": 5, "plusargs": ["+n_items=100"],   "defines": ["USE_UVM_COMPLETER"],  "expect": "PASS"},

    {"name": "bridge_smoke_test",        "top": "tb_axi4l_bridge", "seeds": 1, "plusargs": [],                 "defines": [],                     "expect": "PASS"},
    {"name": "bridge_rand_test",         "top": "tb_axi4l_bridge", "seeds": 5, "plusargs": ["+n_items=200"],   "defines": [],                     "expect": "PASS"},
    {"name": "bridge_wait_test",         "top": "tb_axi4l_bridge", "seeds": 5, "plusargs": ["+n_items=200"],   "defines": [],                     "expect": "PASS"},
    {"name": "bridge_err_test",          "top": "tb_axi4l_bridge", "seeds": 5, "plusargs": ["+n_items=200"],   "defines": [],                     "expect": "PASS"},
    {"name": "bridge_b2b_test",          "top": "tb_axi4l_bridge", "seeds": 3, "plusargs": ["+n_items=200"],   "defines": [],                     "expect": "PASS"},
    {"name": "bridge_reset_test",        "top": "tb_axi4l_bridge", "seeds": 5, "plusargs": ["+n_items=300"],   "defines": [],                     "expect": "PASS"},
    {"name": "bridge_reg_hw_reset_test", "top": "tb_axi4l_bridge", "seeds": 1, "plusargs": [],                 "defines": [],                     "expect": "PASS"},
    {"name": "bridge_reg_bitbash_test",  "top": "tb_axi4l_bridge", "seeds": 1, "plusargs": [],                 "defines": [],                     "expect": "PASS"},
    {"name": "bridge_reg_access_test",   "top": "tb_axi4l_bridge", "seeds": 2, "plusargs": [],                 "defines": [],                     "expect": "PASS"},
    {"name": "bridge_passive_apb_test",  "top": "tb_axi4l_bridge", "seeds": 2, "plusargs": ["+n_items=200"],   "defines": ["USE_RTL_COMPLETER"],  "expect": "PASS"},
    {"name": "bridge_stress_test",       "top": "tb_axi4l_bridge", "seeds": 5, "plusargs": ["+n_items=1000"],  "defines": [],                     "expect": "PASS"},

    {"name": "bridge_smoke_test",        "top": "tb_ahb_bridge",   "seeds": 1, "plusargs": [],                 "defines": [],                     "expect": "PASS"},
    {"name": "bridge_rand_test",         "top": "tb_ahb_bridge",   "seeds": 5, "plusargs": ["+n_items=200"],   "defines": [],                     "expect": "PASS"},
    {"name": "bridge_wait_test",         "top": "tb_ahb_bridge",   "seeds": 5, "plusargs": ["+n_items=200"],   "defines": [],                     "expect": "PASS"},
    {"name": "bridge_err_test",          "top": "tb_ahb_bridge",   "seeds": 5, "plusargs": ["+n_items=200"],   "defines": [],                     "expect": "PASS"},
    {"name": "bridge_b2b_test",          "top": "tb_ahb_bridge",   "seeds": 3, "plusargs": ["+n_items=200"],   "defines": [],                     "expect": "PASS"},
    {"name": "bridge_reset_test",        "top": "tb_ahb_bridge",   "seeds": 5, "plusargs": ["+n_items=300"],   "defines": [],                     "expect": "PASS"},
    {"name": "bridge_reg_hw_reset_test", "top": "tb_ahb_bridge",   "seeds": 1, "plusargs": [],                 "defines": [],                     "expect": "PASS"},
    {"name": "bridge_reg_bitbash_test",  "top": "tb_ahb_bridge",   "seeds": 1, "plusargs": [],                 "defines": [],                     "expect": "PASS"},
    {"name": "bridge_reg_access_test",   "top": "tb_ahb_bridge",   "seeds": 2, "plusargs": [],                 "defines": [],                     "expect": "PASS"},
    {"name": "bridge_passive_apb_test",  "top": "tb_ahb_bridge",   "seeds": 2, "plusargs": ["+n_items=200"],   "defines": ["USE_RTL_COMPLETER"],  "expect": "PASS"},
    {"name": "bridge_stress_test",       "top": "tb_ahb_bridge",   "seeds": 5, "plusargs": ["+n_items=1000"],  "defines": [],                     "expect": "PASS"},
    {"name": "ahb_pipeline_test",        "top": "tb_ahb_bridge",   "seeds": 5, "plusargs": ["+n_items=200"],   "defines": [],                     "expect": "PASS"}
  ]
}
```

### 3.2 `scripts/bugs.json`

One entry per macro of spec 12. The brief's six fields are `macro`, `module`, `description`, `expect_ids`, `test` and `seed`; this file adds `top`, because `bridge_smoke_test` exists on two tops and the runner must know which build to compile. `expect_ids` lists the ids of which one must appear in the failing run; an id may end in `*` to match any id with that prefix, which `BUG_APB_PSEL_NOT_RESET` uses for the scoreboard family `SB_*`. The seed is fixed so that every bug run is reproducible.

The file as the research drafted it; Phase 8 step 8.5 gives the version you type, which adds a `plusargs` field and, as spec 12 says, expects `AXI4L_SVA` alone for `BUG_AXI_RRESP_EXOKAY`:

```json
{
  "_comment": "Injected bugs of docs/architecture.md section 12. macro = the +define the RTL wraps with ifdef; module = where it lives; top and test = the build and the UVM test that must expose it; seed = a fixed seed so the result is reproducible; expect_ids = message ids, one of which must appear in a failing run (a trailing * matches any id with that prefix); description = the effect, for the matrix.",
  "bugs": [
    {"macro": "BUG_APB_PENABLE_EARLY",          "module": "apb_requester",      "top": "tb_axi4l_bridge", "test": "bridge_smoke_test", "seed": 1,
     "expect_ids": ["APB_SVA"],                            "description": "PENABLE = 1 already in SETUP"},
    {"macro": "BUG_APB_ADDR_CHANGES_IN_ACCESS", "module": "apb_requester",      "top": "tb_axi4l_bridge", "test": "bridge_smoke_test", "seed": 1,
     "expect_ids": ["APB_SVA"],                            "description": "PADDR incremented by 4 during ACCESS"},
    {"macro": "BUG_APB_IGNORE_PREADY",          "module": "apb_requester",      "top": "tb_axi4l_bridge", "test": "bridge_wait_test",  "seed": 1,
     "expect_ids": ["APB_SVA"],                            "description": "leaves ACCESS after one cycle regardless of PREADY"},
    {"macro": "BUG_APB_PSTRB_ON_READ",          "module": "apb_requester",      "top": "tb_axi4l_bridge", "test": "bridge_smoke_test", "seed": 1,
     "expect_ids": ["APB_SVA"],                            "description": "PSTRB = 4'b1111 on reads"},
    {"macro": "BUG_APB_IGNORE_PSLVERR",         "module": "apb_requester",      "top": "tb_axi4l_bridge", "test": "bridge_err_test",   "seed": 1,
     "expect_ids": ["SB_RESP_MISMATCH"],                   "description": "rsp_slverr always 0"},
    {"macro": "BUG_APB_UNALIGNED_PADDR",        "module": "apb_requester",      "top": "tb_ahb_bridge",   "test": "ahb_pipeline_test", "seed": 1,
     "expect_ids": ["APB_SVA"],                            "description": "PADDR[1:0] passed through"},
    {"macro": "BUG_APB_PSEL_NOT_RESET",         "module": "apb_requester",      "top": "tb_axi4l_bridge", "test": "bridge_reset_test", "seed": 1,
     "expect_ids": ["APB_SVA", "SB_*"],                    "description": "state register not reset"},

    {"macro": "BUG_AXI_BVALID_DROP",            "module": "axi4l_to_apb_bridge", "top": "tb_axi4l_bridge", "test": "bridge_wait_test",  "seed": 1,
     "expect_ids": ["AXI4L_SVA"],                          "description": "BVALID dropped after one cycle without BREADY"},
    {"macro": "BUG_AXI_RDATA_UNSTABLE",         "module": "axi4l_to_apb_bridge", "top": "tb_axi4l_bridge", "test": "bridge_wait_test",  "seed": 1,
     "expect_ids": ["AXI4L_SVA"],                          "description": "RDATA changes while RVALID && !RREADY"},
    {"macro": "BUG_AXI_B_BEFORE_W",             "module": "axi4l_to_apb_bridge", "top": "tb_axi4l_bridge", "test": "bridge_rand_test",  "seed": 1,
     "expect_ids": ["AXI4L_SVA"],                          "description": "write starts when AW alone is captured"},
    {"macro": "BUG_AXI_RRESP_EXOKAY",           "module": "axi4l_to_apb_bridge", "top": "tb_axi4l_bridge", "test": "bridge_err_test",   "seed": 1,
     "expect_ids": ["AXI4L_SVA", "SB_RESP_MISMATCH"],      "description": "RRESP = 2'b01 on error"},
    {"macro": "BUG_AXI_VALID_IN_RESET",         "module": "axi4l_to_apb_bridge", "top": "tb_axi4l_bridge", "test": "bridge_reset_test", "seed": 1,
     "expect_ids": ["AXI4L_SVA"],                          "description": "BVALID/RVALID not cleared by reset"},
    {"macro": "BUG_AXI_STRB_ALL_ONES",          "module": "axi4l_to_apb_bridge", "top": "tb_axi4l_bridge", "test": "bridge_rand_test",  "seed": 1,
     "expect_ids": ["SB_FIELD_MISMATCH", "SB_REF_MEM_MISMATCH"], "description": "req_strb = 4'b1111"},

    {"macro": "BUG_AHB_ERROR_ONE_CYCLE",        "module": "ahb_to_apb_bridge",  "top": "tb_ahb_bridge",   "test": "bridge_err_test",   "seed": 1,
     "expect_ids": ["AHB_SVA"],                            "description": "ERR1 skipped"},
    {"macro": "BUG_AHB_NO_HREADY_QUAL",         "module": "ahb_to_apb_bridge",  "top": "tb_ahb_bridge",   "test": "ahb_pipeline_test", "seed": 1,
     "expect_ids": ["AHB_SVA", "SB_EXTRA_APB"],            "description": "capture ignores HREADY and the bridge's own state (free)"},
    {"macro": "BUG_AHB_IDLE_STALL",             "module": "ahb_to_apb_bridge",  "top": "tb_ahb_bridge",   "test": "bridge_rand_test",  "seed": 1,
     "expect_ids": ["AHB_SVA", "SB_EXTRA_APB"],            "description": "IDLE transfers captured like NONSEQ"},
    {"macro": "BUG_AHB_EARLY_READYOUT",         "module": "ahb_to_apb_bridge",  "top": "tb_ahb_bridge",   "test": "bridge_smoke_test", "seed": 1,
     "expect_ids": ["SB_RDATA_MISMATCH"],                  "description": "HREADYOUT = 1 in WAIT before rsp_valid"},
    {"macro": "BUG_AHB_PSTRB_IGNORES_HADDR",    "module": "ahb_to_apb_bridge",  "top": "tb_ahb_bridge",   "test": "ahb_pipeline_test", "seed": 1,
     "expect_ids": ["SB_FIELD_MISMATCH"],                  "description": "req_strb = 4'b1111 for every write"},
    {"macro": "BUG_AHB_READYOUT_LOW_IN_RESET",  "module": "ahb_to_apb_bridge",  "top": "tb_ahb_bridge",   "test": "bridge_smoke_test", "seed": 1,
     "expect_ids": ["AHB_SVA"],                            "description": "HREADYOUT = 0 in reset"}
  ]
}
```

The `description` column is the spec's "Effect" column; it appears in `reports/bug_matrix.md` so the table reads on its own.

---

## 4. How `regress.py` is designed

### 4.1 Directories and files

Everything follows spec 3.2. `sim/` is ignored by git; `reports/` is committed.

| Path | Content |
|------|---------|
| `sim/build/<key>/` | one Verilator build; `V<top>` is the executable, `build.log` the build output |
| `sim/runs/<top>/<test>/seed_<N>/` | one simulation: `cmd.txt` (the exact command), `sim.log`, `result.json`, and `coverage.dat` when built with coverage |
| `sim/runs/bugs/<macro>/<test>/seed_<N>/` | one bug-injection run; a separate tree so that it never collides with the golden run of the same seed and never enters a coverage merge |
| `sim/runs/results.json`, `sim/runs/regress.log` | machine-readable results of the last regression and the runner's own log |
| `reports/regression_summary.md` | the table with one row per run and a re-run command |
| `reports/bug_matrix.md` | the result of `--bugs` |
| `reports/merged.dat`, `reports/merged_<top>.dat` | merged coverage, over all tops and per top |
| `reports/coverage_summary.md` | written by `cov_report.py` |

The **key** of a build is the top, then `_<DEFINE>` for each define, then `_cov` when coverage is on, the same order as the Makefile's `BUILD_KEY`: `tb_axi4l_bridge`, `tb_axi4l_bridge_cov`, `tb_axi4l_bridge_USE_RTL_COMPLETER`, `tb_axi4l_bridge_USE_RTL_COMPLETER_cov`, `tb_ahb_bridge_BUG_AHB_IDLE_STALL`. Two entries with the same key share one build.

### 4.2 Building through the Makefile

Spec 13.8 gives the Verilator command line and says the Makefile owns it, so the runner never spells out `verilator` itself. It calls the Makefile at the repository root:

```bash
make compile TOP=tb_axi4l_bridge KEY=tb_axi4l_bridge_cov DEFINES= COV=1
```

| Variable | Value the runner passes | The Makefile uses it for |
|----------|-------------------------|--------------------------|
| `TOP` | the top module | `--top-module $(TOP)` and `-f flist/$(TOP).f` |
| `KEY` | the build key | `--Mdir sim/build/$(KEY)` |
| `DEFINES` | `+define+A +define+B`, or empty | appended to the command |
| `COV` | `1` or `0` | adds `--coverage-user` when 1 |

This is the contract between the runner and the Makefile that the toolchain note defines. If that Makefile spells a variable differently, change the one list in the runner's `build()` function and nothing else. The runner then expects the executable at `sim/build/<key>/V<top>`, which is where Verilator's `--Mdir` and the default executable name put it.

Builds run one after another because `-j 0` already uses every core for the C++ compile. A UVM build takes minutes (how many is UNVERIFIED in the research; measure your first one). The build has its own limit of 3600 seconds.

### 4.3 Running one simulation

Spec 13.9 gives the run command. The runner executes it inside the run directory:

```bash
sim/build/tb_axi4l_bridge/Vtb_axi4l_bridge +UVM_TESTNAME=bridge_smoke_test +verilator+seed+7 +n_items=200
```

With `--cov` it appends `+verilator+coverage+file+<run directory>/coverage.dat` with the full path, so the file lands in the run directory whatever the current directory is (the plusarg and its default name are VERIFIED in the Verilator manual). The run directory exists before the model starts, which matters because it is UNVERIFIED whether the model would create a missing directory. `+WAVES` and `+UVM_VERBOSITY=UVM_HIGH` can be added through `plusargs`.

Every simulation has a wall-clock limit, 1800 seconds unless `--timeout` says otherwise. A run that hits it gets the verdict `TIMEOUT` and an empty or partial `sim.log`.

### 4.4 Judging a run

Five regular expressions read `sim.log`. All formats are VERIFIED in the UVM source and the Verilator source unless noted.

| Name | Pattern | Matches |
|------|---------|---------|
| `RE_COUNT` | `^UVM_(ERROR\|FATAL)\s*:\s*(\d+)\s*$` with `re.M` | the two summary lines, printed by UVM as `%s :%5d`, for example `UVM_ERROR :    0` |
| `RE_MSG` | `^UVM_(?:ERROR\|FATAL)\s[^:]` | one message line, never a summary line (2.8) |
| `RE_ID` | `\[([^\]]+)\]` | the first `[ID]` on a message line, for example `APB_SVA` or `SB_RESP_MISMATCH` |
| `RE_BANNER` | `^=== TEST (PASSED\|FAILED) ===$` with `re.M` | the banner the base test prints in `report_phase` (spec 8.9) |
| `RE_SIMERR` | `%Error` | a Verilator run-time error anywhere on a line; failed assertions print as `[time] %Error: file:line: Assertion failed in ...`, so the pattern is not anchored |

`parse_log` returns a dict: whether both summary counts were found, the two counts, the number of message lines, the list of distinct ids, the number of `%Error` lines, and the banner word. `verdict` turns that into one word:

- `TIMEOUT` when the wall-clock limit killed the run;
- `PASS` only when the summary was found, both counts are 0, there is no `UVM_ERROR` or `UVM_FATAL` message line, there is no `%Error` line, and the banner says `PASSED` (spec 8.9);
- `FAIL` otherwise, including a log with no summary at all, which means the simulation died early.

The exit status of the simulator is read but never used for the verdict.

### 4.5 Reports and exit status

After the runs, `regress.py` writes `reports/regression_summary.md` with one row per run: verdict, top, test, seed, both counts, seconds, and a re-run command such as `python3 scripts/regress.py --top tb_ahb_bridge --test bridge_err_test --seed 2112230387`. The same rows go to `sim/runs/results.json` for programs. Each run directory also holds `cmd.txt` with the exact simulator command, to be pasted from inside that directory.

The script's own exit status follows the shell convention that zero is success and anything else is failure (VERIFIED, Python documentation): 0 when every run got its expected verdict, 1 when any did not, 2 when the runner could not even start properly, for example when no entry matched or a build failed. `echo $?` right after a command prints the status of that command.

### 4.6 Bug mode

`--bugs` runs every entry of `scripts/bugs.json`; `--bug MACRO` runs one. The steps are:

1. For each macro, look for a real `` `ifdef <macro> `` in `rtl/*.sv`. A comment that only mentions the name does not count. Missing: `CONFIG_ERROR`.
2. **Golden gate.** Build each needed top without any macro and run each bug's (top, test, seed). If any golden run is not `PASS`, stop with exit status 2: a bug matrix measured on a failing baseline means nothing.
3. Build each bug once with `DEFINES=+define+<macro>` on top of the test's own defines. A failed build: `CONFIG_ERROR`.
4. Run every bug run in the pool, in `sim/runs/bugs/<macro>/<test>/seed_<N>/`.
5. Classify each run: `CAUGHT_BY_EXPECTED` when the run failed and one id of `expect_ids` appears among the ids of its `UVM_ERROR` and `UVM_FATAL` lines; `CAUGHT_BY_OTHER` when it failed without any of them, which includes a `TIMEOUT`; `MISSED` when it passed.
6. Write `reports/bug_matrix.md`, one row per macro with the ids seen, and exit 1 unless every bug is `CAUGHT_BY_EXPECTED`.

A `MISSED` bug is a finding about the testbench, not about the runner: add the missing check or stimulus, then run `--bug` for that macro again. `CAUGHT_BY_OTHER` means a checker fired that the spec table did not predict; read the log, then either fix the checker that should have fired first or correct `expect_ids` with a reason in the commit message.

### 4.7 Coverage mode

`--cov` changes three things. The build gets `COV=1`, so the Makefile adds `--coverage-user` (spec 13.8), and the key gets `_cov`. Every run gets `+verilator+coverage+file+.../coverage.dat`. After the runs, `verilator_coverage --write` sums the files point by point into `reports/merged.dat`, and separately into `reports/merged_<top>.dat` per top, because spec 11 closes coverage separately for each top and two tops' copies of `cg_apb` would otherwise be added into one row. Then `cov_report.py` runs (section 6).

Three facts to keep in mind, all VERIFIED in the Verilator sources: a model writes `coverage.dat` only when the test completes, so a `TIMEOUT` run or a `$fatal` run leaves none and the runner warns about every missing file; `verilator_coverage --write` prints no summary unless `--report` is also given, so a silent merge is a successful merge; and the merge sums points with identical names, so merging the same run twice doubles its counts, which is why the runner merges only the runs of the current invocation, never a `glob` over old directories.

Bug runs are never merged (spec 12). The runner refuses `--cov` together with `--bugs` or `--bug`.

One item is UNVERIFIED: whether `--coverage-user` alone compiles the covergroup bin registration (the manual says `--coverage` or `--coverage-user` enables covergroup coverage, and the research expects yes). Check it on your first coverage run:

```bash
grep -a -c v_covergroup sim/runs/tb_apb_unit/apb_rand_test/seed_*/coverage.dat
```

A count of zero in every file means the build option is wrong; the fix belongs in the Makefile's `COV` branch, not in the runner, and it is a spec deviation to record.

---

## 5. `scripts/regress.py`, complete

About 350 lines, in eight numbered sections. Read the comments as you type; they say why each line is there. The functions you will come back to most are `parse_log` and `verdict` in section 1, `build` in section 3, whose command list is the Makefile contract of 4.2, and `classify` in section 7.

```python
#!/usr/bin/env python3
"""regress.py: the regression runner of amba-bridge-uvm-vip.

Builds once per configuration (make compile), runs every (test, seed) in its own
directory, judges each run from its sim.log alone, and writes the reports.
    python3 scripts/regress.py                              # the whole testlist
    python3 scripts/regress.py --top tb_ahb_bridge --test bridge_err_test --seed 7
    python3 scripts/regress.py --cov --jobs 4               # with coverage merge
    python3 scripts/regress.py --bugs                       # bug-injection matrix
Standard library only; Python 3.9 and newer; start it from any directory.
"""
from __future__ import annotations

import argparse
import fnmatch
import json
import logging
import os
import random
import re
import signal
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path
from typing import List, Optional

ROOT = Path(__file__).resolve().parent.parent          # the repository root
TESTLIST = ROOT / "scripts" / "testlist.json"
BUGLIST = ROOT / "scripts" / "bugs.json"
BUILD = ROOT / "sim" / "build"
RUNS = ROOT / "sim" / "runs"
REPORTS = ROOT / "reports"
BUILD_TIMEOUT_S = 3600                                 # a UVM build takes minutes

log = logging.getLogger("regress")

# ------------------------------------------------------------------ 1. the log
RE_COUNT = re.compile(r"^UVM_(ERROR|FATAL)\s*:\s*(\d+)\s*$", re.M)  # summary lines
RE_MSG = re.compile(r"^UVM_(?:ERROR|FATAL)\s[^:]")      # message lines; [^:] rejects "UVM_ERROR :"
RE_ID = re.compile(r"\[([^\]]+)\]")                     # the [ID] of a message line
RE_BANNER = re.compile(r"^=== TEST (PASSED|FAILED) ===$", re.M)
RE_SIMERR = re.compile(r"%Error")                       # Verilator run-time errors


def parse_log(text: str) -> dict:
    """Extract the facts from one sim.log. No files, no side effects: easy to test."""
    counts = {sev: int(n) for sev, n in RE_COUNT.findall(text)}
    ids: List[str] = []
    msg_count = 0
    for line in text.splitlines():
        if RE_MSG.match(line):
            msg_count += 1
            found = RE_ID.search(line)
            if found and found.group(1) not in ids:
                ids.append(found.group(1))
    banner = RE_BANNER.search(text)
    return {"summary_found": "ERROR" in counts and "FATAL" in counts,
            "uvm_error": counts.get("ERROR", 0), "uvm_fatal": counts.get("FATAL", 0),
            "msg_count": msg_count, "ids": ids,
            "sim_errors": len(RE_SIMERR.findall(text)),
            "banner": banner.group(1) if banner else None}


def verdict(p: dict, timed_out: bool) -> str:
    """PASS, FAIL or TIMEOUT, from the parsed log only. Exit codes are never used."""
    if timed_out:
        return "TIMEOUT"
    clean = (p["summary_found"] and p["uvm_error"] == 0 and p["uvm_fatal"] == 0
             and p["msg_count"] == 0 and p["sim_errors"] == 0 and p["banner"] == "PASSED")
    return "PASS" if clean else "FAIL"


# ------------------------------------------------------- 2. running a command
def run_logged(cmd: List[str], cwd: Path, logfile: Path, timeout_s: int) -> Optional[int]:
    """Run cmd with all its output in logfile. Returns the exit status, or None
    when the wall-clock limit killed it. start_new_session puts the child in its
    own process group, so killpg also kills whatever the child started."""
    with open(logfile, "w") as f:
        proc = subprocess.Popen(cmd, cwd=str(cwd), stdout=f, stderr=subprocess.STDOUT,
                                start_new_session=True)
        try:
            return proc.wait(timeout=timeout_s)   # safe: output goes to a file, not a pipe
        except subprocess.TimeoutExpired:
            os.killpg(proc.pid, signal.SIGKILL)
            proc.wait()
            return None


# ------------------------------------------------------------------ 3. builds
def build_key(top: str, defines: List[str], cov: bool) -> str:
    """One build per (top, defines, coverage). The key names sim/build/<key>/."""
    return top + "".join("_" + d for d in defines) + ("_cov" if cov else "")


def binary(top: str, key: str) -> Path:
    return BUILD / key / f"V{top}"


def build(top: str, defines: List[str], cov: bool, dry: bool) -> bool:
    """Call 'make compile'. The Makefile owns the verilator command line."""
    key = build_key(top, defines, cov)
    cmd = ["make", "compile", f"TOP={top}", f"KEY={key}",
           "DEFINES=" + " ".join(f"+define+{d}" for d in defines), f"COV={int(cov)}"]
    log.info("BUILD %s", " ".join(cmd))
    if dry:
        return True
    (BUILD / key).mkdir(parents=True, exist_ok=True)
    rc = run_logged(cmd, ROOT, BUILD / key / "build.log", BUILD_TIMEOUT_S)
    if rc != 0 or not binary(top, key).exists():
        log.error("build %s failed; read %s", key, BUILD / key / "build.log")
        return False
    return True


# -------------------------------------------------------------------- 4. runs
def load_tests() -> List[dict]:
    return json.loads(TESTLIST.read_text())["tests"]


def make_job(t: dict, seed: int, cov: bool, rdir: Path, rerun: str) -> dict:
    """Everything one simulation needs, as plain values (they go into results.json)."""
    defines = t.get("defines", [])
    return {"top": t["top"], "test": t["name"], "seed": seed, "defines": defines,
            "plusargs": t.get("plusargs", []), "expect": t.get("expect", "PASS"),
            "key": build_key(t["top"], defines, cov), "rdir": str(rdir), "rerun": rerun}


def run_one(job: dict, timeout_s: int, cov: bool, dry: bool) -> dict:
    """Run one (test, seed) inside its own directory and judge it."""
    rdir = Path(job["rdir"])
    rdir.mkdir(parents=True, exist_ok=True)
    cmd = [str(binary(job["top"], job["key"])), f"+UVM_TESTNAME={job['test']}",
           f"+verilator+seed+{job['seed']}", *job["plusargs"]]
    if cov:
        cmd.append(f"+verilator+coverage+file+{rdir / 'coverage.dat'}")
    (rdir / "cmd.txt").write_text(" ".join(cmd) + "\n")
    res = dict(job, verdict="DRY", ids=[], secs=0.0)
    if dry:
        log.info("RUN %s", " ".join(cmd))
        return res
    t0 = time.time()
    rc = run_logged(cmd, rdir, rdir / "sim.log", timeout_s)
    res.update(parse_log((rdir / "sim.log").read_text(errors="replace")))
    res["verdict"] = verdict(res, rc is None)
    res["secs"] = round(time.time() - t0, 1)
    (rdir / "result.json").write_text(json.dumps(res, indent=2))
    return res


def run_all(jobs: List[dict], args) -> List[dict]:
    """Run the jobs --jobs at a time; print each verdict as soon as it is known."""
    results = []
    with ThreadPoolExecutor(max_workers=args.jobs) as pool:
        futures = [pool.submit(run_one, j, args.timeout, args.cov, args.dry_run) for j in jobs]
        for fut in as_completed(futures):
            r = fut.result()
            results.append(r)
            log.info("%-8s %-16s %-26s seed=%-10d %6.1fs", r["verdict"], r["top"],
                     r["test"], r["seed"], r["secs"])
    return sorted(results, key=lambda r: (r["top"], r["test"], r["seed"]))


# ----------------------------------------------------------------- 5. reports
def write_regression_reports(results: List[dict], cov: bool) -> List[dict]:
    """reports/regression_summary.md and sim/runs/results.json. Returns the bad runs."""
    bad = [r for r in results if r["verdict"] != r["expect"]]
    rows = ["| Verdict | Top | Test | Seed | UVM_ERROR | UVM_FATAL | Seconds | Re-run |",
            "|---|---|---|---|---|---|---|---|"]
    for r in results:
        rows.append(f"| {r['verdict']} | {r['top']} | {r['test']} | {r['seed']} | "
                    f"{r.get('uvm_error', '')} | {r.get('uvm_fatal', '')} | {r['secs']} | "
                    f"`{r['rerun']}` |")
    head = (f"# Regression summary\n\n{len(results)} runs, {len(results) - len(bad)} as expected, "
            f"{len(bad)} not. Coverage {'on' if cov else 'off'}. "
            f"Written by scripts/regress.py on {time.strftime('%Y-%m-%d %H:%M')}.\n\n")
    REPORTS.mkdir(exist_ok=True)
    (REPORTS / "regression_summary.md").write_text(head + "\n".join(rows) + "\n")
    (RUNS / "results.json").write_text(json.dumps(results, indent=2))
    return bad


def merge_coverage(results: List[dict]) -> None:
    """reports/merged.dat over all runs and reports/merged_<top>.dat per top, then
    cov_report.py. Only the runs of this invocation are merged, never bug runs."""
    groups = {"merged.dat": results}
    for r in results:
        groups.setdefault(f"merged_{r['top']}.dat", []).append(r)
    REPORTS.mkdir(exist_ok=True)
    for name, group in groups.items():
        dats = [Path(r["rdir"]) / "coverage.dat" for r in group]
        for d in dats:
            if not d.exists():        # the model writes it only at normal completion
                log.warning("no coverage.dat in %s", d.parent)
        have = [str(d) for d in dats if d.exists()]
        if not have:
            log.error("nothing to merge into %s", name)
            continue
        cmd = ["verilator_coverage", "--write", str(REPORTS / name), *have]
        try:
            subprocess.run(cmd, cwd=str(ROOT), check=True)
        except (OSError, subprocess.CalledProcessError) as exc:
            log.error("coverage merge failed: %s", exc)
            return
    subprocess.run([sys.executable, str(ROOT / "scripts" / "cov_report.py")], cwd=str(ROOT))


# -------------------------------------------------------- 6. regression mode
def regression_mode(args) -> int:
    tests = [t for t in load_tests()
             if (not args.test or t["name"] == args.test) and (not args.top or t["top"] == args.top)]
    if not tests:
        log.error("no entry of %s matches", TESTLIST)
        return 2
    jobs = []
    for t in tests:
        seeds = t.get("seeds", 1)
        if args.seed is not None:
            seeds = [args.seed]
        elif args.seeds:
            seeds = args.seeds
        if isinstance(seeds, int):    # a count: draw that many seeds (never 0: 0 means random)
            seeds = [random.randrange(1, 2**31 - 1) for _ in range(seeds)]
        for s in seeds:
            rerun = (f"python3 scripts/regress.py --top {t['top']} --test {t['name']} --seed {s}"
                     + (" --cov" if args.cov else ""))
            jobs.append(make_job(t, s, args.cov, RUNS / t["top"] / t["name"] / f"seed_{s}", rerun))
    for top, defines in sorted({(t["top"], tuple(t.get("defines", []))) for t in tests}):
        if not build(top, list(defines), args.cov, args.dry_run):
            return 2                  # nothing to run without a binary
    results = run_all(jobs, args)
    if args.dry_run:
        return 0
    bad = write_regression_reports(results, args.cov)
    if args.cov:
        merge_coverage(results)
    log.info("%d runs, %d not as expected; see %s", len(results), len(bad),
             REPORTS / "regression_summary.md")
    return 1 if bad else 0


# --------------------------------------------------------------- 7. bug mode
def classify(r: dict, expect_ids: List[str]) -> str:
    """Spec section 12: a bug counts as caught only when the run fails for an expected id."""
    if r["verdict"] == "PASS":
        return "MISSED"
    if any(fnmatch.fnmatchcase(i, pat) for i in r["ids"] for pat in expect_ids):
        return "CAUGHT_BY_EXPECTED"
    return "CAUGHT_BY_OTHER"


def bug_mode(args) -> int:
    bugs = json.loads(BUGLIST.read_text())["bugs"]
    if args.bug:
        bugs = [b for b in bugs if b["macro"] == args.bug]
    if not bugs:
        log.error("no entry of %s matches", BUGLIST)
        return 2
    tests = {(t["top"], t["name"]): t for t in load_tests()}
    rtl_text = "\n".join(p.read_text() for p in (ROOT / "rtl").glob("*.sv"))
    status = {}                       # macro -> (result, detail)
    todo = []
    for b in bugs:                    # a comment that only names the macro does not count
        if not re.search(r"`ifdef\s+" + re.escape(b["macro"]) + r"\b", rtl_text):
            status[b["macro"]] = ("CONFIG_ERROR", "no `ifdef of the macro in rtl/*.sv")
        elif (b["top"], b["test"]) not in tests:
            status[b["macro"]] = ("CONFIG_ERROR", "test is not in testlist.json for this top")
        else:
            todo.append(b)
    # Golden gate: the same (top, test, seed) must pass without the macro first.
    golden = {}
    for b in todo:
        golden[(b["top"], b["test"], b["seed"])] = make_job(
            tests[(b["top"], b["test"])], b["seed"], False,
            RUNS / b["top"] / b["test"] / f"seed_{b['seed']}",
            f"python3 scripts/regress.py --top {b['top']} --test {b['test']} --seed {b['seed']}")
    for top, defines in sorted({(j["top"], tuple(j["defines"])) for j in golden.values()}):
        if not build(top, list(defines), False, args.dry_run):
            return 2
    failed = [r for r in run_all(list(golden.values()), args) if r["verdict"] not in ("PASS", "DRY")]
    if failed:
        for r in failed:
            log.error("golden run failed: %s %s seed %d (%s)", r["top"], r["test"], r["seed"], r["rdir"])
        log.error("fix the golden regression before measuring bugs")
        return 2
    # One build per macro, then all bug runs in the pool.
    jobs = []
    for b in todo:
        t = tests[(b["top"], b["test"])]
        defines = t.get("defines", []) + [b["macro"]]
        if not build(b["top"], defines, False, args.dry_run):
            status[b["macro"]] = ("CONFIG_ERROR", f"build failed, see sim/build/{build_key(b['top'], defines, False)}/build.log")
            continue
        job = make_job(dict(t, defines=defines), b["seed"], False,
                       RUNS / "bugs" / b["macro"] / b["test"] / f"seed_{b['seed']}",
                       f"python3 scripts/regress.py --bug {b['macro']}")
        jobs.append(dict(job, macro=b["macro"]))
    results = {r["macro"]: r for r in run_all(jobs, args)}
    if args.dry_run:
        return 0
    rows = ["| Macro | Module | Test | Seed | Result | Ids seen | Expected ids | Effect | Re-run |",
            "|---|---|---|---|---|---|---|---|---|"]
    for b in bugs:
        r = results.get(b["macro"])
        if r:
            status[b["macro"]] = (classify(r, b["expect_ids"]), ", ".join(r["ids"]) or f"none ({r['verdict']})")
        result, detail = status[b["macro"]]
        rows.append(f"| {b['macro']} | {b['module']} | {b['test']} | {b['seed']} | {result} | {detail} | "
                    f"{', '.join(b['expect_ids'])} | {b['description']} | `{r['rerun'] if r else ''}` |")
    caught = sum(1 for result, _ in status.values() if result == "CAUGHT_BY_EXPECTED")
    REPORTS.mkdir(exist_ok=True)
    (REPORTS / "bug_matrix.md").write_text(
        f"# Bug matrix\n\n{caught} of {len(bugs)} injected bugs caught by the expected checker. "
        f"Written by scripts/regress.py on {time.strftime('%Y-%m-%d %H:%M')}.\n\n" + "\n".join(rows) + "\n")
    log.info("%d of %d bugs CAUGHT_BY_EXPECTED; see %s", caught, len(bugs), REPORTS / "bug_matrix.md")
    return 0 if caught == len(bugs) else 1


# -------------------------------------------------------------------- 8. main
def main(argv: Optional[List[str]] = None) -> int:
    ap = argparse.ArgumentParser(description="Regression runner for amba-bridge-uvm-vip (Verilator)")
    ap.add_argument("--test", help="only testlist entries with this UVM test name")
    ap.add_argument("--top", help="only testlist entries with this top module")
    ap.add_argument("--seed", type=int, help="run exactly this seed (reproduce a failure)")
    ap.add_argument("--seeds", type=int, help="draw this many random seeds per entry")
    ap.add_argument("--jobs", type=int, default=os.cpu_count() or 2, help="parallel simulations")
    ap.add_argument("--timeout", type=int, default=1800, help="wall-clock seconds per simulation")
    ap.add_argument("--cov", action="store_true", help="build with coverage and merge it afterwards")
    ap.add_argument("--bugs", action="store_true", help="bug-injection mode over scripts/bugs.json")
    ap.add_argument("--bug", metavar="MACRO", help="bug-injection mode for one macro only")
    ap.add_argument("--dry-run", action="store_true", help="print a BUILD line per build and a RUN line per run, verdict DRY, and run nothing")
    args = ap.parse_args(argv)
    RUNS.mkdir(parents=True, exist_ok=True)
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s",
                        datefmt="%H:%M:%S", handlers=[logging.FileHandler(str(RUNS / "regress.log")),
                                                      logging.StreamHandler()])
    if args.bugs or args.bug:
        if args.cov:
            log.error("coverage from bug runs is never merged (spec section 12); drop --cov")
            return 2
        return bug_mode(args)
    return regression_mode(args)


if __name__ == "__main__":
    sys.exit(main())
```

Where to change what:

- a new Makefile variable name: the `cmd` list in `build()`;
- a new field in `testlist.json`: `make_job()` and the place in `regression_mode()` that reads `seeds`;
- a new verdict rule: `verdict()`, and then a test in section 7;
- a new report column: `write_regression_reports()` or the `rows` loop in `bug_mode()`.

The script never trusts the exit code of a simulation. The only exit status it looks at is `make`'s, and even then it also checks that `V<top>` exists.

---

## 6. `scripts/cov_report.py`

### 6.1 The coverage.dat format

`verilator_coverage --write` produces a text file in Verilator's own format (the line layout and the `%XX` escaping are VERIFIED in `verilated_cov.cpp` and `VlcTop.cpp`; the one-letter key names of the covergroup records are UNVERIFIED by execution, which is why Phase 7 step 7.2 looks at one raw record before you type `cov_report.py`):

- The first line is `# SystemC::Coverage-3`. Lines starting with `#` are skipped.
- Every other line is one coverage point: `C '<name>' <count>`. The count follows the last quote-space pair on the line.
- The name is a sequence of fields. Each field is the byte `0x01`, a key, the byte `0x02`, a value. These two bytes are not printable, so the file must be opened with `encoding="latin-1"` in Python and read with `grep -a` in the shell, and never re-saved by an editor.
- Inside a value, the percent sign, the double quote and non-printing characters are written as `%` plus two upper-case hexadecimal digits.

The keys the report needs:

| Key | Meaning | Example |
|-----|---------|---------|
| `page` | the kind and the design unit | `v_covergroup/<covergroup type>` for a covergroup bin, `v_user/<module>` for a cover property |
| `h` | the hierarchy | for a bin: `<covergroup type>.<coverpoint or cross>.<bin>`; for a cover property: the instance path of the checker |
| `B` | the bin name | `zero`, `b0011`, or `<read,ok>` for an automatic cross bin |
| `Bt` | the bin type, present only for `ignore`, `illegal` or `default` bins | skip every point that has it: these bins are never in the totals |
| `C` | `1` on cross bins | tells a cross from a coverpoint |
| `s` | `option.at_least`, absent when 1 | a bin is hit when `count >= s` |
| `w` | `option.weight`, absent when 1 | used for the covergroup percentage |
| `o` | the comment: the cover property's label | `c_apb_back_to_back` |

The covergroup type name is the string Verilator uses in `page` and `h`. The research expects `apb_pkg::apb_coverage::cg_apb` for `cg_apb` inside class `apb_coverage` in package `apb_pkg`, but this is UNVERIFIED by execution. The script prints whatever the file says, so nothing breaks if the spelling differs; look at it once with:

```bash
grep -a v_covergroup reports/merged.dat | head -3
```

### 6.2 The script

`cov_report.py` reads `reports/merged.dat` and every `reports/merged_<top>.dat`, or the files named on its command line, and writes `reports/coverage_summary.md` with, per file, one table of covergroups and one table of cover properties. The whole-covergroup row shows the bin sums and the percentage that `verilator_coverage` would print, which is the weighted average of the items' percentages and not hits over total (VERIFIED in `VlcTop.cpp`). That difference is why the brief asks for bins hit over bins total per coverpoint and cross: those are the numbers a reader can check by hand.

```python
#!/usr/bin/env python3
"""cov_report.py: functional coverage tables from Verilator coverage data.

Reads reports/merged.dat and every reports/merged_<top>.dat (or the files named
on the command line) and writes reports/coverage_summary.md.

    python3 scripts/cov_report.py
    python3 scripts/cov_report.py reports/merged_tb_ahb_bridge.dat

Cross-check every number against the tool itself:
    verilator_coverage --filter-type covergroup --report hier reports/merged.dat

Standard library only; Python 3.9 and newer.
"""
from __future__ import annotations

import os
import re
import sys
from collections import defaultdict
from pathlib import Path
from typing import Dict, List, Tuple

ROOT = Path(__file__).resolve().parent.parent
REPORTS = ROOT / "reports"
PCT = re.compile(r"%([0-9A-F]{2})")

Point = Tuple[Dict[str, str], int]          # (keys, count)


def unescape(text: str) -> str:
    """Verilator writes %, the double quote and non-printing bytes as %XX."""
    return PCT.sub(lambda m: chr(int(m.group(1), 16)), text)


def read_dat(path: Path) -> List[Point]:
    """One (keys, count) per data line. A line is: C '<name>' <count>. The name is
    a list of fields, each: byte 0x01, key, byte 0x02, value. latin-1 keeps every
    byte as it is, so the two separators survive the read."""
    points = []
    with open(path, encoding="latin-1") as fh:
        for raw in fh:
            line = raw.rstrip("\n")
            if not line.startswith("C '"):          # the header starts with '#'
                continue
            cut = line.rfind("' ")                  # the count follows the LAST quote-space
            name, count = line[3:cut], int(line[cut + 2:])
            keys = {}
            for field in name.split("\x01"):
                if field:
                    key, _, value = field.partition("\x02")
                    keys[key] = unescape(value)
            points.append((keys, count))
    return points


def covergroup_rows(points: List[Point]) -> List[tuple]:
    """(group, item, kind, hit, total, percent) per coverpoint and cross, then one
    row per covergroup. Mirrors verilator_coverage: bins with a Bt key
    (ignore_bins) are skipped; a bin is hit when count >= thresh (key s, default 1);
    the covergroup percent is the weight-averaged item percent, not hit/total."""
    table = defaultdict(lambda: defaultdict(dict))  # group -> item -> bin -> (count, thresh, weight)
    kinds = {}
    for keys, count in points:
        page = keys.get("page", "")
        if not page.startswith("v_covergroup/") or keys.get("Bt"):
            continue
        group = page[len("v_covergroup/"):]
        hier, bin_name = keys.get("h", ""), keys.get("B", "")
        if bin_name and hier.endswith("." + bin_name):
            item = hier[: -(len(bin_name) + 1)]
        else:
            item, _, bin_name = hier.rpartition(".")
        thresh, weight = int(keys.get("s", "1")), int(keys.get("w", "1"))
        old = table[group][item].get(bin_name)
        if old:                                     # same bin twice: add the counts
            count, thresh, weight = count + old[0], max(thresh, old[1]), max(weight, old[2])
        table[group][item][bin_name] = (count, thresh, weight)
        kinds[item] = "cross" if keys.get("C") else "coverpoint"
    rows = []
    for group, items in sorted(table.items()):
        weighted = weights = 0.0
        g_hit = g_total = 0
        for item, bins in sorted(items.items()):
            total = len(bins)
            hit = sum(1 for c, t, _ in bins.values() if c >= t)
            w = max(w for _, _, w in bins.values())
            weighted += w * 100.0 * hit / total
            weights += w
            g_hit, g_total = g_hit + hit, g_total + total
            short = item[len(group) + 1:] if item.startswith(group + ".") else item
            rows.append((group, short, kinds[item], hit, total, 100.0 * hit / total))
        rows.append((group, "(whole covergroup)", "weighted", g_hit, g_total,
                     weighted / weights if weights else 0.0))
    return rows


def cover_property_rows(points: List[Point]) -> List[tuple]:
    """(checker module, label, instance, count) for every cover property."""
    rows = []
    for keys, count in points:
        page = keys.get("page", "")
        if page.startswith("v_user/"):
            rows.append((page[len("v_user/"):], keys.get("o", ""), keys.get("h", ""), count))
    return sorted(rows)


def section(path: Path) -> str:
    points = read_dat(path)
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
    out += ["", "Cross-check:", "", "```bash",
            f"verilator_coverage --filter-type covergroup --report hier {rel}", "```", ""]
    return "\n".join(out)


def main(argv: List[str]) -> int:
    files = [Path(a).resolve() for a in argv] or sorted(REPORTS.glob("merged*.dat"))
    if not files:
        print("no reports/merged*.dat; run scripts/regress.py --cov first", file=sys.stderr)
        return 2
    text = ("# Coverage summary\n\nWritten by scripts/cov_report.py from Verilator coverage "
            "data. Bins hit / bins total per coverpoint and cross; the whole-covergroup "
            "percent is the weighted average that verilator_coverage prints. Bug-injection "
            "runs are never merged into these files.\n\n" + "\n".join(section(f) for f in files))
    REPORTS.mkdir(exist_ok=True)
    (REPORTS / "coverage_summary.md").write_text(text)
    print(text)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
```

### 6.3 Cross-check

Every number in the table must agree with the tool. After a coverage regression, run from the repository root:

```bash
verilator_coverage --filter-type covergroup --report hier reports/merged.dat
```

The output is a `Covergroup Coverage Summary:` with one row per covergroup, per coverpoint or cross, and per bin, each as `<percent> (<hit>/<total>)` (layout VERIFIED in `VlcTop.cpp`). Compare the coverpoint and cross rows with the table; they must match exactly. One cosmetic difference is allowed: a coverpoint whose only bins are `ignore_bins` prints as `0.0% (0/0)` in the tool and does not appear in the script's table, because the script never sees a countable bin for it. A numeric difference means either the parser or the Verilator version differs from what this note describes, and it must be understood before the numbers are published.

For the cover properties the tool's hierarchy report lists a `user` row per instance:

```bash
verilator_coverage --filter-type user --report hier reports/merged.dat
```

Each `c_*` label of spec 8.10 should appear with a count greater than 0 in the script's table; a zero is either missing stimulus or a bin to list in `docs/coverage_plan.md` with a reason.

---

## 7. A self-test for `parse_log`

Python's `unittest` module is in the standard library, so no `pytest` is needed. A test file defines a class whose methods start with `test_`; each method sets up an input, calls the function, and asserts facts about the result. Create `scripts/test_parse_log.py`:

```python
"""Self-test of parse_log and verdict in scripts/regress.py. No pytest needed.

Run from the repository root:
    python3 -m unittest -v scripts/test_parse_log.py
"""
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))   # makes "import regress" work
import regress

PASS_LOG = """UVM_INFO @ 0: reporter [RNTST] Running test bridge_smoke_test...
checker alive: tb_axi4l_bridge.dut.u_apb_requester.u_apb_sva
=== TEST PASSED ===
--- UVM Report Summary ---

** Report counts by severity
UVM_INFO :   12
UVM_WARNING :    0
UVM_ERROR :    0
UVM_FATAL :    0
"""

ERROR_LINE = ("UVM_ERROR tb/sva/apb_sva.sv(42) @ 1500: reporter [APB_SVA] "
              "tb_axi4l_bridge.dut.u_apb_requester.u_apb_sva a_apb_setup_one_cycle: PENABLE=0\n")


class ParseLogTest(unittest.TestCase):
    def test_clean_pass(self):
        p = regress.parse_log(PASS_LOG)
        self.assertTrue(p["summary_found"])
        self.assertEqual(p["uvm_error"], 0)
        self.assertEqual(p["msg_count"], 0)         # the summary line is not a message
        self.assertEqual(p["banner"], "PASSED")
        self.assertEqual(regress.verdict(p, False), "PASS")

    def test_error_with_id(self):
        text = ERROR_LINE + PASS_LOG.replace("UVM_ERROR :    0", "UVM_ERROR :    1") \
                                    .replace("TEST PASSED", "TEST FAILED")
        p = regress.parse_log(text)
        self.assertEqual(p["uvm_error"], 1)
        self.assertEqual(p["msg_count"], 1)
        self.assertEqual(p["ids"], ["APB_SVA"])
        self.assertEqual(p["banner"], "FAILED")
        self.assertEqual(regress.verdict(p, False), "FAIL")

    def test_missing_summary_is_fail(self):
        p = regress.parse_log("the simulation died before the UVM summary\n")
        self.assertFalse(p["summary_found"])
        self.assertEqual(regress.verdict(p, False), "FAIL")

    def test_verilator_error_is_fail(self):
        text = PASS_LOG + "[1500] %Error: rtl/apb_requester.sv:10: Assertion failed in tb\n"
        p = regress.parse_log(text)
        self.assertEqual(p["sim_errors"], 1)
        self.assertEqual(regress.verdict(p, False), "FAIL")

    def test_timeout_wins(self):
        self.assertEqual(regress.verdict(regress.parse_log(""), True), "TIMEOUT")


if __name__ == "__main__":
    unittest.main()
```

Run it from the repository root:

```bash
python3 -m unittest -v scripts/test_parse_log.py
```

The expected output ends with `Ran 5 tests` and `OK`. A failing assertion prints the method name, the line, and the two values that differed. Run this file again after every change to `parse_log` or `verdict`; it takes less than a second and it is the only place where the log rules are written down twice.

The first line after the imports inserts the `scripts/` directory into Python's module search path, so that `import regress` finds `scripts/regress.py` when the test is started from the root. Importing `regress` creates a `scripts/__pycache__/` directory; add `__pycache__/` to `.gitignore`.

---

## 8. Day-to-day commands

From the repository root `~/dev/amba-bridge-uvm-vip`. The roadmap tells you when each one becomes possible.

See the options:

```bash
python3 scripts/regress.py --help
```

Show every build and run command without executing anything; the output has a `BUILD` line per build, a `RUN` line per run and a `DRY` verdict line per run:

```bash
python3 scripts/regress.py --dry-run
```

First light, one test with one seed on the unit bench:

```bash
python3 scripts/regress.py --top tb_apb_unit --test apb_smoke_test --seeds 1
```

The whole list, four simulations at a time:

```bash
python3 scripts/regress.py --jobs 4
```

Reproduce one row of `reports/regression_summary.md` (the re-run column has the exact line):

```bash
python3 scripts/regress.py --top tb_ahb_bridge --test bridge_err_test --seed 2112230387
```

The same run by hand, inside its directory, from `cmd.txt`:

```bash
cd sim/runs/tb_ahb_bridge/bridge_err_test/seed_2112230387
```

```bash
sh cmd.txt
```

Coverage regression, then the tables:

```bash
python3 scripts/regress.py --cov --jobs 4
```

```bash
verilator_coverage --filter-type covergroup --report hier reports/merged.dat
```

The bug matrix:

```bash
python3 scripts/regress.py --bugs --jobs 4
```

One bug after fixing its checker:

```bash
python3 scripts/regress.py --bug BUG_APB_IGNORE_PSLVERR
```

The parser self-test:

```bash
python3 -m unittest -v scripts/test_parse_log.py
```

The exit status of the last command:

```bash
echo $?
```

Start with `--jobs 4`; raise it once you have seen that the Mac stays responsive with four simulations running.

---

## 9. Pitfalls

1. **No seed, no randomness.** Without `+verilator+seed+N` every run uses seed 1 (VERIFIED). The runner always passes one; if you ever run the binary by hand, copy the line from `cmd.txt`.
2. **Trusting the exit code.** `UVM_FATAL` ends with `$finish` and status 0 (VERIFIED). Only the log decides.
3. **A regex that also matches the summary line.** `^UVM_ERROR` matches `UVM_ERROR :    0`; use the `\s[^:]` form of 2.8.
4. **JSON with comments or a trailing comma.** `JSONDecodeError` names the line and column; fix that spot, and keep notes in `"_comment"` keys.
5. **Commands as one string.** Never `shell=True`; a list needs no quoting and cannot be hijacked by a file name with spaces or special characters.
6. **Two runs in one directory.** The second `coverage.dat` overwrites the first (VERIFIED). One directory per run, always.
7. **A cached non-coverage build.** Coverage is a build option; a binary built with `COV=0` writes no `coverage.dat` and nothing warns you except the runner's "no coverage.dat" message. The `_cov` in the key keeps the two builds apart.
8. **A crash counted as a caught bug.** Require the expected id. A `TIMEOUT` or a build failure in bug mode is `CAUGHT_BY_OTHER` or `CONFIG_ERROR`, never a success.
9. **`verilator_coverage --write` is silent.** No summary is printed with `--write` unless `--report` is also given (VERIFIED). Silence is success; read `reports/coverage_summary.md`.
10. **The `.dat` file is not plain text.** It carries raw `0x01` and `0x02` bytes. Use `encoding="latin-1"` in Python and `grep -a` in the shell; never open and save it in an editor.
11. **Killed runs write no coverage.** A `TIMEOUT` or a `$fatal` leaves no `coverage.dat` (VERIFIED); the runner warns per missing file, and the merge continues with the rest.
12. **Ignore bins in the totals.** Points with a `Bt` key are never counted; the script skips them, and so does the tool.
13. **One record per covergroup type.** Two instances of one covergroup type register bins with identical names and their counts are added in the file (INFERRED in the research, not executed). Reports are per type, and the per-top `merged_<top>.dat` files are what keep the two bridges apart.
14. **A comment that names the macro.** A plain text search for `BUG_X` is satisfied by a comment; the runner looks for `` `ifdef BUG_X `` so that `CONFIG_ERROR` means what it says.
15. **Plusargs that UVM ignores.** In the `UVM_NO_DPI` build only `+UVM_TESTNAME` reaches UVM (VERIFIED). `+UVM_VERBOSITY` and the project knobs work because the base test reads them (spec 8.9); `+uvm_set_verbosity` and friends are silently ignored.
16. **Spaces in paths.** `cmd.txt` is written without quotes so that it can be pasted; the repository lives at `~/dev/amba-bridge-uvm-vip`, never under Google Drive or any path with a space (spec 3.2).
17. **Mixing bug runs into coverage.** Never merge them (spec 12). The runner refuses `--cov` with `--bugs`; if you ever merge by hand, point `verilator_coverage` only at `sim/runs/<top>/...` directories, never at `sim/runs/bugs/`.
18. **`__pycache__/` in git.** The self-test creates `scripts/__pycache__/`; list it in `.gitignore`.
19. **Annotating with the default threshold.** If you ever run `verilator_coverage --annotate`, add `--annotate-min 1`; the default of 10 marks a bin hit three times as uncovered (VERIFIED).
20. **Expecting the covergroup percentage to be hits over total.** It is a weighted average of the items' percentages (VERIFIED). The table shows both and labels them.
21. **Ctrl-C stops the runner, not the simulations.** `start_new_session=True` puts every simulation and build in its own session, so the terminal's Ctrl-C never reaches them; after interrupting the runner, run `pkill -f 'sim/build/'` to stop the orphaned `V<top>` and `verilator` processes before starting again.

---

## 10. Checklist

You should be able to, without looking anything up:

- [ ] run a `.py` file with `python3` from the repository root and explain what `Path(__file__).resolve().parent.parent` is;
- [ ] write an f-string, a list, a dict with `.get`, and a `for` loop over `dict.items()`;
- [ ] say why `subprocess` takes a list and why `shell=True` is never used;
- [ ] read a JSON file, make a deliberate trailing-comma error, and read the `JSONDecodeError`;
- [ ] write `RE_COUNT` and `RE_MSG` from memory and explain `\s[^:]`;
- [ ] explain what `start_new_session=True` and `os.killpg` do together;
- [ ] type the five files of this note and get `Ran 5 tests ... OK` from the self-test;
- [ ] run `--dry-run` and point at the `BUILD` line of each build, the `RUN` line of each run and the `DRY` verdict lines in its output;
- [ ] reproduce one row of `reports/regression_summary.md` with its re-run command;
- [ ] run `--cov`, then show that the coverpoint rows of `reports/coverage_summary.md` equal the `verilator_coverage --filter-type covergroup --report hier` output;
- [ ] say what `MISSED`, `CAUGHT_BY_OTHER` and `CONFIG_ERROR` each ask you to do next.

If any box is unchecked, redo that section.
