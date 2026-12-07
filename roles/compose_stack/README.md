# compose_stack

Runs the components of a stack as one Docker Compose project per host. Each component role describes its container
once, and both deploy modes run that same definition: `container_runtime`'s `run_container` in containers mode, and
this role in compose mode.

```yaml
- ansible.builtin.include_role:
    name: qubership.observability.compose_stack
  vars:
    compose_stack_project: victorialogs
    compose_stack_components: [victorialogs, vmalert, vmauth]
```

Run `host_prepare` and `container_runtime` first: the role uses the registry login, the daemon config, and the
`network` entry point of `container_runtime`.

| Variable | Default | Description |
| --- | --- | --- |
| `compose_stack_project` | required | Compose project name: lowercase letters, digits, dashes, and underscores. |
| `compose_stack_components` | required | Component roles, in the order the role prepares them. Each role provides `tasks_from: compose_service`. Compose starts the services in the order of their `depends_on`, not of this list. |
| `compose_stack_dir` | `<observability_config_dir>/compose/<project>` | Directory of `compose.yml` on the host. |
| `compose_stack_install` | `container_runtime_install` | Install the Docker Compose plugin when it is missing: `docker-compose-plugin` from the Docker repository with Docker CE and on RHEL-like hosts, `docker-compose-v2` with Ubuntu's Docker. On EL8, install it before the run instead. See [the supported distributions](../host_prepare/README.md). |
| `compose_stack_wait_timeout` | `120` | Seconds that `up` waits for the services to run. |
| `compose_stack_default_restart_policy` | `container_runtime_default_restart_policy`, or `always` | Restart policy of a service that sets none. |
| `compose_stack_default_security_opts` | `container_runtime_default_security_opts`, or `[no-new-privileges]` | Security options of a service that sets none. |

Compose mode supports Docker only. On a Podman host the role stops; deploy in containers mode there, which runs the
same containers.

## What a run does

1. Checks for the `docker compose` plugin, and installs it when it is missing and `compose_stack_install` is true. The
   role stops on a plugin older than 2.18.0, which `community.docker.docker_compose_v2` needs.
2. Sets `compose_stack_services` to an empty list and calls `tasks_from: compose_service` of each component.
3. Creates the networks that the services join with `container_runtime`, the same way as containers mode. The
   compose file lists them as external.
4. Writes `compose.yml` with mode `0640` and without a diff, because service environments and arguments can hold
   secrets. Each `$` is doubled, so Compose keeps it literal as `run_container` does.
5. Runs `docker compose up` with `remove_orphans`, so a component removed from the list stops. `up` recreates a
   service whose definition changed. In check mode, this step and the next are skipped when the compose file would
   change.
6. Restarts the services that report changed config files, and waits until they run or are healthy.

## The `compose_service` contract

A component role that supports compose mode has `tasks/compose_service.yml`. It must:

1. Do everything the container needs on the host before it starts: checks, directories, and config files. Share
   these tasks with containers mode, usually as `tasks/config.yml`.
2. Append its container definitions to `compose_stack_services`, and change nothing else. Most roles add one; the
   `victorialogs` role adds two on a host that runs a storage node and an insert or select node of a cluster:

   ```yaml
   - name: Add VictoriaLogs to the compose services
     ansible.builtin.set_fact:
       compose_stack_services: "{{ compose_stack_services + victorialogs_containers }}"
   ```

3. Not start, stop, or pull anything.
4. Set `depends_on` on a service that must start after another one. The order of `compose_stack_components` decides
   only the order of the preparation tasks.

The definition is the `container_runtime_container` dict of `run_container`, so the role passes the same variable in
containers mode. Set `restart: true` in it when a config file that the container reads has changed. A role may add
more than one service.

The role maps the keys to the compose format:

| `run_container` key | Compose key |
| --- | --- |
| `name` | Service name and `container_name` |
| `image`, `command`, `entrypoint`, `ports`, `user`, `read_only`, `tmpfs`, `privileged`, `labels`, `healthcheck`, `network_mode` | Same name |
| `volumes` | Same name. Host bind mounts only, such as `/var/lib/app:/data:z`: the compose file declares no named volumes, so Compose rejects `name:/data` |
| `restart_policy` | `restart` |
| `security_opts` | `security_opt` |
| `env` | `environment`, with every value as a string |
| `capabilities` | `cap_add` |
| `etc_hosts` | `extra_hosts` |
| `ulimits` | `ulimits`: `"nofile:1024:2048"` becomes `nofile: {soft: 1024, hard: 2048}` |
| `networks` | `networks`, with each network's `aliases`. Set either `networks` or `network_mode`: Compose rejects a service with both, so join a named network through `networks` |
| `depends_on` | Same name. `run_container` ignores it |
| `restart` | Restart after `up`, as described above |

`run_container` ignores keys it does not know, so `depends_on` is safe in both modes. Keys outside the table, such as
`pull` and `wait`, apply only in containers mode.
