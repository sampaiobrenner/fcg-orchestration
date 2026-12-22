# fcg-orchestration

Orquestracao da plataforma **FIAP Cloud Games (FCG) - Fase 3**: API Gateway, observabilidade, docker compose e manifests Kubernetes. Este README e o guia central do projeto.

## Repositorios

| Repositorio | Responsabilidade |
|---|---|
| [fcg-users-api](https://github.com/sampaiobrenner/fcg-users-api) | Cadastro, autenticacao (JWT) e autorizacao |
| [fcg-catalog-api](https://github.com/sampaiobrenner/fcg-catalog-api) | Jogos, promocoes, avaliacoes, biblioteca e inicio da compra |
| [fcg-payments-api](https://github.com/sampaiobrenner/fcg-payments-api) | Processamento (simulado) de pagamentos |
| [fcg-notifications-function](https://github.com/sampaiobrenner/fcg-notifications-function) | Funcao serverless: e-mails (simulados) de boas-vindas e confirmacao |
| [fcg-contracts](https://github.com/sampaiobrenner/fcg-contracts) | Contratos de integracao (eventos, filas, claims JWT) |
| **fcg-orchestration** | Gateway, observabilidade, compose e Kubernetes |

## Arquitetura

```
Cliente ──> Kong :8000 (JWT + rotas)
              ├──> users-api ─────> PostgreSQL
              ├──> catalog-api ───> PostgreSQL + Redis + MongoDB
              └──> payments-api ──> PostgreSQL

users-api, payments-api ──> RabbitMQ ──> notifications-function ──> MongoDB
                                         (KEDA: 0 a 3 Pods)

/metrics das APIs ──> Prometheus ──┐
logs dos Pods ──> Alloy ──> Loki ──┴──> Grafana
```

Eventos: `UserCreatedEvent` (Users -> Notificacoes), `OrderPlacedEvent` (Catalog -> Payments) e `PaymentProcessedEvent` (Payments -> Catalog e Notificacoes).

## API Gateway (Kong)

O Kong e a unica entrada da aplicacao. Ele roda sem banco, com toda a configuracao versionada em [`k8s/config/kong.yml`](k8s/config/kong.yml).

| Rota | Servico | Exige JWT |
|---|---|---|
| `POST /api/v1/auth/login` e `/register` | users-api | nao |
| `/api/v1/users` | users-api | sim |
| `GET /api/v1/games` (inclui detalhe e avaliacoes) | catalog-api | nao |
| `/graphql` | catalog-api | nao |
| `POST`, `PUT`, `DELETE /api/v1/games` (inclui avaliar) | catalog-api | sim |
| `/api/v1/promotions`, `/orders`, `/library` | catalog-api | sim |
| `/api/v1/payments` | payments-api | sim |

- O gateway valida a assinatura, a expiracao e o emissor do token. Sem token valido, responde `401` sem chamar a API. Os papeis (User, Administrator) continuam sendo checados pelas APIs.
- `/metrics` e `/health` nao tem rota, entao respondem `404` de fora.
- A chave do JWT e de desenvolvimento e fica no `kong.yml` e nos Secrets das APIs. Quem mudar uma precisa mudar todas.

## Observabilidade

Escolhemos a **Opcao A (Prometheus + Grafana)**: roda inteira no cluster local, sem conta em nuvem nem custo, e fica versionada junto com os manifests.

- **Metricas:** cada API expoe `/metrics` (`prometheus-net`). O Prometheus encontra os Pods pelas anotacoes `prometheus.io/*`.
- **Logs:** o Alloy envia os logs de todos os Pods ao Loki. Assim os logs da funcao continuam disponiveis depois que o Pod dela some.
- **Dashboard:** e carregado automaticamente de [`grafana-dashboard-fcg.json`](k8s/config/grafana-dashboard-fcg.json) e e a pagina inicial do Grafana. Mostra latencia (p50, p95, p99), total de requisicoes, requisicoes por status code, taxa de erros e os logs da funcao.

## Dados

| Tecnologia | Uso | Por que |
|---|---|---|
| PostgreSQL | usuarios, jogos, pedidos e pagamentos | dados relacionais, com transacao |
| MongoDB | avaliacoes de jogos (`fcg_catalog`), usuarios conhecidos e e-mails enviados (`fcg_notifications`) | documentos independentes, sem relacionamentos |
| Redis | cache da busca e do detalhe de jogos (60s) | leitura frequente; qualquer alteracao no catalogo invalida o cache |

## Executando com Docker

Clone os repositorios lado a lado:

```bash
mkdir fcg && cd fcg
for repo in fcg-orchestration fcg-contracts fcg-users-api fcg-catalog-api fcg-payments-api fcg-notifications-function; do
  git clone https://github.com/sampaiobrenner/$repo.git
done
cd fcg-orchestration
docker compose up -d --build     # sem --build usa as imagens do GHCR
./scripts/wait-ready.sh
```

| Servico | URL |
|---|---|
| API (gateway) | http://localhost:8000 |
| Grafana | http://localhost:3000 (fcg / fcg) |
| Prometheus | http://localhost:9090 |
| RabbitMQ Management | http://localhost:15672 (fcg / fcg) |
| PostgreSQL, MongoDB, Redis | localhost:5432 (fcg / fcg), 27017, 6379 |

As APIs nao publicam portas proprias. No compose a funcao fica sempre ligada; a escala a zero so existe no Kubernetes.

Quem vem da Fase 2 deve rodar antes `docker compose down -v --remove-orphans`, que apaga os dados locais. Variaveis opcionais: copie `.env.example` para `.env`. Para parar: `docker compose down`.

## Executando no Kubernetes

Funciona em kind, minikube ou Docker Desktop, no namespace `default`.

```bash
kind create cluster --name fcg
./scripts/deploy-k8s.sh      # instala o KEDA e aplica k8s/
./scripts/port-forward.sh    # em outro terminal: mesmas portas da tabela acima
```

Para usar imagens locais no kind, rode antes do deploy `docker compose build` e:

```bash
for s in users-api catalog-api payments-api notifications-function; do
  kind load docker-image ghcr.io/sampaiobrenner/fcg-$s:latest --name fcg
done
```

Para ver a funcao subir e voltar a zero:

```bash
kubectl get pods -l app=notifications-function -w
```

Cadastre um usuario. Um Pod sobe em segundos, registra o e-mail e some cerca de 1 minuto depois.

| Em `k8s/` | Conteudo |
|---|---|
| `kustomization.yaml` | lista tudo que e aplicado por `kubectl apply -k k8s` |
| `config/` | configuracao do Kong, Prometheus, Alloy, Grafana e filas |
| `kong-*`, `redis-*`, `mongo-*`, `postgres-*`, `rabbitmq-*` | infraestrutura |
| `prometheus-*`, `grafana-*`, `loki-*`, `alloy-*` | observabilidade |
| `rabbitmq-topology-job.yaml` | cria as filas da funcao |
| `users-api-*`, `catalog-api-*`, `payments-api-*`, `notifications-function-*` | copia dos manifests de cada servico |

A fonte dos manifests dos servicos e a pasta `k8s/` de cada repositorio. Depois de alterar um deles, rode `./scripts/sync-k8s.sh` (ou `--check` para so verificar).

Para remover: `kubectl delete -k k8s` ou `kind delete cluster --name fcg`.

## Testes

Com a aplicacao no ar, no compose ou no Kubernetes:

```bash
./e2e/e2e.sh     # Kubernetes: LOGS_CMD="kubectl logs -l app=notifications-function --tail=-1" ./e2e/e2e.sh
npx newman run postman/fcg.postman_collection.json -e postman/fcg-local.postman_environment.json
```

- [`e2e/e2e.sh`](e2e/e2e.sh): seguranca do gateway, cadastro, compra aprovada e compra rejeitada, com os e-mails conferidos no log da funcao. Requer `curl` e `jq`.
- [`postman/`](postman): 86 requisicoes e 158 verificacoes, todas pelo gateway.
- [`e2e/fcg.http`](e2e/fcg.http): roteiro manual.

O workflow [`api-tests.yml`](.github/workflows/api-tests.yml) roda os dois primeiros todo dia as 06:00 (Brasilia), a cada mudanca relevante e sob demanda, com as imagens `latest` do GHCR.

## Imagens no GHCR

Cada servico publica sua imagem em `ghcr.io/sampaiobrenner/fcg-<servico>` a cada push na `main` (tag `latest` e `sha-<commit>`) e a cada tag `v*` (tag semver). O build usa o workflow reutilizavel [`docker-publish.yml`](.github/workflows/docker-publish.yml) deste repositorio, chamado pelo `ci.yml` de cada servico.

```bash
docker pull ghcr.io/sampaiobrenner/fcg-users-api:latest
```

