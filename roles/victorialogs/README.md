# victorialogs

Runs single-node VictoriaLogs in a container on Docker or Podman. `playbooks/victorialogs.yml` runs it together with
`vmalert` and `vmauth`; see [the VictoriaLogs guide](../../docs/victorialogs.md).

```yaml
- ansible.builtin.include_role:
    name: qubership.observability.victorialogs
```

In compose mode, `compose_stack` calls `tasks_from: compose_service` instead, and the container definition is the
same.

| Variable | Default | Description |
| --- | --- | --- |
| `victorialogs_image` | `docker.io/victoriametrics/victoria-logs` | Image reference, registry included. A reference without a tag gets the tag of `victorialogs_default_image`, `v1.55.0`. |
| `victorialogs_container_name` | `victorialogs` | Container name. In bridge mode, `vmauth` and `vmalert` reach VictoriaLogs by its network alias `victorialogs`, whatever the name. |
| `observability_container_network_mode` | `bridge` | `bridge` or `host`, read as `victorialogs_network_mode`. |
| `victorialogs_network` | `victorialogs` | Network in bridge mode. `vmalert` and `vmauth` join the same network when the inventory sets it. |
| `victorialogs_publish_port` | `false` | Publish the API port in bridge mode. The API has no authentication, so clients go through `vmauth`. |
| `victorialogs_listen_address` | `127.0.0.1` | Host address of the API when published, and in host mode. An IPv4 address. In host mode, `vmauth` and `vmalert` connect to it when the inventory sets it, or to `127.0.0.1` for `0.0.0.0`. |
| `victorialogs_port` | `9428` | Host port of the API. In host mode, `vmauth` and `vmalert` use it when the inventory sets it. |
| `victorialogs_storage_dir` | `<observability_data_dir>/victorialogs/data` | Directory of the log data. |
| `victorialogs_retention_period` | `30d` | Age at which logs are deleted: months as a number, or a duration such as `30d` or `1y`. |
| `victorialogs_retention_max_disk_usage_percent` | `80` | Disk usage of the storage volume at which the oldest partitions are dropped, also before the retention period ends. `0` turns it off. The role leaves it out when the last `-retention.maxDiskSpaceUsageBytes` in `victorialogs_extra_args` is nonzero, which VictoriaLogs does not accept together with it. |
| `victorialogs_min_free_disk_space` | `5GiB` | Free space below which VictoriaLogs turns read-only. Keep it below the space that the disk usage percentage leaves free; see [Disk space](../../docs/victorialogs.md#disk-space). |
| `victorialogs_max_concurrent_inserts` | 4 per CPU | Concurrent insert requests. Keep it at or below `vmauth_max_concurrent_per_user_requests`. |
| `victorialogs_insert_max_queue_duration` | `30s` | How long an insert waits for a slot. Keep it below `vmauth_max_queue_duration`. |
| `victorialogs_search_max_queue_duration` | `10s` | How long a query waits for a slot. |
| `victorialogs_extra_args` | `[]` | More command-line flags. A flag given twice takes the last value. |
| `victorialogs_env` | `{}` | Container environment. |
| `victorialogs_check_legacy_data` | `true` | Stop when data from the VictoriaLogs playbooks is outside `victorialogs_storage_dir`. A legacy path that is a symbolic link to `victorialogs_storage_dir` passes. |

Lowering `victorialogs_retention_period` deletes the older data when VictoriaLogs starts. The VictoriaLogs playbooks
kept 12 months in their individual mode, so set `victorialogs_retention_period: "12"` to keep that data.

The old names from the VictoriaLogs playbooks, such as `vlsingle_data_dir` and `vlsingle_retention_period`, still
work. `vars/deprecated.yml` lists them.
