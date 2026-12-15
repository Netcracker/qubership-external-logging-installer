# Migration guide

The collection replaces four installers: this repository's earlier playbook (Q), the internal logging installer (L),
the internal VictoriaLogs playbooks (V), and the internal monitoring installer (M). Its roles take new variable names,
and still read the old ones for two minor releases after the release that renamed them.

When the inventory sets an old name, `host_prepare` prints one warning that lists each old name with its new one.
Rename the variables where they are set, such as the inventory or extra vars. While `playbooks/graylog.yml` uses an
inventory, keep the old names there too: the Graylog roles still read them.

## VictoriaLogs playbooks

`playbooks/victorialogs.yml` replaces `vl-individual.yaml` and `vl-compose.yaml`. Set `victorialogs_deploy_mode` to
`containers` for the first or `compose` for the second.

Before the first run on a host that the VictoriaLogs playbooks installed:

1. Keep the data. The new default storage directory is `/var/lib/observability/victorialogs/data`. An inventory that
   sets `vlsingle_data_dir` or `vl_stack_data_dir` keeps its directory: `vl_stack_data_dir` maps to
   `<vl_stack_data_dir>/vlsingle/data`. Otherwise set `victorialogs_storage_dir` to the old directory:
   `/var/lib/vl/vlsingle/data` after `vl-compose.yaml`, or `/var/lib/vlsingle/data` after `vl-individual.yaml`. The
   `victorialogs` role stops when it finds data in one of these default paths outside `victorialogs_storage_dir`.
2. Keep the retention. The default period is `30d`, and `vl-individual.yaml` kept 12 months. A shorter period deletes
   the older data when VictoriaLogs starts, so set `victorialogs_retention_period: "12"` if you rely on that data.
   VictoriaLogs also drops the oldest partitions when the storage volume is more than 80% full, which
   `vl-compose.yaml` did and `vl-individual.yaml` did not. Raise `victorialogs_retention_max_disk_usage_percent` to
   keep data on a fuller volume. An absolute limit in `vlsingle_extra_args`, `-retention.maxDiskSpaceUsageBytes`,
   replaces the percentage: VictoriaLogs rejects both, so the role leaves the percentage out.
3. Set `vmauth_password`. The old default user `admin` with password `admin` is gone; the role stops without a
   password. Set a new password and give it to the agents at the cutover. Keep `admin` only while the port is
   reachable from trusted clients alone, and change it soon after.
4. Keep HTTPS. The VictoriaLogs playbooks defaulted to a self-signed certificate; the collection defaults to none.
   To keep the certificate that the agents trust, point vmauth at the old pair:

   ```yaml
   vmauth_tls: true
   vmauth_tls_cert_file: /var/lib/vl/nginx/ssl/{{ ansible_host }}.crt
   vmauth_tls_key_file: /var/lib/vl/nginx/ssl/{{ ansible_host }}.pem
   ```

   Use the old `global_data_dir` instead of `/var/lib/vl` if the inventory changed it. With
   `observability_tls_cert_source: selfsigned` or another source, vmauth gets a new certificate: give it to the agents
   and check that they connect before the next step.
5. Check the image versions. The roles pass flags that older images reject at startup, such as
   `-retention.maxDiskUsagePercent` and `-maxQueueDuration`, and the inventory may still pin an old version with
   `vlsingle_version`, `vmalert_version`, `vmauth_version`, or a tagged image name. Remove those pins to run the
   versions the collection is tested with, or check that each pinned version has every flag in the role defaults.
   For compose mode, also check that `docker compose version` reports 2.18.0 or later. Do this before the next
   step, so the new containers start where the old ones stop.
6. Remove the old containers, because the new ones use the same ports. Stop them first and give `vlsingle` time to
   flush the logs it received to disk: `rm -f` kills it without the flush.

   ```bash
   # After vl-compose.yaml
   docker compose -f /opt/vl/docker-compose.yml down -t 60
   # After vl-individual.yaml
   docker stop -t 60 vlsingle vmalert vmauth nginx-proxy
   docker rm vlsingle vmalert vmauth nginx-proxy
   # After vl-compose.yaml on Podman, as the user that ran the containers
   podman-compose -f /opt/vl/docker-compose.yml down -t 60
   # After vl-individual.yaml on Podman, as the user that ran the containers
   podman stop -t 60 vlsingle vmalert vmauth nginx-proxy
   podman rm vlsingle vmalert vmauth nginx-proxy
   ```

   On Podman, deploy in containers mode: compose mode needs Docker. Containers mode uses the same storage settings.

   Check with `docker ps` or `podman ps` that no old container is left: a running `vlsingle` keeps the lock on the
   data directory, and the new VictoriaLogs cannot start.

What changes for clients:

- Agents and users connect to vmauth on port `8427` instead of nginx on `80` and `443`. vmauth serves HTTPS on `8427`
  when a certificate source is set. The URL paths stay the same, such as `/insert/jsonline` and `/select/vmui/`.
- VictoriaLogs and vmalert publish no ports in bridge mode. Set `victorialogs_publish_port: true` and
  `victorialogs_listen_address: 0.0.0.0` for direct access from other hosts, and the same for vmalert.
- vmauth serves `/health`, `/metrics`, and `/-/reload` on `127.0.0.1:8426` instead of its proxy port. See
  [What runs on a host](victorialogs.md#what-runs-on-a-host) for how a collector scrapes `/metrics`.
- The containers are named `victorialogs`, `vmalert`, and `vmauth`, and join the `victorialogs` network. A custom
  `vmauth_config` or `vmalert_datasource_url` that points to `http://vlsingle:9428` needs the new backend address:
  `http://victorialogs:9428` in bridge mode, and `http://<victorialogs_listen_address>:<victorialogs_port>` in host mode
  (`observability_container_network_mode: host` or the old `vlsingle_network_mode: host`), such as
  `http://127.0.0.1:9428`.
- vmalert sends no alerts unless `vmalert_notifier_url` is set. It used to point at a nonexistent
  `http://alertmanager:9093`.

Variables that keep their names but change their meaning:

- `vmalert_image` and `vmauth_image` take a full image reference, registry included. A value without a tag, as
  `vl-individual.yaml` used with `vmalert_version` and `vmauth_version`, still gets that version and `vl_registry`.
- `vmauth_config_dir` is the directory of `auth.yml` on the host. In `vl-individual.yaml` it was the directory inside
  the container, and `vmauth_config_host_dir` was the host one. Remove `vmauth_config_dir` from the inventory, or the
  config moves to that path on the host.
- `vl_network_name` maps to `victorialogs_network`, which vmalert and vmauth also follow.

Fluent Bit of `vl-compose.yaml` becomes the `fluentbit` component: add it to `victorialogs_components`, and it sends
the logs of the host to the local VictoriaLogs. To run it on other hosts, use `playbooks/log_agents.yml`; see
[Sending logs](victorialogs.md#sending-logs). Step 6 removes the old `fluentbit` container with the compose project.

Not in this release:

- nginx in the VictoriaLogs stack, and the `*_enabled` switches; use `victorialogs_components` to choose components.
- Compose mode on Podman. Podman hosts run in containers mode.
- The exporters of `vl-individual.yaml`. Run `playbooks/exporters.yml` on those hosts instead; see
  [Exporters](#exporters).

## Graylog playbook

`playbooks/graylog.yml` no longer runs the `common` and `prepare_environment` roles, and the collection no longer
ships them or the `keepalived` role. A playbook of your own that names one of them fails. The Graylog playbook checks
the host with the `graylog` role's `preflight` tasks, then sets up the host with `host_prepare` and Docker with
`container_runtime`. The data stays in `graylog_volume`, which still defaults to `/var/lib`; `observability_data_dir`
sets it when `graylog_volume` is not set. What changes on an upgrade:

- The playbook no longer configures keepalived. A host that runs keepalived keeps its config and check script, and
  keepalived keeps running. Manage or remove it outside the playbook; the `keepalived_*`, `observability_vip`, and
  `observability_vip_interface` settings have no effect.
- MongoDB, OpenSearch, Graylog, nginx, and graylog-auth-proxy run through `container_runtime`. A run no longer
  recreates every container: it leaves a container with an unchanged definition alone, and restarts it when a config
  file, certificate, or plugin that it reads changes. The first run after the upgrade can recreate each container once.
  The containers keep their names, ports, volumes, and the `logging` network.
- `docker_registry` still goes in front of every image of the stack. An empty value now means no registry, as `0` did;
  before, it produced image names such as `/mongo:5.0.33`. Images are pulled when the container is created, after the
  registry login, so a registry with both `docker_registry_validate_certs` and credentials works now.
- MongoDB starts with authentication from the first run. On an empty data directory, the image creates the admin user
  from `mongodb_root_username` and `mongodb_root_password`. The playbook no longer starts MongoDB without
  authentication to create that user, so a database without an admin user stops the run: create the user in the
  `admin` database first.
- The `certificates` archive is unpacked into a new private directory on the controller for each run, which the
  playbook removes at the end, instead of into `/tmp`. Every role takes its TLS files from that archive when
  `certificates` is set, from `ssl_module_files_path` otherwise, and from `/tmp` on the controller when neither is
  set. Before, nginx preferred `ssl_module_files_path` over the archive. The roles no longer copy the files into their
  own `files` directory in the collection.
- A run removes an installed default plugin only when the plugins it downloads do not bring back the same file, so
  Graylog no longer restarts on every run that uses `plugins`. A null `raw_artifacts_registry_ca_cert_file` counts as
  unset for the plugin downloads.
- `daemon.json` is rewritten only when its content changes, and Docker restarts only then, instead of on every run.
  The first run after the upgrade restarts Docker once, because the file changes format. The playbook no longer keeps
  `daemon_json_<date>.tgz` backups. Settings of CentOS 7 are gone: `change_docker_network_allowed`,
  `docker_bridge0_*`, `docker_pids_limit`, and `docker_threads_*`. To keep Docker on an existing `bridge0`, set
  `container_runtime_docker_daemon_options: {bridge: bridge0}`; the playbook does not create the interface.
- The data directory no longer gets mode `0777`. An existing directory keeps its mode: the earlier playbook set
  `/var/lib` itself to `0777` when `graylog_volume` was not set, so restore it with `chmod 755 /var/lib`.
- `processbuffer_processors` and `outputbuffer_processors` default to half the CPUs, as before, but a value in the
  inventory now takes effect instead of being replaced.
- The exporters user is created on every host, also when no exporter is on.
- The run warns when the OS is not supported and lists old variable names that a later release removes. See the
  [`host_prepare` reference](../roles/host_prepare/README.md).
- The run stops when it finds `graylog/config/graylog.conf` under `/var/lib` or `/srv/docker/graylog` and the data
  directory is set to another path. It does not look anywhere else. If your data is in another directory, keep
  `graylog_volume` set to it. Otherwise the stack can start with empty data.

The `graylog_configuration` role no longer manages content packs. What you lose on an upgrade:

- The "Sources by Service" and "Kubernetes Events" dashboards of the "Qubership dashboard" content pack. A run no
  longer installs, reinstalls, or removes them, also with `content_deploy_policy: force-update`. An existing
  installation keeps the dashboards and the content pack in Graylog; a new one gets no dashboards. Build dashboards in
  Graylog, or upload a content pack through **System > Content Packs**. The `operator` and `auditViewer` roles still
  get read access to a dashboard titled "Sources" or "Kubernetes Events" when Graylog has one.
- `content_pack_paths`. The playbook no longer downloads that archive into `/tmp/downloaded-logging-packs` and
  `/tmp/logging-packs` on the controller, and no longer installs the content packs, saved searches, and OpenSearch
  requests that it held. The saved searches that the collection ships still install.
- `graylog_dashboard_id`, which named the content pack to install. It has no effect.

## Exporters

`playbooks/exporters.yml` replaces the exporter roles of the monitoring installer, and `playbooks/graylog.yml` keeps
running them on the Graylog hosts. The services, binaries, and ports keep their names, so an upgrade replaces each
exporter in place. The first run after the upgrade restarts every exporter, because the binary and the unit change:

- Each exporter is a newer release. cAdvisor 0.49.2 collected no container metrics on Docker 29.
- The binary belongs to `root` with mode `0755` instead of the service account, so a service can no longer replace its
  own binary. cAdvisor runs as `root`, so before, the exporters account could change what root ran.
- mongodb_exporter and the OpenSearch exporter get their passwords from `/etc/default/<service>`, which only root can
  read, instead of from the command line in the unit, which every user can read. A password with `%`, `@`, or `:`
  works now.
- `mongodb_exporter_listen_port`, `mongodb_exporter_metrics_path`, `opensearch_exporter_listen_port`,
  `opensearch_exporter_metrics_path`, and `cadvisor_telemetry_path` now take effect. Before, the exporters used their
  built-in defaults, which equal the role defaults.
- node_exporter, mongodb_exporter, and the OpenSearch exporter can be removed with `<role>_uninstall`.
- A download from `observability_artifacts_url`, or the old `raw_artifacts_registry`, checks the server certificate in
  `playbooks/exporters.yml`. Only `playbooks/graylog.yml`, through the `graylog` role, still defaults
  `raw_artifacts_registry_validate_certs` to `false`. The
  [`artifact_fetch` reference](../roles/artifact_fetch/README.md) lists the settings for a private CA.

`playbooks/exporters.yml` does not copy `raw_artifacts_registry_ca_cert_file` from the controller, as the removed
`common` role did. Put the CA file on the host and set `observability_artifacts_ca_file` to its path.

## Renamed variables

`vl_registry` still prefixes the images of all three VictoriaLogs components. Its replacement is the registry inside
each image reference: `victorialogs_image`, `vmalert_image`, and `vmauth_image`. Do not combine `vl_registry` with a
new name that already names a registry: the reference would hold two registries.

### artifact_fetch

| Old name | New name | Used by |
| --- | --- | --- |
| `raw_artifacts_registry` | `observability_artifacts_url` | Q, L, V, M |
| `raw_artifacts_registry_username` | `observability_artifacts_username` | Q, L, M |
| `raw_artifacts_registry_password` | `observability_artifacts_password` | Q, L, M |
| `raw_artifacts_registry_validate_certs` | `observability_artifacts_validate_certs` | Q, L, M |
| `raw_artifacts_registry_ca_cert_file` | `observability_artifacts_ca_file` (full path on the host) | Q, L, M |

### cadvisor

| Old name | New name | Used by |
| --- | --- | --- |
| `cadvisor_binary` | `cadvisor_download_url` | Q, L |
| `cadvisor_custom_binary` | `cadvisor_download_url` | Q, L |
| `cadvisor_tarball` | `cadvisor_download_url`; an archive must hold a file named `cadvisor` | M |
| `cadvisor_custom_tarball` | `cadvisor_download_url` | M |
| `cadvisor_runtime_optionts` | `cadvisor_flags` | Q, L, M |

### container_runtime

| Old name | New name | Used by |
| --- | --- | --- |
| `configure_docker` | `container_runtime_docker_configure` | Q, L, V |
| `docker_additional_options` | `container_runtime_docker_daemon_options` | M |
| `docker_registry` | `observability_image_registry` | Q, L, M |
| `docker_registry_validate_certs` | `container_runtime_registry_validate_certs` | Q, L, M |
| `docker_registry_ca_cert_file` | `container_runtime_registry_ca_file` (full path on the host) | Q, L, M |
| `docker_registry_username` | `container_runtime_registry_username` | Q, L, M |
| `docker_registry_password` | `container_runtime_registry_password` | Q, L, M |
| `docker_container_timeout` | `container_runtime_container_timeout` | Q, L, V, M |
| `vl_container_runtime` | `observability_container_runtime` | V |

### fluentbit

`playbooks/log_agents.yml` replaces the `fluentbit` role of the monitoring installer. The Fluent Bit of the Graylog
stack keeps its container, network, and directories.

| Old name | New name | Used by |
| --- | --- | --- |
| `fluentbit_custom_image` | `fluentbit_image`; a reference that names a registry is used as given, without `docker_registry` | M |
| `fluentbit_version` | `fluentbit_image`; the old name still sets the tag of the default image | V |
| `fluentbit_config_host_path` | `fluentbit_config_dir` | M |
| `fluentbit_storage_host_path` | `fluentbit_data_dir` | M |
| `fluentbit_http_host`, `fluentbit_http_port` | `fluentbit_victorialogs_targets`, as `[{host: <host>, port: <port>}]`; `vlsingle` on a VictoriaLogs host means the local VictoriaLogs | V |
| `fluentbit_http_match` | `fluentbit_victorialogs_match` | V |
| `fluentbit_http_uri` | `fluentbit_victorialogs_uri` | V |
| `fluentbit_http_compress` | `fluentbit_victorialogs_compress` | V |
| `fluentbit_http_workers` | `fluentbit_victorialogs_workers` | V |
| `fluentbit_http_keepalive` | `fluentbit_victorialogs_keepalive` | V |
| `fluentbit_http_keepalive_idle_timeout` | `fluentbit_victorialogs_keepalive_idle_timeout` | V |
| `fluentbit_http_keepalive_max_recycle` | `fluentbit_victorialogs_keepalive_max_recycle` | V |
| `fluentbit_http_retry_limit` | `fluentbit_victorialogs_retry_limit` | V |

`fluentbit_http_format` and `fluentbit_http_json_date_key` are gone: the output always sends JSON lines with the
`date` field. `fluentbit_uid` and `fluentbit_gid` are unset by default; set them for an image that does not run as
root, and the role gives them the directories, the config files, and the existing read positions in `db`.
`fluentbit_total_limit_size` has no effect.

`docker_registry` and `vl_registry` prefix only a `fluentbit_image` that names no registry, such as
`fluent/fluent-bit:5.2.1`. A reference whose first part has a dot, a port, or is `localhost`, such as
`registry.example.com/ops/fluent-bit:5.2.1`, is used as given. So a full reference in `fluentbit_custom_image` keeps
its repository when you rename it to `fluentbit_image`, also with `docker_registry` in the same inventory. To pull it
through `docker_registry` instead, write that registry into the reference.
`fluentbit_tls_key_passwd` takes the password of the key; it used to be rendered as a path in the certificate
directory, which Fluent Bit read as the password.

Fluent Bit no longer mounts the Docker socket. A `docker_events` input in `fluentbit_custom_input_conf` needs it:
before you upgrade, add the mount back with
`fluentbit_extra_volumes: ["/var/run/docker.sock:/var/run/docker.sock:ro"]`.

In the Graylog stack, a `fluentbit_image` without a tag still runs the `latest` tag, as before. Set `fluentbit_version`
or a tag in `fluentbit_image` to pin it.

### fluentd

`playbooks/log_agents.yml` replaces the `fluentd` role of the monitoring installer. The Fluentd of the Graylog stack
keeps its container, network, and directories.

A playbook that calls the `fluentd` role directly, not through `playbooks/graylog.yml`, must set `fluentd_stack` to
`graylog` before you upgrade. Without it, the role starts a second container named `fluentd` on the ports of
`graylog_fluentd_1`. Fluentd publishes its ports on `fluentd_listen_address`, `0.0.0.0` by default, and no longer on the
default address of the Docker daemon. If `/etc/docker/daemon.json` sets `ip`, set `fluentd_listen_address` to that
address before you upgrade.

| Old name | New name | Used by |
| --- | --- | --- |
| `fluentd_custom_image` | `fluentd_image`; a reference that names a registry is used as given, without `docker_registry` | M |
| `fluentd_config_host_path` | `fluentd_config_dir`, which is `<fluentd_config_host_path>/conf.d` | M |
| `fluentd_storage_host_path` | `fluentd_data_dir` | M |

A host of the monitoring installer keeps its read positions in `<fluentd_storage_host_path>/pos`, which is
`/var/lib/fluentd/pos` by default. An inventory that sets `fluentd_storage_host_path` keeps that directory. Otherwise,
set `fluentd_data_dir: /var/lib/fluentd` before you upgrade, or Fluentd reads every log file again from the start. The
monitoring installer mounted `ssl_data_host_path` as the certificate directory; now it is `fluentd_certs_dir`. An
uninstall removes `fluentd_certs_dir` only when it is inside `fluentd_data_dir`. Records that applications send with
`netcracker.` tags need `fluentd_match: "{parsed.**,qubership.**,netcracker.**,systemd,output_tag}"`. Fluentd publishes
the forward and monitor ports on `24224` and `24220` instead of random host ports, and joins no `fluentd` network.

The default image is `ghcr.io/netcracker/qubership-fluentd:1.20.1-1` instead of the `main` tag. `docker_registry`
still prefixes the default image as a whole, such as `<docker_registry>/ghcr.io/netcracker/qubership-fluentd:1.20.1-1`,
and a `fluentd_image` that names no registry. A `fluentd_image` whose first part has a dot, a port, or is `localhost`
is used as given.

`fluentd_uid` and `fluentd_gid` are unset by default: the image runs as root. For an image that runs as another user,
set them to its user and group before you upgrade, or Fluentd cannot read its config and position files. The role does
not change the owner of existing position files, so run `chown -R <uid>:<gid> <fluentd_data_dir>/pos` once.
`fluentd_tls_version` is gone; it had no effect, and the connection uses TLS 1.2. The other `fluentd_tls_*` settings now
work as named: before, Fluentd read `false` as true, so it skipped the check of the Graylog certificate, and it failed
to connect without a client certificate. Fluentd now checks the Graylog certificate, so check before you upgrade that
the image trusts the CA that signed it. For a CA that the image does not trust, put the CA certificate in
`fluentd_certs_dir` and set `fluentd_tls_ca_file` to its filename.

### graylog_auth_proxy

The role reads the session, CORS, and technical user settings of the internal logging installer under new names.
Their defaults are the defaults of graylog-auth-proxy, so an inventory without them keeps the same behavior. The
first run after the upgrade restarts graylog-auth-proxy once, because its config file gets the new keys.

The role does not read `domain`: the name is too common in inventories. Set `graylog_auth_proxy_domain` instead.

| Old name | New name | Used by |
| --- | --- | --- |
| `domain` | `graylog_auth_proxy_domain`; the old name is not read | L |
| `access_control_max_age` | `graylog_auth_proxy_access_control_max_age` | L |
| `cookie_max_age` | `graylog_auth_proxy_cookie_max_age` | L |
| `cookie_expires_hours` | `graylog_auth_proxy_cookie_expires_hours` | L |
| `session_expiration_time` | `graylog_auth_proxy_session_expiration_time` | L |
| `technical_users_basic_auth` | `graylog_auth_proxy_technical_users_basic_auth` | L |
| `technical_users_static_tokens` | `graylog_auth_proxy_technical_users_static_tokens` | L |
| `technical_users_roles` | `graylog_auth_proxy_technical_users_roles` | L |

### haproxy_exporter

The role runs haproxy_exporter 0.15.0 instead of 0.12.0. `haproxy_exporter_flags` now holds only extra flags: the role
sets the listen address, telemetry path, scrape URI, timeout, and log level from their own variables. An inventory
that sets `haproxy_exporter_flags` to the full list of the monitoring installer must remove those flags, or the
exporter fails on a repeated flag.

`haproxy_exporter_ssl_verify` defaults to `true` instead of `false`. An `https://` stats page with a certificate that
the host does not trust needs its CA in the system trust store, or `haproxy_exporter_ssl_verify: false`. The role stops
when `haproxy_exporter_scrape_uri` holds a user or password; use the stats socket instead.

| Old name | New name | Used by |
| --- | --- | --- |
| `haproxy_exporter_tarball` | `haproxy_exporter_download_url` | M |
| `haproxy_exporter_custom_tarball` | `haproxy_exporter_download_url` | M |

### host_prepare

| Old name | New name | Used by |
| --- | --- | --- |
| `exporters_system_user` | `host_prepare_exporters_user` | Q, L, V, M |
| `exporters_system_group` | `host_prepare_exporters_group` | Q, L, V, M |
| `ntp_server` | `host_prepare_ntp_servers` | Q, L, V |
| `chrony_ntp_servers` | `host_prepare_ntp_servers` | M |
| `global_data_dir` | `observability_data_dir` | V |
| `graylog_volume` | `observability_data_dir` | Q, L |
| `graylog_default_volume` | `observability_data_dir` | Q, L |
| `global_ssl_cert_source` | `observability_tls_cert_source` | V |
| `global_ssl_cert_content` | `host_prepare_tls_cert_content` | V |
| `global_ssl_key_content` | `host_prepare_tls_key_content` | V |
| `global_ssl_cert_file` | `host_prepare_tls_cert_file` | V |
| `global_ssl_key_file` | `host_prepare_tls_key_file` | V |

### keepalived

The collection has no keepalived role. `keepalived_virtual_ip_address`, `keepalived_network_interface`, and their
replacements `observability_vip` and `observability_vip_interface` have no effect.

### mongodb_exporter

The role passes the MongoDB account as `MONGODB_USER` and `MONGODB_PASSWORD` and the server as
`mongodb_exporter_mongodb_uri`. An inventory that adds its own `--mongodb.uri` to `mongodb_exporter_flags` must set
`mongodb_exporter_mongodb_uri` instead.

| Old name | New name | Used by |
| --- | --- | --- |
| `mongodb_exporter_tarball` | `mongodb_exporter_download_url` | Q, L |
| `mongodb_exporter_custom_tarball` | `mongodb_exporter_download_url` | Q, L |

### node_exporter

`node_exporter_ignored_mount_points` now sets `--collector.filesystem.mount-points-exclude`, which replaced the
deprecated `--collector.filesystem.ignored-mount-points`.

| Old name | New name | Used by |
| --- | --- | --- |
| `node_exporter_tarball` | `node_exporter_download_url` | Q, L, M |
| `node_exporter_custom_tarball` | `node_exporter_download_url` | Q, L, M |

### opensearch_exporter

| Old name | New name | Used by |
| --- | --- | --- |
| `elasticsearch_exporter_install` | `opensearch_exporter_install` | Q, L |
| `elasticsearch_exporter_tarball` | `opensearch_exporter_download_url` | Q, L |
| `elasticsearch_exporter_custom_tarball` | `opensearch_exporter_download_url` | Q, L |
| `elasticsearch_exporter_host_bin_dir` | `opensearch_exporter_host_bin_dir` | Q, L |
| `elasticsearch_exporter_listen_port` | `opensearch_exporter_listen_port` | Q, L |
| `elasticsearch_exporter_metrics_path` | `opensearch_exporter_metrics_path` | Q, L |
| `elasticsearch_exporter_schema` | `opensearch_exporter_opensearch_url`, which is `<schema>://<url>` | Q, L |
| `elasticsearch_exporter_url` | `opensearch_exporter_opensearch_url` | Q, L |
| `elasticsearch_exporter_admin_username` | `opensearch_exporter_username` | Q, L |
| `elasticsearch_exporter_admin_password` | `opensearch_exporter_password` | Q, L |
| `elasticsearch_exporter_flags` | `opensearch_exporter_flags` | Q, L |

### victorialogs

| Old name | New name | Used by |
| --- | --- | --- |
| `vl_registry` | `victorialogs_image` | V |
| `vlsingle_image` | `victorialogs_image` | V |
| `vlsingle_version` | `victorialogs_image`, as a full reference: `v1.54.0` becomes `docker.io/victoriametrics/victoria-logs:v1.54.0` | V |
| `vlsingle_container_name` | `victorialogs_container_name` | V |
| `vlsingle_network_mode` | `observability_container_network_mode` | V |
| `vl_network_name` | `victorialogs_network` | V |
| `vlsingle_http_port` | `victorialogs_port` | V |
| `vlsingle_data_dir` | `victorialogs_storage_dir` | V |
| `vl_stack_data_dir` | `victorialogs_storage_dir`, with `/vlsingle/data` appended: `/srv/logging` becomes `/srv/logging/vlsingle/data` | V |
| `vlsingle_retention_period` | `victorialogs_retention_period` | V |
| `vlsingle_min_free_disk_space_bytes` | `victorialogs_min_free_disk_space` | V |
| `vlsingle_max_concurrent_inserts` | `victorialogs_max_concurrent_inserts` | V |
| `vlsingle_insert_max_queue_duration` | `victorialogs_insert_max_queue_duration` | V |
| `vlsingle_search_max_queue_duration` | `victorialogs_search_max_queue_duration` | V |
| `vlsingle_extra_args` | `victorialogs_extra_args` | V |
| `vlsingle_env` | `victorialogs_env` | V |

### vmalert

| Old name | New name | Used by |
| --- | --- | --- |
| `vmalert_version` | `vmalert_image`, as a full reference: `v1.156.0` becomes `docker.io/victoriametrics/vmalert:v1.156.0` | V |
| `vmalert_http_port` | `vmalert_port` | V |
| `vmalert_rules_host_dir` | `vmalert_config_dir` | V |
| `vmalert_rules` | `vmalert_rule_groups` | V, see below |

`vmalert_rules` keeps working and needs no change. Its items wrap the groups in a `groups` list, and
`vmalert_rule_groups` lists the groups themselves, so a renamed list must drop that level: move the items of each
`groups` list up into `vmalert_rule_groups`.

### vmauth

| Old name | New name | Used by |
| --- | --- | --- |
| `vmauth_version` | `vmauth_image`, as a full reference: `v1.156.0` becomes `docker.io/victoriametrics/vmauth:v1.156.0` | V |
| `vmauth_http_port` | `vmauth_port` | V |
| `vmauth_config_host_dir` | `vmauth_config_dir` | V |
| `global_enable_ssl` | `vmauth_tls` | V |
