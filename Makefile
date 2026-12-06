# Raccourcis du projet. Sous Windows sans make : copier la commande Python correspondante.
PY ?= python
export MLFLOW_DISABLE_TELEMETRY=true

.PHONY: install pipeline extraire preparer entrainer drift retrain rollback exporter api test lint mlflow-ui up down trafic dvc

install:          ## Installer les dépendances de développement
	$(PY) -m pip install -r requirements-dev.txt

pipeline:         ## Donnée brute -> modèle enregistré et promu (une seule commande)
	$(PY) -m src.pipeline

extraire:
	$(PY) -m src.ingestion.extract
preparer:
	$(PY) -m src.preprocessing.clean
entrainer:
	$(PY) -m src.training.train

drift:            ## Simulation contrôlée des 4 scénarios + rapports HTML/JSON
	$(PY) -m src.monitoring.simulate --scenario tous

retrain:          ## Détection de dérive + réentraînement automatique si étiquettes disponibles
	$(PY) -m src.monitoring.simulate --scenario nouveau_segment --auto-retrain

rollback:         ## Retour à la version champion précédente
	$(PY) -m src.training.registry rollback

exporter:
	$(PY) -m src.training.registry exporter

api:              ## Lancer l'API en local
	uvicorn src.serving.app:app --reload --port 8000

test:             ## Tests + couverture
	pytest --cov --cov-report=term-missing

lint:
	ruff check . && ruff format --check .

mlflow-ui:        ## Interface MLflow locale (backend SQLite)
	mlflow ui --backend-store-uri sqlite:///mlflow.db --port 5000

up:               ## Pile complète Docker (API, MLflow, PostgreSQL, Azurite, Prometheus, Grafana)
	docker compose up -d --build
down:
	docker compose down

trafic:           ## Trafic simulé vers l'API (alimente Grafana)
	$(PY) scripts/simuler_trafic.py --scenario controle --n 300

dvc:              ## Rejouer le pipeline avec DVC (seules les étapes dont les entrées ont changé)
	dvc repro
