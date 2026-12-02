# keepalived

Holds one virtual IP across two or more hosts with VRRP. A stack passes its own health check, and a node gives up the
VIP while that check fails.

```yaml
- ansible.builtin.include_role:
    name: qubership.observability.keepalived
  vars:
    keepalived_check_script: "{{ lookup('ansible.builtin.file', playbook_dir ~ '/files/keepalived_check.sh') }}"
  when: observability_vip | default(keepalived_virtual_ip_address | default('')) | length > 0
```

The lookup reads the script on the controller, so the caller keeps it next to its play. For the Graylog stack, copy
`roles/graylog/files/keepalived_check.sh` from the collection to `files/` next to the play. The script checks
Graylog's load balancer status through nginx; MongoDB and OpenSearch need checks of their own. It needs `curl` on the
host and nginx listening for HTTPS on `127.0.0.1:443`, and it gives up after 5 seconds, within the default
`keepalived_check_timeout`. How fast the VIP moves depends on `keepalived_check_interval` and `keepalived_check_fall`.

The script sends no credentials, so `/api/system/lbstatus` must answer `ALIVE` without authentication. With
`graylog_auth_proxy_enabled: true`, nginx passes every request through the auth proxy, which answers 401, and no node
can hold the VIP. In that setup, supply your own `keepalived_check_script` that the proxy lets through, such as one that
authenticates as a technical user from a file only root can read.

| Variable | Default | Description |
| --- | --- | --- |
| `observability_vip` | required | Virtual IPv4 address. |
| `observability_vip_interface` | required | Interface that holds the VIP. |
| `keepalived_vip_prefix` | required | Prefix length of the VIP, 1 to 32, such as `24`. |
| `keepalived_virtual_router_id` | required | VRRP router ID, 1 to 255. All nodes that serve one VIP use the same ID; every other VRRP instance in the network segment needs a different one. |
| `keepalived_auth_password` | required | VRRP password, 1 to 8 characters. Keep it in a vault. |
| `keepalived_priority` | `100` | Election priority, 1 to 254. Give each node a different value. keepalived ignores `nopreempt` at 255, so the role rejects it. |
| `keepalived_unicast_peers` | `[]` | Addresses of the other nodes, for networks that drop multicast. Empty means multicast. |
| `keepalived_check_script` | `""` | Content of a POSIX `sh` script that exits `0` while the node can serve. keepalived runs it as root, and the role installs it with mode `0700`. Empty turns off failover on application health; ordinary VRRP failover, such as when a node, keepalived, or the interface fails, still applies. |
| `keepalived_check_interval`, `keepalived_check_timeout` | `5`, `10` | Seconds between checks, and seconds one check may take. |
| `keepalived_check_fall`, `keepalived_check_rise` | `2`, `2` | Failures in a row before the node gives up the VIP, and successes before it takes part again. A node starts as failed, so it also needs `rise` successes after keepalived starts before it can hold the VIP. |

Every node starts as `BACKUP` with `nopreempt`, so a recovered node does not take the VIP back from a healthy one.
The role restarts keepalived only when its config or check script changes.

## Upgrading from the earlier Graylog installer

The installer used to configure keepalived inside `prepare_environment`, with a fixed `/24` prefix and the last octet
of the VIP as the router ID. The role now requires both settings. To keep the same VRRP setup, set
`keepalived_vip_prefix: 24` and `keepalived_virtual_router_id` to the last octet of the VIP. The old names
`keepalived_virtual_ip_address` and `keepalived_network_interface` still work.

The role accepts a `keepalived_auth_password` of 1 to 8 characters. The earlier installer accepted a longer one, but
keepalived used only its first 8 characters. Set `keepalived_auth_password` to those 8 characters: the nodes then keep
the password they already use, and you can upgrade them one at a time.

The earlier installer had no working health check. To get failover on Graylog health, pass the Graylog check script
as shown above.

`keepalived_interface` names of up to 11 bytes get the address label `<interface>:vip`, as before. A longer name gets
no label, because Linux limits labels to 15 bytes.

The earlier installer also skipped keepalived silently when the package was missing. The role now installs it. On
EL8, the `dnf` module of ansible-core 2.19 cannot run, because it needs the platform Python 3.6. The role skips the
installation when `rpm -q keepalived` finds the package, so install it before the run on EL8.
