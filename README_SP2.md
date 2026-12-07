# QR kód stopovačka – 2. fáze: Kubernetes (Minikube)

Dokumentace ke **2. fázi semestrální práce z předmětu DCE** – nasazení třívrstvé aplikace (Vue 3 / Nginx + Flask API + PostgreSQL) do **Kubernetes (Minikube)**.

---

## 1. Architektura v Kubernetes (`qr-app`)

| Komponenta | Kubernetes zdroje | Poznámka |
|---|---|---|
| **Namespace** | `qr-app` | Izolace všech prostředků aplikace |
| **Konfigurace** | `Secret` (`postgres-credentials`), `ConfigMap` (`app-config`) | Oddělení citlivých údajů a konfigurace |
| **Databáze** | `Deployment` (`postgres`), `PVC` (`postgres-pvc`, 1Gi), `Service` (`db:5432`) | Perzistentní úložiště, strategie `Recreate`, sondy `pg_isready` |
| **Backend** | `Deployment` (`backend`, 2 repliky), `Service` (`backend:5000`) | `initContainer` (`wait-for-db`) čeká na DB, sondy `/api/health` |
| **Frontend** | `Deployment` (`frontend`, 2 repliky), `Service` (`frontend:80`) | Servíruje SPA přes Nginx |
| **Ingress** | `Ingress` (`qr-ingress`) | Směruje `/` na `frontend` a `/api` na `backend` (`qr.local` / IP) |

---

## 2. Struktura souborů

```text
k8s/
├── kustomization.yaml      # Kustomize konfigurace pro nasazení jedním příkazem
├── 00-namespace.yaml       # Jmenný prostor 'qr-app'
├── 01-secrets.yaml         # Přihlašovací údaje k PostgreSQL
├── 02-configmap.yaml       # Konfigurační proměnné prostředí
├── 03-postgres-pvc.yaml    # PersistentVolumeClaim (1Gi) pro databázi
├── 04-postgres.yaml        # Deployment a ClusterIP Service 'db'
├── 05-backend.yaml         # Deployment (2 repliky, initContainer) a Service 'backend'
├── 06-frontend.yaml        # Deployment (2 repliky) a Service 'frontend'
└── 07-ingress.yaml         # NGINX Ingress pro '/' a '/api'
Makefile                    # Volitelná automatizace příkazů
README_SP2.md               # Tato dokumentace
```

---

## 3. Požadavky

- **Minikube**
- **kubectl**
- **Docker** (např. Docker Desktop)
- **Make** *(volitelné – celý postup lze spustit přímo přes `kubectl` a `minikube`)*

---

## 4. Postup spuštění v terminálu

### Krok 1: Spuštění Minikube a aktivace Ingressu

```bash
minikube start
minikube addons enable ingress
minikube addons enable metrics-server
```
*(S Make: `make minikube-setup`)*

### Krok 2: Příprava Docker images *(volitelné)*

Manifesty používají předpřipravené images z Docker Hubu (`davidstraka29/qr-backend:latest`, `davidstraka29/qr-frontend:latest`, `postgres:16-alpine`). Pokud chcete použít lokálně upravený kód:

```bash
docker build -t davidstraka29/qr-backend:latest ./src/backend
docker build -t davidstraka29/qr-frontend:latest ./src/frontend

minikube image load davidstraka29/qr-backend:latest
minikube image load davidstraka29/qr-frontend:latest
```
*(S Make: `make build-and-load`)*

### Krok 3: Nasazení do Kubernetes (Kustomize)

```bash
kubectl apply -k k8s/
```
*(S Make: `make deploy`)*

### Krok 4: Kontrola stavu podů

Počkejte, až všechny pody přejdou do stavu `Running` (`1/1` nebo `2/2` Ready):

```bash
kubectl get all,pvc,ingress -n qr-app
```
*(S Make: `make status`)*

### Krok 5: Zpřístupnění aplikace

Na **Windows** (s Docker driverem) spusťte v samostatném terminálu (PowerShell jako správce) a nechte běžet:

```bash
minikube tunnel
```
*(S Make: `make tunnel`)*

Přidejte záznam do souboru `hosts` (`C:\Windows\System32\drivers\etc\hosts` na Windows, `/etc/hosts` na Linux/macOS):

```text
127.0.0.1 qr.local
```
*(Na Linuxu bez `minikube tunnel` použijte místo `127.0.0.1` výstup příkazu `minikube ip`.)*

### Krok 6: Přístup k aplikaci

- **Webové rozhraní:** `http://qr.local` (případně `http://127.0.0.1`)
- **Health Check API:** `http://qr.local/api/health` (`{"database": "connected", "status": "healthy"}`)
- **Seznam QR kódů:** `http://qr.local/api/qrcodes`

### Ukončení a smazání nasazení

```bash
kubectl delete -k k8s/
```
*(S Make: `make delete`)*

---

## 5. Přehled příkazů `Makefile`

| Příkaz | Význam |
|---|---|
| `make minikube-setup` | Spustí Minikube a zapne addony (`ingress`, `metrics-server`) |
| `make build-and-load` | Sestaví lokální images a nahraje je do Minikube |
| `make deploy` | Nasadí manifesty pomocí `kubectl apply -k k8s/` |
| `make delete` | Odstraní všechny prostředky pomocí `kubectl delete -k k8s/` |
| `make status` | Zobrazí stav podů, služeb, PVC a Ingressu |
| `make restart` | Provede rollout restart backendu i frontendu |
| `make tunnel` | Spustí `minikube tunnel` |
| `make url` | Vypíše přístupové adresy k aplikaci |
