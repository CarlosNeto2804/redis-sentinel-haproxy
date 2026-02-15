# Teste 02 - Failover do Master

## Descrição
Simular falha do Redis Master e validar que o Sentinel promove um novo master e o HAProxy roteia automaticamente para o novo master.

## Objetivo
- ✅ Derrubar o Redis Master atual
- ✅ Validar que o Sentinel detecta a falha
- ✅ Validar que o Sentinel promove um novo master
- ✅ Validar que o HAProxy detecta o novo master
- ✅ Realizar escrita através do HAProxy para o novo master
- ✅ Verificar que os dados continuam sendo replicados

## Pré-condições
- Teste 01 executado com sucesso
- Estado inicial: redis-1 é o master, redis-2 e redis-3 são réplicas
- Todos os containers estão rodando

## Comandos de Teste

### 1. Master atual antes do failover
```bash
docker exec sentinel-1 redis-cli -p 26379 SENTINEL get-master-addr-by-name mymaster
docker exec redis-1 redis-cli ROLE | head -1
docker exec redis-2 redis-cli ROLE | head -1
docker exec redis-3 redis-cli ROLE | head -1
```

**Entrada**: Consulta ao Sentinel e comando ROLE em cada nó

**Saída Esperada**:
```
Master: redis-1 6379
Redis-1: master
Redis-2: slave
Redis-3: slave
```

**Saída Realizada**:
```
redis-1
6379
master
slave
slave
```

**Status**: ✅ **PASSOU** - Estado inicial correto

---

### 2. Pausar o Master (simular falha)
```bash
docker pause redis-1
```

**Entrada**: Comando para pausar o container redis-1

**Observação**: Usamos `docker pause` ao invés de `docker stop` porque:
- `pause` congela o processo mas mantém o container na rede Docker
- Simula melhor uma falha real (processo travado, sem resposta)
- Evita que o Sentinel entre em "tilt mode" por não resolver o hostname

**Saída Esperada**: `redis-1`

**Saída Realizada**: `redis-1` (pausado em 15:15:03)

**Status**: ✅ **PASSOU** - Master pausado com sucesso

---

### 3. Aguardar Sentinel promover novo master
```bash
# Aguardar: down-after-milliseconds (5000ms) + tempo de eleição (~3-5s)
sleep 8
```

**Entrada**: Tempo de espera para o Sentinel detectar falha e promover novo master

**Configuração do Sentinel**:
- `down-after-milliseconds`: 5000ms (5 segundos)
- `failover-timeout`: 15000ms (15 segundos)
- `quorum`: 2 (necessário 2 de 3 Sentinels)

**Tempo Total Esperado**: 5-10 segundos

**Tempo Realizado**: ~8 segundos

**Status**: ✅ **PASSOU** - Tempo adequado para failover

---

### 4. Verificar novo Master
```bash
docker exec sentinel-1 redis-cli -p 26379 SENTINEL get-master-addr-by-name mymaster
docker exec redis-2 redis-cli ROLE | head -1
docker exec redis-3 redis-cli ROLE | head -1
```

**Entrada**: Consulta ao Sentinel sobre novo master e verificação de roles

**Saída Esperada**:
- Sentinel aponta para redis-2 OU redis-3
- Um dos nós (redis-2 ou redis-3) é promovido a master
- O outro permanece como slave

**Saída Realizada**:
```
Novo Master: 172.28.0.13 (redis-3) porta 6379
Redis-2: slave
Redis-3: master
```

**Status**: ✅ **PASSOU** - Redis-3 foi promovido a master

---

### 5. Verificar HAProxy detectou novo master
```bash
curl -s http://localhost:8404/stats | grep redis_master
```

**Entrada**: Consulta à página de estatísticas do HAProxy

**Saída Esperada**:
- redis1: DOWN (pausado)
- redis2: DOWN (não é master)
- redis3: **UP** (novo master)

**Saída Realizada**:
```
redis1: DOWN (pausado)
redis2: DOWN
redis3: UP ✅
```

**Status**: ✅ **PASSOU** - HAProxy detectou redis3 como novo master

---

### 6. Escrever dados através do HAProxy
```bash
CHAVE="teste2_rev_$(date +%s)"
VALOR="valor_apos_failover_teste2"
docker exec redis-2 redis-cli -h haproxy -p 6379 SET "$CHAVE" "$VALOR"
```

**Entrada**:
- Host: `haproxy:6379`
- Comando: `SET teste2_rev_1771182916 "valor_apos_failover_teste2"`

**Saída Esperada**: `OK`

**Saída Realizada**: `OK`

**Status**: ✅ **PASSOU** - Escrita bem-sucedida no novo master através do HAProxy

---

### 7. Verificar replicação nos nós ativos
```bash
docker exec redis-2 redis-cli GET teste2_rev_1771182916
docker exec redis-3 redis-cli GET teste2_rev_1771182916
```

**Entrada**: Comando `GET` nos nós ativos

**Saída Esperada**:
- Redis-2: `valor_apos_failover_teste2`
- Redis-3: `valor_apos_failover_teste2`

**Saída Realizada**:
```
Redis-2: valor_apos_failover_teste2
Redis-3: valor_apos_failover_teste2
```

**Status**: ✅ **PASSOU** - Replicação funcionando corretamente

---

### 8. Verificar persistência de dados antigos
```bash
docker exec redis-2 redis-cli GET teste1_1771182694
docker exec redis-3 redis-cli GET teste1_1771182694
```

**Entrada**: Buscar chave do Teste 01

**Saída Esperada**:
- Redis-2: `valor_inicial_teste1`
- Redis-3: `valor_inicial_teste1`

**Saída Realizada**:
```
Redis-2: valor_inicial_teste1
Redis-3: valor_inicial_teste1
```

**Status**: ✅ **PASSOU** - Dados antigos preservados

---

## Resultado do Teste

| Item | Status |
|------|--------|
| Master inicial identificado | ✅ PASSOU |
| Master pausado com sucesso | ✅ PASSOU |
| Sentinel detectou falha | ✅ PASSOU |
| Sentinel promoveu novo master | ✅ PASSOU |
| HAProxy detectou novo master | ✅ PASSOU |
| Escrita no novo master via HAProxy | ✅ PASSOU |
| Replicação funcionando | ✅ PASSOU |
| Dados antigos preservados | ✅ PASSOU |

### Status Final: ✅ **TESTE PASSOU**

## Observações

1. **Master Original**: redis-1 (172.28.0.11:6379) - PAUSADO
2. **Novo Master**: redis-3 (172.28.0.13:6379) - PROMOVIDO
3. **Réplica Ativa**: redis-2 (172.28.0.12:6379)
4. **Tempo de Failover Total**: ~8 segundos
5. **HAProxy Detection Time**: ~1-2 segundos após promoção
6. **Downtime Percebido**: ~10 segundos total

## Detalhamento do Failover

### Timeline do Failover:
1. **T+0s**: Redis-1 pausado (15:15:03)
2. **T+5s**: Sentinel detecta que redis-1 está down (down-after-milliseconds)
3. **T+6s**: Sentinels votam e promovem redis-3 a master
4. **T+7s**: Redis-3 assume como master, redis-2 se reconfigura como réplica do redis-3
5. **T+8s**: HAProxy detecta que redis-3 passou no health check (comando ROLE retorna "master")
6. **T+10s**: Sistema totalmente operacional com novo master

## Evidências

- Log completo: `tests/results/test-02-revised-execution.log`
- Timestamp Início: 2026-02-15 15:15:03
- Timestamp Fim: 2026-02-15 15:15:16
- Duração: 13 segundos
- Chave de teste: `teste2_rev_1771182916`

## Próximo Teste

Prosseguir para: **TEST-03-failover-second-node.md**

**Nota**: O redis-1 continuará pausado para o próximo teste.
