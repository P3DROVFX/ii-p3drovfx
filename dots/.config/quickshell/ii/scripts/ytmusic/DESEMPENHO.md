# Desempenho do backend do ii Música

## Integração com QML

O protocolo JSONL continua aceitando uma resposta final por pedido. O cliente
deve associar respostas pelo `id`, pois agora podem chegar fora de ordem.
Há até três leituras simultâneas. Home, perfil, coleções e demais consultas
têm filas separadas. As alterações da conta aguardam as leituras anteriores
e bloqueiam novas leituras até terminar. O player tem uma fila independente.

A Home autenticada combina a validação de perfil, as recomendações e Explorar
em paralelo. A validação é compartilhada por até 60 segundos para a mesma
sessão. Para exibir conteúdo enquanto as continuações ainda estão em trânsito,
o cliente pode solicitar a prévia.

```json
{"id":101,"op":"home","progressive":true,"scope":"principal"}
```

Quando há uma primeira página da rede, o backend pode emitir
`{"event":"homePreview","id":101,"result":{...}}` antes da resposta final.
Use a prévia somente para o pedido ativo. Preserve o callback até a resposta
final e substitua as seções pelo resultado completo, sem concatenar.
Um acerto no cache pode responder diretamente. O QML atual continua recebendo
o resultado completo. A exibição da prévia exige adesão do frontend.

Para abandonar uma consulta, envie um novo pedido com o mesmo `scope` ou
cancele pelo ID original.

```json
{"id":102,"op":"cancel","target":101}
```

O cancelamento retorna um booleano e a consulta cancelada responde
`error=cancelled`. Pedidos numéricos da Home e buscas numéricas com o mesmo
filtro já substituem os anteriores por padrão. Escopos explícitos permitem
separar consumidores. As gravações e os controles do player ficam fora
do cancelamento. A saída de um auxiliar Python pode levar alguns segundos.

## Dados em disco e em memória

O cache privado de cartões fica em `$XDG_CACHE_HOME/ii-music/pages-v1`
(padrão `~/.cache/ii-music/pages-v1`). Use `II_MUSIC_CACHE_DIR` para isolar
testes. Há até 32 arquivos de 512.000 bytes e quatro respostas recentes em
memória. Os arquivos contêm metadados de navegação em texto simples, com
nome derivado da sessão e dos parâmetros. O diretório é criado com permissão
0700 e os arquivos temporários privados são publicados por troca atômica.

| Conteúdo | Validade |
|---|---:|
| Home da sessão web | 8 min |
| Explorar | 30 min |
| Álbum e artista públicos | 24 h |
| Biblioteca web, playlist web, página web e lançamentos sem continuação | 5 min |

`"refresh":true` força a consulta remota. Alterações confirmadas da conta e
logout invalidam as páginas. Histórico, pesquisas, páginas com cursor ativo
e resultados parciais ficam fora do cache persistente. Ações de feedback
só valem no processo que as criou. Ao restaurar uma Home do disco, os cartões
ficam sem `feedbackId` até uma nova consulta à rede.

O primeiro cartão de música da Home pode preparar o extrator antes do clique.
O player antecipa uma faixa da fila explícita por vez. Isso faz consultas de
rede, sem iniciar o mpv, baixar a faixa inteira ou registrar a execução no
histórico. Use `II_MUSIC_PRELOAD=0` para desligar a antecipação.
Até quatro streams públicos ficam apenas em memória por no máximo dez minutos,
com margem de um minuto para a validade informada. Sem validade, o limite é
dois minutos. Uploads usam resolução isolada. A preparação falha sem interromper
a faixa atual. O player tenta novamente sob demanda.

## Reprodução dos testes

Na pasta `scripts/ytmusic`, com sessão web válida, mpv e Python com psutil,
execute os comandos abaixo. Cada rodada inicia um backend nativo novo com heap
limitado a 64 MiB. As saídas de áudio e vídeo são nulas. O histórico do player
fica desligado. Os testes usam um diretório de cache temporário.

```sh
(cd kotlin && ./gradlew test)
python3 tests/performance.py
python3 perf.py --runs 3 --cold
python3 perf.py --runs 3
```

O primeiro argumento opcional de `perf.py` aceita o caminho de outro binário
nativo. Com `--cold` cada rodada tem cache próprio. Sem essa opção a primeira
rodada preenche o cache que as próximas reutilizam. As medições vão do envio
do pedido até a resposta ou o evento `loaded` do mpv. O teste verifica em
seguida o ID da faixa e o avanço da posição. O PSS soma o processo nativo e
seus filhos usando `/proc/*/smaps_rollup` a cada 80 ms. Picos mais curtos
podem escapar. Não inclui o Quickshell, imagens, tempo de renderização ou
latência do dispositivo de áudio.

## Medições de 19/12/2026

Executáveis GraalVM nativos antes e depois, mesma máquina e sessão web.
Medianas de três rodadas completas por versão, iniciando sem cache de páginas.
Após a primeira Home, cada rodada consulta playlists, Explorar, Home novamente
e a pesquisa “Daft Punk One More Time”. A fila usa os dois primeiros resultados.
A primeira faixa é medida depois da navegação, com tempo para preparação.
Cada faixa toca por cerca de dois segundos antes do próximo comando.

| Operação em ms | Antes | Depois | Faixa observada depois |
|---|---:|---:|---:|
| Perfil e Home completos | 2.560 | 1.693 | 1.668–2.155 |
| Playlists | 601 | 587 | 574–587 |
| Explorar | 424 | 391 | 378–397 |
| Repetir Home | 1.650 | 14 | 13–17 |
| Pesquisa | 437 | 427 | 426–428 |
| Primeira faixa | 1.738 | 259 | 247–263 |
| Avançar | 369 | 51 | 45–223 |
| Voltar | 392 | 40 | 33–45 |

| PSS em MiB | Antes | Depois |
|---|---:|---:|
| Após identificar a sessão | 18,9 | 19,3 |
| Após navegar | 69,8 | 66,2 |
| Primeira faixa | 127,0 | 119,9 |
| Próxima faixa | 126,9 | 120,9 |
| Faixa anterior | 127,0 | 122,4 |
| Após parar | 73,9 | 66,5 |
| Mediana dos picos | 127,0 | 122,4 |
| Maior pico amostrado | 133,5 | 124,1 |

A amostra é pequena. A rede e o coletor de memória variam entre rodadas.
As mudanças pequenas em pesquisa, playlists e RAM não provam um ganho
sustentado. Uma segunda série do binário antigo com verificação explícita da
posição, parcialmente simultânea à compilação, teve medianas de 3.196 ms
na Home, 1.616 ms na primeira faixa e 124,6 MiB no pico. A tabela usa a
série anterior à compilação. A verificação de posição ficou habilitada em
todas as rodadas do binário final.

Em um teste separado com três pedidos simultâneos, a busca chegou em 759 ms,
as playlists em 980 ms, a prévia da Home em 1.057 ms e o resultado completo
em 1.738 ms. O teste verificou cancelamento direto e por escopo, avanço
automático ao fim da música, retorno à faixa anterior, manutenção do PID do
mpv e encerramento dos processos filhos em `stop`.

### Reabrir com dados em disco

Em outra série, o primeiro processo preencheu o diretório temporário.
Os dois seguintes foram iniciados com esse mesmo diretório.

| Operação | Reabertura 1 | Reabertura 2 |
|---|---:|---:|
| Perfil e Home completos | 347 ms | 345 ms |
| Playlists | 17 ms | 11 ms |
| Explorar | 3 ms | 1 ms |
| Primeira faixa | 1.188 ms | 1.463 ms |
| Avançar | 41 ms | 44 ms |
| PSS após navegação | 44,8 MiB | 46,6 MiB |
| PSS na primeira faixa | 105,3 MiB | 104,1 MiB |

A resolução de áudio só tem cache em memória. Com o catálogo em disco,
o teste chega ao comando de reprodução mais cedo e a preparação pode ainda
estar em curso. Os 259 ms da primeira série não representam um clique
imediato ao abrir. Também passaram cinco ciclos rápidos de criar fila,
avançar, voltar e parar, sem filhos restantes.

## Abertura com a última Home

`{"op":"home","whole":true,"stale":true}` devolve na hora a última resposta salva
da mesma conta, de qualquer idade, ou `not_cached`. Vale também para as seções
da biblioteca (`page`). O app abre com ela e troca pela atual quando chega, se o
usuário ainda estiver no topo. Alterações na conta vencem o cache sem apagar
essa cópia. Sair da conta apaga tudo.
