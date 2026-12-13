#!/usr/bin/env bash
# Container entrypoint: wires up Docker access for the dev user, then drops root privileges.
set -euo pipefail

user="${DEVBOX_USER:-dev}"
sock=/var/run/docker.sock

log() { printf '[claude-box] %s\n' "$*" >&2; }

# ~/.claude is a volume, so skills baked into the image can't live there. Link each one in on
# every start; links point into the image, so a rebuild updates them. User skills are untouched.
link_skills() {
  local home="$1" src=/opt/claude-box/skills s dest
  [[ -d "$src" ]] || return 0
  mkdir -p "$home/.claude/skills"
  for s in "$src"/*/; do
    dest="$home/.claude/skills/$(basename "$s")"
    if [[ -e "$dest" && ! -L "$dest" ]]; then
      continue
    fi
    ln -sfn "${s%/}" "$dest"
  done
}

# The image's stdio MCP servers ship as plugins, loaded through CLAUDE_CODE_PLUGIN_DIRS (appended
# to any value passed in). Servers that need an API key only load when the key was forwarded, so
# /mcp doesn't show them as failed.
plugin_root=/opt/claude-box/plugins
plugin_dirs=()
add_plugin() {
  if [[ -d "$plugin_root/$1" ]]; then plugin_dirs+=("$plugin_root/$1"); fi
}
add_plugin terraform-registry
if [[ -n "${ALPACA_API_KEY:-}" && -n "${ALPACA_SECRET_KEY:-}" ]]; then add_plugin alpaca-paper; fi
if [[ -n "${MASSIVE_API_KEY:-}" ]]; then add_plugin massive-market-data; fi
unset -f add_plugin
if [[ ${#plugin_dirs[@]} -gt 0 ]]; then
  joined="$(IFS=:; echo "${plugin_dirs[*]}")"
  export CLAUDE_CODE_PLUGIN_DIRS="${CLAUDE_CODE_PLUGIN_DIRS:+$CLAUDE_CODE_PLUGIN_DIRS:}$joined"
  unset joined
fi
unset plugin_root plugin_dirs

# Started with `docker run --user ...`: we can't change groups or start dockerd, so just run.
if [[ "$(id -u)" -ne 0 ]]; then
  link_skills "$HOME" || log "warning: couldn't link claude-box skills"
  exec "$@"
fi

# A named volume copies ownership from the image only when it's first created. One created while
# its mount point was missing from the image (older builds lost ~/.nuget/packages) is root-owned,
# as are the parent dirs Docker made for it. A host UID change also leaves volumes mismatched.
fix_volume_ownership() {
  local user="$1" home="$2" uid dir
  uid="$(id -u "$user")"
  for dir in .claude .lean .nuget .nuget/packages .cache .cache/uv .cache/pre-commit .cache/terraform \
    .npm; do
    dir="$home/$dir"
    [[ -d "$dir" && "$(stat -c '%u' "$dir")" != "$uid" ]] || continue
    log "fixing ownership of $dir (was $(stat -c '%U:%G' "$dir"))"
    chown -R "$user:" "$dir" || log "warning: couldn't chown everything under $dir"
  done
}

user_home="$(getent passwd "$user" | cut -d: -f6)"
fix_volume_ownership "$user" "$user_home"
gosu "$user" bash -c "$(declare -f link_skills); link_skills '$user_home'" \
  || log "warning: couldn't link claude-box skills"

start_dind() {
  # cgroup v2 nesting fix, from moby's hack/dind: move our processes out of the root cgroup
  # so dockerd can enable controllers for the containers it creates.
  # Without --privileged the cgroup fs is read-only; carry on so the readiness check below reports it.
  if [[ -f /sys/fs/cgroup/cgroup.controllers ]]; then
    if mkdir -p /sys/fs/cgroup/init 2> /dev/null; then
      xargs -rn1 < /sys/fs/cgroup/cgroup.procs > /sys/fs/cgroup/init/cgroup.procs 2>/dev/null || true
      sed -e 's/ / +/g' -e 's/^/+/' < /sys/fs/cgroup/cgroup.controllers \
        > /sys/fs/cgroup/cgroup.subtree_control 2>/dev/null || true
    else
      log "warning: /sys/fs/cgroup is read-only, so dockerd will probably fail to start"
    fi
  fi

  log "starting private Docker daemon (docker-in-docker); log: /var/log/dockerd.log"
  dockerd --host="unix://$sock" > /var/log/dockerd.log 2>&1 &

  for _ in $(seq 1 60); do
    if docker info > /dev/null 2>&1; then
      log "Docker daemon ready"
      return 0
    fi
    sleep 0.5
  done
  log "WARNING: dockerd did not become ready (is the container --privileged?). Last log lines:"
  tail -n 20 /var/log/dockerd.log >&2 || true
}

# Give the dev user access to the Docker socket by joining whatever group owns it.
grant_socket_access() {
  if [[ ! -S "$sock" ]]; then
    log "no Docker socket at $sock; docker commands will not work in this session"
    return 0
  fi

  local gid group
  gid="$(stat -c '%g' "$sock")"
  if id -G "$user" | tr ' ' '\n' | grep -qx "$gid"; then
    return 0
  fi

  group="$(getent group "$gid" | cut -d: -f1 || true)"
  if [[ -z "$group" ]]; then
    group=docker-host
    groupadd --gid "$gid" "$group"
  fi
  # If the socket is root:root (gid 0) this joins the root group; that's the only way in
  # without chmod-ing the socket, which would change permissions on the host too.
  usermod -aG "$group" "$user"
  log "granted $user access to $sock via group $group (gid $gid)"
}

case "${CLAUDE_BOX_DOCKER_MODE:-none}" in
  dind) start_dind; grant_socket_access ;;
  dood) grant_socket_access ;;
  none) ;;
  *) log "unknown CLAUDE_BOX_DOCKER_MODE='${CLAUDE_BOX_DOCKER_MODE}'; Docker access stays off" ;;
esac

# gosu re-reads /etc/group, so the group membership added above applies to the new process.
exec gosu "$user" "$@"
