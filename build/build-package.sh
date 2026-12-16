#!/usr/bin/env bash
# Make dist/<project>-offline[-VERSION]-ubuntu24.04-<arch>.zip from a folder that holds a compose file:
#   build/build-package.sh amd64|arm64 APP_FOLDER [VERSION]
# Needs the internet, Docker with Compose, python3 and zip. Registry images go straight to files with skopeo
# (in a container): `docker pull --platform` would replace this host's own images of the same name.
set -euo pipefail
ARCH="${1:?amd64 or arm64}"; APP="$(realpath "${2:?the folder with the compose file}")"; VER="${3:-}"
case "$ARCH" in amd64|arm64) ;; *) echo "amd64 or arm64" >&2; exit 2 ;; esac
cd "$(dirname "$0")/.."
die() { echo "STOP: $*" >&2; exit 1; }
config() { (cd "$1" && docker compose --profile '*' config "${@:2}"); }

cfg="$(config "$APP" --format json)" || die "the compose file in $APP does not load here. If it needs a variable or a file that only the server will have, give a stand-in for the build (VAR=x build/build-package.sh ...)"
# Line 1: the project name. Then one line per service: its image, and where the image comes from.
plan="$(python3 -c '
import json, sys
c = json.load(sys.stdin)
print(c["name"])
for s, v in c["services"].items():
    if "restart" not in v: print(f"note: service {s} has no restart: line, so it will not start again after a reboot", file=sys.stderr)
    print(v.get("image") or c["name"] + "-" + s, "local" if "build" in v or v.get("pull_policy") in ("never", "build") else "registry")
' <<<"$cfg")"
PROJECT="$(head -1 <<<"$plan")"
NAME="$PROJECT-offline${VER:+-$VER}-ubuntu24.04-$ARCH"; OUT="$PWD/work/$NAME"
rm -rf "$OUT"; mkdir -p "$OUT/images" "$OUT/debs" dist
cp -a "$APP" "$OUT/app"

skopeo() {
  docker run --rm --user "$(id -u):$(id -g)" -e HOME=/tmp -v "$OUT/images:/out" \
    ${REGISTRY_AUTH_FILE:+-e REGISTRY_AUTH_FILE=/auth.json -v "$REGISTRY_AUTH_FILE:/auth.json:ro"} quay.io/skopeo/stable:latest "$@" </dev/null
}
n=0; declare -A done_
while read -r img from; do
  [[ -z "${done_[$img]:-}" ]] || continue; done_[$img]=1; n=$((n + 1))
  repo="${img%@*}"; [[ "${repo##*/}" != *:* ]] || repo="${repo%:*}"
  tag="${img%@*}"; [[ "${tag##*/}" == *:* ]] || tag+=":latest"
  if [[ "$img" == *@* ]]; then
    # Docker cannot find a loaded image by its digest, so the package's copy of the compose file names a tag.
    digest="${img##*@}"; [[ "${img%@*}" != "$repo" ]] || tag="$repo:${digest:7:12}"
    grep -rlIF --exclude-dir=.git -- "$img" "$OUT/app" | xargs -r sed -i "s|$img|$tag|g" || true
  fi
  echo "$tag  <-  $from $img" | tee -a "$OUT/IMAGES"
  if [[ "$from" == local ]]; then
    docker save -o "$OUT/images/$n.tar" "$tag" || die "service image $tag is built on this machine, but its Docker does not have it: run  docker compose build  in $APP"
  else
    skopeo copy -q --override-os linux --override-arch "$ARCH" "docker://${img/#$repo:*@/$repo@}" "docker-archive:/out/$n.tar:$tag"
  fi
  # skopeo copies a one-architecture image whatever its architecture, and a local image is this machine's.
  a="$(skopeo inspect --format '{{.Architecture}}' "docker-archive:/out/$n.tar")"
  [[ "$a" == "$ARCH" ]] || die "$tag is for $a, not $ARCH. (An image built here is made for $ARCH with  DOCKER_DEFAULT_PLATFORM=linux/$ARCH docker compose build, which replaces this machine's own copy.)"
done < <(tail -n +2 <<<"$plan")
! config "$OUT/app" --images | grep -F '@' || die "an image is pinned by digest through a variable: write its name out in the compose file"

build/fetch-debs.sh "$ARCH" "$OUT/debs" docker-ce docker-ce-cli containerd.io docker-compose-plugin
ls "$OUT"/debs/docker-ce_*.deb >/dev/null

# A tar, because unzipping with python3 loses file modes. Everything becomes root's; setup.sh can chown.
tar -C "$OUT/app" --exclude-vcs --owner=0 --group=0 -cf "$OUT/app.tar" .; rm -rf "$OUT/app"
cp package/install.sh README.md "$OUT/"; echo "$ARCH" > "$OUT/ARCH"; echo "$PROJECT" > "$OUT/PROJECT"
chmod -R u=rwX,go=rX "$OUT"
(cd "$OUT" && find . -type f ! -name SHA256SUMS -printf '%P\n' | LC_ALL=C sort | xargs -d '\n' sha256sum > SHA256SUMS)
rm -f "dist/$NAME.zip"
(cd work && zip -q -r -1 -n .deb "../dist/$NAME.zip" "$NAME")
(cd dist && sha256sum "$NAME.zip" > "$NAME.zip.sha256")
echo "dist/$NAME.zip: $(du -h "dist/$NAME.zip" | cut -f1), $n images, $(ls "$OUT"/debs/*.deb | wc -l) packages"
