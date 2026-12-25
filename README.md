# AccuKnox DevOps Engineer Trainee Practical Assessment

End-to-end implementation of both problem statements for the AccuKnox DevOps Engineer Trainee practical assessment.

1. **Problem Statement 1:** Containerize the [Wisecow](https://github.com/nyrahul/wisecow) application, deploy it on Kubernetes, configure NGINX Ingress and HTTPS/TLS, and automate validation, image building, security scanning, and Docker Hub publishing with GitHub Actions.
2. **Problem Statement 2:** Develop two Linux automation scripts in Bash: System Health Monitoring and Application Health Checker, with configurable thresholds, logging, error handling, and meaningful exit codes.

---

## 1. Project Overview

This repository preserves the original upstream `wisecow.sh` application and adds containerization, Kubernetes manifests, CI automation, TLS configuration, Linux monitoring scripts, and documentation.

### Key Highlights

- Hardened Docker container running as non-root (`UID/GID 10001`).
- Read-only container filesystem, dropped Linux capabilities, and `tini` as PID 1.
- Kubernetes Deployment with two replicas, Service, Namespace, and Ingress manifests.
- Restricted Pod Security Standard configured at the Kubernetes namespace level.
- TLS configuration using a Kubernetes TLS Secret and NGINX Ingress.
- GitHub Actions workflow for validation, Docker image building, smoke testing, Trivy scanning, and Docker Hub publishing.
- Two Bash automation scripts with automated validation tests.
- Validation suite: **10 passed, 0 failed**.

**Deployment note:** Kubernetes deployment is performed locally using Minikube. The GitHub Actions workflow does not currently perform automatic Kubernetes deployment.

---

## 2. Problem Statement Objectives

### Problem Statement 1 — Wisecow Containerization and Kubernetes

- [x] Inspect the upstream application.
- [x] Create a hardened Dockerfile.
- [x] Configure `.dockerignore` and `.gitattributes`.
- [x] Create Kubernetes Namespace, Deployment, Service, and Ingress manifests.
- [x] Configure TLS using a Kubernetes TLS Secret.
- [x] Configure GitHub Actions CI workflow.
- [x] Build and smoke-test the Docker image.
- [x] Scan the image using Trivy.
- [x] Publish the image to Docker Hub.
- [x] Test local Kubernetes deployment.
- [x] Configure a local TLS certificate and Kubernetes TLS Secret.
- [ ] Verify HTTPS access through NGINX Ingress.

### Problem Statement 2 — Linux Automation Scripts

- [x] **Objective 1:** `scripts/system_health.sh`
  - CPU, memory, disk, and process monitoring.
  - Configurable thresholds.
  - Console and file logging.
  - Meaningful exit codes.

- [x] **Objective 4:** `scripts/app_health_check.sh`
  - HTTP and HTTPS availability checks.
  - Configurable timeouts and retry intervals.
  - DNS, connection, TLS, and HTTP status error handling.
  - Structured logging and exit codes.

---

## 3. Architecture

### Application Architecture

```mermaid
flowchart LR
    Client["Client / Browser / curl"] -->|HTTPS| Ingress["NGINX Ingress Controller"]
    Ingress -->|HTTP| Service["Kubernetes Service"]
    Service --> Pod1["Wisecow Pod 1"]
    Service --> Pod2["Wisecow Pod 2"]
    Secret["Kubernetes TLS Secret"] -.-> Ingress
```

### CI Workflow Architecture

```mermaid
flowchart LR
    Push["Push / Pull Request"] --> Validate["Validate"]
    Validate --> Build["Build Docker Image"]
    Build --> Smoke["Container Smoke Test"]
    Smoke --> Scan["Trivy Security Scan"]
    Scan --> Publish["Publish to Docker Hub"]
    Publish --> Registry["Docker Hub Image"]
```

The workflow currently implements validation, image building, smoke testing, security scanning, and registry publishing. Kubernetes deployment is a separate local/manual process.

See [docs/architecture.md](docs/architecture.md) for more details.

---

## 4. Technologies Used

| Category | Technologies |
|---|---|
| Application | Bash, Wisecow, cowsay, fortune-mod |
| Containerization | Docker, Debian Bookworm Slim, tini |
| Orchestration | Kubernetes, Minikube, kubectl |
| Networking | NGINX Ingress Controller |
| TLS | OpenSSL, Kubernetes TLS Secret, cert-manager manifests |
| CI/CD | GitHub Actions, Docker Buildx |
| Security | Trivy, ShellCheck, Hadolint |
| Automation | Bash, curl, awk, df, ps, /proc |

---

## 5. Prerequisites

- Docker Desktop or Docker Engine
- Kubernetes CLI (`kubectl`)
- Minikube
- OpenSSL
- Git
- Linux or WSL2 Ubuntu for Bash scripts
- GitHub account
- Docker Hub account

---

## 6. Docker Build and Execution

### Build the Docker image

```bash
docker build -t wisecow:1.0.0 -t wisecow:latest .
```

### Run the hardened container

```bash
docker run --rm --name wisecow-test -d \
  --read-only \
  --tmpfs /app:rw,uid=10001,gid=10001,mode=0750 \
  --cap-drop ALL \
  --security-opt no-new-privileges:true \
  -p 4499:4499 \
  wisecow:1.0.0
```

### Test the application

```bash
curl -i http://127.0.0.1:4499
```

### Stop the container

```bash
docker stop wisecow-test
```

### Containerization Issues Resolved

1. Windows CRLF line endings were handled using `.gitattributes`.
2. Added the required `netcat-openbsd` dependency.
3. Added `/usr/games` to the container PATH.
4. Installed `fortunes-min` to ensure the fortune application has available fortune files.

---

## 7. Kubernetes Deployment

Start Minikube:

```bash
minikube start --driver=docker
```

Load the locally built image:

```bash
minikube image load wisecow:1.0.0
```

Apply the Kubernetes manifests:

```bash
kubectl apply -f k8s/namespace.yaml
kubectl apply -f k8s/deployment.yaml
kubectl apply -f k8s/service.yaml
kubectl apply -f k8s/ingress.yaml
```

Verify the deployment:

```bash
kubectl -n wisecow rollout status deployment/wisecow --timeout=120s
kubectl -n wisecow get pods -o wide
kubectl -n wisecow get services
kubectl -n wisecow get endpointslices
```

Test through port forwarding:

```bash
kubectl -n wisecow port-forward svc/wisecow-svc 18080:80
```

In another terminal:

```bash
curl -i http://127.0.0.1:18080
```

See [docs/deployment.md](docs/deployment.md) for the detailed deployment procedure.

---

## 8. GitHub Actions CI Workflow

Workflow file: `.github/workflows/ci-cd.yaml`

The pipeline runs on configured pushes and pull requests to `main`, and supports manual execution through `workflow_dispatch`.

### Pipeline stages

**1. Validate**

- Bash syntax validation.
- ShellCheck.
- Hadolint Dockerfile linting.
- Kubernetes YAML validation.
- Script help and validation checks.

**2. Build and Test**

- Build Docker image using Docker Buildx.
- Use build caching.
- Run a container smoke test.
- Verify the hardened container configuration.

**3. Security Scan**

- Scan the image using Trivy.
- Check for HIGH and CRITICAL vulnerabilities.

**4. Publish to Docker Hub**

- Authenticate using GitHub Actions secrets.
- Push the commit SHA image tag.
- Push the `latest` image tag.
- Skip publishing on pull requests.

### Required GitHub repository secrets

| Secret | Purpose |
|---|---|
| `DOCKERHUB_USERNAME` | Docker Hub username |
| `DOCKERHUB_TOKEN` | Docker Hub access token |

### Published Docker image

**Repository:** `charitharacham/accuknox-devops-assignment`

Tags:

- `f0366bf`
- `latest`

Docker Hub: https://hub.docker.com/r/charitharacham/accuknox-devops-assignment

**Note:** Automatic Kubernetes deployment is not configured in this workflow. The current pipeline publishes the Docker image; Minikube deployment is performed separately.

---

## 9. HTTPS and TLS Configuration

### Local TLS configuration

The project uses a self-signed certificate for local HTTPS testing.

Enable the Minikube Ingress add-on:

```bash
minikube addons enable ingress
```

Generate a local certificate:

```bash
mkdir -p certs

openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
  -keyout certs/wisecow.key \
  -out certs/wisecow.crt \
  -subj "/CN=wisecow.local/O=AccuKnox-DevOps-Assessment" \
  -addext "subjectAltName=DNS:wisecow.local,DNS:localhost,IP:127.0.0.1"
```

Create the Kubernetes TLS Secret:

```bash
kubectl -n wisecow create secret tls wisecow-tls \
  --cert=certs/wisecow.crt \
  --key=certs/wisecow.key \
  --dry-run=client -o yaml | kubectl apply -f -
```

Apply the Ingress manifest:

```bash
kubectl apply -f k8s/ingress.yaml
```

Test HTTPS using the configured local Ingress access method:

```bash
curl -k -i https://wisecow.local
```

The `-k` option is used because the local certificate is self-signed.

**Security:** Private keys and certificates under `certs/` are excluded from Git using `.gitignore`. Never commit private keys.

### Production TLS

An optional cert-manager and Let's Encrypt issuer manifest is included at:

`k8s/cert-manager-issuer.yaml`

Production use requires a real domain, DNS configuration, and a correctly configured cert-manager installation.

---

## 10. Linux System Health Monitoring

Script: `scripts/system_health.sh`

### Features

- CPU usage monitoring using `/proc/stat`.
- Memory usage monitoring using `/proc/meminfo`.
- Disk usage monitoring.
- Top CPU and memory-consuming processes.
- Configurable CPU, memory, and disk thresholds.
- Timestamped console and file logging.

Default thresholds are 80%.

### Usage

```bash
./scripts/system_health.sh -c 80 -m 80 -d 80 -n 5 -l ./system_health.log
```

### Exit codes

| Code | Meaning |
|---|---|
| `0` | System healthy |
| `1` | One or more thresholds exceeded |
| `2` | Invalid arguments or runtime error |

---

## 11. Application Health Checker

Script: `scripts/app_health_check.sh`

### Features

- HTTP and HTTPS endpoint checks.
- Configurable timeout and retry count.
- Configurable interval between checks.
- Expected HTTP status range.
- Optional self-signed TLS certificate bypass.
- DNS, connection, timeout, TLS, and HTTP response error handling.
- Structured logging.

### Usage

```bash
./scripts/app_health_check.sh \
  -u https://wisecow.local \
  -k -t 5 -n 3 -i 2 \
  -l ./app_health.log
```

### Exit codes

| Code | Meaning |
|---|---|
| `0` | All checks successful |
| `1` | One or more checks failed |
| `2` | Usage or dependency error |

---

## 12. Testing Evidence

| Test | Result |
|---|---|
| Docker image build | PASS |
| Non-root container execution | PASS |
| Read-only root filesystem | PASS |
| Dropped Linux capabilities | PASS |
| Kubernetes deployment | PASS |
| Kubernetes replicas and endpoints | PASS |
| Application HTTP response through port forwarding | PASS |
| Local TLS configuration | Configured; Ingress HTTPS verification pending |
| GitHub Actions validation and build | PASS |
| Trivy image scan stage | PASS — scan completed |
| Docker Hub publishing | PASS |
| Bash validation suite | PASS — 10 passed, 0 failed |
| ShellCheck | PASS — no warnings reported |

GitHub Actions run: [View workflow run](https://github.com/charitharacham/accuknox-devops/actions/runs/51765602490)

---

## 13. Troubleshooting

See [docs/troubleshooting.md](docs/troubleshooting.md) for known issues, root causes, fixes, and diagnostic commands.

---

## 14. Future Improvements

- Add automated Kubernetes deployment using a securely managed remote cluster.
- Introduce Prometheus and Grafana monitoring.
- Add centralized logging using Loki or ELK.
- Add Kubernetes NetworkPolicies and PodDisruptionBudgets.
- Add image signing using Cosign.
- Implement GitOps deployment using Argo CD or FluxCD.
- Improve the upstream application's HTTP server and health endpoint.

---

## 15. Repository Structure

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

---

## 16. Submission

**GitHub Repository:**
https://github.com/charitharacham/accuknox-devops

**Docker Hub Image:**
https://hub.docker.com/r/charitharacham/accuknox-devops-assignment

This repository contains the implementation of both practical assessment problem statements, with local Kubernetes deployment, CI validation, container security scanning, Docker Hub publishing, and Linux automation scripts.
