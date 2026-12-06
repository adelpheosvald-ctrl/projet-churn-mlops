# Prédiction de l'attrition (churn) des clients télécom : solution MLOps de bout en bout

Projet de session du cours 420-A61-SF *Préparation de la solution d'IA* (Cégep de Sainte-Foy).

Un opérateur de télécommunications veut repérer les clients sur le point de résilier leur abonnement, **avant
qu'ils partent**, pour leur proposer une offre de rétention. Le projet couvre toute la chaîne : extraction et
contrôle des données, entraînement et comparaison de trois modèles suivis dans MLflow, API REST conteneurisée,
monitoring (Prometheus, Grafana, Loki), détection de dérive, réentraînement et retour arrière.

| Élément | Choix |
|---|---|
| Données | [IBM Telco Customer Churn](https://github.com/IBM/telco-customer-churn-on-icp4d) : 7 043 clients, 21 colonnes, licence Apache 2.0 |
| Problème | Classification binaire déséquilibrée (26,5 % de départs) |
| Modèles comparés | Régression logistique, forêt aléatoire, XGBoost, plus une référence naïve |
| Modèle retenu | Régression logistique : statistiquement équivalente à XGBoost en validation, et plus simple |
| Résultat (test) | ROC-AUC **0,846** [0,819 ; 0,870], rappel **0,897** au seuil 0,20 choisi au coût métier, 72 300 $ économisés sur 1 057 clients |
| Suivi et registre | MLflow 3 (PostgreSQL + Azure Blob Storage via Azurite), alias `champion` et `precedent` |
| Reproductibilité | DVC (`dvc repro`), graine fixée, empreinte SHA-256 des données ; deux exécutions complètes identiques |
| Service | FastAPI + Pydantic, Docker, explication SHAP par client, clé API pour l'administration |
| Observabilité | Journaux JSON (Loki), Prometheus (6 alertes), tableau de bord Grafana provisionné |
| Dérive | PSI + Kolmogorov-Smirnov / khi², 4 scénarios simulés, rapport HTML/JSON, réentraînement automatique |
| Qualité | Ruff, 63 tests Pytest, couverture **96 %** (barrière à 80 %), GitHub Actions |

Pourquoi ces choix : voir [`docs/decisions.md`](docs/decisions.md). Fiche de la source de données :
[`docs/source_donnees.md`](docs/source_donnees.md). Fiche du modèle : [`reports/fiche_modele.md`](reports/fiche_modele.md).

## Architecture

![Architecture](docs/architecture.png)

## Structure du dépôt

```
configs/config.yaml             configuration centrale (chemins, découpage, coûts, seuils, MLflow)
src/ingestion/extract.py        téléchargement avec reprise, empreinte SHA-256, manifeste
src/preprocessing/clean.py      nettoyage, schéma Pandera, découpage stratifié train/val/test/production
src/preprocessing/qualite.py    rapport de qualité des données (reports/qualite_donnees.json)
src/features/build.py           variables créées + pipeline scikit-learn (imputation, écrêtage, standardisation, one-hot)
src/training/train.py           recherche d'hyperparamètres, comparaison, seuil au coût, MLflow, registre
src/training/registry.py        barrière de promotion, rollback, export du champion, liste des versions
src/evaluation/                 métriques et intervalles, sélection du modèle, SHAP, équité, analyse d'erreurs, fiche modèle
src/serving/                    API FastAPI (schemas.py, app.py) instrumentée pour Prometheus
src/monitoring/                 détection de dérive (drift.py), scénarios et réaction (simulate.py)
src/pipeline.py                 de la donnée brute au modèle enregistré, en une commande
scripts/simuler_trafic.py       trafic de démonstration vers l'API (normal ou dérivé, avec retours)
tests/                          tests unitaires, d'intégration et d'API (données synthétiques, sans réseau)
notebooks/                      01_exploration (analyse exploratoire), 02_experimentation (expériences)
monitoring/                     Prometheus (collecte, alertes), Grafana (sources, tableau de bord), Promtail
docs/                           fiche de la source, journal des décisions, schéma d'architecture
dvc.yaml, dvc.lock              pipeline DVC en 4 étapes et empreintes de chaque entrée et sortie
reports/                        métriques, figures, rapports de dérive et de réentraînement (générés)
```

## Prérequis

- Python **3.12 ou plus**, Git, et pour la pile complète Docker Engine ou Docker Desktop avec Compose v2.
  `make` est pratique mais pas obligatoire.
- Aucun compte payant ni clé d'API : les données sont téléchargées depuis le dépôt public d'IBM.

## Installation

```bash
git clone <url-du-depot> && cd projet-churn-mlops
python -m venv .venv && source .venv/bin/activate      # Windows : .venv\Scripts\activate
pip install -r requirements-dev.txt
cp .env.example .env                                     # puis changer les mots de passe et la clé API
```

## Exécution rapide (sans Docker, MLflow en SQLite local)

```bash
dvc repro                                                # extraire -> preparer -> entrainer -> derive (environ 1 min 30)
# ou, sans DVC : python -m src.pipeline puis python -m src.monitoring.simulate --scenario tous
uvicorn src.serving.app:app --port 8000                  # API : http://localhost:8000/docs
mlflow ui --backend-store-uri sqlite:///mlflow.db        # MLflow : http://localhost:5000
pytest --cov                                             # tests et couverture
```

`dvc repro` doit être lancé dans l'environnement virtuel activé : les étapes appellent `python`. Il ne rejoue
que les étapes dont le code, un paramètre de `configs/config.yaml` ou une donnée a changé (`dvc dag` affiche
le graphe). Avec `make` : `make pipeline`, `make drift`, `make api`, `make mlflow-ui`, `make test`.

## Pile complète Docker

```bash
docker compose up -d postgres azurite mlflow             # 1. serveur MLflow (PostgreSQL + Azure Blob émulé)
export MLFLOW_TRACKING_URI=http://localhost:5000         #    PowerShell : $env:MLFLOW_TRACKING_URI="http://localhost:5000"
dvc repro                                                # 2. entraîner et enregistrer le champion
docker compose up -d --build                             # 3. API, Prometheus, Grafana, Loki, Promtail
python scripts/simuler_trafic.py --scenario controle --n 600          # 4. trafic normal
python scripts/simuler_trafic.py --scenario nouveau_segment --n 1200  # 5. trafic dérivé : alerte en 1 à 2 min
```

Pour que l'API charge le champion depuis le registre plutôt que le modèle embarqué dans l'image :
`MODEL_SOURCE=mlflow docker compose up -d api`.

| Service | Adresse |
|---|---|
| API (Swagger) | http://localhost:8000/docs |
| MLflow | http://localhost:5000 |
| Prometheus (alertes) | http://localhost:9090/alerts |
| Grafana (tableau « Churn : monitoring de l'API et du modèle ») | http://localhost:3000 (admin / `GRAFANA_PASSWORD`) |

## Utiliser l'API

```bash
curl -X POST localhost:8000/predict -H "Content-Type: application/json" -d '{
  "gender":"Female","SeniorCitizen":"No","Partner":"Yes","Dependents":"No","tenure":2,
  "PhoneService":"Yes","MultipleLines":"No","InternetService":"Fiber optic","OnlineSecurity":"No",
  "OnlineBackup":"No","DeviceProtection":"No","TechSupport":"No","StreamingTV":"Yes","StreamingMovies":"Yes",
  "Contract":"Month-to-month","PaperlessBilling":"Yes","PaymentMethod":"Electronic check",
  "MonthlyCharges":95.7,"TotalCharges":191.4}'
# {"prediction_id":"…","probabilite_churn":0.8332,"churn_predit":true,"seuil":0.2,
#  "niveau_risque":"eleve","action_recommandee":"appel prioritaire","version_modele":"1"}
```

| Point d'accès | Rôle |
|---|---|
| `POST /predict`, `POST /predict/batch` | prédiction pour 1 client ou un lot (1 000 au plus) ; 422 détaillé si l'entrée est invalide |
| `POST /explain` | prédiction et principaux facteurs (valeurs SHAP agrégées par variable) |
| `POST /feedback` | étiquette réelle observée plus tard, pour la ROC-AUC en ligne |
| `GET /monitoring/drift` | dérive des 500 dernières entrées par rapport à la référence ; met à jour les jauges Prometheus |
| `GET /health`, `GET /ready`, `GET /model` | vivacité, disponibilité, version servie |
| `POST /admin/reload` | recharge le champion sans redémarrage (en-tête `X-API-Key`) |
| `GET /metrics` | métriques Prometheus |

## Réentraînement et retour arrière (rollback)

```bash
python -m src.monitoring.simulate --scenario nouveau_segment --auto-retrain   # dérive détectée -> nouvelle version
python -m src.training.registry lister                                         # versions, alias, statut
python -m src.training.registry rollback                                       # champion <- precedent, export models/
curl -X POST localhost:8000/admin/reload -H "X-API-Key: $API_ADMIN_KEY"        # l'API sert de nouveau l'ancienne version
```

Une nouvelle version devient `champion` seulement si sa ROC-AUC de test atteint 0,80 **et** ne baisse pas de
plus de 0,005 par rapport au champion. Sans étiquettes fiables (scénario `hausse_tarifaire`), aucun
réentraînement n'est lancé : on alerte seulement.

## Tests et CI/CD

```bash
ruff check . && ruff format --check .
pytest --cov                                # 63 tests, couverture 96 %, échec sous 80 %
```

Le workflow `.github/workflows/ci-cd.yml` s'exécute à chaque push et Pull Request : lint, tests et couverture,
pipeline complet avec barrière de qualité, simulation de dérive, construction de l'image Docker, test de fumée
sur le conteneur (`/ready`, `/predict`, entrée invalide = 422, `/metrics`). Sur `main`, l'image est publiée
sur GHCR et le redéploiement est déclenché (secret `DEPLOY_HOOK_URL`, par exemple Render ou Azure Web App).

## Démonstration (vidéo de 3 minutes)

1. `dvc repro` : extraction, préparation, entraînement, enregistrement (journaux JSON).
2. MLflow : les 3 runs enfants, le run parent (métriques de test, jeux de données, commit) et le registre.
3. `pytest --cov`, puis l'onglet *Actions* de GitHub.
4. Swagger `/docs` : une prédiction, une explication `/explain`, une entrée invalide (422).
5. Grafana : trafic normal, puis trafic dérivé ; alertes dans Prometheus ; journaux dans Loki.
6. `reports/drift/nouveau_segment.html`, réentraînement automatique, rechargement, puis `rollback`.

## Données et licence

IBM Telco Customer Churn, publié par IBM dans le dépôt
[IBM/telco-customer-churn-on-icp4d](https://github.com/IBM/telco-customer-churn-on-icp4d) sous licence
Apache 2.0. Ce sont des données fictives (aucune donnée personnelle réelle). Elles ne sont pas versionnées dans
Git : le pipeline les télécharge et vérifie leur empreinte SHA-256.

## Limites connues

- Données fictives et sans dates : la dérive est simulée, pas observée.
- Le jeu de test est réutilisé à chaque réentraînement ; la barrière de promotion ne regarde que la ROC-AUC,
  pas le coût métier (voir `docs/decisions.md`, section 10).
- L'image de l'API pèse 1,9 Go à cause des dépendances GPU de XGBoost, inutiles pour le modèle servi.
- L'état du monitoring en ligne (fenêtre, retours) est en mémoire : il est perdu au redémarrage et suppose un
  seul processus.
- `MODEL_SOURCE=mlflow` exige que le serveur MLflow soit joignable au démarrage de l'API.
