#!/bin/sh
# keepalived health check for the Graylog stack. The node keeps the virtual IP only while Graylog answers through
# nginx and its load balancer status is ALIVE. That status is Graylog's own lifecycle state: it can stay ALIVE while
# processing is paused, and it does not check MongoDB or OpenSearch, which need checks of their own.
status="$(curl --silent --insecure --max-time 5 https://127.0.0.1/api/system/lbstatus)" || exit 1
[ "${status}" = "ALIVE" ]
