# Toolchain setup and simulator reference

This note is the reference for every tool this project uses on your Mac: the simulator, the UVM library, the editor, the waveform viewer, the coverage tool and the `Makefile` that ties them together. The roadmap tells you when to do each part. Every name here (files, modules, flags, directories) follows `docs/architecture.md`; when another document disagrees, that file wins.

You type every line and run every command yourself. Each command sits in its own block without a leading prompt character; copy it as written. Terms are defined the first time they appear. When a later document says "see toolchain note 7", it means section 7 of this file.

---

## 1. What a simulator is, and why Verilator 5.054 is the only one here

A **simulator** is a program that reads your SystemVerilog files, builds a model of the design plus the testbench, and executes that model over simulated time. Simulated time is not wall-clock time: `#10ns` advances a counter inside the program. Everything in this project, the bridges, the UVM agents, the assertions and the coverage counters, exists only inside a simulator run.

Most simulators interpret your code. **Verilator** instead translates it into C++ and compiles that C++ with the Mac's own compiler into a native program, one executable per testbench top. That is why a Verilator build takes minutes while a run takes seconds, and why every edit means a rebuild. Verilator is free, open source, and ships as a prebuilt Homebrew package for Apple Silicon. Release 5.054 (2026-11-01) is the version on your Mac and the version every fact in this note was checked against. It is the only simulator this project uses, for the reasons in `docs/architecture.md` section 0: it runs natively on Apple Silicon, it compiles the UVM 2020 library since release 5.052, it supports covergroups since 5.050, and it supports SVA and `bind` well enough for this project.

Verilator is a **two-state** simulator: a signal is 0 or 1, never X or Z. The SystemVerilog note explains the consequence, which is that this project writes no X checks at all. Verilator's own documentation still calls its class, assertion and covergroup support partial, so the project stays inside the subset listed in `docs/architecture.md` section 13 and checks each construct with a small probe before relying on it. Sections 10 to 12 contain those probes.

Why the other free or well-known simulators are not the primary tool:

- **Altair DSim.** Its free individual license ended on 2026-09-01 and its VS Code marketplace listing is marked deprecated. It never had a macOS build.
- **Siemens Questa, Intel FPGA Starter Edition.** It is free, but calling `randomize()` or declaring a covergroup stops with "Unable to checkout verification license - required for testbench features (randomize, randcase, randsequence, covergroup)", which rules out every UVM sequence. It also runs only on Windows and Linux.
- **AMD Vivado simulator (xsim).** It runs only on x86-64 Windows and Linux, so an Apple Silicon Mac cannot run it without an emulated machine. From Vivado 2026.1 the free tier reportedly ships xsim without UVM (REPORTED, from excerpts of AMD's licensing pages).
- **EDA Playground.** It runs in the browser and is free with a Google login, but every run is limited to 60 seconds of runtime and 100 MB of memory. A regression of many seeds with coverage merging is impossible there.

EDA Playground stays in the project as a cross-check. When Verilator rejects a construct, paste a tiny example into EDA Playground, choose Aldec Riviera-PRO and the UVM 1.2 library (the pairing `docs/architecture.md` section 0 names), and see what a second tool says. Your code lives on their servers, which is fine for a public portfolio project.

---

## 2. Verify or install every tool

A read-only check on 2026-11-06 found these already present on your Mac: macOS 26.7.1 on Apple Silicon (arm64), the Xcode Command Line Tools 26.2 with Apple Git 2.50.1, Homebrew 5.1.7, verilator 5.054, lz4 1.10.0, gtkwave (a HEAD build from the randomplum tap), git and python3. Not present: `gh` and `surfer`. Unknown: `z3`, Visual Studio Code and a Homebrew Python. Every subsection below therefore starts with a check command. Run the check first. Skip the install if the version is already printed.

**Homebrew** is the package manager for macOS. A **formula** is a package recipe, a **bottle** is a prebuilt binary for one macOS version and chip, and a **cask** is a formula for a graphical application. On Apple Silicon, Homebrew installs under `/opt/homebrew`. `brew list --versions <name>` prints the name and the installed version, or nothing at all when the package is absent.

Open Terminal (Applications, Utilities, Terminal). First confirm the machine itself:

```bash
sw_vers
```

```bash
uname -m
```

Expected: a `ProductVersion: 26.7.1` line and `arm64`.

### 2.1 Xcode Command Line Tools

The Command Line Tools (CLT) are Apple's compilers, `make` and `git`. Verilator needs the C++ compiler and `make` to turn its generated C++ into a program. Check:

```bash
xcode-select -p
```

```bash
clang --version
```

```bash
git --version
```

Expected: `/Library/Developer/CommandLineTools`, a line starting `Apple clang version 17.0.0`, and `git version 2.50.1 (Apple Git-155)` or a newer git. Skip the install if these are printed. Install only if the first command prints an error:

```bash
xcode-select --install
```

Click Install in the dialog, wait for it to finish, then open a new Terminal window and repeat the checks.

### 2.2 Homebrew

Check:

```bash
brew --version
```

Expected: `Homebrew 5.1.7` or newer. Skip the install if a version is printed. Install only if the shell says `brew: command not found`:

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
```

The installer ends with a "Next steps" section that tells you to add Homebrew to your PATH. **PATH** is the list of folders the shell searches for commands. Terminal opens zsh as a login shell, which reads `~/.zprofile`, so the line belongs there:

```bash
echo 'eval "$(/opt/homebrew/bin/brew shellenv)"' >> ~/.zprofile
```

```bash
eval "$(/opt/homebrew/bin/brew shellenv)"
```

Then check again with `brew --version`. On your Mac this line is already in `~/.zprofile`; confirm with:

```bash
grep brew ~/.zprofile
```

### 2.3 Verilator

Check:

```bash
brew list --versions verilator
```

```bash
verilator --version
```

Expected: `verilator 5.054` and a line beginning `Verilator 5.054 2026-11-01`. The second line must say 5.054 or newer, because the covergroup and UVM support this project relies on arrived in releases 5.050, 5.052 and 5.054. Skip the install if the version is printed. Otherwise:

```bash
brew install verilator
```

Also confirm the coverage tool that comes with it:

```bash
which verilator_coverage
```

Expected: `/opt/homebrew/bin/verilator_coverage`.

### 2.4 z3, the constraint solver

A **constraint solver** is the program that finds values satisfying the constraints on `rand` variables when your testbench calls `randomize()`. Verilator does not contain one; it runs an external solver, by default the command `z3 --in` (Verilator manual, environment variable `VERILATOR_SOLVER`). Without z3, every `randomize()` with constraints fails at run time. The Homebrew verilator formula declares no dependency on z3, so nothing installs it for you. Check:

```bash
brew list --versions z3
```

```bash
z3 --version
```

Skip the install if a version is printed. Otherwise:

```bash
brew install z3
```

Section 10 has the probe that proves the solver is found.

### 2.5 lz4, the compression library the waveform writer needs

Verilator writes waveforms in the FST format (section 9). Since release 5.050 its FST writer includes the header `lz4.h` and links the library `liblz4`. macOS ships zlib but not lz4, and the Homebrew verilator formula does not depend on it, so the build of any model made with `--trace-fst` fails until lz4 is installed and two compiler flags point at it. Section 7 puts the flags in the Makefile. Check:

```bash
brew list --versions lz4
```

```bash
brew --prefix lz4
```

Expected: `lz4 1.10.0` and `/opt/homebrew/opt/lz4`. Skip the install if the version is printed. Otherwise:

```bash
brew install lz4
```

### 2.6 Surfer, the waveform viewer, with GTKWave as the fallback

A **waveform viewer** draws recorded signal values against time. Surfer is the primary viewer. Verilator 5.048 and newer write a new FST variant that only Surfer 0.7.0 or newer can open; older Surfer versions crash on it (Verilator Changes, release 5.048). Check:

```bash
brew list --versions surfer
```

```bash
surfer -V
```

Expected: `surfer 0.7.0` or newer. Skip the install if the version is printed. Surfer is not on your Mac yet, so you will most likely run:

```bash
brew install surfer
```

Use Homebrew, not the zip from the Surfer website: that binary is unsigned and macOS blocks it.

GTKWave is the fallback viewer. Homebrew core has no gtkwave formula or cask; the GTKWave project points macOS users to the community tap `randomplum/gtkwave`, and that is what is already installed on your Mac. Check:

```bash
brew list --versions gtkwave
```

Expected: a line beginning `gtkwave HEAD-`. Skip the install if it is printed. Otherwise:

```bash
brew install --HEAD randomplum/gtkwave/gtkwave
```

GTKWave opens Verilator's new FST files without an update; array scopes display "a little odd but usable" (Verilator pull request 7255).

### 2.7 GitHub CLI

`gh` is GitHub's command-line tool; the git note uses it to log in and to create the repository. Check:

```bash
brew list --versions gh
```

```bash
gh --version
```

Expected: a line starting `gh version 2.103.3` or newer. Skip the install if the version is printed. `gh` is not on your Mac yet, so run:

```bash
brew install gh
```

The git note tells you when to run `gh auth login`.

### 2.8 Homebrew Python

The `python3` that comes with the Command Line Tools is version 3.9.6, which reached end of life in October 2025. The Python runner `scripts/regress.py` runs on a current Python from Homebrew. Check:

```bash
python3 --version
```

```bash
brew list --versions python
```

```bash
which python3
```

Expected: `Python 3.13` or newer from `python3 --version`, a line from `brew list` naming the Homebrew Python formula and its version (it may print the real formula name, `python@3.14 3.14.x` or similar, because `python` is an alias), and `/opt/homebrew/bin/python3` from `which python3`. `Python 3.9.6` or `/usr/bin/python3` means Apple's old interpreter is first on your PATH: the `brew shellenv` line of section 2.2 is missing from `~/.zprofile`. Skip the install if the versions are right. Otherwise:

```bash
brew install python
```

The Python note and Phase 7 start the runner with plain `python3`; in a new Terminal window `which python3` must print `/opt/homebrew/bin/python3` so that the two names are the same program.

### 2.9 Visual Studio Code, the Verilog extension and Verible

Visual Studio Code (VS Code) is the editor. Check whether it is installed:

```bash
ls /Applications | grep -i "visual studio code"
```

```bash
code --version
```

Expected: `Visual Studio Code.app` and a version line such as `1.145.2`. Skip the install if the app is listed. Otherwise:

```bash
brew install --cask visual-studio-code
```

If `code --version` says `command not found` while the app exists, open VS Code, press Cmd+Shift+P, run "Shell Command: Install 'code' command in PATH", and open a new Terminal window.

The extension is "Verilog-HDL/SystemVerilog" by Masahiro Hiramori, id `mshr-h.VerilogHDL`. In VS Code open the Extensions view (Cmd+Shift+X), search for `mshr-h.VerilogHDL` and click Install. It highlights SystemVerilog, runs a **linter** (a program that reports suspicious code without simulating it) and can call a formatter and a language server. This project uses Verilator as the linter and **Verible** for formatting and as the language server. Verible is a separate command-line tool from CHIPS Alliance. On macOS you must install it yourself through its Homebrew tap, because Homebrew core has no verible formula and no editor extension downloads it for you on a Mac. Check:

```bash
brew list --versions verible
```

```bash
which verible-verilog-format verible-verilog-ls
```

Skip the install if the version and both paths are printed. Otherwise:

```bash
brew tap chipsalliance/verible
```

```bash
brew install verible
```

Expected afterwards: `/opt/homebrew/bin/verible-verilog-format` and `/opt/homebrew/bin/verible-verilog-ls`.

Two warnings about the linter inside the editor. First, Verilator checks the single open file, so a class file that is `include`d into a package shows errors about undefined names when opened alone; that is noise, not a bug. Second, the editor's `--lint-only` run knows nothing about `+define+UVM_NO_DPI` or your file list, so red marks in UVM code are normal. The Makefile build is the judge, always.

### 2.10 The .vscode/settings.json to commit

VS Code reads `.vscode/settings.json` in the repository root and applies it to everyone who opens the folder, so it is committed. Create the folder:

```bash
mkdir -p ~/dev/amba-bridge-uvm-vip/.vscode
```

Type this into `.vscode/settings.json`:

```json
{
  "editor.insertSpaces": true,
  "editor.tabSize": 2,
  "editor.rulers": [100],
  "files.trimTrailingWhitespace": true,
  "files.insertFinalNewline": true,
  "[makefile]": {
    "editor.insertSpaces": false
  },
  "verilog.linting.linter": "verilator",
  "verilog.linting.path": "/opt/homebrew/bin/",
  "verilog.languageServer.veribleVerilogLs.enabled": true,
  "verilog.formatting.systemVerilogHDL.formatter": "verible-verilog-format"
}
```

Why each line matters: SystemVerilog files use two spaces and never tabs; a Makefile recipe line must start with a real tab (section 7), so the `[makefile]` block switches tab insertion back on for Makefiles only; trailing whitespace and missing final newlines create noisy diffs. The `verilog.*` keys are the setting names of extension version 1.29.0. If VS Code underlines one of them as unknown, open the extension's settings page (the gear icon on the extension, then Settings) and copy the current name from there.

---

## 3. Getting the UVM library

**UVM** (Universal Verification Methodology) is a library of SystemVerilog classes. It is source code, not a built-in part of the simulator, so Verilator compiles it together with your testbench. This project uses the Accellera reference implementation of IEEE 1800.2-2020, GitHub repository `accellera-official/uvm-core`, tag `2020.3.1` (`docs/architecture.md` section 0). The library lives in `uvm/uvm-core` inside the repository and is ignored by git (section 9 of the specification), so a script fetches it instead of a commit.

Why a tag and a shallow clone: the tag pins one exact version of twenty thousand lines you did not write, and `--depth 1` downloads only that version instead of the whole history.

Create `scripts/get_uvm.sh` with exactly this content:

```bash
#!/bin/bash
# scripts/get_uvm.sh : fetch the Accellera UVM library this project compiles.
# Usage, from anywhere inside the repository:  bash scripts/get_uvm.sh
set -euo pipefail

UVM_TAG="2020.3.1"
UVM_URL="https://github.com/accellera-official/uvm-core.git"
UVM_DIR="uvm/uvm-core"

# Work from the repository root, which is the parent of the scripts folder.
cd "$(dirname "$0")/.."

if [ -f "$UVM_DIR/src/uvm_pkg.sv" ]; then
  echo "UVM library already present in $UVM_DIR"
else
  mkdir -p uvm
  git clone --depth 1 --branch "$UVM_TAG" "$UVM_URL" "$UVM_DIR"
fi

export UVM_HOME="$PWD/$UVM_DIR"
echo "UVM_HOME=$UVM_HOME"
echo "A script cannot set variables in your Terminal. Add this line to ~/.zprofile,"
echo "then open a new Terminal window:"
echo "export UVM_HOME=\"$UVM_HOME\""
```

Line by line: `set -euo pipefail` makes the script stop at the first failing command instead of continuing with a half-fetched library. `cd "$(dirname "$0")/.."` moves to the repository root no matter where you started. The `if` makes the script safe to run twice. `git clone --branch` accepts a tag name; git then prints a note about a "detached HEAD", which is normal for a tag.

Make it executable and run it:

```bash
chmod +x scripts/get_uvm.sh
```

```bash
bash scripts/get_uvm.sh
```

Add the printed `export UVM_HOME=...` line to `~/.zprofile`, open a new Terminal window and verify:

```bash
echo $UVM_HOME
```

```bash
ls $UVM_HOME/src/uvm_pkg.sv $UVM_HOME/src/uvm_macros.svh
```

Both files must be listed. `uvm_pkg.sv` is the package Verilator compiles first; `uvm_macros.svh` is the header every package of yours includes. The Makefile in section 7 also defaults `UVM_HOME` to `uvm/uvm-core` under the repository, so `make` works even in a shell where the variable is missing. The exported variable is for the commands you type by hand in sections 6 and 12.

Which version Verilator supports: the Verilator 5.052 release notes say "Verilator now supports UVM 2020-3.2", while Antmicro's public example verified the 2020.3.1 tag with the same flags this project uses (`-Wno-fatal --binary +define+UVM_NO_DPI`). The GitHub repository had no 2020.3.2 tag on 2026-11-06. If the first UVM build in section 6 fails inside the library itself, not in your file, switch to the Accellera 2020-3.2 kit. The research verified on 2026-11-06 that its download is a gzip tar despite the `.gz` name, that it extracts to a folder named `1800.2-2020.3.2` with `src/uvm_pkg.sv` inside, and that the file name contains a space, encoded as `%20` in the URL:

```bash
mkdir -p uvm
```

```bash
curl -L -o uvm/uvm-2020.3.2.tar.gz "https://www.accellera.org/images/downloads/standards/uvm/1800.2-2020.3.2%20Release.gz"
```

```bash
tar xzf uvm/uvm-2020.3.2.tar.gz -C uvm
```

```bash
ls uvm/1800.2-2020.3.2/src/uvm_pkg.sv
```

Then point `UVM_HOME` at `$PWD/uvm/1800.2-2020.3.2` in `~/.zprofile`, pass `UVM_HOME=$PWD/uvm/1800.2-2020.3.2` on every `make` line, and add the second `lint_off` line shown in section 4. Whether Verilator 5.054 compiles the unmodified 2020-3.2 kit with this project's exact flags is UNVERIFIED; Verilator's own tests compile a pre-concatenated copy of that library instead of the kit. If both libraries fail to build, stop and record the first error line with its file name; the roadmap treats the UVM hello world as a gate and says who decides next.

---

## 4. The Verilator waivers file

Verilator is also a **lint** tool: it reports suspicious code as warnings, and by default a warning stops the build. The build line passes `-Wno-fatal`, which the manual describes as "When warnings are detected, print them, but do not terminate Verilator." The UVM library triggers many such warnings. With `-Wno-fatal` they no longer stop the build, but they still flood the log, and a real warning in your own file would drown among them.

A **control file**, extension `.vlt`, tells Verilator which warnings to drop. Its first line must be the directive `` `verilator_config `` (with the backtick, the key left of the 1 key). Create `verilator/uvm_waivers.vlt`:

```
`verilator_config
lint_off -file "*/uvm-core/*"
```

`lint_off -file "<pattern>"` switches lint warnings off for every file whose path matches the pattern, where `*` matches any text. The pattern matches the UVM library because every library path contains `/uvm-core/`. Nothing of yours is under that folder, so warnings in `rtl/` and `tb/` still print, and you fix them. Keep it that way: a waiver on your own files hides mistakes, and a waiver on the COVERIGN warning (section 11) silently changes what gets measured.

Two placement rules from the Verilator control-file documentation: a `.vlt` file is read before the source files, and a control given by file name applies only to files read after it, so the waivers file comes before `uvm_pkg.sv` on the command line. The build line in section 7 has it in the right place.

If you use the 2020-3.2 fallback kit from section 3, its folder has a different name, so add a line:

```
lint_off -file "*/1800.2-2020.3.2/*"
```

---

## 5. First Verilator run without UVM

Everything from here on happens inside the repository clone at `~/dev/amba-bridge-uvm-vip`, never inside Google Drive and never in a path with spaces (`docs/architecture.md` section 3.2). Synced folders slow every build and every waveform write, and they make git noisy. Learning files go into `sandbox/`, which is committed. Verilator writes its output into a folder named `obj_dir` next to where you run it; the git note's `.gitignore` already lists `obj_dir/`.

Create `sandbox/00_hello/hello.sv`:

```systemverilog
module hello;
  logic clk = 1'b0;
  int   cycles = 0;

  always #5ns clk = ~clk;              // toggle every 5 ns: a 10 ns period

  always @(posedge clk) begin
    cycles++;
    if (cycles == 3) begin
      $display("Hello from SystemVerilog after %0d clock edges at %0d ns", cycles, $time);
      $finish;
    end
  end
endmodule
```

`$display` prints a line; `$finish` ends the simulation. Without `$finish` the clock would toggle forever. The delay carries a unit, `5ns`, because no file in this project has a `timescale` directive (`docs/architecture.md` section 2); the unit comes from the command line instead.

Build and run from inside the folder:

```bash
cd ~/dev/amba-bridge-uvm-vip/sandbox/00_hello
```

```bash
verilator --binary -j 0 --timescale 1ns/1ps hello.sv --top-module hello
```

```bash
./obj_dir/Vhello
```

What the flags mean. `--binary` is short for `--main --exe --build --timing`: generate a C++ `main`, build an executable, and support delays and event controls, which `--timing` provides. `-j 0` uses every core for the C++ compile. `--timescale 1ns/1ps` sets the time unit (what a bare `#1` would mean) and the precision (the smallest representable time). `--top-module hello` names the top. The result is `obj_dir/Vhello`: Verilator names the program `V` plus the top module name.

Expected output: the line `Hello from SystemVerilog after 3 clock edges at 25 ns`, then a line naming where `$finish` was called, then Verilator's short run report. The first build takes some seconds because the C++ compiler runs; a second `./obj_dir/Vhello` is instant.

---

## 6. First UVM run

Now the same shape with UVM. Create `sandbox/02_uvm_hello/tb_hello.sv`:

```systemverilog
import uvm_pkg::*;
`include "uvm_macros.svh"

class hello_test extends uvm_test;
  `uvm_component_utils(hello_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    `uvm_info("HELLO", "UVM is alive", UVM_LOW)
    phase.drop_objection(this);
  endtask
endclass

module tb_hello;
  initial run_test();
endmodule
```

The UVM note explains every line. For now: the `import` makes the library visible, the `include` brings in the macros, `uvm_component_utils` registers the test with the factory so that `run_test()` can create it by name, and the objection keeps the run phase alive for as long as the test wants.

Build from the repository root with the full line of `docs/architecture.md` section 13 rule 8, where the file list is replaced by the single file and the build directory is named `tb_hello`:

```bash
cd ~/dev/amba-bridge-uvm-vip
```

```bash
mkdir -p sim/build/tb_hello
```

Verilator may create only the last folder of `--Mdir`, so make the parents first.

```bash
verilator --binary -j 0 --timescale 1ns/1ps -Wno-fatal --trace-fst +define+UVM_NO_DPI +incdir+$UVM_HOME/src verilator/uvm_waivers.vlt $UVM_HOME/src/uvm_pkg.sv sandbox/02_uvm_hello/tb_hello.sv --top-module tb_hello --Mdir sim/build/tb_hello -CFLAGS -I$(brew --prefix lz4)/include -LDFLAGS -L$(brew --prefix lz4)/lib
```

New flags: `-Wno-fatal` and the waivers file (section 4); `--trace-fst` compiles waveform support in; `+define+UVM_NO_DPI` builds UVM without its C helper code, which is the recipe proven on Verilator; `+incdir+$UVM_HOME/src` lets `include "uvm_macros.svh"` be found; `--Mdir sim/build/tb_hello` puts the output under `sim/build/`, which git ignores; the `-CFLAGS` and `-LDFLAGS` arguments tell the C++ compiler and linker where Homebrew put lz4. This and section 12 are the only times you type this line by hand. Everywhere else the Makefile owns it.

This build compiles the whole UVM library to C++. Expect several minutes and a busy fan (section 14). Then run:

```bash
sim/build/tb_hello/Vtb_hello +UVM_TESTNAME=hello_test
```

`+UVM_TESTNAME=hello_test` is a **plusarg**: a run-time argument the simulation reads, as opposed to a `+define+`, which is a compile-time switch. Expected log, in this order, with the library's banner lines above and other `UVM_INFO` lines possible in between:

```
UVM_INFO @ 0: reporter [RNTST] Running test hello_test...
UVM_INFO sandbox/02_uvm_hello/tb_hello.sv(13) @ 0: uvm_test_top [HELLO] UVM is alive
--- UVM Report Summary ---

** Report counts by severity
UVM_INFO :    2
UVM_WARNING :    0
UVM_ERROR :    0
UVM_FATAL :    0
** Report counts by id
[HELLO]     1
[RNTST]     1
```

Read it as: UVM found and started your test (`RNTST`), your message printed with its file, line, time and the test's instance name `uvm_test_top`, and the summary counts zero errors and zero fatals. The `UVM_INFO` count may be higher and more ids may be listed; the two lines that matter in every run of this project are `UVM_ERROR :    0` and `UVM_FATAL :    0`. Verilator then prints a `$finish` line pointing into the UVM library, which is where UVM ends the simulation, and its run report.

One fact to learn now because it shapes the whole project: under `UVM_NO_DPI` the only plusarg the UVM library itself reads is `+UVM_TESTNAME`. Its command-line processor is a stub that returns an empty argument list, so `+UVM_VERBOSITY`, `+UVM_TIMEOUT`, `+UVM_MAX_QUIT_COUNT` and the `+uvm_set_*` family are silently ignored (verified in the uvm-core source: `uvm_root.svh` falls back to `$value$plusargs("UVM_TESTNAME=%s", ...)`, and everything else goes through `uvm_cmdline_processor.svh`, whose no-DPI stub is empty). Prove it:

```bash
sim/build/tb_hello/Vtb_hello +UVM_TESTNAME=hello_test +UVM_VERBOSITY=UVM_NONE
```

The `HELLO` line still prints, although `UVM_NONE` should have silenced it. That is why `docs/architecture.md` section 8.9 makes the base test read `+UVM_VERBOSITY`, `+timeout_ns` and the project knobs with `$value$plusargs` itself and apply them in code.

---

## 7. The Makefile

**make** runs recipes from a file named `Makefile`. A **target** is a name you ask for, as in `make compile`; a **recipe** is the list of shell commands under it; a **variable** is set with `NAME ?= default` and overridden on the command line, as in `make sim TOP=tb_axi4l_bridge`. One rule costs beginners hours: every recipe line must begin with a real tab character, not spaces. In VS Code the `[makefile]` setting from section 2.10 keeps tabs; in the file below, every indented line under a target is one tab.

The Makefile owns the build line of `docs/architecture.md` section 13 rule 8 and the run line of rule 9. Create `Makefile` in the repository root:

```make
# Makefile for amba-bridge-uvm-vip. Recipe lines start with a TAB character.
# Usage examples:
#   make sim TOP=tb_apb_unit TEST=apb_smoke_test
#   make sim TOP=tb_axi4l_bridge TEST=bridge_rand_test SEED=7 WAVES=1
#   make compile TOP=tb_ahb_bridge COV=1
#   make sim TOP=tb_axi4l_bridge TEST=bridge_smoke_test DEFINES=+define+BUG_APB_PENABLE_EARLY
#   make waves TOP=tb_axi4l_bridge TEST=bridge_rand_test SEED=7
#   make sim TOP=counter_tb TEST=none FLIST=sandbox/01_sv/counter.f UVM=0

TOP      ?= tb_apb_unit
TEST     ?= apb_smoke_test
SEED     ?= 1
COV      ?= 0
WAVES    ?= 0
DEFINES  ?=
PLUSARGS ?=
VERB     ?= UVM_MEDIUM
FLIST    ?= flist/$(TOP).f
UVM      ?= 1
UVM_HOME ?= $(CURDIR)/uvm/uvm-core

LZ4_PREFIX := $(shell brew --prefix lz4)

# The build key names the build directory after everything that changes the binary:
# the top, the extra defines and the coverage switch. "+define+A +define+B" becomes "A_B".
EMPTY :=
SPACE := $(EMPTY) $(EMPTY)
DEFINE_TAG := $(subst $(SPACE),_,$(strip $(subst +define+,,$(DEFINES))))
# KEY= (used only by scripts/regress.py) overrides the computed key; by hand you never set it.
KEY        ?=
BUILD_KEY  := $(if $(KEY),$(KEY),$(TOP)$(if $(DEFINE_TAG),_$(DEFINE_TAG),)$(if $(filter 1,$(COV)),_cov,))
BUILD_DIR  := sim/build/$(BUILD_KEY)
RUN_DIR    := sim/runs/$(TOP)/$(TEST)/seed_$(SEED)
BIN        := $(BUILD_DIR)/V$(TOP)

# The UVM library is compiled into every project top. UVM=0 leaves it out for
# plain SystemVerilog sandbox tops (counter_tb, cg_probe, apb_mem_tb), which
# saves the minutes the library takes to compile.
ifeq ($(UVM),1)
UVM_ARGS := +define+UVM_NO_DPI +incdir+$(UVM_HOME)/src \
            verilator/uvm_waivers.vlt $(UVM_HOME)/src/uvm_pkg.sv
else
UVM_ARGS :=
endif

# docs/architecture.md section 13 rule 8
VFLAGS := --binary -j 0 --timescale 1ns/1ps -Wno-fatal --trace-fst \
          $(DEFINES) $(UVM_ARGS) \
          -f $(FLIST) --top-module $(TOP) --Mdir $(BUILD_DIR) \
          -CFLAGS -I$(LZ4_PREFIX)/include -LDFLAGS -L$(LZ4_PREFIX)/lib
ifeq ($(COV),1)
VFLAGS += --coverage-user
endif

# docs/architecture.md section 13 rule 9. The run recipe works inside RUN_DIR,
# so coverage.dat and waves.fst land there.
RUN_ARGS := +UVM_TESTNAME=$(TEST) +verilator+seed+$(SEED) +UVM_VERBOSITY=$(VERB) $(PLUSARGS)
ifeq ($(COV),1)
RUN_ARGS += +verilator+coverage+file+coverage.dat
endif
ifeq ($(WAVES),1)
RUN_ARGS += +WAVES
endif

.PHONY: compile run sim waves clean vars

compile:
	mkdir -p $(BUILD_DIR)
	verilator $(VFLAGS)

run:
	mkdir -p $(RUN_DIR)
	cd $(RUN_DIR) && $(CURDIR)/$(BIN) $(RUN_ARGS) 2>&1 | tee sim.log

sim: compile run

waves:
	surfer $(RUN_DIR)/waves.fst

clean:
	rm -rf sim/build sim/runs

vars:
	@echo "BUILD_KEY = $(BUILD_KEY)"
	@echo "BUILD_DIR = $(BUILD_DIR)"
	@echo "RUN_DIR   = $(RUN_DIR)"
	@echo "UVM_HOME  = $(UVM_HOME)"
```

How to read it:

- `?=` sets a default that a command-line `NAME=value` overrides. `:=` computes a value once. `$(shell ...)` runs a shell command and captures its output, here Homebrew's lz4 prefix.
- `TOP` is one of `tb_apb_unit`, `tb_axi4l_bridge`, `tb_ahb_bridge`. `FLIST` is derived from it, so `TOP=tb_apb_unit` reads `flist/tb_apb_unit.f`, the file list names of `docs/architecture.md` section 3.2; give `FLIST=` explicitly only for sandbox builds whose list lives next to the exercise. `TEST` is a class name from `docs/architecture.md` section 10. `SEED` defaults to 1, which is also Verilator's own default. `COV=1` adds `--coverage-user` at build time and the coverage file at run time. `WAVES=1` adds `+WAVES`. `DEFINES` carries extra `+define+` words such as `+define+USE_RTL_COMPLETER` or one `+define+BUG_*` macro from section 12 of the specification. `PLUSARGS` carries project knobs such as `+n_items=200`. `VERB` is passed as `+UVM_VERBOSITY`, which the base test reads. `UVM=0` leaves the UVM library out of the build for plain SystemVerilog sandbox tops; every project top needs the default `UVM=1`.
- `BUILD_KEY` exists because a define or the coverage switch changes the binary. Two builds that differ in those must never share a directory, or you would run yesterday's bug build believing it is today's golden one. The Python runner of Phase 7 computes the same key itself and passes it as `KEY=`, so that it knows where the executable is; by hand you never set `KEY`.
- `RUN_DIR` gives every run its own directory, so the `sim.log`, `coverage.dat` and `waves.fst` of one seed never overwrite another seed's. The recipe moves into it with `cd`; the binary path is prefixed with `$(CURDIR)` so that it stays valid after the move.
- `2>&1 | tee sim.log` shows the output on the screen and saves it to `sim.log` at the same time. Verilator has no log switch of its own.
- A line continuation `\` must be the last character on its line, with nothing after it.

Check the Makefile before any testbench exists. `make -n` prints a recipe without running it:

```bash
make -n compile TOP=tb_apb_unit
```

```bash
make -n run TOP=tb_apb_unit TEST=apb_smoke_test SEED=3 COV=1 WAVES=1
```

```bash
make vars TOP=tb_axi4l_bridge DEFINES=+define+BUG_APB_PENABLE_EARLY COV=1
```

Compare the first printout word by word with rule 8, and the third with `sim/build/tb_axi4l_bridge_BUG_APB_PENABLE_EARLY_cov`. If make says `*** missing separator`, a recipe line starts with spaces instead of a tab.

Day to day: `make sim TOP=... TEST=...` builds and runs; `make run` alone reruns the existing binary with another `SEED` or other `PLUSARGS`; `make waves` opens the viewer on the run of that top, test and seed. The Python runner assembles the same two command lines itself; the Makefile is for your hands.

---

## 8. File lists

A **file list**, extension `.f`, is a text file of command-line arguments: `+incdir+<dir>` lines and one source file per line, in compile order. Verilator's `-f <file>` reads it and acts "as if all text inside it was specified as command line arguments" (Verilator manual, Arguments). Relative paths in a `.f` file are resolved from the directory where you run `verilator`, which in this project is always the repository root; that is why `make` is always run from there.

Compile order matters because a package must be compiled before anything imports it and a module before anything instantiates it. Rule 10 of `docs/architecture.md` section 13 fixes the order: `bridge_map_pkg` first, then interfaces, RTL, VIP packages, environment package, test package, SVA checkers, bind module, top. The UVM package is not in the list; the Makefile puts `uvm_pkg.sv` before `-f`.

`+incdir+` lines name the folders where `include` files are searched. Each VIP package `include`s its class files (SV note section 5), so its folder must be an include directory.

`flist/tb_apb_unit.f`, built from the layout in `docs/architecture.md` section 9:

```
+incdir+tb/apb
+incdir+tb/apb_unit
tb/common/bridge_map_pkg.sv
tb/common/clk_rst_if.sv
tb/apb/apb_if.sv
rtl/apb_mem_completer.sv
tb/apb/apb_pkg.sv
tb/apb_unit/apb_unit_pkg.sv
tb/sva/apb_sva.sv
tb/top/tb_apb_unit.sv
```

Only files that are compiled on their own appear. The class files `apb_seq_item.sv`, `apb_agent.sv` and the rest are pulled in by `apb_pkg.sv` through `include`; listing them again would define every class twice and fail. `tb_apb_unit` has no bind module because it instantiates `apb_sva` directly. Lines starting with `//` are comments that Verilator ignores; the roadmap uses them to reserve lines for later steps. Add no other commentary; the notes hold the explanations.

The bridge lists follow the same order and add their own pieces: `tb/axi4l/axi4l_if.sv`, the two RTL files `rtl/apb_requester.sv` and `rtl/axi4l_to_apb_bridge.sv`, `tb/axi4l/axi4l_pkg.sv`, `tb/env/bridge_env_pkg.sv`, `tb/tests/bridge_test_pkg.sv`, then `tb/sva/apb_sva.sv`, `tb/sva/axi4l_sva.sv`, `tb/sva/tb_axi4l_bridge_binds.sv` and `tb/top/tb_axi4l_bridge.sv`, with `+incdir+` lines for `tb/axi4l`, `tb/env` and `tb/tests`. The AHB list adds the `ahb` names and keeps the AXI interface and package; from Phase 5 on the AXI list also carries `+incdir+tb/ahb`, `tb/ahb/ahb_if.sv` and `tb/ahb/ahb_pkg.sv`, because the shared environment and test packages import both agents. The roadmap tells you when to write each.

A word on the names you meet in these files. Arm's current documents call the two sides of an APB transfer the Requester and the Completer, and the two sides of AXI and AHB the Manager and the Subordinate. Older documents and many tutorials say master and slave for the same roles; this project uses the current words everywhere, so `apb_mem_completer` is the memory that answers APB transfers and `apb_requester` is the module that issues them.

---

## 9. Waveforms

A **waveform** file records signal values over time so you can see a state machine instead of guessing from log lines. Verilator calls recording **tracing**; the SystemVerilog tasks that start it are `$dumpfile` and `$dumpvars`. This project uses the compressed **FST** format, which is far smaller than the old text format VCD.

Every top module of this project contains exactly this block (`docs/architecture.md` section 9):

```systemverilog
initial if ($test$plusargs("WAVES")) begin
  $dumpfile("waves.fst");
  $dumpvars;
end
```

`$test$plusargs("WAVES")` is true when the run was started with `+WAVES`, which `make run WAVES=1` adds. One build therefore serves both fast regression runs and slow debug runs; the Verilator manual says tracing code that is compiled in but not switched on costs only "small performance losses".

Facts about these two tasks under Verilator, all from its FAQ and language pages:

- The file format is decided at build time by `--trace-fst`, not by the file name. The Makefile always passes `--trace-fst`. A model built without it runs anyway and prints `-Info: ...: $dumpvar ignored, as Verilated without --trace`, writing nothing.
- `$dumpvars` without a preceding `$dumpfile` prints `%Warning: $dumpvar ignored as not preceded by $dumpfile`.
- Arguments to `$dumpvars` are ignored; the trace always starts at the top of the design. `$dumpon`, `$dumpoff`, `$dumpall` and `$dumpflush` are ignored too.
- Tracing starts at the evaluation step after `$dumpfile`.
- The file path is relative to the directory the binary runs in, so `waves.fst` lands in `sim/runs/<top>/<test>/seed_<N>/`, which is where `make waves` looks.
- Arrays with more than 32 entries are not traced unless `--trace-max-array` is raised. The 512-word memory of `apb_mem_completer` is therefore absent from the waveform; that is expected. Debug memory contents with `uvm_info` prints.
- Signals whose names start with an underscore are not traced. Do not name signals that way.
- Only module and interface signals appear. UVM class contents, meaning sequence items, the scoreboard's queue and reference memory and the completer model's memory, are never in a waveform; they are debugged with `uvm_info` and `convert2string`. Interface signals written from classes through a virtual interface are traced; Verilator 5.048 fixed that.

Run with waves and open the viewer:

```bash
make sim TOP=tb_apb_unit TEST=apb_smoke_test WAVES=1
```

```bash
make waves TOP=tb_apb_unit TEST=apb_smoke_test
```

Surfer keeps the Terminal busy until you close it; open a second Terminal tab with Cmd+T for the next command. Inside Surfer:

- The left side panel has a Scopes pane on top, which is the instance tree, and a Variables pane below it. Click a scope to list its signals; click a signal once to add it to the waveform area. Every click adds a copy, so click once.
- The root of the tree is your top module, for example `tb_apb_unit`, not a wrapper named `TOP`. Verilator's `--binary` builds use an empty wrapper name since release 5.030, and this is where older tutorials and this project differ.
- Press Space to open the command palette. `scope_add tb_axi4l_bridge.u_dut.u_apb_requester` adds every signal of the shared APB requester inside the AXI bridge, where `u_dut` stands for whatever instance name you gave the bridge in the top and `u_apb_requester` is the instance name fixed by `docs/architecture.md` section 6.2. `variable_add <full.path.to.signal>` adds one signal. Do not run `scope_add_recursive` on the root of a UVM testbench; the Surfer guide warns that it can freeze on large hierarchies.
- Shift+F zooms to fit, B hides and shows the side panel, R reloads the file. After you fix the code and rerun `make sim ... WAVES=1` with the same top, test and seed, the file is overwritten in place; press R and the new run appears with your signals still selected.
- Right-click a scope for "Add scope" and "Add scope as group".

Measure the cost of tracing once, with and without `WAVES=1`, using `time` (section 14), and write both numbers in the README. A slowdown of several times with tracing on is normal, not a bug.

GTKWave fallback, on the same run as above:

```bash
gtkwave sim/runs/tb_apb_unit/apb_smoke_test/seed_1/waves.fst
```

Expand the tree in the top-left pane, select signals in the list below it and press Append.

---

## 10. Constrained randomization and seeds

`randomize()` fills the `rand` fields of an object with values that satisfy its constraints (SV note section 7.4). Verilator translates the constraints into a problem for an external **SMT solver** and reads the answer back. The environment variable `VERILATOR_SOLVER` names the solver command; when it is unset, Verilator uses the solver found when it was configured, or `z3 --in` (Verilator manual). With Homebrew's build that means the `z3` from section 2.4 must be on your PATH.

A **seed** is the integer that starts the pseudo-random generator. The same code, the same Verilator version and the same seed reproduce the same run; that is how a failure found overnight is replayed the next morning. Verilator's seed is the run-time plusarg `+verilator+seed+<N>`: "If not specified, the seed defaults to 1", and "If specified as 0, a non-zero seed is generated at startup" (Verilator manual, Simulation Runtime Arguments). Verilator never prints the seed; the system function `$get_initial_random_seed()` returns it, so a testbench can print it. The Makefile always passes `+verilator+seed+$(SEED)`, and the Python runner chooses seeds and records them. Never run a regression on the default seed, or every "random" run is the same run.

The manual documents `+verilator+seed` for `$random`, `$urandom` and `--x-initial unique`. Whether it also seeds class `randomize()` is UNVERIFIED in the research. UVM derives its own seeding from `$urandom` (verified in `uvm_misc.svh`), so UVM components follow the plusarg; the probe below settles the question for plain `randomize()` on your install.

Create `sandbox/01_sv/rand_probe.sv`:

```systemverilog
module rand_probe;

  class probe_item;
    rand bit [31:0] addr;
    rand bit        write;
    rand bit [3:0]  strb;
    constraint c_aligned   { addr[1:0] == 2'b00; }
    constraint c_range     { addr inside {[32'h4000_0400:32'h4000_0BFF]}; }
    constraint c_read_strb { !write -> strb == 4'b0000; }
  endclass

  initial begin
    probe_item it = new();
    $display("seed %0d", $get_initial_random_seed());
    repeat (5) begin
      if (!it.randomize()) $fatal(1, "randomize failed");
      $display("addr=%08h write=%0d strb=%b", it.addr, it.write, it.strb);
    end
    $finish;
  end

endmodule
```

The constraints use only `inside`, a relational operator and implication, which is the subset of `docs/architecture.md` section 13 rule 5. `$get_initial_random_seed()` exists only in Verilator; this file is a probe, not project code.

```bash
cd ~/dev/amba-bridge-uvm-vip/sandbox/01_sv
```

```bash
verilator --binary -j 0 --timescale 1ns/1ps rand_probe.sv --top-module rand_probe
```

```bash
./obj_dir/Vrand_probe +verilator+seed+1 | tee seed1.log
```

```bash
./obj_dir/Vrand_probe +verilator+seed+2 | tee seed2.log
```

```bash
diff seed1.log seed2.log
```

Expected: each log starts with `seed 1` or `seed 2`; every `addr` ends in `0`, `4`, `8` or `c` and lies between `40000400` and `40000bfc`; every line with `write=0` shows `strb=0000`; and `diff` prints both seed lines and at least some of the five value lines as different. If z3 is missing, the run stops at the first `randomize()` with an error that names the solver (exact text UNVERIFIED); install z3 and rerun, no rebuild needed. If `randomize()` returns 0, the `$fatal` fires, which means a constraint is contradictory.

If `diff` shows that only the `seed` lines differ, class randomization is not following the seed on your install. That is a finding, not something to work around in silence: write it in the README's known-issues list with the Verilator version, both commands and both logs, and raise it before the roadmap's first random test, because every seed the Python runner records would otherwise be meaningless. The research could not rule this case out.

---

## 11. Coverage

**Functional coverage** counts which interesting situations the tests produced. A **covergroup** declares what to count; a **coverpoint** is one quantity inside it; **bins** are the buckets of a coverpoint; a **cross** counts combinations of two coverpoints; `iff` guards a coverpoint; `ignore_bins` removes impossible combinations from the percentage; `bins other = default` catches every value no other bin lists and is excluded from the percentage; `with function sample(...)` lets the covergroup take arguments; `get_inst_coverage()` returns the percentage of a covergroup instance, of a coverpoint or of a cross. Verilator supports covergroups since 5.050, and the features this project uses landed in 5.054, so the version check in section 2.3 is not optional.

How coverage flows through the tools:

1. Build with `--coverage-user`, which `make ... COV=1` adds. The manual says it "Enables adding user-inserted functional covergroup coverage", meaning covergroups and labeled `cover property` statements. Without the flag, covergroups still count and `get_inst_coverage()` still works, but nothing is written to a file. Do not use plain `--coverage`: it also instruments every line and signal of the UVM library.
2. Run with `+verilator+coverage+file+<dir>/coverage.dat`. The model writes the file when the simulation completes normally; a run killed by a timeout or ended by `$fatal` writes nothing. The directory must exist first, which is why the `run` recipe does `mkdir -p`. Each seed gets its own file because each seed has its own run directory.
3. Merge and report with `verilator_coverage`. `--write <file>` sums several inputs into one file of the same format. `--report summary` prints one row per coverage type. `--report hier` prints per-instance and per-design-unit rows and then a covergroup section with one row per covergroup, per coverpoint or cross, and per bin. `--annotate <dir>` writes copies of the sources with a count in front of each line, where `%` marks lines below the threshold. The threshold `--annotate-min` defaults to 10, so always pass `--annotate-min 1`, otherwise a bin hit three times is shown as missing.

Three facts from the `verilator_coverage` source that save confusion: with `--write` and no `--report`, nothing is printed; the default input file name in the code is `vlt_coverage.dat`, so always name your files; and the percentage printed for a covergroup is the weighted average of its coverpoint and cross percentages, not bins hit over bins total.

Manual merge of two seeds, from the repository root:

```bash
verilator_coverage --write sim/merged.dat sim/runs/tb_apb_unit/apb_rand_test/seed_1/coverage.dat sim/runs/tb_apb_unit/apb_rand_test/seed_2/coverage.dat
```

```bash
verilator_coverage --report summary sim/merged.dat
```

```bash
verilator_coverage --report hier sim/merged.dat
```

```bash
verilator_coverage --annotate sim/annotated --annotate-min 1 sim/merged.dat
```

The Python runner does this for the whole regression and writes `reports/merged.dat`; the Python note covers it.

Reports are per covergroup type, not per instance: `option.per_instance` is parsed and ignored, and two instances of one covergroup type add their counts into the same records. The coverage plan of `docs/architecture.md` section 11 is written per top, so this never bites, but do not expect instance names in any report.

### 11.1 The covergroup probe

Before writing `apb_coverage`, type this probe from the research and run it. It uses only constructs verified on Verilator 5.054 and prints numbers you can check by hand. It is a probe of the tool, so it deliberately includes two things project files never use: `iff` on a bin and `option.per_instance`, both outside `docs/architecture.md` section 13 rule 4. The probe shows what Verilator does with them; your coverage classes stay inside the rule. Create `sandbox/03_cg_probe/cg_probe.sv` exactly as follows:

```systemverilog
// cg_probe.sv : Verilator 5.054 covergroup feature probe
module cg_probe;
  bit       clk = 0;
  bit       sel = 0;      // stands in for APB PSEL
  bit [2:0] waits = 0;    // stands in for a wait-state count

  // Probe A: module-level covergroup with a sampling event (what a bound checker would use)
  covergroup cg_clocked @(posedge clk);
    option.per_instance = 1;            // accepted and ignored by Verilator 5.054
    cp_waits: coverpoint waits iff (sel) {
      bins zero = {0};
      bins one  = {1};
      bins many = {[2:$]};              // '$' = largest value of waits, which is 7
    }
  endgroup
  cg_clocked cov_clocked = new;

  // Probe B: covergroup with sample() arguments (what a UVM subscriber would use)
  covergroup cg_txn with function sample(bit w, bit e, bit [1:0] s, bit guard);
    cp_write: coverpoint w {
      bins rd = {0};
      bins wr = {1};
    }
    cp_err: coverpoint e {
      bins ok   = {0};
      bins fail = {1};
    }
    cp_size: coverpoint s {
      bins small[] = {0, 1} iff (guard);   // bins iff: counts only when guard is 1
      bins big     = {2};
      bins other   = default;              // value 3: excluded from the percentage
    }
    x_write_err: cross cp_write, cp_err {
      ignore_bins no_read_err = binsof(cp_write.rd) && binsof(cp_err.fail);
    }
    x_size_write: cross cp_size, cp_write {
      ignore_bins skip_big_rd = binsof(cp_size) intersect {2} && binsof(cp_write) intersect {0};
    }
  endgroup
  cg_txn cov_txn = new;

  // Probe C: covergroup embedded in a class, sampled from a class method
  class txn_cov;
    covergroup cg with function sample(bit [1:0] k);
      cp_kind: coverpoint k { bins kinds[] = {[0:$]}; }
    endgroup
    function new();
      cg = new;
    endfunction
    function void write(bit [1:0] k);
      cg.sample(k);
    endfunction
  endclass
  txn_cov tc = new;

  initial forever #5ns clk = ~clk;

  initial begin
    // Probe A stimulus: values change on the falling edge, are sampled on the rising edge
    sel = 0; waits = 1;        // sampled at t=5 with sel=0 -> guard false, nothing counted
    @(negedge clk);
    sel = 1; waits = 0;        // sampled at t=15 -> bin zero
    @(negedge clk);
    sel = 1; waits = 5;        // sampled at t=25 -> bin many
    @(negedge clk);
    sel = 0;

    // Probe B stimulus
    cov_txn.sample(0, 0, 0, 1);  // rd, ok,  size 0 (guard 1)
    cov_txn.sample(1, 0, 1, 0);  // wr, ok,  size 1 but guard 0 -> small[1] must NOT count
    cov_txn.sample(1, 1, 2, 1);  // wr, fail, size 2
    cov_txn.sample(0, 0, 3, 1);  // rd, ok,  size 3 -> default bin, not counted

    // Probe C stimulus
    tc.write(0);
    tc.write(3);

    $display("A cp_waits      %0.2f (expect 66.67)", cov_clocked.cp_waits.get_inst_coverage());
    $display("A instance      %0.2f (expect 66.67)", cov_clocked.get_inst_coverage());
    $display("B cp_size       %0.2f (expect 66.67)", cov_txn.cp_size.get_inst_coverage());
    $display("B x_write_err   %0.2f (expect 100.00)", cov_txn.x_write_err.get_inst_coverage());
    $display("B x_size_write  %0.2f (expect 40.00)", cov_txn.x_size_write.get_inst_coverage());
    $display("B instance      %0.2f (expect 81.33)", cov_txn.get_inst_coverage());
    $display("B type          %0.2f (expect 81.33)", cov_txn.get_coverage());
    $display("C cp_kind       %0.2f (expect 50.00)", tc.cg.cp_kind.get_inst_coverage());
    $finish;
  end
endmodule
```

Build and run it with the research's own commands plus the project's `--timescale 1ns/1ps` flag (`docs/architecture.md` section 2); the probe's percentages do not depend on time units, so the flag changes nothing in the printout:

```bash
cd ~/dev/amba-bridge-uvm-vip/sandbox/03_cg_probe
```

```bash
verilator --binary --timescale 1ns/1ps --coverage-user --top-module cg_probe cg_probe.sv
```

```bash
./obj_dir/Vcg_probe
```

```bash
verilator_coverage --report summary coverage.dat
```

```bash
verilator_coverage --annotate cov_annotated --annotate-min 1 coverage.dat
```

Expected printout: `A cp_waits 66.67`, `A instance 66.67`, `B cp_size 66.67`, `B x_write_err 100.00`, `B x_size_write 40.00`, `B instance 81.33`, `B type 81.33`, `C cp_kind 50.00`. How the research derived them: A hits bins `zero` and `many` of three, 2/3. B has `cp_write` 2/2, `cp_err` 2/2, `cp_size` 2/3 because the guard suppresses `small[1]`, `x_write_err` 3/3 after the read-with-error tuple is removed, `x_size_write` 2/5, and the instance is the average of the five, 81.33; type coverage equals instance coverage because there is one instance. C hits two of four kinds. If a line prints 100.00 where 66.67 is expected, the `iff` is not honored. If `B type` prints 0.00, the installed Verilator is older than 5.054, and a COVERIGN warning during the build means the same. The summary must show a `covergroup` row with a nonzero total, which proves that `--coverage-user` published the bins.

What the probe proves for the project's coverage classes: `iff` on a coverpoint (A), `with function sample(...)` with scalar arguments (B), `bins other = default` excluded from the percentage (B), a cross with `ignore_bins` written as `binsof(...) intersect {...}` and as `binsof(cp.bin)` (B), a covergroup embedded in a class with `cg = new` in the constructor and `sample()` called from a method (C), `$` as a range bound (A and C), and `get_inst_coverage()` on an instance, a coverpoint and a cross. That is exactly the shape `apb_coverage`, `axi4l_coverage` and `ahb_coverage` take in `docs/architecture.md` section 8.

---

## 12. Assertions on Verilator

An **assertion**, written `assert property`, checks a rule over clock cycles; its **action block** is the `else` statement that runs when the rule fails. Verilator has assertions enabled by default since release 5.038; `--no-assert` would turn them off, and the Makefile never passes it.

What Verilator does on a failure depends on whether the assertion has an action block:

- Without one, Verilator prints its own message, `[time] %Error: <file>:<line>: Assertion failed in <hierarchy>: ...`, and calls `$stop` unless the build used `--no-stop-fail` ("Don't call $stop when assertion fails. Simulation will continue."). The run-time plusarg `+verilator+error+limit+<N>` sets how many such non-fatal errors are allowed before the simulation exits; it defaults to 1, so by default the first failure ends the run.
- With an action block, Verilator runs your block and prints nothing of its own.

This project therefore gives every assertion an action block that calls the `uvm_error` macro with the checker's id (`APB_SVA`, `AXI4L_SVA` or `AHB_SVA`), as `docs/architecture.md` section 8.10 specifies. The failure then counts in the UVM report summary, the base test's banner says `=== TEST FAILED ===`, the Python runner can name the checker, and the simulation runs to completion so that one run reports every failure. Once every assertion has such a block, `--no-stop-fail` and `+verilator+error+limit` change nothing, which is why neither appears in the Makefile.

Inside an action block, plain signal names show the values after the clock edge, because action blocks run after the design's nonblocking updates. `$sampled(x)` gives the value the assertion actually saw. Always print `$sampled` values.

Create `sandbox/04_sva_probe/sva_probe.sv`:

```systemverilog
import uvm_pkg::*;
`include "uvm_macros.svh"

class sva_probe_test extends uvm_test;
  `uvm_component_utils(sva_probe_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    #100ns;
    phase.drop_objection(this);
  endtask
endclass

module sva_probe;
  logic clk = 1'b0;
  logic a = 1'b0;
  logic b = 1'b0;

  always #5ns clk = ~clk;

  // Stimulus: a is high for one cycle, b is high in the cycle after it.
  initial begin
    repeat (2) @(posedge clk);
    a <= 1'b1;
    @(posedge clk);
    a <= 1'b0;
    b <= 1'b1;
    @(posedge clk);
    b <= 1'b0;
  end

  // Passes: b follows a one cycle later.
  a_pass: assert property (@(posedge clk) a |-> ##1 b)
    else `uvm_error("PROBE_SVA", $sformatf("%m a_pass: a=%0b b=%0b", $sampled(a), $sampled(b)))

  // Fails on purpose: it claims b is low one cycle after a.
  a_fail: assert property (@(posedge clk) a |-> ##1 !b)
    else `uvm_error("PROBE_SVA", $sformatf("%m a_fail: a=%0b b=%0b", $sampled(a), $sampled(b)))

  initial run_test();
endmodule
```

The rules are written `a |-> ##1 b`, the only implication form this project uses (section 13 rule 3 of the specification). The stimulus drives with `<=` after `@(posedge clk)`, the project's one driving style. Build from the repository root with the section 6 command, swapping the file, the top and the build directory:

```bash
cd ~/dev/amba-bridge-uvm-vip
```

```bash
mkdir -p sim/build/sva_probe
```

```bash
verilator --binary -j 0 --timescale 1ns/1ps -Wno-fatal --trace-fst +define+UVM_NO_DPI +incdir+$UVM_HOME/src verilator/uvm_waivers.vlt $UVM_HOME/src/uvm_pkg.sv sandbox/04_sva_probe/sva_probe.sv --top-module sva_probe --Mdir sim/build/sva_probe -CFLAGS -I$(brew --prefix lz4)/include -LDFLAGS -L$(brew --prefix lz4)/lib
```

```bash
sim/build/sva_probe/Vsva_probe +UVM_TESTNAME=sva_probe_test
```

Expected: exactly one `UVM_ERROR` line and a summary that counts it:

```
UVM_ERROR sandbox/04_sva_probe/sva_probe.sv(42) @ 35: reporter [PROBE_SVA] sva_probe a_fail: a=0 b=1
...
UVM_ERROR :    1
UVM_FATAL :    0
```

The number in parentheses is the line of the `a_fail` action block. The time after `@` is the edge at which the consequent was checked, 35 ns; depending on how the simulator formats time it may print as `35` or as `35000` picoseconds. The hierarchy field says `reporter` because a message from module code is attributed to UVM's top-level reporter. `%m` prints the scope, `sva_probe` or `sva_probe.a_fail` depending on the tool. `a_pass` prints nothing, and no `%Error` line and no `$stop` appear, because both assertions have action blocks. No `=== TEST PASSED ===` banner appears here either; that line comes from the project's base test, which this probe does not have.

Two more facts for the checkers you will write. Verilator binds a checker only "to a target module name, not to an instance path", which is why section 8.10 of the specification binds `apb_sva` to `apb_requester` and so on. And every checker prints `checker alive: %m` once at time zero so the log proves the bind took effect, because a bind to a module that is never elaborated is silently ignored. Labeled `cover property` statements become user coverage points in `coverage.dat` when the build has `--coverage-user`.

---

## 13. First-build errors and their fixes

| What you see | Cause | Fix |
|---|---|---|
| An error with the code `NEEDTIMINGOPT` | `verilator` was run without `--binary` or `--timing` on code that has delays or `@(posedge ...)`. | Build through the Makefile; `--binary` includes `--timing`. |
| A warning with the code `TIMESCALEMOD` | Some compiled files declare a `timescale` and others do not. | No file in this project has a `timescale` directive (specification section 2); the unit comes from `--timescale 1ns/1ps`, which the Makefile passes. Remove any directive you copied from a tutorial. Whether the UVM library's own files ever trigger this is UNVERIFIED; the fix is the same. |
| `'lz4.h' file not found`, or a link error naming `lz4` (exact wording UNVERIFIED) | lz4 is missing, or the build line lacks the `-CFLAGS` and `-LDFLAGS` pair. | Install lz4 with the block in section 2.5; build through the Makefile, which passes both flags. |
| `-Info: ...: $dumpvar ignored, as Verilated without --trace` | The model was built without `--trace-fst`. | Build through the Makefile; rebuild. |
| `%Warning: $dumpvar ignored as not preceded by $dumpfile` | `$dumpvars` came before `$dumpfile`. | Use the block of section 9 unchanged. |
| A run-time error naming the solver or `z3` at the first `randomize()` (exact wording UNVERIFIED) | z3 is not installed or not on PATH. | Install z3 with the block in section 2.4; open a new Terminal; rerun without rebuilding. |
| A warning with the code `COVERIGN` and text starting `Unsupported:`, then (without `-Wno-fatal`) `%Error: Exiting due to ...` | A covergroup construct Verilator parsed but ignored: `iff` on a transition or default bin, a bin array over a 32-bit value, a cross of a variable that has no coverpoint. | Rewrite within rule 4 of specification section 13. Never add `-Wno-COVERIGN`; it drops coverage silently. |
| An error with the code `UNSUPPORTED` and text starting `Unsupported:` | A construct outside Verilator's support: an SVA operator outside rule 3, covergroup inheritance, a `dist` constraint, a clocking block through a virtual interface. | Rewrite within specification section 13. If the construct is listed there as allowed, confirm `verilator --version` says 5.054. |
| A warning with the code `MULTIDRIVEN` | One signal is driven from more than one block, or from both the testbench and the design, for example a driver and a top both assigning an interface signal. | One driver per signal; check the interface wiring in the top and the completer or driver code. |
| `%Error: Exiting due to N warning(s)` with no `-Wno-fatal` on the line | A hand-typed build line without `-Wno-fatal`. | Build through the Makefile. Then read the warnings that are in your own files and fix them. |
| `UVM_FATAL ... [NOCOMP] No components instantiated. You must either instantiate at least one component before calling run_test or use ...` | No `+UVM_TESTNAME` on the run line, or misspelled. | Add `+UVM_TESTNAME=<test>`, which `make run TEST=<test>` does. |
| `UVM_FATAL ... [INVTST] Requested test from command line +UVM_TESTNAME=<name> not found.` | The class name is misspelled, its package is not in the file list, or the class lacks `uvm_component_utils`. | Fix the name; check the `.f` file; check the macro. |
| A run-time crash about a null object or a null handle (exact wording UNVERIFIED) | A UVM handle used before `create`, or a virtual interface that `uvm_config_db::get` never filled because the type or the path differs from the `set`. | Check the return value of every `get` with `uvm_fatal`; write the virtual interface type identically on both sides (`virtual apb_if`); create before use. |
| `brew: command not found` | Homebrew's PATH line is missing. | Section 2.2, the `shellenv` line; open a new Terminal. |
| `%Error: Cannot find include file: ...` | A `+incdir+` line is missing from the `.f` file, or an `include` sits outside the package. | Add the folder to the `.f` file; keep includes inside the package body. |
| `*** missing separator` from make | A recipe line starts with spaces. | Replace the leading spaces with one tab. |

---

## 14. Build-time expectations

Honest numbers: the first UVM build compiles the whole UVM library to C++ and takes several minutes on an Apple Silicon Mac; a rebuild after an edit to your own files takes one to three minutes, because Verilator regenerates the C++ and the compiler rebuilds what changed. These are estimates from the research, not measurements. The roadmap has you measure them in Phase 1 and write the measured numbers into the README. Runs are fast by comparison: a smoke test finishes in seconds.

Measure with the shell's `time` keyword:

```bash
time make compile TOP=tb_apb_unit
```

```bash
time make run TOP=tb_apb_unit TEST=apb_smoke_test
```

zsh prints a line ending in `total`; the number just before that word is the wall-clock time in seconds. Measure each build twice: the first build after `make clean`, and a rebuild after touching one testbench file. Also time one run with `WAVES=1` and one without (section 9). Plan your working rhythm around the numbers: batch small edits, and read the previous log while the compiler runs.

---

## 15. Pitfalls

1. **Running anything inside Google Drive.** The repository lives at `~/dev/amba-bridge-uvm-vip`. Synced folders slow every build and trace and make git noisy.
2. **Typing the build line by hand.** One missing flag gives a wrong binary that looks fine. `make compile` or nothing.
3. **Forgetting the seed.** Verilator defaults to seed 1, so ten "random" runs without `SEED=` are the same run ten times.
4. **Expecting `+UVM_VERBOSITY` to work on its own.** Under `UVM_NO_DPI` only `+UVM_TESTNAME` reaches UVM. The base test reads the rest.
5. **Reading the Verilator Changes file from the master branch.** Items under the "5.055 devel" heading are not in your Homebrew 5.054.
6. **Reusing a build directory across defines.** The Makefile's `BUILD_KEY` prevents it; do not bypass it with a hand-typed `--Mdir`.
7. **Running two simulations in one directory.** The second `coverage.dat` and `waves.fst` overwrite the first. The Makefile's `RUN_DIR` prevents it.
8. **Using `--trace`.** It is deprecated; use `--trace-fst`, and never `--trace-fst` and `--trace-vcd` in one build.
9. **Looking for `TOP` at the root of the waveform.** The root is your top module.
10. **Expecting `$dumpvars(1, ...)` or `$dumpoff` to limit the trace.** Verilator ignores both.
11. **An old Surfer.** Below 0.7.0 it crashes on files from Verilator 5.048 and newer; check the version with the `surfer -V` block of section 2.6 and, if it is older, upgrade it:

    ```bash
    brew upgrade surfer
    ```

12. **Killing a run with Ctrl-C to look at the waves.** The FST may be truncated (UNVERIFIED for the new writer); let the run reach `$finish` or the UVM timeout.
13. **Silencing COVERIGN.** The warning means the coverage you think you have is not being collected.
14. **Forgetting `--coverage-user`.** Everything compiles, `get_inst_coverage()` prints sensible numbers, and `coverage.dat` has no covergroup bins. Use `COV=1`.
15. **Running `verilator_coverage --annotate` from another directory.** It opens the sources by the relative paths stored in the data; run it from the repository root.
16. **Committing `sim/`, `uvm/` or `obj_dir/`.** The git note's `.gitignore` lists them; check `git status` before every commit.

---

## 16. Checklist

You are done with this note when every line below is true on your Mac:

- [ ] `sw_vers` shows 26.7.1 or newer and `uname -m` shows `arm64`.
- [ ] `verilator --version` prints `Verilator 5.054 2026-11-01` or newer; `z3 --version`, `brew --prefix lz4`, `surfer -V` (0.7.0 or newer), `gh --version`, `python3 --version` (3.13 or newer, from `/opt/homebrew/bin/python3`) and `code --version` all print versions; `which verible-verilog-format` prints a path.
- [ ] `.vscode/settings.json` exists with the content of section 2.10.
- [ ] `scripts/get_uvm.sh` exists, `echo $UVM_HOME` prints the `uvm/uvm-core` path, and `ls $UVM_HOME/src/uvm_pkg.sv` succeeds.
- [ ] `verilator/uvm_waivers.vlt` exists with its two lines.
- [ ] `sandbox/00_hello/hello.sv` prints its hello line (`Hello from SystemVerilog` for the Phase 0 module, or `... after 3 clock edges at 25 ns` if you also typed the section 5 version).
- [ ] `sandbox/02_uvm_hello/tb_hello.sv` prints the `[HELLO] UVM is alive` line and a summary with `UVM_ERROR :    0` and `UVM_FATAL :    0`, and the `HELLO` line still prints with `+UVM_VERBOSITY=UVM_NONE`.
- [ ] `Makefile` exists; `make -n compile TOP=tb_apb_unit` prints the rule 8 line, and `make vars` with a `DEFINES=` value and `COV=1` prints the expected `BUILD_KEY`.
- [ ] `sandbox/01_sv/rand_demo.sv` (Phase 1 exercise 7; `rand_probe.sv` from section 10 is the optional equivalent) prints different values for seeds 1 and 2, every address aligned and inside the range.
- [ ] `sandbox/03_cg_probe` prints the eight expected percentages, and `verilator_coverage --report summary coverage.dat` shows a `covergroup` row.
- [ ] `sandbox/04_sva_probe` logs exactly one `UVM_ERROR` with id `PROBE_SVA` and no `%Error` line.
- [ ] You have measured one build time and one run time with `time` and written them down.

---

## Appendix: if you ever get access to a commercial simulator

Everything in this project is written to the subset of SystemVerilog and UVM that Verilator 5.054 and the commercial simulators share: no clocking blocks, no X checks, the SVA, covergroup and constraint subsets of `docs/architecture.md` section 13, and the UVM 1800.2 API. The same files should compile there behind a different build line, because those tools ship UVM precompiled and read a file list with `-f` too. Three things would change. Their command-line processor is real, so `+UVM_VERBOSITY`, `+UVM_TIMEOUT` and the `+uvm_set_*` plusargs reach the library directly, and the base test's own reading of `+UVM_VERBOSITY` becomes redundant but harmless. They are four-state, so X checks become possible: an assertion that a bus signal is never X after reset would mean something there, while on Verilator it can never fire. And seeds, waveform formats and coverage databases are tool-specific, so a regression there needs that tool's seed flag and merge tool, while the UVM log lines the Python runner parses stay the same. Nothing in the design or the testbench itself needs to change.
