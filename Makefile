# ==============================================================================
# Makefile - Automatizace životního cyklu aplikace na Minikube
# ==============================================================================

SHELL := /bin/bash
NAMESPACE := qr-app
BACKEND_IMAGE := davidstraka29/qr-backend:latest
FRONTEND_IMAGE := davidstraka29/qr-frontend:latest

.PHONY: help minikube-start minikube-addons minikube-status build load-images deploy delete clean status logs-backend logs-frontend logs-db restart tunnel ip url

help: ## Zobrazí nápovědu pro všechny dostupné příkazy
	@echo "Dostupné příkazy pro správu QR aplikace na Minikube:"
	@echo ""
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | sort | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-20s\033[0m %s\n", $$1, $$2}'

# ------------------------------------------------------------------------------
# Správa Minikube clusteru
# ------------------------------------------------------------------------------

minikube-start: ## Spustí lokální Minikube cluster
	minikube start

minikube-addons: ## Aktivuje ingress a metrics-server addony v Minikube
	minikube addons enable ingress
	minikube addons enable metrics-server

minikube-setup: minikube-start minikube-addons ## Kompletní příprava Minikube (start + addony)
	@echo "Minikube je připraven s Ingress kontrolérem."

minikube-status: ## Zobrazí stav Minikube clusteru
	minikube status

# ------------------------------------------------------------------------------
# Lokální sestavení a distribuce Docker images
# ------------------------------------------------------------------------------

build: ## Sestaví lokální Docker images pro backend i frontend
	docker build -t $(BACKEND_IMAGE) ./src/backend
	docker build -t $(FRONTEND_IMAGE) ./src/frontend

load-images: ## Nahraje lokální Docker images přímo do Minikube clusteru
	minikube image load $(BACKEND_IMAGE)
	minikube image load $(FRONTEND_IMAGE)
	@echo "Images byly úspěšně nahrány do Minikube."

build-and-load: build load-images ## Sestaví a rovnou nahraje images do Minikube

# ------------------------------------------------------------------------------
# Nasazení a správa Kubernetes prostředků
# ------------------------------------------------------------------------------

deploy: ## Aplikuje všechny Kubernetes manifesty ve složce k8s/
	kubectl apply -f k8s/00-namespace.yaml
	kubectl apply -f k8s/01-secrets.yaml
	kubectl apply -f k8s/02-configmap.yaml
	kubectl apply -f k8s/03-postgres-pvc.yaml
	kubectl apply -f k8s/04-postgres.yaml
	kubectl apply -f k8s/05-backend.yaml
	kubectl apply -f k8s/06-frontend.yaml
	kubectl apply -f k8s/07-ingress.yaml
	@echo "Aplikace byla úspěšně nasazena do namespace $(NAMESPACE)."

delete: ## Smaže všechny nasazené prostředky aplikace
	kubectl delete -f k8s/07-ingress.yaml --ignore-not-found
	kubectl delete -f k8s/06-frontend.yaml --ignore-not-found
	kubectl delete -f k8s/05-backend.yaml --ignore-not-found
	kubectl delete -f k8s/04-postgres.yaml --ignore-not-found
	kubectl delete -f k8s/03-postgres-pvc.yaml --ignore-not-found
	kubectl delete -f k8s/02-configmap.yaml --ignore-not-found
	kubectl delete -f k8s/01-secrets.yaml --ignore-not-found
	kubectl delete -f k8s/00-namespace.yaml --ignore-not-found

clean: delete ## Alias pro delete (vyčistí namespace qr-app)

restart: ## Provede postupný restart (rollout restart) backendu i frontendu
	kubectl rollout restart deployment/backend -n $(NAMESPACE)
	kubectl rollout restart deployment/frontend -n $(NAMESPACE)

# ------------------------------------------------------------------------------
# Monitoring, logy a inspekce
# ------------------------------------------------------------------------------

status: ## Zobrazí stav všech podů, služeb, PVC a Ingressu
	@echo "=== Pody, Služby a Deploymenty ($(NAMESPACE)) ==="
	kubectl get all -n $(NAMESPACE)
	@echo ""
	@echo "=== PersistentVolumeClaims ($(NAMESPACE)) ==="
	kubectl get pvc -n $(NAMESPACE)
	@echo ""
	@echo "=== Ingress ($(NAMESPACE)) ==="
	kubectl get ingress -n $(NAMESPACE)

logs-backend: ## Zobrazí a streamuje logy backendových podů
	kubectl logs -n $(NAMESPACE) -l app=backend -f --max-log-requests=10

logs-frontend: ## Zobrazí a streamuje logy frontendových podů
	kubectl logs -n $(NAMESPACE) -l app=frontend -f --max-log-requests=10

logs-db: ## Zobrazí logy PostgreSQL databáze
	kubectl logs -n $(NAMESPACE) -l app=postgres -f

# ------------------------------------------------------------------------------
# Síťování a přístup na Windows / Minikube
# ------------------------------------------------------------------------------

ip: ## Zobrazí IP adresu Minikube uzlu
	@minikube ip

tunnel: ## Spustí Minikube tunnel (nutné na Windows v samostatném okně pro Ingress/LB)
	@echo "Spouštím minikube tunnel. Nechte toto okno otevřené..."
	minikube tunnel

url: ## Zobrazí URL pro přístup k aplikaci
	@echo "Přístup k aplikaci:"
	@echo "1. Pokud máte záznam v hosts (qr.local): http://qr.local"
	@echo "2. Přes Minikube IP: http://$(shell minikube ip 2>/dev/null || echo '<minikube-ip>')"
