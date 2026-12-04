# Qubership External Logging Installer

* [Qubership External Logging Installer](#qubership-external-logging-installer)
  * [Features](#features)
  * [Requirements](#requirements)
    * [Supported Operating Systems](#supported-operating-systems)
    * [Hardware Requirements](#hardware-requirements)
    * [Software Requirements](#software-requirements)
  * [Installation](#installation)
    * [Quick Start](#quick-start)
    * [Install as a collection](#install-as-a-collection)
    * [Advanced Installation](#advanced-installation)
  * [Usage](#usage)
    * [Basic Operations](#basic-operations)
  * [Configuration](#configuration)
    * [Key Configuration Parameters](#key-configuration-parameters)
    * [Environment-Specific Settings](#environment-specific-settings)
  * [Documentation](#documentation)
  * [Architecture](#architecture)
    * [System Overview](#system-overview)
  * [Testing](#testing)
    * [Automated Testing](#automated-testing)
    * [Manual Testing](#manual-testing)
  * [Contributing](#contributing)
  * [License](#license)

An Ansible-based automation tool for deploying a complete enterprise logging infrastructure stack powered by Graylog.
This installer provides a comprehensive solution for centralized log collection, processing, storage, and visualization
on virtual machines.

[![Super Linter](https://github.com/Netcracker/qubership-external-logging-installer/actions/workflows/super-linter.yaml/badge.svg)](https://github.com/Netcracker/qubership-external-logging-installer/actions/workflows/super-linter.yaml)
[![Release](https://img.shields.io/github/v/release/Netcracker/qubership-external-logging-installer?style=flat-square)](https://github.com/Netcracker/qubership-external-logging-installer/releases)

## Features

* **Complete logging stack deployment** with Graylog, OpenSearch, and MongoDB
* **Automated SSL/TLS certificate management** for secure communications
* **Multi-protocol log ingestion** supporting Syslog, GELF, and container logs
* **Built-in monitoring** with Prometheus exporters for all components
* **Load balancing and high availability** with Nginx and Keepalived support
* **Log processing pipelines** with FluentBit and Fluentd integration
* **Authentication proxy** for enterprise LDAP/OAuth integration
* **Pre-configured dashboards** and extractors for common log formats
* **Scalable architecture** supporting 1K-25K+ messages per second
* **Cross-platform support** for Ubuntu, CentOS, RHEL, and Rocky Linux

## Requirements

### Supported Operating Systems

* **Ubuntu:** 22.04 LTS (recommended), 20.04 LTS
* **RHEL-based:** CentOS 8.x, RHEL 8.x, Oracle Linux 8.x, Rocky Linux 8.6+, 9.2+
* **Cloud:** Amazon Linux 2

### Hardware Requirements

* **CPU:** 4+ vCPU (12+ for high throughput)
* **RAM:** 8+ GB (24+ GB for high throughput)
* **Storage:** 1000+ IOPS, SSD recommended
* **Network:** Opened ports 22, 80, 443, 514, 12201, 12202

### Software Requirements

* Docker >= 20.x
* Controller: Python 3.11 or later with pip, and ansible-core 2.19 or later
* Target hosts: Python 3.9 or later for the latest ansible-core. Only ansible-core 2.19 still manages Python 3.8, so
  pin `"ansible-core>=2.19,<2.20"` for such targets. RHEL 8 ships Python 3.6 by default, so install a newer one, such
  as `python3.11`, and set `ansible_python_interpreter` to it. See the
  [ansible-core support matrix](https://docs.ansible.com/ansible/latest/reference_appendices/release_and_maintenance.html#ansible-core-support-matrix)
* Additional packages: `acl`, `zip`, `unzip`, `net-tools`

## Installation

### Quick Start

1. **Clone the repository:**

   ```bash
   git clone https://github.com/Netcracker/qubership-external-logging-installer.git
   cd qubership-external-logging-installer
   ```

2. **Install Ansible and the required collections:**

   ```bash
   pip3 install "ansible-core>=2.19" jmespath
   ansible-galaxy collection install -r requirements.yml
   ```

3. **Configure your inventory:**

   ```bash
   # Create inventory file with your target hosts and parameters
   cat > inventory.yml << 'EOF'
   all:
     children:
       graylog:
         hosts:
           your-server-ip:
             ansible_user: ubuntu
     vars:
       graylog_install: true
   EOF
   ```

   **Important:** Edit `inventory.yml` with your actual server IP and required configuration parameters.
   See the [Installation Guide](docs/installation.md) for detailed configuration options and examples.

4. **Run the playbook:**

   ```bash
   ANSIBLE_ROLES_PATH=roles ansible-playbook -i inventory.yml playbooks/graylog.yml
   ```

   The playbook targets the `graylog` inventory group. To target another group, add
   `-e graylog_target_hosts=<group>`. `playbooks/playbook.yaml` still works on all hosts but is deprecated.

### Install as a collection

The repository is also the Ansible collection `qubership.observability`. It needs ansible-core 2.19 or later and the
`jmespath` Python package on the controller.

Starting with 0.29.0, each [GitHub release](https://github.com/Netcracker/qubership-external-logging-installer/releases)
has the collection archive attached. Earlier releases have none. Download the archive and install it with its
dependencies, using the name of the file you downloaded:

```bash
pip3 install "ansible-core>=2.19" jmespath
# --force replaces an installed build of the same version, such as one built from source
ansible-galaxy collection install --force qubership-observability-0.29.0.tar.gz
ansible-playbook -i inventory.yml qubership.observability.graylog
```

To install an unreleased commit, build the archive yourself.
`ansible-galaxy collection build` packs every file that `build_ignore` in `galaxy.yml` does not exclude, Git-ignored
files included, so an in-place build can pick up local files such as private keys. Build from an export of the tracked
files instead, then install the archive and run the playbook by its collection name:

```bash
pip3 install "ansible-core>=2.19" jmespath
src="$(mktemp -d)"
out="$(mktemp -d)"
git archive HEAD | tar -x -C "${src}"
ansible-galaxy collection build --output-path "${out}" "${src}"
# --force replaces an installed build of the same version
ansible-galaxy collection install --force "${out}"/qubership-observability-*.tar.gz
ansible-playbook -i inventory.yml qubership.observability.graylog
```

### Advanced Installation

For detailed installation instructions, hardware sizing, and configuration options, see the [Installation Guide](docs/installation.md).

## Usage

### Basic Operations

After installation, access the Graylog web interface at `https://your-server/` using the configured credentials.

**Send test logs:**

```bash
# Syslog UDP
logger -n your-server -P 514 "Test log message"

# GELF TCP
echo '{"version":"1.1","host":"test","short_message":"Hello Graylog"}' | nc your-server 12201
```

**Monitor system health:**

```bash
# Check that Graylog is up: prints ALIVE
curl -k https://your-server/api/system/lbstatus

# View logs
docker logs graylog
```

## Configuration

### Key Configuration Parameters

| Parameter | Description | Default |
| --------- | ----------- | ------- |
| `graylog_image` | Graylog Docker image | `graylog/graylog:5.2.9` |
| `opensearch_heap_size` | OpenSearch JVM heap | `2g` |
| `mongodb_version` | MongoDB version | `4.4` |
| `nginx_ssl_enabled` | Enable SSL/TLS | `true` |

### Environment-Specific Settings

**Development:**

```yaml
all:
  vars:
    graylog_environment: development
    check_prerequisites_enabled: false
```

**Production:**

```yaml
all:
  vars:
    graylog_environment: production
    ssl_certificates_enabled: true
    backup_retention_days: 30
```

For complete configuration reference, see [docs/installation.md](docs/installation.md).

## Documentation

* [📖 Installation Guide](docs/installation.md) - Complete installation and configuration reference
* [🔐 MongoDB Authentication](docs/mongodb_authentication.md) - Database security setup
* [🔍 Observability](docs/observability.md) - Monitoring and metrics configuration
* [🔑 Password Change Guide](docs/password-change-guide.md) - Security management
* [VictoriaLogs](docs/victorialogs.md) - Single-node VictoriaLogs with vmalert and vmauth
* [Migration Guide](docs/migration.md) - Upgrading from the earlier installers and renamed variables

## Architecture

### System Overview

```mermaid
flowchart TD
    A[Log Sources] --> B[FluentBit/FluentD]
    B --> C[Nginx Load Balancer]
    C --> D[Graylog Server]
    D --> E[(MongoDB<br/>Configuration)]
    D --> F[(OpenSearch<br/>Log Storage)]
    D --> G[Auth Proxy]
    G --> H[LDAP/OAuth]

    I[Prometheus] --> J[Node Exporter]
    I --> K[MongoDB Exporter]
    I --> L[OpenSearch Exporter]
    I --> M[cAdvisor]

    N[Grafana] --> I
```

The architecture consists of:

* **Data Plane:** FluentBit/FluentD collectors → Nginx proxy → Graylog processing → OpenSearch storage
* **Control Plane:** MongoDB for configuration, Auth Proxy for authentication
* **Monitoring:** Prometheus exporters feeding into Grafana dashboards

## Testing

### Automated Testing

The project includes automated linting and validation:

```bash
# Run Super Linter (same as CI)
docker run --rm -e RUN_LOCAL=true -v $(pwd):/tmp/lint github/super-linter:latest

# The pinned test dependencies, ansible-core 2.22 included, need Python 3.13 or later. Install them in a virtual
# environment and run every command below with it active, so that ansible and molecule come from it.
python3.13 -m venv venv
. venv/bin/activate

# Syntax checks, collection build, tests, and ansible-lint (same as CI)
pip install -r tests/requirements-ci.txt
bash tests/run-installer-ci.sh

# Deploy the playbook into a container and check Graylog, the exporters, and the stack containers
pip install -r tests/requirements-molecule.txt
ansible-galaxy collection install -r requirements.yml
(cd extensions && molecule test -s graylog_stack)

# Test one shared role after changing it: container_runtime, artifact_fetch, host_prepare, or keepalived.
# The container_runtime scenario runs Podman with the nftables driver, so the kernel that runs Docker needs nf_tables.
(cd extensions && molecule test -s container_runtime)

# Dry run deployment from the checkout root
ANSIBLE_ROLES_PATH=roles ansible-playbook -i inventory.yml playbooks/graylog.yml --check
```

`tests/run-installer-ci.sh` needs GNU tar as `tar`. On macOS, install it with `brew install gnu-tar` and put its
`gnubin` directory first in `PATH`, for example `PATH="$(brew --prefix gnu-tar)/libexec/gnubin:${PATH}"`. The script
compares the `java_properties` module with Java when Java 11 or later is on `PATH`, and skips that check otherwise.

The Molecule scenario needs Docker on the machine that runs it and about 6 GB of free RAM.

### Manual Testing

```bash
# Verify all services are running
docker ps

# Test log ingestion
logger -n localhost -P 514 "Test message from $(hostname)"

# Check Graylog API
curl -k https://localhost/api/system/cluster/nodes
```

## Contributing

We welcome contributions! Please follow these steps:

1. Sign the [Contributor License Agreement](https://pages.netcracker.com/cla-main.html)
2. Read the [Code of Conduct](CODE-OF-CONDUCT.md)
3. Fork the repository and create a feature branch
4. Make your changes and ensure tests pass
5. Submit a pull request with a clear description

For detailed contribution guidelines, see [CONTRIBUTING.md](CONTRIBUTING.md).

## License

This project is licensed under the Apache License 2.0 - see the [LICENSE](LICENSE) file for details.
