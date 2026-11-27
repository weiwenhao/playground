#!/bin/sh
# Deploys the nax-playground container on the host with healthcheck, .n/.x smoke check, and automatic rollback.
#
# Usage:
#   IMAGE=ghcr.io/weiwenhao/playground:latest ./deploy.sh   # pull & deploy prebuilt image (used by CI/CD)
#   BUILD_LOCAL=1 ./deploy.sh                               # build image locally from repo and deploy
set -eu
cd "$(dirname "$0")"

IMAGE="${IMAGE:-ghcr.io/weiwenhao/playground:latest}"
CONTAINER_NAME="nax-playground"
WORK_DIR="/srv/playground/work"

mkdir -p "$WORK_DIR"
chown 10001:10001 "$WORK_DIR"
chmod 0755 "$WORK_DIR"

# Pull sandbox runtime image used by run-sandbox
docker pull -q alpine:3.18 >/dev/null

if [ "${BUILD_LOCAL:-0}" = "1" ]; then
    # shellcheck disable=SC1091
    . ./nax-version.env
    IMAGE="nax-playground:latest"
    docker build \
        --build-arg "NAX_TAG=$NAX_TAG" \
        --build-arg "NAX_ASSET=$NAX_ASSET" \
        --build-arg "NAX_SHA256=$NAX_SHA256" \
        -t "$IMAGE" .
else
    docker pull "$IMAGE"
fi

prev_image="$(docker inspect -f '{{.Image}}' "$CONTAINER_NAME" 2>/dev/null || true)"
docker_gid="$(getent group docker | cut -d: -f3)"

start_container() {
    target_image="$1"
    docker rm -f "$CONTAINER_NAME" >/dev/null 2>&1 || true
    docker run -d --name "$CONTAINER_NAME" --restart unless-stopped \
        -p 127.0.0.1:8888:8888 \
        --user 10001:10001 --group-add "$docker_gid" \
        -v /var/run/docker.sock:/var/run/docker.sock \
        -v "$WORK_DIR:$WORK_DIR" \
        --read-only --tmpfs /tmp:rw,size=64m \
        --cap-drop ALL --security-opt no-new-privileges \
        --memory 512m --memory-swap 512m --cpus 1.5 --pids-limit 256 \
        --log-opt max-size=10m --log-opt max-file=3 \
        "$target_image" >/dev/null
}

verify_live() {
    ready=0
    for _ in $(seq 1 30); do
        if [ "$(curl -fsS --max-time 3 http://127.0.0.1:8888/hello 2>/dev/null || true)" = "hello world" ]; then
            ready=1
            break
        fi
        sleep 0.5
    done
    [ "$ready" -eq 1 ] || return 1

    # Smoke test both .n and .x execution paths
    n_out="$(curl -fsS --max-time 20 -X POST http://127.0.0.1:8888/api/playgrounds/run \
        -H "Content-Type: text/plain" \
        --data-binary "fn main() { println('ok-n') }")"
    printf '%s' "$n_out" | grep -Fq '"data":"ok-n\n"' || return 1

    x_out="$(curl -fsS --max-time 20 -X POST "http://127.0.0.1:8888/api/playgrounds/run?mode=x" \
        -H "Content-Type: text/plain" \
        --data-binary "fn main() { println('ok-x') }")"
    printf '%s' "$x_out" | grep -Fq '"data":"ok-x\n"' || return 1
}

start_container "$IMAGE"

if ! verify_live; then
    echo "ERROR: new container failed verification" >&2
    docker logs --tail 40 "$CONTAINER_NAME" >&2 || true
    if [ -n "$prev_image" ]; then
        echo "Rolling back to previous image: $prev_image" >&2
        start_container "$prev_image"
    fi
    exit 1
fi

# Keep local image cache tidy without deleting alpine:3.18 or the running image
docker image prune -f >/dev/null 2>&1 || true

docker ps --filter "name=^/${CONTAINER_NAME}$" --format '{{.Names}}  {{.Image}}  {{.Status}}  {{.Ports}}'
