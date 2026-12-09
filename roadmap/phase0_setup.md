# Phase 0: Setup

Result when done: every tool verified or installed, a GitHub account with SSH login, the repository created locally at `~/dev/amba-bridge-uvm-vip` and pushed to GitHub, and one Verilator run.

Most of the tools are already on your Mac (a read-only check on 2026-11-06 found macOS 26.7.1 on Apple Silicon, the Xcode Command Line Tools, Homebrew 5.1.7, Verilator 5.054, lz4, GTKWave, git and python3). Every install step therefore starts with a verify command: if the version prints, skip the install.

Estimate: one weekend.

---

### Step 0.1: Confirm what the Mac already has

**Goal:** know exactly which tools and versions are present before changing anything.

**Read:** toolchain note, sections 1 and 2.

**Do:**

1. Open Terminal: press Command and Space together, type `Terminal`, press Return.
2. Run each command on its own and keep the output:
   ```bash
       uname -m
   ```
3. Write down which commands printed "command not found". Expected: `gh` and possibly `code`; `brew list` will not list `z3`, `surfer` or `gh`.

**Check:** `uname -m` prints `arm64`; `verilator --version` prints `Verilator 5.054 2026-11-01`; `brew --version` prints a version. If Verilator prints an older version, run `brew upgrade verilator` and check again. If `df -h ~` shows less than 20 GB available, free space before Phase 1.

**Report:** all outputs, in order.

- [x] 0.1 done

---

### Step 0.2: Install what is missing

**Goal:** z3 (constraint solver for `randomize()`), Surfer (waveform viewer), the GitHub CLI, Homebrew Python, Visual Studio Code with its SystemVerilog extension, and verible (formatter and linter used by the extension).

**Read:** toolchain note, section 2.

**Do:**

1. ```bash

   brew install z3
       ```
2. ```bash

   brew install surfer
       ```
3. ```bash

   brew install gh
       ```
4. ```bash

   brew install python
   ```
   Also run:

   It must print `/opt/homebrew/bin/python3`. If `python3 --version` still prints `3.9.x` or `which python3` prints `/usr/bin/python3`, the `brew shellenv` line of the toolchain note, section 2.2, is missing from `~/.zprofile`; add it, open a new Terminal window and run both commands again.
   ```
5. Visual Studio Code, only if `code --version` failed in 0.1:
   ```bash
       brew install --cask visual-studio-code
   ```
   ```
   Open VS Code (Command and Space, type `Visual Studio Code`). Press Command+Shift+P, type `shell command`, choose **Install 'code' command in PATH**.
   ```
6. In VS Code press Command+Shift+X, search `mshr-h.VerilogHDL`, click **Install**. Then install verible, which the extension uses:
   ```bash
       brew tap chipsalliance/verible
   ```
7. Verify everything:
   ```bash
       brew list --versions z3 surfer gh python lz4 verilator verible
   ```

**Check:** every command prints a version. `python3 --version` prints 3.13 or newer and `which python3` prints `/opt/homebrew/bin/python3`, both in a new Terminal window.

**Commit:** nothing yet (no repository).

**Report:** the output of the verify commands.

- [x] 0.2 done

---

### Step 0.3: GitHub account and privacy settings

**Goal:** an account whose name you are happy to put on a resume, protected by two-factor authentication, with a private email.

**Read:** git note, sections on the GitHub account.

**Do:**

1. If you have no account, create one at https://github.com/signup. Choose a professional username; it appears in every URL a recruiter sees. Use a personal email, not your employer's.
2. In GitHub: profile picture (top right) > **Settings** > **Password and authentication** > enable **Two-factor authentication** with an authenticator app (TOTP). Save the recovery codes somewhere safe.
3. **Settings** > **Emails**: tick **Keep my email addresses private** and **Block command line pushes that expose my email**. Copy the address GitHub shows under the first tick box; it looks like `12345678+yourname@users.noreply.github.com`. You need it in step 0.5.

**Check:** you can sign out and sign in again with the second factor; the noreply address is copied.

**Report:** your GitHub username (never a password or recovery code).

- [x] 0.3 done

---

### Step 0.4: Log the GitHub CLI in over SSH

**Goal:** `git push` works without typing a password, using an SSH key that the GitHub CLI creates for you.

**Read:** git note, section on `gh auth login` and SSH.

**Do:**

1. ```bash

   gh auth login
2. ```bash

   ssh -T git@github.com
3. If you chose a passphrase, store it in the macOS keychain so you are not asked on every push. Create the file `~/.ssh/config` with the lines from the git note (`Host github.com`, `AddKeysToAgent yes`, `UseKeychain yes`, `IdentityFile ~/.ssh/id_ed25519`), then:
   ```bash
       ssh-add --apple-use-keychain ~/.ssh/id_ed25519
   ```

**Check:** step 2 prints `Hi <your username>! You've successfully authenticated, but GitHub does not provide shell access.`

**Report:** that line.

- [x] 0.4 done

---

### Step 0.5: Tell git who you are

**Goal:** every commit carries your name and your private GitHub email, new repositories start on a branch called `main`, and git never opens the `vi` editor on you.

**Do:**

1. ```bash

   git config --global user.name "Your Name"
       ```
2. ```bash

   git config --global user.email "12345678+yourname@users.noreply.github.com"
3. ```bash

   git config --global init.defaultBranch main
       ```
4. ```bash

   git config --global core.editor nano
       ```
5. ```bash

   git config --global --list
       ```

**Check:** the four settings are listed.

**Report:** the output of item 5.

- [x] 0.5 done

---

### Step 0.6: Create the repository folder and the first commit

**Goal:** the project lives at `~/dev/amba-bridge-uvm-vip`, outside Google Drive (sync tools corrupt git repositories, and the space in `My Drive` breaks tool file lists), with the plan, the spec and the notes inside it.

**Read:** git note, sections on creating a repository and on `.gitignore`.

**Do:**

1. ```bash

   mkdir -p ~/dev/amba-bridge-uvm-vip
   ```
   This folder is `$REPO` from now on. Every later command assumes you are in it.
   ```
2. Copy the plan and notes from your Google Drive folder (the folder that contains this file). In Terminal, with the path in quotes because it contains spaces:
   ```bash
       cp -R "$HOME/Library/CloudStorage/GoogleDrive-kapil.r.tripathy@gmail.com/My Drive/ClaudeAMBA/ROADMAP.md" "$HOME/Library/CloudStorage/GoogleDrive-kapil.r.tripathy@gmail.com/My Drive/ClaudeAMBA/roadmap" "$HOME/Library/CloudStorage/GoogleDrive-kapil.r.tripathy@gmail.com/My Drive/ClaudeAMBA/docs" .
   ```
   ```
   You should see `ROADMAP.md`, `roadmap` and `docs`.
   ```
3. Create the folder skeleton from the spec, section 9:
   ```bash
       mkdir -p rtl tb/common tb/apb tb/axi4l tb/ahb tb/env tb/apb_unit tb/tests tb/sva tb/top flist verilator scripts reports sandbox .vscode
   ```
4. Open the folder in VS Code:
   ```bash
       code .
   ```
   ```
   Create these files (File > New File, then save with the exact name):
   ```
   - `.gitignore`: the contents from the git note. It must ignore `sim/`, `uvm/`, `obj_dir/`, `*.log`, `*.fst`, `*.vcd`, `coverage.dat`, `__pycache__/`, `.venv/`, `.DS_Store`; it must **not** ignore `reports/` or `.vscode/settings.json`.
   - `README.md`: one title line `# AMBA Bridge Verification with Reusable UVM VIP` and one sentence `Work in progress; see ROADMAP.md.`
   - `LICENSE`: the MIT license text copied from https://choosealicense.com/licenses/mit/ as the git note, section 8.3, describes, with `[year]` replaced by `2026` and `[fullname]` by your name.
   - `CHANGELOG.md`: the Keep a Changelog header from the git note with one `## [Unreleased]` section.
   - `.vscode/settings.json`: the contents from the toolchain note, section 2.
5. Git does not track empty folders. Put a placeholder in each:
   ```bash
       find . -type d -empty -not -path './.git*' -exec touch {}/.gitkeep \;
   ```
6. Initialize and commit:
   ```bash
       git init -b main
   ```
   ```
   Read the list: it must not contain anything from `sim/`, `uvm/` or `obj_dir/` (there is nothing there yet, but the habit starts now).
   ```

**Check:** `git log --oneline` prints one line; `git status` prints `nothing to commit, working tree clean`.

**Report:** the output of `git status --short` from item 6 (before the commit) and of `git log --oneline`.

- [ ] 0.6 done

---

### Step 0.7: Publish the repository on GitHub

**Goal:** the repository exists on GitHub, `origin` points to it over SSH, and the main branch is pushed.

**Read:** git note, section on `gh repo create`.

**Do:**

1. From `$REPO`:
   ```bash
       gh repo create amba-bridge-uvm-vip --public --source=. --remote=origin --push --description "UVM verification of AXI4-Lite-to-APB and AHB-Lite-to-APB bridges with reusable VIP, SVA, coverage closure and bug injection"
   ```
2. ```bash

   git remote -v
       ```
3. ```bash

   gh repo view --web
       ```
4. Optional but recommended: in the browser, **Settings** > **Branches** > **Add branch protection rule** (or **Rules** > **Rulesets** if your account shows it): branch name pattern `main`, tick **Do not allow bypassing the above settings** only if offered, and make sure **Allow force pushes** and **Allow deletions** stay unticked. Save. The git note explains what this protects you from.

**Check:** the browser shows `README.md`, `ROADMAP.md`, `docs/` and `roadmap/`; `git remote -v` shows two lines starting with `origin` and containing `git@github.com:`.

**Report:** the repository URL.

- [ ] 0.7 done

---

### Step 0.8: First Verilator run

**Goal:** prove that Verilator compiles and runs a SystemVerilog file on this Mac, before any UVM.

**Read:** toolchain note, section 5 (its example also counts clock edges; the shorter module below is enough for this check, and the note's version is a good second exercise).

**Do:**

1. ```bash

   mkdir -p sandbox/00_hello
       ```
2. Create `sandbox/00_hello/hello.sv` with exactly:
   ```systemverilog
       module hello;
         initial begin
           $display("Hello from SystemVerilog");
           $finish;
         end
       endmodule
   ```
3. ```bash

   cd sandbox/00_hello
4. Look at what Verilator created:
   ```bash
       ls sandbox/00_hello/obj_dir | head
   ```
   ```
   `obj_dir` is generated output; `.gitignore` already excludes it.
   ```

**Check:** the run prints `Hello from SystemVerilog` and a line containing `$finish`; `git status --short` shows exactly one new entry, `?? sandbox/00_hello/` (git names the new folder, not the file inside it), and nothing from `obj_dir`.

**Commit:**

```bash
git add -A
```

```bash
git commit -m "Add Verilator hello world"
```

```bash
git push
```

**Report:** the complete terminal output of item 3, from the first command to the prompt after the last.

- [ ] 0.8 done

---

### Step 0.9: Phase 0 report

**Goal:** a short written summary so the next phase can be tailored to your machine.

**Do:** paste, in one message: the outputs of `verilator --version`, `python3 --version`, `gh --version`, `surfer --version`, `df -h ~`; the repository URL; how many hours per week you expect to spend; and anything that did not match this file.

**Check:** nothing to check; this is the hand-over to Phase 1.

- [x] 0.9 done

Phase 0 is complete when every box above is ticked and the ticks are committed:

```bash
git add roadmap/phase0_setup.md
```

```bash
git commit -m "Complete Phase 0 setup"
```

```bash
git push
```
