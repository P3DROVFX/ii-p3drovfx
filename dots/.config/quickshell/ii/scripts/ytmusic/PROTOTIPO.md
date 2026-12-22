# Player de música do ii — roteiro de prototipagem

Proposta para uma janela QML redimensionável no Hyprland. São 20 vistas de conteúdo. Várias usam o mesmo desenho com dados e ações diferentes. Os números servem para nomear os quadros do protótipo. O [contrato do backend](README.md) e a [lista de validações pendentes](PENDENCIAS.md) complementam este roteiro.

**Como ler o checklist** — Cada linha descreve o mínimo que proponho desenhar. Quando uma ação depende da sessão, de um identificador ou de uma permissão, desenhe também a variante sem a ação. O símbolo † indica implementação com validação real pendente. Os itens da seção “Futuro” ficam fora da primeira versão.

## Estrutura da janela

- [ ] **Barra lateral** com Início, Explorar, Biblioteca, Curtidas e Histórico. Abaixo, atalho para criar playlist e lista de playlists. Em modo visitante, substituir os atalhos pessoais por Entrar.
- [ ] **Topo** com voltar, avançar, busca global e avatar ou Entrar. Ao voltar, restaurar filtro, posição de rolagem e foco.
- [ ] **Centro** com a página ativa. Abrir um álbum, playlist, artista ou programa pelo título ou capa. O botão ▶ inicia a reprodução sem sair da página.
- [ ] **Rodapé** com o player persistente. A música continua ao navegar. Recolher a vista expandida preserva a posição e a fila.
- [ ] **Painel direito sob demanda** para Fila, Letra e Relacionadas. Em janela estreita, usar uma sobreposição que possa ser fechada.
- [ ] **Duas larguras de teste** sugeridas, 1280 × 800 e 720 × 800. Na menor, recolher a lateral, ocultar colunas secundárias e mover ações pouco usadas para ⋯. Manter reprodução e busca acessíveis.
- [ ] **Integração com o ii** usando cores, tipografia, ícones e estados de foco do shell. Diferenciar seleção, faixa tocando e foco do teclado sem depender só de cor.

## 01–06 · Início e descoberta

| Quadro | Elementos obrigatórios | Variações a desenhar |
| --- | --- | --- |
| 01 · Início | Filtros horizontais, opção Tudo, título de cada seção, carrosséis com setas, capas, título, artista e ▶. Acesso ao Recap quando disponível. | Visitante com catálogo público, conta conectada e filtro ativo com ação de limpar. Os nomes dos filtros vêm da conta. Exemplos ilustrativos incluem Treino, Relaxar e Foco. Não fixar nomes nem quantidade. |
| 02 · Busca | Campo com limpar, sugestões enquanto digita, Enter para buscar, termo pesquisado e resultados. Filtros **Músicas, Vídeos, Álbuns, Artistas e Playlists**. | Campo vazio, digitando, carregando, sem resultados e resultados de cada tipo. Músicas é o filtro inicial. Manter o termo ao trocar de aba. |
| 03 · Explorar | Atalhos para Rankings, Lançamentos, Momentos e gêneros e Episódios. Seções recomendadas com ações para abrir ou tocar. | Mostrar Ver mais apenas quando existir destino. Episódios abre 05 na aba correspondente. |
| 04 · Rankings | Seletor de país com Brasil e Global, seções do serviço, posição, capa, nome, artista e tendência quando disponível. | Ranking de artistas e coleção de playlists de rankings. Manter a ordem recebida. Abrir o artista ou a playlist. Não inventar uma posição para um cartão sem classificação. |
| 05 · Lançamentos | Abas **Álbuns e singles, Vídeos, Episódios**. Grade ou lista com capa, título, autoria e ação de abrir ou tocar. | Próxima página, erro ao carregar mais, tentar novamente e fim da lista. Álbuns e singles usam a mesma consulta. |
| 06 · Momentos e gêneros | Grupos e categorias clicáveis. Ao selecionar, mostrar nome da categoria, playlists correspondentes e voltar. | Visão geral e categoria aberta. Usar os nomes do serviço. Não exigir que todas as regiões tenham os mesmos grupos. |

## 07–10 · Biblioteca

| Quadro | Elementos obrigatórios | Variações a desenhar |
| --- | --- | --- |
| 07 · Biblioteca | Abas **Músicas, Playlists, Álbuns, Artistas, Podcasts e Uploads**. Atalhos para Curtidas e Histórico. Em Artistas, alternar **Inscritos** e **Artistas das músicas salvas**. Em Playlists, botão Nova playlist. | Lista para faixas, grade para coleções e artistas, biblioteca vazia com acesso a Explorar, aba vazia e convite para entrar. As duas listas de artistas são independentes. |
| 08 · Músicas curtidas | Cabeçalho, Reproduzir, lista com coração ativo, dados da música e menu. Remover curtida † e refletir a mudança no player. | Vazia, carregando mais e erro ao remover. Não exibir o tamanho da primeira página como total de músicas. |
| 09 · Histórico | Lista na ordem recebida, indicação de faixa atual, reproduzir novamente, menu e acesso ao controle de sincronização do app †. | Vazio, sincronização local ligada ou desligada. Manter registros repetidos. Datas e agrupamento por dia dependem de metadados ainda ausentes. |
| 10 · Uploads | Lista de arquivos pessoais com título, artista e reprodução autenticada †. | Nenhum arquivo, sessão expirada e arquivo que não pôde ser reproduzido. A primeira versão consulta arquivos já enviados. |

**Listas longas** — Músicas, curtidas, histórico, playlists, álbuns, artistas, faixas de uma playlist e lançamentos aceitam paginação. Usar carregamento no fim da lista, preservar repetições e oferecer Recarregar se o cursor expirar. Em buscas e nas listas sem cursor, não prometer rolagem infinita. Na implementação QML, reutilizar as linhas visíveis e carregar capas no tamanho exibido.

## 11–17 · Detalhes, rádio e conteúdo pessoal

| Quadro | Elementos obrigatórios | Variações a desenhar |
| --- | --- | --- |
| 11 · Playlist | Capa ou composição de capas, título, Reproduzir, adicionar à fila, lista numerada e ⋯ por faixa. Mostrar autoria, descrição e quantidade apenas quando conhecidas. | **Própria** com adicionar músicas, editar título e descrição, remover uma ocorrência e excluir playlist. **Somente leitura** sem edição. **Própria vazia** com Adicionar músicas. Aguardar permissão antes de mostrar edição. |
| 12 · Álbum ou single | Capa, título, artista navegável quando identificado, ano se disponível, Reproduzir, adicionar à fila e Salvar ou Remover da biblioteca †. Faixas numeradas com duração. | Salvo, não salvo, estado desconhecido e single de uma faixa. Reutilizar o layout de playlist sem controles de edição. |
| 13 · Artista | Nome, imagem quando disponível, Inscrever-se ou Cancelar inscrição †, músicas, álbuns, singles, vídeos e artistas relacionados. | Ocultar seções vazias. Mostrar rádio do artista somente com identificador de rádio. Exibir a inscrição como desconhecida enquanto faltarem dados. |
| 14 · Rádio | Música ou artista de origem, sugestões, Iniciar rádio, adicionar à fila e menu de faixa. | Pode ser uma variante da lista de reprodução. Distinguir iniciar uma nova fila de acrescentar sugestões à fila atual. |
| 15 · Podcast | Capa, nome do programa, lista de episódios, título, data e duração quando disponíveis. Abrir detalhes ou reproduzir. | Programa acessado pela biblioteca ou por um episódio público, lista vazia e episódio indisponível. |
| 16 · Episódio | Capa, título, link para o programa, data, duração, Reproduzir ou Pausar e adicionar à fila. | Pode abrir em painel. Usar o mesmo player de áudio. Não exigir letra, álbum ou alternância para clipe. |
| 17 · Recap † | Entrada pela conta e destaque opcional no Início. Mostrar as seções e coleções disponíveis, com acesso aos respectivos itens. | Disponível, indisponível e falha de consulta. Ocultar o destaque quando não houver edição. Evitar inventar minutos ou artistas mais ouvidos. O backend atual fornece cartões, sem retrospectiva animada. |

## 18 · Tocando agora

O mesmo estado de reprodução alimenta a barra inferior e a vista expandida.

- [ ] **Barra compacta** com capa, título, artista, curtir †, anterior, reproduzir ou pausar, próxima, barra de progresso arrastável, tempo atual e total, volume, silenciar, fila, ⋯ e expandir. Mostrar Parar no menu. Sem faixa, recolher ou desativar a barra.
- [ ] **Expandido** com arte grande, metadados navegáveis, controles da barra, recolher e seletor Música / Vídeo. Mostrar carregamento do clipe e retorno ao áudio se falhar. Hoje o vídeo abre pelo mpv em janela própria. Reservar a área de vídeo embutido como evolução.
- [ ] **Fila** com música atual destacada, próximas, tocar a partir de um item, mover por arraste ou teclado, remover ocorrência e alternar Reprodução automática. Ao remover a atual, destacar a seguinte ou parar se não houver próxima. Desenhar o fim da fila com reprodução automática desligada.
- [ ] **Letra** com verso atual destacado e rolagem sincronizada. Prever letra simples, trecho instrumental sem verso ativo, carregamento e letra indisponível. Se permitir exploração manual, oferecer Voltar ao verso atual. Clicar num verso com tempo pode reposicionar a faixa.
- [ ] **Relacionadas** com sugestões da faixa atual, tocar, tocar a seguir, adicionar ao fim e adicionar à playlist. Atualizar ao trocar a faixa.
- [ ] **Falhas** com Tentar novamente e Pular. Falha no vídeo ou na letra não deve interromper o áudio.

## 19–20 · Conta e preferências

| Quadro | Elementos obrigatórios | Variações a desenhar |
| --- | --- | --- |
| 19 · Conta e acesso | Visitante com Entrar e Continuar como visitante. Janela de login existente com Conectar e Cancelar. Conectado com foto, nome, identificador, Recap, preferências e Sair. | Aguardando login, sucesso, cancelamento, sessão expirada com Reconectar e erro de rede. Se houver OAuth alternativo, diferenciar desconectar a sessão web de sair de todas as sessões locais. |
| 20 · Preferências | Reprodução automática, sincronização do histórico deste app † e gerenciamento da sessão. Refletir os mesmos controles da fila e do histórico. | Ambas as opções começam desligadas. Explicar que atuam nesta execução. A opção de histórico não altera a configuração global do Google. Pode ser uma seção de Conta. |

## Menus e diálogos compartilhados

| Componente | Conteúdo mínimo |
| --- | --- |
| Linha de faixa | Capa ou número, título, artista, álbum, duração, indicador de reprodução, curtir † e ⋯. Ocultar dados ausentes. Manter o menu acessível por teclado e clique direito. |
| Menu de música | Reproduzir, Tocar a seguir, Adicionar à fila, Iniciar rádio, Adicionar à playlist, Curtir ou Remover curtida †, Ir para o artista e Ir para o álbum. Em playlist própria, Remover desta playlist. Na fila, Remover da fila. |
| Menu de recomendação | Não recomendar † apenas quando o serviço oferecer a ação. Após sucesso, retirar o cartão da seção e exibir Desfazer apenas quando houver essa opção. |
| Adicionar à playlist | Música escolhida, lista de destinos editáveis, filtro local por nome e Nova playlist. Se a faixa já existir e isso for conhecido, oferecer Adicionar outra vez. Não remover outras ocorrências. |
| Adicionar músicas | Na playlist própria, buscar uma música, selecionar e adicionar à lista de destino. Reutilizar Busca. |
| Criar ou editar playlist | Título obrigatório de até 150 caracteres, descrição opcional de até 5.000, contador, Cancelar e Salvar. Criação privada. Não oferecer alteração de privacidade ou capa nesta versão. |
| Excluir playlist | Título da playlist, aviso de exclusão, Cancelar como ação segura e Excluir como ação destrutiva. Diferenciar de remover uma música. |
| Aviso breve | Sucesso, erro e desfazer quando suportado. Se uma gravação ficar sem confirmação, oferecer Atualizar antes de repetir. |
| Confirmar saída | Indicar qual sessão será encerrada, Cancelar e Sair. Limpar os dados pessoais visíveis após sair. |

## Estados transversais e limites

- [ ] Para cada consulta, desenhar carregamento, sucesso, vazio, erro com nova tentativa, sessão expirada e conteúdo parcialmente disponível quando aplicável.
- [ ] Para cada gravação, prever ação em andamento, sucesso e falha. Evitar duplo envio. Um estado desconhecido de curtida, inscrição ou permissão deve permanecer distinto de um estado negativo.
- [ ] Para teclado, prever foco visível, Tab, Enter para ativar, Esc para fechar o painel ou diálogo, Ctrl+F para busca e Espaço para pausar fora de campos de texto. Incluir rótulo acessível e dica nos botões de ícone.
- [ ] Para faixas sem capa, títulos longos e múltiplos artistas, desenhar imagem substituta, truncamento com acesso ao texto completo e links apenas quando houver destino.
- [ ] Ao tocar uma lista, começar pelo item escolhido. Manter título e capa dos itens na interface, pois a fila retorna IDs e índices. Não presumir que a coleção inteira foi carregada.
- [ ] **Downloads** ficam ocultos na versão atual. Se quiser explorar o fluxo futuro, desenhar uma variante separada com baixar faixa ou coleção, progresso, cancelar, remover e biblioteca offline. A API indica indisponibilidade e não salva mídia.
- [ ] **Futuro** — Aleatório, repetir uma ou todas, equalizador, letras traduzidas, timer, velocidade de podcast, retomar episódio entre sessões, ordenação global da biblioteca, busca de podcasts e transmissão para outros aparelhos precisam de implementação adicional.

## Fluxos para testar no protótipo

1. Visitante → Início → Busca → Álbum → tocar a terceira faixa → expandir → Letra → voltar à busca com a música tocando.
2. Conta conectada → Início → selecionar filtro → limpar → dispensar sugestão → desfazer.
3. Biblioteca → Playlists → criar privada → adicionar a mesma música duas vezes → remover a segunda → editar → confirmar exclusão.
4. Curtidas → tocar → abrir Fila → mover faixa → remover a atual → ativar reprodução automática → terminar a fila.
5. Explorar → Rankings → trocar país → playlist de ranking → artista → álbum → Salvar.
6. Explorar → Lançamentos → Episódios → programa → episódio → reproduzir.
7. Conta → Recap disponível ou indisponível → sessão expirada → reconectar.
8. Tocando agora → solicitar vídeo indisponível → continuar em áudio → reduzir a largura da janela → controlar reprodução pelo teclado.
