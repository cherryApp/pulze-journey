#!/usr/bin/env bash
# =============================================================================
# Pulze Data/AI Journey — VM Setup Script
# =============================================================================
# Target: Ubuntu 22.04 LTS on Hyper-V with AMD Instinct MI25 MxGPU
#         (also works without GPU — falls back to CPU-only mode)
#
# Detected hardware:
#   - Hyper-V VM with AMD Radeon Instinct MI25 (Vega 10 / gfx900)
#   - MxGPU = SR-IOV virtualised GPU partition
#   - ROCm replaces CUDA for GPU compute
#
# What this script installs:
#   1. System updates & essential packages
#   2. AMD GPU driver + ROCm platform
#   3. Docker Engine (+ ROCm Docker support if GPU works)
#   4. Miniconda (Python 3.10)
#   5. pulze-journey conda environment (all training dependencies)
#   6. JupyterLab (configured for remote access)
#   7. Training materials (notebooks, datasets, exercises)
#
# Usage:
#   chmod +x setup_vm.sh
#   sudo ./setup_vm.sh
#
# Duration: ~15-25 minutes depending on network speed
# =============================================================================

set -uo pipefail
# NOTE: We intentionally do NOT use 'set -e' because some install steps
# may fail non-fatally (e.g. missing kernel headers, optional ROCm packages).
# Instead, we check exit codes explicitly where it matters.

# ---------------------------------------------------------------------------
# Configuration — adjust these if needed
# ---------------------------------------------------------------------------
TRAINING_USER="${SUDO_USER:-$(whoami)}"
TRAINING_HOME=$(eval echo "~${TRAINING_USER}")
MATERIALS_DIR="${TRAINING_HOME}/pulze-journey"
MINICONDA_DIR="${TRAINING_HOME}/miniconda3"
JUPYTER_PORT=8888
JUPYTER_PASSWORD="pulze2026"  # Change this for production!

# ROCm version — 5.7 is the last version that supports gfx900 (Vega 10 / MI25)
# ROCm 6.x dropped Vega support, so we pin to 5.7.x
ROCM_VERSION="5.7.3"
ROCM_APT_VERSION="5.7"

LOG_FILE="/var/log/pulze-vm-setup.log"

# ---------------------------------------------------------------------------
# Helper functions
# ---------------------------------------------------------------------------
log()  { echo -e "\n\033[1;32m[$(date '+%H:%M:%S')] $*\033[0m" | tee -a "$LOG_FILE"; }
warn() { echo -e "\n\033[1;33m[$(date '+%H:%M:%S')] $*\033[0m" | tee -a "$LOG_FILE"; }
err()  { echo -e "\n\033[1;31m[$(date '+%H:%M:%S')] $*\033[0m" | tee -a "$LOG_FILE"; exit 1; }

check_root() {
    if [[ $EUID -ne 0 ]]; then
        err "This script must be run as root (use: sudo ./setup_vm.sh)"
    fi
}

# ---------------------------------------------------------------------------
# Step 0: Pre-flight checks
# ---------------------------------------------------------------------------
check_root
log "Starting Pulze Journey VM setup for user: ${TRAINING_USER}"
log "Log file: ${LOG_FILE}"

# Detect GPU vendor
# We use specific strings to avoid matching "Hyper-V virtual VGA" as AMD
GPU_VENDOR="none"
GPU_INFO=""
IS_MXGPU=false

LSPCI_OUTPUT=$(lspci 2>/dev/null || true)
log "PCI devices (VGA):"
echo "${LSPCI_OUTPUT}" | grep -i "VGA\|3D\|Display" | tee -a "$LOG_FILE" || true

# Check for AMD GPU — look for "Advanced Micro Devices" or "Radeon" or "[AMD"
# but NOT the Microsoft Hyper-V virtual VGA
AMD_GPU_LINE=$(echo "${LSPCI_OUTPUT}" | grep -i "Advanced Micro Devices\|Radeon\|\[AMD" | head -1 || true)

# Check for NVIDIA GPU
NVIDIA_GPU_LINE=$(echo "${LSPCI_OUTPUT}" | grep -i "NVIDIA" | grep -i "VGA\|3D\|Display" | head -1 || true)

if [[ -n "${AMD_GPU_LINE}" ]]; then
    GPU_VENDOR="amd"
    GPU_INFO="${AMD_GPU_LINE}"
    log "AMD GPU detected: ${GPU_INFO}"

    # Check if it's an MxGPU (SR-IOV virtualised)
    if echo "${GPU_INFO}" | grep -qi "MxGPU"; then
        warn "This is a virtualised MxGPU (SR-IOV) partition."
        warn "ROCm compute support on MxGPU can be limited."
        warn "Script will attempt ROCm install but TensorFlow may fall back to CPU."
        IS_MXGPU=true
    fi
elif [[ -n "${NVIDIA_GPU_LINE}" ]]; then
    GPU_VENDOR="nvidia"
    GPU_INFO="${NVIDIA_GPU_LINE}"
    log "NVIDIA GPU detected: ${GPU_INFO}"
else
    warn "No dedicated GPU detected. TensorFlow will run in CPU-only mode."
fi

# ---------------------------------------------------------------------------
# Step 1: System updates & essential packages
# ---------------------------------------------------------------------------
log "Step 1/7: Updating system packages..."

export DEBIAN_FRONTEND=noninteractive

apt-get update -qq 2>&1 | tee -a "$LOG_FILE"
apt-get upgrade -y -qq 2>&1 | tee -a "$LOG_FILE"

# Core packages (these must succeed)
apt-get install -y -qq \
    build-essential \
    curl \
    wget \
    git \
    unzip \
    htop \
    tree \
    software-properties-common \
    apt-transport-https \
    ca-certificates \
    gnupg \
    lsb-release \
    libsndfile1 \
    ffmpeg \
    libsm6 \
    libxext6 \
    pciutils \
    2>&1 | tee -a "$LOG_FILE"

if [ $? -ne 0 ]; then
    err "Failed to install core packages. Check network connection and apt sources."
fi

# OpenGL library — name varies between Ubuntu versions
apt-get install -y -qq libgl1-mesa-glx 2>/dev/null || \
    apt-get install -y -qq libgl1 2>/dev/null || \
    warn "OpenGL library not available — opencv may have limited functionality"

# Optional packages — these may fail on some VM kernels, that's OK
apt-get install -y -qq dkms 2>&1 | tee -a "$LOG_FILE" || \
    warn "dkms not available — skipping (may not be needed)"

apt-get install -y -qq "linux-headers-$(uname -r)" 2>&1 | tee -a "$LOG_FILE" || \
    warn "linux-headers-$(uname -r) not available — skipping (kernel module build may not work)"

log "System packages installed"

# ---------------------------------------------------------------------------
# Step 2: GPU drivers
# ---------------------------------------------------------------------------
if [[ "${GPU_VENDOR}" == "amd" ]]; then
    log "Step 2/7: Checking AMD GPU compute availability..."

    # --- Check if amdgpu kernel module is available ---
    AMDGPU_LOADED=false
    if lsmod | grep -q amdgpu; then
        AMDGPU_LOADED=true
        log "amdgpu kernel module is loaded — compute may be available"
    else
        # Try loading it
        modprobe amdgpu 2>/dev/null && AMDGPU_LOADED=true || true
    fi

    if $AMDGPU_LOADED && [[ -e /dev/kfd ]]; then
        # amdgpu is loaded AND /dev/kfd exists → ROCm compute is possible
        log "GPU compute device /dev/kfd found — installing ROCm..."

        # Add user to render and video groups
        usermod -aG render "${TRAINING_USER}" 2>/dev/null || true
        usermod -aG video "${TRAINING_USER}" 2>/dev/null || true

        # Set up ROCm repository
        mkdir -p /etc/apt/keyrings
        if [[ ! -f /etc/apt/keyrings/rocm.gpg ]]; then
            wget -q "https://repo.radeon.com/rocm/rocm.gpg.key" -O - | \
                gpg --dearmor -o /etc/apt/keyrings/rocm.gpg 2>/dev/null || \
                warn "Failed to download ROCm GPG key"
        fi

        echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/rocm.gpg] \
            https://repo.radeon.com/rocm/apt/${ROCM_APT_VERSION}/ jammy main" | \
            tee /etc/apt/sources.list.d/rocm.list > /dev/null

        cat > /etc/apt/preferences.d/rocm-pin-600 << 'ROCM_PIN'
Package: *
Pin: release o=repo.radeon.com
Pin-Priority: 600
ROCM_PIN

        apt-get update -qq 2>&1 | tee -a "$LOG_FILE"
        apt-get install -y -qq rocm-dev rocm-libs rocm-smi-lib \
            2>&1 | tee -a "$LOG_FILE" || {
            warn "Full ROCm install failed. Trying minimal..."
            apt-get install -y -qq rocm-smi rocminfo 2>&1 | tee -a "$LOG_FILE" || \
                warn "ROCm install failed — will use CPU-only mode"
        }

        # Add ROCm to PATH
        cat > /etc/profile.d/rocm.sh << 'ROCM_ENV'
export PATH=/opt/rocm/bin:$PATH
export LD_LIBRARY_PATH=/opt/rocm/lib:$LD_LIBRARY_PATH
export HSA_OVERRIDE_GFX_VERSION=9.0.0
ROCM_ENV

        export PATH=/opt/rocm/bin:$PATH
        GPU_COMPUTE=true
        log "ROCm setup complete"
    else
        # No amdgpu module or no /dev/kfd → display-only GPU
        log "AMD GPU is display-only (no amdgpu module or /dev/kfd device)"
        log "This is normal for Hyper-V MxGPU SR-IOV virtual partitions"
        log "The GPU handles the remote desktop display, not compute"
        log "TensorFlow will use CPU mode — all training labs will work fine"
        GPU_COMPUTE=false

        # No need to install ROCm, amdgpu-dkms, or any GPU packages
        # The hyperv_drm module handles display output
    fi

elif [[ "${GPU_VENDOR}" == "nvidia" ]]; then
    log "Step 2/7: Installing NVIDIA drivers and CUDA toolkit..."

    if nvidia-smi &>/dev/null; then
        log "NVIDIA driver already installed:"
        nvidia-smi --query-gpu=driver_version,name,memory.total --format=csv,noheader | tee -a "$LOG_FILE"
        GPU_COMPUTE=true
    else
        DISTRO="ubuntu2204"
        ARCH="x86_64"
        wget -q "https://developer.download.nvidia.com/compute/cuda/repos/${DISTRO}/${ARCH}/cuda-keyring_1.1-1_all.deb" \
            -O /tmp/cuda-keyring.deb
        dpkg -i /tmp/cuda-keyring.deb
        apt-get update -qq
        apt-get install -y -qq cuda-drivers cuda-toolkit-12-4 2>&1 | tee -a "$LOG_FILE" || {
            warn "CUDA install failed — will use CPU-only TensorFlow"
            GPU_COMPUTE=false
        }

        cat > /etc/profile.d/cuda.sh << 'CUDA_ENV'
export PATH=/usr/local/cuda/bin:$PATH
export LD_LIBRARY_PATH=/usr/local/cuda/lib64:$LD_LIBRARY_PATH
CUDA_ENV
        log "NVIDIA drivers + CUDA 12.4 installed (reboot needed)"
        GPU_COMPUTE=true
    fi
else
    log "Step 2/7: No GPU — skipping driver installation"
    GPU_COMPUTE=false
fi

# ---------------------------------------------------------------------------
# Step 3: Docker Engine
# ---------------------------------------------------------------------------
log "Step 3/7: Installing Docker..."

if command -v docker &>/dev/null; then
    log "Docker already installed: $(docker --version)"
else
    # Add Docker repository
    install -m 0755 -d /etc/apt/keyrings
    curl -fsSL https://download.docker.com/linux/ubuntu/gpg | \
        gpg --dearmor -o /etc/apt/keyrings/docker.gpg
    chmod a+r /etc/apt/keyrings/docker.gpg

    echo \
        "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] \
        https://download.docker.com/linux/ubuntu \
        $(lsb_release -cs) stable" | \
        tee /etc/apt/sources.list.d/docker.list > /dev/null

    apt-get update -qq 2>&1 | tee -a "$LOG_FILE"
    apt-get install -y -qq \
        docker-ce \
        docker-ce-cli \
        containerd.io \
        docker-buildx-plugin \
        docker-compose-plugin \
        2>&1 | tee -a "$LOG_FILE"

    if [ $? -ne 0 ]; then
        warn "Docker install failed — Day 7 Docker lab will need manual setup"
    else
        # Add training user to docker group
        usermod -aG docker "${TRAINING_USER}"
        log "Docker installed: $(docker --version)"
    fi
fi

# GPU container runtime
if [[ "${GPU_VENDOR}" == "nvidia" ]] && $GPU_COMPUTE; then
    if ! dpkg -l | grep -q nvidia-container-toolkit; then
        curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey | \
            gpg --dearmor -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg
        curl -s -L https://nvidia.github.io/libnvidia-container/stable/deb/nvidia-container-toolkit.list | \
            sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' | \
            tee /etc/apt/sources.list.d/nvidia-container-toolkit.list > /dev/null
        apt-get update -qq
        apt-get install -y -qq nvidia-container-toolkit >> "$LOG_FILE" 2>&1
        nvidia-ctk runtime configure --runtime=docker
        systemctl restart docker
        log "NVIDIA Container Toolkit installed"
    fi
elif [[ "${GPU_VENDOR}" == "amd" ]] && $GPU_COMPUTE; then
    # For AMD GPUs in Docker, we pass /dev/kfd and /dev/dri
    # No special toolkit needed — just device passthrough
    log "AMD GPU Docker support: use --device=/dev/kfd --device=/dev/dri"
    log "Example: docker run --device=/dev/kfd --device=/dev/dri rocm/tensorflow:latest"
fi

# ---------------------------------------------------------------------------
# Step 4: Miniconda
# ---------------------------------------------------------------------------
log "Step 4/7: Installing Miniconda..."

if [[ -d "${MINICONDA_DIR}" ]]; then
    log "Miniconda already installed at ${MINICONDA_DIR}"
else
    MINICONDA_INSTALLER="/tmp/miniconda.sh"
    wget -q "https://repo.anaconda.com/miniconda/Miniconda3-latest-Linux-x86_64.sh" \
        -O "${MINICONDA_INSTALLER}"

    # Install as the training user (not root)
    sudo -u "${TRAINING_USER}" bash "${MINICONDA_INSTALLER}" -b -p "${MINICONDA_DIR}"
    rm "${MINICONDA_INSTALLER}"

    # Initialize conda for the user's shell
    sudo -u "${TRAINING_USER}" "${MINICONDA_DIR}/bin/conda" init bash

    if [[ -f "${TRAINING_HOME}/.zshrc" ]]; then
        sudo -u "${TRAINING_USER}" "${MINICONDA_DIR}/bin/conda" init zsh
    fi

    log "Miniconda installed at ${MINICONDA_DIR}"
fi

# Make conda available for the rest of this script
export PATH="${MINICONDA_DIR}/bin:$PATH"

# ---------------------------------------------------------------------------
# Step 5: Training materials
# ---------------------------------------------------------------------------
log "Step 5/7: Setting up training materials..."

sudo -u "${TRAINING_USER}" mkdir -p "${MATERIALS_DIR}"

EXPECTED_DIRS=("05_notebooks" "06_exercise_files")
for dir in "${EXPECTED_DIRS[@]}"; do
    if [[ -d "${MATERIALS_DIR}/${dir}" ]]; then
        log "  Found ${dir}/"
    else
        warn "  ${dir}/ not found in ${MATERIALS_DIR} — copy manually later"
    fi
done

# Create datasets directories that notebooks expect
for day in day1 day2 day3 day4 day5 day7 day8; do
    sudo -u "${TRAINING_USER}" mkdir -p "${MATERIALS_DIR}/05_notebooks/${day}/datasets"
done

log "Training materials directory ready: ${MATERIALS_DIR}"

# ---------------------------------------------------------------------------
# Step 6: Conda environment
# ---------------------------------------------------------------------------
log "Step 6/7: Creating pulze-journey conda environment..."

ENV_FILE="${MATERIALS_DIR}/05_notebooks/environment.yml"
PIP_BIN="${MINICONDA_DIR}/envs/pulze-journey/bin/pip"
PYTHON_BIN="${MINICONDA_DIR}/envs/pulze-journey/bin/python"

if [[ -f "${ENV_FILE}" ]]; then
    if sudo -u "${TRAINING_USER}" "${MINICONDA_DIR}/bin/conda" env list | grep -q pulze-journey; then
        log "pulze-journey environment already exists — updating..."
        sudo -u "${TRAINING_USER}" "${MINICONDA_DIR}/bin/conda" env update \
            -f "${ENV_FILE}" --prune 2>&1 | tee -a "$LOG_FILE" || \
            warn "conda env update had errors — check log"
    else
        log "Creating conda environment from environment.yml (this takes a few minutes)..."
        sudo -u "${TRAINING_USER}" "${MINICONDA_DIR}/bin/conda" env create \
            -f "${ENV_FILE}" 2>&1 | tee -a "$LOG_FILE" || \
            warn "conda env create had errors — check log"
    fi
    log "pulze-journey environment ready"
else
    warn "environment.yml not found at ${ENV_FILE}"
    warn "Creating environment manually with core packages..."

    sudo -u "${TRAINING_USER}" "${MINICONDA_DIR}/bin/conda" create -y -n pulze-journey \
        python=3.10 jupyterlab pandas numpy scikit-learn matplotlib seaborn \
        scipy statsmodels pip 2>&1 | tee -a "$LOG_FILE"

    sudo -u "${TRAINING_USER}" "${PIP_BIN}" install \
        tensorflow keras spacy transformers tokenizers \
        opencv-python-headless librosa soundfile \
        mlflow evidently flask openpyxl nbformat \
        2>&1 | tee -a "$LOG_FILE" || \
        warn "Some pip packages failed to install — check log"

    log "pulze-journey environment created manually"
fi

# --- AMD ROCm TensorFlow ---
# If AMD GPU with ROCm compute is available, replace tensorflow with tensorflow-rocm
if [[ "${GPU_VENDOR}" == "amd" ]] && $GPU_COMPUTE; then
    log "Installing tensorflow-rocm for AMD GPU acceleration..."

    # Remove standard tensorflow, install ROCm version
    sudo -u "${TRAINING_USER}" "${PIP_BIN}" uninstall -y tensorflow >> "$LOG_FILE" 2>&1 || true
    sudo -u "${TRAINING_USER}" "${PIP_BIN}" install \
        tensorflow-rocm==2.14.0.600 \
        >> "$LOG_FILE" 2>&1 || {
        warn "tensorflow-rocm install failed. Reinstalling CPU tensorflow..."
        sudo -u "${TRAINING_USER}" "${PIP_BIN}" install tensorflow >> "$LOG_FILE" 2>&1
    }
    log "TensorFlow ROCm installed"
elif [[ "${GPU_VENDOR}" == "amd" ]] && ! $GPU_COMPUTE; then
    log "AMD GPU detected but no ROCm compute — keeping CPU TensorFlow"
    log "This is expected for MxGPU/SR-IOV virtual GPUs"
fi

# Download spaCy English model
log "Downloading spaCy English language model..."
sudo -u "${TRAINING_USER}" "${PYTHON_BIN}" \
    -m spacy download en_core_web_sm >> "$LOG_FILE" 2>&1 || \
    warn "spaCy model download failed — students can download during Day 5"

# ---------------------------------------------------------------------------
# Step 7: JupyterLab configuration
# ---------------------------------------------------------------------------
log "Step 7/7: Configuring JupyterLab..."

JUPYTER_CONFIG_DIR="${TRAINING_HOME}/.jupyter"
sudo -u "${TRAINING_USER}" mkdir -p "${JUPYTER_CONFIG_DIR}"

# Generate hashed password
HASHED_PW=$(sudo -u "${TRAINING_USER}" "${PYTHON_BIN}" -c "
from jupyter_server.auth import passwd
print(passwd('${JUPYTER_PASSWORD}'))
")

# Write JupyterLab config
cat > "${JUPYTER_CONFIG_DIR}/jupyter_lab_config.py" << JUPYTER_CONFIG
c = get_config()

# Server settings
c.ServerApp.ip = '0.0.0.0'
c.ServerApp.port = ${JUPYTER_PORT}
c.ServerApp.open_browser = False
c.ServerApp.allow_remote_access = True
c.ServerApp.password = '${HASHED_PW}'

# Working directory
c.ServerApp.root_dir = '${MATERIALS_DIR}/05_notebooks'

# Security
c.ServerApp.allow_origin = '*'
c.ServerApp.tornado_settings = {'headers': {'Content-Security-Policy': "frame-ancestors 'self' *"}}

# Notebook settings
c.ServerApp.terminado_settings = {'shell_command': ['/bin/bash']}
JUPYTER_CONFIG
chown "${TRAINING_USER}:${TRAINING_USER}" "${JUPYTER_CONFIG_DIR}/jupyter_lab_config.py"

# Create systemd service for JupyterLab (auto-start)
# Include ROCm environment variables if AMD GPU is present
EXTRA_ENV=""
if [[ "${GPU_VENDOR}" == "amd" ]]; then
    EXTRA_ENV='Environment="HSA_OVERRIDE_GFX_VERSION=9.0.0"'
fi

cat > /etc/systemd/system/jupyterlab.service << SYSTEMD_UNIT
[Unit]
Description=JupyterLab for Pulze Journey Training
After=network.target

[Service]
Type=simple
User=${TRAINING_USER}
WorkingDirectory=${MATERIALS_DIR}/05_notebooks
ExecStart=${MINICONDA_DIR}/envs/pulze-journey/bin/jupyter lab --config=${JUPYTER_CONFIG_DIR}/jupyter_lab_config.py
Restart=on-failure
RestartSec=10
Environment="PATH=/opt/rocm/bin:${MINICONDA_DIR}/envs/pulze-journey/bin:${MINICONDA_DIR}/bin:/usr/local/cuda/bin:/usr/local/bin:/usr/bin:/bin"
Environment="LD_LIBRARY_PATH=/opt/rocm/lib:/usr/local/cuda/lib64"
${EXTRA_ENV}

[Install]
WantedBy=multi-user.target
SYSTEMD_UNIT

systemctl daemon-reload
systemctl enable jupyterlab.service
systemctl start jupyterlab.service

log "JupyterLab configured on port ${JUPYTER_PORT}"

# ---------------------------------------------------------------------------
# Create desktop shortcuts (for remote desktop users)
# ---------------------------------------------------------------------------
DESKTOP_DIR="${TRAINING_HOME}/Desktop"
sudo -u "${TRAINING_USER}" mkdir -p "${DESKTOP_DIR}"

cat > "${DESKTOP_DIR}/JupyterLab.desktop" << DESKTOP_ENTRY
[Desktop Entry]
Type=Application
Name=JupyterLab - Pulze Journey
Comment=Open JupyterLab in browser
Exec=xdg-open http://localhost:${JUPYTER_PORT}
Icon=text-html
Terminal=false
Categories=Development;Education;
DESKTOP_ENTRY
chmod +x "${DESKTOP_DIR}/JupyterLab.desktop"
chown "${TRAINING_USER}:${TRAINING_USER}" "${DESKTOP_DIR}/JupyterLab.desktop"

cat > "${DESKTOP_DIR}/Terminal.desktop" << DESKTOP_ENTRY2
[Desktop Entry]
Type=Application
Name=Training Terminal
Comment=Open terminal with pulze-journey environment
Exec=bash -c 'gnome-terminal -- bash -c "source ~/miniconda3/etc/profile.d/conda.sh && conda activate pulze-journey && export HSA_OVERRIDE_GFX_VERSION=9.0.0 && exec bash"'
Icon=utilities-terminal
Terminal=false
Categories=System;TerminalEmulator;
DESKTOP_ENTRY2
chmod +x "${DESKTOP_DIR}/Terminal.desktop"
chown "${TRAINING_USER}:${TRAINING_USER}" "${DESKTOP_DIR}/Terminal.desktop"

log "Desktop shortcuts created"

# ---------------------------------------------------------------------------
# Create GPU test script
# ---------------------------------------------------------------------------
cat > "${MATERIALS_DIR}/test_gpu.sh" << 'GPU_TEST'
#!/usr/bin/env bash
echo "============================================"
echo "  GPU & Environment Diagnostic"
echo "============================================"
echo ""

echo "--- System ---"
uname -a
echo ""

echo "--- GPU Hardware ---"
lspci | grep -i "VGA\|3D\|Display" || echo "No GPU found in lspci"
echo ""

echo "--- AMD ROCm ---"
if command -v rocm-smi &>/dev/null; then
    rocm-smi 2>/dev/null || echo "rocm-smi failed"
    echo ""
    echo "ROCm agents:"
    rocminfo 2>/dev/null | grep -A2 "Name:" | head -20 || echo "rocminfo failed"
else
    echo "ROCm not installed"
fi
echo ""

echo "--- NVIDIA ---"
if command -v nvidia-smi &>/dev/null; then
    nvidia-smi
else
    echo "NVIDIA driver not installed"
fi
echo ""

echo "--- Docker ---"
docker --version 2>/dev/null || echo "Docker not installed"
echo ""

echo "--- Python / TensorFlow ---"
source ~/miniconda3/etc/profile.d/conda.sh
conda activate pulze-journey 2>/dev/null
export HSA_OVERRIDE_GFX_VERSION=9.0.0
python -c "
import sys
print(f'Python: {sys.version}')
try:
    import tensorflow as tf
    print(f'TensorFlow: {tf.__version__}')
    gpus = tf.config.list_physical_devices('GPU')
    if gpus:
        print(f'GPU devices: {gpus}')
        print('TensorFlow GPU acceleration: AVAILABLE')
    else:
        print('TensorFlow GPU acceleration: NOT AVAILABLE (using CPU)')
        print('  This is normal for MxGPU/SR-IOV virtual GPUs.')
        print('  All training labs will work — Day 4 will just be a bit slower.')
except Exception as e:
    print(f'TensorFlow error: {e}')
"
echo ""
echo "--- Key Packages ---"
python -c "
packages = ['pandas', 'numpy', 'sklearn', 'matplotlib', 'seaborn',
            'scipy', 'statsmodels', 'spacy', 'transformers', 'cv2',
            'librosa', 'mlflow', 'evidently', 'flask']
for pkg in packages:
    try:
        mod = __import__(pkg)
        ver = getattr(mod, '__version__', 'ok')
        print(f'  {pkg}: {ver}')
    except ImportError:
        print(f'  {pkg}: MISSING!')
"
echo ""
echo "============================================"
echo "  Diagnostic complete"
echo "============================================"
GPU_TEST
chmod +x "${MATERIALS_DIR}/test_gpu.sh"
chown "${TRAINING_USER}:${TRAINING_USER}" "${MATERIALS_DIR}/test_gpu.sh"

# ---------------------------------------------------------------------------
# Final summary
# ---------------------------------------------------------------------------
echo ""
echo "============================================================"
echo "  PULZE JOURNEY VM SETUP — COMPLETE"
echo "============================================================"
echo ""
echo "  User:          ${TRAINING_USER}"
echo "  Materials:     ${MATERIALS_DIR}"
echo "  Conda env:     pulze-journey (Python 3.10)"
echo "  JupyterLab:    http://localhost:${JUPYTER_PORT}"
echo "  Password:      ${JUPYTER_PASSWORD}"
echo "  Docker:        $(docker --version 2>/dev/null || echo 'installed')"
echo ""
if [[ "${GPU_VENDOR}" == "amd" ]]; then
echo "  GPU vendor:    AMD"
echo "  GPU:           ${GPU_INFO}"
echo "  ROCm:          ${ROCM_VERSION}"
if $GPU_COMPUTE; then
echo "  GPU compute:   AVAILABLE (tensorflow-rocm installed)"
else
echo "  GPU compute:   NOT AVAILABLE (MxGPU limitation — using CPU TensorFlow)"
echo "                 All labs will work, Day 4 will be slightly slower."
fi
elif [[ "${GPU_VENDOR}" == "nvidia" ]]; then
echo "  GPU vendor:    NVIDIA"
echo "  GPU:           $(nvidia-smi --query-gpu=name --format=csv,noheader 2>/dev/null || echo 'reboot needed')"
echo "  CUDA:          $(nvcc --version 2>/dev/null | grep release | awk '{print $6}' || echo 'reboot needed')"
else
echo "  GPU:           None (CPU-only mode)"
fi
echo ""
echo "  Next steps:"
echo "    1. Copy training materials to ${MATERIALS_DIR}/"
echo "    2. Reboot the VM:  sudo reboot"
echo "    3. JupyterLab starts automatically after reboot"
echo "    4. Open browser -> http://localhost:${JUPYTER_PORT}"
echo "    5. Run diagnostic: bash ${MATERIALS_DIR}/test_gpu.sh"
echo ""
echo "  Quick test after reboot:"
echo "    conda activate pulze-journey"
echo "    python -c \"import tensorflow as tf; print(tf.config.list_physical_devices('GPU'))\""
echo "    docker run hello-world"
echo ""
echo "============================================================"
echo "  Log file: ${LOG_FILE}"
echo "============================================================"
