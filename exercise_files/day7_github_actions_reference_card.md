# GitHub Actions — Quick Reference Card
## Day 7: CI/CD for ML Pipelines

---

## Workflow File Location
All workflow files live in: `.github/workflows/<name>.yml`

---

## Basic Workflow Structure

```yaml
name: ML Pipeline CI                    # Display name in GitHub UI

on:                                      # Trigger events
  push:
    branches: [main, develop]
  pull_request:
    branches: [main]
  schedule:
    - cron: '0 6 * * 1'                 # Every Monday at 06:00 UTC
  workflow_dispatch:                      # Manual trigger button

jobs:
  test:                                  # Job ID (your choice)
    runs-on: ubuntu-latest               # Runner OS
    steps:
      - uses: actions/checkout@v4        # Clone your repo
      - name: Set up Python
        uses: actions/setup-python@v5
        with:
          python-version: '3.10'
      - name: Install dependencies
        run: pip install -r requirements.txt
      - name: Run tests
        run: pytest tests/ -v
```

---

## Most Common Actions

| Action | Purpose | Example |
|--------|---------|---------|
| `actions/checkout@v4` | Clone repository | `uses: actions/checkout@v4` |
| `actions/setup-python@v5` | Install Python | `with: python-version: '3.10'` |
| `actions/upload-artifact@v4` | Save files between jobs | Upload model, reports |
| `actions/download-artifact@v4` | Retrieve saved files | Download in deploy job |
| `actions/cache@v4` | Cache pip/conda packages | Speed up installs |

---

## Trigger Events (`on:`)

```yaml
# Push to specific branches
on:
  push:
    branches: [main]
    paths: ['src/**', 'models/**']       # Only if these files change

# Pull request
on:
  pull_request:
    types: [opened, synchronize]

# Scheduled (cron syntax: min hour day month weekday)
on:
  schedule:
    - cron: '0 2 * * *'                 # Daily at 2 AM UTC

# Manual trigger with inputs
on:
  workflow_dispatch:
    inputs:
      environment:
        description: 'Target environment'
        required: true
        default: 'staging'
        type: choice
        options: [staging, production]
```

---

## Environment Variables & Secrets

```yaml
env:                                     # Workflow-level env vars
  PYTHON_VERSION: '3.10'
  MODEL_REGISTRY: 's3://models/'

jobs:
  train:
    runs-on: ubuntu-latest
    env:                                 # Job-level env vars
      MLFLOW_TRACKING_URI: ${{ secrets.MLFLOW_URI }}
    steps:
      - name: Deploy model
        env:                             # Step-level env vars
          AWS_ACCESS_KEY_ID: ${{ secrets.AWS_KEY }}
          AWS_SECRET_ACCESS_KEY: ${{ secrets.AWS_SECRET }}
        run: python deploy.py
```

**Setting secrets:** Repository → Settings → Secrets and variables → Actions → New repository secret

---

## Multi-Job Workflow (ML Pipeline)

```yaml
jobs:
  lint:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - run: pip install flake8 && flake8 src/

  test:
    needs: lint                          # Runs AFTER lint succeeds
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - run: pip install -r requirements.txt
      - run: pytest tests/ -v --tb=short

  train:
    needs: test                          # Runs AFTER test succeeds
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - run: pip install -r requirements.txt
      - run: python train.py
      - uses: actions/upload-artifact@v4
        with:
          name: trained-model
          path: models/model.pkl

  deploy:
    needs: train
    if: github.ref == 'refs/heads/main'  # Only deploy from main
    runs-on: ubuntu-latest
    steps:
      - uses: actions/download-artifact@v4
        with:
          name: trained-model
      - run: python deploy.py
```

---

## Caching Dependencies (Speed Up Builds)

```yaml
- name: Cache pip packages
  uses: actions/cache@v4
  with:
    path: ~/.cache/pip
    key: ${{ runner.os }}-pip-${{ hashFiles('requirements.txt') }}
    restore-keys: |
      ${{ runner.os }}-pip-
```

---

## Matrix Strategy (Test Multiple Versions)

```yaml
jobs:
  test:
    runs-on: ubuntu-latest
    strategy:
      matrix:
        python-version: ['3.9', '3.10', '3.11']
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-python@v5
        with:
          python-version: ${{ matrix.python-version }}
      - run: pip install -r requirements.txt
      - run: pytest tests/ -v
```

---

## ML-Specific Patterns

### Run Training on Schedule
```yaml
on:
  schedule:
    - cron: '0 3 * * 0'                 # Weekly retrain, Sunday 3 AM
jobs:
  retrain:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - run: pip install -r requirements.txt
      - run: python retrain.py
      - run: python evaluate.py > metrics.json
      - uses: actions/upload-artifact@v4
        with:
          name: training-report
          path: metrics.json
```

### Model Validation Gate
```yaml
- name: Validate model performance
  run: |
    ACCURACY=$(python evaluate.py --metric accuracy)
    echo "Model accuracy: $ACCURACY"
    if (( $(echo "$ACCURACY < 0.80" | bc -l) )); then
      echo "::error::Model accuracy below threshold!"
      exit 1
    fi
```

### Docker Build & Push
```yaml
- name: Build and push Docker image
  run: |
    docker build -t myregistry/credit-scorer:${{ github.sha }} .
    docker push myregistry/credit-scorer:${{ github.sha }}
```

---

## Useful Expressions

| Expression | Meaning |
|------------|---------|
| `${{ github.sha }}` | Current commit hash |
| `${{ github.ref_name }}` | Branch or tag name |
| `${{ github.actor }}` | Who triggered the workflow |
| `${{ secrets.MY_SECRET }}` | Access a repository secret |
| `${{ needs.train.result }}` | Result of a previous job |
| `${{ github.event.inputs.X }}` | Manual trigger input value |

---

## Debugging Tips

```yaml
# Enable debug logging
- name: Debug info
  run: |
    echo "Branch: ${{ github.ref_name }}"
    echo "Commit: ${{ github.sha }}"
    echo "Event: ${{ github.event_name }}"
    python --version
    pip list

# Continue on error (useful for non-critical steps)
- name: Optional linting
  continue-on-error: true
  run: flake8 src/ --count
```

---

## Quick Checklist for Your ML Pipeline

- [ ] **Lint** — `flake8` or `ruff` to catch syntax issues
- [ ] **Unit tests** — `pytest` on data processing and feature engineering
- [ ] **Train** — Run training script, save model artifact
- [ ] **Evaluate** — Check metrics against threshold (gate)
- [ ] **Build** — Docker image with model baked in
- [ ] **Deploy** — Push to registry / update endpoint (main branch only)
- [ ] **Monitor** — Schedule drift detection job (weekly/daily)

---

*Refer to the official documentation at [docs.github.com/en/actions](https://docs.github.com/en/actions) for the full reference.*
