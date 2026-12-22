#!/usr/bin/env bash
# Instala o KEDA e sobe a aplicacao completa no cluster atual do kubectl (namespace default).
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
KEDA_VERSION="2.21.2"

echo "== KEDA $KEDA_VERSION"
kubectl apply --server-side -f "https://github.com/kedacore/keda/releases/download/v$KEDA_VERSION/keda-$KEDA_VERSION-core.yaml"
kubectl -n keda wait --for=condition=available deployment --all --timeout=300s

echo "== Aplicacao"
kubectl apply -k "$root/k8s"
kubectl -n default wait --for=condition=complete job/rabbitmq-topology --timeout=300s
for name in kong users-api catalog-api payments-api prometheus loki alloy grafana; do
  kubectl -n default rollout status "deployment/$name" --timeout=300s
done

echo "Pronto. Rode ./scripts/port-forward.sh e acesse http://localhost:8000"
