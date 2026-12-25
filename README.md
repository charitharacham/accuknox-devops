# AccuKnox DevOps Engineer Trainee Practical Assessment

End-to-end solution for **both** problem statements of the AccuKnox DevOps Engineer Trainee practical assessment:

1. **Problem Statement 1**: Containerize the [Wisecow](https://github.com/nyrahul/wisecow) application, deploy it on Kubernetes with hardened security controls, configure NGINX Ingress + HTTPS/TLS, and automate build/test/scan/deploy with GitHub Actions.
2. **Problem Statement 2**: Implement two production-quality Linux automation scripts in Bash — **System Health Monitoring** and **Application Health Checker** — with configurable thresholds, timeouts, structured logging, error handling, and meaningful exit codes.

---

## 1. Project Overview

This repository preserves the original upstream `wisecow.sh` **completely unmodified** and wraps it with industry-standard containerization, Kubernetes manifests, CI/CD automation, TLS termination, monitoring scripts, and documentation.

### Key Highlights
- **Non-root, read-only container** (`UID/GID 10001`, `--read-only`, `cap-drop ALL`, `tini` PID 1 init).
- **Restricted Pod Security Standard** enforced at the Kubernetes namespace level.
- **Zero-downtime rolling updates** across 2 replicas with `startupProbe`, `readinessProbe`, and `livenessProbe`.
- **TLS termination at NGINX Ingress** (self-signed X.509 cert with SAN for local testing; cert-manager + Let's Encrypt manifests included for production domains).
- **3-stage GitHub Actions CI/CD** (`validate` → `build-and-push` with smoke test & Trivy scan → `deploy` with immutable SHA tagging).
- **Verified Bash automation scripts** (`10/10` automated checks passing in WSL2 Ubuntu).

---

## 2. Problem Statement Objectives

### Problem Statement 1 — Wisecow Containerization & Kubernetes Deployment
- [x] Source code inspection (`wisecow.sh`, `README.md`, `LICENSE`)
- [x] Hardened `Dockerfile` and allowlist `.dockerignore`
- [x] Kubernetes manifests (`Namespace`, `Deployment`, `Service`, `Ingress`, optional `ClusterIssuer`)
- [x] HTTPS/TLS configuration with Kubernetes `kubernetes.io/tls` Secret & NGINX Ingress
- [x] GitHub Actions CI/CD workflow (`.github/workflows/ci-cd.yaml`)
- [x] Testing evidence & troubleshooting documentation

### Problem Statement 2 — Linux Automation Scripts
- [x] **Objective 1**: `scripts/system_health.sh` (CPU, memory, disk, top processes, 80% default thresholds, console + file logging)
- [x] **Objective 4**: `scripts/app_health_check.sh` (HTTP/HTTPS checks, status codes, timeouts, DNS/TLS/connection errors, repeated checks, structured logging, exit codes)

---

## 3. Architecture Diagram

```mermaid
flowchart LR
    Client["Client / Browser / curl"] -->|HTTPS :443 wisecow.local| Ingress["NGINX Ingress Controller\nTLS Termination + SSL Redirect\nUpstream Retries (3x)"]
    Ingress -->|HTTP :80| Service["Kubernetes Service\nwisecow-svc (ClusterIP)"]
    Service -->|TCP :4499| Pod1["Wisecow Pod 1\nUID 10001 | Read-Only RootFS\nemptyDir /app"]
    Service -->|TCP :4499| Pod2["Wisecow Pod 2\nUID 10001 | Read-Only RootFS\nemptyDir /app"]
    Secret["Kubernetes Secret\nwisecow-tls (tls.crt / tls.key)"] -.->|TLS Cert| Ingress
```

### CI/CD Flow

```mermaid
flowchart LR
    Push["Push / PR to main"] --> Validate["Job 1: validate\nbash -n | ShellCheck\nHadolint | YAML check"]
    Validate --> Build["Job 2: build-and-push\nDocker Buildx + Cache\nSmoke Test | Trivy Scan"]
    Build -->|push main only| Registry["Docker Hub\n:SHA & :latest"]
    Registry --> Deploy["Job 3: deploy\nkubectl apply + set image\nrollout status"]
    Deploy --> Cluster["Kubernetes Cluster\n(namespace: wisecow)"]
```

See [docs/architecture.md](docs/architecture.md) for detailed design rationale.

---

## 4. Technologies Used

| Category | Tool / Technology |
|---|---|
| Application | Bash (`wisecow.sh`), `fortune-mod`, `fortunes-min`, `cowsay`, `netcat-openbsd` |
| Containerization | Docker `28.5.2`, `debian:bookworm-slim`, `tini`, `.dockerignore` |
| Orchestration | Kubernetes `v1.34`, Minikube `v1.37.0`, Pod Security Admission (`restricted`) |
| Networking & TLS | NGINX Ingress Controller, OpenSSL (local X.509 SAN cert), cert-manager / Let's Encrypt |
| CI/CD & Security | GitHub Actions, Docker Buildx, ShellCheck, Hadolint, Trivy |
| Automation | Bash (`set -uo pipefail`), `/proc/stat`, `/proc/meminfo`, `df`, `ps`, `curl`, `awk` |

---

## 5. Prerequisites

- Docker Desktop / Docker Engine
- `kubectl` v1.30+
- `minikube` v1.33+
- `openssl`
- Linux or WSL2 Ubuntu (for Bash scripts)
- GitHub repository + Docker Hub account (for CI/CD)

---

## 6. Docker Build & Execution

```bash
# Build image with versioned and latest tags
docker build -t wisecow:1.0.0 -t wisecow:latest .

# Run with hardened runtime flags (non-root, read-only rootfs, dropped caps)
docker run --rm --name wisecow-test -d \
  --read-only \
  --tmpfs /app:rw,uid=10001,gid=10001,mode=0750 \
  --cap-drop ALL \
  --security-opt no-new-privileges:true \
  -p 4499:4499 \
  wisecow:1.0.0

# Test HTTP response
curl -i http://127.0.0.1:4499

# Stop cleanly (~1.3s via tini)
docker stop wisecow-test
```

### Real Bugs Caught During Containerization
1. **Windows CRLF line endings**: Fixed via `.gitattributes` (`*.sh text eol=lf`).
2. **Undeclared `netcat-openbsd` dependency**: `nc -lN` requires OpenBSD netcat (not BusyBox `nc`).
3. **`/usr/games` missing from `PATH`**: Added `ENV PATH="/usr/games:${PATH}"`.
4. **Missing `fortunes-min` package**: `--no-install-recommends` skipped `fortunes-min`, causing `fortune` to print `No fortunes found` and `cowsay` to block on stdin. Fixed by explicitly installing `fortunes-min`.

---

## 7. Kubernetes Deployment

```bash
minikube start --driver=docker
minikube image load wisecow:1.0.0

kubectl apply -f k8s/namespace.yaml
kubectl apply -f k8s/deployment.yaml
kubectl apply -f k8s/service.yaml

kubectl -n wisecow rollout status deployment/wisecow --timeout=120s
kubectl -n wisecow get all -o wide
kubectl -n wisecow get endpointslices -l kubernetes.io/service-name=wisecow-svc

# Test via port-forward (using 18080 to avoid reserved port 8080 on Windows)
kubectl -n wisecow port-forward svc/wisecow-svc 18080:80
curl -i http://127.0.0.1:18080
```

Full step-by-step instructions: [docs/deployment.md](docs/deployment.md).

---

## 8. CI/CD Workflow Explanation

Defined in [.github/workflows/ci-cd.yaml](.github/workflows/ci-cd.yaml):
- **Trigger**: `push` and `pull_request` on `main`, plus manual `workflow_dispatch`.
- **`validate`**: Checks Bash syntax (`bash -n`), runs ShellCheck, lints `Dockerfile` with Hadolint, validates K8s YAML with Python, and checks `--help` flags.
- **`build-and-push`**: Builds with Buildx layer caching, smoke-tests the hardened container (UID `10001`, read-only rootfs, HTTP `<pre>` response), runs Trivy (`HIGH,CRITICAL`), and pushes `:<SHA>` + `:latest` to Docker Hub on non-PR runs.
- **`deploy`**: Runs on pushes to `main` (gracefully skips with notice if `KUBECONFIG_B64` is unset), applies manifests, rolls out the immutable SHA image, and verifies rollout status.

### Required GitHub Secrets
- `DOCKERHUB_USERNAME` — Docker Hub username
- `DOCKERHUB_TOKEN` — Docker Hub Access Token (not password)
- `KUBECONFIG_B64` — Optional base64 kubeconfig for remote CD deployment

---

## 9. TLS Configuration

### Local Development (Minikube + Self-Signed Cert)
```bash
minikube addons enable ingress

mkdir -p certs
openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
  -keyout certs/wisecow.key -out certs/wisecow.crt \
  -subj "/CN=wisecow.local/O=AccuKnox-DevOps-Assessment" \
  -addext "subjectAltName=DNS:wisecow.local,DNS:localhost,IP:127.0.0.1"

kubectl -n wisecow create secret tls wisecow-tls \
  --cert=certs/wisecow.crt --key=certs/wisecow.key \
  --dry-run=client -o yaml | kubectl apply -f -

kubectl apply -f k8s/ingress.yaml

# In a separate terminal: minikube tunnel
curl -k --resolve wisecow.local:443:127.0.0.1 https://wisecow.local
```

> Private keys under `certs/` and `*.key`/`*.crt` are excluded by `.gitignore` and **never** committed to Git.

### Production (Public Domain + cert-manager)
Use [k8s/cert-manager-issuer.yaml](k8s/cert-manager-issuer.yaml) with Let's Encrypt (`letsencrypt-staging` first, then `letsencrypt-prod`) and uncomment the `cert-manager.io/cluster-issuer` annotation in `k8s/ingress.yaml`.

---

## 10. Linux System Health Monitoring Script

Script: [scripts/system_health.sh](scripts/system_health.sh)

- Monitors **CPU** (`/proc/stat` 1s delta), **Memory** (`MemAvailable`), **Disk** (real local mounts), and **top N CPU/memory processes**.
- Default thresholds: `80%` for CPU, memory, and disk (configurable via `-c`, `-m`, `-d`, `-n`, `-l` or env vars).
- Emits console alerts and appends timestamped entries to a log file.
- Exit codes: `0` = healthy, `1` = alert(s) triggered, `2` = invalid args/runtime error.

```bash
./scripts/system_health.sh -c 80 -m 80 -d 80 -n 5 -l ./system_health.log
```

**Verified Sample Output (WSL2 Ubuntu):**
```text
[2026-12-25T06:42:31Z] [INFO] === System Health Check started (host=DESKTOP-R822RTP, thresholds: CPU>80%, MEM>80%, DISK>80%) ===
[2026-12-25T06:42:32Z] [OK] CPU utilization is 73.3% (threshold: 80%)
[2026-12-25T06:42:32Z] [OK] Memory utilization is 27.8% (874/3147 MiB used, threshold: 80%)
[2026-12-25T06:42:32Z] [OK] Disk usage on / (/dev/sdg) is 1% (2.3G/1007G, threshold: 80%)
[2026-12-25T06:42:33Z] [INFO] Total running processes: 39
[2026-12-25T06:42:33Z] [OK] === System Health Check passed — all metrics healthy ===
```

---

## 11. Application Health Checker Script

Script: [scripts/app_health_check.sh](scripts/app_health_check.sh)

- Accepts any `http://` or `https://` URL with configurable timeout (`-t`), repeat count (`-n`, `0` = continuous), interval (`-i`), expected status range (`-e`), self-signed TLS bypass (`-k`), and log file (`-l`).
- Distinguishes DNS failures, connection refused, timeouts, TLS handshake/cert errors, empty replies, and unexpected HTTP status codes.
- Exit codes: `0` = all UP, `1` = one or more DOWN, `2` = usage/dependency error.

```bash
./scripts/app_health_check.sh -u https://wisecow.local -k -t 5 -n 3 -i 2 -l ./app_health.log
```

**Verified Sample Output (WSL2 Ubuntu):**
```text
2026-12-25T06:42:35Z | URL=http://does-not-exist.invalid | HTTP_STATUS=000 | RESPONSE_TIME=0.009631s | STATUS=DOWN | DETAIL=DNS resolution failed
2026-12-25T06:42:35Z | URL=http://127.0.0.1:49999 | HTTP_STATUS=000 | RESPONSE_TIME=0.002112s | STATUS=DOWN | DETAIL=Connection refused / unreachable
Summary: total=2 UP=0 DOWN=2
```

---

## 12. Testing Evidence

| Check | Result |
|---|---|
| `docker build -t wisecow:1.0.0` | **PASS** — `183 MB` (`debian:bookworm-slim` + runtime deps) |
| Hardened container (`--read-only`, `--cap-drop ALL`, UID `10001`) | **PASS** — `uid=10001(wisecow)`, `READ_ONLY_CONFIRMED`, two consecutive `HTTP/1.1 200` cowsay responses, `1317 ms` graceful stop |
| Kubernetes deployment (`restricted` Pod Security Standard) | **PASS** — `2/2` replicas `Running`, `0` restarts, `EndpointSlice` bound to both pods (`10.244.0.4:4499`, `10.244.0.5:4499`) |
| `kubectl port-forward svc/wisecow-svc 18080:80` + `curl` | **PASS** — Returned `HTTP/1.1 200` with fortune + cowsay ASCII art |
| TLS Secret `wisecow-tls` | **PASS** — RSA-2048 X.509 cert with SAN (`wisecow.local`, `localhost`, `127.0.0.1`) created in namespace `wisecow` |
| `tests/validation/run_script_tests.sh` (WSL2 Ubuntu) | **PASS** — `PASS=10 FAIL=0` |
| NGINX Ingress Controller + live HTTPS test | *Pending `ingress-nginx-controller:v1.13.2` image pull completion on local network* (see troubleshooting notes) |

---

## 13. Troubleshooting

See [docs/troubleshooting.md](docs/troubleshooting.md) for the complete table of real issues encountered, root causes, fixes, and diagnostic commands.

---

## 14. Future Improvements

- Replace upstream `nc -lN` sequential loop with a concurrent HTTP server (Go/Python) or `socat` fork mode, adding standard headers (`Content-Type: text/html`, `Content-Length`) and a dedicated `/healthz` endpoint.
- Add Prometheus metrics + Grafana dashboards and centralized logging (Loki/ELK).
- Add Kubernetes `NetworkPolicy` (restrict ingress to `ingress-nginx` namespace only, block unnecessary egress) and `PodDisruptionBudget`.
- Enable `exit-code: "1"` on Trivy once base image CVEs are remediated and add Cosign image signing.
- Add GitOps CD with Argo CD or FluxCD.

---

## Repository Structure

```text
accuknox-devops-assignment/
├── .dockerignore
├── .gitattributes
├── .gitignore
├── Dockerfile
├── LICENSE
├── README.md
├── wisecow.sh
├── .github/
│   └── workflows/
│       └── ci-cd.yaml
├── k8s/
│   ├── cert-manager-issuer.yaml
│   ├── deployment.yaml
│   ├── ingress.yaml
│   ├── namespace.yaml
│   └── service.yaml
├── scripts/
│   ├── app_health_check.sh
│   └── system_health.sh
├── tests/
│   └── validation/
│       └── run_script_tests.sh
└── docs/
    ├── architecture.md
    ├── deployment.md
    └── troubleshooting.md
```
