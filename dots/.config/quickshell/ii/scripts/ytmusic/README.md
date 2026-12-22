# Backend do player de YouTube Music

Veja também [Discord, Last.fm e preferências de privacidade](INTEGRACOES.md).

Veja o [roteiro de prototipagem da interface](PROTOTIPO.md) e as [funcionalidades pendentes](PENDENCIAS.md).

O futuro app standalone pode iniciar `scripts/ytmusic/music` em um
`Process` com stdin aberto e ler stdout via `SplitParser`. O processo dura
enquanto o app estiver aberto. O tema CSS existente continua independente.

## Backend Kotlin e compilação nativa

Quem só usa o app não precisa de Java. O lançador `music` escolhe, nesta ordem:
o binário nativo ou a compilação locais, se forem mais novos que o código, o
pacote publicado pelo CI e, sem pacote para este código, uma compilação local
com JDK 21 ou mais novo.

O pacote (`backend-bundle.sh`, `.github/workflows/music-backend.yml`) traz o
backend e um Java mínimo, cerca de 35 MB, em uma pré-release com o hash do
código. É baixado na primeira abertura para `~/.local/share/ii-music/backend`,
conferido por SHA-256 e só é baixado de novo se o backend mudar. Enquanto isso o
processo emite `{"event":"backendSetup","state":"downloading","percent":40}`
(também `building`, `ready` e `failed` com `reason`). `II_HELPERS_REPO` troca o
repositório das pré-releases.

Idioma e país vêm de `env.sh`: o idioma do shell e o país do fuso horário.
`II_MUSIC_LANG` e `II_MUSIC_COUNTRY` têm prioridade.

Para trabalhar no backend, em scripts/ytmusic:

```sh
(cd kotlin && ./gradlew --no-daemon test installDist)
GRAALVM_HOME=/caminho/para/graalvm-jdk-25 ./kotlin/native-build
```

O segundo comando é opcional. Ele executa os testes, usa consultas públicas
e reprodução silenciosa para gerar metadados e compila para a CPU local.
Requer GraalVM com native-image, GCC, cabeçalhos da libc e zlib. O processo
de compilação usa muito mais memória que o app. Use `II_MUSIC_NATIVE=0` para
testar a JVM e `II_MUSIC_NATIVE=1` para exigir o binário já compilado.

O backend usa [InnerTubeX v0.11.9](https://github.com/MetrolistGroup/innertubex/tree/v0.11.9)
(GPL v3) e segue a composição da home do
[Metrolist 14.0.1](https://github.com/MetrolistGroup/Metrolist/blob/v14.0.1/shared/src/commonMain/kotlin/com/metrolist/shared/viewmodels/HomeViewModel.kt).
Não existe dependência de Compose. A interface de login e a carga de teste são QML.

A busca de músicas e o catálogo consultam WEB_REMIX. A home combina
FEmusic_home e FEmusic_explore, segue até três continuações e remove itens
repetidos. As seções públicas da home visitante usam um cache de dois
minutos. A sessão autenticada é isolada das consultas públicas e da resolução
de áudio. Veja [desempenho e cache](DESEMPENHO.md) para o contrato de
cancelamento, a prévia da Home e os testes do backend nativo.

O InnerTubeX resolve áudio diretamente. O mpv do sistema roda apenas durante
a reprodução, usa um socket privado em diretório temporário e recebe a URL
fora da linha de comando. A fila reutiliza o mesmo mpv durante as trocas.
O player libera o processo no fim da fila, em stop ou ao fechar o backend. Pause mantém a faixa aberta. O áudio requer mpv.
Streams que exigem SABR, intervalos HTTP limitados ou conta não estão cobertos.

O auxiliar Python `worker` atende uma consulta de cada vez e sai. Ainda é
utilizado por OAuth, rádio, sugestões, filtros adicionais e detalhes de álbuns
e artistas. Requer uv no PATH e Python 3.11+. O backend antigo `backend.py`
permanece disponível separadamente com libmpv, yt-dlp e Node.js ou Deno.

## Teste interativo

Na raiz do ii, execute `./scripts/ytmusic/music --silent` e envie uma
linha por vez. Remova `--silent` para ouvir. Encerre com Ctrl+D.

```jsonl
{"id":1,"op":"search","query":"Daft Punk One More Time","limit":3}
{"id":2,"op":"radio","videoId":"wU26xVT_vBU","limit":10}
{"id":3,"op":"play","videoId":"wU26xVT_vBU"}
{"id":4,"op":"status"}
{"id":5,"op":"pause"}
{"id":6,"op":"seek","value":45}
{"id":7,"op":"volume","value":30}
{"id":8,"op":"resume"}
{"id":9,"op":"stop"}
```

Cada resposta contém o mesmo id e um campo result ou error. As consultas
rodam em outra thread e podem terminar depois dos comandos de áudio.
Play confirma o início do carregamento. Aguarde o evento loaded antes de
avançar na faixa. Outros eventos possíveis são ended e error (playback_failed).
Consulte status para posição e duração em segundos. Volume varia de 0 a 100.
Search, radio e library recebem limit entre 1 e 50. Radio devolve sugestões
para a fila, sem iniciar reprodução automática.

## Fila, recomendações e reprodução

A fila é local, dura até fechar o processo e aceita até 2.000 IDs, inclusive
repetidos. Os índices começam em zero. `play` substitui a fila por uma faixa.
`stop` libera o mpv e conserva a seleção. Use `queueSelect` para tocar de novo.

```jsonl
{"id":10,"op":"queueSet","ids":["wU26xVT_vBU","Rgrt_8mXrK8"],"index":1}
{"id":11,"op":"queueInsert","videoId":"wU26xVT_vBU","next":true}
{"id":12,"op":"queueMove","from":2,"to":0}
{"id":13,"op":"queueRemove","index":0}
{"id":14,"op":"queueSelect","index":0}
{"id":15,"op":"next"}
{"id":16,"op":"previous"}
{"id":17,"op":"queue"}
{"id":18,"op":"related","limit":10}
{"id":19,"op":"autoplay","enabled":true}
```

As operações da fila devolvem `ids`, `index` e `autoplay`. Sem `next:true`,
a inserção vai para o fim. Remover a ocorrência em reprodução inicia a
seguinte se houver. Remover a última em reprodução para o áudio.
Ao terminar uma música, o evento `advanced` informa o novo índice e
`loaded` confirma o carregamento. `ended` sinaliza o fim natural da fila.
A reprodução automática vem desligada. Ao ativá-la, o backend tenta acrescentar
uma sugestão inédita da rádio pública no fim da fila. Consulte `queue` após
`advanced` para atualizar a lista. `related` somente consulta as sugestões.

### Letras e clipes

Após `loaded`, o QML pode solicitar a letra uma vez e acompanhar `status`.

```jsonl
{"id":20,"op":"lyrics"}
{"id":21,"op":"status"}
{"id":22,"op":"video","enabled":true}
{"id":23,"op":"video","enabled":false}
```

`lyrics` e `related` aceitam `videoId` opcional e usam a faixa atual por
padrão. `kind` pode ser `synced` com `lines` contendo `startMs`, `endMs` e
`text`, `plain` com `text` ou `unavailable`. `status.lineIndex` segue a posição
do áudio, inclusive após pausa ou salto. O valor -1 indica ausência de verso ativo.

O vídeo é uma trilha externa do mesmo mpv. A posição em segundos é preservada,
mas edições com introduções ou cortes diferentes podem ficar fora de sincronia.
Aguarde `video_loaded` ou `video_unavailable`. Sem clipe, o áudio continua.
O vídeo usa a janela do mpv até existir integração visual com QML. O modo
`--silent` descarta imagem e som. Se o InnerTubeX não fornecer uma URL de
vídeo, o auxiliar usa yt-dlp com Node.js temporariamente, limitado a 720p.

### Paginação

```jsonl
{"id":24,"op":"page","section":"liked","limit":35}
{"id":25,"op":"page","section":"liked","limit":35,"cursor":"CURSOR_DA_RESPOSTA"}
{"id":26,"op":"page","playlistId":"LM","limit":50}
```

Use a sessão web para seções da biblioteca. Playlists públicas também aceitam
`guest:true`. Repita a mesma coleção e passe o último `cursor` recebido.
Acrescente `items` na ordem original, mantendo as repetições. O limite é
de 1 a 50 por chamada. Pare em `hasMore:false` e `cursor:null`. O processo
guarda até oito cursores de uso único por cinco minutos. Se receber
`cursor_expired`, reinicie a consulta sem cursor. As respostas de `library`
e `playlist` continuam disponíveis no formato anterior.

## Login web do player

Execute `./scripts/ytmusic/web-login.py` na raiz do shell. Entre no site
do YouTube Music e clique em Conectar quando a conta estiver visível.
O uv obtém PySide6 e Qt WebEngine no primeiro uso. O perfil é temporário
e exclusivo do player. A janela fecha ao salvar ou após cinco minutos.
`--check` valida a criação do QML e do perfil sem exibir uma janela.

Apenas a sessão do domínio YouTube necessária para autenticação vai ao
Secret Service (application ii-ytmusic, type web). Ela tem acesso à conta.
Não copie cookies para o config.json ou para logs. A sessão permite consultas e alterações na conta.
O comando account indica a presença da sessão. Profile e home
compartilham a validação remota por até 60 segundos. Se expirar, faça novo login. A sessão web tem prioridade.
A reprodução é anônima. Só uma faixa com restrição de idade é pedida de novo com
essa sessão (`worker --audio-signed`, `signed_audio.py`). Sem sessão o erro é
`age_restricted`; com uma conta sem idade confirmada, `age_unconfirmed`.
`{"op":"webLogout"}` remove apenas a sessão web e restaura o OAuth se existir.
`{"op":"logout"}` remove as sessões locais dos dois métodos.

## Alternativa OAuth no navegador

Na raiz do ii, execute `./scripts/ytmusic/login.py`. O script usa o cliente
Google Desktop do shell, abre o navegador padrão e aguarda por cinco minutos
em 127.0.0.1 com porta dinâmica, state e PKCE. O consentimento pede o escopo
youtube (gerenciar a conta). O escopo youtube.readonly foi recusado pelo
YouTube Music nos testes. As operações implementadas são de leitura.

O Secret Service guarda a sessão via secret-tool (application ii-ytmusic,
type oauth). A próxima consulta detecta o login. Não envie tokens ao QML.
A operação account indica sessão armazenada. Logout remove a sessão local,
mantendo o cadastro do cliente. Para revogar o acesso, use a conta Google.
O script só precisa ser executado para entrar ou trocar de conta.

O fluxo alternativo para um cliente de TV usa o backend Python independente com `backend.py --configure`
(substitui o cadastro), depois login e poll a cada retryAfter segundos.
O cliente Desktop usa exclusivamente login.py.

## Catálogo e biblioteca

```jsonl
{"id":8,"op":"ping"}
{"id":9,"op":"explore"}
{"id":10,"op":"account"}
{"id":11,"op":"home","rows":8,"limit":12}
{"id":12,"op":"home","guest":true}
{"id":13,"op":"library","section":"songs","limit":50}
{"id":14,"op":"library","section":"liked"}
{"id":15,"op":"library","section":"playlists"}
{"id":16,"op":"library","section":"albums"}
{"id":17,"op":"library","section":"artists"}
{"id":18,"op":"suggestions","query":"daft"}
{"id":19,"op":"search","filter":"albums","query":"Daft Punk"}
{"id":20,"op":"album","browseId":"MPREb_uWQeJO6Z53u"}
{"id":21,"op":"artist","browseId":"UCRr1xG_2WIDs18a6cIiCxeA"}
{"id":22,"op":"playlist","playlistId":"LM"}
{"id":23,"op":"library","section":"history"}
{"id":24,"op":"profile"}
{"id":25,"op":"library","section":"trackArtists"}
```

Home retorna sections com title e items. Rows limita as seções (1–20) e
limit limita os itens por seção (1–50). Source identifica a origem.

- `innertubex_web` usa a home da conta combinada com Explorar.
- `innertubex` identifica a descoberta pública da JVM.
- `innertubex_library_radio` combina essa descoberta com rádio e biblioteca.

No modo alternativo (`backend.py`), os valores são os seguintes.

- `music` indica o feed autenticado do YouTube Music, quando aceito.
- `library_radio` combina rádio de uma música da biblioteca, faixas salvas,
  playlists pessoais e seções públicas do Brasil. Foi o modo validado com OAuth.
- `public` indica a home de visitante. Warning pode indicar erro de acesso.

Em library, artists lista as inscrições e trackArtists os artistas das faixas.
Use videoId para play ou radio, playlistId para playlist (inclusive álbuns
da biblioteca), browseId para album ou artist e radioId para radio de artista.
Busca pública aceita songs, videos, artists, albums ou playlists. As pesquisas
de álbuns e playlists usam o parser inglês com região BR. O áudio é público.
A sincronização do histórico é opcional e começa desligada.

Quando o cliente Music web rejeita OAuth com HTTP 400, music_tv.py lê a
biblioteca pelo cliente de TV. O formato é interno e pode mudar. Referência
de compatibilidade em [ytmusicapi #813](https://github.com/sigma67/ytmusicapi/issues/813).
A API oficial é uma alternativa para perfil, playlists e curtidas quando
habilitada no projeto Google Cloud. O perfil (profile) pode retornar
youtube_api_disabled e library com section history pode retornar
music_auth_unavailable. A biblioteca e a home composta funcionam sem essa API.

## Descoberta, podcasts e biblioteca pessoal

As operações usam o mesmo protocolo JSON por linha de `music`. Envie um
`id` distinto por chamada. Os exemplos desta seção são consultas.

```jsonl
{"id":31,"op":"home","rows":6}
{"id":32,"op":"charts","country":"BR","limit":20}
{"id":33,"op":"releases","section":"albums","limit":50}
{"id":34,"op":"releases","section":"videos","limit":50}
{"id":35,"op":"releases","section":"episodes","limit":50}
{"id":36,"op":"moods"}
{"id":37,"op":"podcasts"}
{"id":38,"op":"uploads"}
{"id":39,"op":"recap"}
{"id":40,"op":"downloads"}
```

| Operação | Uso no QML |
| --- | --- |
| `home` com sessão web | Cada entrada de `filters` traz `title`, `params` e `selected`. Passe `params` como `filter` ao consultar a home de novo. Omitir o campo ou passar uma string vazia restaura o feed normal. |
| `charts` | `countries.options` contém códigos de região. Use `ZZ` para global. Mantenha a ordem de `sections[].items` e o `rank` quando houver. Alguns rankings são playlists. |
| `releases` | Use `albums`, `videos` ou `episodes` e siga o mesmo protocolo de cursor de `page`. Abra álbuns e singles com `album` e `browseId`. Use `play` e `videoId` para vídeos ou episódios. |
| `moods`, `mood` | A primeira devolve grupos com `items`. Passe o `params` do item à segunda para obter playlists. |
| `podcasts`, `podcast`, `episode` | A primeira lista programas da biblioteca web. Passe o `browseId` iniciado por MPSP à segunda para obter `episodes`. Consulte um episódio por `videoId`. A lista de novidades também oferece episódios públicos. |
| `uploads`, `playUpload` | A primeira lista arquivos da sessão web. A segunda recebe `videoId` e tenta resolver áudio com a sessão isolada. Aguarde `loaded` ou `error`. O caminho autenticado ainda precisa de teste com conteúdo. |
| `recap` | Retorna `available`, `sections` e `items`. O valor falso indica que não foram encontrados cartões acessíveis na página da sessão web. |
| `downloads` | Retorna `available:false` e `reason:"offline_unsupported"`. Nenhuma mídia é salva. Ver [política do YouTube para clientes de API](https://developers.google.com/youtube/terms/developer-policies/). |

O catálogo usa os módulos Kotlin para home, lançamentos e Recap. As consultas
adicionais e operações de conta usam o auxiliar Python temporário. As listas
do auxiliar aceitam `limit` de 1 a 50, sem cursor. A disponibilidade varia
conforme região, sessão e catálogo. Diferencie uma lista vazia de erros como
`invalid_country`, `network_error`, `web_login_required`, `web_session_unavailable`,
`content_unavailable` e `request_failed`.

## Alterações na conta

As operações abaixo exigem a sessão web. Só envie após uma ação explícita
do usuário. Após uma alteração confirmada, descarte cursores anteriores
e consulte novamente a coleção afetada. Se receber `change_unconfirmed`,
timeout ou erro de rede, confira o estado remoto antes de repetir a ação.

| Operação | Parâmetros e resultado |
| --- | --- |
| `like` | `videoId` e booleano `enabled`. Devolve `liked`. Desativar remove a curtida. `status.liked` é nulo até conhecer o estado da faixa atual. |
| `saveAlbum` | `browseId` do álbum e `enabled`. Retorna `saved`. Pode falhar com `album_unavailable`. |
| `subscribe` | `browseId` do canal UC e `enabled`. Retorna `subscribed`. |
| `playlistCreate` | `title` obrigatório e `description` opcional. Cria uma lista privada e devolve `playlistId` e `privacy`. |
| `playlistPermissions` | Envie `playlistId` e só mostre edição se `canEdit` for verdadeiro. O backend verifica novamente antes de gravar. |
| `playlistEdit` | `playlistId` e pelo menos um entre `title` e `description`, ambos não vazios. Limites de 150 e 5.000 caracteres. |
| `playlistAdd` | `playlistId` e `videoId`. Permite repetições. |
| `playlistRemove` | `playlistId`, `videoId` e o `setVideoId` da ocorrência retornada por `playlist` ou `page`. |
| `playlistDelete` | Peça confirmação no QML e repita o `playlistId` no campo `confirm` somente após aceitar. A edição, inclusão, remoção e exclusão devolvem `updated:true` e o ID da lista. |
| `feedback` | Mostre a opção de dispensar uma sugestão somente se o cartão da home incluir `feedbackId`. Envie esse identificador e remova o `videoId` devolvido da seção. Se houver `undoId`, envie-o como `feedbackId` para desfazer e atualize a home. |

Ações de feedback são locais à sessão, descartáveis e válidas por dez
minutos, com limite de 512. Se receber `feedback_expired`, atualize a home.
As alterações podem retornar `invalid_request`, `playlist_read_only` ou
`confirmation_required`. O cliente não edita playlists de terceiros.

### Histórico

`historySync` recebe `enabled` booleano e inicia desligado a cada execução.
O campo `status.historySync` reflete a escolha local. Ativado, o player tenta
um registro por reprodução após 30 segundos ou metade da duração, o que
vier primeiro. Saltos, pausas e retomadas não contam como tempo ouvido.
O evento `history` informa `videoId` e `accepted`. A aceitação do pedido
não garante que o item aparecerá no histórico. O backend não consulta
nem altera a configuração global da conta. Desligar a sincronização local
impede novos envios. Uploads pessoais ficam fora da sincronização.

## Testes

Para validar o catálogo com a sessão web, execute `python tests/discovery.py`
com psutil instalado. O teste consulta o catálogo e reproduz um episódio
com saída nula. Não envia alterações à conta. Para testar as gravações
com um serviço simulado, use o ambiente do auxiliar.

```sh
"$(./backend.py --python-path)" -m unittest test_music_web
```

Em scripts/ytmusic, execute `(cd kotlin && ./gradlew test)` para os testes
locais do backend Kotlin. A suíte inclui uma playlist simulada de 115 faixas
com repetições na fronteira entre páginas. Para testar online, use
`python tests/features.py` com psutil, sessão web e pelo menos 140 curtidas.
Esse teste usa saídas nulas e depende da disponibilidade das faixas, das
letras e do clipe de referência no YouTube Music.

Para testar o backend Python, execute o comando abaixo.

```sh
uv run --with ytmusicapi==1.12.4 --with python-mpv==1.0.8 python test_backend.py -v
```

Prefixe com `II_YTM_LIVE=1 II_YTM_ACCOUNT=1 timeout 120` para incluir
reprodução real silenciosa e consultas à conta conectada. O teste de
conta pressupõe uma biblioteca com conteúdo.


## RAM no Linux

Execute em scripts/ytmusic com Python e psutil. Os testes usam saída de áudio
nula. As medições de QML usam qml-qt6 com renderização por software offscreen,
sem abrir o Quickshell.

```sh
python benchmark.py --cycles 6
python benchmark.py --combined
python benchmark.py --qml
II_MUSIC_NATIVE=0 python benchmark.py
```

A primeira opção alterna duas faixas, pausa, avança, ajusta o volume, retoma
e verifica se algum filho continua ativo após parar. A segunda mede o backend,
o mpv e uma janela Qt Quick de 1200×800 simultaneamente. Usa apenas dados
públicos na tela temporária. A terceira mede só o QML. Use `--guest` para pular
a etapa de conta e `--legacy` para comparar com a versão Python independente.

Amostras de 18/12/2026 em MiB PSS, com leitura de smaps_rollup a cada 150 ms
e soma dos processos filhos. PSS divide as páginas compartilhadas entre os
processos. RSS pode contá-las mais de uma vez. Os picos podem ser breves demais
para o intervalo de amostragem.

| Etapa | Híbrido anterior | JVM com InnerTubeX e mpv | GraalVM nativo |
| --- | ---: | ---: | ---: |
| Pronto | 45 | 45 | 13 |
| Busca | 79 | 79 | 36 |
| Home pública | 104 | 106 | 46 |
| Home personalizada | 142 | 108 | 39–58 |
| Reprodução | 211 | 166 | 94–118 |
| Após parar | 211 | 112 | 40–64 |
| Pico observado ao carregar | 617 | 165 | 92–118 |

Os testes anteriores usaram OAuth e a home composta. As medições nativas
incluem execuções com OAuth e sessão web. A janela temporária de login
Qt WebEngine chegou a cerca de 1,26 GiB PSS e foi encerrada após conectar.
A compilação e o login ficam fora das medições de uso contínuo.

Em seis ciclos alternando duas faixas, o PSS após stop variou entre 40,2 e
41,5 MiB. Em outra execução, com login web, ficou entre 52,7 e 53,2 MiB. No último teste de três ciclos, ficou entre 64 e 64,1 MiB.
A conclusão natural e o cancelamento durante a carga também deixaram o
backend sem processos filhos.

Com 40 capas carregadas e uma faixa tocando ao mesmo tempo, a carga combinada
usou 148 e 152,2 MiB PSS (246 e 250 MiB RSS) em duas execuções. No último teste,
o QML respondeu por 47,9 MiB, o backend
nativo por 50,8 MiB e o mpv por 53,5 MiB. A interface definitiva do Quickshell
ainda precisa ser medida em uso prolongado, incluindo rolagem e cache de capas.

### Medições com fila, letras e clipes

Na carga com 40 capas e áudio, o conjunto chegou a 161,4 MiB PSS. Durante
a reprodução, o Qt Quick usou 51,1 MiB, o player nativo 57,8 MiB e o mpv
52,5 MiB. A medição usa uma janela de teste fora da tela.

O modo de vídeo é opcional. No clipe de teste, a resolução via yt-dlp e
Node.js chegou a 515,8 MiB PSS somando toda a árvore de processos. Para
reduzir esse pico, o auxiliar limita o heap antigo do Node.js a 160 MiB e
cada semiespaço a 4 MiB quando NODE_OPTIONS não foi definido. Esses valores
limitam partes do heap do V8. O consumo total pode ser maior e a resolução
pode falhar em vídeos mais exigentes. Nesse caso o áudio continua tocando.

Com esses limites, os picos medidos foram 400,0 MiB no teste isolado e
375,7 MiB no teste completo. Após a resolução, com o clipe decodificado e
saída nula, o conjunto ficou em 149,5 MiB no teste completo. O custo da
janela de vídeo e de uma futura interface QML fica fora dessa medição.

### Medições após ampliar a biblioteca e o catálogo

Com o binário nativo e a sessão web, o player usou 12,8 MiB PSS ao iniciar,
58,5 MiB na home e 116,1 MiB durante o áudio. Após cada um de três ciclos
de reprodução e parada, o PSS ficou em 63,6, 63,6 e 56,5 MiB, sem mpv
remanescente. A carga combinada com áudio e 40 capas na janela Qt Quick
chegou a 165,0 MiB PSS. Esses números excluem o custo de chamadas temporárias
ao auxiliar Python, a resolução de clipes e o uso prolongado do shell.
