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
| `vmauth_backend_url` | VictoriaLogs on the same host | Backend of the default user: the `victorialogs` alias, `http://victorialogs:9428`, in bridge mode, and `http://<victorialogs_listen_address>:<victorialogs_port>` over IPv4 in host mode, with `127.0.0.1` for `0.0.0.0`. In `ha`, the local node at its advertise address. In `cluster`, the first select node, the local one when there is one. |
| `vmauth_backend_fallback_urls` | with the default `vmauth_backend_url`, the other nodes in `ha` and the other select nodes in `cluster`; otherwise `[]` | Backends for requests other than inserts when `vmauth_backend_url` does not answer. |
| `vmauth_backend_load_balancing_policy` | `first_available`; `least_loaded` on a `cluster` host without a select node | How vmauth picks among `vmauth_backend_url` and the fallbacks. `first_available` tries them in order. A `vmauth_backend_url` list gets the plain route of earlier versions when nothing else needs a `url_map`, and then follows the `-loadBalancingPolicy` of vmauth instead. |
| `vmauth_insert_backend_urls` | with the default `vmauth_backend_url`, the insert nodes in `cluster`, the local one first; otherwise `[vmauth_backend_url]` | Backends of `/insert/` requests. vmauth sends the backend credentials only to the default list. |
| `vmauth_insert_load_balancing_policy` | `first_available`; `least_loaded` on a `cluster` host without an insert node | How vmauth picks among several `vmauth_insert_backend_urls`. |
| `vmauth_backend_username`, `vmauth_backend_password` | `victorialogs_http_auth_username`, `victorialogs_http_auth_password` | Basic authentication that vmauth sends to the backend instead of the client credentials. An empty password passes the client credentials on. The password follows VictoriaLogs only with the default `vmauth_backend_url`; for another URL it defaults to `""`. |
| `vmauth_backend_ca_file` | `victorialogs_tls_ca_file` with the default `vmauth_backend_url`, otherwise `""` | Path on the host of the CA of HTTPS backends. The role copies it into `vmauth_config_dir` as `backend-ca.crt`. |
| `vmauth_username` | `admin` | Username of the default user. |
| `vmauth_password` | required | Password of the default user. Keep it in a vault. |
| `vmauth_config` | one user | The whole `auth.yml`, see [the vmauth documentation](https://docs.victoriametrics.com/victoriametrics/vmauth/). Every user with a `username` needs a nonempty `password`; users with `bearer_token` or `jwt` need none. |
| `vmauth_sso_enabled` | `false` | Log users in through an OpenID Connect provider, such as Keycloak. See [Single sign-on](#single-sign-on). |
| `vmauth_sso_issuer` | required with SSO | Issuer URL of the provider, such as `https://keycloak.example.com/realms/<realm>`. It must equal the `iss` claim of the tokens. An `http://` issuer sends the provider metadata and keys in plain text, so use it only for isolated development. |
| `vmauth_sso_client_id` | required with SSO | Client of the provider. vmauth accepts only tokens whose `aud` claim contains this client and whose `azp` claim is it. |
| `vmauth_sso_client_secret` | required with SSO | Secret of the client. Keep it in a vault. |
| `vmauth_sso_cookie_secret` | required with SSO | 16 or more characters that vmauth signs the CSRF cookie of a login with. Generate it with `openssl rand -base64 32` and keep it in a vault. |
| `vmauth_sso_match_claims` | `{}` | Claims that the token of a user must have, as a mapping of claim names to regular expressions, such as `realm_access.roles: logs-viewer`. Empty lets in every user who can log in to the client. See [Authorization](#authorization). |
| `vmauth_sso_scopes` | `[]` | List of scope names to request in addition to `openid`, such as `[email, groups]`. |
| `vmauth_sso_auth_params` | `{}` | Query parameters to add to the login request, as a mapping to strings, numbers, or booleans, such as `kc_idp_hint: github`. The role rejects the ones that vmauth sets: `response_type`, `client_id`, `redirect_uri`, `scope` (use `vmauth_sso_scopes`), `nonce`, and `state`. Users can change them, so they do not restrict access. |
| `vmauth_sso_default_redirect_url` | `""` | Where users land after the login when the address that they opened is not a safe path on vmauth: a path that starts with one `/`, such as `/select/vmui/`, or an HTTP or HTTPS URL. Empty means `/`. |
| `vmauth_sso_src_host` | `.*` | Regular expression for the whole `Host` header, port included, of the requests that get the SSO login page, such as `logs\.example\.com:8427`. |
| `vmauth_sso_session_duration` | `1h` | Longest session, as a Go duration such as `90m` or `8h`, with no `d` for days. A session also ends when the ID token expires. A value under `1s`, such as `0s`, sets no limit of its own. |
| `vmauth_sso_insecure` | `false` | `true` makes vmauth send an `http://` redirect URI and set the login cookies without the `Secure` flag, so the browser gets the ID token over HTTP. Set `true` only when users open vmauth over HTTP without a TLS proxy in front. |
| `vmauth_sso_ca_file` | `""` | PEM CA certificate on the host for a provider with a private CA. vmauth trusts it in addition to the CAs in its image. |
| `vmauth_max_concurrent_requests` | `1000` | Concurrent requests for all users. |
| `vmauth_max_concurrent_per_user_requests` | 8 per CPU | Concurrent requests per user. Keep it at or above `victorialogs_max_concurrent_inserts`. |
| `vmauth_max_queue_duration` | `60s` | How long a request waits for a slot in vmauth. Keep it above `victorialogs_insert_max_queue_duration`. The wait for the backend's response is a separate limit, `-responseTimeout`, 5 minutes by default; set it in `vmauth_extra_args` when VictoriaLogs can queue requests longer. |
| `vmauth_max_idle_conns_per_backend` | twice the per-user limit | Idle keep-alive connections to the backend. |
| `vmauth_tls` | `true` when `observability_tls_cert_source` is not `none` | Serve HTTPS. |
| `vmauth_tls_cert_file`, `vmauth_tls_key_file` | the `host_prepare` certificate | Certificate and key on the host. See [Certificate copies](#certificate-copies). |
| `vmauth_extra_args` | `[]` | More command-line flags. |
| `vmauth_env` | `{}` | Container environment, as a mapping. A `key=value` string works only without Compose, and not when SSO is on with `vmauth_sso_ca_file`. |

The role writes `auth.yml` with mode `0640`. The container carries the file's checksum in a label, so a changed file
recreates vmauth, also on a later run when the run that changed it failed earlier.

Before the role replaces `auth.yml`, it runs `vmauth -dryRun` with the new config, the image, the flags, and the
environment of the container. When vmauth does not accept them, the role stops and leaves the current `auth.yml` and the
container as they were, so log agents keep sending. The rejected config stays in `vmauth_config_dir` as `auth.yml.new`,
with the same passwords and mode. Read it before the next run: every check writes its own config to that path, and the
role removes the file as soon as vmauth accepts a config.

The role does not print the reason, because vmauth can quote passwords in it. The error message of the role has a
command that checks `auth.yml.new` on the host with the default flags and environment and prints the reason. When that
command succeeds, the mistake is in a flag that the role builds from its settings, such as `vmauth_max_queue_duration`,
or in `vmauth_extra_args` or `vmauth_env`. When the container engine cannot start the check and exits with code 125 to
127, the role reports an engine failure instead.

The dry run finds the mistakes that vmauth reports while it reads its flags and `auth.yml`. vmauth checks the settings
of its listeners, such as `-tlsMinVersion`, only when it starts. The dry run also does not check that backends, a
`tls_ca_file`, or an OpenID Connect provider work. In check mode the role skips it.

## Certificate copies

The role copies the certificate and key into `vmauth_config_dir` as `vmauth-tls.crt` and `vmauth-tls.key`, the key
with mode `0600`, so the container mounts no shared directory. It removes the copies when TLS is off, and stops when a
certificate path names one of them. Run the playbook again after a renewal to refresh the copies; vmauth reads them
again every second, so it needs no restart.

## Separate ingestion and queries

One user shares one concurrency budget, so a query burst can starve ingestion. To separate them, list an ingestion
user and a query user in `vmauth_config`, each with its own `max_concurrent_requests`. `vmauth_backend_route` holds
the routing of the default user: the insert and query backends, the backend credentials, and the CA. Combine it into
each user, so the users keep working in the `ha` and `cluster` topologies and with `victorialogs_http_auth_password`:

```yaml
vmauth_config:
  users:
    - "{{ {'username': 'ingest', 'password': vault_ingest_password, 'max_concurrent_requests': 64}
          | combine(vmauth_backend_route) }}"
    - "{{ {'username': 'query', 'password': vault_query_password, 'max_concurrent_requests': 16}
          | combine(vmauth_backend_route) }}"
```

Without backend credentials, fallback backends, and other insert backends, `vmauth_backend_route` is
`url_prefix: <vmauth_backend_url>`. Otherwise it is a `url_map`. `/insert/` paths go to `vmauth_insert_backend_urls`:
`vmauth_backend_url` in `single` and `ha`, and the insert nodes in `cluster`, picked by
`vmauth_insert_load_balancing_policy`. Other paths go to `vmauth_backend_url` and `vmauth_backend_fallback_urls`, the
select nodes in `cluster`, picked by `vmauth_backend_load_balancing_policy`. The backend credentials sit in each
`url_map` entry as an `Authorization` header, because vmauth passes the client header on over the `headers` of a user.

## Other authentication methods

`vmauth_config` takes users with `username` and `password`, `bearer_token`, `auth_token`, or `jwt`, next to each other
and next to single sign-on. To limit what a user can do, give it one route in `url_map`: `vmauth_insert_route` only
writes logs, and `vmauth_query_route` only opens the UI and runs queries. Both carry the backend credentials, but
`vmauth_insert_route` only with the default `vmauth_insert_backend_urls`: for other insert backends that need a login,
write the route yourself with an `Authorization` header. With `vmauth_backend_ca_file`, also add
`tls_ca_file: /etc/vmauth/backend-ca.crt` to the user.

```yaml
vmauth_config:
  users:
    - name: ingest
      username: ingest
      password: "{{ vault_ingest_password }}"
      url_map: ["{{ vmauth_insert_route }}"]
    - name: grafana
      bearer_token: "{{ vault_grafana_token }}"
      url_map: ["{{ vmauth_query_route }}"]
```

Do not combine `vmauth_backend_route` into such a user: it can add a `url_prefix`, which takes every path that the
`url_map` does not match. A `jwt` user takes either `oidc`, with which vmauth reads the keys from the provider, or static
keys. The role does not copy key files, so write static keys into `public_keys`. The
[VictoriaLogs guide](../../docs/victorialogs.md#authentication-methods) has examples for log agents, Grafana, and
services with a Keycloak client.

## Single sign-on

SSO needs vmauth v1.154.0 or later: v1.153.0 added SSO, and v1.154.0 fixed a race that failed logins with `Invalid
state parameter`. With `vmauth_sso_enabled: true`, a GET or HEAD request without credentials whose
`Host` matches `vmauth_sso_src_host` gets a vmauth login page with status 401, and the page sends the user to the
provider. Such requests no longer reach an `unauthorized_user` in `vmauth_config`, and a browser no longer shows a
password prompt for the default user. Other requests without credentials reach a configured `unauthorized_user`
route or get a 401 with a Basic authentication challenge. Log agents and other clients that send credentials with
each request work as before.

After the login, vmauth keeps the provider's ID token in the `_vmauth_sso` cookie and passes the user's requests to
`vmauth_backend_url` and the fallback backends, picked by `vmauth_backend_load_balancing_policy` as for the default
user, with the backend credentials and the CA of `vmauth_backend_route`. An SSO user reaches only the start page `/` and
the `/select/` paths, which hold the UI and the queries; vmauth answers other paths with an error. A browser sends the
session cookie with a form that a page of the same site submits, so the ingestion and deletion paths stay closed to it,
and log agents keep using their own users. Every SSO user can query every tenant: a request picks the tenant with the
`AccountID` and `ProjectID` headers. vmauth checks that a token comes from the provider and was issued to the client,
not whether it is an ID token or an access token.

vmauth sends the client secret to the token endpoint in the request body, as `client_secret_post`. Keycloak accepts
it; with another provider, register the client for that method.

A session lasts `vmauth_sso_session_duration`, or less when the ID token expires sooner; with Keycloak defaults, the ID
token expires after 5 minutes. A value under `1s`, such as `0s`, sets no limit of its own, so the session lasts as long
as the ID token. Browsers send the cookie to every port of the host, so give vmauth a hostname of its own and serve it
over HTTPS.

The role adds two entries to `vmauth_config`, so the users already there, such as the one that log agents use, keep
working:

- an `sso` entry with the issuer, the client, the two secrets, the session duration, and `insecure` from
  `vmauth_sso_insecure`. vmauth builds the redirect URI from `insecure` and the `Host` header of the request, so a
  proxy in front of vmauth must pass the original `Host` header;
- a user named `sso` with a `jwt` section. vmauth checks the `aud` claim only when a login completes. On later requests
  it checks only the expiry, the issuer, and the signature of the token, whether the token comes in the `Authorization`
  header or in the `_vmauth_sso` cookie. The user's `match_claims` therefore requires `vmauth_sso_client_id` in `aud`
  and in `azp`. Keycloak adds a client to the `aud` of the tokens that other clients get once the user has a role of
  that client, and `azp` names the client that got the token. `match_claims` also requires `vmauth_sso_issuer` in `iss`,
  so the tokens of another provider reach the JWT users in `vmauth_config` instead of being rejected by this user. The
  user's `default_vm_access_claim` lets in tokens without a `vm_access` claim, which Keycloak does not send. It sets no
  tenant, because the `url_prefix` of the user's route has no tenant placeholders. The user's empty `Cookie` header
  keeps the session cookie out of the requests to the backend. Its `Authorization` header carries the backend
  credentials or, without them, is empty, so the bearer token does not reach the backend either.

### Authorization

By default, every user who can log in to the client reaches the UI. `vmauth_sso_match_claims` adds claims to the
`match_claims` of the `sso` user, so vmauth lets in only the users whose token has all of them:

```yaml
vmauth_sso_match_claims:
  roles: viewer|admin
```

- The key is a claim name. A dot separates nested levels, as in `realm_access.roles`. Escape a dot inside a name with a
  backslash: the roles of the client `logs.ui` are in `resource_access.logs\.ui.roles`.
- The value is a [Go regular expression](https://pkg.go.dev/regexp/syntax) for the whole value. For a claim that holds a
  list, one matching element is enough. vmauth does not start when the expression is invalid.
- The role stops when a value is empty or a list, and when the mapping has `iss`, `aud`, or `azp`, which the role sets
  itself.

Keycloak leaves roles and groups out of the ID token until a mapper adds them. The
[VictoriaLogs guide](../../docs/victorialogs.md#restricting-access-by-role-group-or-attribute) describes the Keycloak
setup and has examples for roles, groups, attributes, and different access for different roles.

### Provider checks and certificates

Before vmauth starts, the role reads `<issuer>/.well-known/openid-configuration` from the host. It stops when the
document is unreadable, comes from another host or port after redirects, or names an issuer other than
`vmauth_sso_issuer`, because vmauth would then load no provider keys and every login would fail. vmauth follows
redirects only within the host and port of the issuer, so a TLS proxy must not redirect the discovery request elsewhere.
For an HTTPS issuer, it also stops when the document comes over HTTP or names an `authorization_endpoint`,
`token_endpoint`, or `jwks_uri` that is not HTTPS; behind a TLS proxy, make the provider publish its public HTTPS URL,
as the proxy settings of Keycloak do. When the host needs a proxy, set `https_proxy` in the `environment` of the play
for this check, and set `HTTPS_PROXY` and `NO_PROXY` in `vmauth_env` for vmauth, which reaches the provider from its
container. vmauth fetches the provider keys when it starts, then every 5 minutes. When the first fetch fails, SSO logins
fail and vmauth retries every 10 seconds until a fetch succeeds. When a later fetch fails, vmauth keeps the keys it has
and retries every 10 seconds.

For a provider whose certificate comes from a private CA, set `vmauth_sso_ca_file` to the PEM CA file on the host. The
role copies it to `<vmauth_config_dir>/sso-ca/` and sets `SSL_CERT_DIR` for the container to that directory,
`/etc/ssl/certs`, and `/etc/pki/tls/certs`, so vmauth trusts this CA and the CAs that the image keeps there. The CA
applies to the whole process, so the HTTPS backends in `vmauth_config` trust it too; give a route its own trust roots
with `tls_ca_file`. A changed CA file recreates the container. An image that sets `SSL_CERT_DIR` itself loses its value;
add that value and `/etc/vmauth/sso-ca` to `SSL_CERT_DIR` in `vmauth_env`, which replaces the one that the role sets.

To see why vmauth rejects a token, add `-logInvalidAuthTokens` to `vmauth_extra_args`. vmauth then writes the whole
credentials of rejected requests, Basic credentials included, to its log and to the body of the 401 response, so use
it only in an isolated test environment.

vmauth does not start when two JWT users have the same `match_claims`, so do not add a user with the claims of the `sso`
user to `vmauth_config`. vmauth tries the JWT users with more claims first, so a JWT user in `vmauth_config` whose
`match_claims` also match the tokens of `vmauth_sso_client_id`, such as one that checks only `iss`, no longer gets those
tokens; give such a user a client of its own. A token that `vmauth_sso_match_claims` denies still falls through to such
a user, which then lets it in. To change what the role generates beyond the settings above, set
`vmauth_sso_enabled: false` and write the `sso` section and the users in `vmauth_config` yourself. See
[the vmauth SSO documentation](https://docs.victoriametrics.com/victoriametrics/vmauth/#single-sign-on-sso).

## Old variable names

The old names from the VictoriaLogs playbooks, such as `vmauth_http_port`, still work. `vars/deprecated.yml` lists
them.
