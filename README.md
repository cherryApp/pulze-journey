# Pulze Data/AI Practitioner Journey

Training materials for a seven-day hands-on programme covering the full data/AI practitioner journey: data quality, feature engineering, classical ML, deep learning, unstructured data, MLOps, and a capstone project.

## Repository layout

```
pulze-journey/
├── notebooks/              # 20 Jupyter notebooks + environment files
│   ├── environment.yml     # Conda env (TensorFlow variant)
│   ├── environment_pt.yml  # Conda env (PyTorch variant — recommended for CPU)
│   ├── day1/ ... day8/
├── exercise_files/         # Day 7 Docker lab + GitHub Actions reference card
└── setup/
    ├── linux/              # Ubuntu/Linux VM setup (NVIDIA or ROCm)
    └── windows/            # Windows 11 VM setup walkthrough
```

## Quick start

### 1. Clone this repo on your VM

```bash
git clone https://github.com/<your-org-or-user>/pulze-journey.git
cd pulze-journey
```

### 2. Install the environment

You need Miniconda/Anaconda. See `setup/linux/` or `setup/windows/` for automated installers that handle everything (Python, conda, Jupyter, and training materials).

If Miniconda is already installed:

```bash
# PyTorch (CPU) — works on any machine, no GPU needed
conda env create -f notebooks/environment_pt.yml

# Or TensorFlow (if you have GPU acceleration set up)
conda env create -f notebooks/environment.yml

conda activate pulze-journey
```

### 3. Launch JupyterLab

```bash
cd notebooks
jupyter lab
```

Then open the `day1/` folder in the JupyterLab file browser and work through the labs in order.

## Day map

| Day | Topic | Notebooks |
|-----|-------|-----------|
| 1 | Data quality audit, imputation, outlier detection | 5 |
| 2 | Feature engineering, multicollinearity, preprocessing pipelines | 3 |
| 3 | Logistic regression | 1 |
| 4 | Deep learning: MLP debugging, LSTM, transfer learning | 4 (TF + `_pt` PyTorch variants) |
| 5 | Unstructured data: NLP, image, audio, multimodal fusion | 4 |
| 7 | MLOps: model monitoring, Docker containerisation, GitHub Actions CI/CD | 1 notebook + exercise files |
| 8 | Capstone project + pipeline stress test | 2 |

## Which environment should I use?

- **`environment_pt.yml` (PyTorch, CPU)** — recommended. Works on any machine, no GPU or CUDA/ROCm setup needed. All labs run comfortably on CPU.
- **`environment.yml` (TensorFlow)** — use if your VM has working NVIDIA CUDA or AMD ROCm compute. Day 4 notebooks have both TensorFlow (`lab2_mlp_debugging.ipynb`) and PyTorch (`lab2_mlp_debugging_pt.ipynb`) variants; pick whichever matches the environment you installed.

## License / Usage

Internal training materials. Not for public redistribution.
