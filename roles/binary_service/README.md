# binary_service

Installs a binary as a systemd service, or removes it. The exporter roles call it, so every exporter is installed,
restarted, and removed the same way.

## `install`

```yaml
- ansible.builtin.include_role:
    name: qubership.observability.binary_service
    tasks_from: install
  vars:
    binary_service_name: node_exporter
    binary_service_description: Prometheus Node Exporter
    binary_service_url: https://github.com/prometheus/node_exporter/releases/download/v1.13.1/node_exporter-1.13.1.linux-amd64.tar.gz
    binary_service_user: monitoring_exporters
    binary_service_group: monitoring_exporters
    binary_service_args: ["--web.listen-address=:9100"]
```

The role:

1. Downloads `binary_service_url` with [`artifact_fetch`](../artifact_fetch/README.md) and installs the binary as
   `<binary_service_bin_dir>/<binary_service_name>`, owned by `root` and `binary_service_group` with mode `0750`.
2. Writes `/etc/systemd/system/<binary_service_name>.service`, and `binary_service_environment_file` with mode `0600`
   when `binary_service_environment` is not empty.
3. Starts and enables the service. It restarts the service when the binary, the unit, or the environment file
   changed.

In check mode a first install writes no unit, so the role does not start the service.

## `uninstall`

Stops and disables the service, and removes the binary. It removes the unit and the environment file too, unless
`binary_service_keep_custom_config` is `true`. It needs only `binary_service_name`, and `binary_service_bin_dir` when
it is not the default.

## Variables

| Variable | Default | Description |
| --- | --- | --- |
| `binary_service_name` | required | Name of the service and of the binary. |
| `binary_service_description` | the name | `Description` of the unit. |
| `binary_service_url` | required for install | A full `http://` or `https://` URL, or a path under `observability_artifacts_url`, of a binary or an archive. |
| `binary_service_member` | the name | Filename pattern of the binary inside an archive. |
| `binary_service_checksum` | `""` | Checksum of the download, such as `sha256:<hex>`. |
| `binary_service_bin_dir` | `/usr/local/bin` | Directory of the binary. |
| `binary_service_user`, `binary_service_group` | `root` | Account that runs the service. The account must exist. |
| `binary_service_args` | `[]` | Arguments of the binary, one per item, written to `ExecStart` as they are. Write `$$` and `%%` for literal `$` and `%`. |
| `binary_service_environment` | `{}` | Environment variables, for values such as passwords that must stay out of `ExecStart`. |
| `binary_service_environment_file` | `/etc/default/<name>` | Path of the environment file. |
| `binary_service_hardened` | `true` | Add `NoNewPrivileges`, `ProtectHome`, and `ProtectSystem=full` to the unit. |
| `binary_service_keep_custom_config` | `false` | Write and remove neither the unit nor the environment file. |
