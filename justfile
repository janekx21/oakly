default:
    @just --list

# Run the backend once
backend-once:
    eval koka $KFLAGS -e backend.kk

# Run the backend, recompiling and restarting on changes
backend:
    watchexec -r -e kk,c,h -i 'dist/**' -i '.koka/**' -- just backend-once

# Build the client once
client-build:
    koka '-imsgpack;vdom;' --target jsweb --outputdir dist -c client.kk -r

# Rebuild the client on changes
client-watch:
    watchexec -e kk -i 'dist/**' -i '.koka/**' -- just client-build

# Serve the built client with live reload, proxying /api to the Koka backend
client-serve:
    devd -x main.msgpack --livewatch --address 127.0.0.1 --port 8081 \
        /api/=http://127.0.0.1:8000 \
        dist
 
# backend + client watcher + static file backend, all at once (Ctrl-C stops everything)
dev:
    #!/usr/bin/env bash
    set -euo pipefail
    trap 'kill 0' EXIT
    just backend &
    just client-watch &
    just client-serve
