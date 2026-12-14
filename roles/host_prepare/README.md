# host_prepare

Prepares a host for any stack in the collection. Run it first in every play:

```yaml
- hosts: victorialogs
  become: true
  roles:
    - qubership.observability.host_prepare
    - qubership.observability.container_runtime
```

## Preflight checks

- Warns when the OS is not Ubuntu 20.04, 22.04, or 24.04, or RHEL, Rocky, or Oracle Linux 8 or 9.
- Warns when the inventory sets an old variable name. Every role lists its old names in `vars/deprecated.yml`.
- Stops when the host has Graylog data from an earlier install in `/var/lib` or `/srv/docker/graylog` and the data
  directory setting points elsewhere, because the stack would start with empty data. The check does not find data in
  any other directory. The message names the `observability_data_dir` value that keeps the old data. Set
  `host_prepare_check_legacy_data: false` only after moving the data. The `victorialogs` role checks for data from the
  VictoriaLogs playbooks itself, because that data maps to `victorialogs_storage_dir`.

Run only the checks with `tasks_from: preflight`.

## Settings

| Variable | Default | Description |
| --- | --- | --- |
| `observability_data_dir` | `/var/lib/observability` | Data root. Each stack uses a subdirectory, such as `graylog` or `victorialogs`. An empty or null value counts as unset. |
| `observability_config_dir` | `/etc/observability` | Config root, including the TLS directory. Leave it out to use the default: an empty value is not replaced. |
| `host_prepare_sysctl` | `{fs.file-max: 1618107, vm.max_map_count: 262144}` | Kernel settings as a mapping of key to value, written to `/etc/sysctl.d/90-observability.conf`. Setting it replaces the whole mapping, so repeat the defaults that you keep. |
| `host_prepare_limits` | `nofile` 260000 and `nproc` 32766 for `*` | Entries for `/etc/security/limits.conf`. PAM applies a `*` entry to every session except root's on some systems, such as Ubuntu 24.04; add an entry with the `root` domain when root needs the limits, as shown below. |
| `host_prepare_exporters_user` | `monitoring_exporters` | System user for the exporters. |
| `host_prepare_exporters_group` | the value of `host_prepare_exporters_user` | System group for the exporters. With a custom user and no group set, the group has the user's name. The role adds the user to it as a supplementary group, so an existing user keeps its primary group. |
| `host_prepare_ntp_servers` | `[]` | NTP servers for chrony, as a list or a comma-separated string. A nonempty list makes the role own the whole chrony config file: it replaces local directives that the template does not have, and keeps a backup. Empty leaves chrony and its config alone. |
| `host_prepare_system_info` | `true` | Print OS, hardware, and network facts. |

The `common` role of the Graylog playbook wrote the same kernel settings to `/etc/sysctl.conf`. On Ubuntu,
`/etc/sysctl.d/99-sysctl.conf` links to that file and is applied after `90-observability.conf` at boot, so a value that
you change in `host_prepare_sysctl` must also be changed or removed in `/etc/sysctl.conf` on hosts that the Graylog
playbook prepared.

Setting `host_prepare_limits` replaces the whole list, so repeat the `*` entries next to a `root` entry:

```yaml
host_prepare_limits:
  - { domain: "*", type: "-", item: nofile, value: 260000 }
  - { domain: "*", type: "-", item: nproc, value: 32766 }
  - { domain: root, type: "-", item: nofile, value: 260000 }
  - { domain: root, type: "-", item: nproc, value: 32766 }
```

The role adds and updates entries but does not remove them. To drop a limit or a kernel setting that an earlier run
wrote, delete its line from `/etc/security/limits.conf` or `/etc/sysctl.d/90-observability.conf` on the host. Deleting
a kernel setting only stops it from being applied at boot: the running kernel keeps its value. To change the value
now, set it with `sysctl -w <key>=<value>` and check it with `sysctl <key>`.

The chrony config has `makestep 1.0 3`, as the distribution configs do: in its first three updates after chrony
starts, chrony steps the clock when it is off by more than one second, so log timestamps on the host can jump. The
earlier `prepare_environment` config always corrected the clock gradually.

On EL8, the `dnf` module of ansible-core 2.19 cannot run, because it needs the platform Python 3.6. The role skips
the chrony installation when `rpm -q chrony` finds the package, so install it before the run on EL8.

## TLS certificate

The role installs one certificate per host for the proxies of every stack:
`<observability_config_dir>/tls/<host_prepare_tls_name>.crt` and `.key`. Point the proxies at these two files. The
`selfsigned`, `content`, and `local_file` sources write the key in mode `0600`. With `existing`, place both files
there before the run and set the key's owner and mode yourself: the role does not change them.

| Variable | Default | Description |
| --- | --- | --- |
| `host_prepare_tls_name` | `ansible_host`, or `inventory_hostname` when `ansible_host` is not set | Base name of the two files. |
| `host_prepare_tls_san` | `ansible_host` and `inventory_hostname` | Names in the self-signed certificate. The first is the common name. An IPv4 or IPv6 address becomes an `IP:` entry, anything else a `DNS:` entry. |
| `host_prepare_tls_selfsigned_days` | `3650` | Validity of the self-signed certificate in days. |

| `observability_tls_cert_source` | What the role does |
| --- | --- |
| `none` (default) | Nothing. |
| `selfsigned` | Creates a 4096-bit RSA key and a certificate for `host_prepare_tls_san`, valid for `host_prepare_tls_selfsigned_days`. Needs the Python `cryptography` library 3.3 or later; see below. |
| `content` | Writes `host_prepare_tls_cert_content` and `host_prepare_tls_key_content`, both PEM text and both required. Keep them in a vault. |
| `local_file` | Copies `host_prepare_tls_cert_file` and `host_prepare_tls_key_file`, both paths on the controller and both required. |
| `existing` | Checks that both paths on the host resolve to regular files, and stops naming the one that does not. |

`selfsigned` runs `community.crypto` modules on the host, which need the `cryptography` library 3.3 or later for the
Python that runs them. When the library is missing, the role installs `python3-cryptography`, which is enough on
Ubuntu 22.04 and later and on EL9 when Ansible runs the system Python. On Ubuntu 20.04, the package has version 2.8,
and on EL8 it belongs to the platform Python 3.6. An Ansible Python in a virtual environment or another prefix does
not see the package at all. In those cases, install `cryptography>=3.3` for the Ansible Python before the run, for
example with `pip`. The role stops and names that Python when the library is missing or too old.

The role does not renew an expired self-signed certificate. To rotate it, delete the `.crt` file on the host and run
the role again; it creates a new certificate for the existing key.

The role creates the data, config, and TLS directories with owner `root` and mode `0755`. A directory that already
exists keeps its owner and mode.

The old names from the VictoriaLogs playbooks, such as `global_ssl_cert_source` and `global_data_dir`, still work.
`vars/deprecated.yml` lists every old name and the new name it maps to.
