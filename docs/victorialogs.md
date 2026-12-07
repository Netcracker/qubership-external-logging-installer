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
ansible-playbook -i inventory.yml --ask-vault-pass qubership.observability.victorialogs
```

Define `vault_vmauth_password` in an encrypted vars file, such as `group_vars/victorialogs/vault.yml` created with
`ansible-vault create`, or put the password in the inventory directly for a test. The host needs Docker or Podman
running, unless `container_runtime_install: true` lets the playbook install it from the distribution packages: Docker
on Ubuntu, and Podman on Ubuntu 22.04 and later and on RHEL-like hosts.

The UI is at `https://10.0.0.10:8427/select/vmui/`. Log in as `admin` with `vmauth_password`.

From a checkout, run `ANSIBLE_ROLES_PATH=roles ansible-playbook -i inventory.yml --ask-vault-pass
playbooks/victorialogs.yml`.

## What runs on a host

| Component | Container | Host port | Role |
| --- | --- | --- | --- |
| VictoriaLogs | `victorialogs` | none; `127.0.0.1:9428` in host mode | [victorialogs](../roles/victorialogs/README.md) |
| vmalert | `vmalert` | none; `127.0.0.1:8880` in host mode | [vmalert](../roles/vmalert/README.md) |
| vmauth | `vmauth` | `0.0.0.0:8427` | [vmauth](../roles/vmauth/README.md) |
| Fluent Bit, when `victorialogs_components` lists `fluentbit` | `fluentbit` | `0.0.0.0:2020` | [fluentbit](../roles/fluentbit/README.md) |

VictoriaLogs and vmalert have no authentication, so in bridge mode they publish no port. Clients reach VictoriaLogs
through vmauth. The default vmauth user routes only to VictoriaLogs, so the vmalert UI and API are reachable only from
the container network, such as with `docker exec vmauth wget -qO- http://vmalert:8880/api/v1/rules`, or through a
vmauth user that you add to `vmauth_config` with a `url_prefix` of `http://vmalert:8880`. Docker before 28.0 lets other
hosts on the same network reach ports published on `127.0.0.1`. To publish the ports anyway, set
`victorialogs_publish_port` or `vmalert_publish_port` to `true`. Fluent Bit serves health and metrics on port `2020`
without authentication either. In bridge mode, set `fluentbit_publish_port: false` to keep the port unpublished, or
`fluentbit_listen_address` to publish it on one host address. In host mode nothing is published: Fluent Bit listens
on `fluentbit_listen_address`, `0.0.0.0` by default, so set it to `127.0.0.1` or to the address that your collectors
use.

vmauth serves `/health`, `/metrics`, and `/-/reload` on `127.0.0.1:8426` inside its container, or on the host in host
mode, not on `8427`. To scrape `/metrics`, in bridge mode set `vmauth_internal_listen_address: 0.0.0.0` and run the
collector on the `victorialogs` network, where it reaches `http://vmauth:8426/metrics`; the port stays unpublished. In
host mode, set `vmauth_internal_listen_address` to a host address that only trusted collectors reach. With
`vmauth_tls`, the listener serves HTTPS with the vmauth certificate: scrape over `https`, give the collector the
certificate as its CA, and set its TLS server name to a name in the certificate, because `vmauth` is not one.

Before the components, the playbook runs `host_prepare` (limits, sysctl, NTP, the host certificate) and
`container_runtime` (engine config and registry login).

## Settings

| Variable | Default | Description |
| --- | --- | --- |
| `victorialogs_target_hosts` | `victorialogs` | Inventory group or pattern of the play. |
| `victorialogs_deploy_mode` | `containers` | `containers` runs each component with `container_runtime`. `compose` runs them as one Docker Compose project, see [compose_stack](../roles/compose_stack/README.md). |
| `victorialogs_topology` | `single` | Only `single` is implemented. `ha` and `cluster` come in a later release. |
| `victorialogs_components` | `[victorialogs, vmalert, vmauth]` | Components to run. Add `fluentbit` to send the logs of the VictoriaLogs host to the local VictoriaLogs. In containers mode, the playbook skips a component that you remove and leaves its running container alone. In compose mode, `up` removes the services that the list no longer has. |
| `observability_container_runtime` | `docker` | `docker` or `podman`. Compose mode needs Docker. |
| `observability_container_network_mode` | `bridge` | `bridge` puts the containers on the `victorialogs` network and publishes only the vmauth port, and the Fluent Bit port when Fluent Bit runs; see [What runs on a host](#what-runs-on-a-host). `host` runs them in the host network. |
| `observability_tls_cert_source` | `none` | Host certificate for vmauth: `selfsigned`, `content`, `local_file`, or `existing`. See [host_prepare](../roles/host_prepare/README.md). |
| `observability_data_dir` | `/var/lib/observability` | Data root. VictoriaLogs keeps its data in `<root>/victorialogs/data`. |
| `observability_config_dir` | `/etc/observability` | Config root for `vmauth`, `vmalert`, `compose`, and `tls`. |
| `observability_image_registry` | `""` | Registry to log in to. Name a mirror in the image references too, such as `victorialogs_image`. |

The role pages linked in the table above list the rest of the settings.

## Disk space

VictoriaLogs drops its oldest daily partitions when the filesystem that holds its data is more than
`victorialogs_retention_max_disk_usage_percent` (`80`) full. It turns read-only, and stops taking logs, when free space
drops below `victorialogs_min_free_disk_space` (`5GiB`). For retention to free space before ingestion stops, the
space that the percentage leaves free must be larger than the minimum: with the defaults, a volume of at least 25 GiB.
For a smaller volume, lower the percentage or the minimum. VictoriaLogs checks the usage periodically and always keeps
the last two days of data, so a small volume with a high ingestion rate can still fill up. Keep the data on its own
volume.

## Sending logs

Agents send logs to vmauth with the vmauth credentials. `playbooks/log_agents.yml` runs Fluent Bit on the hosts of
the `log_agents` group, or of the group or pattern in `log_agents_target_hosts`; its `victorialogs` output sends every
record to each target in `fluentbit_victorialogs_targets`. See [the `fluentbit` role](../roles/fluentbit/README.md)
for the other settings.

```yaml
# inventory.yml, next to the victorialogs group of the quick start
log_agents:
  hosts:
    app-1: { ansible_host: 10.0.0.21 }
  vars:
    observability_container_runtime: docker
    fluentbit_output: victorialogs
    fluentbit_victorialogs_password: "{{ vault_vmauth_password }}"
    fluentbit_victorialogs_targets:
      - host: 10.0.0.10
        tls: true
        # The self-signed certificate of the VictoriaLogs host, copied to the agent.
        ca_file: /etc/pki/victorialogs/10.0.0.10.crt
```

```bash
ansible-playbook -i inventory.yml --ask-vault-pass qubership.observability.log_agents
```

The agents read `vault_vmauth_password` too, so define it where both groups see it, such as
`group_vars/all/vault.yml` created with `ansible-vault create`, instead of `group_vars/victorialogs/vault.yml`.

With TLS, the agent must trust the vmauth certificate: for the self-signed one, copy
`<observability_config_dir>/tls/<host>.crt` from the VictoriaLogs host to the agent and set `ca_file` to it. `host`
must be a name or address in the certificate: the self-signed one covers `ansible_host` and `inventory_hostname`, see
`host_prepare_tls_san`. Without a certificate source, leave out `tls` and `ca_file`.

Another agent uses the same endpoint. For Fluent Bit without the role, the `http` output looks like this:

```text
[OUTPUT]
    name               http
    match              *
    host               10.0.0.10
    port               8427
    tls                on
    tls.verify         on
    tls.verify_hostname on
    tls.ca_file        /etc/fluent-bit/victorialogs.crt
    http_user          admin
    http_passwd        ${VMAUTH_PASSWORD}
    uri                /insert/jsonline?_stream_fields=stream&_msg_field=log&_time_field=date
    format             json_lines
    json_date_key      date
    json_date_format   iso8601
    compress           gzip
```

## Deploy modes

Both modes run the same containers with the same settings, directories, and networks, so a host can switch modes.
Before you switch, remove the containers of the other mode. Stop them first and give VictoriaLogs time to flush the
logs it received to disk: `docker rm -f` kills it without the flush. With the default names and paths:

```bash
# Before compose mode; add fluentbit to both commands when victorialogs_components lists it
docker stop -t 60 victorialogs vmalert vmauth
docker rm victorialogs vmalert vmauth
# Before containers mode
docker compose -f /etc/observability/compose/victorialogs/compose.yml down -t 60
```

If the inventory changes `victorialogs_container_name`, `vmalert_container_name`, `vmauth_container_name`,
`fluentbit_container_name`, `observability_config_dir`, or `compose_stack_dir`, use the deployed names and path
instead.

Compose mode needs the Docker Compose plugin 2.18.0 or later. Check it with `docker compose version` before you remove
the old containers:

- On Ubuntu, set `container_runtime_install: true` to install Docker and the plugin from the distribution packages,
  or set `compose_stack_install: true` when Docker is already installed.
- On RHEL-like hosts, `container_runtime` does not install Docker. Install `docker-ce` from the Docker repository,
  keep `container_runtime_install: false`, and set `compose_stack_install: true` to install `docker-compose-plugin`
  from the same repository, or install it yourself. On EL8, Ansible cannot install packages, so install
  `docker-compose-plugin` before the run and keep `compose_stack_install: false`.
- With Docker CE on Ubuntu, `compose_stack_install: true` installs `docker-compose-plugin` from the Docker repository
  instead of `docker-compose-v2`, which can pull in the conflicting `docker.io` package.

## Upgrading from the VictoriaLogs playbooks

See [the migration guide](migration.md#victorialogs-playbooks).
