# Architecture Overview

## 1. End-to-End Architecture Diagram

```mermaid
flowchart LR
    User["Client / Browser / curl"] -->|HTTPS :443 wisecow.local| Ingress["NGINX Ingress Controller\nTLS Termination + SSL Redirect\nUpstream Retries (3x)"]
    Ingress -->|HTTP :80| Service["Kubernetes Service\nwisecow-svc (ClusterIP)"]
    Service -->|TCP :4499| Pod1["Wisecow Pod 1\nUID 10001 | Read-Only RootFS\nemptyDir /app"]
    Service -->|TCP :4499| Pod2["Wisecow Pod 2\nUID 10001 | Read-Only RootFS\nemptyDir /app"]
    Secret["Kubernetes Secret\nwisecow-tls (tls.crt/tls.key)"] -.->|Mounted TLS Cert| Ingress
```

## 2. CI/CD Pipeline Architecture

```mermaid
flowchart LR
    Dev["git push main"] --> GHA["GitHub Actions\nci-cd.yaml"]
    GHA --> Validate["Job 1: validate\nbash -n | ShellCheck\nHadolint | YAML check"]
    Validate --> Build["Job 2: build-and-push\nDocker Buildx + Cache\nHardened Smoke Test\nTrivy Scan (HIGH/CRIT)"]
    Build -->|push main only| Hub["Docker Hub\n:SHA & :latest"]
    Hub --> Deploy["Job 3: deploy\nkubectl apply + set image\nrollout status"]
    Deploy --> K8s["Kubernetes Cluster\n(namespace: wisecow)"]
```

## 3. Component Design & Why

| Component | Key Choice | Rationale |
|---|---|---|
| Base Image | `debian:bookworm-slim` | Includes `netcat-openbsd` (`nc -lN`). Alpine's BusyBox `nc` lacks `-N`. |
| Runtime Packages | `cowsay`, `fortune-mod`, `fortunes-min`, `netcat-openbsd`, `tini` | `fortunes-min` is explicitly required with `--no-install-recommends`; otherwise `fortune` exits empty and `cowsay` blocks on stdin. `tini` handles `SIGTERM` (~1.3s shutdown). |
| Non-Root & Read-Only | UID/GID `10001`, immutable `/usr/local/bin/wisecow.sh`, `emptyDir` at `/app` | Keeps upstream `wisecow.sh` **unmodified** while passing Kubernetes Pod Security Standard `restricted` (`readOnlyRootFilesystem: true`, `drop: [ALL]`, `RuntimeDefault` seccomp). |
| Probes | `startupProbe` / `readinessProbe` / `livenessProbe` via `tcpSocket: 4499` | Upstream `wisecow.sh` outputs minimal `HTTP/1.1 200` without `Content-Type` or `Content-Length`, so `tcpSocket` avoids brittle header assumptions. |
| Scaling & Routing | 2 replicas + `ClusterIP` (`80 -> 4499`) + NGINX Ingress with `proxy-next-upstream` | Spreads load and retries across pods if one pod is briefly inside its `nc -lN` restart gap. |
| TLS Security | Self-signed X.509 (with SAN) in `wisecow-tls` Secret for local testing; cert-manager `ClusterIssuer` for production | Encrypts client-to-Ingress traffic and redirects HTTP to HTTPS (`ssl-redirect`). |
| Observability / Ops | `scripts/system_health.sh` & `scripts/app_health_check.sh` | Standalone, POSIX-friendly Bash checks with configurable thresholds, timeouts, structured logging, and Nagios-friendly exit codes (`0`/`1`/`2`). |

## 4. Security Controls Implemented

- **No hardcoded secrets** anywhere in Git (`.gitignore` excludes `*.key`, `*.crt`, `*.pem`, `.env`, `certs/`, `*.log`, `response`).
- **Least-privilege CI/CD**: `permissions: contents: read`; PRs run validation, smoke tests, and Trivy scans without pushing images or touching clusters.
- **Hardened Kubernetes namespace**: `pod-security.kubernetes.io/enforce: restricted`.
- **Disabled API token mounting**: `automountServiceAccountToken: false`.
- **Minimal Docker build context**: allowlist `.dockerignore` includes only `wisecow.sh` and `LICENSE`.
- **Immutable image tagging**: CI/CD pushes both `<commit-sha>` and `latest`, deploying the exact commit SHA.

## 5. Known Upstream Constraints & Production Roadmap

1. **Single-threaded `nc -lN` loop gap**: Every connection (including TCP probes) closes `nc`, runs `sleep 0.01`, and restarts `nc`. During that ~15–50ms window, direct single-pod calls can hit `ECONNREFUSED`.
   - *Future improvement*: Replace the `nc` loop with a lightweight concurrent HTTP server (Go or Python) or `socat TCP-LISTEN:4499,fork,reuseaddr`, and add standard `Content-Type: text/html` and `/healthz` endpoints.
2. **Container image size (183 MB)**: Driven by `cowsay`'s Perl dependency (~45 MB installed). Acceptable for the original app; a Go rewrite would shrink it under 15 MB.
3. **Observability**: Add Prometheus metrics/ServiceMonitor, Grafana dashboards, and centralized log aggregation (Loki/ELK).
