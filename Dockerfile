# Image de service de l'API de prédiction (utilisateur non root, healthcheck)
ARG BASE_IMAGE=python:3.12-slim
FROM ${BASE_IMAGE}
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 PIP_NO_CACHE_DIR=1 \
    LOG_DIR=/app/logs MLFLOW_DISABLE_TELEMETRY=true
WORKDIR /app

COPY requirements.txt .
RUN pip install -r requirements.txt

COPY configs/ configs/
COPY src/ src/
# Modèle champion exporté par le pipeline (python -m src.pipeline) + jeu de référence pour la dérive
COPY models/ models/
COPY data/reference/ data/reference/

RUN useradd --create-home appuser && mkdir -p /app/logs && chown -R appuser /app
USER appuser

ARG MODEL_VERSION=inconnue
LABEL org.opencontainers.image.title="churn-api" model.version=$MODEL_VERSION
EXPOSE 8000
HEALTHCHECK --interval=15s --timeout=3s --retries=3 \
    CMD python -c "import urllib.request; urllib.request.urlopen('http://localhost:8000/health', timeout=2)"
CMD ["uvicorn", "src.serving.app:app", "--host", "0.0.0.0", "--port", "8000", "--workers", "1"]
