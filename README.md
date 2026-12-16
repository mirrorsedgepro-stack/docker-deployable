# Offline installer for any Docker containers, for Ubuntu 24.04

Turns a folder with a compose file into one zip that installs on an Ubuntu 24.04 server with **no internet**.
The zip holds Docker and its Ubuntu packages, every image the compose file names, and the folder itself.
On the server it is one command: `sudo bash install.sh`.

It is the [Wiki.js offline installer](https://github.com/mirrorsedgepro-stack/wiki-js-deployable) with the Wiki.js parts taken out.

## Make a zip

On a connected Linux machine with Docker (and Compose), python3 and zip:

    build/build-package.sh amd64 /path/to/app          # x86-64 (Intel / AMD);  arm64 for ARM64
    build/build-package.sh arm64 /path/to/app 1.4      # a version for the file name, if you want one

The result is `dist/<project>-offline[-<version>]-ubuntu24.04-<arch>.zip` and its `.sha256` file.
`<project>` is the compose file's `name:`, or else the folder's name. Try it with `examples/hello`.

The app folder needs:

- **A compose file** (`compose.yaml`, `docker-compose.yml`, ...). Give every service a `restart:` line, or it
  will not start again after a reboot. For a single container, a compose file is a few lines:

      services:
        app:
          image: nginx:1.30
          restart: unless-stopped
          ports: ["80:80"]

- **The files it mounts**, by relative path (`./conf:/etc/app`). The whole folder goes into the zip, a `.env`
  included, and is owned by root on the server. Keep data and anything secret out of it.
- **`setup.sh`, if a server needs something of its own**, such as a password or a certificate. `install.sh` runs
  it on the server as root, in the installed folder, before the first start. `examples/hello/setup.sh` makes a
  password that way, so no password is in the zip.

Where each image comes from:

| In the compose file | Taken from |
| --- | --- |
| `image: name:tag` | Its registry, for the architecture you asked for |
| `image: name@sha256:...` | Its registry, by that digest. The zip's copy of the compose file then names a tag, because Docker cannot find a loaded image by digest |
| a service with `build:`, or `pull_policy: never` | This machine's Docker: build it first (`docker compose build`). It must be for the zip's architecture |

For a private registry, set `REGISTRY_AUTH_FILE` to a file like `~/.docker/config.json` that holds the login itself.

The compose file must load on the build machine. If it stops on a variable or a file that only the server will
have, give a stand-in for the build: `DB_PASSWORD=x build/build-package.sh ...`.

## Install

Needs: Ubuntu 24.04 LTS, and free disk for the images (the installer checks).

1. Copy the zip and its `.sha256` file to the server.
2. On the server, in that folder (python3 comes with Ubuntu; `unzip` may not):

       sha256sum -c *-offline-*.zip.sha256
       python3 -m zipfile -e <name>.zip .
       cd <name>
       sudo bash install.sh

It installs Docker if the server has none, loads the images, puts the app in `/opt/<project>`, runs `setup.sh`,
starts the containers and waits until they are healthy. `sudo APP_DIR=/srv/app bash install.sh` puts it elsewhere.

If it stops, fix what it says and run it again: it carries on, and never replaces a file that is already there.
`sudo bash install.sh --packages-only` installs only Docker.

## Looking after it

    cd /opt/<project>
    sudo docker compose ps                  # state
    sudo docker compose logs --tail 50
    sudo docker compose stop                # stop;  start again: sudo docker compose up -d

**`docker compose down -v` deletes the app's data.**

## Limits

- Ubuntu 24.04 on amd64 or arm64 only.
- It installs; it does not update. To put a newer zip on a server that has the app, load its images
  (`for f in images/*.tar; do sudo docker load -i $f; done`), change the files in `/opt/<project>` by hand and
  run `sudo docker compose up -d`.
- A container that needs a GPU also needs the NVIDIA Container Toolkit, which is not in the zip.

## Testing

`test/offline-test.sh dist/<zip>` installs a zip of this machine's architecture in a container with no network
and checks the sample app. The `offline-test` workflow does the same for amd64 on a real x86-64 machine with
its internet cut.
