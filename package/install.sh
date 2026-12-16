#!/usr/bin/env bash
# Install this package's containers on Ubuntu 24.04 with no internet:   sudo bash install.sh
# Safe to run again: it carries on where it stopped, and never replaces an installed app's files or data.
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
PROJECT="$(cat PROJECT)"; DIR="${APP_DIR:-/opt/$PROJECT}"
die() { echo "STOP: $*" >&2; exit 1; }
say() { echo "==> $*"; }
up() { docker compose up -d --wait --pull never --no-build; }

. /etc/os-release
[[ "$ID" == ubuntu && "$VERSION_ID" == 24.04 ]] || die "this package is for Ubuntu 24.04, not ${PRETTY_NAME:-this system}"
[[ "$(dpkg --print-architecture)" == "$(cat ARCH)" ]] || die "this package is for $(cat ARCH), but this server is $(dpkg --print-architecture): use the other zip"
[[ $EUID -eq 0 ]] || die "run it with sudo"
if [[ -f "$DIR/.installed" ]]; then
  say "Already installed in $DIR: starting it"; cd "$DIR"; up; exit 0
fi
if [[ ! -d "$DIR" ]]; then   # a rerun after a stop has the images loaded already
  need="$(( $(du -sk images | cut -f1) / 1048576 + 2 ))"; free="$(df -Pk /var/lib | awk 'NR==2{print int($4/1048576)}')"
  (( free >= need )) || die "needs $need GB free in /var/lib, this disk has ${free} GB"
fi
say "Checking the files"
sha256sum --quiet -c SHA256SUMS || die "some files are damaged or missing: copy and unzip the package again"

# Only from this folder, whatever the server's own apt settings. apt keeps anything newer it already has.
local_apt() {
  local t; t="$(mktemp -d)"; chmod 755 "$t"
  cp -r debs "$t/debs"; mkdir -p "$t/lists/partial"
  echo "deb [trusted=yes] file:$t/debs ./" > "$t/sources.list"
  local o=(-o "Dir::Etc::SourceList=$t/sources.list" -o Dir::Etc::SourceParts=/dev/null -o "Dir::State::Lists=$t/lists" -o APT::Sandbox::User=root)
  apt-get "${o[@]}" -qq update
  DEBIAN_FRONTEND=noninteractive apt-get "${o[@]}" install -y -qq --no-install-recommends "$@"
  rm -rf "$t"
}
command -v docker >/dev/null || { say "Installing Docker"; local_apt docker-ce docker-ce-cli containerd.io docker-compose-plugin; }
[[ "${1:-}" != --packages-only ]] || exit 0
docker info >/dev/null 2>&1 || systemctl enable --now docker
docker compose version >/dev/null 2>&1 || die "this server's Docker has no Compose plugin. Remove that Docker (or add docker-compose-plugin) and run this again"

say "Loading the images"
for f in images/*.tar; do docker load -q -i "$f"; done

say "Setting up $DIR"
mkdir -p "$DIR"; tar -xpf app.tar --skip-old-files -C "$DIR"; cd "$DIR"
[[ ! -f setup.sh ]] || { say "Running setup.sh"; bash setup.sh; }
# Images built from the app are named after the project, which would otherwise follow the folder's name.
grep -qs '^COMPOSE_PROJECT_NAME=' .env || printf '\nCOMPOSE_PROJECT_NAME=%s\n' "$PROJECT" >> .env
chmod 600 .env

say "Starting the containers"
up
touch .installed
say "Done. It is in $DIR:"
docker compose ps
