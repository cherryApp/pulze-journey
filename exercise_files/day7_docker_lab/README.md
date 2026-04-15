# Day 7 — Docker Containerisation Lab

## Objective
Package a pre-trained credit scoring model into a Docker container and serve predictions via a REST API.

## Files Provided

| File | Description |
|------|-------------|
| `app.py` | Flask API that loads the model and exposes `/predict`, `/health`, and `/model-info` endpoints |
| `final_model.pkl` | Pre-trained RandomForestClassifier (10 features, binary classification) |
| `requirements.txt` | Python dependencies |
| `Dockerfile.skeleton` | **Your starting point** — fill in the blanks to create a working Dockerfile |

## Instructions

1. Rename `Dockerfile.skeleton` to `Dockerfile`
2. Complete each step following the hints in the comments
3. Build your image: `docker build -t credit-scorer .`
4. Run the container: `docker run -p 5000:5000 credit-scorer`
5. Test it:
   ```bash
   # Health check
   curl http://localhost:5000/health

   # Model info
   curl http://localhost:5000/model-info

   # Make a prediction
   curl -X POST http://localhost:5000/predict \
        -H "Content-Type: application/json" \
        -d '{"features": [0.5, -1.2, 0.8, 2.1, -0.3, 1.5, 0.2, -0.9, 1.1, 0.4]}'
   ```

## Success Criteria
- Container builds without errors
- `/health` returns `{"status": "healthy"}`
- `/predict` returns a valid prediction with probabilities
- Image uses a slim base (< 500 MB)

## Bonus Challenges
- Add a `.dockerignore` file
- Use multi-stage build to reduce image size
- Add environment variable configuration
- Implement a `docker-compose.yml` for easier orchestration
