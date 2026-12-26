# =============================================================================
# Wisecow Application Dockerfile
# Base: Debian Bookworm Slim (provides netcat-openbsd with -N support)
# Runs as non-root user (UID/GID 10001) with immutable script path and
# dedicated writable WORKDIR (/app) for the runtime FIFO named "response".
# =============================================================================

FROM debian:bookworm-slim

# OCI Image Metadata
LABEL org.opencontainers.image.title="wisecow" \
      org.opencontainers.image.description="Containerized Wisecow (fortune + cowsay) HTTP server" \
      org.opencontainers.image.source="https://github.com/nyrahul/wisecow" \
      org.opencontainers.image.licenses="Apache-2.0" \
      org.opencontainers.image.version="1.0.0"

# Install only required runtime dependencies in a single layer and clean apt cache:
# - cowsay: ASCII cow generator (installed in /usr/games)
# - fortune-mod + fortunes-min: random quote generator and its cookie database
#   (fortunes-min is mandatory when using --no-install-recommends, otherwise `fortune`
#   exits with "No fortunes found" and `cowsay` blocks reading stdin!)
# - netcat-openbsd: provides `nc -lN` (required by wisecow.sh; BusyBox/traditional nc lacks -N)
# - tini: lightweight PID 1 init for clean signal handling (SIGTERM) and zombie reaping

RUN apt-get update && \
    apt-get install -y --no-install-recommends \
        cowsay=3.03+dfsg2-8 \
        fortune-mod=1:1.99.1-7.3 \
        fortunes-min=1:1.99.1-7.3 \
        netcat-openbsd=1.219-1 \
        tini=0.19.0-1+b3 && \
    rm -rf /var/lib/apt/lists/* /var/cache/apt/archives/*


# Ensure Debian's /usr/games binaries (cowsay, fortune) are available on PATH
ENV PATH="/usr/games:${PATH}"

# Create dedicated non-root user and group (explicit numeric UID/GID for K8s securityContext)
RUN groupadd --gid 10001 wisecow && \
    useradd --uid 10001 --gid 10001 --home-dir /app --no-create-home --shell /usr/sbin/nologin wisecow && \
    mkdir -p /app && \
    chown 10001:10001 /app && \
    chmod 0750 /app

# Place the unmodified application script in an immutable path so /app can be mounted
# as a writable emptyDir volume in Kubernetes with readOnlyRootFilesystem: true
COPY --chown=root:root wisecow.sh /usr/local/bin/wisecow.sh
RUN chmod 0755 /usr/local/bin/wisecow.sh

# Working directory where wisecow.sh creates its "response" named pipe (FIFO)
WORKDIR /app

# Switch to non-root user
USER 10001:10001

# Document the listening TCP port (configured as SRVPORT=4499 in wisecow.sh)
EXPOSE 4499

# Lightweight TCP check verifying port 4499 is accepting connections
HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
    CMD ["nc", "-z", "-w", "2", "127.0.0.1", "4499"]

# Use tini as PID 1 so SIGTERM stops the server promptly during rollouts
ENTRYPOINT ["/usr/bin/tini", "--"]
CMD ["/usr/local/bin/wisecow.sh"]
