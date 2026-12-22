#!/usr/bin/env bash
# Expoe o gateway e os paineis do cluster nas mesmas portas do docker compose. Ctrl+C encerra todos.
set -euo pipefail

FORWARDS=(
  "kong 8000:80"
  "grafana 3000:3000"
  "prometheus 9090:9090"
  "rabbitmq 15672:15672"
)

trap 'kill $(jobs -p) 2>/dev/null' EXIT

for forward in "${FORWARDS[@]}"; do
  read -r service ports <<<"$forward"
  kubectl -n default port-forward "svc/$service" "$ports" >/dev/null &
  echo "svc/$service -> localhost:${ports%%:*}"
done

echo "Port-forwards ativos. Ctrl+C para encerrar."
wait
