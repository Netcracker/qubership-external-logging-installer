# VictoriaLogs

`playbooks/victorialogs.yml` deploys single-node VictoriaLogs with vmalert and vmauth on each host of the
`victorialogs` inventory group. Log agents and users reach VictoriaLogs through vmauth, which checks credentials and
can serve HTTPS.

## Quick start

```yaml
# inventory.yml
victorialogs:
  hosts:
    logs-1:
      ansible_host: 10.0.0.10
  vars:
    vmauth_password: "{{ vault_vmauth_password }}"
    observability_tls_cert_source: selfsigned
```

```bash
ansible-playbook -i inventory.yml qubership.observability.victorialogs
```

The UI is at `https://10.0.0.10:8427/select/vmui/`. Log in as `admin` with `vmauth_password`.

From a checkout, run `ANSIBLE_ROLES_PATH=roles ansible-playbook -i inventory.yml playbooks/victorialogs.yml`.

## What runs on a host

| Component | Container | Host port | Role |
| --- | --- | --- | --- |
| VictoriaLogs | `victorialogs` | none; `127.0.0.1:9428` in host mode | [victorialogs](../roles/victorialogs/README.md) |
| vmalert | `vmalert` | none; `127.0.0.1:8880` in host mode | [vmalert](../roles/vmalert/README.md) |
| vmauth | `vmauth` | `0.0.0.0:8427` | [vmauth](../roles/vmauth/README.md) |

VictoriaLogs and vmalert have no authentication, so in bridge mode they publish no port: clients reach them through
vmauth. Docker before 28.0 lets other hosts on the same network reach ports published on `127.0.0.1`. To publish them
anyway, set `victorialogs_publish_port` or `vmalert_publish_port` to `true`. vmauth serves `/health`, `/metrics`, and
`/-/reload` on `127.0.0.1:8426` inside its container, or on the host in host mode, not on `8427`.

Before the components, the playbook runs `host_prepare` (limits, sysctl, NTP, the host certificate) and
`container_runtime` (engine config and registry login).

## Settings

| Variable | Default | Description |
| --- | --- | --- |
| `victorialogs_target_hosts` | `victorialogs` | Inventory group or pattern of the play. |
| `victorialogs_deploy_mode` | `containers` | `containers` runs each component with `container_runtime`. `compose` runs them as one Docker Compose project, see [compose_stack](../roles/compose_stack/README.md). |
| `victorialogs_topology` | `single` | Only `single` is implemented. `ha` and `cluster` come in a later release. |
| `victorialogs_components` | `[victorialogs, vmalert, vmauth]` | Components to run. Remove one to skip it. |
| `observability_container_runtime` | `docker` | `docker` or `podman`. Compose mode needs Docker. |
| `observability_container_network_mode` | `bridge` | `bridge` puts the containers on the `victorialogs` network and publishes their ports. `host` runs them in the host network. |
| `observability_tls_cert_source` | `none` | Host certificate for vmauth: `selfsigned`, `content`, `local_file`, or `existing`. See [host_prepare](../roles/host_prepare/README.md). |
| `observability_data_dir` | `/var/lib/observability` | Data root. VictoriaLogs keeps its data in `<root>/victorialogs/data`. |
| `observability_config_dir` | `/etc/observability` | Config root for `vmauth`, `vmalert`, `compose`, and `tls`. |
| `observability_image_registry` | `""` | Registry to log in to. Name a mirror in the image references too, such as `victorialogs_image`. |

The role pages linked in the table above list the rest of the settings.

## Disk space

VictoriaLogs turns read-only when free space on the storage volume drops below `victorialogs_min_free_disk_space`
(`5GiB`). It drops the oldest partitions when its own data reaches `victorialogs_retention_max_disk_usage_percent`
(`80`) of the volume's capacity. Other files on the volume count against the free space but not against the 80%, so
on a small or shared volume VictoriaLogs can stop taking logs before retention frees space. Keep the data on its own
volume, and make the space that the percentage leaves free larger than the minimum: with the defaults, a volume of
at least 25 GiB. For a smaller volume, lower the percentage or the minimum.

## Sending logs

Agents send logs to vmauth with the vmauth credentials. For Fluent Bit, use the `http` output:

```text
[OUTPUT]
    name               http
    match              *
    host               10.0.0.10
    port               8427
    tls                on
    http_user          admin
    http_passwd        ${VMAUTH_PASSWORD}
    uri                /insert/jsonline?_stream_fields=stream&_msg_field=log&_time_field=date
    format             json_lines
    json_date_key      date
    json_date_format   iso8601
    compress           gzip
```

The collection's `fluentbit` role gets a VictoriaLogs output in a later release.

## Deploy modes

Both modes run the same containers with the same settings, directories, and networks, so a host can switch modes.
Before you switch, remove the containers of the other mode: `docker rm -f victorialogs vmalert vmauth` before compose
mode, or `docker compose -f /etc/observability/compose/victorialogs/compose.yml down` before containers mode.

Compose mode needs the Docker Compose plugin:

- On Ubuntu, set `container_runtime_install: true` to install Docker and the plugin from the distribution packages,
  or set `compose_stack_install: true` when Docker is already installed.
- On RHEL-like hosts, `container_runtime` does not install Docker. Install `docker-ce` from the Docker repository,
  keep `container_runtime_install: false`, and set `compose_stack_install: true` to install `docker-compose-plugin`
  from the same repository, or install it yourself.

## Upgrading from the VictoriaLogs playbooks

See [the migration guide](migration.md#victorialogs-playbooks).
