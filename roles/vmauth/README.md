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
| `vmauth_backend_url` | VictoriaLogs on the same host | Backend of the default user: the `victorialogs` network alias, `http://victorialogs:9428`, in bridge mode, and `http://<victorialogs_listen_address>:<victorialogs_port>` in host mode, with `127.0.0.1` for `0.0.0.0`. Host mode connects over IPv4. In the `ha` topology, the local node at its advertise address. |
| `vmauth_backend_fallback_urls` | the other nodes in `ha` with the default `vmauth_backend_url`, otherwise `[]` | Backends for requests other than inserts when `vmauth_backend_url` does not answer. vmauth tries them in order. |
| `vmauth_backend_username`, `vmauth_backend_password` | `victorialogs_http_auth_username`, `victorialogs_http_auth_password` | Basic authentication that vmauth sends to the backend instead of the client credentials. An empty password passes the client credentials on. The password follows VictoriaLogs only with the default `vmauth_backend_url`; for another URL it defaults to `""`. |
| `vmauth_backend_ca_file` | `victorialogs_tls_ca_file` with the default `vmauth_backend_url`, otherwise `""` | Path on the host of the CA of HTTPS backends. The role copies it into `vmauth_config_dir` as `backend-ca.crt`. |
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
user and a query user in `vmauth_config`, each with its own `max_concurrent_requests`. `vmauth_backend_route` holds
the routing of the default user: the backend, the fallback backends, the backend credentials, and the CA. Combine it
into each user, so the users keep working in the `ha` topology and with `victorialogs_http_auth_password`:

```yaml
vmauth_config:
  users:
    - "{{ {'username': 'ingest', 'password': vault_ingest_password, 'max_concurrent_requests': 64}
          | combine(vmauth_backend_route) }}"
    - "{{ {'username': 'query', 'password': vault_query_password, 'max_concurrent_requests': 16}
          | combine(vmauth_backend_route) }}"
```

Without backend credentials and fallback backends, `vmauth_backend_route` is `url_prefix: <vmauth_backend_url>`.
Otherwise it is a `url_map`: `/insert/` paths go to `vmauth_backend_url`, and other paths to the first backend of
`vmauth_backend_url` and `vmauth_backend_fallback_urls` that answers. The backend credentials sit in each `url_map`
entry as an `Authorization` header, because vmauth passes the client header on over the `headers` of a user.

## Old variable names

The old names from the VictoriaLogs playbooks, such as `vmauth_http_port`, still work. `vars/deprecated.yml` lists
them.
