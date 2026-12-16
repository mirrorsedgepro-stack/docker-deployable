#!/usr/bin/env bash
# Install a zip of this machine's architecture in an Ubuntu 24.04 container with no network, then check the
# sample app (examples/hello):   test/offline-test.sh dist/hello-offline-...zip
# The container is privileged, because it runs its own Docker. It is removed at the end.
set -euo pipefail
ZIP="$(realpath "${1:?the zip}")"; T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
(cd "$(dirname "$ZIP")" && sha256sum -c "$(basename "$ZIP").sha256")
python3 -m zipfile -e "$ZIP" "$T"
docker run --rm --privileged --network none -v /var/lib/docker -v "$T:/t:ro" ubuntu:24.04 bash -euc '
  cd /t/*/
  bash install.sh --packages-only
  # cgroup v2: a container that starts containers must first move its own processes out of the top group
  mkdir /sys/fs/cgroup/init; xargs -rn1 < /sys/fs/cgroup/cgroup.procs > /sys/fs/cgroup/init/cgroup.procs 2>/dev/null || true
  sed -e "s/ / +/g" -e "s/^/+/" < /sys/fs/cgroup/cgroup.controllers > /sys/fs/cgroup/cgroup.subtree_control
  dockerd >/var/log/dockerd.log 2>&1 &
  for i in $(seq 30); do docker info >/dev/null 2>&1 && break; sleep 1; done
  docker info >/dev/null || { tail -30 /var/log/dockerd.log; exit 1; }
  bash install.sh
  exec 3<>/dev/tcp/127.0.0.1/8080; printf "GET / HTTP/1.0\r\n\r\n" >&3; grep -q "It works offline" <&3
  ! docker compose --project-directory /opt/hello config --images | grep -F @
  bash install.sh | grep "Already installed"
  echo OFFLINE-TEST-OK'
