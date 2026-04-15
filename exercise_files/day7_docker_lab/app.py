"""
Flask API wrapper for the Credit Scoring Model
================================================
Day 7 — Containerisation Lab (Slide 14)

This file provides a minimal Flask application that serves predictions
from a pre-trained credit scoring model. Your task is to write a
Dockerfile that packages this application into a container.

Endpoints
---------
GET  /health          → Returns {"status": "healthy"}
POST /predict         → Accepts JSON, returns prediction and probability
GET  /model-info      → Returns model metadata

Example request:
    curl -X POST http://localhost:5000/predict \
         -H "Content-Type: application/json" \
         -d '{"features": [0.5, -1.2, 0.8, 2.1, -0.3, 1.5, 0.2, -0.9, 1.1, 0.4]}'
"""

import os
import json
import logging
from datetime import datetime

import joblib
import numpy as np
from flask import Flask, request, jsonify

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
MODEL_PATH = os.environ.get("MODEL_PATH", "final_model.pkl")
HOST = os.environ.get("HOST", "0.0.0.0")
PORT = int(os.environ.get("PORT", 5000))
LOG_LEVEL = os.environ.get("LOG_LEVEL", "INFO")

# ---------------------------------------------------------------------------
# Logging
# ---------------------------------------------------------------------------
logging.basicConfig(
    level=getattr(logging, LOG_LEVEL),
    format="%(asctime)s [%(levelname)s] %(message)s",
)
logger = logging.getLogger(__name__)

# ---------------------------------------------------------------------------
# App initialisation
# ---------------------------------------------------------------------------
app = Flask(__name__)

# Load model at startup
logger.info(f"Loading model from {MODEL_PATH} ...")
model = joblib.load(MODEL_PATH)
logger.info("Model loaded successfully.")

# Store startup metadata
MODEL_INFO = {
    "model_type": type(model).__name__,
    "model_path": MODEL_PATH,
    "loaded_at": datetime.utcnow().isoformat(),
    "expected_features": 10,
    "target_labels": ["low_risk", "high_risk"],
}


# ---------------------------------------------------------------------------
# Routes
# ---------------------------------------------------------------------------
@app.route("/health", methods=["GET"])
def health():
    """Simple health-check endpoint."""
    return jsonify({"status": "healthy", "timestamp": datetime.utcnow().isoformat()})


@app.route("/model-info", methods=["GET"])
def model_info():
    """Return metadata about the loaded model."""
    return jsonify(MODEL_INFO)


@app.route("/predict", methods=["POST"])
def predict():
    """
    Accept a JSON payload with a 'features' key containing a list of
    numeric values, and return the model's prediction and probability.
    """
    try:
        data = request.get_json(force=True)

        if "features" not in data:
            return jsonify({"error": "Missing 'features' key in request body."}), 400

        features = np.array(data["features"]).reshape(1, -1)

        if features.shape[1] != MODEL_INFO["expected_features"]:
            return jsonify({
                "error": f"Expected {MODEL_INFO['expected_features']} features, "
                         f"got {features.shape[1]}."
            }), 400

        # Predict
        prediction = int(model.predict(features)[0])
        probabilities = model.predict_proba(features)[0].tolist()

        label = MODEL_INFO["target_labels"][prediction]

        return jsonify({
            "prediction": prediction,
            "label": label,
            "probabilities": {
                MODEL_INFO["target_labels"][i]: round(p, 4)
                for i, p in enumerate(probabilities)
            },
            "timestamp": datetime.utcnow().isoformat(),
        })

    except Exception as e:
        logger.exception("Prediction failed")
        return jsonify({"error": str(e)}), 500


# ---------------------------------------------------------------------------
# Entrypoint
# ---------------------------------------------------------------------------
if __name__ == "__main__":
    logger.info(f"Starting server on {HOST}:{PORT}")
    app.run(host=HOST, port=PORT, debug=False)
