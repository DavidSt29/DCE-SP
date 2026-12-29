# QR kód stopovačka – 3. fáze: AWS S3 (Boto3) + Kubernetes Secret

Dokumentace ke **3. fázi semestrální práce z předmětu DCE** – modifikace Kubernetes nasazení tak, aby backend ukládal a stahoval PNG obrázky QR kódů z **AWS S3** pomocí knihovny **Boto3**, s přístupovými údaji uloženými v **Kubernetes Secret**.

---

## 1. Změny v architektuře oproti 2. fázi

| Komponenta | Řešení ve 3. fázi | Poznámka |
|---|---|---|
| **Úložiště obrázků** | **AWS S3** (`boto3`) | PNG obrázky QR kódů uloženy pod `qrcodes/<uuid>.png` |
| **PostgreSQL** | Tabulka `qr_codes` (`s3_key`) | Ukládá pouze metadata a klíč objektu v S3 (místo `BYTEA`) |
| **Backend API** | `POST /api/qrcodes`, `GET /api/qrcodes/<id>/image`, `DELETE /api/qrcodes/<id>` | Nahrání, stažení i mazání obrázků v S3, healthcheck `/api/health` |
| **Konfigurace** | `Secret` (`aws-s3-credentials`), `ConfigMap` (`app-config`) | `AWS_ACCESS_KEY_ID` + `AWS_SECRET_ACCESS_KEY` v Secretu, bucket a region v ConfigMap |

---

## 2. Přehled upravených a nových souborů

```text
src/backend/
├── s3_service.py           # Nový modul – Boto3 klient (upload, download, delete, healthcheck)
├── app.py                  # Napojení API (včetně stažení obrázku z S3) na s3_service
├── models.py               # Nahrazení image_data sloupcem s3_key
├── db.py                   # Automatická migrace existující tabulky qr_codes
├── config.py               # Načítání AWS_* a S3_BUCKET_NAME z prostředí
└── requirements.txt        # Přidána knihovna boto3
k8s/
├── 01-secrets.yaml         # Přidán Secret 'aws-s3-credentials' (Access Key + Secret Key)
├── 02-configmap.yaml       # Přidány proměnné AWS_REGION a S3_BUCKET_NAME
└── 05-backend.yaml         # Injektování AWS Secretu a ConfigMapy do backend podu
src/frontend/src/App.vue    # Úprava popisků úložiště na AWS S3 a zobrazení s3_key
README_SP3.md               # Tato dokumentace
```

---

## 3. Požadavky

- Všechny požadavky z 2. fáze (**Minikube**, **kubectl**, **Docker**, volitelně **Make**)
- **AWS IAM přístupové klíče** (`AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`) s oprávněním pro práci se S3

---

## 4. Postup konfigurace a spuštění

### Krok 1: Nastavení AWS S3 konfigurace a Secretu

> **Poznámka:** Z bezpečnostních důvodů nejsou reálné AWS přístupové údaje (`AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`) součástí repozitáře ani Docker images – před spuštěním je nutné doplnit vlastní klíče.

V `k8s/02-configmap.yaml` je nastaven bucket name a region (`S3_BUCKET_NAME`, `AWS_REGION`).

Přístupové klíče doplňte v `k8s/01-secrets.yaml` do objektu `aws-s3-credentials`, nebo Secret vytvořte přímo v clusteru:

```bash
kubectl create secret generic aws-s3-credentials \
  -n qr-app \
  --from-literal=AWS_ACCESS_KEY_ID="VASE_ACCESS_KEY_ID" \
  --from-literal=AWS_SECRET_ACCESS_KEY="VASE_SECRET_ACCESS_KEY" \
  --dry-run=client -o yaml | kubectl apply -f -
```

### Krok 2: Sestavení a nahrání Docker images *(volitelné)*

Docker images neobsahují žádné AWS klíče – ty se injektují až za běhu z Kubernetes Secretu.

```bash
docker build -t davidstraka29/qr-backend:latest ./src/backend
docker build -t davidstraka29/qr-frontend:latest ./src/frontend

minikube image load davidstraka29/qr-backend:latest
minikube image load davidstraka29/qr-frontend:latest
```
*(S Make: `make build-and-load`)*

### Krok 3: Nasazení a restart podů

```bash
kubectl apply -k k8s/
kubectl rollout restart deployment/backend -n qr-app
```
*(S Make: `make deploy` a `make restart`)*

### Krok 4: Zpřístupnění a ověření

Spusťte tunel (na Windows jako správce):

```bash
minikube tunnel
```
*(S Make: `make tunnel`)*

- **Webové rozhraní:** `http://qr.local` (případně `http://127.0.0.1`)
- **Health Check API:** `http://qr.local/api/health` (`{"database": "connected", "s3": "connected", "status": "healthy"}`)
- **Stažení obrázku QR kódu z AWS S3:** `http://qr.local/api/qrcodes/<id>/image` (nebo `?download=1` pro stažení PNG souboru)

---

## 5. Přehled API operací se S3

| Endpoint | Metoda | Popis |
|---|---|---|
| `/api/qrcodes` | `POST` | Vygeneruje PNG QR kód, nahraje ho do AWS S3 (`put_object`) a uloží metadata + `s3_key` do DB |
| `/api/qrcodes/<id>/image` | `GET` | Stáhne PNG obrázek z AWS S3 (`get_object`) a vrátí ho klientovi (`?download=1` pro stažení souboru) |
| `/api/qrcodes/<id>` | `DELETE` | Smaže záznam z PostgreSQL i příslušný obrázek z AWS S3 (`delete_object`) |
| `/api/health` | `GET` | Ověří dostupnost PostgreSQL i přístup do S3 bucketu (`head_bucket`) |
