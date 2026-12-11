# Prometheus exporters

`playbooks/exporters.yml` installs Prometheus exporters as systemd services on each host of the `exporters` inventory
group, or of the group or pattern in `exporters_target_hosts`. Each exporter is off until its `*_install` variable is
`true`. `playbooks/graylog.yml` runs the same roles on the Graylog hosts.

| Exporter | Role | Service | Port | Metrics of |
| --- | --- | --- | --- | --- |
| [node_exporter](https://github.com/prometheus/node_exporter) | `node_exporter` | `node_exporter` | `9100` | The host |
| [cAdvisor](https://github.com/google/cadvisor) | `cadvisor` | `cadvisor` | `8282` | The containers of Docker |
| [haproxy_exporter](https://github.com/prometheus/haproxy_exporter) | `haproxy_exporter` | `haproxy_exporter` | `9101` | HAProxy |
| [mongodb_exporter](https://github.com/percona/mongodb_exporter) | `mongodb_exporter` | `mongodb_exporter` | `9216` | MongoDB |
| [elasticsearch_exporter](https://github.com/prometheus-community/elasticsearch_exporter) | `opensearch_exporter` | `elasticsearch_exporter` | `9114` | OpenSearch |

## Quick start

```yaml
# inventory.yml
exporters:
  hosts:
    lb-1:
      ansible_host: 10.0.0.20
  vars:
    node_exporter_install: true
    haproxy_exporter_install: true
```

```bash
ansible-playbook -i inventory.yml qubership.observability.exporters
```

From a checkout, run `ANSIBLE_ROLES_PATH=roles ansible-playbook -i inventory.yml playbooks/exporters.yml`.

The playbook runs `host_prepare` first, which creates the `monitoring_exporters` user that the exporters run as. The
exporters listen on all interfaces without authentication, so limit access to the ports with a firewall.

## How the roles install an exporter

Every role passes its exporter to the shared [`binary_service`](../roles/binary_service/README.md) role:

1. `artifact_fetch` downloads the release archive or binary, and installs the binary in `<role>_host_bin_dir` only when
   it changed. The binary belongs to `root` with mode `0755`, so the service cannot replace it.
2. The role writes `/etc/systemd/system/<service>.service`. Passwords go to `/etc/default/<service>`, which only root
   can read, not to the command line.
3. The role starts and enables the service, and restarts it when the binary, the unit, or the environment file
   changed.

Each role has the same switches:

| Variable | Default | Description |
| --- | --- | --- |
| `<role>_install` | `false` | Install the exporter. |
| `<role>_uninstall` | `false` | When `<role>_install` is `false`, stop the service and remove the binary and the unit. |
| `<role>_keep_custom_config` | `false` | Keep the unit and environment files as they are: install does not write them, and uninstall keeps them. |
| `<role>_version` | see below | Version of the default download URL. |
| `<role>_download_url` | the GitHub release for `linux-amd64` | A full `http://` or `https://` URL, or a path under `observability_artifacts_url`, of a `.tar.gz` archive or a binary. |
| `<role>_checksum` | `""` | Checksum of the download, such as `sha256:<hex>`. |
| `<role>_host_bin_dir` | `/usr/local/bin` | Directory of the binary. |
| `<role>_flags` | see below | Extra command line flags, added after the flags that the role sets. |
| `<role>_system_user`, `<role>_system_group` | `monitoring_exporters` | Account that runs the exporter. |

The flags are written to `ExecStart` as they are: systemd reads `$` and `%` in them, so write `$$` and `%%` for the
literal characters. The account defaults to `host_prepare_exporters_user` and `host_prepare_exporters_group` when the
inventory sets them, and to the old `exporters_system_user` and `exporters_system_group` otherwise.

To download from a mirror, set `observability_artifacts_url` and give `<role>_download_url` as a path under it, such
as `prometheus/node_exporter/v1.13.1/node_exporter-1.13.1.linux-amd64.tar.gz`. The
[`artifact_fetch` reference](../roles/artifact_fetch/README.md) lists the credentials and CA settings of the mirror.

## node_exporter

| Variable | Default | Description |
| --- | --- | --- |
| `node_exporter_version` | `1.13.1` | |
| `node_exporter_listen_port` | `9100` | |
| `node_exporter_telemetry_path` | `/metrics` | |
| `node_exporter_ignored_mount_points` | Docker and system mount points | Regular expression for `--collector.filesystem.mount-points-exclude`. |
| `node_exporter_flags` | `[]` | |

The role also sets `--path.rootfs=/` and turns on the `systemd` collector.

## cAdvisor

| Variable | Default | Description |
| --- | --- | --- |
| `cadvisor_version` | `0.61.1` | Docker 29 needs 0.53.0 or later. |
| `cadvisor_listen_port` | `8282` | |
| `cadvisor_telemetry_path` | `/metrics` | |
| `cadvisor_flags` | `[]` | Such as `["--docker_only=true"]`. |
| `cadvisor_system_user`, `cadvisor_system_group` | `root` | cAdvisor reads the cgroups and the Docker socket. |

A `cadvisor_download_url` archive must hold a file named `cadvisor`. The cAdvisor unit has no sandboxing settings.

## haproxy_exporter

| Variable | Default | Description |
| --- | --- | --- |
| `haproxy_exporter_version` | `0.15.0` | |
| `haproxy_exporter_listen_port` | `9101` | |
| `haproxy_exporter_telemetry_path` | `/metrics` | |
| `haproxy_exporter_scrape_uri` | `unix:/var/lib/haproxy/stats` | The stats socket, or the URL of the CSV stats page, such as `http://localhost:8404/stats;csv`. |
| `haproxy_exporter_timeout` | `5s` | Timeout of a scrape of HAProxy. |
| `haproxy_exporter_ssl_verify` | `true` | Check the certificate of an `https://` stats page against the system trust store. |
| `haproxy_exporter_log_level` | `info` | |
| `haproxy_exporter_flags` | `[]` | |

The exporter account needs read and write access to the stats socket, for example through
`stats socket /var/lib/haproxy/stats mode 660 group monitoring_exporters` in `haproxy.cfg`. The role rejects a scrape
URI with a user or password, because the URI goes to the command line, which every local user can read. The upstream
project is archived, and HAProxy 2.0 and later can serve Prometheus metrics by itself.

## mongodb_exporter

| Variable | Default | Description |
| --- | --- | --- |
| `mongodb_exporter_version` | `0.55.0` | |
| `mongodb_exporter_listen_port` | `9216` | |
| `mongodb_exporter_metrics_path` | `/metrics` | |
| `mongodb_exporter_mongodb_uri` | `mongodb://127.0.0.1:27017/` | The server, without credentials. |
| `mongodb_exporter_username`, `mongodb_exporter_password` | `mongodb_root_username`, `mongodb_root_password` | The account; the role passes it as `MONGODB_USER` and `MONGODB_PASSWORD`. |
| `mongodb_exporter_flags` | `["--collect-all", "--compatible-mode"]` | |

## OpenSearch exporter

The `opensearch_exporter` role runs elasticsearch_exporter, which reads OpenSearch too. The binary and the service
keep the upstream name.

| Variable | Default | Description |
| --- | --- | --- |
| `opensearch_exporter_version` | `1.11.0` | |
| `opensearch_exporter_listen_port` | `9114` | |
| `opensearch_exporter_metrics_path` | `/metrics` | |
| `opensearch_exporter_opensearch_url` | `http://localhost:9200` | The server, without credentials. |
| `opensearch_exporter_username`, `opensearch_exporter_password` | `opensearch_admin_username`, `opensearch_admin_password` | The account; the role passes it as `ES_USERNAME` and `ES_PASSWORD`. |
| `opensearch_exporter_flags` | `["--es.indices"]` | |

## Remove an exporter

Set `<role>_install: false` and `<role>_uninstall: true`, and run the playbook again:

```bash
ansible-playbook -i inventory.yml qubership.observability.exporters \
  -e node_exporter_install=false -e node_exporter_uninstall=true
```

Renamed variables from the earlier installers are listed in [the migration guide](migration.md#renamed-variables).
