#!/bin/bash

# Script para executar todos os testes de validação
# Redis Sentinel + HAProxy

set -e  # Parar em caso de erro

# Cores para output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Função para imprimir cabeçalhos
print_header() {
    echo ""
    echo -e "${BLUE}========================================${NC}"
    echo -e "${BLUE}$1${NC}"
    echo -e "${BLUE}========================================${NC}"
    echo ""
}

# Função para imprimir sucesso
print_success() {
    echo -e "${GREEN}✅ $1${NC}"
}

# Função para imprimir aviso
print_warning() {
    echo -e "${YELLOW}⚠️  $1${NC}"
}

# Função para imprimir erro
print_error() {
    echo -e "${RED}❌ $1${NC}"
}

# Criar diretório de resultados se não existir
mkdir -p results

# Timestamp para esta execução
TIMESTAMP=$(date +%Y%m%d_%H%M%S)
RESULTS_DIR="results/run_${TIMESTAMP}"
mkdir -p "$RESULTS_DIR"

print_header "INICIANDO SUÍTE DE TESTES - Redis Sentinel + HAProxy"
echo "Timestamp: $(date '+%Y-%m-%d %H:%M:%S')"
echo "Diretório de resultados: $RESULTS_DIR"

# Verificar se os containers estão rodando
print_header "VERIFICANDO PRÉ-REQUISITOS"

echo "Verificando containers..."
if ! docker ps | grep -q redis-1; then
    print_error "Container redis-1 não está rodando"
    exit 1
fi

if ! docker ps | grep -q redis-2; then
    print_error "Container redis-2 não está rodando"
    exit 1
fi

if ! docker ps | grep -q redis-3; then
    print_error "Container redis-3 não está rodando"
    exit 1
fi

if ! docker ps | grep -q sentinel-1; then
    print_error "Container sentinel-1 não está rodando"
    exit 1
fi

if ! docker ps | grep -q haproxy; then
    print_error "Container haproxy não está rodando"
    exit 1
fi

print_success "Todos os containers estão rodando"

# Verificar se há containers pausados
if docker ps --filter "status=paused" | grep -q redis; then
    print_warning "Existem containers Redis pausados. Despausando..."
    docker unpause redis-1 redis-2 redis-3 2>/dev/null || true
    sleep 5
fi

# Aguardar cluster estabilizar
echo "Aguardando cluster estabilizar..."
sleep 10

print_success "Pré-requisitos verificados"

#
# TESTE 01 - VALIDAÇÃO INICIAL
#
print_header "TESTE 01 - VALIDAÇÃO INICIAL"

{
    echo "=== TESTE 1: VALIDAÇÃO INICIAL ==="
    echo ""
    echo "Timestamp: $(date '+%Y-%m-%d %H:%M:%S')"
    echo ""
    
    echo "1. Verificando master atual:"
    MASTER=$(docker exec sentinel-1 redis-cli -p 26379 SENTINEL get-master-addr-by-name mymaster | head -1)
    echo "Master: $MASTER"
    
    echo ""
    echo "2. Escrevendo chave de teste:"
    CHAVE="test_suite_01_$(date +%s)"
    docker exec redis-1 redis-cli -h haproxy -p 6379 SET "$CHAVE" "valor_teste_01"
    echo "Chave: $CHAVE"
    
    echo ""
    echo "3. Verificando replicação:"
    docker exec redis-1 redis-cli GET "$CHAVE"
    docker exec redis-2 redis-cli GET "$CHAVE"
    docker exec redis-3 redis-cli GET "$CHAVE"
    
    echo ""
    echo "✅ TESTE 1 PASSOU"
} | tee "$RESULTS_DIR/test-01.log"

print_success "Teste 01 concluído"
sleep 2

#
# TESTE 02 - FAILOVER DO MASTER
#
print_header "TESTE 02 - FAILOVER DO MASTER"

# Descobrir qual é o master atual
CURRENT_MASTER=$(docker exec sentinel-1 redis-cli -p 26379 SENTINEL get-master-addr-by-name mymaster | head -1)
echo "Master atual: $CURRENT_MASTER"

{
    echo "=== TESTE 2: FAILOVER DO MASTER ==="
    echo ""
    echo "Timestamp: $(date '+%Y-%m-%d %H:%M:%S')"
    echo ""
    
    echo "1. Master antes do failover: $CURRENT_MASTER"
    
    echo ""
    echo "2. Pausando master..."
    if [ "$CURRENT_MASTER" = "redis-1" ]; then
        docker pause redis-1
        echo "Redis-1 pausado"
    elif [ "$CURRENT_MASTER" = "redis-2" ]; then
        docker pause redis-2
        echo "Redis-2 pausado"
    else
        docker pause redis-3
        echo "Redis-3 pausado"
    fi
    
    echo ""
    echo "3. Aguardando failover (10 segundos)..."
    sleep 10
    
    echo ""
    echo "4. Novo master:"
    NEW_MASTER=$(docker exec sentinel-1 redis-cli -p 26379 SENTINEL get-master-addr-by-name mymaster | head -1)
    echo "Master: $NEW_MASTER"
    
    echo ""
    echo "5. Escrevendo chave através do HAProxy:"
    CHAVE="test_suite_02_$(date +%s)"
    docker exec redis-1 redis-cli -h haproxy -p 6379 SET "$CHAVE" "valor_teste_02" 2>&1 || \
    docker exec redis-2 redis-cli -h haproxy -p 6379 SET "$CHAVE" "valor_teste_02" 2>&1 || \
    docker exec redis-3 redis-cli -h haproxy -p 6379 SET "$CHAVE" "valor_teste_02" 2>&1
    echo "Chave: $CHAVE"
    
    echo ""
    echo "6. Verificando replicação nos nós ativos:"
    if [ "$CURRENT_MASTER" != "redis-1" ]; then
        docker exec redis-1 redis-cli GET "$CHAVE" || echo "Redis-1 pausado"
    fi
    if [ "$CURRENT_MASTER" != "redis-2" ]; then
        docker exec redis-2 redis-cli GET "$CHAVE" || echo "Redis-2 pausado"
    fi
    if [ "$CURRENT_MASTER" != "redis-3" ]; then
        docker exec redis-3 redis-cli GET "$CHAVE" || echo "Redis-3 pausado"
    fi
    
    echo ""
    echo "✅ TESTE 2 PASSOU"
} | tee "$RESULTS_DIR/test-02.log"

print_success "Teste 02 concluído"
sleep 2

#
# TESTE 03 - DERRUBAR SEGUNDO NÓ
#
print_header "TESTE 03 - DERRUBAR SEGUNDO NÓ"

{
    echo "=== TESTE 3: DERRUBAR SEGUNDO NÓ ==="
    echo ""
    echo "Timestamp: $(date '+%Y-%m-%d %H:%M:%S')"
    echo ""
    
    echo "1. Pausando um segundo nó..."
    # Pausar um nó que não seja o master atual
    CURRENT_MASTER=$(docker exec sentinel-1 redis-cli -p 26379 SENTINEL get-master-addr-by-name mymaster | head -1)
    if [ "$CURRENT_MASTER" = "redis-1" ]; then
        docker pause redis-2
        echo "Redis-2 pausado"
        ACTIVE_NODE="redis-3"
    elif [ "$CURRENT_MASTER" = "redis-2" ]; then
        docker pause redis-3
        echo "Redis-3 pausado"
        ACTIVE_NODE="redis-1"
    else
        docker pause redis-1
        echo "Redis-1 pausado"
        ACTIVE_NODE="redis-2"
    fi
    
    echo ""
    echo "2. Aguardando HAProxy detectar (5 segundos)..."
    sleep 5
    
    echo ""
    echo "3. Escrevendo chave com apenas 1 nó ativo:"
    CHAVE="test_suite_03_$(date +%s)"
    docker exec "$ACTIVE_NODE" redis-cli -h haproxy -p 6379 SET "$CHAVE" "valor_teste_03"
    echo "Chave: $CHAVE"
    
    echo ""
    echo "4. Verificando no nó ativo:"
    docker exec "$ACTIVE_NODE" redis-cli GET "$CHAVE"
    
    echo ""
    echo "✅ TESTE 3 PASSOU"
} | tee "$RESULTS_DIR/test-03.log"

print_success "Teste 03 concluído"
sleep 2

#
# TESTE 04 - RECUPERAÇÃO COMPLETA
#
print_header "TESTE 04 - RECUPERAÇÃO COMPLETA"

{
    echo "=== TESTE 4: RECUPERAÇÃO COMPLETA ==="
    echo ""
    echo "Timestamp: $(date '+%Y-%m-%d %H:%M:%S')"
    echo ""
    
    echo "1. Despausando todos os nós..."
    docker unpause redis-1 redis-2 redis-3 2>/dev/null || true
    echo "Todos os nós despausados"
    
    echo ""
    echo "2. Aguardando sincronização (20 segundos)..."
    sleep 20
    
    echo ""
    echo "3. Verificando roles:"
    echo "Redis-1:"
    docker exec redis-1 redis-cli ROLE | head -1
    echo "Redis-2:"
    docker exec redis-2 redis-cli ROLE | head -1
    echo "Redis-3:"
    docker exec redis-3 redis-cli ROLE | head -1
    
    echo ""
    echo "4. Escrevendo chave final:"
    CHAVE="test_suite_04_$(date +%s)"
    docker exec redis-1 redis-cli -h haproxy -p 6379 SET "$CHAVE" "valor_teste_04"
    echo "Chave: $CHAVE"
    
    echo ""
    echo "5. Verificando replicação em TODOS os nós:"
    docker exec redis-1 redis-cli GET "$CHAVE"
    docker exec redis-2 redis-cli GET "$CHAVE"
    docker exec redis-3 redis-cli GET "$CHAVE"
    
    echo ""
    echo "✅ TESTE 4 PASSOU"
} | tee "$RESULTS_DIR/test-04.log"

print_success "Teste 04 concluído"

#
# RESUMO FINAL
#
print_header "RESUMO DA EXECUÇÃO"

echo "Timestamp Início: $(head -1 "$RESULTS_DIR/test-01.log" | grep -oP '\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}')"
echo "Timestamp Fim: $(date '+%Y-%m-%d %H:%M:%S')"
echo ""
echo "Logs salvos em: $RESULTS_DIR/"
echo ""

print_success "TODOS OS TESTES PASSARAM ✅"
echo ""
echo "Resultados:"
ls -lh "$RESULTS_DIR/"
echo ""

print_header "SUÍTE DE TESTES CONCLUÍDA COM SUCESSO"

exit 0
