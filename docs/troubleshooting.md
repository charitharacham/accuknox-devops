# Troubleshooting Guide

Real issues encountered and resolved while building, containerizing, deploying, and testing Wisecow — plus quick diagnostic commands.

| Issue | Root Cause | Fix |
|---|---|---|
| `exec: /usr/bin/env: bash\r: No such file or directory` inside Linux container | Windows Git `core.autocrlf=true` checked out `wisecow.sh` with CRLF endings | Add `.gitattributes` (`*.sh text eol=lf`) and re-checkout or convert with `dos2unix` |
| `nc: invalid option -- 'N'` | BusyBox `nc` (Alpine) or `netcat-traditional` lacks OpenBSD's `-N` flag | Use `debian:bookworm-slim` and explicitly install `netcat-openbsd` |
| `cowsay: command not found` / `fortune: command not found` | Debian/Ubuntu installs both under `/usr/games/` | Set `ENV PATH="/usr/games:${PATH}"` in Dockerfile |
| `No fortunes found` and `curl: (52) Empty reply` / timeout | `--no-install-recommends` skipped `fortunes-min`; empty `$mod` made `cowsay` block waiting for stdin | Explicitly install `fortunes-min` in Dockerfile |
| `Unable to listen on port 8080: forbidden by its access permissions` | Windows Hyper-V/system reserves port `8080` range | Use another local port such as `18080` (`kubectl port-forward svc/wisecow-svc 18080:80`) |
| Occasional `Connection refused` on rapid back-to-back single-pod requests | Upstream `wisecow.sh` stops `nc -lN`, runs `sleep 0.01`, and restarts `nc` each iteration | Run 2+ replicas and configure NGINX Ingress `proxy-next-upstream` retries |
| `IF_SSH_AUTH: ssh: handshake failed` on old Minikube cluster | Stale container/SSH key mismatch in existing profile | Run `minikube delete && minikube start --driver=docker` |
| `Failing to connect to https://registry.k8s.io/` | Network/firewall/DNS restriction reaching `registry.k8s.io` | Configure proxy/VPN/DNS, or use local image loading (`minikube image load`) and verify `ingress-nginx` pod pull status |
| `curl: (60) SSL certificate problem: self-signed certificate` | Local dev cert isn't signed by a public CA | Use `curl -k` (or `--cacert certs/wisecow.crt`) locally; use `cert-manager` + Let's Encrypt in production |
| `system_health.sh` alerts on `/usr/src/linux-headers-*` (100%) on WSL2 | WSL2 mounts read-only kernel headers and Windows 9p drives | Filter pseudo/read-only mounts (`-x erofs -x iso9660 -x 9p` and WSL virtual paths) |

## Useful Diagnostic Commands

```bash
# Container inspection
docker logs <container>
docker exec <container> id
docker inspect <image> --format '{{.Config.User}} {{.Config.ExposedPorts}}'

# Kubernetes inspection
kubectl -n wisecow get pods,svc,ingress,endpointslices -o wide
kubectl -n wisecow describe pod -l app.kubernetes.io/name=wisecow
kubectl -n wisecow logs deploy/wisecow --all-pods=true --prefix=true
kubectl -n wisecow get events --sort-by='.lastTimestamp'

# Ingress controller diagnostics
kubectl -n ingress-nginx get pods,svc -o wide
kubectl -n ingress-nginx logs -l app.kubernetes.io/component=controller --tail=50

# Script debugging
bash -n scripts/system_health.sh scripts/app_health_check.sh
bash -x scripts/app_health_check.sh -u http://127.0.0.1:4499
```
