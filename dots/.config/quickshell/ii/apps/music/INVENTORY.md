# ii Música — base QML

A entrada [music.qml](../music.qml) abre um app independente. Execute a partir da pasta do ii.

```sh
qs -p "$PWD/apps/music.qml"
```

## Fase 0

- [x] Janela com tamanho mínimo de 400 × 560 (layout de celular abaixo de 900 px), título traduzido e uma vista temporária de carregamento. O número de seções vem da resposta real. A janela não inicia áudio.
- [x] [MusicStyle](MusicStyle.qml) concentra cores da sessão, raios, medidas, fontes e animações. O runtime standalone não fornece os espaçamentos no objeto de tamanhos, então usamos os valores do ClockStyle.
- [x] [MusicStore](MusicStore.qml) mantém em memória a sessão, o estado da consulta, o resultado da Home e as capacidades. Uma resposta antiga não substitui a mais recente.
- [x] O arquivo `music.json` é criado na primeira abertura em `Directories.appsState`. Somente versão, estilo do Início, estado da barra lateral, volume e mudo são persistidos. A gravação ocorre após 500 ms sem mudanças ou ao fechar a janela.
- [x] [MusicBackend](MusicBackend.qml) mantém um processo do [backend](../../scripts/ytmusic/README.md), correlaciona as linhas JSON por ID e separa eventos. `session(cb)` consulta a conta local. `home(filterId, cb)` consulta as seções. A resposta do feed indica se houve personalização.
- [x] [qmldir](qmldir) registra somente os tipos disponíveis.

## Correções transversais

- [x] **Fontes variáveis.** `StyledText` fixa `variableAxes.wght = 450` e anula todo `font.weight`. O [MusicText](controls/MusicText.qml) mapeia o peso para uma das 7 entradas constantes de `MusicStyle.axesTable` (uma face por entrada). Os títulos display usam `axes: MusicStyle.axesHero`. Não crie `variableAxes` inline.
- [x] **Capas no tamanho exibido.** `MusicStyle.thumb(url, px)` pede ao CDN o tamanho da capa (o serviço manda 54–120 px).
- [x] **RAM.** As tooltips e o ▶ dos cards só são criados no hover. As prateleiras usam `cacheBuffer: 0` e as páginas do Início `height / 2`. Na medição no kwin headless, com o Início aberto e as capas reais: A 163 MB PSS, B 188 MB. O piso vazio é 131 MB.

## Fase 4 · listas e estados

- [x] [MusicTrackRow](lists/MusicTrackRow.qml) (padrão fila, raios de grupo, número/▶/`graphic_eq`, capa em cookie tocando, álbum ≥ 1000 px), usado no catálogo e no Início B.
- [x] [MusicEmptyState](states/MusicEmptyState.qml), [MusicHomeState](states/MusicHomeState.qml), [MusicSkeleton](states/MusicSkeleton.qml) (estático, após 150 ms) e [MusicStatusRow](states/MusicStatusRow.qml).
- [x] [MusicMenu](overlays/MusicMenu.qml): `Item` na cena, sem `Popup`, para que entre nas capturas. Grupos por contexto (faixa, coleção, fila). Abre por clique direito, ⋯ ou Menu.
- [x] [MusicToasts](overlays/MusicToasts.qml): fila, 4/8 s, pausa com hover, `info`/`error`.
- [ ] `MusicTrackHeader`, `MusicListFooter` (paginação ainda pelo botão do catálogo), `MusicQueryView` genérico.

## Fase 5 · Início A ([HomeRailPage](pages/HomeRailPage.qml))

As seções não trazem tipo; `MusicStore.sectionKind` classifica pelos itens. A 1ª seção só de faixas vira **Seleção rápida** (grade 3×4, 1 coluna estreita). Episódios viram `MusicEpisodeCard`. As demais seções viram `MusicShelf`/`MusicCard`. Os **momentos** são os filtros da Home (nomes do serviço) e aparecem como `MusicMoodTile` depois da 4ª seção. O Recap fica atrás de `caps.recap`.
- [ ] Explorar, Rankings, Lançamentos, Momentos (páginas próprias).

## Fase 12 · Início B ([HomeDockPage](pages/HomeDockPage.qml), [MusicDock](chrome/MusicDock.qml))

`MusicStore.dockBlocks` distribui as seções: Ouvir novamente (1ª seção personalizada), hero (1ª de playlists, chips trocam o destaque), lançamentos (última de álbuns: card tc + card sc), seleção rápida (card + 6 linhas), rankings (2ª de faixas, top 5) e episódios. O que sobra vira prateleira. Cabeçalho B no `MusicTopBar` (`dockHeader`). Sem rail. O dock substitui o player.

## Referências para as próximas fases

| Quadro | Destino | Fase |
| --- | --- | --- |
| Componentes | Controles e testes de centralização de botões | 1 |
| Main e InicioEstreito | Janela, navegação e barra lateral | 2 |
| Main, rodapé | Player persistente | 3 |
| Main, conteúdo | Home Clássica, `homeStyle = "rail"` por padrão | 5 |
| TocandoAgoraEditorial | Tocando agora, independente de `homeStyle` | 10 |
| Preferencias | Seletor de estilo | 11 |
| HomeExpressiva | Home Expressiva, `homeStyle = "dock"` | 12 |

Os dois desenhos do Início vão consumir o mesmo `MusicStore.homeData`. A seleção do layout não deve reiniciar o backend nem determinar a aparência de Tocando agora.

## Capturas para comparar com o protótipo

`tests/shot.qml` abre o app real e grava a janela. Rode num kwin headless, que não abre nada na tela e renderiza shaders (no backend software, `ClippingRectangle` e `OpacityMask` somem):

```sh
kwin_wayland --virtual --socket qsmusic --width 1400 --height 2300 --no-lockscreen &
MUSIC_KWIN=qsmusic MUSIC_FAKE=fixture MUSIC_FIXTURE=home.json MUSIC_W=1280 MUSIC_H=2100 \
  MUSIC_STYLE=dock MUSIC_PLAYING=1 python apps/music/tests/run_test.py shot.qml /tmp/home.png
```

`home.json` é o `result` de `{"op":"home"}`. Ele contém dados da conta e não entra no repositório. `MUSIC_MENU=1` e `MUSIC_TOAST=1` abrem o menu e um toast.

## Verificação

```sh
python apps/music/tests/test_base.py
python apps/music/tests/test_base.py --live
```

O teste usa uma pasta de estado temporária e renderização fora da tela. Confere a geometria em 720 e 1280 px, o carregamento das fontes, a persistência e os estados simulados de `MUSIC_FAKE` (`loading`, `empty`, `error`, `expired` e `partial`). A opção `--live` também lê a sessão existente e consulta a Home sem imprimir o conteúdo. O teste não faz capturas de tela, chamadas IPC ou alterações na biblioteca.

## Fases 5–11 e 13 (páginas internas)

- **Roteamento:** `MusicShell.pageLoader` recria uma página por rota (`pageFiles`), síncrono; só a página atual vive. `MusicPage` (ListView base) guarda rolagem + `viewExtras` no `MusicNav` e pagina via `pager` (a próxima página carrega a menos de uma tela do fim). `MusicCatalog` ficou só como fallback de rota desconhecida.
- **Consultas:** `MusicQuery` (status, cursor, cache LRU de primeira página em `MusicStore`, 16 entradas, 5 min). `MusicBackend.call(params, cb)` é a chamada genérica; escritas (`like`, `saveAlbum`, `subscribe`, `playlist*`, `feedback`, `historySync`, `logout`) só por ação do usuário e atrás de `MusicStore.caps` (†).
- **Páginas:** Explore, Charts, NewReleases, Moods, MoodCategory, Search (+ `MusicSuggestions` sob o campo do cabeçalho, buscas recentes em `music.json`), Library, Liked, History, Uploads, Playlist/Album (um componente), Artist, Radio, Podcast, Episode, Recap, SignIn, Account, Preferences (seletor A/B grava `homeStyle`).
- **Sobreposições:** `MusicSheetHost` (pilha; ≥1100 empurra o conteúdo, abaixo sobrepõe com scrim) com PlaylistEdit / AddToPlaylist / AddSongs; `MusicDialog` (excluir playlist, sair); `MusicMenu` aceita `openActions(groups)`; `MusicNowPlaying` (Fila com arraste, Letra sincronizada, Relacionadas) num Loader criado na primeira abertura (`Ctrl+P`, expandir).
- **Dados do serviço que não existem ainda:** descrição/autor/privacidade de playlist, ano do álbum, foto/inscritos/radioId do artista, descrição de episódio, posição de músicas em Rankings (só artistas e playlists vêm) — a UI esconde cada parte quando ausente.
- **Capturas:** `MUSIC_FIXTURE_DIR` (respostas JSON por op, fora do repo), `MUSIC_PAGE` + `MUSIC_ARGS`, `MUSIC_SHEET`, `MUSIC_DIALOG`, `MUSIC_NP` (+ `MUSIC_NP_SHEET=1` abre a folha/painel sobreposto em janelas estreitas, `MUSIC_LIKED=yes|no` fixa a curtida), `MUSIC_TOUR`; `MUSIC_CAPS_ALL=1` liga os controles † só para revisão visual.
- **RAM (PSS, kwin headless):** Início trilho 163–167 MB; após 12 páginas 189 MB (meta < 190).

## Início infinito (três estilos)

- **Motor:** [MusicHomeFeed](MusicHomeFeed.qml) (`MusicStore.homeFeed`) cresce `blocks` a cada chamada de `more()`: continuação da Home, relacionadas de uma música ouvida/curtida, paradas locais, artistas do usuário e gêneros. Quando as sementes do usuário acabam, músicas e artistas encontrados viram sementes. Nada se repete (exceto paradas, que mantêm a ordem). Limite: `feedMaxBlocks`.
- **Backend:** op `feed` ([Feed.kt](../../scripts/ytmusic/kotlin/src/main/kotlin/Feed.kt)), `source`: `home` (com `cursor`), `song`, `artist`, `genre`, `genres`, `charts`, `explore`. `home` com `whole:true` devolve todas as seções já lidas e `feedCursor`.
- **Lista:** [MusicHomeList](pages/MusicHomeList.qml) é a base das três páginas (`base` + feed). O modelo só conta posições: crescer não recria blocos na tela. A rolagem é guardada como bloco + deslocamento.
- **Cards:** [HomeFeedBlock](blocks/HomeFeedBlock.qml) escolhe o desenho por estilo e alterna os tratamentos das prateleiras.
- **Teste:** `tests/test_home_feed.py` (dados fictícios). `tests/home_feed.qml` com `MUSIC_FAKE=live`, `MUSIC_SCREENS` e `MUSIC_SHOT` fotografa cada tela.

## Escuta, seleção, servidores e modos (etapas 1 a 5)

- **Escuta local:** [MusicStats](MusicStats.qml) + [MusicStatsLogic](MusicStatsLogic.js) contam uma reprodução após metade da faixa, por mês e por fonte, só neste computador (o modo privado não conta). Alimentam rankings, retomada de episódios e a rota `stats` ([StatsPage](pages/StatsPage.qml): mais tocadas, descobertas, esquecidas, nunca tocadas).
- **Áudio:** `Player.kt` anexa a próxima faixa à playlist do mpv (`arm`, sem intervalo) e nivela o volume (ReplayGain, loudness do serviço ou medição com ffmpeg em `loudness.json`). Velocidade só em podcasts. Sem crossfade: um único mpv não mistura dois arquivos.
- **Seleção e arrasto:** [MusicSelection](MusicSelection.qml) (Ctrl, Shift, Ctrl+A, menu) vale para qualquer `MusicTrackRow` com `selectable`; [MusicDropZone](controls/MusicDropZone.qml) marca os destinos (playlists do trilho, player). Barra: [MusicSelectionBar](overlays/MusicSelectionBar.qml).
- **Filtro e ordem:** [MusicListTools](lists/MusicListTools.qml) + [ListLogic](pages/ListLogic.js) em Curtidas e Histórico; [MusicLoadAll](lists/MusicLoadAll.qml) busca o resto das páginas enquanto há filtro ou ordem.
- **OpenSubsonic:** [subsonic.py](../../scripts/ytmusic/subsonic.py) responde às mesmas chamadas do `JellyfinClient`; o servidor guarda `type`. Todo id de servidor começa com `jf-`, seja qual for o tipo. A senha não é guardada, só o hash com sal; capas são baixadas para o cache porque a URL delas daria acesso à conta.
- **Mini player:** [MusicMiniPlayer](chrome/MusicMiniPlayer.qml) (Ctrl+M, IPC `music mini`) toma o lugar da janela. `music.qml` o carrega pelo endereço: citar o tipo impediria o app de abrir sem layer-shell.
- **Modo ambiente:** [MusicAmbient](nowplaying/MusicAmbient.qml) (F ou F11), tela cheia com letra.
- **Atualizar a página:** F5 ou Ctrl+R chama `MusicStore.refreshPage()`. A home recomeça (com o feed) e as outras páginas respondem por `MusicQuery`; os pedidos vão com `refresh: true`, que ignora o cache do backend. Teste: `test_refresh.py`.
- **Recomendações da fila:** [NowPlayingMore](nowplaying/NowPlayingMore.qml) é o mesmo bloco em todos os estilos, com os dados de [NowPlayingSuggestions](nowplaying/NowPlayingSuggestions.qml). `Radio.kt` (op `related` com `queue`) pede a rádio da música com a sessão da conta e lê os filtros que o YouTube manda (conhecidas, descobrir, populares, pouco conhecidas e estilos), reconhecidos pelo ID da lista, não pelo texto. "Tudo" recebe uma conhecida a cada três novas, porque a rádio com login deixa de fora o que foi ouvido há pouco. O filtro segue valendo nas próximas páginas e na bandeja; fila nova começa sem filtro. Arquivos e servidores: conhecidas/descobrir pelas reproduções.
- **Fechar:** encerra o app inteiro, a música e tudo o que ele abriu (`quitApp` em `music.qml`). Com o mixer ligado, espera até 3 s que o daemon encerre os filhos dele (ffmpeg, yt-dlp) e apague uma exportação pela metade. Teste: `test_close.py`.
- **Bandeja do sistema:** Ctrl+B, botão minimizar (em todos os cabeçalhos), menu ou IPC `music background`. [MusicSwap](MusicSwap.qml) abre um processo sem janela (`launch.sh --swap`), que assume o backend por um socket (op `detach`, `Handover.kt`) e lê fila, página e modo de [MusicHandoff](MusicHandoff.qml); a música não para. Sem janela o processo usa ~70 MB (PSS) em vez de ~170: destruir a janela no mesmo processo só devolvia ~24. Se o processo novo não subir em 20 s, o atual fica na bandeja. Também fica quando há algo que só existe nele: downloads, ou o mixer tocando, preparando, exportando ou com o editor aberto (`MusicMix.busy`), porque só o backend muda de mãos. Abrir de novo cria a janela no mesmo processo. O ícone é [MusicTray](chrome/MusicTray.qml).
- **Testes:** `test_close.py`, `test_stats.py`, `test_selection.py`, `test_mini.py` (precisa de `MUSIC_KWIN`), `scripts/ytmusic/tests/test_subsonic.py`, `gapless_e2e.py`, `handover_e2e.py`.

## Mix (transições entre músicas)

- **Estado:** [MusicMix](MusicMix.qml) e as partes em `mix/*.qml`; a API do editor está em [MIXER.md](../../scripts/ytmusic/MIXER.md). Deck A usa `primaryContainer` e deck B `tertiaryContainer` em todas as telas.
- **Peças:** `mix/ui/` tem o que as telas dividem: `MixSeam` e `MixSplit` (divisa em onda, por shader), `MixSegment`, `MixStepper`, `MixPopover`, `MixScope` (diz se a mudança vale só ali ou para sempre).
- **Playlist e Curtidas:** `mix/playlist/` (barra, ritmo do set, linhas de transição, avisos). Com o Mix desligado, a página só ganha o botão Mix.
- **Editor:** [MusicMixEditor](overlays/MusicMixEditor.qml) + `mix/editor/`. **Organizar:** `mix/organize/`. **Mesa ao vivo:** `mix/desk/`. **Projeto e exportação:** [MixProjectSheet](sheets/MixProjectSheet.qml).
- **Tocando agora:** [NowPlayingMixOverlay](nowplaying/NowPlayingMixOverlay.qml) traz a mesa e as abas Letra e Fila. A troca de música (pulo ou mistura) acontece dentro do próprio estilo: [NowPlayingTurn](nowplaying/NowPlayingTurn.qml) guarda as duas músicas e o andamento, e cada estilo põe capa e nome em [NowPlayingTurnItem](nowplaying/NowPlayingTurnItem.qml), um por música. [NowPlayingMixPill](nowplaying/NowPlayingMixPill.qml) mostra o preset e abre a mesa. Teste: `tests/test_np_turn.py`.
- **Capturas:** `tests/mix_shot.qml` (`MUSIC_CASE`, `MUSIC_STEPS` com cliques e teclas reais, `MUSIC_FIXTURE_DIR`).

## Tocando agora: letreiro, cortina e relevo

`npStyle` `marquee`, `curtain` e `relief` ocupam a janela inteira (`MusicStore.npFullPage`: cabeçalho próprio, abrem no player e não na última aba) e os dois primeiros tingem o app com a capa, como o estilo Capa (`MusicStore.npArtColors`).

- **Letreiro:** [NowPlayingMarquee](nowplaying/NowPlayingMarquee.qml). O título é a barra de progresso: acende na ordem de leitura, proporcional à largura das linhas. [MarqueeText](nowplaying/MarqueeText.qml) mede as palavras em 5 larguras da fonte (`MusicStyle.axesMarquee`) e [MarqueeLayout.js](nowplaying/MarqueeLayout.js) escolhe as quebras. [MarqueeLyrics](nowplaying/MarqueeLyrics.qml) acende o verso palavra por palavra (tempo da fonte ou estimado); [MarqueeRelated](nowplaying/MarqueeRelated.qml) monta o mural.
- **Cortina:** [NowPlayingCurtain](nowplaying/NowPlayingCurtain.qml) + [CurtainBars](nowplaying/CurtainBars.qml). Tocando, cada barra é uma faixa de frequência: [MusicSpectrum](MusicSpectrum.qml) roda `scripts/cava/app_spectrum.sh`, que capta só o fluxo `ii-music` com `pw-record` e passa ao cava; pausado, sem som ou com animações reduzidas, as barras param nos comprimentos de repouso. Cada barra é uma fatia da capa (`shaders/curtainBar.frag`; recompile o `.qsb` com `qsb-qt6 --glsl "100 es,120,150" --hlsl 50 --msl 12`).
- **Relevo:** [NowPlayingRelief](nowplaying/NowPlayingRelief.qml), na cor do tema (fora de `npArtColors`). [ReliefMap](nowplaying/ReliefMap.qml) + `shaders/relief.frag` desenham o mapa de curvas de nível; a capa é o terreno acima de uma altitude. Um único relógio de 30 quadros/s (`beat`) move mapa, onda e marcador, e para com a música, a janela escondida ou as animações reduzidas. [ReliefGlass](nowplaying/ReliefGlass.qml) é o fundo de botões e linhas: todos leem a mesma cópia desfocada do mapa; dentro de uma lista com `layer`, passe `target`. Painéis: [ReliefLyrics](nowplaying/ReliefLyrics.qml), [ReliefQueue](nowplaying/ReliefQueue.qml), [ReliefRelated](nowplaying/ReliefRelated.qml). Teste e capturas: `MUSIC_KWIN=<socket> MUSIC_FAKE=empty python3 tests/run_test.py relief.qml` (`RELIEF_OUT`, `RELIEF_COVERS`, `RELIEF_CASES`).
- **Comum:** [NowPlayingUpNext](nowplaying/NowPlayingUpNext.qml) (fila dos dois, linhas em [NowPlayingUpNextRow](nowplaying/NowPlayingUpNextRow.qml)), [NowPlayingSuggestions](nowplaying/NowPlayingSuggestions.qml) (recomendações depois da fila: carregam sozinhas no fim da fila ou na última música, e mais quando restam poucas; tocar uma não muda as outras de lugar; pedidos e lista são do `MusicPlayer`, como em `NowPlayingQueue`) e [NowPlayingClock](nowplaying/NowPlayingClock.qml) (posição entre os avisos do player).
- **Teste:** `MUSIC_FAKE=empty python3 tests/run_test.py np_stages.qml` e `python3 tests/test_np_queue.py` (recomendações). Capturas: `shot.qml` com `MUSIC_NPSTYLE=marquee|curtain` e `MUSIC_NP=none|lyrics|queue|related`.
