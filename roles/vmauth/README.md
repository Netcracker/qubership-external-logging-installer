# vmauth

Runs vmauth, the authenticating proxy of VictoriaMetrics, in a container on Docker or Podman. In the VictoriaLogs
stack it is the entry point for log agents and for queries. It serves HTTPS with the host certificate from
`host_prepare` when `observability_tls_cert_source` is set.

```yaml
- ansible.builtin.include_role:
    name: qubership.observability.vmauth
  vars:
    vmauth_password: "{{ vault_vmauth_password }}"
```

In compose mode, `compose_stack` calls `tasks_from: compose_service` instead.

| Variable | Default | Description |
| --- | --- | --- |
| `vmauth_image` | `docker.io/victoriametrics/vmauth` | Image reference, registry included. A reference without a tag gets the tag of `vmauth_default_image`, `v1.157.0`. |
| `vmauth_container_name` | `vmauth` | Container name. |
| `observability_container_network_mode` | `bridge` | `bridge` or `host`, read as `vmauth_network_mode`. |
| `vmauth_network` | `victorialogs_network` | Network in bridge mode. |
| `vmauth_listen_address`, `vmauth_port` | `0.0.0.0`, `8427` | Host address and port that clients use. In host mode, the port must differ from `vmauth_internal_port`. |
| `vmauth_internal_listen_address`, `vmauth_internal_port` | `127.0.0.1`, `8426` | Listener of `/health`, `/metrics`, `/-/reload`, and `/debug/pprof`, inside the container in bridge mode and on the host in host mode. The proxy port serves only proxied requests. With `vmauth_tls`, it serves HTTPS too. |
| `vmauth_config_dir` | `<observability_config_dir>/vmauth` | Directory of `auth.yml` on the host. |
| `vmauth_backend_url` | VictoriaLogs on the same host | Backend of the default user: the `victorialogs` network alias, `http://victorialogs:9428`, in bridge mode, and `http://<victorialogs_listen_address>:<victorialogs_port>` in host mode, with `127.0.0.1` for `0.0.0.0`. Host mode connects over IPv4. |
| `vmauth_username` | `admin` | Username of the default user. |
| `vmauth_password` | required | Password of the default user. Keep it in a vault. |
| `vmauth_config` | one user | The whole `auth.yml`, see [the vmauth documentation](https://docs.victoriametrics.com/victoriametrics/vmauth/). Every user with a `username` needs a nonempty `password`; users with `bearer_token` or `jwt` need none. |
| `vmauth_max_concurrent_requests` | `1000` | Concurrent requests for all users. |
| `vmauth_max_concurrent_per_user_requests` | 8 per CPU | Concurrent requests per user. Keep it at or above `victorialogs_max_concurrent_inserts`. |
| `vmauth_max_queue_duration` | `60s` | How long a request waits for a slot in vmauth. Keep it above `victorialogs_insert_max_queue_duration`. The wait for the backend's response is a separate limit, `-responseTimeout`, 5 minutes by default; set it in `vmauth_extra_args` when VictoriaLogs can queue requests longer. |
| `vmauth_max_idle_conns_per_backend` | twice the per-user limit | Idle keep-alive connections to the backend. |
| `vmauth_tls` | `true` when `observability_tls_cert_source` is not `none` | Serve HTTPS. |
| `vmauth_tls_cert_file`, `vmauth_tls_key_file` | the `host_prepare` certificate | Certificate and key on the host. See [Certificate copies](#certificate-copies). |
| `vmauth_extra_args` | `[]` | More command-line flags. |
| `vmauth_env` | `{}` | Container environment. |

The role writes `auth.yml` with mode `0640`. The container carries the file's checksum in a label, so a changed file
recreates vmauth, also on a later run when the run that changed it failed earlier.

## Certificate copies

The role copies the certificate and key into `vmauth_config_dir` as `vmauth-tls.crt` and `vmauth-tls.key`, the key
with mode `0600`, so the container mounts no shared directory. It removes the copies when TLS is off, and stops when a
certificate path names one of them. Run the playbook again after a renewal to refresh the copies; vmauth reads them
again every second, so it needs no restart.

## Separate ingestion and queries

One user shares one concurrency budget, so a query burst can starve ingestion. To separate them, list an ingestion
user and a query user in `vmauth_config`, each with its own `max_concurrent_requests`:

```yaml
vmauth_config:
  users:
    - username: ingest
      password: "{{ vault_ingest_password }}"
      url_prefix: http://victorialogs:9428
      max_concurrent_requests: 64
    - username: query
      password: "{{ vault_query_password }}"
      url_prefix: http://victorialogs:9428
      max_concurrent_requests: 16
```

## Old variable names

The old names from the VictoriaLogs playbooks, such as `vmauth_http_port`, still work. `vars/deprecated.yml` lists
them.
