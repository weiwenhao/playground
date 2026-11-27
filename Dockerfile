# The nax playground server: the nax compiler, the server built with it, and the docker client that run-sandbox uses.
# The docker client must speak API 1.44+ (docker 29 refuses older ones), hence alpine:3.21.
FROM alpine:3.21 AS build

ARG NAX_TAG=weekly.2026.47
ARG NAX_ASSET=nature-weekly.2026.47-linux-amd64.tar.gz
ARG NAX_SHA256=d56fad911b737b3dc3759fe2fc3352538e0d03660000908b745b1b6a04b2540f

RUN apk add --no-cache curl \
 && mkdir -p /opt/compiler \
 && curl -fsSL -o /tmp/nax.tgz "https://github.com/naxlang/nax/releases/download/${NAX_TAG}/${NAX_ASSET}" \
 && echo "${NAX_SHA256}  /tmp/nax.tgz" | sha256sum -c - \
 && tar -xzf /tmp/nax.tgz -C /opt/compiler \
 && rm -f /tmp/nax.tgz \
 && root="$(if [ -d /opt/compiler/nax ]; then echo /opt/compiler/nax; else echo /opt/compiler/nature; fi)" \
 && cd "$root/lib" && for d in *; do [ "$d" = linux_amd64 ] || rm -rf "$d"; done

COPY main.n /src/main.n
RUN bin="$(if [ -x /opt/compiler/nax/bin/nax ]; then echo /opt/compiler/nax/bin/nax; else echo /opt/compiler/nature/bin/nature; fi)" \
 && "$bin" build --target linux_amd64 -o /src/playground /src/main.n

FROM alpine:3.21
RUN apk add --no-cache docker-cli \
 && adduser -D -u 10001 playground \
 && mkdir -p /srv/playground/work \
 && chown playground /srv/playground/work

COPY --from=build /opt/compiler /usr/local
COPY --from=build /src/playground /usr/local/bin/playground
COPY scripts/run-sandbox.sh /usr/local/bin/run-sandbox
COPY scripts/build-program.sh /usr/local/bin/build-program
RUN chmod 0755 /usr/local/bin/run-sandbox /usr/local/bin/build-program

USER playground
EXPOSE 8888
HEALTHCHECK --interval=30s --timeout=5s CMD wget -qO- http://127.0.0.1:8888/hello >/dev/null || exit 1
CMD ["/usr/local/bin/playground"]
