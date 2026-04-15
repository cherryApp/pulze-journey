# Pulze Journey — Windows 11 VM Setup Log

**Target platform:** Windows 11 (RDP from Mac)
**Goal:** Python + Miniconda + JupyterLab + training materials ready for students
**Final deliverable:** This log is converted to `setup_vm.ps1` (PowerShell script)

---

## Log format

Each step has:

- **Goal** — what we are achieving
- **Why** — reasoning
- **Command(s)** — exact commands to run (PowerShell unless noted)
- **Verify** — how to confirm success
- **Outcome** — filled in after execution (OK / ISSUE + fix)

Every command in this log will be extracted into the final PowerShell script.

---

## Step 0: Pre-flight inspection

**Goal:** Understand the starting state of the Windows VM.

**Why:** We need to know what is already installed, what user privileges we have, and how to transfer files from the Mac.

**Commands (run in PowerShell on the Windows VM):**

```powershell
# Check Windows version and admin rights
Get-ComputerInfo | Select-Object WindowsProductName, WindowsVersion, OsArchitecture
whoami
[Security.Principal.WindowsIdentity]::GetCurrent().Groups | Where-Object { $_.Value -eq "S-1-5-32-544" }

# Check if Python/Conda already installed
Get-Command python -ErrorAction SilentlyContinue
Get-Command conda -ErrorAction SilentlyContinue
Get-Command git  -ErrorAction SilentlyContinue

# Check network + proxy
Test-NetConnection repo.anaconda.com -Port 443
```

**Verify:**

- Windows version shown
- `whoami` shows your user
- If the SID check returns something, you have local admin

**Outcome (2026-04-15):**

- OS: Windows 10 Enterprise N, version 2009 (20H2), 64-bit
- User: `penguin-test\shiwa-admin` (admin)
- Python: Microsoft Store stub only (`AppData\Local\Microsoft\WindowsApps\python.exe`, version 0.0.0.0) — NOT real Python; must be disabled before installing Miniconda so PATH resolves correctly
- Conda: not installed ✔
- Git: not installed ✔
- Network: `repo.anaconda.com:443` reachable ✔ (TcpTestSucceeded: True)

---

## Step 1: File transfer — `git clone` from GitHub

**Decision:** RDP folder redirection did not work on this VM (`\\tsclient\` unavailable). Falling back to GitHub: push the training materials from the Mac to a private GitHub repo, then `git clone` on the Windows VM.

**Why:** Clean, reproducible, and re-usable — students can later clone the same repo.

**On the Windows VM (PowerShell as Administrator):**

```powershell
# --- 1a: Install Git for Windows via winget ---
# winget ships with modern Windows 10/11 — no manual download needed.
winget install --id Git.Git -e --silent --accept-package-agreements --accept-source-agreements

# Make git available in this session without reopening PowerShell
$env:PATH = "$env:PATH;C:\Program Files\Git\cmd"

git --version

# --- 1b: Clone the repo ---
# Replace <OWNER>/<REPO> with the actual GitHub path, e.g. jcserko/pulze-journey
$Destination = "$env:USERPROFILE\pulze-journey"

# If the repo is private, Git will prompt for credentials on first auth.
# A Personal Access Token (PAT) with "repo" scope is the simplest option —
# enter it as the password when prompted.
git clone https://github.com/<OWNER>/pulze-journey.git $Destination

# --- 1c: Verify ---
Get-ChildItem $Destination
Get-ChildItem "$Destination\notebooks"
```

**Expected structure after clone:**

```
C:\Users\shiwa-admin\pulze-journey\
├── README.md
├── notebooks\          (23 .ipynb + environment.yml + environment_pt.yml)
├── exercise_files\     (Docker lab + GitHub Actions card)
└── setup\
    ├── linux\
    └── windows\
```

**Outcome:** _(fill in after running)_

---

## Step 2: Install Miniconda

**Goal:** Install Miniconda (Python 3.11 base + conda package manager) silently to a predictable location.

**Why:** All training notebooks run in a conda environment. Silent install + fixed path makes the process reproducible for students.

**Commands (PowerShell as Administrator):**

```powershell
# --- 2a: Disable the Microsoft Store Python stub ---
# The stub intercepts `python` calls and opens the Store. We want real Python from Miniconda.
$StubDir = "$env:USERPROFILE\AppData\Local\Microsoft\WindowsApps"
Get-ChildItem -Path $StubDir -Filter "python*.exe" -ErrorAction SilentlyContinue |
    Rename-Item -NewName { $_.Name + ".disabled" } -ErrorAction SilentlyContinue
# Note: App Execution Aliases can also be turned off via Settings → Apps → Advanced app settings → App execution aliases

# --- 2b: Download Miniconda installer ---
$Installer = "$env:TEMP\Miniconda3-latest-Windows-x86_64.exe"
$Url = "https://repo.anaconda.com/miniconda/Miniconda3-latest-Windows-x86_64.exe"
Invoke-WebRequest -Uri $Url -OutFile $Installer -UseBasicParsing
Get-Item $Installer | Select-Object Name, Length

# --- 2c: Silent install (JustMe = user profile, no admin needed) ---
$CondaDir = "$env:USERPROFILE\Miniconda3"
Start-Process -FilePath $Installer -ArgumentList `
    "/InstallationType=JustMe", `
    "/RegisterPython=0", `
    "/AddToPath=0", `
    "/S", `
    "/D=$CondaDir" `
    -Wait -NoNewWindow

# --- 2d: Make conda available in THIS session ---
$env:PATH = "$CondaDir;$CondaDir\Scripts;$CondaDir\Library\bin;$env:PATH"

# --- 2e: Initialise conda for PowerShell (permanent, next sessions) ---
& "$CondaDir\Scripts\conda.exe" init powershell
```

**Verify:**

```powershell
# In the CURRENT session (PATH was set manually):
conda --version
python --version

# Close and re-open PowerShell, then run again to verify `conda init` worked:
conda --version
```

Expected: both commands print something like `conda 24.x.x` and `Python 3.11.x`.

**Outcome:** _(fill in)_

---

## Step 3: Create conda environment

_(To be filled in after Step 2)_

---

## Step 4: Configure JupyterLab

_(To be filled in after Step 3)_

---

## Step 5: Verify training materials

_(To be filled in after Step 4)_

---

## Step 6: Smoke-test a few notebooks

_(To be filled in after Step 5)_

---

## Final PowerShell script

Once all steps above are verified, the executable commands are assembled into `setup_windows.ps1` (generated at the end of this process).
