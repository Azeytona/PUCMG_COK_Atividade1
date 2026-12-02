#!/usr/bin/env bash
# Test_Script_Linux.sh - roteiro de testes para Linux (bash)
# Executar na raiz do projeto (pasta do docker-compose.yml)
# Uso: chmod +x Test_Script_Linux.sh && ./Test_Script_Linux.sh

BASE="http://localhost:8080"
BODY='{"password":"abc"}'
RES=()

titulo() { echo; echo "=== $1 ==="; }
registrar() { RES+=("$(printf '%-6s %-11s %s' "$1" "$2" "$3")"); }
st() { if [ "$1" = "1" ]; then echo APROVADO; else echo REPROVADO; fi; }

criar_jogo() {   # imprime o codigo HTTP; resposta em /tmp/criar.json
  curl -s -o /tmp/criar.json -w "%{http_code}" -X POST "$BASE/create" \
    -H "Content-Type: application/json" -d "$BODY"
}
chamar_jogo() {  # $1 = game_id; imprime o codigo HTTP; resposta em /tmp/jogo.json
  curl -s -o /tmp/jogo.json -w "%{http_code}" -X POST "$BASE/guess/$1" \
    -H "Content-Type: application/json" -d '{"guess":"abc"}'
}

# Teste 0: arquitetura (um unico NGINX)
titulo "Teste 0: arquitetura"
SERV=$(docker compose config --services)
echo "$SERV"
ARQ=0
if echo "$SERV" | grep -qx gateway && echo "$SERV" | grep -qx backend \
   && echo "$SERV" | grep -qx db && ! echo "$SERV" | grep -qx frontend; then ARQ=1; fi
registrar 0 "$(st $ARQ)" "servicos: $(echo $SERV | tr '\n' ' ')"

# Teste 1: estado inicial
titulo "Teste 1: estado inicial"
ESTADO=$(docker compose ps --format '{{.Service}} {{.State}}')
echo "$ESTADO"
NB=$(echo "$ESTADO" | grep -c '^backend running')
NG=$(echo "$ESTADO" | grep -c '^gateway running')
ND=$(echo "$ESTADO" | grep -c '^db running')
OK=0; [ "$NB" -eq 2 ] && [ "$NG" -eq 1 ] && [ "$ND" -eq 1 ] && OK=1
registrar 1 "$(st $OK)" "backend=$NB gateway=$NG db=$ND"

# Teste 2: frontend pelo gateway
titulo "Teste 2: frontend pelo gateway"
CODE=$(curl -s -o /dev/null -w "%{http_code}" "$BASE/")
echo "HTTP $CODE"
OK=0; [ "$CODE" = 200 ] && OK=1
registrar 2 "$(st $OK)" "HTTP $CODE"

# Teste 3: criacao de jogo
titulo "Teste 3: criacao de jogo"
CODE=$(criar_jogo)
cat /tmp/criar.json; echo
GAME_ID=$(sed -n 's/.*"game_id": *"\([^"]*\)".*/\1/p' /tmp/criar.json)
echo "GAME_ID=$GAME_ID"
OK=0; [ "$CODE" = 200 ] && [ -n "$GAME_ID" ] && OK=1
registrar 3 "$(st $OK)" "HTTP $CODE; game_id=$GAME_ID"

# Teste 4: balanceamento
titulo "Teste 4: balanceamento"
OKN=0
for i in $(seq 10); do [ "$(criar_jogo)" = 200 ] && OKN=$((OKN+1)); done
LOG=$(docker compose logs --no-color --tail 200 backend)
R1=0; R2=0
echo "$LOG" | grep -q 'backend-1.*POST /create' && R1=1
echo "$LOG" | grep -q 'backend-2.*POST /create' && R2=1
OK=0; [ "$OKN" -eq 10 ] && [ "$R1" -eq 1 ] && [ "$R2" -eq 1 ] && OK=1
registrar 4 "$(st $OK)" "HTTP 200: $OKN/10; backend-1=$R1; backend-2=$R2"

# Testes 5 e A: continuidade com uma replica derrubada
titulo "Teste 5/A: continuidade com uma replica derrubada"
ID=$(docker compose ps -q backend | head -n 1)
docker kill "$ID" > /dev/null
OK5=0; FAIL5=0
for i in $(seq 20); do
  if [ "$(criar_jogo)" = 200 ]; then OK5=$((OK5+1)); else FAIL5=$((FAIL5+1)); fi
  sleep 0.5
done
echo "Sucesso: $OK5   Falha: $FAIL5"
docker compose up -d > /dev/null
sleep 10
OK=0; [ "$FAIL5" -eq 0 ] && OK=1
registrar 5/A "$(st $OK)" "Sucesso: $OK5 / Falha: $FAIL5"

# Teste 6: reinicio automatico por falha interna do processo Flask
titulo "Teste 6: reinicio automatico por falha interna"
ID=$(docker compose ps -q backend | head -n 1)
docker exec "$ID" sh -c 'for p in /proc/[0-9]*; do if grep -aq fla[s]k $p/cmdline 2>/dev/null; then kill -9 ${p#/proc/}; fi; done'
sleep 10
docker compose ps
INFO=$(docker inspect -f '{{.State.Status}} {{.RestartCount}}' "$ID")
echo "$INFO"
STATUS=${INFO%% *}; RESTARTS=${INFO##* }
OK=0; [ "$STATUS" = running ] && [ "$RESTARTS" -ge 1 ] && OK=1
registrar 6 "$(st $OK)" "status=$STATUS restarts=$RESTARTS"

# Teste 7: logica do jogo
titulo "Teste 7: logica do jogo"
CODE=$(chamar_jogo "$GAME_ID")
cat /tmp/jogo.json; echo
OK=0; [ "$CODE" = 200 ] && grep -q '"result"' /tmp/jogo.json && OK=1
registrar 7 "$(st $OK)" "HTTP $CODE"

# Teste 8: persistencia apos reinicio do banco
titulo "Teste 8: persistencia apos reinicio do banco"
docker compose restart db > /dev/null
sleep 15
docker compose restart backend > /dev/null
sleep 10
CODE=$(chamar_jogo "$GAME_ID")
cat /tmp/jogo.json; echo
OK=0; [ "$CODE" = 200 ] && grep -q '"result"' /tmp/jogo.json && OK=1
registrar 8 "$(st $OK)" "HTTP $CODE (restart do backend aplicado)"

# Teste 9: recriacao do conteiner do banco
titulo "Teste 9: recriacao do conteiner do banco"
docker compose up -d --force-recreate db > /dev/null
sleep 15
SEM=$(chamar_jogo "$GAME_ID")
echo "Sem restart do backend: HTTP $SEM"
docker compose restart backend > /dev/null
sleep 10
COM=$(chamar_jogo "$GAME_ID")
cat /tmp/jogo.json; echo
echo "Apos restart do backend: HTTP $COM"
OK=0; [ "$COM" = 200 ] && grep -q '"result"' /tmp/jogo.json && OK=1
registrar 9 "$(st $OK)" "sem restart: HTTP $SEM; apos restart: HTTP $COM"

# Resumo
titulo "Resumo"
printf '%-6s %-11s %s\n' "TESTE" "STATUS" "OBSERVACAO"
printf '%s\n' "${RES[@]}"
echo
echo "Teste B (reinicio do motor do Docker) e manual e nao esta incluido."