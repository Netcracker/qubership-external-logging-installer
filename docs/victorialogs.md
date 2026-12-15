# VictoriaLogs

`playbooks/victorialogs.yml` deploys single-node VictoriaLogs with vmalert and vmauth on each host of the
`victorialogs` inventory group. Log agents and users reach VictoriaLogs through vmauth, which checks credentials and
can serve HTTPS. In the `ha` topology the hosts keep copies of the same logs, and reads go on while one host is down;
see [High availability](#high-availability). In the `cluster` topology the logs are spread over storage nodes, and
separate nodes take inserts and answer queries; see [Cluster](#cluster).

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

The same inventory in INI format:

```ini
# inventory.ini
[victorialogs]
logs-1 ansible_host=10.0.0.10

[victorialogs:vars]
vmauth_password="{{ vault_vmauth_password }}"
observability_tls_cert_source=selfsigned
```

```bash
ansible-playbook -i inventory.yml --ask-vault-pass qubership.observability.victorialogs
```

With the INI file, pass `-i inventory.ini` instead.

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
| VictoriaLogs | `victorialogs` | none; `127.0.0.1:9428` in host mode; `<advertise address>:9428` in `ha` and `cluster` | [victorialogs](../roles/victorialogs/README.md) |
| VictoriaLogs storage node, in `cluster` | `victorialogs-storage` | `<advertise address>:9491` | [victorialogs](../roles/victorialogs/README.md) |
| vmalert | `vmalert` | none; `127.0.0.1:8880` in host mode | [vmalert](../roles/vmalert/README.md) |
| vmauth | `vmauth` | `0.0.0.0:8427` | [vmauth](../roles/vmauth/README.md) |
| Fluent Bit, when `victorialogs_components` lists `fluentbit` | `fluentbit` | `0.0.0.0:2020` | [fluentbit](../roles/fluentbit/README.md) |

VictoriaLogs and vmalert have no authentication, so in bridge mode they publish no port. Clients reach VictoriaLogs
through vmauth. In the `ha` and `cluster` topologies VictoriaLogs requires basic authentication, and the other hosts
connect to it at the advertise address. It listens on the advertise address when that is an IPv4 address, and on all
IPv4 addresses when it is a name; see [High availability](#high-availability). Open these ports between the hosts:

- In `ha`, `victorialogs_port` (`9428`) on every host, for vmauth, vmalert, and Fluent Bit on the other hosts.
- In `cluster`, `victorialogs_port` (`9428`) on the insert and select hosts, for vmauth and Fluent Bit on the other
  hosts, and `victorialogs_storage_port` (`9491`) on the storage hosts, for the insert and select nodes.

The default vmauth user routes only to VictoriaLogs, so the vmalert UI and API are reachable only from the container
network, such as with `docker exec vmauth wget -qO- http://vmalert:8880/api/v1/rules`, or through a vmauth user that
you add to `vmauth_config` with a `url_prefix` of `http://vmalert:8880`. Docker before 28.0 lets other hosts on the
same network reach ports published on `127.0.0.1`. To publish the ports anyway, set `victorialogs_publish_port` or
`vmalert_publish_port` to `true`. Fluent Bit serves health and metrics on port `2020`
without authentication either. In bridge mode, set `fluentbit_publish_port: false` to keep the port unpublished, or
`fluentbit_listen_address` to publish it on one host address. In host mode nothing is published: Fluent Bit listens
on `fluentbit_listen_address`, `0.0.0.0` by default, so set it to `127.0.0.1` or to the address that your collectors
use.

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
| `victorialogs_topology` | `single` | `single` runs an independent VictoriaLogs on each host. `ha` keeps a copy of every log on each host; see [High availability](#high-availability). `cluster` spreads the logs over storage nodes; see [Cluster](#cluster). |
| `victorialogs_components` | `[victorialogs, vmalert, vmauth]`; in `cluster`, by the groups of the host, see [Cluster](#cluster) | Components to run. Add `fluentbit` to send the logs of the VictoriaLogs host to the local VictoriaLogs, in `ha` to every host of the group, and in `cluster` to the local insert node, or to the first host of the insert group when the host runs none. In containers mode, the playbook skips a component that you remove and leaves its running container alone. In compose mode, `up` removes the services that the list no longer has. |
| `observability_container_runtime` | `docker` | `docker` or `podman`. Compose mode needs Docker. |
| `observability_container_network_mode` | `bridge` | `bridge` puts the containers on the `victorialogs` network and publishes only the vmauth port, the Fluent Bit port when Fluent Bit runs, the VictoriaLogs port in `ha` and `cluster`, and the storage port in `cluster`; see [What runs on a host](#what-runs-on-a-host). `host` runs them in the host network. |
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

Agents send logs to vmauth with the vmauth credentials. To give them a user that can only write, see
[Authentication methods](#authentication-methods). `playbooks/log_agents.yml` runs Fluent Bit on the hosts of
the `log_agents` group, or of the group or pattern in `log_agents_target_hosts`; its `victorialogs` output sends every
record to each target in `fluentbit_victorialogs_targets`. See [the `fluentbit` role](../roles/fluentbit/README.md)
for the other settings.

```yaml
# inventory.yml, next to the victorialogs group of the quick start
log_agents:
  hosts:
    app-1: { ansible_host: 10.0.0.21 }
  vars:
    observability_container_runtime: docker
    fluentbit_output: victorialogs
    fluentbit_victorialogs_password: "{{ vault_vmauth_password }}"
    fluentbit_victorialogs_targets:
      - host: 10.0.0.10
        tls: true
        # The self-signed certificate of the VictoriaLogs host, copied to the agent.
        ca_file: /etc/pki/victorialogs/10.0.0.10.crt
```

In INI format, a `[group:vars]` value is a string unless it parses as a Python literal, so a list of targets with
`true` in it stays a string. Keep the targets in a YAML file under `group_vars` next to the inventory:

```ini
# inventory.ini, next to the victorialogs group of the quick start
[log_agents]
app-1 ansible_host=10.0.0.21

[log_agents:vars]
observability_container_runtime=docker
fluentbit_output=victorialogs
fluentbit_victorialogs_password="{{ vault_vmauth_password }}"
```

```yaml
# group_vars/log_agents.yml, next to inventory.ini
fluentbit_victorialogs_targets:
  - host: 10.0.0.10
    tls: true
    # The self-signed certificate of the VictoriaLogs host, copied to the agent.
    ca_file: /etc/pki/victorialogs/10.0.0.10.crt
```

```bash
ansible-playbook -i inventory.yml --ask-vault-pass qubership.observability.log_agents
```

The agents read `vault_vmauth_password` too, so define it where both groups see it, such as
`group_vars/all/vault.yml` created with `ansible-vault create`, instead of `group_vars/victorialogs/vault.yml`.

With TLS, the agent must trust the vmauth certificate: for the self-signed one, copy
`<observability_config_dir>/tls/<host>.crt` from the VictoriaLogs host to the agent and set `ca_file` to it. `host`
must be a name or address in the certificate: the self-signed one covers `ansible_host` and `inventory_hostname`, see
`host_prepare_tls_san`. Without a certificate source, leave out `tls` and `ca_file`.

Another agent uses the same endpoint. For Fluent Bit without the role, the `http` output looks like this:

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

## High availability

VictoriaLogs does not replicate data itself. In the `ha` topology, each host of the group runs the same stack as in
`single`, and the log agents write every record to every host, so each host holds a full copy:

- Fluent Bit sends to each target in `fluentbit_victorialogs_targets` with its own buffer and retries, so a host that
  was down gets the records that were buffered for it after it returns, up to `fluentbit_victorialogs_total_limit_size`
  and `fluentbit_victorialogs_retry_limit`. Records that an agent drops do not reach that host, so the copies can
  differ after a long outage.
- vmauth on each host sends inserts to the local VictoriaLogs only, and every other request, such as queries and the
  UI, to the local VictoriaLogs first and to the other hosts when it does not answer. vmauth resends only request
  bodies up to 16 KiB, so a longer POST query fails with 503 instead. To raise that limit, add
  `-maxRequestBodySizeToRetry=<size>`, such as `-maxRequestBodySizeToRetry=1MiB`, to `vmauth_extra_args`.
- vmalert on each host evaluates the rules against the local VictoriaLogs. Set `vmalert_notifier_url` to the same
  Alertmanager on every host: every host then sends the same alerts, and Alertmanager removes the duplicates. Without
  it, vmalert evaluates the rules and sends no alerts.
- The playbook runs no keepalived and sets up no virtual IP. Point readers, such as Grafana, at vmauth on one of the
  hosts, or at a load balancer in front of them. Point agents at every host.

vmauth on one host connects to VictoriaLogs on the others, so in `ha` VictoriaLogs listens on
`observability_advertise_address` (in bridge mode the role publishes its port there) and requires basic
authentication with `victorialogs_http_auth_password`. vmauth, vmalert, and the local Fluent Bit send those
credentials; clients still use the vmauth credentials. Set `observability_advertise_address` to an IPv4 address, or a
name, that the other hosts reach. It defaults to `ansible_host`, and the playbook reads it for every host of the group
from the inventory, so it must not depend on gathered facts.

The `ha` default of `victorialogs_listen_address` is the advertise address, or `0.0.0.0` when it is a name, instead of
the `127.0.0.1` of `single`. An address that the inventory sets stays, so when you move from `single`, remove it or
set an address that accepts connections on the advertise address. The role rejects a loopback address in `ha`. In
bridge mode, also remove a `victorialogs_publish_port: false` that the inventory keeps from `single`, or set it to
`true`: `ha` publishes the port by default, and the role rejects `false`.

Every host of the group sends its own `victorialogs_http_auth_username` and `victorialogs_http_auth_password` to the
other hosts, so set the same pair for all of them, such as in the group variables. While the hosts have different
passwords, such as during a run that has reached only some of them, requests between those hosts fail with 401:
vmauth cannot read from the other hosts when the local VictoriaLogs is down, and the local Fluent Bit drops the records
that another host rejects, so that host never gets them. Run the playbook on all hosts to change the password; new
records then reach every host again.

```yaml
# inventory.yml
victorialogs:
  hosts:
    logs-1: { ansible_host: 10.0.0.11 }
    logs-2: { ansible_host: 10.0.0.12 }
  vars:
    victorialogs_topology: ha
    victorialogs_http_auth_password: "{{ vault_victorialogs_password }}"
    vmauth_password: "{{ vault_vmauth_password }}"
    # Certificates that one CA signed, each for the host address. See host_prepare for the sources.
    observability_tls_cert_source: local_file
    host_prepare_tls_cert_file: "{{ inventory_dir }}/pki/{{ inventory_hostname }}.crt"
    host_prepare_tls_key_file: "{{ inventory_dir }}/pki/{{ inventory_hostname }}.key"
    victorialogs_tls: true
    victorialogs_tls_ca_file: /etc/pki/observability/ca.crt
    # The Alertmanager that receives the alerts of every host.
    vmalert_notifier_url: http://10.0.0.30:9093

log_agents:
  hosts:
    app-1: { ansible_host: 10.0.0.21 }
  vars:
    fluentbit_output: victorialogs
    fluentbit_victorialogs_password: "{{ vault_vmauth_password }}"
    fluentbit_victorialogs_targets:
      - { host: 10.0.0.11, tls: true, ca_file: /etc/pki/observability/ca.crt }
      - { host: 10.0.0.12, tls: true, ca_file: /etc/pki/observability/ca.crt }
```

The same inventory in INI format, with the agent targets in `group_vars/log_agents.yml` as in
[Sending logs](#sending-logs):

```ini
# inventory.ini
[victorialogs]
logs-1 ansible_host=10.0.0.11
logs-2 ansible_host=10.0.0.12

[victorialogs:vars]
victorialogs_topology=ha
victorialogs_http_auth_password="{{ vault_victorialogs_password }}"
vmauth_password="{{ vault_vmauth_password }}"
observability_tls_cert_source=local_file
host_prepare_tls_cert_file="{{ inventory_dir }}/pki/{{ inventory_hostname }}.crt"
host_prepare_tls_key_file="{{ inventory_dir }}/pki/{{ inventory_hostname }}.key"
victorialogs_tls=true
victorialogs_tls_ca_file=/etc/pki/observability/ca.crt
vmalert_notifier_url=http://10.0.0.30:9093

[log_agents]
app-1 ansible_host=10.0.0.21

[log_agents:vars]
fluentbit_output=victorialogs
fluentbit_victorialogs_password="{{ vault_vmauth_password }}"
```

```yaml
# group_vars/log_agents.yml, next to inventory.ini
fluentbit_victorialogs_targets:
  - { host: 10.0.0.11, tls: true, ca_file: /etc/pki/observability/ca.crt }
  - { host: 10.0.0.12, tls: true, ca_file: /etc/pki/observability/ca.crt }
```

The settings of the `ha` topology:

| Variable | Default | Description |
| --- | --- | --- |
| `victorialogs_ha_group` | `victorialogs` | Inventory group of the hosts that keep copies. At least two hosts. |
| `observability_advertise_address` | `ansible_host` | Address that the other hosts use for this one. |
| `victorialogs_http_auth_password` | required | Password of the user `victorialogs_http_auth_username` (`victorialogs`) that VictoriaLogs requires on every path but `/health`. Keep it in a vault. |
| `victorialogs_tls` | `false` | Serve HTTPS from VictoriaLogs with the host certificate. The certificate must cover `observability_advertise_address`. |
| `victorialogs_tls_ca_file` | `""` | Path on each host of the CA that signed the certificates of all hosts. Required with `victorialogs_tls`. The self-signed certificates of `host_prepare` have no common CA: with them, set `victorialogs_tls_cert_file` and `victorialogs_tls_key_file` to certificates that the CA signed. |

Without `victorialogs_tls`, the traffic between the hosts, the node password included, is plain HTTP. Use it only on
a network that you trust.

A run limited with `--limit` configures the hosts it reaches, and still lists every host of the group as a peer.
To add a host, add it to the group and run the playbook on all hosts, so vmauth on the old hosts learns about it.
Then add it to `fluentbit_victorialogs_targets` of the external agents and run the `log_agents` playbook again.
Otherwise the new host misses their records, and so do readers that query it. A new host starts empty: it has only
the records that agents send after they learn about it.

Moving from `single` to `ha` copies no records either: each host keeps the records that it had, and only the records
sent after the move are on every host. A reader sees the records of the host that it queries, so to read the older
records, query each host.

Before the move, check `vmauth_config` for users with a `url_prefix` that points to the local VictoriaLogs, such as the
separate ingestion and query users of the 0.29.0 example. Those users keep sending to their old endpoint without the
node credentials, so in `ha` VictoriaLogs rejects them, and with `victorialogs_tls` it also expects HTTPS. Combine
`vmauth_backend_route` into each of them instead, as in
[Separate ingestion and queries](../roles/vmauth/README.md#separate-ingestion-and-queries). Leave the users of other
services, such as the vmalert user of that example, as they are.

Also remove `vmauth_backend_url` and `vmalert_datasource_url` when they point to the local VictoriaLogs, such as the
`http://victorialogs:9428` of the [migration guide](migration.md). With those overrides, vmauth and vmalert keep
sending requests without the node credentials, so in `ha` VictoriaLogs rejects them, and vmauth reads from no peer.
With the defaults, both use the local node with the node credentials and `victorialogs_tls_ca_file`, and vmauth
falls back to the peers. Keep the overrides that point to other services.

During the move, VictoriaLogs can require the node credentials before vmauth loads its new routes. In that gap, vmauth
passes on the credentials of the agents, VictoriaLogs rejects them with 401, and Fluent Bit drops those records. Pause
the agents for the move:

1. Stop Fluent Bit on every agent that sends to these hosts, and on the hosts themselves when `victorialogs_components`
   lists `fluentbit`: `docker stop fluentbit`, or `podman stop fluentbit` with Podman. Fluent Bit keeps its read
   positions and its buffer on disk, so it goes on from where it stopped.
   Keep log rotation out of the pause. Fluent Bit reads only the paths of its inputs, such as `/var/log/syslog` and
   `/var/lib/docker/containers/*/*-json.log`, so after the restart it does not read a file that was rotated while it
   was stopped: the records written there during the pause stay only in that rotated file on the host. Stop
   `logrotate.timer`, or the `logrotate` cron job, for the move and start it again afterward. auditd, and Docker with
   `max-size`, rotate their logs by size, so keep the pause short.
2. Remove `fluentbit_victorialogs_targets`, `fluentbit_http_host`, and `fluentbit_http_port` from the inventory of
   the VictoriaLogs hosts, unless `fluentbit_http_host` is `vlsingle`. A target that the inventory pins, such as
   `victorialogs:9428` without credentials, stays after the move, and VictoriaLogs rejects it with 401. The default
   targets are every host, with the node credentials.
   With `fluentbit_keep_custom_config: true`, the playbook writes no Fluent Bit config and keeps the files on the
   hosts. Update their VictoriaLogs outputs to every host, with the node credentials, and with `victorialogs_tls`
   with HTTPS and the CA, or set `fluentbit_keep_custom_config` to `false` for the move.
3. Run the playbook with `victorialogs_topology: ha`. It starts the local Fluent Bit again with its new targets.
4. Set `fluentbit_victorialogs_targets` of the agents to every host, as in the example above, but do not run the
   `log_agents` playbook yet. Every target gets `fluentbit_victorialogs_user` and `fluentbit_victorialogs_password`,
   so vmauth on every host must accept them. When the hosts keep different vmauth users, set `user` and `password` on
   each target.
5. On each host, send a test record through vmauth with the user and password that the agents send to that host, and
   read it back with a reader. The marker is new for each host and each attempt, and with `--fail` an error status
   fails the command. `curl` asks for the passwords, so they stay out of the shell history:

   ```bash
   marker="cutover-<host>-$(date +%s)"
   curl --fail -sS -u '<agent-user>' --cacert <ca> -H 'Content-Type: application/stream+json' \
     --data-binary "{\"_msg\": \"$marker\"}" https://<host>:<vmauth-port>/insert/jsonline
   curl --fail -sS -u '<reader-user>' --cacert <ca> \
     --data-urlencode "query=_msg:=\"$marker\"" https://<host>:<vmauth-port>/select/logsql/query
   ```

   The read must return the record; repeat it for a few seconds if it comes back empty. vmauth sends the insert only
   to the local VictoriaLogs, so an insert that did not land there stays missing even when the read falls back to
   another host. The vmauth port is `vmauth_port`, 8427 by default. Without `vmauth_tls`, use `http://` and leave out
   `--cacert`.
6. To check the local Fluent Bit, read the same way from each host, which answers from its own copy, the records of
   every other host, such as `query=_time:5m hostname:"<other-host>"`. The `hostname` field holds the hostname of the
   sending host. To check vmalert, read its rules on each host:

   ```bash
   docker exec vmauth wget -qO- http://vmalert:8880/api/v1/rules
   ```

   Use `podman exec` with Podman, and `http://127.0.0.1:<vmalert_port>` in host mode. Every rule must have an empty
   `lastError` and a `lastEvaluation` after the run.
7. When every host passes, run the `log_agents` playbook, which starts Fluent Bit on the agents again. On agents with
   `fluentbit_keep_custom_config: true`, the playbook keeps their old outputs, which send only to the old host: update
   their VictoriaLogs outputs to every host first, or set `fluentbit_keep_custom_config` to `false`. Then read from
   each host a new record of each agent, such as `query=_time:5m hostname:"<agent>"`.

`victorialogs_ha_group` decides which hosts are peers, and `victorialogs_target_hosts` which hosts the play runs on.
Ansible picks the hosts of the play before it reads the inventory variables, so for a group outside `victorialogs`,
set `victorialogs_ha_group` in the inventory and pass `victorialogs_target_hosts` on the command line:

```bash
ansible-playbook -i inventory.yml --ask-vault-pass -e victorialogs_target_hosts=logs_ha \
  qubership.observability.victorialogs
```

## Cluster

In the `cluster` topology VictoriaLogs runs as three kinds of nodes, one kind for each inventory group:

- Storage nodes, in `victorialogs_storage`, keep the data. Each log stream goes to one storage node, so more storage
  nodes add capacity, not copies.
- Insert nodes, in `victorialogs_insert`, take logs and spread them over the storage nodes.
- Select nodes, in `victorialogs_select`, answer queries with the logs of all storage nodes.

Make the three groups children of `victorialogs`. A host can be in more than one group. A host in both the insert and
select groups runs one node for both. A host in the storage group and in the insert or select group runs two
containers: `victorialogs-storage` on `victorialogs_storage_port` (`9491`), and `victorialogs` on `victorialogs_port`
(`9428`).

| Groups of the host | Components |
| --- | --- |
| storage only | storage node |
| insert | insert node and vmauth |
| select | select node, vmalert, and vmauth |

`victorialogs_components` replaces these defaults on the hosts where you set it. The components work together like
this:

- vmauth sends requests under `/insert/` to the insert nodes and every other request, such as queries and the UI, to
  the select nodes. It tries the node on its own host first, and the others when that node does not answer. A host
  without a node of the kind picks the least loaded one. vmauth resends only request bodies up to 16 KiB, so a larger
  insert batch fails with 503 instead of going to another insert node; raise the limit as in
  [High availability](#high-availability). Agents must use ingestion paths under `/insert/`, such as the
  `/insert/jsonline` of Fluent Bit: a select node rejects ingestion on other paths.
- vmalert on each select host evaluates the rules against the local select node. Set `vmalert_notifier_url` to the
  same Alertmanager on every select host: every select host then sends the same alerts, and Alertmanager removes the
  duplicates. Without it, vmalert evaluates the rules and sends no alerts.
- Fluent Bit, when `victorialogs_components` lists it, sends the host logs to one insert node: the local one, or the
  first host of `victorialogs_insert`.
- Point each agent at vmauth on one insert or select host, or at a load balancer in front of them: the cluster stores
  a record once for every target that sends it. Point readers at vmauth on any of these hosts.

The nodes connect to each other at `observability_advertise_address`, as in [High availability](#high-availability),
and require basic authentication. The insert and select nodes reach the storage nodes with the same
`victorialogs_http_auth_password`, so set it once for the whole group. With `victorialogs_tls`, the insert and select
nodes verify the storage nodes with `victorialogs_tls_ca_file`.

VictoriaLogs does not replicate data, so a storage node that is down affects the whole cluster:

- Insert nodes send new logs to the other storage nodes.
- Select nodes fail queries with `502 Bad Gateway` until the node returns. With
  `victorialogs_allow_partial_response: true` they answer without the logs of the missing node instead. The setting
  is a default: a query with the `allow_partial_response` argument overrides it for that query.
- The logs on a storage node whose disk is lost are gone. To keep copies, run two clusters and send the logs to both:
  see [Two clusters](#two-clusters).

```yaml
# inventory.yml
victorialogs:
  hosts:
    logs-1: { ansible_host: 10.0.0.11 }
    logs-2: { ansible_host: 10.0.0.12 }
    logs-3: { ansible_host: 10.0.0.13 }
  children:
    victorialogs_storage:
      hosts: { logs-1: {}, logs-2: {}, logs-3: {} }
    victorialogs_insert:
      hosts: { logs-1: {}, logs-2: {} }
    victorialogs_select:
      hosts: { logs-1: {}, logs-2: {} }
  vars:
    victorialogs_topology: cluster
    victorialogs_http_auth_password: "{{ vault_victorialogs_password }}"
    vmauth_password: "{{ vault_vmauth_password }}"
    # Certificates that one CA signed, each for the host address. See host_prepare for the sources.
    observability_tls_cert_source: local_file
    host_prepare_tls_cert_file: "{{ inventory_dir }}/pki/{{ inventory_hostname }}.crt"
    host_prepare_tls_key_file: "{{ inventory_dir }}/pki/{{ inventory_hostname }}.key"
    victorialogs_tls: true
    victorialogs_tls_ca_file: /etc/pki/observability/ca.crt

log_agents:
  hosts:
    app-1: { ansible_host: 10.0.0.21 }
  vars:
    fluentbit_output: victorialogs
    fluentbit_victorialogs_password: "{{ vault_vmauth_password }}"
    fluentbit_victorialogs_targets:
      - { host: 10.0.0.11, tls: true, ca_file: /etc/pki/observability/ca.crt }
```

Here `logs-1` and `logs-2` run a storage node and a node for inserts and queries, with vmalert and vmauth. `logs-3`
runs only a storage node. The agents write to vmauth on `logs-1`. The same inventory in INI format, with the agent
targets in `group_vars/log_agents.yml` as in [Sending logs](#sending-logs):

```ini
# inventory.ini
[victorialogs]
logs-1 ansible_host=10.0.0.11
logs-2 ansible_host=10.0.0.12
logs-3 ansible_host=10.0.0.13

[victorialogs_storage]
logs-1
logs-2
logs-3

[victorialogs_insert]
logs-1
logs-2

[victorialogs_select]
logs-1
logs-2

[victorialogs:children]
victorialogs_storage
victorialogs_insert
victorialogs_select

[victorialogs:vars]
victorialogs_topology=cluster
victorialogs_http_auth_password="{{ vault_victorialogs_password }}"
vmauth_password="{{ vault_vmauth_password }}"
observability_tls_cert_source=local_file
host_prepare_tls_cert_file="{{ inventory_dir }}/pki/{{ inventory_hostname }}.crt"
host_prepare_tls_key_file="{{ inventory_dir }}/pki/{{ inventory_hostname }}.key"
victorialogs_tls=true
victorialogs_tls_ca_file=/etc/pki/observability/ca.crt

[log_agents]
app-1 ansible_host=10.0.0.21

[log_agents:vars]
fluentbit_output=victorialogs
fluentbit_victorialogs_password="{{ vault_vmauth_password }}"
```

```yaml
# group_vars/log_agents.yml, next to inventory.ini
fluentbit_victorialogs_targets:
  - { host: 10.0.0.11, tls: true, ca_file: /etc/pki/observability/ca.crt }
```

The settings of the `cluster` topology, next to the ones that [High availability](#high-availability) lists, except
`victorialogs_ha_group`:

| Variable | Default | Description |
| --- | --- | --- |
| `victorialogs_storage_group` | `victorialogs_storage` | Inventory group of the storage nodes. At least one host. |
| `victorialogs_insert_group` | `victorialogs_insert` | Inventory group of the insert nodes. At least one host. |
| `victorialogs_select_group` | `victorialogs_select` | Inventory group of the select nodes. At least one host. |
| `victorialogs_storage_port` | `9491` | Port of the storage node. The other hosts read it from the inventory, so set it there. It must differ from `victorialogs_port` on a host that runs both nodes. |
| `victorialogs_allow_partial_response` | `false` | Answer queries while a storage node is down, without its logs. |

To add a storage node, add the host to the group and deploy it first, so that the other hosts do not restart with a
node that is not up yet: their select nodes would then fail queries with 502. Run the playbook with
`--limit <new-host>`, and check from each insert and select host that it answers with the node credentials:

```bash
# With the default user and port; without victorialogs_tls, use http:// and drop --cacert
curl --fail -sS -u victorialogs --cacert <ca> https://<new-host>:9491/select/logsql/query -d 'query=*' -d limit=1
```

Then run the playbook on all hosts. The insert and select nodes restart with the new list, on all hosts at once, so
inserts and queries fail until they are up again. To keep them served, run the playbook in batches with `--limit`, so
that each batch leaves an insert node and a select node of another host up. New logs then go to all storage nodes,
and the old logs stay where they are. Do not remove a storage node that holds logs you need: the select nodes then no
longer read them.

### Moving to the cluster topology

A host of the `single` or `ha` topology keeps its data in the `victorialogs` container. In `cluster` that name belongs
to the insert and select node, and the storage node, `victorialogs-storage`, mounts the same data directory. The
playbook stops on a host where the old container still holds the data, so stop and remove it first:

```bash
docker stop -t 60 victorialogs
docker rm victorialogs
```

Use `podman` with Podman, and `docker compose -f /etc/observability/compose/victorialogs/compose.yml down -t 60` in
compose mode. Then:

- On a host in the storage group, the storage node keeps the old logs, and the select nodes read them.
- On a host outside the storage group, the old logs stay in `victorialogs_storage_dir`, and the select nodes do not
  read them. To keep them readable, add the host to the storage group as well.
- From `ha`, every host holds a copy of all the old logs, so a query over that time returns each old record once per
  storage node. Keep the old logs on one storage host only, or start the cluster with empty storage.
- In containers mode, the playbook leaves the containers of components that a host no longer runs. Stop and remove
  `vmalert` on a host without a select node, and `vmauth` on a host without an insert or select node. Use the names
  in `vmalert_container_name` and `vmauth_container_name` if the inventory sets them. Compose mode removes them.
- Log agents need one target per cluster, as in [Cluster](#cluster). An agent that keeps the target list of `ha`
  writes each record once per target. Change `fluentbit_victorialogs_targets` and run `playbooks/log_agents.yml`.

### Two clusters

For copies of every log, deploy two clusters and have the agents write to both, as in the `ha` topology. Give each
cluster its own parent group and child groups, and name the child groups in the group variables:

```yaml
# inventory.yml
logs_a:
  children:
    logs_a_storage: { hosts: { logs-a1: {}, logs-a2: {} } }
    logs_a_query: { hosts: { logs-a1: {}, logs-a2: {} } }
  vars:
    victorialogs_topology: cluster
    victorialogs_storage_group: logs_a_storage
    victorialogs_insert_group: logs_a_query
    victorialogs_select_group: logs_a_query
    victorialogs_http_auth_password: "{{ vault_logs_a_password }}"
    vmauth_password: "{{ vault_logs_a_vmauth_password }}"
logs_b:
  children:
    logs_b_storage: { hosts: { logs-b1: {}, logs-b2: {} } }
    logs_b_query: { hosts: { logs-b1: {}, logs-b2: {} } }
  vars:
    victorialogs_topology: cluster
    victorialogs_storage_group: logs_b_storage
    victorialogs_insert_group: logs_b_query
    victorialogs_select_group: logs_b_query
    victorialogs_http_auth_password: "{{ vault_logs_b_password }}"
    vmauth_password: "{{ vault_logs_b_vmauth_password }}"
```

Run the playbook once for each cluster, with `-e victorialogs_target_hosts=logs_a` and then `logs_b`, and list one
vmauth host of each cluster in `fluentbit_victorialogs_targets`, such as `logs-a1` and `logs-b1`. Readers query one
cluster; the clusters do not know about each other. Each cluster needs its own node password and vmauth password; give
each target the `password` of its cluster, as [the `fluentbit` role](../roles/fluentbit/README.md#targets) describes.

## Deploy modes

Both modes run the same containers with the same settings, directories, and networks, so a host can switch modes.
Before you switch, remove the containers of the other mode. Stop them first and give VictoriaLogs time to flush the
logs it received to disk: `docker rm -f` kills it without the flush. With the default names and paths:

```bash
# Before compose mode; add fluentbit to both commands when victorialogs_components lists it
docker stop -t 60 victorialogs vmalert vmauth
docker rm victorialogs vmalert vmauth
# Before containers mode
docker compose -f /etc/observability/compose/victorialogs/compose.yml down -t 60
```

On a cluster host, stop and remove the containers that run there, the storage node included: Compose starts it under
the same name. A storage-only host runs only `victorialogs-storage`, and a storage and insert host runs
`victorialogs-storage`, `victorialogs`, and `vmauth`; see [Cluster](#cluster). `docker ps` lists them.

If the inventory changes `victorialogs_container_name`, `victorialogs_storage_container_name`,
`vmalert_container_name`, `vmauth_container_name`, `fluentbit_container_name`, `observability_config_dir`, or
`compose_stack_dir`, use the deployed names and path instead.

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

## Authentication methods

vmauth accepts several authentication methods at the same time, and each client uses the one that suits it:

| Client | Method | Where to set it |
| --- | --- | --- |
| People in the UI | Single sign-on through Keycloak | `vmauth_sso_*`, see [Single sign-on](#single-sign-on) |
| People in the UI, without Keycloak | Username and password | `vmauth_username` and `vmauth_password`, or a user in `vmauth_config` |
| Log agents | Username and password, or a bearer token | The same, or `bearer_token` of a user in `vmauth_config` |
| Grafana and scripts | Bearer token, or username and password | A user in `vmauth_config` |
| Services with a Keycloak client | Access token from Keycloak | `jwt` of a user in `vmauth_config` |

Log agents cannot use single sign-on, because it needs a browser. When you turn it on for the UI, keep a user with a
password or a token for the agents.

`vmauth_config` is the whole `auth.yml`, so it takes every
[authentication method of vmauth](https://docs.victoriametrics.com/victoriametrics/vmauth/#authorization). Client
certificates (mTLS) and IP filters need the Enterprise version.

### Single sign-on for the UI and a password for log agents

With `vmauth_sso_enabled: true` and `vmauth_password`, both already work: people log in through Keycloak, and agents use
the default user `admin`. That user can also read and delete logs, so its password on every agent host gives more access
than an agent needs. Give the agents a user that can only write:

```yaml
# group_vars/victorialogs/auth.yml
vmauth_sso_enabled: true
vmauth_sso_issuer: https://keycloak.example.com/realms/logs
vmauth_sso_client_id: victorialogs
vmauth_sso_client_secret: "{{ vault_vmauth_sso_client_secret }}"
vmauth_sso_cookie_secret: "{{ vault_vmauth_sso_cookie_secret }}"
vmauth_sso_match_claims:
  roles: viewer
vmauth_config:
  users:
    - name: ingest
      username: ingest
      password: "{{ vault_ingest_password }}"
      url_map: ["{{ vmauth_insert_route }}"]
```

```yaml
# group_vars/log_agents.yml
fluentbit_output: victorialogs
fluentbit_victorialogs_user: ingest
fluentbit_victorialogs_password: "{{ vault_ingest_password }}"
fluentbit_victorialogs_targets:
  - host: 10.0.0.10
    tls: true
    ca_file: /etc/pki/victorialogs/10.0.0.10.crt
```

For Fluentd, set `fluentd_install: true`, which is off by default, and `fluentd_output`, `fluentd_victorialogs_user`,
`fluentd_victorialogs_password`, and `fluentd_victorialogs_targets` in the same way. Both vars files need
`vault_ingest_password`, so keep it in `group_vars/all/vault.yml`. Ansible ignores `group_vars/victorialogs.yml` when the
directory `group_vars/victorialogs/` exists, as it does after the [quick start](#quick-start), so keep the settings of
the group in that directory.

In the `ha` topology, list every host in the targets of either agent. Each vmauth writes only to its own VictoriaLogs, so
a host that is not a target misses the new logs.

The `roles: viewer` rule needs a client role and a mapper in Keycloak. Set them up first, as in
[What to configure in Keycloak](#what-to-configure-in-keycloak), or every SSO user gets **Access Denied**.

`vmauth_config` replaces the default user, so in this example `admin` no longer exists. On a running installation, add
the default user to the list until every agent has switched, or the agents that still use it lose access:

```yaml
    - "{{ {'username': vmauth_username, 'password': vmauth_password} | combine(vmauth_backend_route) }}"
```

If a target in the inventory has its own `user` or `password`, change it there too: the values of a target win over the
shared ones. Check that each target gets logs with the new user before you remove the old one.

On a running Fluentd agent, check that `<fluentd_data_dir>/buffer` holds no backlog before you change the user or switch
to a token. The role puts the user into the name of the buffer directory, so after the change Fluentd does not send the
logs that are left in the old one.

The role has three routes to give to a user. They follow the topology and carry the backend credentials, except that
`vmauth_insert_route` leaves them out when you set your own `vmauth_insert_backend_urls`. If those backends need a
login, write the route of the user yourself, with an `Authorization` header in `headers`:

| Route | Access | Use in a user |
| --- | --- | --- |
| `vmauth_insert_route` | Write logs: `/insert/` | `url_map: ["{{ vmauth_insert_route }}"]` |
| `vmauth_query_route` | UI and queries: `/` and `/select/` | `url_map: ["{{ vmauth_query_route }}"]` |
| `vmauth_backend_route` | Everything, deletion included | `combine(vmauth_backend_route)`, as for the default user |

When `vmauth_backend_ca_file` is set, also add `tls_ca_file: /etc/vmauth/backend-ca.crt` to each user with one of the
first two routes. `victorialogs_tls_ca_file` sets it by default, as in `ha` or `cluster` with TLS.
`vmauth_backend_route` includes the CA.

### Tokens for log agents and API clients

A bearer token works like a password without a username. This example has one token that writes logs and one that
reads them. Add the users to the ones that you have in `vmauth_config`, or to the default user as
[above](#single-sign-on-for-the-ui-and-a-password-for-log-agents), because `vmauth_config` replaces it:

```yaml
vmauth_config:
  users:
    - name: ingest-token
      bearer_token: "{{ vault_ingest_token }}"
      url_map: ["{{ vmauth_insert_route }}"]
    - name: grafana
      bearer_token: "{{ vault_grafana_token }}"
      url_map: ["{{ vmauth_query_route }}"]
```

Generate each token with `openssl rand -hex 32`. Check the read token with a query. `--cacert` names a local copy of the
self-signed vmauth certificate from [Sending logs](#sending-logs); leave it out when your system trusts the CA:

```bash
# -H @- reads the header from standard input, so the token does not show in the process list.
printf 'Authorization: Bearer %s\n' "$TOKEN" |
  curl --cacert 10.0.0.10.crt -H @- 'https://10.0.0.10:8427/select/logsql/query?query=*&limit=1'
```

The VictoriaLogs outputs of the `fluentbit` and `fluentd` roles send a username and password. Prefer those, because the
roles also manage the buffers, retries, and CA files. In the `ha` topology, stay with the password: the agents must send
every log to each host, and the examples below send to one. When the agents must send a token, write the output
yourself. The examples take the settings of the managed outputs from your inventory, such as the URI with its stream
fields, the retries, and the size of the queue; only the address and the token are new. For Fluent Bit:

```yaml
fluentbit_output: custom
fluentbit_custom_output_conf: |
  [OUTPUT]
      Name              http
      Match             {{ fluentbit_victorialogs_match }}
      Host              10.0.0.10
      Port              8427
      URI               {{ fluentbit_victorialogs_uri }}
      Format            json_lines
      Json_Date_Key     date
      Json_Date_Format  iso8601
      Compress          {{ fluentbit_victorialogs_compress }}
      Workers           {{ fluentbit_victorialogs_workers }}
      net.keepalive     {{ fluentbit_victorialogs_keepalive }}
      net.keepalive_idle_timeout {{ fluentbit_victorialogs_keepalive_idle_timeout }}
      net.keepalive_max_recycle {{ fluentbit_victorialogs_keepalive_max_recycle }}
      Retry_Limit       {{ fluentbit_victorialogs_retry_limit | string | lower }}
      storage.total_limit_size {{ fluentbit_victorialogs_total_limit_size }}
      Header            Authorization Bearer {{ vault_ingest_token }}
      tls               On
      tls.verify        On
      tls.verify_hostname On
```

For Fluentd, keep `fluentd_log_level` at `warn`, the default, or higher: at `info` and lower levels, Fluentd writes its
whole config, the token included, to its log at startup. The filter adds the event time, which the `http` output leaves
out. As in the managed output, `ignore_error` makes a full queue a warning in the log, so the HTTP input still answers
senders with success:

```yaml
fluentd_install: true
fluentd_output: custom
fluentd_custom_output_conf: |
  <filter {{ fluentd_match }}>
    @type record_transformer
    enable_ruby true
    <record>
      date ${Time.at(time).utc.strftime('%Y-%m-%dT%H:%M:%S.%NZ')}
    </record>
  </filter>
  <match {{ fluentd_match }}>
    @type copy
    <store ignore_error>
      @type http
      @id victorialogs_token
      endpoint https://10.0.0.10:8427{{ fluentd_victorialogs_uri }}
      headers {"Authorization":"Bearer {{ vault_ingest_token }}"}
      content_type application/stream+json
      json_array false
      compress {{ fluentd_victorialogs_compress }}
      open_timeout 10
      read_timeout {{ fluentd_victorialogs_read_timeout }}
      retryable_response_codes [429, 500, 502, 503, 504]
      <format>
        @type json
      </format>
      <buffer>
        @type file
        path /fluentd/buffer/victorialogs-token
        # Drop the logs that vmauth rejects, as with an old token, instead of copying them to the disk without a limit.
        disable_chunk_backup true
        flush_interval {{ fluentd_victorialogs_flush_interval }}
        total_limit_size {{ fluentd_victorialogs_total_limit_size }}
        retry_forever {{ fluentd_victorialogs_retry_forever | bool | lower }}
        retry_max_times {{ fluentd_victorialogs_retry_max_times }}
        evacuate_limit_size {{ fluentd_victorialogs_total_limit_size }}
        retry_max_interval {{ fluentd_victorialogs_retry_max_interval }}
      </buffer>
    </store>
  </match>
```

Both examples check that the vmauth certificate comes from a CA that the image trusts and covers the host in the output.
For a certificate of another CA, put the CA file on the agent host and name its path in the container:

- Fluent Bit: put it in `fluentbit_certs_dir`, and add `tls.ca_file /fluent-bit/etc/certs/<file>`.
- Fluentd: put it in `fluentd_certs_dir`, and add `tls_ca_cert_path /fluentd/etc/certs/<file>`.

### Keycloak tokens for services

A service can log in with its own Keycloak client instead of a fixed token. In Keycloak, create a client such as
`log-reader` with client authentication and service accounts on, and the standard flow off. Then add a user that accepts
the tokens of that client. Set `vmauth_sso_issuer` to the URL of the realm even when `vmauth_sso_enabled` is `false`:
vmauth does not start with an empty issuer. The role applies `vmauth_sso_ca_file` only when `vmauth_sso_enabled` is
`true`. Without it, the vmauth container must already trust the CA of Keycloak, or vmauth rejects the tokens.

Add the user to the ones that you have in `vmauth_config`, or to the default user, because `vmauth_config` replaces it:

```yaml
vmauth_config:
  users:
    - name: log-reader
      jwt:
        oidc:
          issuer: "{{ vmauth_sso_issuer }}"
        default_vm_access_claim:
          logs_account_id: 0
          logs_project_id: 0
        match_claims:
          iss: "{{ vmauth_sso_issuer | regex_escape }}"
          azp: log-reader
      url_map: ["{{ vmauth_query_route }}"]
```

The service gets an access token from Keycloak with the `client_credentials` grant, and sends it as a bearer token. It
must request a new one before the old one expires, after 5 minutes by default. Always match `azp`: with only `iss`,
every user and client of the realm gets in.

## Single sign-on

vmauth can log users in to the UI through Keycloak or another OpenID Connect provider. Log agents still log in with
a password or a token; see [Authentication methods](#authentication-methods) for a setup with both.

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

   Generate the cookie secret with `openssl rand -base64 32`. Behind a load balancer, the login can start on one vmauth
   and return to another, so give every host behind it the same cookie secret, such as one group variable from the
   vault; with different secrets, the login fails with `Invalid CSRF Cookie`. `vmauth_sso_issuer` must equal the `iss`
   claim that Keycloak puts in tokens for browser logins, which Keycloak builds from its hostname setting. The role
   stops when the issuer that Keycloak publishes differs. vmauth accepts an ID token only when its `iss` claim equals
   the issuer, its `aud` claim contains the client, and its `azp` claim is the client. Keycloak sets all three; with
   another provider, check that its ID tokens carry `azp`.

5. Run the playbook. Open `/select/vmui/` at the scheme, host, and port of the redirect URI from step 2, such as
   `https://<vmauth host>:8427/select/vmui/`, and select **Login with SSO**.

With these settings, every user who can log in to the client gets the UI. To let in only some of them, see
[Restricting access by role, group, or attribute](#restricting-access-by-role-group-or-attribute). A session lasts
`vmauth_sso_session_duration`, 1 hour by default, or less when the ID token expires sooner; a value under `1s`, such as
`0s`, leaves the session to the ID token. Then the UI shows the login page again. vmauth has no logout. The
[vmauth role](../roles/vmauth/README.md#single-sign-on) describes what the role generates, how it changes requests
without credentials, and how vmauth handles provider outages.

### Restricting access by role, group, or attribute

Set `vmauth_sso_match_claims` to the claims that the ID token of a user must have. A user without them logs in to
Keycloak but then gets the vmauth login page with **Access Denied**. The setting does not affect log agents and other
users with a password.

#### What to configure in Keycloak

vmauth reads only the ID token, and Keycloak leaves roles, groups, and custom attributes out of it by default. Without a
mapper, a rule on them denies everyone.

1. Give users something to check:

   - *Client role, recommended:* in **Clients** > `victorialogs` > **Roles**, create a role such as `viewer`. Assign it
     to users, or to a group whose members inherit it, on the **Role mapping** tab.
   - *Realm role:* create it in **Realm roles**, and assign it in the same way.
   - *Group:* create it in **Groups**, and add the users on the **Members** tab.
   - *Attribute:* add it in **Realm settings** > **User profile**, then set it on the users. Let only admins edit it, or
     users can grant themselves access.

2. Open **Clients** > `victorialogs` > **Client scopes** > `victorialogs-dedicated`, and add a mapper by configuration.
   Turn on **Add to ID token** in each mapper.

   | Check | Mapper type | Mapper settings | Claim to match |
   | ----- | ----------- | --------------- | -------------- |
   | Client role | User Client Role | Client ID `victorialogs`, Token Claim Name `roles`, Multivalued on | `roles` |
   | Realm role | User Realm Role | Token Claim Name `realm_access.roles`, Multivalued on | `realm_access.roles` |
   | Group | Group Membership | Token Claim Name `groups`, Full group path on | `groups` |
   | Attribute | User Attribute | User Attribute `department`, Token Claim Name `department` | `department` |

   Keep **Full group path** on and match the whole path, such as `/logs-team`. Groups under different parents can have
   the same name, and without the path a member of any of them gets in.

3. Check the result in **Clients** > `victorialogs` > **Client scopes** > **Evaluate**: select a user and open
   **Generated ID token**. The claim must be there.

Add only the claims that you match. vmauth keeps the ID token in one cookie, and browsers drop a cookie over about
4 KB, so the login fails for a user whose token lists many roles or groups. The client role mapper above keeps the
token small, because it adds the roles of one client only.

#### Examples

Allow the users with one client role:

```yaml
vmauth_sso_match_claims:
  roles: viewer
```

Allow the users with any of several roles. The value is a regular expression for the whole role name, so `viewer` does
not match `payments-viewer`:

```yaml
vmauth_sso_match_claims:
  roles: viewer|admin
```

Allow the users with a realm role. A dot in the claim name separates nested levels:

```yaml
vmauth_sso_match_claims:
  realm_access.roles: logs-viewer
```

Allow the members of a group who also have one of two values in an attribute. All claims must match:

```yaml
vmauth_sso_match_claims:
  groups: /logs-team
  department: sre|support
```

Allow the users with a verified email address in one domain. Keycloak sends both claims by default; other providers can
need the `email` scope in `vmauth_sso_scopes`:

```yaml
vmauth_sso_match_claims:
  email: '[^@]+@example\.com'
  email_verified: true
```

#### Scopes

vmauth requests the `openid` scope, and Keycloak adds the default client scopes of the client, such as `email`,
`profile`, and the dedicated scope. Set `vmauth_sso_scopes` only when the mapper is in an *optional* client scope. For
example, with the group mapper in an optional client scope named `groups`:

```yaml
vmauth_sso_scopes:
  - groups
vmauth_sso_match_claims:
  groups: /logs-team
```

Keycloak rejects the login with `invalid_scope` when the client does not have a scope in the list.

#### Login options

`vmauth_sso_auth_params` adds query parameters to the login request. For example, to skip the Keycloak login page and go
straight to an identity provider that the realm has under the alias `github`:

```yaml
vmauth_sso_auth_params:
  kc_idp_hint: github
```

Users can change these parameters in the browser, so they do not restrict access; `vmauth_sso_match_claims` does.

After the login, vmauth sends users back to the page that they opened. When that address is not a safe path on vmauth,
they land on `/`, or on `vmauth_sso_default_redirect_url` when it is set, such as `/select/vmui/`.

#### Different access for different roles

`vmauth_sso_match_claims` lets a user in to all logs. To show the users with another role only some of the logs, add a
JWT user to `vmauth_config`. This example is for the `single` topology in bridge mode with the default
`vmauth_backend_url`. The client roles `viewer` and `admin` see all logs, and `payments-viewer` sees only the log
streams with `namespace="payments"`:

```yaml
vmauth_sso_match_claims:
  roles: viewer|admin
vmauth_config:
  users:
    # The default user. Log agents need this one or a user of their own.
    - "{{ {'username': vmauth_username, 'password': vmauth_password} | combine(vmauth_backend_route) }}"
    - name: sso-payments
      jwt:
        oidc:
          issuer: "{{ vmauth_sso_issuer }}"
        default_vm_access_claim:
          logs_account_id: 0
          logs_project_id: 0
        match_claims:
          iss: "{{ vmauth_sso_issuer | regex_escape }}"
          aud: "{{ vmauth_sso_client_id | regex_escape }}"
          azp: "{{ vmauth_sso_client_id | regex_escape }}"
          roles: payments-viewer
      url_map:
        - src_paths: ["", "/select/.*"]
          # {namespace="payments"}, percent-encoded. A client cannot override it.
          url_prefix: "http://victorialogs:9428/?extra_stream_filters=%7Bnamespace%3D%22payments%22%7D"
          # The headers of the query route keep the tokens away from VictoriaLogs and send the backend credentials when
          # victorialogs_http_auth_password is set. The other two pin the tenant.
          headers: "{{ vmauth_query_route.headers + ['AccountID: 0', 'ProjectID: 0'] }}"
```

Give each person only one of these roles. A token can match several users: the one with the most claims wins, and vmauth
does not define the order of users with the same number of claims. Each claim in `vmauth_sso_match_claims` counts, so
adding one to an existing setup can give all logs to people whom a user in `vmauth_config` limited to some of them.
Before you add a claim, make sure that no token matches two users with different access.

`namespace` must be a stream field; for another field, use `extra_filters` with a
[LogsQL filter](https://docs.victoriametrics.com/victorialogs/querying/#extra-filters).

#### Checking the rules

Log in once as a user with the role and once as a user without it. When something is off:

- **Access Denied for everyone:** the claim is missing from the ID token or has another name or value. Compare it with
  the token from **Evaluate**.
- **Access for everyone:** look for a JWT user in `vmauth_config` that matches the same tokens, such as one that checks
  only `iss`. A token that `vmauth_sso_match_claims` denies falls through to that user.
- **Access after the role is removed:** vmauth reads the roles from the ID token, so a change in Keycloak applies at the
  next login. `vmauth_sso_session_duration` limits the delay.
- **Access Denied after switching users:** Keycloak still has the session of the first user. Log out of Keycloak, then
  log in again.

## Upgrading from the VictoriaLogs playbooks

See [the migration guide](migration.md#victorialogs-playbooks).
