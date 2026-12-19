# ii Música — base QML

A entrada [music.qml](../music.qml) abre um app independente. Execute a partir da pasta do ii.

```sh
qs -p "$PWD/apps/music.qml"
```

## Fase 0

- [x] Janela com tamanho mínimo de 720 × 560, título traduzido e uma vista temporária de carregamento. O número de seções vem da resposta real. A janela não inicia áudio.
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
- [x] [MusicEmptyState](states/MusicEmptyState.qml), [MusicSkeleton](states/MusicSkeleton.qml) (estático, após 150 ms) e [MusicStatusRow](states/MusicStatusRow.qml).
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
- **Capturas:** `MUSIC_FIXTURE_DIR` (respostas JSON por op, fora do repo), `MUSIC_PAGE` + `MUSIC_ARGS`, `MUSIC_SHEET`, `MUSIC_DIALOG`, `MUSIC_NP`, `MUSIC_TOUR`; `MUSIC_CAPS_ALL=1` liga os controles † só para revisão visual.
- **RAM (PSS, kwin headless):** Início trilho 163–167 MB; após 12 páginas 189 MB (meta < 190).
