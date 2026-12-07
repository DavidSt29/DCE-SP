# QR kód stopovačka – 2. Fáze: Nasazení na Kubernetes (Minikube)

Tento dokument slouží jako dokumentace ke **2. fázi semestrální práce z předmětu DCE**. Aplikace byla původně navržena pro běh v Docker Compose (viz původní [README.md](file:///C:/Users/David/Plocha/Skola/5rok/DCE/SP1-final/README.md)) a v této fázi byla plně převedena do cloud-native podoby pro orchestraci v **Kubernetes (Minikube)**.

---

## 1. Architektura a přechod z Docker Compose na Kubernetes

Aplikace je třívrstvá a v Kubernetes je organizována do dedikovaného jmenného prostoru (Namespace) `qr-app`.

### Srovnání architektur:

| Aspekt | 1. Fáze: Docker Compose | 2. Fáze: Kubernetes (Minikube) |
|---|---|---|
| **Izolace a rozsah** | Docker Compose Project | **Namespace** (`qr-app`) |
| **Správa kontejnerů** | Docker Compose `services` | **Deployments** + **Pods** (s replikami pro vysokou dostupnost) |
| **Přihlašovací údaje** | `.env` soubor | **Secret** (`postgres-credentials`) |
| **Konfigurace prostředí** | `docker-compose.yml` environment | **ConfigMap** (`app-config`) |
| **Perzistence databáze** | Docker named volume `qr_postgres_data` | **PersistentVolumeClaim** (`postgres-pvc`, 1Gi) |
| **Vnitřní síť a DNS** | Docker bridge networks (`db-network`, `frontend-network`) | **Services** typu `ClusterIP` (`db`, `backend`, `frontend`) |
| **Vstupní bod zvenčí** | Host port mapping `8080:80` | **Ingress** (NGINX Ingress Controller) s path routingem |
| **Závislost startu** | `depends_on: condition: service_healthy` | **`initContainers`** u backendu čekající na TCP port DB |
| **Kontrola stavu** | Docker healthcheck (`pg_isready`, `curl`) | **`livenessProbe`** a **`readinessProbe`** u všech komponent |
| **Škálovatelnost** | 1 kontejner na službu | Škálovatelný frontend (2 repliky) i backend (2 repliky) |

---

## 2. Přehled vytvořených manifestů a souborů

Všechny Kubernetes manifesty jsou uloženy v adresáři [`k8s/`](file:///C:/Users/David/Plocha/Skola/5rok/DCE/SP1-final/k8s):

```text
k8s/
├── 00-namespace.yaml       # Dedikovaný jmenný prostor 'qr-app'
├── 01-secrets.yaml         # Citlivé údaje k PostgreSQL (POSTGRES_USER, PASSWORD, DB)
├── 02-configmap.yaml       # Konfigurační proměnné (PORT, DEBUG, DB_HOST, DB_PORT)
├── 03-postgres-pvc.yaml    # PersistentVolumeClaim (1Gi) pro trvalé uložení databáze
├── 04-postgres.yaml        # Deployment (1 replika, health probes) + ClusterIP Service 'db' (5432)
├── 05-backend.yaml         # Deployment (2 repliky, initContainer, probes) + ClusterIP Service 'backend' (5000)
├── 06-frontend.yaml        # Deployment (2 repliky, probes) + ClusterIP Service 'frontend' (80)
└── 07-ingress.yaml         # Ingress směrující / na frontend a /api na backend (podpora qr.local i IP)
Makefile                    # Automatizace celého životního cyklu pro Minikube
README2.md                  # Tato dokumentace pro 2. fázi odevzdání
```

### Detailní specifikace komponent:

1. **Namespace ([00-namespace.yaml](file:///C:/Users/David/Plocha/Skola/5rok/DCE/SP1-final/k8s/00-namespace.yaml))**:
   - Vytváří prostor `qr-app`. Všechny manifesty jsou do něj explicitně vázány. Smazáním namespace se okamžitě uvolní všechny zdroje.

2. **Secret ([01-secrets.yaml](file:///C:/Users/David/Plocha/Skola/5rok/DCE/SP1-final/k8s/01-secrets.yaml))**:
   - Bezpečně ukládá přístupová hesla k databázi odděleně od zdrojového kódu.

3. **ConfigMap ([02-configmap.yaml](file:///C:/Users/David/Plocha/Skola/5rok/DCE/SP1-final/k8s/02-configmap.yaml))**:
   - Obsahuje necitlivé systémové proměnné (port 5000, vypnutý debug, parametry spojení).

4. **Úložiště DB ([03-postgres-pvc.yaml](file:///C:/Users/David/Plocha/Skola/5rok/DCE/SP1-final/k8s/03-postgres-pvc.yaml))**:
   - Alokuje 1Gi disk. Zajišťuje, že data QR kódů a obrázků v PostgreSQL zůstanou zachována i při restartu, škálování nebo selhání podu.

5. **Databáze PostgreSQL ([04-postgres.yaml](file:///C:/Users/David/Plocha/Skola/5rok/DCE/SP1-final/k8s/04-postgres.yaml))**:
   - Deployment se strategií `Recreate` (pro bezpečný zámek jednoho úložiště).
   - Aktivní sondy `pg_isready` pro liveness a readiness.
   - Vnitřní služba `db:5432`.

6. **Backend REST API ([05-backend.yaml](file:///C:/Users/David/Plocha/Skola/5rok/DCE/SP1-final/k8s/05-backend.yaml))**:
   - **`initContainer` (`wait-for-db`)**: Pomocí lehkého `busybox` kontejneru v cyklu čeká na dostupnost portu `db:5432`. Tím se eliminuje chybový stav `CrashLoopBackOff` při studeném startu clusteru, kdy backend nastartuje rychleji než databáze.
   - 2 repliky pro zátěžové rozložení požadavků.
   - Sondy navázané na `/api/health` testující funkčnost API i spojení do DB.

7. **Frontend Nginx / Vue 3 ([06-frontend.yaml](file:///C:/Users/David/Plocha/Skola/5rok/DCE/SP1-final/k8s/06-frontend.yaml))**:
   - 2 repliky servírující sestavenou SPA aplikaci.
   - Liveness a readiness sondy kontrolující dostupnost webserveru na portu 80.

8. **Ingress ([07-ingress.yaml](file:///C:/Users/David/Plocha/Skola/5rok/DCE/SP1-final/k8s/07-ingress.yaml))**:
   - Využívá NGINX Ingress Controller.
   - Path-based routing:
     - Požadavky na `/` směřují do služby `frontend`.
     - Požadavky na `/api` směřují přímo do služby `backend`.
   - Podporuje jak virtuální doménu `qr.local`, tak přímý přístup přes IP adresu clusteru / `minikube tunnel`.

---

## 3. Požadavky na prostředí

Před spuštěním je nutné mít nainstalováno:
- **Minikube** (doporučena verze v1.30+)
- **kubectl**
- **Docker** (Docker Desktop pro Windows / Linux)
- Nástroj **Make** (volitelné – příkazy lze spouštět přímo z terminálu nebo přes `make`)

---

## 4. Postup spuštění krok za krokem

### Krok 1: Spuštění Minikube a aktivace Ingressu

Spusťte Minikube cluster a zapněte addon pro Ingress:

```bash
minikube start
minikube addons enable ingress
minikube addons enable metrics-server
```
*(Nebo pomocí zkráceného příkazu `make minikube-setup`)*

---

### Krok 2: Příprava Docker images

V nasazení jsou použity oficiální předpřipravené images z Docker Hubu:
- `davidstraka29/qr-backend:latest`
- `davidstraka29/qr-frontend:latest`
- `postgres:16-alpine`

Pokud chcete použít lokálně sestavené images ze zdrojových kódů (např. po úpravě kódu), sestavte je a nahrajte přímo do Minikube clusteru:

```bash
# 1. Sestavení
docker build -t davidstraka29/qr-backend:latest ./src/backend
docker build -t davidstraka29/qr-frontend:latest ./src/frontend

# 2. Nahrání do Minikube (není nutné pushovat na Docker Hub)
minikube image load davidstraka29/qr-backend:latest
minikube image load davidstraka29/qr-frontend:latest
```
*(Nebo pomocí `make build-and-load`)*

---

### Krok 3: Nasazení manifestů do Kubernetes

Aplikujte manifesty v definovaném pořadí:

```bash
kubectl apply -f k8s/00-namespace.yaml
kubectl apply -f k8s/01-secrets.yaml
kubectl apply -f k8s/02-configmap.yaml
kubectl apply -f k8s/03-postgres-pvc.yaml
kubectl apply -f k8s/04-postgres.yaml
kubectl apply -f k8s/05-backend.yaml
kubectl apply -f k8s/06-frontend.yaml
kubectl apply -f k8s/07-ingress.yaml
```
*(Nebo jednoduše `make deploy`)*

---

### Krok 4: Kontrola stavu nasazení

Počkejte, až všechny pody přejdou do stavu `Running` (1/1 nebo 2/2 ready):

```bash
kubectl get all,pvc,ingress -n qr-app
```
*(Nebo `make status`)*

Ověření readiness backendu a inicializace databáze:
```bash
kubectl logs -n qr-app -l app=backend -c wait-for-db
```

---

### Krok 5: Zpřístupnění aplikace a síťování (Specifika Windows)

Na operačním systému Windows (při použití Docker driveru pro Minikube) je síť Minikube izolována uvnitř virtuální sítě. 

#### 1. Spuštění Minikube Tunnel
V samostatném okně terminálu (např. PowerShell se správcovskými právy) spusťte a nechte běžet:
```bash
minikube tunnel
```
*(Nebo `make tunnel`)*

#### 2. Nastavení lokální domény `qr.local` (Doporučeno)
Přidejte záznam do souboru `hosts`:
- **Cesta ve Windows:** `C:\Windows\System32\drivers\etc\hosts`
- **Cesta v Linux/macOS:** `/etc/hosts`

Přidejte řádek:
```text
127.0.0.1 qr.local
```
*(Při běhu `minikube tunnel` směruje `127.0.0.1` na Ingress controller. Pokud nepoužíváte tunnel na Linuxu, zadejte výstup příkazu `minikube ip`)*.

---

### Krok 6: Přístup k běžící aplikaci

Po dokončení předchozích kroků je aplikace dostupná:

- **Webové uživatelské rozhraní:** [http://qr.local](http://qr.local) (nebo [http://127.0.0.1](http://127.0.0.1))
- **Health Check API:** [http://qr.local/api/health](http://qr.local/api/health)
  - Vrací: `{"database": "connected", "status": "healthy"}`
- **Seznam QR kódů:** [http://qr.local/api/qrcodes](http://qr.local/api/qrcodes)

---

## 5. Automatizace pomocí `Makefile`

V kořenovém adresáři je k dispozici přehledný [`Makefile`](file:///C:/Users/David/Plocha/Skola/5rok/DCE/SP1-final/Makefile). Pro zobrazení nápovědy stačí spustit:

```bash
make help
```

### Seznam cílů (targets):

| Příkaz | Význam |
|---|---|
| `make minikube-start` | Spustí Minikube cluster |
| `make minikube-addons`| Zapne Ingress a Metrics Server |
| `make minikube-setup` | Kompletní inicializace Minikube (start + addony) |
| `make build` | Lokálně sestaví Docker images frontendu i backendu |
| `make load-images` | Nahraje lokální images přímo do Minikube |
| `make build-and-load` | Sestaví a rovnou nahraje images do clusteru |
| `make deploy` | Aplikuje všechny K8s manifesty do namespace `qr-app` |
| `make delete` | Bezpečně odstraní všechny nasazené prostředky aplikace |
| `make clean` | Alias pro `make delete` |
| `make status` | Zobrazí stav podů, replik, služeb, PVC a Ingressu |
| `make restart` | Provede postupný restart (rollout restart) backendu i frontendu |
| `make logs-backend` | Streamuje logy backendových podů |
| `make logs-frontend` | Streamuje logy frontendových podů |
| `make logs-db` | Zobrazí logy PostgreSQL databáze |
| `make tunnel` | Spustí `minikube tunnel` pro zpřístupnění Ingressu |
| `make ip` | Vypíše IP adresu Minikube uzlu |
| `make url` | Vypíše přístupové adresy k aplikaci |

---

## 6. Řešení problémů (Troubleshooting)

### A. Backend se nemůže připojit k databázi
- Zkontrolujte logy `wait-for-db` kontejneru:
  ```bash
  kubectl logs -n qr-app -l app=backend -c wait-for-db
  ```
- Ověřte, že pod `postgres` je ve stavu `Running` a má přidělené PVC:
  ```bash
  kubectl describe pod -n qr-app -l app=postgres
  ```

### B. Ingress vrací 404 nebo spojení selhává
- Ujistěte se, že máte povolen addon Ingressu:
  ```bash
  minikube addons list | grep ingress
  ```
- Na Windows ověřte, že v samostatném terminálu běží `minikube tunnel`.
- Ověřte, že Ingress zachytil služby backendu i frontendu:
  ```bash
  kubectl describe ingress qr-ingress -n qr-app
  ```
  V sekci `Rules` a `Endpoints` by měly být vidět IP adresy podů.

### C. Změny v kódu se neprojevují v Minikube
- Pokud změníte kód aplikace, spusťte:
  ```bash
  make build-and-load
  make restart
  ```
  To sestaví nový image, nahraje ho do Minikube a vyvolá řízený restart podů.
