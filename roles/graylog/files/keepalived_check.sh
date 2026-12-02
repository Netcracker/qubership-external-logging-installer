#!/bin/sh
# keepalived health check for the Graylog stack. One probe: it passes when Graylog answers through nginx on
# 127.0.0.1:443 within 5 seconds with the load balancer status ALIVE. keepalived decides from repeated probes when the
# node gives up the virtual IP. That status is Graylog's own lifecycle state: it can stay ALIVE while
# processing is paused, and it does not check MongoDB or OpenSearch, which need checks of their own.
# --noproxy keeps an inherited https_proxy from sending the probe away from this host.
# --show-error prints why a request failed; the response body stays out of the output.
status="$(curl --silent --show-error --insecure --noproxy '*' --max-time 5 https://127.0.0.1/api/system/lbstatus)" || exit 1
if [ "${status}" != "ALIVE" ]; then
    echo "Graylog load balancer status is not ALIVE" >&2
    exit 1
fi
