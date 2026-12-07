# vmalert

Runs vmalert in a container on Docker or Podman. It evaluates alerting and recording rules against VictoriaLogs or
VictoriaMetrics and sends alerts to Alertmanager.

```yaml
- ansible.builtin.include_role:
    name: qubership.observability.vmalert
  vars:
    vmalert_notifier_url: http://alertmanager.example.com:9093
    vmalert_rule_groups:
      - name: errors
        interval: 1m
        rules:
          - alert: ManyErrors
            expr: 'level:error | stats count() as errors | filter errors:>100'
```

In compose mode, `compose_stack` calls `tasks_from: compose_service` instead.

| Variable | Default | Description |
| --- | --- | --- |
| `vmalert_image` | `docker.io/victoriametrics/vmalert` | Image reference, registry included. A reference without a tag gets the tag of `vmalert_default_image`, `v1.157.0`. |
| `vmalert_container_name` | `vmalert` | Container name. |
| `observability_container_network_mode` | `bridge` | `bridge` or `host`, read as `vmalert_network_mode`. |
| `vmalert_network` | `victorialogs_network` | Network in bridge mode. |
| `vmalert_publish_port` | `false` | Publish the API and UI port in bridge mode. They have no authentication. |
| `vmalert_listen_address`, `vmalert_port` | `127.0.0.1`, `8880` | Host address and port of the API and UI when published, and in host mode. |
| `vmalert_config_dir` | `<observability_config_dir>/vmalert` | Directory of `rules.yml` on the host. |
| `vmalert_datasource_url` | VictoriaLogs on the same host | URL that the rules query, as for `vmauth_backend_url`. In the `ha` topology, the local node at its advertise address. In `cluster`, the first select node, the local one when there is one. |
| `vmalert_datasource_username`, `vmalert_datasource_password` | `victorialogs_http_auth_username`, `victorialogs_http_auth_password` | Basic authentication of the datasource. The role writes the password into `vmalert_config_dir` as `datasource-password`. Empty sends no credentials. The password follows VictoriaLogs only with the default `vmalert_datasource_url`. |
| `vmalert_datasource_ca_file` | `victorialogs_tls_ca_file` with the default `vmalert_datasource_url`, otherwise `""` | Path on the host of the CA of an HTTPS datasource. The role copies it into `vmalert_config_dir` as `datasource-ca.crt`. |
| `vmalert_default_rule_type` | `vlogs` | Query language of groups without `type`: `vlogs` or `prometheus`. |
| `vmalert_notifier_url` | `""` | Alertmanager URL. Empty evaluates the rules without sending alerts. |
| `vmalert_remote_write_url` | `""` | Where recording rule results and alert state go, such as VictoriaMetrics. Also read back to restore alert state. |
| `vmalert_evaluation_interval` | `30s` | Interval of groups that set none. |
| `vmalert_external_url` | `""` | URL of vmalert in alert links. |
| `vmalert_rule_groups` | `[]` | Rule groups, in the format of the `groups` list of a rule file. |
| `vmalert_extra_args` | `[]` | More command-line flags. |
| `vmalert_env` | `{}` | Container environment. |

The role writes all groups to one `rules.yml` with mode `0640`, because group `headers` can hold credentials. The
container carries the file's checksum in a label, so a changed file recreates vmalert. See
[the vmalert guide for VictoriaLogs](https://docs.victoriametrics.com/victorialogs/vmalert/) for the rule format.

The old `vmalert_rules` list of the VictoriaLogs playbooks, with a `groups` list in each item, still works: the role
merges its groups. `vars/deprecated.yml` lists the other old names.
