# Test_Script_Windows.ps1 - roteiro de testes para Windows (PowerShell)
# Executar na raiz do projeto (pasta do docker-compose.yml)
# Uso: powershell -ExecutionPolicy Bypass -File .\Test_Script_Windows.ps1

$ErrorActionPreference = "Continue"
$Base = "http://localhost:8080"
$Json = "application/json"
$Body = '{"password":"abc"}'
$Resultados = New-Object System.Collections.ArrayList

function Titulo($t) { Write-Host ""; Write-Host "=== $t ===" -ForegroundColor Cyan }
function St($ok) { if ($ok) { "APROVADO" } else { "REPROVADO" } }
function Registrar($teste, $status, $obs) {
    [void]$Resultados.Add([pscustomobject]@{ Teste = $teste; Status = $status; Observacao = $obs })
}

function Criar-Jogo {
    try {
        $r = Invoke-RestMethod -Uri "$Base/create" -Method Post -ContentType $Json -Body $Body
        return @{ Codigo = 200; GameId = $r.game_id }
    } catch {
        $c = $_.Exception.Response
        $code = if ($c) { [int]$c.StatusCode } else { 0 }
        return @{ Codigo = $code; GameId = $null }
    }
}

function Chamar-Jogo($gid, $palpite = "abc") {
    try {
        $r = Invoke-RestMethod -Uri "$Base/guess/$gid" -Method Post -ContentType $Json -Body ('{"guess":"' + $palpite + '"}')
        return @{ Codigo = 200; Resultado = $r.result }
    } catch {
        $c = $_.Exception.Response
        $code = if ($c) { [int]$c.StatusCode } else { 0 }
        return @{ Codigo = $code; Resultado = $null }
    }
}

# Teste 0: arquitetura (um unico NGINX)
Titulo "Teste 0: arquitetura"
$servicos = docker compose config --services
$servicos
$arq = ($servicos -contains "gateway") -and ($servicos -contains "backend") -and ($servicos -contains "db") -and -not ($servicos -contains "frontend")
Registrar "0" (St $arq) ("servicos: " + ($servicos -join ", "))

# Teste 1: estado inicial
Titulo "Teste 1: estado inicial"
$estado = docker compose ps --format "{{.Service}} {{.State}}"
$estado
$nb = @($estado | Where-Object { $_ -match '^backend running' }).Count
$ng = @($estado | Where-Object { $_ -match '^gateway running' }).Count
$nd = @($estado | Where-Object { $_ -match '^db running' }).Count
Registrar "1" (St ($nb -eq 2 -and $ng -eq 1 -and $nd -eq 1)) "backend=$nb gateway=$ng db=$nd"

# Teste 2: frontend pelo gateway
Titulo "Teste 2: frontend pelo gateway"
try { $s = (Invoke-WebRequest -Uri "$Base/" -UseBasicParsing).StatusCode } catch { $s = 0 }
"HTTP $s"
Registrar "2" (St ($s -eq 200)) "HTTP $s"

# Teste 3: criacao de jogo
Titulo "Teste 3: criacao de jogo"
$c = Criar-Jogo
$gameId = $c.GameId
"game_id=$gameId"
Registrar "3" (St ([bool]$gameId)) "HTTP $($c.Codigo); game_id=$gameId"

# Teste 4: balanceamento
Titulo "Teste 4: balanceamento"
$ok4 = 0
for ($i = 1; $i -le 10; $i++) { if ((Criar-Jogo).Codigo -eq 200) { $ok4++ } }
$log = docker compose logs --no-color --tail 200 backend | Out-String
$r1 = $log -match "backend-1.*POST /create"
$r2 = $log -match "backend-2.*POST /create"
Registrar "4" (St ($ok4 -eq 10 -and $r1 -and $r2)) "HTTP 200: $ok4/10; backend-1=$r1; backend-2=$r2"

# Testes 5 e A: continuidade com uma replica derrubada
Titulo "Teste 5/A: continuidade com uma replica derrubada"
$id = (docker compose ps -q backend)[0]
docker kill $id | Out-Null
$ok5 = 0; $fail5 = 0
for ($i = 1; $i -le 20; $i++) {
    if ((Criar-Jogo).Codigo -eq 200) { $ok5++ } else { $fail5++ }
    Start-Sleep -Milliseconds 500
}
"Sucesso: $ok5   Falha: $fail5"
docker compose up -d | Out-Null
Start-Sleep -Seconds 10
Registrar "5/A" (St ($fail5 -eq 0)) "Sucesso: $ok5 / Falha: $fail5"

# Teste 6: reinicio automatico por falha interna do processo Flask
Titulo "Teste 6: reinicio automatico por falha interna"
$id = (docker compose ps -q backend)[0]
docker exec $id sh -c 'for p in /proc/[0-9]*; do if grep -aq fla[s]k $p/cmdline 2>/dev/null; then kill -9 ${p#/proc/}; fi; done'
Start-Sleep -Seconds 10
$info = docker inspect -f '{{.State.Status}} {{.RestartCount}}' $id
$info
$partes = $info.Split(" ")
Registrar "6" (St ($partes[0] -eq "running" -and [int]$partes[1] -ge 1)) "status=$($partes[0]) restarts=$($partes[1])"

# Teste 7: logica do jogo
Titulo "Teste 7: logica do jogo"
$g = Chamar-Jogo $gameId
$g.Resultado
Registrar "7" (St ($g.Codigo -eq 200 -and [bool]$g.Resultado)) "HTTP $($g.Codigo); result=$($g.Resultado)"

# Teste 8: persistencia apos reinicio do banco
Titulo "Teste 8: persistencia apos reinicio do banco"
docker compose restart db | Out-Null
Start-Sleep -Seconds 15
docker compose restart backend | Out-Null
Start-Sleep -Seconds 10
$g = Chamar-Jogo $gameId
Registrar "8" (St ($g.Codigo -eq 200 -and [bool]$g.Resultado)) "HTTP $($g.Codigo); result=$($g.Resultado) (restart do backend aplicado)"

# Teste 9: recriacao do contentor do banco
Titulo "Teste 9: recriacao do conteiner do banco"
docker compose up -d --force-recreate db | Out-Null
Start-Sleep -Seconds 15
$sem = Chamar-Jogo $gameId
"Sem restart do backend: HTTP $($sem.Codigo)"
docker compose restart backend | Out-Null
Start-Sleep -Seconds 10
$com = Chamar-Jogo $gameId
"Apos restart do backend: HTTP $($com.Codigo) result=$($com.Resultado)"
Registrar "9" (St ($com.Codigo -eq 200 -and [bool]$com.Resultado)) "sem restart: HTTP $($sem.Codigo); apos restart: HTTP $($com.Codigo)"

# Resumo
Titulo "Resumo"
$Resultados | Format-Table -AutoSize
Write-Host "Teste B (reinicio do motor do Docker) e manual e nao esta incluido." -ForegroundColor Yellow