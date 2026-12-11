# fluentd

Runs [Fluentd](https://www.fluentd.org) in a container on Docker or Podman, from the
[qubership-fluentd](https://github.com/Netcracker/qubership-fluentd) image. It reads the container logs and the host
logs in `/var/log`, takes records from applications over the forward protocol, and sends them to Graylog, to
VictoriaLogs, or to an output of your own. Fluentd is off by default: set `fluentd_install: true`.

Two playbooks run it:

- `playbooks/log_agents.yml` on the `log_agents` inventory group, after `host_prepare` and `container_runtime`.
- `playbooks/graylog.yml`, as the `graylog_fluentd_1` container that sends the Graylog host logs to Graylog.

```yaml
- ansible.builtin.include_role:
    name: qubership.observability.fluentd
  vars:
    fluentd_install: true
    fluentd_output: victorialogs
    fluentd_victorialogs_targets:
      - { host: logs-1.example.com, tls: true, ca_file: /etc/pki/logs-ca.crt }
      - { host: logs-2.example.com, tls: true, ca_file: /etc/pki/logs-ca.crt }
    fluentd_victorialogs_password: "{{ vault_vmauth_password }}"
```

```mermaid
graph TD;
  Host[Container and host logs]-->|tail|Fluentd;
  App[Applications]-->|forward, port 24224|Fluentd;
  Fluentd-->|GELF|Graylog;
  Fluentd-->|HTTP, one output per target|VictoriaLogs;
```

The Graylog stack always runs Fluentd on Docker, like Graylog, with the restart policy `always`. On Docker, Fluentd
reads the container logs under the data root of the daemon, also when `data-root` in `daemon.json` moves it, and asks
the Docker socket for container names. On Podman hosts, Fluentd reads only the host logs: Podman does not write
container logs to `/var/lib/docker/containers`.

## Settings

| Variable | Default | Description |
| --- | --- | --- |
| `fluentd_install` | `false` | Run Fluentd. |
| `fluentd_uninstall` | `false` | With `fluentd_install: false`, remove the container, and its directories unless `fluentd_keep_custom_config` is true. Removing the data directory loses the read positions, so a later install reads every log file again. |
| `fluentd_keep_custom_config` | `false` | Write no config files and keep the files in `fluentd_config_dir` as they are. A changed file still recreates the container. |
| `fluentd_image` | `ghcr.io/netcracker/qubership-fluentd:1.20.1-1` | Image reference. The old `docker_registry` prefixes the default image as a whole and a reference that names no registry. |
| `fluentd_container_name` | `fluentd` | Container name. `graylog_fluentd_1` in the Graylog stack. |
| `fluentd_network_mode` | `observability_container_network_mode`, then `vlsingle_network_mode`, or `bridge` | `bridge` or `host`. The Graylog stack stays in `bridge` unless you set `fluentd_network_mode`: Fluentd reaches Graylog by container name on the `logging` network. In host mode, set `fluentd_graylog_host` to an address of the host where Graylog publishes its GELF port. |
| `fluentd_network` | empty | Network to join in bridge mode, with the alias `fluentd`. Empty joins the default bridge network. `logging` in the Graylog stack. |
| `fluentd_publish_ports` | `true` | Bridge mode only: publish the forward and monitor ports. In host mode, limit them with `fluentd_listen_address`. |
| `fluentd_listen_address` | `0.0.0.0` | Host address of the forward and monitor inputs when published, and in host mode. |
| `fluentd_forward_port` | `24224` | Port of the forward input, for applications that send with the Fluentd forward protocol. In bridge mode it is the published host port; inside the container network, the input listens on `24224`. |
| `fluentd_monitor_port` | `24220` | Port of the `monitor_agent` input, which serves `/api/plugins.json`. In bridge mode it is the published host port; inside the container network, the input listens on `24220`. |
| `fluentd_log_level` | `warn` | Log level of Fluentd. |
| `fluentd_extra_volumes` | `[]` | Extra volumes, such as a directory of application logs that a custom input reads. |
| `fluentd_uid`, `fluentd_gid` | unset | Owner and group of the directories and config files. The image runs as root. |
| `fluentd_data_dir` | `<observability_data_dir>/fluentd` | Directory of the read positions in `pos` and the buffers of the `victorialogs` output in `buffer`. The Graylog stack keeps `<graylog_volume>/fluentd`. |
| `fluentd_config_dir` | `<fluentd_data_dir>/conf.d` | Directory of the config files. |
| `fluentd_certs_dir` | `<fluentd_data_dir>/certs` | Directory of the files that the TLS settings of the `graylog` output name. |
| `fluentd_output` | `graylog` | `graylog`, `victorialogs`, or `custom`. `custom` adds no output of the role, so `fluentd_custom_output_conf` must hold one. |
| `fluentd_match` | `{parsed.**,qubership.**,systemd,output_tag}` | Tags of the records that reach the output of the role. |
| `fluentd_custom_input_conf` | unset | Extra `<source>` sections. |
| `fluentd_custom_filter_conf` | unset | Extra `<filter>` sections. |
| `fluentd_custom_output_conf` | unset | Extra `<match>` sections, placed before the output of the role. |

The built-in inputs tag their records with `parsed.`, so they reach the output of the role. Fluentd sends a record to
the first `<match>` whose pattern fits its tag, and the custom output comes first: a `<match>` there takes the records
of its tags away from the output of the role. Give it tags that `fluentd_match` does not cover, or use `@type copy`
with a `<store>` for each destination.

### graylog output

| Variable | Default | Description |
| --- | --- | --- |
| `fluentd_graylog_host` | `graylog_graylog_1` | Host of the Graylog GELF TCP input. |
| `fluentd_graylog_port` | `12201` | Port of the input. |
| `fluentd_tls_enabled` | `false` | Connect over TLS. The connection uses TLS 1.2. |
| `fluentd_tls_no_verify` | `false` | Skip the check of the Graylog certificate. |
| `fluentd_tls_no_default_ca` | `false` | Trust only `fluentd_tls_ca_file`, not the CA store of the image. |
| `fluentd_tls_ca_file` | unset | File in `fluentd_certs_dir`: the CA that signed the Graylog certificate. |
| `fluentd_tls_cert_file`, `fluentd_tls_key_file` | unset | Files in `fluentd_certs_dir`: the client certificate and its RSA key. Set both or neither. |
| `fluentd_tls_all_ciphers` | `true` | Allow every cipher. `false` limits them to a list of the gelf gem. |
| `fluentd_tls_rescue_ssl_errors` | `false` | Ignore TLS errors instead of raising them, so records sent meanwhile can be lost. |

### victorialogs output

The output sends each record to every target, through vmauth or directly to VictoriaLogs, as JSON lines. Each target
has its own buffer on disk, so a target that is down does not hold back the others.

| Variable | Default | Description |
| --- | --- | --- |
| `fluentd_victorialogs_targets` | `[]` | List of targets, see [Targets](#targets). |
| `fluentd_victorialogs_user` | `admin` | vmauth user of the targets that set none. |
| `fluentd_victorialogs_password` | unset | vmauth password of the targets that set none. Without a password, the output sends no credentials. |
| `fluentd_victorialogs_uri` | `/insert/jsonline?_stream_fields=stream&_msg_field=log,message&_time_field=date` | Ingestion path and its parameters. The role adds the event time to each record as `date`. |
| `fluentd_victorialogs_compress` | `gzip` | Request compression: `gzip` or `text`. |
| `fluentd_victorialogs_read_timeout` | `60` | Seconds to wait for a response. Raise it when vmauth and VictoriaLogs queue requests for long. |
| `fluentd_victorialogs_flush_interval` | `5s` | Time between flushes of the buffer. |
| `fluentd_victorialogs_total_limit_size` | `512M` | Buffer size of each target on disk. |
| `fluentd_victorialogs_retry_forever` | `true` | Retry a failed chunk until it is delivered. When the buffer of a target is full, new records for it are dropped. A chunk that VictoriaLogs rejects for good, as with a wrong password, is dropped without a backup. |
| `fluentd_victorialogs_retry_max_times` | `5` | Retries of a failed chunk when `fluentd_victorialogs_retry_forever` is false. Fluentd also stops retrying after 72 hours. |
| `fluentd_victorialogs_retry_max_interval` | `60s` | Longest wait between two retries of a chunk. |

#### Targets

Each target in `fluentd_victorialogs_targets` is a mapping:

- `host`: name or address of vmauth or VictoriaLogs. Required.
- `port`: default `8427`, the vmauth port.
- `tls`: connect over HTTPS. Default `false`.
- `tls_verify`: check the certificate and that it covers `host`. Default `true`.
- `ca_file`: full path on the host of the CA that signed the certificate. The role copies it.
- `user`: vmauth user. Default `fluentd_victorialogs_user`.
- `password`: vmauth password. A target without this field takes `fluentd_victorialogs_password`; `password: ""`
  sends no credentials.

The self-signed certificate of `host_prepare` covers the host's `ansible_host` and `inventory_hostname`.

The old names of the monitoring installer, such as `fluentd_custom_image` and `fluentd_config_host_path`, still work.
`vars/deprecated.yml` lists them.
