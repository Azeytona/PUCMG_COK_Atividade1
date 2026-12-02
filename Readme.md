Guess Game com Docker Compose

Implementação do jogo de adivinhação Flask (fams/guess_game) orquestrada com Docker Compose. A solução reúne backend Flask com 2 réplicas, PostgreSQL, frontend React servido por NGINX e um NGINX atuando como gateway (proxy reverso e balanceador de carga).

URL de acesso após docker compose up: http://localhost:8080

O código do backend e do frontend não foi alterado. O trabalho está na camada de containers, configuração e orquestração.

1. Arquitetura

Fluxo de requisições:

• O navegador acessa http://localhost:8080, que é o gateway NGINX.
• As rotas /create e /guess/... são encaminhadas ao pool backend_pool, distribuído entre as duas réplicas do backend Flask.
• As demais rotas são servidas pelo NGINX a partir do build do React.
• O backend acessa o PostgreSQL pela rede interna do Compose.

Serviços:

• gateway: imagem nginx:${NGINX_VERSION}-alpine no estágio final do build de docker/frontend.Dockerfile. Faz o proxy reverso, o balanceamento e serve o React. É o único serviço com porta exposta no host (8080).
• backend: build de docker/backend.Dockerfile com Python ${PYTHON_VERSION}. Executa a aplicação Flask em 2 réplicas, na porta interna 5000.
• db: imagem postgres:${POSTGRES_VERSION}-alpine. Armazena os dados do jogo. Não expõe porta no host.

2. Decisões de design

2.1 Serviços

• Cada componente roda em um serviço separado, para ser reconstruído, reiniciado ou substituído sem afetar os demais.
• O frontend usa build em múltiplos estágios. A etapa de build usa Node, e a imagem final contém apenas os arquivos estáticos e o NGINX.
• Foram usadas imagens alpine e slim para reduzir o tamanho e a superfície de ataque.
• O frontend React é servido pelo mesmo NGINX que faz o proxy. Não há um segundo NGINX separado para servir os arquivos estáticos.

2.2 Volumes

• O PostgreSQL grava em /var/lib/postgresql/data, mapeado para o volume nomeado pgdata. Os dados sobrevivem a docker compose down, a reinícios e à recriação de contêineres.
• docker compose down -v remove o volume e apaga todos os dados.
• O código do backend e do frontend é copiado para a imagem no build. Não há bind mount. A imagem é a unidade de versionamento.
• A configuração do gateway (gateway/nginx.conf) é copiada para a imagem durante o build.

2.3 Redes

• O Compose cria uma rede bridge do projeto. Os serviços se resolvem pelo nome (db, backend, gateway).
• Apenas o gateway publica porta no host. Backend e banco não são acessíveis diretamente pela máquina host.

2.4 Balanceamento de carga

• O upstream backend_pool usa server backend:5000 resolve. Com deploy.replicas: 2, o DNS interno do Docker devolve os IPs das duas réplicas.
• A diretiva resolve faz o NGINX reconsultar o DNS a cada 10 segundos (valid=10s). Assim, réplicas recriadas são reconhecidas sem reiniciar o gateway.
• O balanceamento é round-robin, o padrão do NGINX.
• proxy_next_upstream error timeout http_502 http_503 non_idempotent repete a requisição em outra réplica quando uma falha. A opção non_idempotent permite repetir também POST, usado em /create e /guess/....
• A diretiva resolve exige NGINX 1.27.3 ou superior. O projeto usa a versão 1.27.

2.5 Dependências e inicialização

• O backend só inicia após o db passar no healthcheck (pg_isready).
• O gateway depende do backend.

2.6 Resiliência

• restart: always em todos os serviços. Se um contêiner falhar, o Docker o reinicia automaticamente.
• O backend usa init: true. Com isso, o Flask não é PID 1, e uma falha inesperada do processo faz o contêiner sair com código de erro, o que aciona a política de reinício.
• Um docker kill executado pelo cliente Docker é tratado como parada manual. Nesse caso, o contêiner não é reiniciado pela política, mesmo com always. A política volta a valer após o reinício do motor do Docker.
• Por isso, o teste de falha de uma réplica é feito encerrando o processo Flask dentro do contêiner, e não com docker kill.

2.7 Configuração centralizada

• Versões de imagens e credenciais ficam no arquivo .env. O docker-compose.yml não tem versões fixas.
• A aplicação lê a configuração com from_prefixed_env(), que só aceita variáveis com prefixo FLASK_. Por isso, as variáveis do banco são definidas como FLASK_DB_TYPE, FLASK_DB_HOST, FLASK_DB_NAME, FLASK_DB_USER, FLASK_DB_PASSWORD e FLASK_DB_PORT.
• Sem FLASK_DB_TYPE=postgres, a aplicação usa DynamoDB por padrão, o que causa erro de credenciais AWS.
• O .env contém a senha do banco. Este projeto é um trabalho acadêmico local. Em qualquer ambiente real, ele deve ficar fora do repositório.

2.8 Decisões de build do frontend

Duas flags foram necessárias para o build do frontend, sem alterar o código do jogo:

• yarn install --ignore-engines: o pacote @testing-library/jest-dom exige Node 22, e o projeto usa Node 18, conforme o enunciado.
• TSC_COMPILE_ON_ERROR=true: o build falha em um arquivo de teste (App.test) por falta de tipos do react. Essa variável permite concluir o build. Os arquivos de teste não entram no bundle de produção.

3. Pré-requisitos

• Docker Engine 24 ou superior
• Docker Compose v2 (docker compose)
• Git
• Porta 8080 livre no host

Verificação:

docker --version
docker compose version
git --version

4. Instalação e execução

4.1 Clonar este repositório

git clone <URL_DESTE_REPOSITORIO>
cd guess-game-docker

4.2 Obter o código do jogo

O código original é colocado em src/guess_game. Remova a pasta .git gerada por esse clone, para não criar um repositório aninhado:

git clone https://github.com/fams/guess_game.git src/guess_game
rm -rf src/guess_game/.git

No PowerShell:

Remove-Item -Recurse -Force src\guess_game\.git

4.3 Configurar variáveis

Revise o .env. Ele deve conter:

POSTGRES_VERSION=16
POSTGRES_PASSWORD=<defina_uma_senha>
PYTHON_VERSION=3.12
NODE_VERSION=18.17.0
NGINX_VERSION=1.27

Altere POSTGRES_PASSWORD antes de usar em qualquer ambiente que não seja local.

4.4 Subir a aplicação

docker compose up -d --build
docker compose ps

Resultado esperado: db com Up (healthy), backend-1 e backend-2 com Up, e gateway com Up e porta 0.0.0.0:8080->80/tcp.

4.5 Endereços

• Aplicação (frontend): http://localhost:8080
• Criar jogo (API): http://localhost:8080/create
• Adivinhar (API): http://localhost:8080/guess/<game_id>

4.6 Parar a aplicação

docker compose down          # mantém os dados no volume pgdata
docker compose down -v       # remove também o volume e apaga todos os jogos

5. Atualização dos componentes

Cada componente é atualizado trocando a versão no .env. Não é preciso alterar código nem o docker-compose.yml.

• Banco de dados: altere POSTGRES_VERSION. Atenção: trocar a versão maior do PostgreSQL com o volume existente pode impedir a inicialização. Faça backup antes:
docker compose exec db pg_dump -U postgres guess_game > backup.sql
• Backend: altere PYTHON_VERSION. Se a nova versão exigir outras dependências, ajuste requirements.txt em src/guess_game.
• Frontend (build): altere NODE_VERSION. O Node é usado somente no build.
• Gateway e servidor do frontend: altere NGINX_VERSION.

Depois de qualquer alteração:

docker compose up -d --build

6. Testes de funcionamento, resiliência e persistência

Os scripts Test_Script_Windows.ps1 (PowerShell) e Test_Script_Linux.sh (Linux/macOS) executam o roteiro completo e geram um resumo ao final. Não execute docker compose down -v durante o roteiro, pois apaga os jogos usados nos testes 7 a 9.

Execução no PowerShell, na raiz do projeto:

powershell -ExecutionPolicy Bypass -File .\testes.ps1

Execução no Linux ou macOS:

chmod +x testes.sh && ./testes.sh

6.1 Roteiro

• Teste 0: arquitetura (serviços db, backend e gateway)
• Teste 1: estado inicial (duas réplicas de backend, banco e gateway ativos)
• Teste 2: frontend pelo gateway (HTTP 200)
• Teste 3: criação de jogo (retorno com game_id)
• Teste 4: balanceamento (10 requisições POST /create, distribuídas entre backend-1 e backend-2)
• Teste 5/A: continuidade com uma réplica derrubada (docker kill em uma réplica e 20 requisições seguidas)
• Teste 6: reinício automático por falha interna (processo Flask encerrado dentro do contêiner; restarts=1)
• Teste 7: lógica do jogo (/guess/<id> retorna resultado)
• Teste 8: persistência após reinício do banco (dados persistem; resposta só após restart do backend)
• Teste 9: persistência após recriação do contêiner do banco (dados persistem; resposta só após restart do backend)
• Teste B: reinício automático após reinício do motor do Docker (execução manual)

6.2 Resultados obtidos

• Teste 0 a 4: aprovados.
• Teste 5/A: aprovado com ressalva. Sucesso em 19 de 20 requisições. A falha foi isolada, no instante da derrubada da réplica. O gateway não registrou erro de upstream nessa execução.
• Teste 6: aprovado (status=running, restarts=1).
• Teste 7: aprovado (result=Correct).
• Teste 8: aprovado. Após o restart do backend, o jogo criado antes continua respondendo.
• Teste 9: aprovado com ressalva. Sem restart do backend, as requisições retornam HTTP 500. Após o restart do backend, retornam resultado normal. Os dados persistem no volume.
• Teste B: não executado nesta versão do roteiro, execução manual pendente.

7. Limitações conhecidas

• Reconexão ao banco: a aplicação mantém uma única conexão com o PostgreSQL por processo (repository/postgres.py, atributo self.conn) em cada réplica. Ela não restabelece a conexão após uma queda. Quando o banco reinicia ou é recriado, as duas réplicas retornam HTTP 500 com psycopg2.OperationalError: server closed the connection unexpectedly. Os dados continuam no volume pgdata. O procedimento de recuperação é reiniciar o backend: docker compose restart backend. Corrigir isso exigiria alterar o código-fonte, o que o enunciado não permite.
• Reinício após docker kill: conforme observado, restart: always não reinicia um contêiner parado com docker kill até o motor do Docker ser reiniciado. A simulação de falha usa o encerramento do processo dentro do contêiner.
• Falha isolada na derrubada: no teste 5/A, pode ocorrer uma falha isolada no instante da derrubada da réplica.
• Segredo em log: o log do backend imprime a configuração completa da aplicação, incluindo a senha do banco. Em ambiente real, a senha não deve ser registrada em log.
• Dois componentes NGINX: a solução usa um NGINX como gateway e outro dentro da imagem do frontend, conforme o enunciado. Confirme com o professor se essa interpretação atende ao requisito.
• Versão do Node: o projeto usa Node 18 conforme o enunciado. Por isso, o build usa --ignore-engines e TSC_COMPILE_ON_ERROR, descritos na seção 2.8.

8. Estrutura do repositório

guess-game-docker/
├── .env                          # versões das imagens e credenciais
├── .dockerignore
├── .gitignore
├── docker-compose.yml            # orquestração dos serviços
├── README.md
├── Test_Script_Windows.ps1       # roteiro de testes (PowerShell)
├── Test_Script_Linux.sh          # roteiro de testes (Linux/macOS)
├── docker/
│   ├── backend.Dockerfile        # imagem do backend Flask
│   └── frontend.Dockerfile       # build React + NGINX
├── gateway/
│   └── nginx.conf                # proxy reverso e balanceamento
└── src/
    └── guess_game/               # código original do jogo (sem alterações)

9. Solução de problemas

• port is already allocated na porta 8080: outro serviço usa a porta. Altere "8080:80" no docker-compose.yml.
• 502 Bad Gateway: backends parados ou gateway com configuração antiga. Execute docker compose ps. Depois, docker compose up -d --force-recreate gateway.
• 404 em /guess/<id>: game_id vazio, ou jogo apagado por down -v. Crie um jogo novo e use o ID retornado.
• 500 em /guess/<id> após reiniciar o banco: conexão perdida pelo backend. Execute docker compose restart backend.
• Backend em loop de reinício: execute docker compose logs backend. Verifique se as variáveis FLASK_DB_* estão no docker-compose.yml.
• curl: URL rejected: backslash no PowerShell: use Invoke-RestMethod.
• docker kill não reinicia a réplica: comportamento esperado da política de reinício. Use o teste 6 ou reinicie o motor do Docker.