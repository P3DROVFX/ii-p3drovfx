# Funcionalidades pendentes do player de YouTube Music

Revisão de 18/12/2026. Este documento acompanha o backend e os dados que a
interface QML precisará consumir. O [README](README.md) descreve as operações
disponíveis, a autenticação e os testes de memória.

As caixas marcadas indicam entregas validadas no backend. A ordem
das seções sugere uma sequência de implementação. A disponibilidade de algumas
funções depende da conta, da região e do suporte do serviço.

## 1. Reprodução e navegação

- [x] **Fila de reprodução.** Seleção por índice, avanço, retorno, inserção,
  reordenação e remoção. A fila preserva ocorrências repetidas. A remoção
  da faixa atual inicia a seguinte ou para se a faixa removida era a última.
- [x] **Reprodução automática e músicas relacionadas.** A rádio da faixa
  fornece sugestões. O avanço para uma nova recomendação é opcional e
  vem desligado. O teste online cobriu o fim da fila nos dois modos.
- [x] **Letras sincronizadas.** Versos em milissegundos com índice atualizado
  após pausa e salto. A API distingue letra simples e letra indisponível.
- [x] **Alternância entre áudio e videoclipe.** O mpv mantém o áudio e adiciona
  o vídeo associado quando disponível. O teste silencioso verificou a
  decodificação e a continuidade do áudio sem clipe. A janela integrada
  ao QML e a compensação de cortes entre versões ainda ficam de fora.
- [x] **Paginação contínua.** O teste online percorreu quatro lotes de 35
  curtidas. Uma playlist simulada de 115 itens verificou a preservação de
  repetições e o encerramento do cursor na última página.

## 2. Biblioteca e ações na conta

Ações implementadas no backend e testadas com dados simulados ficam em
aberto até a validação real. Usar apenas conteúdo de teste autorizado.

- [ ] **Curtidas.** `like` atualiza o estado da faixa em reprodução e invalida
  a paginação. Falta conferir a lista de curtidas após gravar no servidor.
- [ ] **Álbuns.** `saveAlbum` resolve o álbum para a playlist de áudio. Falta
  conferir inclusão e remoção reais.
- [ ] **Artistas.** `subscribe` aceita inscrição e cancelamento. Falta conferir
  as alterações em `artists`, que continua separado de `trackArtists`.
- [x] **Gestão de playlists.** Criação privada, consulta de permissão, edição
  de título e exclusão validadas com uma playlist temporária. A interface
  deverá pedir confirmação antes de enviar o ID de exclusão.
- [x] **Faixas de playlists.** O teste adicionou duas ocorrências iguais,
  removeu a segunda por `setVideoId` e confirmou a primeira após recarregar.
- [ ] **Histórico.** Sincronização opcional implementada, desligada por padrão.
  A contagem local ignora pausas e saltos. Falta validar a gravação e a
  pausa global da conta. O cliente não consulta a configuração global.
- [ ] **Feedback.** A home forneceu ações para dispensar sugestões. Faltam
  validar o envio, o desaparecimento da recomendação e o desfazer no servidor.

## 3. Descoberta e páginas do catálogo

- [x] **Filtros da home.** Testadas seleção e limpeza com a sessão web.
- [x] **Rankings por país.** A consulta retornou 69 opções. Testados Brasil
  e global, mantendo a ordem do serviço.
- [x] **Lançamentos completos.** Paginação de álbuns, vídeos e episódios
  até o fim dos resultados.
- [x] **Momentos e gêneros.** Categorias e playlists da categoria selecionada.
- [x] **Podcasts e episódios.** Programa, detalhes, lista e reprodução silenciosa.
- [ ] **Uploads pessoais.** A lista retornou vazia. `playUpload` usa uma sessão
  isolada e ainda precisa ser validado com um arquivo pessoal disponível.
- [ ] **Recap anual.** A consulta não trouxe itens acessíveis. Falta validar
  uma edição disponível. A resposta não inclui apresentações interativas.
- [ ] **Downloads offline.** Nenhum mecanismo autorizado identificado para
  este cliente. `downloads` sinaliza indisponibilidade. Reavaliar caso a
  plataforma ofereça suporte.

## Verificação antes de marcar um item

- Documentar no README a operação, os parâmetros, a resposta e os erros
  que o QML precisa tratar.
- Testar os casos aplicáveis de lista vazia, sessão expirada, conteúdo
  indisponível e falha de rede.
- Para mudanças no player ou em listas longas, repetir as medições de
  [RAM no Linux](README.md#ram-no-linux). Conferir se o consumo estabiliza
  após vários ciclos e se o mpv encerra ao parar.
