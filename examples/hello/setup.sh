# install.sh runs this on the server as root, in the installed folder, before the first start.
# It can run again after a stop, so it keeps what it already made.
set -euo pipefail
if [[ ! -f conf/redis.conf ]]; then
  mkdir -p conf
  echo "requirepass $(head -c 32 /dev/urandom | base64 | tr -dc A-Za-z0-9 | head -c 24)" > conf/redis.conf
  chown 999 conf/redis.conf; chmod 400 conf/redis.conf   # 999 is the image's redis user
fi
