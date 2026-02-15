# Guia Rápido de Referência - Redis Sentinel + HAProxy

## 🚀 Comandos Essenciais

### Gerenciamento do Cluster

```bash
# Iniciar cluster
docker compose up -d

# Parar cluster
docker compose down

# Reiniciar cluster (mantém dados)
docker compose restart

# Limpar tudo (remove dados)
docker compose down -v

# Ver status dos containers
docker compose ps

# Ver logs em tempo real
docker compose logs -f
```

---

## 🔍 Verificações de Status

### Ver Qual Redis é Master

```bash
# Consultar Sentinel
docker exec sentinel-1 redis-cli -p 26379 SENTINEL get-master-addr-by-name mymaster

# Ver role de cada nó
docker exec redis-1 redis-cli ROLE | head -1
docker exec redis-2 redis-cli ROLE | head -1
docker exec redis-3 redis-cli ROLE | head -1
```

### Ver Qual Nó o HAProxy Considera UP

```bash
# Via curl (JSON)
curl -s http://localhost:8404/stats

# Ou abra no navegador
# http://localhost:8404/stats

# Contar quantos estão UP
curl -s http://localhost:8404/stats | grep -c "redis.*UP"
```

### Ver Informações de Replicação

```bash
# Info completo do master
docker exec redis-1 redis-cli INFO replication

# Apenas role e número de réplicas
docker exec redis-1 redis-cli INFO replication | grep -E 'role:|connected_slaves:'
```

---

## 📝 Operações com Dados

### Escrever e Ler (através do HAProxy)

```bash
# Escrever
docker exec redis-1 redis-cli -h haproxy -p 6379 SET chave "valor"

# Ler
docker exec redis-1 redis-cli -h haproxy -p 6379 GET chave

# Múltiplos comandos
docker exec -it redis-1 redis-cli -h haproxy -p 6379
> SET teste "valor"
> GET teste
> exit
```

### Ler de um Nó Específico

```bash
# Ler do redis-1
docker exec redis-1 redis-cli GET chave

# Ler do redis-2
docker exec redis-2 redis-cli GET chave

# Ler do redis-3
docker exec redis-3 redis-cli GET chave
```

### Verificar Replicação

```bash
# Escrever através do HAProxy
docker exec redis-1 redis-cli -h haproxy -p 6379 SET teste_repl "verificar"

# Verificar em todos os nós
echo "Redis-1:" && docker exec redis-1 redis-cli GET teste_repl
echo "Redis-2:" && docker exec redis-2 redis-cli GET teste_repl
echo "Redis-3:" && docker exec redis-3 redis-cli GET teste_repl
```

---

## 🔄 Simulação de Falhas

### Derrubar o Master (simular falha)

```bash
# Descobrir qual é o master
MASTER=$(docker exec sentinel-1 redis-cli -p 26379 SENTINEL get-master-addr-by-name mymaster | head -1)
echo "Master atual: $MASTER"

# Pausar o master (USE PAUSE, NÃO STOP!)
docker pause redis-1  # ou redis-2 ou redis-3 dependendo do master

# Aguardar failover (~10 segundos)
sleep 10

# Ver novo master
docker exec sentinel-1 redis-cli -p 26379 SENTINEL get-master-addr-by-name mymaster
```

### Recuperar Nó Pausado

```bash
# Despausar
docker unpause redis-1

# Aguardar reconexão (~15 segundos)
sleep 15

# Verificar que virou réplica
docker exec redis-1 redis-cli ROLE | head -1
```

### Derrubar Múltiplos Nós

```bash
# Pausar 2 nós (deixar apenas 1)
docker pause redis-1 redis-2

# Sistema continua funcionando com apenas o master
docker exec redis-3 redis-cli -h haproxy -p 6379 SET teste "funciona"

# Recuperar todos
docker unpause redis-1 redis-2
sleep 15
```

---

## 📊 Monitoramento

### Logs do Sentinel (ver failovers)

```bash
# Últimas 50 linhas
docker logs sentinel-1 --tail=50

# Seguir em tempo real
docker logs -f sentinel-1

# Buscar por eventos específicos
docker logs sentinel-1 | grep "failover"
docker logs sentinel-1 | grep "promoted"
docker logs sentinel-1 | grep "master"
```

### Logs do HAProxy (ver health checks)

```bash
# Últimas 50 linhas
docker logs haproxy --tail=50

# Seguir em tempo real
docker logs -f haproxy

# Buscar por UP/DOWN
docker logs haproxy | grep "is UP"
docker logs haproxy | grep "is DOWN"
```

### Logs do Redis

```bash
# Ver logs de um Redis
docker logs redis-1 --tail=50

# Ver logs de replicação
docker logs redis-1 | grep "replication"
docker logs redis-1 | grep "MASTER"
```

---

## 🔧 Troubleshooting

### HAProxy não detecta nenhum master

```bash
# 1. Verificar se Redis tem protected-mode no
docker exec redis-1 redis-cli CONFIG GET protected-mode

# 2. Verificar se HAProxy consegue conectar
docker exec haproxy nc -zv redis-1 6379

# 3. Verificar health check
docker logs haproxy --tail=20 | grep "redis"

# 4. Testar comando ROLE manualmente
docker exec haproxy sh -c "echo '*1\r\n\$4\r\nROLE\r\n' | nc redis-1 6379"
```

### Sentinel em "tilt mode"

```bash
# Ver logs
docker logs sentinel-1 | grep "tilt"

# Causa comum: usado docker stop ao invés de docker pause
# Solução: Subir o container novamente
docker start redis-1
sleep 10

# Verificar que saiu do tilt
docker logs sentinel-1 --tail=10
```

### Replicação não funciona

```bash
# 1. Verificar role do master
docker exec redis-1 redis-cli ROLE

# 2. Ver info de replicação
docker exec redis-1 redis-cli INFO replication

# 3. Ver se réplicas estão conectadas
docker exec redis-1 redis-cli INFO replication | grep connected_slaves

# 4. Ver logs da réplica
docker logs redis-2 | grep -E "MASTER|replication"
```

### Dados não persistem

```bash
# 1. Verificar se AOF está habilitado
docker exec redis-1 redis-cli CONFIG GET appendonly

# 2. Ver arquivos de persistência
docker exec redis-1 ls -lh /data/

# 3. Verificar logs de AOF
docker logs redis-1 | grep AOF
```

---

## 🧪 Executar Testes

### Testes Automatizados

```bash
cd tests
./run-all-tests.sh
```

### Teste Manual Rápido

```bash
# 1. Escrever dado
docker exec redis-1 redis-cli -h haproxy -p 6379 SET teste_manual "$(date)"

# 2. Verificar master atual
docker exec sentinel-1 redis-cli -p 26379 SENTINEL get-master-addr-by-name mymaster

# 3. Derrubar master (substitua redis-1 pelo master atual)
docker pause redis-1

# 4. Aguardar failover
sleep 10

# 5. Verificar novo master
docker exec sentinel-1 redis-cli -p 26379 SENTINEL get-master-addr-by-name mymaster

# 6. Escrever novo dado
docker exec redis-2 redis-cli -h haproxy -p 6379 SET teste_failover "$(date)"

# 7. Recuperar nó original
docker unpause redis-1
sleep 15

# 8. Verificar dados em todos os nós
docker exec redis-1 redis-cli GET teste_manual
docker exec redis-1 redis-cli GET teste_failover
```

---

## 📋 Comandos do Sentinel

### Informações do Master

```bash
# Endereço do master
docker exec sentinel-1 redis-cli -p 26379 SENTINEL get-master-addr-by-name mymaster

# Info completa do master
docker exec sentinel-1 redis-cli -p 26379 SENTINEL master mymaster

# Lista de réplicas
docker exec sentinel-1 redis-cli -p 26379 SENTINEL replicas mymaster

# Lista de sentinels
docker exec sentinel-1 redis-cli -p 26379 SENTINEL sentinels mymaster
```

### Forçar Failover (manual)

```bash
# ⚠️ Cuidado: força promoção de nova réplica
docker exec sentinel-1 redis-cli -p 26379 SENTINEL failover mymaster

# Aguardar
sleep 5

# Verificar novo master
docker exec sentinel-1 redis-cli -p 26379 SENTINEL get-master-addr-by-name mymaster
```

### Reset Sentinel (emergência)

```bash
# ⚠️ Cuidado: reseta estado do Sentinel
docker exec sentinel-1 redis-cli -p 26379 SENTINEL reset mymaster

# Restart Sentinel
docker restart sentinel-1 sentinel-2 sentinel-3
```

---

## 🔐 Segurança (para produção)

### Adicionar Senha ao Redis

```bash
# 1. Editar config files (redis/*.conf)
# Adicionar:
# requirepass senha_forte
# masterauth senha_forte

# 2. Reiniciar Redis
docker compose restart redis-1 redis-2 redis-3

# 3. Conectar com senha
docker exec redis-1 redis-cli -a senha_forte GET chave
```

### Configurar Sentinel com Senha

```bash
# 1. Editar config files (sentinel/*.conf)
# Adicionar:
# sentinel auth-pass mymaster senha_forte

# 2. Reiniciar Sentinel
docker compose restart sentinel-1 sentinel-2 sentinel-3
```

---

## 📈 Performance

### Ver Estatísticas do Redis

```bash
# Estatísticas gerais
docker exec redis-1 redis-cli INFO stats

# Comandos mais usados
docker exec redis-1 redis-cli INFO commandstats

# Uso de memória
docker exec redis-1 redis-cli INFO memory

# Clientes conectados
docker exec redis-1 redis-cli CLIENT LIST
```

### Monitorar Comandos em Tempo Real

```bash
# Ver todos os comandos sendo executados
docker exec redis-1 redis-cli MONITOR

# Ctrl+C para parar
```

### Latência de Replicação

```bash
# Ver offset de replicação do master
docker exec redis-1 redis-cli INFO replication | grep master_repl_offset

# Ver offset de cada réplica
docker exec redis-2 redis-cli INFO replication | grep slave_repl_offset
docker exec redis-3 redis-cli INFO replication | grep slave_repl_offset

# Diferença = latência de replicação
```

---

## 🎯 One-Liners Úteis

```bash
# Ver status completo de uma vez
echo "=== MASTER ATUAL ===" && \
docker exec sentinel-1 redis-cli -p 26379 SENTINEL get-master-addr-by-name mymaster && \
echo "\n=== ROLES ===" && \
echo "Redis-1: $(docker exec redis-1 redis-cli ROLE | head -1)" && \
echo "Redis-2: $(docker exec redis-2 redis-cli ROLE | head -1)" && \
echo "Redis-3: $(docker exec redis-3 redis-cli ROLE | head -1)" && \
echo "\n=== HAPROXY UP ===" && \
curl -s http://localhost:8404/stats | grep -o "redis[123].*UP" | head -1

# Contar quantos nós estão UP
docker ps --filter "name=redis" --filter "status=running" | grep -c redis

# Ver último failover do Sentinel
docker logs sentinel-1 | grep "failover" | tail -5

# Ver última mudança de status no HAProxy
docker logs haproxy | grep -E "is UP|is DOWN" | tail -5
```

---

## 🆘 Comandos de Emergência

### Sistema não responde

```bash
# 1. Reiniciar HAProxy
docker restart haproxy

# 2. Se não resolver, reiniciar tudo
docker compose restart

# 3. Se ainda não resolver, recriar cluster
docker compose down
docker compose up -d
```

### Perda total de dados (último recurso)

```bash
# ⚠️ CUIDADO: APAGA TUDO!
docker compose down -v
docker compose up -d
```

### Backup rápido

```bash
# Fazer backup dos dados
docker exec redis-1 redis-cli BGSAVE
docker cp redis-1:/data/dump.rdb ./backup-$(date +%Y%m%d-%H%M%S).rdb
```

### Restaurar backup

```bash
# 1. Parar Redis
docker stop redis-1

# 2. Copiar backup
docker cp backup-XXXXXXXX.rdb redis-1:/data/dump.rdb

# 3. Iniciar Redis
docker start redis-1
```

---

## 📚 Referências Rápidas

### Portas

- **6379**: Redis (todos os nós)
- **26379**: Sentinel (todos os nós)
- **8404**: HAProxy Stats

### Arquivos de Configuração

- `redis/redis-*.conf`: Config do Redis
- `sentinel/sentinel-*.conf`: Config do Sentinel
- `haproxy/haproxy.cfg`: Config do HAProxy
- `docker-compose.yml`: Definição dos containers

### Documentação

- [README.md](README.md): Documentação principal
- [TESTING.md](TESTING.md): Guia de testes
- [TESTS-SUMMARY.md](TESTS-SUMMARY.md): Resumo dos testes executados
- [tests/README.md](tests/README.md): Detalhes dos testes

---

**💡 Dica**: Salve este arquivo como favorito para consultas rápidas!
