# Guia de Testes - Redis Sentinel + HAProxy

Este documento descreve os testes de validação da estrutura de alta disponibilidade com Redis Sentinel e HAProxy.

## Objetivo

Validar que o HAProxy sempre roteia requisições para o Redis Master atual, mesmo durante failovers gerenciados pelo Sentinel.

## Arquitetura

```
┌─────────────┐
│   Cliente   │
└──────┬──────┘
       │
       ▼
┌─────────────┐
│   HAProxy   │  (porta 6379)
│  (TCP Check)│
└──────┬──────┘
       │
       ├──────────┬──────────┬──────────┐
       ▼          ▼          ▼          ▼
   ┌───────┐  ┌───────┐  ┌───────┐
   │Redis-1│  │Redis-2│  │Redis-3│
   │(6379) │  │(6379) │  │(6379) │
   └───┬───┘  └───┬───┘  └───┬───┘
       │          │          │
   ┌───┴──────────┴──────────┴───┐
   │   Sentinel Cluster          │
   │ (sentinel-1, 2, 3)          │
   │   (monitora: mymaster)      │
   └─────────────────────────────┘
```

## Health Check do HAProxy

O HAProxy usa um health check TCP customizado que:
1. Conecta no Redis
2. Envia comando `ROLE` (em formato RESP)
3. Verifica se a resposta contém "master"
4. Apenas o nó master passa no health check

## Pré-requisitos

Todos os containers devem estar rodando:
```bash
docker compose ps
```

## Estrutura de Testes

### Teste 1: Validação Inicial
- Identificar o master atual
- Realizar escrita através do HAProxy
- Verificar replicação em todos os nós

### Teste 2: Failover - Derrubar Redis Master
- Derrubar o container master atual
- Aguardar Sentinel detectar e promover novo master
- Validar que HAProxy roteia para o novo master
- Realizar escrita e verificar replicação

### Teste 3: Failover - Derrubar Segundo Redis
- Derrubar outro container Redis
- Verificar que o master continua operacional
- Validar escritas e replicação no nó restante

### Teste 4: Recuperação Completa
- Subir todos os containers novamente
- Verificar que a replicação se restabelece
- Validar estado final do cluster

## Como Executar os Testes

### Manualmente

Execute cada teste seguindo a documentação em `tests/`:
- `tests/TEST-01-initial-validation.md`
- `tests/TEST-02-failover-master.md`
- `tests/TEST-03-failover-second-node.md`
- `tests/TEST-04-full-recovery.md`

### Via Script

```bash
cd tests
./run-all-tests.sh
```

## Comandos Úteis

### Verificar qual Redis é Master
```bash
docker exec redis-1 redis-cli ROLE | head -1
docker exec redis-2 redis-cli ROLE | head -1
docker exec redis-3 redis-cli ROLE | head -1
```

### Verificar qual nó o HAProxy considera UP
```bash
curl -s http://localhost:8404/stats | grep redis_master
# Ou acesse http://localhost:8404/stats no navegador
```

### Consultar Sentinel sobre o Master atual
```bash
docker exec sentinel-1 redis-cli -p 26379 SENTINEL get-master-addr-by-name mymaster
```

### Escrever através do HAProxy
```bash
docker exec redis-1 redis-cli -h haproxy -p 6379 SET chave valor
```

### Ler de um nó específico
```bash
docker exec redis-1 redis-cli GET chave
docker exec redis-2 redis-cli GET chave
docker exec redis-3 redis-cli GET chave
```

### Derrubar um container
```bash
docker stop redis-1
```

### Subir um container
```bash
docker start redis-1
```

## Tempo Esperado de Failover

- **Sentinel detecta falha**: ~30 segundos (down-after-milliseconds)
- **Sentinel promove novo master**: ~5-10 segundos
- **HAProxy detecta novo master**: ~1-2 segundos (inter 1s)
- **Total**: ~35-45 segundos

## Logs Importantes

### Logs do Sentinel (verificar failover)
```bash
docker logs sentinel-1 --tail=50
```

### Logs do HAProxy (verificar health checks)
```bash
docker logs haproxy --tail=50
```

## Resultados dos Testes

Os resultados de cada execução são salvos em `tests/results/` com timestamp.

## Troubleshooting

### HAProxy não detecta nenhum master
- Verificar se `protected-mode no` está configurado em todos os Redis
- Verificar logs do HAProxy para erros de health check

### Sentinel não promove novo master
- Verificar se o quorum está correto (2 de 3 sentinels)
- Verificar logs dos Sentinels
- Verificar conectividade entre os nós

### Replicação não funciona
- Verificar se `replicaof` está configurado corretamente
- Verificar se as réplicas conseguem conectar no master
- Verificar logs do Redis master e réplicas
