# Git and GitHub for this project

Git keeps the history of your files. GitHub keeps a copy of that history on the internet and shows it to recruiters. This note teaches both from nothing, for exactly the use this project makes of them. The roadmap tells you when to do each part. Most of it is done once, before any code exists; section 9 is what you repeat every working day.

Terms are defined the first time they appear and collected in section 17. Every command is typed in Terminal and run with Return. Nothing in this note needs the simulator.

---

## 0. Before you start

**Terminal** is the macOS app in which you type commands: press Command-Space, type Terminal, press Return. The program inside Terminal that reads your commands is the **shell**; on macOS it is zsh. A command is one line followed by Return. Never type the `$` or `%` prompt you see in tutorials; type only what follows it.

Your **home directory** is your personal folder, written `~`. On this Mac it is `/Users/<your short name>`. `~/dev` therefore means a folder named `dev` directly inside your home.

Some steps edit a text file. This note uses **nano**, a small editor that runs inside Terminal. `nano FILE` opens the file, or creates it when it does not exist. Type or paste the text. Control-O then Return saves. Control-X exits. These three keys are all you need.

Two words you will meet immediately. A **repository** is a folder whose history git tracks; the history lives in a hidden sub-folder named `.git` inside it. A **commit** is one recorded snapshot of the folder with a message, an author and a time.

---

## 1. What git is

Git is a program that records snapshots of a folder. Each snapshot is a commit. You choose which changed files go into the next commit, you write a one-line message saying what the commit does, and git stores the result. You can look at any old commit, compare two commits, and go back to a state that worked. Git runs entirely on your Mac and needs no network and no account. Nearly every software and hardware team uses it, so a recruiter expects a readable git history, not a zip file.

---

## 2. What GitHub is

GitHub is a website that stores a copy of your repository and shows your code, commits and documentation in a browser. On top of git it adds pull requests, releases and a profile page. Your repository will be public, so anyone with the link can read it; that is the point of a portfolio. **GitHub CLI**, the program `gh`, is GitHub's official command-line tool. It logs you in, creates repositories and opens pull requests without leaving Terminal. GitHub is not git: git works without GitHub, and GitHub only holds a copy of what git produced.

---

## 3. Where the repository lives

The repository lives at `~/dev/amba-bridge-uvm-vip`, exactly as `docs/architecture.md` section 3.2 says. `~/dev` is a plain folder on the local disk that no cloud service touches.

Your current project folder is inside Google Drive: `~/Library/CloudStorage/GoogleDrive-<account>/My Drive/ClaudeAMBA`. That path is Google Drive for desktop's streaming location on macOS. A git repository must never be created there, and never inside iCloud Drive, OneDrive or Dropbox either. Do not use `~/Desktop` or `~/Documents` when iCloud's "Desktop & Documents Folders" sync is on.

Why. The `.git` folder holds thousands of small files that git creates and renames in a precise order within milliseconds. A sync client copies files one at a time. It can upload a half-written file, create a "conflicted copy" duplicate inside `.git`, or replace a file that has not been opened for a while with a cloud-only placeholder. In Drive's "Stream files" mode, files are primarily stored in the cloud and downloaded when accessed, and old `.git` object files are never accessed until the day you need them. The official Git FAQ, under the question "How do I sync a working tree across systems?", says a cloud syncing service "can cause corruption, such as missing objects, changed or added files, broken refs".

There is a second reason specific to this project. `My Drive` contains a space, and `docs/architecture.md` section 3.2 forbids a path with spaces because the build tools split such paths at the space.

Do not try to exclude `.git` from syncing as a workaround. Drive for desktop has no per-folder ignore, and your working files would still be synced in the middle of an edit.

What goes where:

- Code, scripts and the documentation that belongs to the repository: `~/dev/amba-bridge-uvm-vip`. Pushing to GitHub at the end of every session is the backup.
- Notes, the Arm specification PDFs, screenshots, a study journal: keep them in Google Drive, outside the repository. Small Markdown notes may also live inside the repository under `docs/`.
- An extra copy of the whole history in Drive is safe when it is a single file; section 13 shows how.

Create the parent folder now:

```bash
mkdir -p ~/dev
```

`-p` creates the folder only when it is missing, so the command is safe to repeat.

---

## 4. Check the tools and install gh

Three programs are needed: git, Homebrew and gh. Check what is present.

```bash
git --version
```

Expected: a line starting `git version 2.`. Apple's Command Line Tools ship git 2.50.1 and Homebrew's git is 2.51.0 or newer; both are fine, because the newest command this project uses, `git init -b`, has existed since git 2.28. If the command prints `command not found` or offers to install developer tools, follow the toolchain note first.

```bash
brew --version
```

Expected: `Homebrew 5.` or newer. On this Mac Homebrew 5.1.7 is already installed and the line `eval "$(/opt/homebrew/bin/brew shellenv)"` is already in `~/.zprofile`. If brew is missing, install it as the toolchain note describes before continuing.

```bash
brew install gh
```

```bash
gh --version
```

Expected: a line starting `gh version 2.103.3` or newer. Later, `brew upgrade gh` updates it.

---

## 5. The GitHub account

Do this in a browser before touching gh. Three things: create the account, turn on two-factor authentication, hide your email.

### 5.1 Sign up

Go to https://github.com/signup. Enter your email, create a password, choose a username, and verify the email address when GitHub asks. Signing in with Google or Apple also works for a free account.

The username becomes part of every URL, `github.com/USERNAME/amba-bridge-uvm-vip`, and is what recruiters see. Pick something professional and short, in lower-case letters, digits and hyphens. Changing it later breaks every old link to your profile.

### 5.2 Two-factor authentication

Click your profile picture > Settings > Password and authentication > Two-factor authentication. GitHub requires two-factor authentication for everyone who contributes code on GitHub.com and gives a 45-day window once it selects your account; do it now instead. GitHub recommends a time-based one-time password app, called TOTP, as the primary method; passkeys and security keys cannot yet be the primary method. Save the recovery codes in a password manager. Never put them in the repository.

### 5.3 Hide your email

Click your profile picture > Settings > Emails. Tick **Keep my email addresses private**. The page then shows your private address of the form `ID+USERNAME@users.noreply.github.com`, where ID is a number GitHub assigns. Write it down; section 6 needs it.

Also tick **Block command line pushes that expose my email**. GitHub then rejects any push whose newest commit carries your real address. That is a safety net, but it blocks your very first push unless git already uses the noreply address, which is why section 6 comes next.

---

## 6. Tell git who you are

Every commit records a name and an email. Set them once for all repositories; `--global` writes to `~/.gitconfig`.

```bash
git config --global user.name "Firstname Lastname"
```

A real name is normal for a portfolio.

```bash
git config --global user.email "12345678+yourname@users.noreply.github.com"
```

Replace the address with the one GitHub showed you in section 5.3. Your real email also works when it is verified on your account, but then the safety net of section 5.3 must stay off.

```bash
git config --global init.defaultBranch main
```

A **branch** is a named line of commits, and `main` is the one every project treats as the truth. Git's compiled-in name for the first branch is still `master`, which the git-init manual says changes to `main` in Git 3.0. This setting makes `main` the default now, so your repository matches GitHub and the rest of this note.

```bash
git config --global core.editor "nano"
```

When a git command needs a message and you did not pass `-m`, git opens an editor. Without this setting it opens vi, whose keys trap beginners; pitfall 10 tells you how to escape if that happens anyway.

```bash
git config --global --list
```

Expected lines: `user.name=...`, `user.email=...`, `init.defaultbranch=main`, `core.editor=nano`. Git prints keys in lower case.

One optional pair of commands stops macOS Finder files from appearing in any repository. Git reads `~/.config/git/ignore` as a global ignore file:

```bash
mkdir -p ~/.config/git
```

```bash
echo ".DS_Store" >> ~/.config/git/ignore
```

---

## 7. Connect gh to GitHub over SSH

An **SSH key** is a pair of files. The private file stays on your Mac and is never shared, emailed or committed. The public file, the one ending in `.pub`, is uploaded to GitHub. Together they prove to GitHub that it is you without a password. gh creates and uploads the key for you.

### 7.1 gh auth login

```bash
gh auth login
```

Answer the prompts. Arrow keys move, Return selects. The prompt texts below were read from the gh source on 2026-11-06.

| Prompt | Answer |
|--------|--------|
| `Where do you use GitHub?` | GitHub.com |
| `What is your preferred protocol for Git operations on this host?` | SSH |
| `Generate a new SSH key to add to your GitHub account?` | Yes |
| `Enter a passphrase for your new SSH key (Optional):` | choose a passphrase and remember it |
| `Title for your SSH key:` | a name you will recognize later, such as `MacBook 2026` |
| `How would you like to authenticate GitHub CLI?` | Login with a web browser |

The third prompt appears only when `~/.ssh` holds no key yet. If a key already exists you see `Upload your SSH public key to your GitHub account?` with your key files listed; pick your key. gh names the new key `id_ed25519`. Its folder being `~/.ssh` is UNVERIFIED from the gh source, but it is the standard location and the `ls` below confirms it. An empty passphrase works but is less safe. HTTPS also works as the protocol, but SSH is the industry norm and is what section 7.2 tests.

After the last prompt gh prints:

```text
! First copy your one-time code: XXXX-XXXX
Press Enter to open github.com in your browser...
```

Copy the code and press Return. Your browser opens https://github.com/login/device. Paste the code and click the button that authorizes GitHub CLI; the exact button labels are UNVERIFIED. If the browser does not open, gh prints `Failed opening a web browser at ...` and `Please try entering the URL in your browser manually`; do that.

Back in Terminal gh prints `Authentication complete.`, `Configured git protocol`, `Uploaded the SSH key to your GitHub account: ...` and `Logged in as USERNAME`. The login token is stored in the macOS keychain.

```bash
gh auth status
```

This prints the account you are logged in as. Run it whenever gh behaves oddly.

```bash
ls ~/.ssh
```

Expected: `id_ed25519` and `id_ed25519.pub` among the files. If they are missing, gh put the key elsewhere; search with `ls -la ~` for a folder named `.ssh` and adjust the paths in section 7.3.

### 7.2 Test the connection

```bash
ssh -T git@github.com
```

The first time, ssh has never seen GitHub's server and asks you to trust it:

```text
The authenticity of host 'github.com (IP ADDRESS)' can't be established.
ED25519 key fingerprint is SHA256:+DiY3wvvV6TuJJhbpZisF/zLDA0zPMSvHdkr4UvCOqU.
```

Compare the fingerprint with GitHub's published ones. Ed25519: `SHA256:+DiY3wvvV6TuJJhbpZisF/zLDA0zPMSvHdkr4UvCOqU`. ECDSA: `SHA256:p2QAMXNIC1TJYWeIOttrVc98/R1BUFWu3/LiyKgUfQM`. RSA: `SHA256:uNiVztksCsDhcc0u9e8BujQXVUpKZIDTMczCvj3tD2s`. If it matches, type `yes` and press Return. The expected last line is:

```text
Hi USERNAME! You've successfully authenticated, but GitHub does not provide shell access.
```

That is success. The command exits with code 1, which GitHub documents as normal, because GitHub offers no shell. Always connect as `git@github.com`, never as your username.

### 7.3 Stop macOS asking for the passphrase

gh generated the key, but its login flow contains no step that adds the key to the ssh-agent or the keychain. This is inferred from the absence of such code in the gh source, so it is UNVERIFIED; the symptom, if true, is a passphrase prompt on every push. The **ssh-agent** is a background program that holds your unlocked key. Three steps, from GitHub's macOS instructions, fix it for good.

```bash
eval "$(ssh-agent -s)"
```

```bash
touch ~/.ssh/config
```

```bash
nano ~/.ssh/config
```

Make the file contain:

```text
Host github.com
  AddKeysToAgent yes
  UseKeychain yes
  IdentityFile ~/.ssh/id_ed25519
```

Omit the `UseKeychain` line when your key has no passphrase. Save with Control-O, Return, then exit with Control-X.

```bash
ssh-add --apple-use-keychain ~/.ssh/id_ed25519
```

Type the passphrase once; macOS stores it in the keychain. The flag is spelled `--apple-use-keychain` on macOS 12 and later; older guides show `-K`. Without a passphrase run this instead:

```bash
ssh-add ~/.ssh/id_ed25519
```

---

## 8. Create the repository

### 8.1 Initialize

```bash
mkdir -p ~/dev/amba-bridge-uvm-vip
```

```bash
cd ~/dev/amba-bridge-uvm-vip
```

```bash
git init -b main
```

Expected: `Initialized empty Git repository in /Users/<you>/dev/amba-bridge-uvm-vip/.git/`. `-b main` names the first branch; with the setting from section 6 it is redundant, and harmless.

Every command in the rest of this note is typed inside this folder. In a new Terminal window, run `cd ~/dev/amba-bridge-uvm-vip` first. `pwd` prints where you are.

### 8.2 .gitignore, before the first simulation ever runs

A **.gitignore** file lists patterns of files that git must treat as if they did not exist. Simulator builds, run directories, logs and waveforms are large, change on every run and can be regenerated, so they never belong in history. Write the file now, because a pattern only affects files git does not already track; a build directory committed by accident has to be removed by hand, as pitfall 1 shows.

Pattern rules from the gitignore manual: one pattern per line; `#` starts a comment; a trailing `/` matches only directories; a leading `/` anchors the pattern to the folder holding the `.gitignore`, here the repository root; a pattern with no slash matches at any depth; `*` matches anything except `/`; a leading `!` re-includes something an earlier line excluded, unless that line excluded a parent directory.

```bash
nano .gitignore
```

```gitignore
# Build and run output, docs/architecture.md section 9: sim/build/<key>/ and sim/runs/...
/sim/
# The Accellera UVM library, fetched by scripts/get_uvm.sh; never commit a copy
/uvm/
# Verilator output from exercises run outside the Makefile, at any depth
obj_dir/
coverage.dat
# Waveforms
*.vcd
*.fst
*.fst.hier
# Logs
*.log
# Python
__pycache__/
*.py[codz]
.venv/
.pytest_cache/
# macOS Finder files
.DS_Store
._*
# Editors: ignore everything in .vscode/ except the shared settings file
.vscode/*
!.vscode/settings.json
*.swp
*~
```

Three things this file deliberately leaves out. `reports/` is absent: `docs/architecture.md` section 3.2 commits `reports/regression_summary.md`, `reports/coverage_summary.md`, `reports/bug_matrix.md` and `reports/merged.dat`, so neither `reports/` nor `*.dat` nor `*.md` may ever appear here; the `coverage.dat` line is a full file name and does not match `merged.dat`. `.vscode/` as a whole is absent: `.vscode/settings.json` is committed, so the file ignores the directory's contents with `.vscode/*` and re-includes the one file, which works because `.vscode/*` excludes the files inside, not the directory itself. Other simulators' output names are absent because Verilator is the only simulator; the github/gitignore templates list them if you ever need one.

The Verilator lines matter outside the Makefile too. Exercises in `sandbox/` run Verilator directly, and Verilator writes to `obj_dir/` in the current folder unless told otherwise, so that pattern is unanchored on purpose.

Test the file after your first simulation run:

```bash
git status --short
```

Nothing under `sim/`, `uvm/` or `obj_dir/`, and no `.log`, `.fst` or `.vcd` file, should appear. To ask git why one path is ignored or not:

```bash
git check-ignore -v sim/build
```

### 8.3 LICENSE and README stub

A license tells others what they may do with your code. Without one, default copyright law applies and nobody may legally reuse it, which looks careless on a portfolio. MIT is the normal choice for a personal project: short, permissive, universally understood. Its only condition is that the copyright and license notice are preserved. Apache-2.0 adds an explicit patent grant you do not need.

Open https://choosealicense.com/licenses/mit/ in the browser and copy the license text. Then:

```bash
nano LICENSE
```

Paste the text. Replace `[year]` with 2026 and `[fullname]` with your name. Save and exit. The file name is `LICENSE` in capitals with no extension; GitHub recognizes the text and shows the license name on the repository page.

```bash
nano README.md
```

For now, two lines:

```markdown
# AMBA Bridge Verification with Reusable UVM VIP

UVM verification of an AXI4-Lite-to-APB bridge and an AHB-Lite-to-APB bridge on Verilator, with reusable APB, AXI4-Lite and AHB-Lite agents, a shared scoreboard, a register model and SVA checkers.
```

Section 15 gives the full structure you fill in as the project grows.

### 8.4 First commit

```bash
git status
```

Git lists the three files as untracked. Untracked means git sees the file but has never been told to record it.

```bash
git add README.md .gitignore LICENSE
```

`git add` puts a file into the **staging area**, also called the index: the set of changes that go into the next commit. Naming files one by one keeps junk out; section 9 says more.

```bash
git commit -m "Add README, license and gitignore"
```

```bash
git log --oneline
```

Expected: one line, a seven-character hash followed by the message. `git status` now reports a clean working tree. The **working tree** is the folder as you see it on disk; clean means it matches the last commit.

### 8.5 Create the GitHub repository and push

One gh command creates the repository on GitHub, names it `origin`, and uploads your commit. A **remote** is a copy of the repository on another machine, and **origin** is the conventional name for the copy on GitHub.

```bash
gh repo create amba-bridge-uvm-vip --public --source=. --remote=origin --push --description "UVM verification of AXI4-Lite-to-APB and AHB-Lite-to-APB bridges on Verilator with reusable APB, AXI4-Lite and AHB-Lite agents, a shared scoreboard, a register model and SVA"
```

Meaning: `--source=.` uses the repository in the current folder; `--remote=origin` names the GitHub copy; `--push` uploads the existing commits; `--public` lets recruiters see it. gh prints `Created repository USERNAME/amba-bridge-uvm-vip on GitHub`, the URL, `Added remote git@github.com:USERNAME/amba-bridge-uvm-vip.git` and a line saying the commits were pushed. gh's `--license`, `--gitignore` and `--add-readme` flags are for creating an empty repository and cannot be combined with `--source`; that is why the three files were created locally first.

```bash
git remote -v
```

Expected: two lines, `origin  git@github.com:USERNAME/amba-bridge-uvm-vip.git (fetch)` and the same ending in `(push)`.

```bash
gh repo view --web
```

This opens the repository in your browser. You should see the README rendered and the license named.

---

## 9. The daily cycle

### 9.1 status, diff, add, commit, push

Work in small steps. A commit every time one unit compiles, or every 30 to 60 minutes of real progress, is about right. Five commands make the cycle.

```bash
git status
```

Shows changed files, staged files and untracked files. Run it before every add and after every commit until it is a habit.

```bash
git diff
```

Shows the exact lines you changed since the last commit, so you know what you are about to record.

```bash
git add tb/apb/apb_seq_item.sv tb/apb/apb_config.sv
```

Name the files. `git add .` adds everything in the folder, including junk that a wrong `.gitignore` let through; use it only after `git status` shows exactly the files you intend.

```bash
git commit -m "Add apb_seq_item with alignment constraints"
```

```bash
git push
```

**push** uploads your commits to origin. Do it at the end of every session at the latest; GitHub is your backup. The first push of a new branch needs `git push -u origin BRANCH` once, as section 10 shows. `-u` records the remote branch as the **upstream** of your local branch, so git knows where a plain `git push` or `git pull` goes from then on.

### 9.2 Commit messages

The subject line is the first line of the message. The rules come from the git project's own SubmittingPatches guide, the git-commit manual and Chris Beams' widely read guide:

1. Imperative mood, as an order to the code base: `Add APB monitor`, not `Added` or `Adds`. Test: the subject completes the sentence "If applied, this commit will ...".
2. At most 50 characters, capitalized, no trailing period.
3. One logical change per commit. A typo fix and a new scoreboard are two commits.
4. When a reader needs to know why, add a blank line and a body wrapped at 72 characters that explains the reason and the alternatives you rejected. Most small commits need no body.

Good subjects for this project:

```text
Add apb_seq_item with alignment constraints
Add apb_requester_driver and apb_monitor
Map PSLVERR to SLVERR in axi4l_to_apb_bridge
Bind apb_sva to apb_requester in both tops
Add scripts/regress.py with a seed sweep
Add BUG_APB_PENABLE_EARLY behind an ifdef
```

Bad: `update`, `wip`, `fixes`, `final version 2`, `changes as discussed`.

To write a message with a body, run `git commit` without `-m`. nano opens; the first line is the subject, then a blank line, then the body. Lines starting with `#` are dropped. Save and exit as usual.

---

## 10. One branch per phase

### 10.1 Why branches

`main` must always hold code that compiles and passes. You therefore work on a **feature branch**, a temporary branch named after the phase, and merge it into `main` only when the phase is complete. Even alone, this gives every phase a pull request page with a description, the diff and a merge record that a reviewer can read.

### 10.2 Start a phase

```bash
git switch main
```

```bash
git pull
```

**pull** downloads commits from origin and merges them into your branch. Alone, this matters whenever you changed something on the GitHub website, for example the repository description or a file edited in the browser.

```bash
git switch -c feat/phase1-apb-agent
```

`git switch -c NAME` creates a branch starting at the current commit and moves to it. Names follow `type/short-topic` in lower case with hyphens: `feat/phaseN-<topic>` for a phase, `fix/<what-was-wrong>` for a bug fixed after a phase was merged, `docs/<topic>` for documentation only. `git switch -` returns to the branch you came from.

### 10.3 Work and push the branch

Commit as in section 9. The first push of the branch:

```bash
git push -u origin feat/phase1-apb-agent
```

After that, a plain `git push`.

### 10.4 Finish a phase: pull request and merge

A **pull request**, PR for short, is a GitHub page that proposes merging one branch into another, shows the diff and records a description. You can open and merge your own.

Before opening it, update `CHANGELOG.md` as section 14 describes, commit, and push. Then:

```bash
gh pr create --fill
```

`--fill` takes the title and body from your commits. For a hand-written description use `gh pr create --title "Add APB agent" --body "..."` instead; keep it short and factual: what was added and how it was verified.

```bash
gh pr merge --merge --delete-branch
```

`--merge` creates a merge commit, so your small, honest commits stay visible in history, which is what a reviewer of a learning project wants to see. `--delete-branch` deletes the branch locally and on GitHub; gh prints `Deleted local branch feat/phase1-apb-agent and switched to branch main`. The alternative, "Squash and merge", turns a whole PR into one commit; companies often use it, but pick one method and stay consistent.

```bash
git pull
```

Now your local `main` matches GitHub. Optional: on GitHub, Settings > General > Pull Requests > tick "Automatically delete head branches", so merging in the browser deletes the branch too.

### 10.5 Tag and release the phase

A **tag** is a fixed name for one commit. An annotated tag also stores a message, an author and a date; the git-tag manual says annotated tags are the kind meant for releases. Versions follow Semantic Versioning, MAJOR.MINOR.PATCH. During development the major number is 0 and each phase raises the minor number: `v0.1.0`, `v0.2.0` and so on. `v1.0.0` marks the finished project. The roadmap names the version each phase ends with.

```bash
git tag -a v0.1.0 -m "APB agent and unit bench passing"
```

`-m` implies `-a`, so the tag is annotated. Describe what works at this tag. A plain `git push` does not send tags:

```bash
git push origin v0.1.0
```

```bash
git tag -l
```

This lists your tags. A **release** is a GitHub page built on a tag, shown in the repository's right-hand column and on your profile:

```bash
gh release create v0.1.0 --title "v0.1.0 APB agent and unit bench" --generate-notes
```

`--generate-notes` asks GitHub to write the notes from the merged pull requests. `--notes "text"` or `--notes-file FILE` supply your own.

---

## 11. Protect main against force pushes

A **force push** overwrites history on the remote and can delete commits that only existed there. Section 12 says never to do it to `main`. GitHub can also make it impossible. Two settings pages exist.

Rulesets, verified against GitHub Docs "Creating rulesets for a repository" and "Available rules for rulesets": Settings > Rules > Rulesets > New ruleset > New branch ruleset. Ruleset name `protect-main`. Enforcement status Active. Target branches > Add a target > include the default branch. Under the rules keep "Restrict deletions" and "Block force pushes" ticked; the second is on by default. Click Create. Whether the Rules menu appears for a free personal account's public repository is UNVERIFIED, because the docs describe plans mostly for organizations. If the menu is missing, use the second page.

Classic branch protection: Settings > Branches > Add branch protection rule. Enter `main` as the branch name pattern and leave the switches that would allow force pushes and deletions off, which is their default; then create the rule. This page is older and offers the same two protections. Its exact field and switch labels are UNVERIFIED; if they differ, look for the two switches that mention force pushes and deletions and keep them off.

On either page do not require a pull request with approving reviews: a solo account cannot approve its own pull request and you would lock yourself out of merging.

---

## 12. Undoing safely

Every command in this table is safe as described. The rows marked "not pushed yet" rewrite your last commit, which is fine only while that commit exists on your Mac alone.

| Situation | Command |
|-----------|---------|
| Edited a file and want the last committed version back | `git restore path/file` |
| Staged the wrong file | `git restore --staged path/file` |
| Staged junk with `git add .` | `git restore --staged .` then fix `.gitignore` and add by name |
| Forgot a file in the last commit, not pushed yet | `git add file` then `git commit --amend --no-edit` |
| Wrong message on the last commit, not pushed yet | `git commit --amend -m "New message"` |
| Wrong name or email on the last commit, not pushed yet | fix section 6, then `git commit --amend --reset-author --no-edit` |
| Undo a commit that is already on GitHub | `git revert COMMIT`, which adds a new commit that reverses it |
| Throw away all uncommitted changes | `git reset --hard`, destructive: every change to tracked files since the last commit is gone |
| Park half-done work to switch branches | `git stash push -m "note"`, later `git stash pop` |
| Committed on `main` by mistake, not pushed yet | `git switch -c feat/x` keeps the commits; then `git switch main`, `git fetch origin`, `git reset --hard origin/main` |
| Lost commits after a bad reset or a detached HEAD | `git reflog` shows every commit HEAD pointed at; then `git switch -c rescue COMMIT` |

**HEAD** is the commit you are currently standing on, normally the tip of the current branch. The **reflog** is git's private diary of where HEAD has been. A commit that no branch names is still there until git's garbage collection eventually removes it, so rescue it soon and almost nothing committed is ever truly lost.

Rules with no exceptions:

- Never `git push --force` to `main`. The git-push manual warns that force can make the remote lose commits. If you must rewrite a feature branch you already pushed, and you are its only author, use `git push --force-with-lease`, which fails if the remote moved since your last fetch.
- Never amend or rebase commits that are already on `main`. Make a new commit or a revert instead.
- Never run git with `sudo`.
- Never commit the private key, tokens, license files, or your real email once you chose the noreply address.

---

## 13. An extra backup: a git bundle in Google Drive

A **bundle** is one file that contains a repository's whole history. Syncing one file is harmless, so a bundle may live in Google Drive while the repository itself never does. First find your Drive folder name:

```bash
ls ~/Library/CloudStorage
```

It prints something like `GoogleDrive-YOU`, where YOU is your Google account. Then, inside the repository:

```bash
git bundle create ~/Library/CloudStorage/GoogleDrive-YOU/My\ Drive/amba-bridge-uvm-vip.bundle --all
```

Replace `GoogleDrive-YOU` with the name you saw. The backslash before the space escapes the space in `My Drive`; without it the shell would treat `Drive/...` as a second argument. `--all` includes every branch and tag. Run it after each phase; Drive uploads the new file and replaces the old one.

A backup you never restored is a hope, not a backup. The git-bundle manual describes cloning from a bundle, but the research did not test it, so the following command is UNVERIFIED; try it once into a scratch folder:

```bash
git clone ~/Library/CloudStorage/GoogleDrive-YOU/My\ Drive/amba-bridge-uvm-vip.bundle ~/dev/bundle-test
```

```bash
ls ~/dev/bundle-test
```

This should show your files. Remove the test folder, typing the path exactly, because `rm -rf` deletes without asking:

```bash
rm -rf ~/dev/bundle-test
```

If the clone fails, keep making bundles anyway and rely on GitHub as the restore path.

---

## 14. CHANGELOG.md

A **changelog** is a human-written list of what changed in each version. It lives in the repository root, as `docs/architecture.md` section 9 shows, and follows Keep a Changelog 1.1.0: a `# Changelog` heading, an `## [Unreleased]` section at the top for work not yet tagged, then one section per version with its date in ISO 8601 form, YYYY-MM-DD, newest first. Inside a version, group lines under Added, Changed, Deprecated, Removed, Fixed and Security, using only the headings you need.

```bash
nano CHANGELOG.md
```

```markdown
# Changelog

All notable changes to this project are documented here. The format follows Keep a Changelog and the project uses Semantic Versioning.

## [Unreleased]

## [0.1.0] - 2026-11-20

### Added

- `apb_agent` with requester and completer roles, active and passive modes, and `apb_config` knobs.
- `apb_mem_completer` RTL memory and the `tb_apb_unit` bench.
- `apb_smoke_test` and `apb_rand_test`.
```

The version, date and lines above are an example. Add lines under `[Unreleased]` as you work. In this project the lists stay under `[Unreleased]` until Phase 9 step 9.2 splits the file into one section per tag with its date (the roadmap tells you when). In a project with real releases you would instead rename the section to the version and date before opening the pull request, merge, then tag.

---

## 15. The README recruiters will read

GitHub shows `README.md` from the repository root on the main page and builds a table of contents from its headings. Recruiters skim: the first screen must say what you verified, with what, and what you found, and show one picture and one command. Fill the sections in as the roadmap completes them; add a section when you have its content, because an empty heading looks worse than a missing one.

Recommended order:

1. Title and a one-paragraph summary: what was verified, with what, what was found. State once that Arm's older documents call the two sides of a bus master and slave, and that this project uses Requester and Completer for APB and Manager and Subordinate for AXI and AHB, as Arm's current documents do.
2. Architecture diagram in Mermaid, section 15.1.
3. Key features, six to eight bullets: reusable agents with config objects and active and passive modes; the shared APB completer model; the reference-memory scoreboard; the explicitly predicted register model; SVA bound to both bridges; stress knobs; the seeded regression; bug injection.
4. Directory layout: the tree from `docs/architecture.md` section 9.
5. Quick start: prerequisites, which are Verilator 5.054 from Homebrew, Python 3 and `scripts/get_uvm.sh`, then one command that runs the whole regression and the last lines of its output. A reviewer who never runs it still learns that the runner exists and reports results.
6. Test table: one row per test in `docs/architecture.md` section 10, with columns Test, Top, What it checks, Status.
7. Coverage table: covergroup, bins, hit, percent, separately per top, with the seed count and the date. `scripts/cov_report.py` writes `reports/coverage_summary.md`; copy or link it. Bins excluded for a reason point to `docs/coverage_plan.md`.
8. Bug matrix: the generated `reports/bug_matrix.md` from `docs/architecture.md` section 12 plus the hand-maintained trust table, one row per `BUG_*` macro with the checker that caught it, the test and the seed. This table is the strongest signal to a hiring manager that the checkers are real, so make every row reproducible from `main`.
9. Lessons learned: five to eight honest technical bullets, for example what was harder than expected, one bug in your own bridge and the checker that caught it, what you would do differently.
10. References: the Arm documents IHI 0024E, IHI 0022H.c and IHI 0033C, the Accellera uvm-core library at tag 2020.3.1, and Verilator.
11. License: one line, "MIT, see LICENSE".

### 15.1 The Mermaid diagram

GitHub draws a diagram from text when the text sits in a fenced code block whose opening fence is three backticks followed immediately by the word `mermaid`, with three backticks alone on the closing line. The block diagram in `docs/architecture.md` section 1 is already written in Mermaid; copy it between the fences rather than drawing a new one, so that the README and the specification never disagree.

````markdown
```mermaid
flowchart LR
  ... the lines from docs/architecture.md section 1 ...
```
````

Check the result on GitHub after pushing. If you see raw text instead of boxes, a fence is wrong. The research did not test the rendering of this specific diagram on GitHub, so this check is UNVERIFIED territory and not optional. A fenced `mermaid` block containing only the word `info` prints the Mermaid version GitHub runs.

### 15.2 Profile polish

Two settings cost a minute each and change what a recruiter sees first. Topics: on the repository page, click the gear next to About and add topics such as `systemverilog`, `uvm`, `verification`, `amba`, `axi4-lite`, `ahb-lite`, `apb`, `sva` and `verilator`, in lower case with hyphens, at most 20. From Terminal:

```bash
gh repo edit --add-topic systemverilog --add-topic uvm --add-topic amba --add-topic verification
```

Pin: on your profile page, Customize your pins, tick the repository, Save pins. Up to six items can be pinned and they are the first thing on your profile.

---

## 16. Pitfalls

1. **Simulation output got committed.** `git status` shows `sim/` or `obj_dir/` files as modified after every run. Fix: add the pattern to `.gitignore`, then untrack without deleting: `git rm -r --cached sim` and `git commit -m "Stop tracking simulator output"`. `--cached` removes paths from the index only; the files on disk stay.
2. **A file over 100 MiB was committed**, typically a waveform. GitHub blocks files above 100 MiB and warns above 50 MiB. If it is in the last commit and not pushed: `git rm --cached big.fst`, then `git commit --amend --no-edit`. If it is deeper in history: `brew install git-filter-repo` and follow GitHub Docs "Removing sensitive data from a repository", which rewrites history; afterwards push the rewritten branch with `--force-with-lease`, acceptable only because you are the sole author.
3. **A secret was committed**: a token, a password, a license key. Rotate or revoke it first; then rewrite history as in pitfall 2. Deleting the file in a new commit does not remove it from history.
4. **Detached HEAD.** `git checkout v0.1.0` or `git checkout <hash>` prints `You are in 'detached HEAD' state`. Commits made there belong to no branch and git eventually garbage-collects them. To keep work: `git switch -c rescue-branch`. To leave: `git switch main`. Already left: `git reflog` shows the hash.
5. **Merge conflict.** `git status` says `both modified: file`. Open the file; find the `<<<<<<< HEAD`, `=======` and `>>>>>>> branch` markers; keep the right lines; delete the three marker lines; `git add file`; `git commit`. Alone, you only get these by editing the same file on two branches, so finish and merge one branch before starting another.
6. **Push rejected** with `[rejected] main -> main (non-fast-forward)` and `error: failed to push some refs`. The remote has commits you do not have, for example a file edited on the website, or a README that GitHub created because you ticked the box when creating the repository there. Fix: `git pull origin main`, resolve conflicts as in pitfall 5, push again. When the histories are unrelated, add `--allow-unrelated-histories` to the pull. Never answer with `--force`.
7. **`Permission denied (publickey).`** The key is not loaded or not on GitHub. Run `eval "$(ssh-agent -s)"`, then `ssh-add -l -E sha256`; nothing listed means add the key as in section 7.3. Compare the fingerprint with Settings > SSH and GPG keys. Connect as `git@github.com`, never as your username.
8. **`fatal: not a git repository`.** You are in the wrong folder. `pwd` shows where you are; `cd ~/dev/amba-bridge-uvm-vip`.
9. **Commits show the wrong name or email, or GitHub blocked a push for exposing your email.** GitHub's message mentions GH007; its exact text is UNVERIFIED. Fix section 6, then `git commit --amend --reset-author --no-edit` for the last commit, then push.
10. **vi opened and you cannot get out.** Press Escape, type `:q!`, press Return. Then set `core.editor` as in section 6 and redo the command.
11. **`git add .` staged junk.** `git restore --staged .` unstages everything; fix `.gitignore`; add files by name.
12. **Edited directly on `main` and already pushed.** Do not rewrite. Make a fix commit or `git revert`. Next time create the branch first.
13. **Worked inside the Google Drive folder.** Symptoms: `fatal: index file corrupt`, `bad object`, missing objects, or "conflicted copy" files inside `.git`. If the work was pushed: `git clone git@github.com:USERNAME/amba-bridge-uvm-vip.git ~/dev/amba-bridge-uvm-vip` and abandon the Drive copy. If not: copy the folder to `~/dev`, run `git fsck`, and push what survives.
14. **An HTTPS remote asks for a password.** GitHub stopped accepting account passwords for git over HTTPS in 2021; the research did not re-verify this. Switch the remote to SSH: `git remote set-url origin git@github.com:USERNAME/amba-bridge-uvm-vip.git`.
15. **A tag did not appear on GitHub.** A plain `git push` does not send tags; run `git push origin v0.1.0`.

---

## 17. Glossary

Twenty git words used in this note.

| Word | Meaning |
|------|---------|
| repository | a folder whose history git tracks; the history lives in its hidden `.git` sub-folder |
| working tree | the folder as you see it on disk; clean means it matches the last commit |
| staging area, index | the set of changes chosen with `git add` for the next commit |
| commit | one recorded snapshot with a message, author and time, named by a hash |
| HEAD | the commit you are standing on, normally the tip of the current branch |
| branch | a named line of commits that moves forward as you commit |
| main | the default branch; in this project it always compiles and passes |
| remote, origin | a copy of the repository on another machine; origin is the conventional name of the GitHub copy |
| upstream | the remote branch a local branch pushes to and pulls from, recorded by `git push -u` |
| clone | copy a whole repository, with its history, from a remote to your disk |
| push, fetch, pull | push uploads your commits; fetch downloads the remote's commits; pull fetches and then merges them into your branch |
| merge | join another branch's commits into the current branch; a merge commit records it |
| fast-forward | a merge in which your branch simply moves forward because it is behind; a push is rejected as non-fast-forward when the remote has commits you lack |
| pull request | a GitHub page proposing to merge one branch into another, with the diff and a description |
| tag, release | a fixed name for one commit; a release is the GitHub page built on a tag |
| amend | rewrite the last commit; only before it is pushed |
| revert | add a new commit that undoes an earlier one; safe after a push |
| stash | park uncommitted changes aside and bring them back later |
| reflog, detached HEAD | the reflog is git's record of where HEAD has been; detached HEAD is standing on a commit that no branch names |
| bundle | a single file containing a repository's history |

---

## 18. Checklist

Before the first line of project code exists:

- [ ] `git --version`, `brew --version` and `gh --version` each print a version;
- [ ] the GitHub account exists with TOTP two-factor authentication, "Keep my email addresses private" and "Block command line pushes that expose my email" turned on;
- [ ] `git config --global --list` shows your name, the noreply email, `init.defaultbranch=main` and `core.editor=nano`;
- [ ] `ssh -T git@github.com` greets you by username, and a push does not ask for the passphrase;
- [ ] `~/dev/amba-bridge-uvm-vip` exists, `git init -b main` was run there, and nothing of the project remains inside Google Drive except notes;
- [ ] `.gitignore`, `LICENSE` and `README.md` are committed and `gh repo view --web` shows them on GitHub;
- [ ] `main` is protected against force pushes and deletion.

At the end of every phase:

- [ ] `git status` is clean and the branch is pushed;
- [ ] `CHANGELOG.md` has the version section;
- [ ] the pull request is merged with `--merge --delete-branch` and local `main` is pulled;
- [ ] the annotated tag is pushed and the release created;
- [ ] a fresh bundle is in Google Drive.

If any box is unchecked, go back to that section.
