# Pulze Data/AI Practitioner Journey — VM Setup Guide

## Overview

This guide walks you through setting up an Ubuntu 22.04 Hyper-V VM with an AMD Instinct MI25 (MxGPU) for the Pulze Data/AI training journey. After setup, each participant will have access to JupyterLab via remote desktop with all required libraries pre-installed.

### Hardware Profile

| Component | Details |
|-----------|---------|
| Hypervisor | Microsoft Hyper-V |
| OS | Ubuntu 22.04 LTS |
| GPU | AMD Radeon Instinct MI25 (Vega 10 / gfx900) via MxGPU (SR-IOV) |
| Network | Mellanox ConnectX-4 Lx (virtual function) |

### What Gets Installed

| Component | Version | Purpose |
|-----------|---------|---------|
| amdgpu driver | Kernel built-in + DKMS | GPU hardware access |
| ROCm | 5.7.3 | AMD GPU compute platform (last version supporting Vega/gfx900) |
| Docker CE | Latest | Day 7 containerisation lab |
| Miniconda | Latest | Python environment management |
| Python | 3.10 | Runtime for all labs |
| JupyterLab | Latest | Interactive notebook environment |
| `pulze-journey` env | Custom | All training dependencies |

### Important: MxGPU and GPU Compute

The MI25 MxGPU is a **virtualised GPU partition** (SR-IOV). This means:

- The GPU is shared between multiple VMs on the host
- **ROCm compute may or may not work** depending on the host configuration
- If ROCm compute is not available, **TensorFlow will automatically fall back to CPU mode**
- All training labs will work regardless — Day 4 (Deep Learning) will just be slower on CPU
- This is a known limitation of SR-IOV GPU virtualisation, not a setup error

The setup script handles this gracefully: it tries to install ROCm and tensorflow-rocm, but falls back to standard CPU TensorFlow if GPU compute is not available.

### Python Packages in `pulze-journey`

**Core:** pandas, numpy, scikit-learn, matplotlib, seaborn, scipy, statsmodels

**Deep Learning (Day 4):** tensorflow (or tensorflow-rocm if GPU works), keras

**NLP (Day 5):** spacy, transformers, tokenizers

**Image Processing (Day 5):** opencv-python-headless

**Audio (Day 5):** librosa, soundfile

**MLOps (Day 7):** mlflow, evidently, flask

**Utilities:** openpyxl, nbformat

---

## Prerequisites

Before starting, make sure you have:

1. An Ubuntu 22.04 Hyper-V VM with the AMD MI25 MxGPU assigned
2. `sudo` access on the VM
3. Internet connection (for downloading packages)
4. Remote desktop access configured (RDP, VNC, xRDP, or NoMachine)
5. The training materials folder (`05_notebooks/`, `06_exercise_files/`)

---

## Part 1: Automated Setup (Recommended)

### Step 1: Transfer Files to the VM

Copy the entire `trainers-notes-project` folder to the VM. You can use `scp`, a shared folder, or USB drive.

```bash
# From your local machine (example with scp):
scp -r trainers-notes-project/ user@vm-ip-address:~/pulze-journey/
```

On the VM, the structure should look like:

```
~/pulze-journey/
  05_notebooks/
    environment.yml
    day1/
    day2/
    ...
    day8/
      datasets/
        credit_scoring_messy.csv
        credit_scoring_master_truth.csv    # TRAINER ONLY
        credit_scoring_stress_test.csv
  06_exercise_files/
    day7_docker_lab.zip
    day7_docker_lab/
    day7_github_actions_reference_card.md
  07_vm_setup/
    setup_vm.sh
    VM_SETUP_GUIDE.md                      # This file
```

### Step 2: Run the Setup Script

```bash
cd ~/pulze-journey/07_vm_setup/
chmod +x setup_vm.sh
sudo ./setup_vm.sh
```

The script takes approximately 15-25 minutes. It will:

1. Update system packages and install build tools
2. Detect the AMD GPU and install the amdgpu driver + ROCm 5.7.3
3. Install Docker CE
4. Install Miniconda
5. Create the `pulze-journey` conda environment with all packages
6. If ROCm compute works: replace `tensorflow` with `tensorflow-rocm`
7. Configure JupyterLab with password authentication + systemd service
8. Create desktop shortcuts + GPU diagnostic script

### Step 3: Reboot

```bash
sudo reboot
```

This is necessary for the amdgpu driver to fully activate, Docker group permissions to take effect, and the JupyterLab service to start automatically.

### Step 4: Run the Diagnostic

After reboot, run the built-in diagnostic script:

```bash
bash ~/pulze-journey/test_gpu.sh
```

This checks everything: GPU detection, ROCm status, Docker, TensorFlow, and all Python packages. The output will clearly show whether GPU compute is available or if you're in CPU-only mode.

### Step 5: Verify Manually (Optional)

```bash
# Check AMD GPU
rocm-smi

# Check if ROCm sees compute agents
rocminfo | grep "Name:"

# Check Docker
docker run hello-world

# Check TensorFlow
conda activate pulze-journey
export HSA_OVERRIDE_GFX_VERSION=9.0.0
python -c "import tensorflow as tf; print('GPU:', tf.config.list_physical_devices('GPU'))"
```

---

## Part 2: Using the Training Environment

### Connecting via Remote Desktop

1. Use your remote desktop client (RDP, NoMachine, VNC) to connect to the VM
2. Log in with your credentials
3. You should see a desktop with two shortcuts: **JupyterLab** and **Training Terminal**

### Starting JupyterLab

JupyterLab starts automatically on boot as a systemd service. There are two ways to access it:

**Option A: Desktop Shortcut (Recommended)**

Double-click the **"JupyterLab - Pulze Journey"** shortcut on the desktop.

**Option B: Browser**

Open Firefox/Chrome on the VM and navigate to:

```
http://localhost:8888
```

**Password:** `pulze2026`

### JupyterLab Interface

After logging in, you'll see the notebook file browser. Navigate to the day folder you need:

```
day1/   -> Data Quality & Cleaning
day2/   -> Feature Engineering & Preprocessing
day3/   -> Classification Models
day4/   -> Deep Learning (MLP, LSTM, Transfer Learning)
day5/   -> Unstructured Data (NLP, Image, Audio, Multimodal)
day7/   -> MLOps (Monitoring, Docker, CI/CD)
day8/   -> Capstone Project & Stress Test
```

### Running Notebooks

1. Click on a `.ipynb` file to open it
2. Make sure the kernel says **"Python 3 (ipykernel)"** (top right)
3. Run cells with `Shift + Enter` or the play button
4. Most notebooks generate their own data in the first code cell — run cells in order!

### Important Notes for Each Day

**Day 1-3:** Notebooks generate synthetic banking datasets automatically. Just run cells in order.

**Day 4 (Deep Learning):** TensorFlow will use the AMD GPU if ROCm compute is available. If not, it falls back to CPU automatically — no code changes needed, just a bit slower. First run may take a minute to initialize. If you see "No GPU found" warnings, that's fine for a training environment.

**Day 5 (Audio lab):** The notebook downloads the Free Spoken Digit Dataset (~50 MB) from the internet. If the download fails, it has a synthetic audio fallback built in.

**Day 7 (Docker lab):**

```bash
# Open a terminal (use the desktop shortcut), then:
cd ~/pulze-journey/06_exercise_files/day7_docker_lab/

# The exercise: complete the Dockerfile.skeleton
cp Dockerfile.skeleton Dockerfile
nano Dockerfile    # or use any editor

# Build and test
docker build -t credit-scorer .
docker run -p 5000:5000 credit-scorer

# In another terminal:
curl http://localhost:5000/health
curl -X POST http://localhost:5000/predict \
  -H "Content-Type: application/json" \
  -d '{"features": [0.5, -1.2, 0.8, 2.1, -0.3, 1.5, 0.2, -0.9, 1.1, 0.4]}'
```

Note: On this VM the Docker lab runs on CPU only. The GPU is not passed into Docker containers in the training setup.

**Day 8 (Capstone):** The `datasets/` folder already contains the pre-generated messy CSV. Students load it directly — no generation step needed.

---

## Part 3: Managing the Environment

### JupyterLab Service Commands

```bash
# Check status
sudo systemctl status jupyterlab

# Restart (if notebooks become unresponsive)
sudo systemctl restart jupyterlab

# Stop
sudo systemctl stop jupyterlab

# View logs
journalctl -u jupyterlab -f
```

### Conda Environment Commands

```bash
# Activate the training environment
conda activate pulze-journey

# IMPORTANT: Set this env var for AMD GPU (already set in systemd and desktop shortcuts)
export HSA_OVERRIDE_GFX_VERSION=9.0.0

# Check installed packages
conda list

# Install an additional package (if needed during training)
pip install <package-name>

# Deactivate when done
conda deactivate
```

### GPU Monitoring (AMD)

```bash
# Show GPU status, temperature, utilisation
rocm-smi

# Watch GPU in real-time (updates every 2 seconds)
watch -n 2 rocm-smi

# Detailed GPU info
rocminfo

# Check which processes use the GPU
rocm-smi --showpids
```

### Starting JupyterLab Manually (Alternative)

If you prefer to run JupyterLab manually instead of using the systemd service:

```bash
sudo systemctl stop jupyterlab
conda activate pulze-journey
export HSA_OVERRIDE_GFX_VERSION=9.0.0
cd ~/pulze-journey/05_notebooks
jupyter lab --port 8888
```

---

## Part 4: Troubleshooting

### "No module named X" Error in a Notebook

The notebook kernel might not be using the correct environment.

```bash
conda activate pulze-journey
python -m ipykernel install --user --name pulze-journey --display-name "Pulze Journey (Python 3.10)"
```

Then in JupyterLab: **Kernel -> Change Kernel -> Pulze Journey (Python 3.10)**

### JupyterLab Not Starting / Port Already in Use

```bash
# Check if something is running on port 8888
sudo lsof -i :8888

# Kill the process if stuck
sudo kill -9 <PID>

# Restart the service
sudo systemctl restart jupyterlab
```

### rocm-smi Shows "No AMD GPUs" or Errors

This is common with MxGPU (SR-IOV) virtualisation. The GPU might be available for display but not for compute.

```bash
# Check if the amdgpu kernel module is loaded
lsmod | grep amdgpu

# Check device nodes
ls -la /dev/kfd /dev/dri/

# If /dev/kfd doesn't exist, ROCm compute is not available
# This is a host-level limitation, not fixable from the guest VM
# TensorFlow will use CPU mode — all labs will still work
```

### TensorFlow Not Detecting AMD GPU

```bash
conda activate pulze-journey
export HSA_OVERRIDE_GFX_VERSION=9.0.0

python -c "
import tensorflow as tf
print('TensorFlow version:', tf.__version__)
print('GPU devices:', tf.config.list_physical_devices('GPU'))
"
```

If the GPU is not detected, check these in order:

1. Is `/dev/kfd` present? (`ls /dev/kfd`) — if not, GPU compute is blocked at hypervisor level
2. Is the user in the `render` and `video` groups? (`groups`) — if not: `sudo usermod -aG render,video $USER` then re-login
3. Is `HSA_OVERRIDE_GFX_VERSION=9.0.0` set? — required for MI25 (gfx900)
4. Is tensorflow-rocm installed? (`pip show tensorflow-rocm`) — if not, you're on CPU tensorflow, which is fine

If none of these fix it, the MxGPU partition doesn't support compute workloads. This is normal and expected. Use CPU mode.

### Docker Permission Denied

```bash
# Error: "permission denied while trying to connect to the Docker daemon"
sudo usermod -aG docker $USER
# Then log out and log back in (or reboot)
```

### Notebook Kernel Dies Mid-Execution

Usually caused by running out of RAM.

```bash
free -h
htop

# Restart JupyterLab to free memory
sudo systemctl restart jupyterlab
```

For Day 4 deep learning notebooks, reduce batch sizes if running on CPU or limited RAM.

### Audio Lab: librosa Import Error

```bash
conda activate pulze-journey
sudo apt-get install -y libsndfile1 ffmpeg
pip install --force-reinstall librosa soundfile
```

### Resetting the Environment from Scratch

If everything is broken and you need to start fresh:

```bash
conda deactivate
conda env remove -n pulze-journey

cd ~/pulze-journey/05_notebooks
conda env create -f environment.yml

conda activate pulze-journey
python -m ipykernel install --user --name pulze-journey --display-name "Pulze Journey (Python 3.10)"

sudo systemctl restart jupyterlab
```

---

## Part 5: Pre-Training Checklist (For Trainers)

Run through this checklist the day before training starts:

- [ ] Remote desktop connection works from a participant machine
- [ ] `rocm-smi` runs without errors (or you've confirmed MxGPU = CPU-only mode)
- [ ] `docker run hello-world` works without `sudo`
- [ ] JupyterLab opens at `http://localhost:8888` with password `pulze2026`
- [ ] Run `bash ~/pulze-journey/test_gpu.sh` — all packages show version numbers
- [ ] Open a Day 1 notebook, run all cells, no errors
- [ ] Open a Day 4 notebook, verify TensorFlow initialises (GPU or CPU)
- [ ] Open a Day 5 audio notebook, verify librosa imports
- [ ] Run `docker build` in the Day 7 exercise folder, image builds
- [ ] Day 8 `datasets/` folder contains all 3 CSV files
- [ ] Check available disk space: `df -h` (need at least 10 GB free)
- [ ] Check RAM: `free -h` (need at least 8 GB available)
- [ ] `credit_scoring_master_truth.csv` is NOT accessible to participants

### Distributing Materials to Participants

For the Day 7 Docker lab, distribute only the participant files (not the solution):

```bash
cd ~/pulze-journey/06_exercise_files/
unzip day7_docker_lab.zip -d /tmp/docker-lab-handout/
# Share /tmp/docker-lab-handout/day7_docker_lab/ with participants
```

For the Day 8 capstone, **DO NOT distribute** `credit_scoring_master_truth.csv` — this is the trainer's answer key.

---

## Quick Reference Card

| Action | Command |
|--------|---------|
| Start JupyterLab | `sudo systemctl start jupyterlab` |
| Stop JupyterLab | `sudo systemctl stop jupyterlab` |
| Restart JupyterLab | `sudo systemctl restart jupyterlab` |
| Activate environment | `conda activate pulze-journey` |
| AMD GPU env var | `export HSA_OVERRIDE_GFX_VERSION=9.0.0` |
| Check GPU (AMD) | `rocm-smi` |
| Check GPU (detailed) | `rocminfo` |
| Watch GPU live | `watch -n 2 rocm-smi` |
| Check Docker | `docker ps` |
| Run diagnostic | `bash ~/pulze-journey/test_gpu.sh` |
| JupyterLab URL | `http://localhost:8888` |
| JupyterLab password | `pulze2026` |
| View JupyterLab logs | `journalctl -u jupyterlab -f` |
| Training materials | `~/pulze-journey/05_notebooks/` |
| Exercise files | `~/pulze-journey/06_exercise_files/` |
| Setup log | `/var/log/pulze-vm-setup.log` |
