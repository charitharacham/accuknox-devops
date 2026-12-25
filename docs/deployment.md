# Deployment Guide

## Prerequisites

- Docker Desktop (or Docker Engine 24+)
- `kubectl` (v1.30+)
- `minikube` (v1.33+)
- OpenSSL (for local TLS certificates)
- Bash / WSL2 Ubuntu (for running Linux automation scripts on Windows)
- Optional: Docker Hub account and public domain (for CI/CD push and Let's Encrypt TLS)

---

## 1. Local Docker Build & Run

```bash
# Build versioned and latest tags
docker build -t wisecow:1.0.0 -t wisecow:latest .

# Run with hardened flags (matching Kubernetes securityContext)
docker run --rm --name wisecow-test -d \
  --read-only \
  --tmpfs /app:rw,uid=10001,gid=10001,mode=0750 \
  --cap-drop ALL \
  --security-opt no-new-privileges:true \
  -p 4499:4499 \
  wisecow:1.0.0

# Test HTTP response
curl -i http://127.0.0.1:4499

# Stop cleanly (~1.3s thanks to tini)
docker stop wisecow-test
```

---

## 2. Kubernetes Deployment (Minikube)

```bash
# Start Minikube
minikube start --driver=docker

# Load the local image into Minikube
minikube image load wisecow:1.0.0

# Apply manifests
kubectl apply -f k8s/namespace.yaml
kubectl apply -f k8s/deployment.yaml
kubectl apply -f k8s/service.yaml

# Wait for rollout and inspect resources
kubectl -n wisecow rollout status deployment/wisecow --timeout=120s
kubectl -n wisecow get all -o wide
```

### Quick Service Check (without Ingress)

```bash
kubectl -n wisecow port-forward svc/wisecow-svc 18080:80
# In another terminal:
curl -i http://127.0.0.1:18080
```

---

## 3. TLS & NGINX Ingress Configuration

### Option A: Local Self-Signed Certificate (Minikube)

```bash
# 1. Enable NGINX Ingress Controller addon
minikube addons enable ingress

# 2. Generate self-signed RSA-2048 certificate with SAN (gitignored under certs/)
mkdir -p certs
openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
  -keyout certs/wisecow.key \
  -out certs/wisecow.crt \
  -subj "/CN=wisecow.local/O=AccuKnox-DevOps-Assessment" \
  -addext "subjectAltName=DNS:wisecow.local,DNS:localhost,IP:127.0.0.1"

# 3. Create Kubernetes TLS Secret
kubectl -n wisecow create secret tls wisecow-tls \
  --cert=certs/wisecow.crt \
  --key=certs/wisecow.key \
  --dry-run=client -o yaml | kubectl apply -f -

# 4. Apply Ingress manifest
kubectl apply -f k8s/ingress.yaml

# 5. Test HTTPS (using --resolve or /etc/hosts entry for wisecow.local)
# Start tunnel in a separate terminal: minikube tunnel
curl -k --resolve wisecow.local:443:127.0.0.1 https://wisecow.local
```

> **How TLS works here (TLS Termination at Ingress):**
> 1. Client connects to NGINX Ingress on TCP `443` with SNI `wisecow.local`.
> 2. NGINX presents the certificate stored in Kubernetes Secret `wisecow-tls` (`tls.crt`/`tls.key`).
> 3. Client and NGINX complete the TLS handshake (key exchange, cipher negotiation, identity check).
> 4. Encrypted traffic is decrypted at the Ingress controller and forwarded over cluster-internal HTTP (`wisecow-svc:80` → pod `:4499`).

### Option B: Publicly Trusted TLS with cert-manager + Let's Encrypt

When you have a real domain (e.g., `wisecow.example.com`) whose DNS `A` record points to your Ingress Controller's external IP:

1. Install cert-manager:
   ```bash
   kubectl apply -f https://github.com/cert-manager/cert-manager/releases/latest/download/cert-manager.yaml
   kubectl -n cert-manager rollout status deployment/cert-manager-webhook
   ```
2. Edit `k8s/cert-manager-issuer.yaml` and replace `your-email@example.com` with your email.
3. Apply the issuers (test with `letsencrypt-staging` first to avoid rate limits!):
   ```bash
   kubectl apply -f k8s/cert-manager-issuer.yaml
   ```
4. Update `k8s/ingress.yaml`:
   - Uncomment `cert-manager.io/cluster-issuer: "letsencrypt-prod"` (or `letsencrypt-staging` first).
   - Replace `wisecow.local` with your real domain in both `spec.tls.hosts` and `spec.rules.host`.
5. Apply `kubectl apply -f k8s/ingress.yaml` and monitor:
   ```bash
   kubectl -n wisecow describe certificate wisecow-tls
   ```

---

## 4. GitHub Actions CI/CD Secrets Setup

Go to **GitHub Repo → Settings → Secrets and variables → Actions → New repository secret**:

| Secret Name | Required For | Value |
|---|---|---|
| `DOCKERHUB_USERNAME` | Pushing Docker image | Your Docker Hub username |
| `DOCKERHUB_TOKEN` | Authenticating to Docker Hub | Docker Hub **Access Token** (Read/Write), NOT your password |
| `KUBECONFIG_B64` | Remote CD deployment (optional) | Base64-encoded kubeconfig of a **reachable** cluster (`base64 -w0 ~/.kube/config`) |

> **Note:** If `KUBECONFIG_B64` is not set (e.g., when running Minikube locally on a laptop), the `validate` and `build-and-push` jobs still run fully and `deploy` skips cleanly with a notice.

### Manual Update / Rollback Commands

```bash
# Deploy a specific SHA tag
kubectl -n wisecow set image deployment/wisecow wisecow=<DOCKERHUB_USERNAME>/wisecow:<SHA>
kubectl -n wisecow rollout status deployment/wisecow

# View history and rollback if needed
kubectl -n wisecow rollout history deployment/wisecow
kubectl -n wisecow rollout undo deployment/wisecow
```

---

## 5. Linux Automation Scripts

```bash
chmod +x scripts/system_health.sh scripts/app_health_check.sh

# System health check (default 80% thresholds)
./scripts/system_health.sh

# Custom thresholds and log path
./scripts/system_health.sh -c 75 -m 80 -d 85 -n 5 -l ./logs/system_health.log

# Application health check (single check)
./scripts/app_health_check.sh http://127.0.0.1:4499

# Repeated HTTPS health check with self-signed cert
./scripts/app_health_check.sh -u https://wisecow.local -k -t 5 -n 5 -i 3 -l ./logs/app_health.log

# Schedule via cron (every 5 minutes)
# */5 * * * * /path/to/repo/scripts/system_health.sh -l /var/log/system_health.log
```
