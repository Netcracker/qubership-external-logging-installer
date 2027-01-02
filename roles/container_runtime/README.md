# container_runtime

Configures Docker or Podman on the host and gives other roles two entry points: `network` creates container networks,
and `run_container` starts a container the same way on both engines.

## Engine setup

Run the role once per play, before any role that starts containers:

```yaml
- ansible.builtin.include_role:
    name: qubership.observability.container_runtime
```

| Variable | Default | Description |
| --- | --- | --- |
| `observability_container_runtime` | `docker` | `docker` or `podman`, for this role's setup and its `network` and `run_container` entry points. The role reads it as `container_runtime_engine`. The Graylog roles run their containers through `run_container` on Docker, whatever this setting says. |
| `container_runtime_install` | `false` | Install the engine from distribution packages: Docker on Ubuntu and Debian, Podman on Ubuntu 22.04 and later and on RHEL-like hosts. See [Installing the engine](#installing-the-engine). |
| `container_runtime_docker_configure` | `true` | Write `/etc/docker/daemon.json` and enable Docker at boot, also when Docker was installed outside this role. Turn it off when another tool manages the daemon. |
| `container_runtime_docker_log_max_size` | `50m` | Size at which Docker rotates a container's json-file log. |
| `container_runtime_docker_log_max_file` | `6` | Number of log files that Docker keeps per container, the active one included. |
| `container_runtime_docker_daemon_options` | `{}` | Extra `daemon.json` keys, merged over the role's keys. |
| `observability_image_registry` | `""` | Registry that the role logs in to and installs the CA for, read as `container_runtime_registry`. The role does not add it to image names: include the registry in the image reference, such as `registry.example.com/graylog/graylog:6.1`. |
| `container_runtime_registry_validate_certs` | `false` | When `false`, the registry is marked insecure in `daemon.json` or `registries.conf.d`. The Podman login also skips the certificate check. |
| `container_runtime_registry_ca_file` | `""` | Path on the host to the registry CA. The role copies it to `certs.d/<registry>/ca.crt`. Empty skips the copy; it does not remove a CA that an earlier run installed. Delete that file on the host to stop trusting the CA. |
| `container_runtime_registry_username`, `container_runtime_registry_password` | `""` | Registry login. Set both or neither: the role stops when only one is set. |
| `container_runtime_container_timeout` | `300` | Seconds that a container operation, such as a pull, may take. |
| `container_runtime_networks` | `[]` | Networks to create, in the format that `network` takes. |

The role owns the whole `daemon.json` file and restarts Docker only when the file changes. Its own keys are
`icc: false`, `live-restore: true`, json-file log rotation, and `insecure-registries` when the registry is not
validated. It writes the file with mode `0600`, because extra options such as `proxies` can hold credentials.

The Docker daemon checks the registry certificate for the login and the pulls with the same trust. The Docker login
task keeps the TLS settings of the Docker API connection, such as `DOCKER_TLS_VERIFY`. With
`container_runtime_docker_configure: false`, the role cannot mark a registry insecure for Docker, so the tool that
manages the daemon decides how the registry is trusted:

- For verified HTTPS, the daemon must trust the registry CA: through the system trust store, a CA in
  `/etc/docker/certs.d/<registry>/ca.crt` (which `container_runtime_registry_ca_file` installs), or a CA that the
  tool installs. Keep `container_runtime_registry_validate_certs: true`.
- For deliberate unverified access only, the tool lists the registry under `insecure-registries` in `daemon.json`.

### Installing the engine

With `container_runtime_install: false`, the engine must be installed and running before the role runs.

With Docker, the Python interpreter that Ansible uses on the host (`ansible_python_interpreter`) must import the
`requests` library: the `community.docker` modules use it to talk to the daemon. With `container_runtime_install: true`,
the role installs `python3-requests`, which only the system Python sees. When Ansible runs another interpreter, such as
a virtual environment, install `requests` there yourself with either setting.

With Podman, the host also needs the `podman-restart` systemd unit, which the Podman packages ship. The role enables it
and stops when it cannot. The unit starts the containers of the rootful store (the role runs Podman as root) whose
restart policy is `always`, the role's default. Containers with `on-failure` or `no` stay down after a reboot.

The role installs the engine only where the distribution packages it:

- Docker: Ubuntu and Debian (`docker.io`). On RHEL-like hosts, install `docker-ce` from the Docker repository,
  start it, and keep `container_runtime_install: false`.
- Podman: Ubuntu 22.04 and later, and RHEL-like hosts. Ubuntu 20.04 has no `podman` package in its own
  repositories, so the role stops there; install Podman from another package source first.

On EL8, the `dnf` module of ansible-core 2.19 cannot run, because it needs the platform Python 3.6. The role skips
the installation when `rpm -q` finds the packages, so install them before the run on EL8.

The old variable names, such as `docker_registry` and `configure_docker`, still work. `vars/deprecated.yml` lists them.

## `network`

```yaml
- ansible.builtin.include_role:
    name: qubership.observability.container_runtime
    tasks_from: network
  vars:
    container_runtime_networks:
      - logging
      - name: victorialogs
        mtu: 1400
```

Each item is a network name or a dict with `name` and optional `driver` and `mtu`.

## `run_container`

In this example, `nginx_image` and `nginx_config_dir` come from the caller's inventory, `nginx_config_dir` exists on
the host, and `graylog.conf.j2` is in the playbook's `templates` directory. The template task registers `nginx_config`:

```yaml
- name: Write the nginx config
  ansible.builtin.template:
    src: graylog.conf.j2
    dest: "{{ nginx_config_dir }}/graylog.conf"
    mode: "0644"
  register: nginx_config

- ansible.builtin.include_role:
    name: qubership.observability.container_runtime
    tasks_from: run_container
  vars:
    container_runtime_container:
      name: graylog_web_1
      image: "{{ nginx_image }}"
      networks:
        - name: logging
          aliases: [web]
      ports: ["443:443"]
      volumes: ["{{ nginx_config_dir }}:/etc/nginx/conf.d:ro,z"]
      read_only: true
      tmpfs: [/var/cache/nginx, /var/run]
      restart: "{{ nginx_config is changed }}"
```

`container_runtime_container` uses the option names of `community.docker.docker_container`. Only `name` and `image`
are required.

| Key | Default | Podman mapping |
| --- | --- | --- |
| `name`, `image`, `env`, `user`, `privileged`, `etc_hosts` | none | Same name. With `state: absent`, Podman gets no image, so removal does not pull it |
| `read_only` | none | Same name, with `read_only_tmpfs: false`: Podman then adds no writable `/run`, `/tmp`, or `/var/tmp`, as on Docker. List the writable paths in `tmpfs`. The role adds a writable 64 MB `/dev/shm` with `noexec`, `nosuid`, and `nodev`, as Docker does, unless `tmpfs` or `volumes` mounts it |
| `state` | `started` | Same name. `started`, `stopped`, `present`, or `absent`, the values that both engines take. The role stops on any other value, such as Docker's `healthy` |
| `command` | none | Same name. Podman splits a string at whitespace and keeps quote characters, so pass a list when an argument contains spaces |
| `restart_policy` | `container_runtime_default_restart_policy` (`always`) | Same name |
| `security_opts` | `container_runtime_default_security_opts` (`[no-new-privileges]`) | `security_opt` |
| `networks` | none | Names go to `network`, all aliases to `network_aliases`. On Podman, every alias applies to every listed network. `links` are ignored: containers on one network resolve each other by name. |
| `network_mode` | none | `network: [<mode>]` |
| `ports` | none | `publish` |
| `volumes` | none | `volume` |
| `entrypoint` | none | A list is passed as a JSON array, so each argument stays whole. Podman does not compare the entrypoint of an existing container, so pass `recreate: true` when only the entrypoint changes |
| `tmpfs` | none | `["/tmp:size=64m"]` becomes `{"/tmp": "size=64m"}` |
| `ulimits` | none | `"nofile:1024:2048"` becomes `"nofile=1024:2048"` |
| `capabilities` | none | `cap_add`. Podman notices added capabilities but not removed ones, so pass `recreate: true` when you remove one |
| `labels` | none | `label` |
| `healthcheck` | none | `[CMD-SHELL, <cmd>]` and a string become `healthcheck: <cmd>`. `[CMD, <args>]` becomes the shell-quoted arguments. `[NONE]` becomes `no_healthcheck: true`. `interval`, `timeout`, `retries`, and `start_period` become `healthcheck_*` |
| `pull` | module default | Docker only |
| `restart` | `false` | A separate restart after the container task, when that task did not already create or recreate the container |
| `recreate` | `false` | Same name |
| `wait` | `true` | After the start, wait until one check sees the container running. It does not check that the container stays up. Check mode skips the wait |
| `wait_retries` | `5` | Number of 2-second checks for `wait`, at least 1 |
| `no_log` | `false` | Hide the engine task output and `container_runtime_container_result`. Set it when `env` holds secrets: the engine modules return the container's environment. It hides Ansible output only: Podman passes `env` values and the registry password on its command line, which other local accounts can see in the process list while the command runs |

Pass `restart: true` when a file that the container reads has changed. A container whose definition is unchanged is
left alone, so a second run reports no changes.

On Docker, network membership is compared strictly when `networks` is set: a container is detached from networks that
its definition no longer lists. A container with neither `networks` nor `network_mode` keeps the engine's default
network on both engines.

`container_runtime_container_result` holds the result of the engine that ran the container.
