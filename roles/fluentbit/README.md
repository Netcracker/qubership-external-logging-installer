# fluentbit

Runs [Fluent Bit](https://fluentbit.io) in a container on Docker or Podman. It reads the container logs and the host
logs in `/var/log`, and sends them to Graylog, to VictoriaLogs, or to an output of your own.

Three playbooks run it:

- `playbooks/log_agents.yml` on the `log_agents` inventory group, after `host_prepare` and `container_runtime`.
- `playbooks/victorialogs.yml` when `victorialogs_components` lists `fluentbit`. It sends the logs of the
  VictoriaLogs host to the local VictoriaLogs, in containers mode or as a compose service.
- `playbooks/graylog.yml`, as the `graylog_fluentbit_1` container that sends the Graylog host logs to Graylog.

```yaml
- ansible.builtin.include_role:
    name: qubership.observability.fluentbit
  vars:
    fluentbit_output: victorialogs
    fluentbit_victorialogs_targets:
      - { host: logs-1.example.com, tls: true, ca_file: /etc/pki/logs-ca.crt }
      - { host: logs-2.example.com, tls: true, ca_file: /etc/pki/logs-ca.crt }
    fluentbit_victorialogs_password: "{{ vault_vmauth_password }}"
```

```mermaid
graph TD;
  Host[Container and host logs]-->|tail|FluentBit;
  FluentBit-->|GELF|Graylog;
  FluentBit-->|HTTP, one output per target|VictoriaLogs;
```

The Graylog stack always runs Fluent Bit on Docker, like Graylog, with the restart policy `always`. On Docker, Fluent
Bit reads the container logs under the data root of the daemon, also when `data-root` in `daemon.json` moves it. On
Podman hosts, Fluent Bit reads only the host logs: Podman does not write container logs to
`/var/lib/docker/containers`.

## Settings

| Variable | Default | Description |
| --- | --- | --- |
| `fluentbit_install` | `true` | Run Fluent Bit. |
| `fluentbit_uninstall` | `false` | With `fluentbit_install: false`, remove the container, and its directories unless `fluentbit_keep_custom_config` is true. Removing the data directory loses the read positions, so a later install reads every log file again. |
| `fluentbit_keep_custom_config` | `false` | Write no config files and keep the files in `fluentbit_config_dir` as they are. A changed file still recreates the container. |
| `fluentbit_image` | `docker.io/fluent/fluent-bit:5.2.1` | Image reference. A reference without a tag gets the tag of `fluentbit_default_image`, except in the Graylog stack, where it runs `latest` as before. The old `docker_registry` still prefixes a reference that names no registry, and `vl_registry` outside the Graylog stack, and the old `fluentbit_version` sets the tag of the default image. |
| `fluentbit_container_name` | `fluentbit` | Container name. `graylog_fluentbit_1` in the Graylog stack. |
| `fluentbit_network_mode` | `observability_container_network_mode`, or `bridge` | `bridge` or `host`. The Graylog stack stays in `bridge` unless you set `fluentbit_network_mode`: Fluent Bit reaches Graylog by container name on the `logging` network. On a VictoriaLogs host it follows the mode of VictoriaLogs; with another mode, set `fluentbit_victorialogs_targets`. |
| `fluentbit_network` | empty | Network to join in bridge mode, with the alias `fluentbit`. Empty joins the default bridge network. `logging` in the Graylog stack and `victorialogs_network` on a VictoriaLogs host. |
| `fluentbit_publish_port` | `true` | Bridge mode only: publish the HTTP server port. In host mode, limit the server with `fluentbit_listen_address`. |
| `fluentbit_listen_address` | `0.0.0.0` | Host address of the HTTP server when published, and in host mode. Set `127.0.0.1` or the address of your collectors to keep it off other interfaces. |
| `fluentbit_port` | `2020` | Port of the HTTP server, which serves `/api/v1/health` and `/api/v2/metrics/prometheus`. In bridge mode, the host port that the container port `2020` is published to. |
| `fluentbit_log_level` | `warn` | Log level of Fluent Bit. |
| `fluentbit_extra_volumes` | `[]` | Extra volumes, such as `/var/run/docker.sock:/var/run/docker.sock:ro` for a custom `docker_events` input. |
| `fluentbit_uid`, `fluentbit_gid` | unset | Owner and group of the directories, the config files, and the files in `db`, for an image that does not run as root. |
| `fluentbit_data_dir` | `<observability_data_dir>/fluent-bit` | Directory of the read positions and the buffer. The Graylog stack keeps `<graylog_volume>/fluent-bit`. |
| `fluentbit_config_dir` | `<fluentbit_data_dir>/conf` | Directory of the config files. |
| `fluentbit_certs_dir` | `<fluentbit_data_dir>/certs` | Directory of the files that the TLS settings of the `graylog` output name. |
| `fluentbit_output` | `graylog`, or `victorialogs` on a VictoriaLogs host | `graylog`, `victorialogs`, or `custom`. `custom` adds no output of the role, so `fluentbit_custom_output_conf` must hold one. |
| `fluentbit_custom_input_conf` | unset | Extra `[INPUT]` sections. |
| `fluentbit_custom_filter_conf` | unset | Extra `[FILTER]` sections. |
| `fluentbit_custom_output_conf` | unset | Extra `[OUTPUT]` sections, added to the output of the role. |

Records reach the outputs with tags that start with `parsed.`. A custom input with such a tag, such as
`parsed.myapp`, passes the filters and reaches the outputs of the role.

### graylog output

| Variable | Default | Description |
| --- | --- | --- |
| `fluentbit_graylog_host` | `graylog_graylog_1` | Host of the Graylog GELF TCP input. |
| `fluentbit_graylog_port` | `12201` | Port of the input. |
| `fluentbit_graylog_total_limit_size` | `512M` | Buffer size of the output on disk. |
| `fluentbit_tls_enabled` | `false` | Connect over TLS. |
| `fluentbit_tls_verify` | `true` | Check the certificate of Graylog. |
| `fluentbit_tls_ca`, `fluentbit_tls_cert`, `fluentbit_tls_key` | unset | Files in `fluentbit_certs_dir`: the CA, and the client certificate and key. |
| `fluentbit_tls_key_passwd` | unset | Password of an encrypted client key. |

### victorialogs output

The output sends each record to every target, through vmauth or directly to VictoriaLogs, as JSON lines.

| Variable | Default | Description |
| --- | --- | --- |
| `fluentbit_victorialogs_targets` | the local VictoriaLogs on a VictoriaLogs host, every node in the `ha` topology, one insert node in `cluster`, or the old `fluentbit_http_host`, otherwise `[]` | List of targets, see [Targets](#targets). On a VictoriaLogs host the default targets carry `victorialogs_http_auth_password` and `victorialogs_tls_ca_file` when they are set. |
| `fluentbit_victorialogs_user` | `admin` | vmauth user of the targets that set none. |
| `fluentbit_victorialogs_password` | unset | vmauth password of the targets that set none. Without a password, the output sends no credentials. |
| `fluentbit_victorialogs_match` | `parsed.**` | Tags of the records to send. |
| `fluentbit_victorialogs_uri` | `/insert/jsonline?_stream_fields=stream&_msg_field=log&_time_field=date` | Ingestion path and its parameters. |
| `fluentbit_victorialogs_compress` | `gzip` | Request compression. |
| `fluentbit_victorialogs_total_limit_size` | `512M` | Buffer size of each target on disk. |
| `fluentbit_victorialogs_workers` | `2` | Requests in flight to each target. Keep the total over all agents below `vmauth_max_concurrent_per_user_requests`. |
| `fluentbit_victorialogs_keepalive` | `on` | Reuse connections. |
| `fluentbit_victorialogs_keepalive_idle_timeout` | `30` | Seconds before an idle connection closes, below the vmauth idle timeout of 50 seconds. |
| `fluentbit_victorialogs_keepalive_max_recycle` | `100` | Requests on one connection before Fluent Bit opens a new one. |
| `fluentbit_victorialogs_retry_limit` | `5` | Retries of a failed chunk. `false` retries forever, up to the buffer size. |

#### Targets

Each target in `fluentbit_victorialogs_targets` is a mapping:

- `host`: name or address of vmauth or VictoriaLogs. Required.
- `port`: default `8427`, the vmauth port.
- `tls`: connect over HTTPS. Default `false`.
- `tls_verify`: check the certificate and that it covers `host`. Default `true`.
- `ca_file`: full path on the host of the CA that signed the certificate. The role copies it.
- `user`: vmauth user. Default `fluentbit_victorialogs_user`.
- `password`: vmauth password. A target without this field takes `fluentbit_victorialogs_password`;
  `password: ""` sends no credentials.
- `literal_password`: send `password` as it is. Default `false`, which lets Fluent Bit replace `${NAME}` in the password
  with the environment variable `NAME`. The default targets of a VictoriaLogs host set it, because the node password
  must reach VictoriaLogs unchanged.

The self-signed certificate of `host_prepare` covers the host's `ansible_host` and `inventory_hostname`.

The old names, such as `fluentbit_http_host` of the VictoriaLogs playbooks and `fluentbit_config_host_path` of the
monitoring installer, still work. `vars/deprecated.yml` lists them.
