---
name: claude-box-docker
description: Rules for using docker, docker compose or buildx inside the claude-box container (none / dood / dind modes, bind mounts, ports, cleanup). Use before running any docker command.
---

# Docker in claude-box

`docker`, `docker compose` and `docker buildx` are installed, but Docker access is **off by
default**. Check `$CLAUDE_BOX_DOCKER_MODE` first:

- **`none`** (default): no daemon is reachable, so `docker` commands fail. Don't work around this.
  For LEAN backtests use `lean-local` (see the `claude-box-lean` skill). If a task truly needs
  containers, tell the user to restart with `claude-box --docker` (host daemon) or
  `claude-box --dind` (private daemon).
- **`dood`** (`--docker`): this container talks to the **host's** Docker daemon.
  - Bind-mount sources are resolved **on the host**. Only paths inside the workspace (`$PWD` and
    below) exist there at the same path. Never bind-mount `/tmp`, `/home/dev` or other
    container-only paths.
  - Published ports are on the host. Reach them from here at `host.docker.internal:<port>`, not
    `localhost`.
  - Every container, image, network and volume is shared with the host. Use `--rm`, give
    containers recognizable names, clean up what you created, and **never** run
    `docker system prune`, `docker rm -f $(docker ps -aq)` or stop or remove resources you
    didn't create.
- **`dind`** (`--dind`): a private daemon inside this container. `localhost` reaches published
  ports, and any path works for bind mounts. Its image cache persists in a dedicated volume.
  The daemon log is `/var/log/dockerd.log`.
