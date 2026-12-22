#!/bin/sh
# Cria as filas da funcao de notificacoes e as liga aos eventos. As outras filas sao criadas pelas
# proprias APIs (MassTransit); o trigger da funcao e o KEDA exigem que estas ja existam.
set -eu

api="http://rabbitmq:15672/api"
call() {
  curl -sSf -u "$RABBITMQ_USER:$RABBITMQ_PASSWORD" -H "Content-Type: application/json" -X "$1" "$api/$2" -d "$3" >/dev/null
}

until curl -sf -u "$RABBITMQ_USER:$RABBITMQ_PASSWORD" "$api/overview" >/dev/null; do
  echo "aguardando o RabbitMQ"
  sleep 3
done

for event in user-created payment-processed; do
  call PUT "exchanges/%2F/fcg.$event.v1" '{"type":"fanout","durable":true}'
  call PUT "queues/%2F/notifications.$event" '{"durable":true}'
  call POST "bindings/%2F/e/fcg.$event.v1/q/notifications.$event" '{}'
  echo "fcg.$event.v1 -> notifications.$event"
done
