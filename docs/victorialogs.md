# VictoriaLogs

`playbooks/victorialogs.yml` deploys single-node VictoriaLogs with vmalert and vmauth on each host of the
`victorialogs` inventory group. Log agents and users reach VictoriaLogs through vmauth, which checks credentials and
can serve HTTPS.

## Quick start

```yaml
# inventory.yml
victorialogs:
  hosts:
    logs-1:
      ansible_host: 10.0.0.10
  vars:
    vmauth_password: "{{ vault_vmauth_password }}"
    observability_tls_cert_source: selfsigned
```

```bash
ansible-playbook -i inventory.yml --ask-vault-pass qubership.observability.victorialogs
```

Define `vault_vmauth_password` in an encrypted vars file, such as `group_vars/victorialogs/vault.yml` created with
`ansible-vault create`, or put the password in the inventory directly for a test. The host needs Docker or Podman
running, unless `container_runtime_install: true` lets the playbook install it from the distribution packages: Docker
on Ubuntu, and Podman on Ubuntu 22.04 and later and on RHEL-like hosts.

The UI is at `https://10.0.0.10:8427/select/vmui/`. Log in as `admin` with `vmauth_password`.

From a checkout, run `ANSIBLE_ROLES_PATH=roles ansible-playbook -i inventory.yml --ask-vault-pass
playbooks/victorialogs.yml`.

## What runs on a host

| Component | Container | Host port | Role |
| --- | --- | --- | --- |
| VictoriaLogs | `victorialogs` | none; `127.0.0.1:9428` in host mode | [victorialogs](../roles/victorialogs/README.md) |
| vmalert | `vmalert` | none; `127.0.0.1:8880` in host mode | [vmalert](../roles/vmalert/README.md) |
| vmauth | `vmauth` | `0.0.0.0:8427` | [vmauth](../roles/vmauth/README.md) |

VictoriaLogs and vmalert have no authentication, so in bridge mode they publish no port. Clients reach VictoriaLogs
through vmauth. The default vmauth user routes only to VictoriaLogs, so the vmalert UI and API are reachable only from
the container network, such as with `docker exec vmauth wget -qO- http://vmalert:8880/api/v1/rules`, or through a
vmauth user that you add to `vmauth_config` with a `url_prefix` of `http://vmalert:8880`. Docker before 28.0 lets other
hosts on the same network reach ports published on `127.0.0.1`. To publish the ports anyway, set
`victorialogs_publish_port` or `vmalert_publish_port` to `true`.

vmauth serves `/health`, `/metrics`, and `/-/reload` on `127.0.0.1:8426` inside its container, or on the host in host
mode, not on `8427`. To scrape `/metrics`, in bridge mode set `vmauth_internal_listen_address: 0.0.0.0` and run the
collector on the `victorialogs` network, where it reaches `http://vmauth:8426/metrics`; the port stays unpublished. In
host mode, set `vmauth_internal_listen_address` to a host address that only trusted collectors reach. With
`vmauth_tls`, the listener serves HTTPS with the vmauth certificate: scrape over `https`, give the collector the
certificate as its CA, and set its TLS server name to a name in the certificate, because `vmauth` is not one.

Before the components, the playbook runs `host_prepare` (limits, sysctl, NTP, the host certificate) and
`container_runtime` (engine config and registry login).

## Settings

| Variable | Default | Description |
| --- | --- | --- |
| `victorialogs_target_hosts` | `victorialogs` | Inventory group or pattern of the play. |
| `victorialogs_deploy_mode` | `containers` | `containers` runs each component with `container_runtime`. `compose` runs them as one Docker Compose project, see [compose_stack](../roles/compose_stack/README.md). |
| `victorialogs_topology` | `single` | Only `single` is implemented. `ha` and `cluster` come in a later release. |
| `victorialogs_components` | `[victorialogs, vmalert, vmauth]` | Components to run. In containers mode, the playbook skips a component that you remove and leaves its running container alone. In compose mode, `up` removes the services that the list no longer has. |
| `observability_container_runtime` | `docker` | `docker` or `podman`. Compose mode needs Docker. |
| `observability_container_network_mode` | `bridge` | `bridge` puts the containers on the `victorialogs` network and publishes only the vmauth port; see [What runs on a host](#what-runs-on-a-host). `host` runs them in the host network. |
| `observability_tls_cert_source` | `none` | Host certificate for vmauth: `selfsigned`, `content`, `local_file`, or `existing`. See [host_prepare](../roles/host_prepare/README.md). |
| `observability_data_dir` | `/var/lib/observability` | Data root. VictoriaLogs keeps its data in `<root>/victorialogs/data`. |
| `observability_config_dir` | `/etc/observability` | Config root for `vmauth`, `vmalert`, `compose`, and `tls`. |
| `observability_image_registry` | `""` | Registry to log in to. Name a mirror in the image references too, such as `victorialogs_image`. |

The role pages linked in the table above list the rest of the settings.

## Disk space

VictoriaLogs drops its oldest daily partitions when the filesystem that holds its data is more than
`victorialogs_retention_max_disk_usage_percent` (`80`) full. It turns read-only, and stops taking logs, when free space
drops below `victorialogs_min_free_disk_space` (`5GiB`). For retention to free space before ingestion stops, the
space that the percentage leaves free must be larger than the minimum: with the defaults, a volume of at least 25 GiB.
For a smaller volume, lower the percentage or the minimum. VictoriaLogs checks the usage periodically and always keeps
the last two days of data, so a small volume with a high ingestion rate can still fill up. Keep the data on its own
volume.

## Sending logs

Agents send logs to vmauth with the vmauth credentials. For Fluent Bit, use the `http` output. With TLS, the agent must
trust the vmauth certificate: for the self-signed one, copy `<observability_config_dir>/tls/<host>.crt` from the
VictoriaLogs host to the agent and point `tls.ca_file` at it. `host` must be a name or address in the certificate:
the self-signed one covers `ansible_host` and `inventory_hostname`, see `host_prepare_tls_san`. Without a certificate
source, drop the `tls` lines.

```text
[OUTPUT]
    name               http
    match              *
    host               10.0.0.10
    port               8427
    tls                on
    tls.verify         on
    tls.verify_hostname on
    tls.ca_file        /etc/fluent-bit/victorialogs.crt
    http_user          admin
    http_passwd        ${VMAUTH_PASSWORD}
    uri                /insert/jsonline?_stream_fields=stream&_msg_field=log&_time_field=date
    format             json_lines
    json_date_key      date
    json_date_format   iso8601
    compress           gzip
```

The collection's `fluentbit` role gets a VictoriaLogs output in a later release.

## Deploy modes

Both modes run the same containers with the same settings, directories, and networks, so a host can switch modes.
Before you switch, remove the containers of the other mode. Stop them first and give VictoriaLogs time to flush the
logs it received to disk: `docker rm -f` kills it without the flush. With the default names and paths:

```bash
# Before compose mode
docker stop -t 60 victorialogs vmalert vmauth
docker rm victorialogs vmalert vmauth
# Before containers mode
docker compose -f /etc/observability/compose/victorialogs/compose.yml down -t 60
```

If the inventory changes `victorialogs_container_name`, `vmalert_container_name`, `vmauth_container_name`,
`observability_config_dir`, or `compose_stack_dir`, use the deployed names and path instead.

Compose mode needs the Docker Compose plugin 2.18.0 or later. Check it with `docker compose version` before you remove
the old containers:

- On Ubuntu, set `container_runtime_install: true` to install Docker and the plugin from the distribution packages,
  or set `compose_stack_install: true` when Docker is already installed.
- On RHEL-like hosts, `container_runtime` does not install Docker. Install `docker-ce` from the Docker repository,
  keep `container_runtime_install: false`, and set `compose_stack_install: true` to install `docker-compose-plugin`
  from the same repository, or install it yourself. On EL8, Ansible cannot install packages, so install
  `docker-compose-plugin` before the run and keep `compose_stack_install: false`.
- With Docker CE on Ubuntu, `compose_stack_install: true` installs `docker-compose-plugin` from the Docker repository
  instead of `docker-compose-v2`, which can pull in the conflicting `docker.io` package.

## Single sign-on

vmauth can log users in to the UI through Keycloak or another OpenID Connect provider. Log agents still log in with
the password of the default user.

1. In the realm, create a client with client authentication on and the standard flow enabled.
2. Add `https://<vmauth host>:8427/_vmauth/sso/callback` to the valid redirect URIs of the client. The host and port
   are those that users open, such as those of a TLS proxy in front of vmauth. Behind a TLS proxy, use the `https`
   URL that the browser opens, and have the proxy pass the original `Host` header. When users open vmauth over HTTP
   with no proxy in front, set `vmauth_sso_insecure: true` and use the `http` URL; the browser then gets the ID token
   over HTTP. Add one URI for each address that users open, such as a DNS name and an IP address.
3. In the advanced settings of the client, set the Access Token Lifespan to the session length you want, such as 1
   hour; the realm default is 5 minutes. A session ends when the ID token expires, and Keycloak issues no ID token
   that outlives the user's Keycloak session, so SSO Session Max of the realm and Client Session Max of the client
   must be at least as long.
4. Set the SSO variables for the `victorialogs` hosts:

   ```yaml
   vmauth_sso_enabled: true
   vmauth_sso_issuer: https://keycloak.example.com/realms/logs
   vmauth_sso_client_id: victorialogs
   vmauth_sso_client_secret: "{{ vault_vmauth_sso_client_secret }}"
   vmauth_sso_cookie_secret: "{{ vault_vmauth_sso_cookie_secret }}"
   # Only for a Keycloak certificate from a private CA.
   vmauth_sso_ca_file: /etc/pki/keycloak-ca.crt
   ```

   Generate the cookie secret with `openssl rand -base64 32`. `vmauth_sso_issuer` must equal the `iss` claim that
   Keycloak puts in tokens for browser logins, which Keycloak builds from its hostname setting. The role stops when
   the issuer that Keycloak publishes differs. vmauth accepts an ID token only when its `iss` claim equals the issuer,
   its `aud` claim contains the client, and its `azp` claim is the client. Keycloak sets all three; with another
   provider, check that its ID tokens carry `azp`.

5. Run the playbook. Open `/select/vmui/` at the scheme, host, and port of the redirect URI from step 2, such as
   `https://<vmauth host>:8427/select/vmui/`, and select **Login with SSO**.

Every user that the realm lets log in to the client gets the UI, with no roles or groups checked. A session lasts
`vmauth_sso_session_duration`, 1 hour by default, or less when the ID token expires sooner; a value under `1s`, such as
`0s`, leaves the session to the ID token. Then the UI shows the login page again. vmauth has no logout. The
[vmauth role](../roles/vmauth/README.md#single-sign-on) describes what the role generates, how it changes requests
without credentials, and how vmauth handles provider outages.

## Upgrading from the VictoriaLogs playbooks

See [the migration guide](migration.md#victorialogs-playbooks).
