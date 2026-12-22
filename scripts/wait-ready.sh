#!/usr/bin/env bash
# Aguarda as 3 APIs responderem pelo gateway (os /health nao sao expostos por ele).
set -euo pipefail

GATEWAY_URL="${GATEWAY_URL:-http://localhost:8000}"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@cloudgames.com}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-Admin@123}"
TIMEOUT="${TIMEOUT:-180}"

http_status() { curl -s -o /dev/null -w '%{http_code}' "$@" || true; }

catalog_ready() { [[ "$(http_status "$GATEWAY_URL/api/v1/games")" == 200 ]]; }
users_ready() {
  token="$(curl -s "$GATEWAY_URL/api/v1/auth/login" -H 'Content-Type: application/json' \
    -d "$(jq -nc --arg e "$ADMIN_EMAIL" --arg p "$ADMIN_PASSWORD" '{email:$e,password:$p}')" | jq -r '.accessToken // empty' 2>/dev/null || true)"
  [[ -n "$token" ]]
}
# Pagamento inexistente: 404 da propria PaymentsAPI mostra que ela esta no ar.
payments_ready() {
  [[ "$(http_status -H "Authorization: Bearer $token" "$GATEWAY_URL/api/v1/payments/00000000-0000-7000-8000-000000000000")" == 404 ]]
}

deadline=$((SECONDS + TIMEOUT))
for service in catalog users payments; do
  until "${service}_ready"; do
    if ((SECONDS >= deadline)); then
      echo "ERRO: $service-api nao respondeu pelo gateway em ${TIMEOUT}s" >&2
      exit 1
    fi
    sleep 2
  done
  echo "$service-api pronta"
done
