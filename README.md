# Nax Playground Server

HTTP API service that compiles and runs single-file Nax programs (`main.n` and `main.x`) inside hardened, throwaway Docker sandboxes.

## API

- `GET /hello` (publicly exposed at `GET /api/playgrounds/health`) — health check returning `hello world`.
- `POST /api/playgrounds/run` — compiles and runs the `text/plain` request body as `main.n`.
- `POST /api/playgrounds/run?mode=x` — compiles and runs the `text/plain` request body as `main.x`.

Responses:
- `200 OK`: `{"data": "<stdout or compiler diagnostics>"}`
- `400 Bad Request`: `{"error": "unsupported mode"}`
- `500 Internal Server Error`: `{"error": "<reason>"}`

## Layout

| Path | Purpose |
| --- | --- |
| `main.n` | HTTP server supporting `?mode=n` (default) and `?mode=x` |
| `nax-version.env` | Pinned compiler release (`NAX_TAG`, `NAX_ASSET`, `NAX_SHA256`) |
| `Dockerfile` | Multi-stage `alpine:3.21` build (supports both `nature-*` and `nax-*` release archives) |
| `scripts/build-program.sh` | Compiles `<dir>/main.<mode>` with a 12 s timeout and strips host workdir paths |
| `scripts/run-sandbox.sh` | Runs the compiled binary in a throwaway `alpine:3.18` container (`--network none`, read-only root, no caps, 128 MB, 0.5 CPU, 64 PIDs, 8 s, 64 KiB output cap) |
| `scripts/smoke-test.sh` | End-to-end smoke test verifying healthcheck, `.n`, `.x`, diagnostic filename, and invalid mode handling |
| `deploy.sh` | Pulls/restarts `nax-playground` with live `.n`/`.x` verification and automatic rollback on failure |
| `nginx/` | Rate-limiting zones, location block, and rollback-guarded install script |
| `.github/workflows/deploy.yml` | CI/CD pipeline: build -> Docker smoke test -> push GHCR -> SSH deploy to production |

## Updating the Compiler

Update `NAX_TAG`, `NAX_ASSET`, and `NAX_SHA256` in `nax-version.env` and push to `main`. GitHub Actions will build the new image, run `.n`/`.x` smoke tests, publish to GHCR, and deploy to `bookprd2` with automatic rollback on failure.

## CI/CD Secrets & Variables

Configured on `weiwenhao/playground`:
- Secrets: `DEPLOY_HOST`, `DEPLOY_PORT`, `DEPLOY_USER`, `DEPLOY_SSH_KEY`, `DEPLOY_HOST_KEY`
- Variable (optional): `PUBLIC_PLAYGROUND_URL` (for post-deploy public endpoint smoke test)
