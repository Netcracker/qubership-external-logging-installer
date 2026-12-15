# Changelog

<!-- Each version repeats the Keep a Changelog sections, so headings repeat under different versions only. -->
<!-- markdownlint-configure-file { "MD024": { "siblings_only": true } } -->

All notable changes to this project are documented in this file. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- `vmauth_sso_match_claims` limits the single sign-on of vmauth to users with given roles, groups, or other token
  claims. Without it, every user who can log in to the client still gets the UI. `vmauth_sso_scopes` sets the scopes
  that vmauth requests. See `docs/victorialogs.md` for the Keycloak setup and examples.
- `vmauth_sso_auth_params` adds parameters to the login request of the single sign-on, such as `kc_idp_hint`, and
  `vmauth_sso_default_redirect_url` sets the page after a login from an unsafe address.
- `graylog_config_root_timezone` sets the time zone of the Graylog root user. The default stays UTC.
- graylog-auth-proxy takes `graylog_auth_proxy_domain` for CORS, session and cookie lifetimes, and technical users
  that log in with Basic authentication or a static bearer token (`graylog_auth_proxy_technical_users_*`). The
  defaults keep the earlier behavior.
- `docs/victorialogs.md` describes how to combine authentication methods, such as Keycloak for the UI and a write-only
  user or token for log agents.

### Changed

- MongoDB, OpenSearch, Graylog, nginx, and graylog-auth-proxy run through `container_runtime`. A run restarts a
  container only when its definition or a file that it reads changes, instead of recreating every container, so a
  second run of `playbooks/graylog.yml` reports no changes.
- MongoDB starts with authentication from the first run, and the image creates the admin user on an empty data
  directory. A database without the admin user stops the run instead of getting one through a run without
  authentication.
- The `certificates` archive is unpacked into a new private directory on the controller for each run instead of
  `/tmp`. nginx now takes its TLS files from the archive before `ssl_module_files_path`, as Graylog and
  graylog-auth-proxy do.
- The collection needs community.crypto 2.19.1, community.docker 5.0.6, and community.general 11.1.2 or later.

### Removed

- Content packs. `graylog_configuration` no longer installs the "Sources by Service" and "Kubernetes Events"
  dashboards or the archive from `content_pack_paths`; `content_pack_paths` and `graylog_dashboard_id` have no
  effect. Existing dashboards stay in Graylog. See `docs/migration.md`.
- The `common`, `prepare_environment`, and `keepalived` roles. `playbooks/graylog.yml` stopped using them in 0.30.0;
  the `keepalived_*`, `observability_vip`, and `observability_vip_interface` settings have no effect.

### Fixed

- An empty `docker_registry` no longer produces image names such as `/mongo:5.0.33`.
- Images pull from a registry with both `docker_registry_validate_certs` and credentials set; before, no pull task ran.
- A null `raw_artifacts_registry_ca_cert_file` no longer breaks the Graylog plugin downloads.
- Graylog no longer restarts on every run that downloads plugins, and the OpenSearch security salt stays the same
  between runs.

### Security

- The `fluentbit` role no longer passes the custom configs to a cleanup task whose results could show them, with their
  credentials, in the Ansible output.

## [0.30.0] - 2026-12-11

### Added

- `victorialogs_topology` sets how `playbooks/victorialogs.yml` lays out VictoriaLogs: `single`, the default; `ha`, a
  full copy of the logs on every host of the group; or `cluster`, with storage, insert, and select nodes taken from
  inventory groups. vmauth routes inserts and queries to the nodes. See `docs/victorialogs.md`.
- With `vmauth_sso_enabled`, vmauth logs users in to the VictoriaLogs UI through Keycloak or another OpenID Connect
  provider. Log agents still log in with the password of the default user. `vmauth_sso_ca_file` adds a private CA for
  the provider.
- `playbooks/log_agents.yml` runs Fluentd too when `fluentd_install` is true. The `fluentd` role has three outputs,
  chosen with `fluentd_output`: `graylog`, `victorialogs`, and `custom`. `fluentd_match` sets the tags that reach the
  output, and `fluentd_uninstall` removes Fluentd. It runs on Docker or Podman, in bridge or host network mode.
- `playbooks/exporters.yml` installs node_exporter, cAdvisor, haproxy_exporter, mongodb_exporter, and the OpenSearch
  exporter on the `exporters` inventory group. See `docs/exporters.md`.
- The `haproxy_exporter` role, ported from the monitoring installer, reads the HAProxy stats socket or stats page. It
  checks the certificate of an `https://` stats page by default, and rejects a scrape URI with a user or password.
- Every exporter role has `<role>_uninstall`, `<role>_keep_custom_config`, `<role>_version`, `<role>_download_url`,
  and `<role>_checksum`. The exporters install through the new `binary_service` role, which restarts a service only
  when its binary, unit, or environment file changed.

### Changed

- The default Fluentd image is `ghcr.io/netcracker/qubership-fluentd:1.20.1-1` instead of the `main` tag. A
  `fluentd_image` that names a registry is used as given, without `docker_registry`. See `docs/migration.md`.
- The exporters run newer releases: node_exporter 1.13.1, cAdvisor 0.61.1, mongodb_exporter 0.55.0, and
  elasticsearch_exporter 1.11.0. Renovate updates them.
- The `opensearch_exporter` variables start with `opensearch_exporter_`. The `elasticsearch_exporter_*` names still
  work, and `cadvisor_runtime_optionts` is now `cadvisor_flags`. See `docs/migration.md`.

### Fixed

- The Fluentd graylog output with `fluentd_tls_enabled` failed to connect without a client certificate, and with one it
  skipped the check of the Graylog certificate: it passed `false` as a string, which Ruby reads as true.
  `fluentd_tls_version`, which had no effect, is removed.
- A run without changes no longer recreates Fluentd, and a changed config file now recreates it. It no longer creates
  `/etc/docker/daemon.json` and `/var/run/fluentd/fluentd.pid` as directories on hosts that lack them.
- cAdvisor collected no per-container metrics on Docker 29, which rejects the Docker API version of cAdvisor 0.49.2.
- The listen port and metrics path settings of mongodb_exporter and the OpenSearch exporter, and
  `cadvisor_telemetry_path`, had no effect. The exporters now use them.
- Exporter downloads used fixed paths in `/tmp`, so a partial file from a failed run could be installed. Each run now
  downloads into a new directory.
- `playbooks/graylog.yml` failed in the `common` role when no exporter was on, or when the inventory turned on only
  `opensearch_exporter_install` or `haproxy_exporter_install`: the role checked install flags that nothing defined.

### Security

- mongodb_exporter and the OpenSearch exporter read their passwords from `/etc/default/<service>`, which only root can
  read. The passwords used to be on the command line in the systemd unit, which every user can read.
- Exporter binaries belong to `root` instead of the exporters user. That user could replace the cAdvisor binary, which
  runs as root.

## [0.29.0] - 2026-12-07

### Added

- The repository is an Ansible collection, `qubership.observability`. Install it with `ansible-galaxy collection
  install` and run `qubership.observability.graylog`.
- `playbooks/graylog.yml` deploys the Graylog stack on the `graylog` inventory group. Set `graylog_target_hosts` to
  target another group.
- A Molecule scenario, `graylog_stack`, deploys the playbook into a container and checks Graylog, the exporters, and
  the stack containers.
- `graylog_password_secret` sets the Graylog `password_secret`.
- Four shared roles that later stages build the Graylog and VictoriaLogs stacks on. The Graylog roles do not use them
  yet, so an install runs the same tasks as before:
  - `container_runtime` configures Docker or Podman. Other roles call `tasks_from: network` to create networks and
    `tasks_from: run_container` to describe a container once for both engines. A few options, such as `pull`, apply
    to one engine only; the role reference lists how each option maps.
  - `artifact_fetch` downloads a binary or an archive with `tasks_from: binary` and installs the binary only when it
    changed. Mirror credentials and CA settings apply only to the mirror's origin.
  - `host_prepare` sets kernel settings and limits, creates the exporters user, configures chrony, installs a per-host
    TLS certificate, and stops when the host has data that the new `/var/lib/observability` default would leave
    behind.
  - `keepalived` holds a virtual IP with VRRP, over multicast or unicast, and takes a health check from each stack.
- The collection depends on `containers.podman` 1.16.4 or later.
- `playbooks/victorialogs.yml` deploys single-node VictoriaLogs with vmalert and vmauth on the `victorialogs`
  inventory group, on Docker or Podman. `victorialogs_deploy_mode: compose` runs the same containers as one Docker
  Compose project. It replaces the internal VictoriaLogs playbooks; see `docs/migration.md` for the upgrade steps.
- The `victorialogs`, `vmalert`, and `vmauth` roles run on the shared roles. vmauth requires a password and serves
  HTTPS with the `host_prepare` certificate, and serves its internal API only on the loopback interface. VictoriaLogs
  and vmalert publish no ports in bridge mode: clients reach VictoriaLogs through vmauth, and vmalert from the
  container network.
- `compose_stack` runs a list of component roles as one compose project per host. Each component provides
  `tasks_from: compose_service`.
- `observability_container_network_mode` runs the VictoriaLogs components in the `bridge` or `host` network.
- `docs/migration.md` lists every renamed variable with its replacement.
- `playbooks/log_agents.yml` runs Fluent Bit on the `log_agents` inventory group, on Docker or Podman.
- The `fluentbit` role has three outputs, chosen with `fluentbit_output`: `graylog`, `victorialogs`, and `custom`. The
  `victorialogs` output sends every record to each target in `fluentbit_victorialogs_targets`, with optional TLS and
  vmauth credentials. `fluentbit_uninstall` removes Fluent Bit. `fluentbit_uid` and `fluentbit_gid`, when set, own
  its directories and config files.
- `victorialogs_components` accepts `fluentbit`, in containers and compose mode, to send the logs of a VictoriaLogs
  host to the local VictoriaLogs.
- Each GitHub release has the collection archive, `qubership-observability-<version>.tar.gz`, attached. Release tags
  are the bare version, such as `0.29.0`.

### Changed

- Every module call uses its fully qualified name.
- The collection requirements file moved from `tests/requirements.yml` to `requirements.yml`.
- ansible-lint runs the `production` profile on the whole collection. Existing violations are listed in
  `.ansible-lint-ignore`.
- graylog_configuration and graylog_output_duplicator build lookup paths with Jinja expressions instead of templates
  nested in strings, which ansible-core 2.23 stops rendering.

### Deprecated

- `playbooks/playbook.yaml`. It still runs `graylog.yml` on all hosts and prints a warning. Use `playbooks/graylog.yml`.

### Fixed

- Fluent Bit kept its buffer in a directory that was not mounted, so recreating the container lost the buffered
  records. The buffer is now in `<fluentbit_data_dir>/db/flb-storage`.
- `fluentbit_tls_key_passwd` was rendered as a path in the certificate directory. It now passes the password.
- A changed Fluent Bit config file recreates the container, also when an earlier run failed before the restart.
  Fluent Bit no longer mounts the Docker socket and `/etc/docker/daemon.json`, which it did not read. A custom
  `docker_events` input needs `fluentbit_extra_volumes`, see `docs/migration.md`.

- Container tasks failed with community.docker 4.x because `purge_networks` was removed. They now use
  `comparisons: {networks: strict}`.
- The nginx self-signed certificate task failed with community.crypto 2.0 and later because `openssl_certificate` was
  removed. It now uses `x509_certificate`.
- node_exporter, mongodb_exporter, opensearch_exporter, and cadvisor no longer prefix a full download URL with
  `raw_artifacts_registry`, and no longer fail when `raw_artifacts_registry` is not set.
- `graylog_output_duplicator` now loads its defaults. The file was named `defaults/mailn.yaml`. With the defaults
  loaded, the role turns on when `other_side_graylog_host` is set. It now loads the request templates and processing
  rules that it shares with `graylog_configuration` from that role, instead of looking for them in its own files.
- Preflight checks failed when the inventory did not set `graylog_heap_size_mb` or `elasticsearch_heap_size_mb`. They
  now use the 2048 MiB default of the graylog and opensearch roles.
- `--check` runs failed in preflight, because check mode skipped the read-only disk, RAM, CPU, and Docker commands.
  These commands now run in check mode too.
- Exporter download URLs built from a `raw_artifacts_registry` without a scheme had no scheme either, so `get_url`
  rejected them. They now get `https://`, as the registry origin check already assumed.
- The MongoDB restart task no longer sets `recreate` twice.
- The Docker `daemon.json` template failed when `docker_registry` was not set, although the parameter is optional. The
  insecure registry entry is now written only when `docker_registry` is set.
- `docker_ports` had no default, so Graylog failed to deploy unless the inventory set it. It now defaults to `[12201]`.
- Grok patterns are created in the order of `grok_patterns.json`. A fresh install failed because `QS_MFBACKEND` was
  created before `QS_MILLISECS`, which it references.
- Pipeline rules failed to install from a checkout with Windows line endings, because Graylog rejects carriage returns
  in the rule source. They are now removed before the rule is sent.
- Role shell scripts start with `#!/usr/bin/env bash`, which `ansible-test sanity` accepts.
- With ansible-core 2.19 and later, a fresh install failed or misbehaved in graylog_configuration:
  - the GELF TCP input request sent `"tls_enable": False`, which is not JSON
  - content pack, dashboard, and extractor lookups that found nothing broke the next condition
  - a broken condition hid the warning about an unsupported OS
- The Operator and Audit Viewer role requests were invalid JSON when the "Other site logs" stream existed.

### Security

- `graylog.conf` no longer ships one hardcoded `password_secret` for every installation. `graylog_password_secret`
  sets the secret. Without it, the role keeps the secret from `graylog_custom_params.password_secret` or from the
  existing `graylog.conf`, so users stay signed in and encrypted values stay readable, and it warns when that secret is
  the old public one. Only a fresh install with the bundled MongoDB gets a random 96-character secret. The role stops
  and asks for `graylog_password_secret` when `graylog.conf` is missing and Graylog uses a custom MongoDB or the
  bundled one already has Graylog collections. See the password secret rules in `docs/installation.md`.
- The exporter roles send the raw registry credentials and TLS settings only to URLs on the scheme, host, and port of
  `raw_artifacts_registry`. They used to send them with every download. An inventory that downloads from a mirror on
  another origin with `raw_artifacts_registry_ca_cert_file` must now set `raw_artifacts_registry` to that mirror, or
  add the mirror CA to the trust store of the target hosts.
