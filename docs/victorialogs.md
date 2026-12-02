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
| VictoriaLogs | `victorialogs` | `127.0.0.1:9428` | [victorialogs](../roles/victorialogs/README.md) |
| vmalert | `vmalert` | `127.0.0.1:8880` | [vmalert](../roles/vmalert/README.md) |
| vmauth | `vmauth` | `0.0.0.0:8427` | [vmauth](../roles/vmauth/README.md) |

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

Compose mode needs the Docker Compose plugin. Set `container_runtime_install: true` to install it with Docker, or
install `docker-compose-v2` (Ubuntu) or `docker-compose-plugin` (Docker repository) yourself.

## Upgrading from the VictoriaLogs playbooks

See [the migration guide](migration.md#victorialogs-playbooks).
