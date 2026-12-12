# RAM — Clean vs Requiem e patches 0017/0018 do Quickshell (2026-12-12)

Objetivo: cortar ~100 MB do uso diário (preset **Requiem**) ou do piso (preset **Clean**), atacando os
módulos com maior retorno. Regra da rodada: nada em `MaterialShape`.

## 1. Como foi medido

- **Sandbox:** `kwin_wayland --virtual --output-count 2` (2 × 1920×1080), shell rodando de uma cópia
  *reflink* da árvore, com `XDG_CONFIG/STATE/CACHE_HOME` próprios, `II_SANDBOX=1`, `dbus-run-session`
  isolado e cache de QML aquecido. Leitura de `/proc/<pid>/smaps` aos 65–90 s.
- **Ablação:** um `II_OFF=<Painel>` no `PanelUrlLoader` da cópia desliga um painel (leave-one-out no
  shell inteiro); variantes de config para flags de serviço, widgets da barra e partes da dock.
- **Monitores:** as configs têm `HDMI-A-1`/`eDP-1` trocados por `Virtual-0`/`Virtual-1`. Sem isso,
  widgets e dock presos a um monitor somem no sandbox e o custo sai subestimado.
- **Ruído:** ±1–2 MB de PSS entre repetições na mesma sessão de kwin; ±10–20 MB entre sessões.
- Harness local (fora do repo): `~/.cache/ii-ram-probe/run.sh <rótulo> <config.json> [II_OFF] [espera]`,
  com `TREE=` e `QSBIN=` para A/B de árvore e de binário.

## 2. Onde está a diferença Clean → Requiem

Sandbox: **Clean 260 MB PSS, Requiem 515 MB** (+255). Leave-one-out sobre o Requiem (Δ de PSS ao
remover):

| Item | Δ PSS | Observação |
|---|---:|---|
| ScreenCorners | **66** | 8 janelas 22×22 (4 por tela); 37 MB só de mapeamentos de GPU |
| DesktopWallpaper | 53 | 2 telas; decode já tem teto, perto do piso físico |
| VerticalBar | 47 | widgets 34 (clock 12, battery 10, policies 9, search 8), host 13 |
| Dock | 41 | widgets utilitários 21, tooltip residente 8 |
| `keepRightSidebarLoaded` | 27 | cache mantido por escolha |
| BackgroundExtras (widgets) | 19 | |
| `keepLeftSidebarLoaded` | 12 | cache mantido por escolha |
| EditModeChrome | 9 | |
| iiTools | 7 | |
| lyrics + sports API + feriados + imports de calendário | 6 | |
| ~25 outros painéis | ~0 | Overview, OSD, notificações, lock, cheatsheet, apps… |

**Conclusão:** o que mais pesa são **janelas**. Cada `PanelWindow`/`PopupWindow` mapeada tem
`QQuickWindow`, contexto GL e thread de render próprios: ~6–8 MB, mesmo para desenhar 22 px.

### RSS × PSS no shell vivo

Requiem ao vivo, ~3 h de uso: **RSS 1013 MB, PSS 758 MB**. Cerca de 230 MB do RSS são páginas de
arquivo limpas:

- **Fontes:** 127 MB de RSS e 9 MB de PSS. O Qt abre uma `FT_Face` por instância de fonte variável
  (cada tupla de eixos), e o `FT_New_Face` mapeia o arquivo de 4 MB inteiro de novo a cada face:
  56 mapeamentos do GoogleSansFlex.
- **`.qmlc`:** 107 MB. Uma unidade compilada por tipo QML já carregado na sessão (1076 arquivos), e
  o *fault-around* do kernel deixa ~96 % de cada arquivo residente.

Essas páginas ficam no page cache e o kernel as descarta sob pressão: não contam como "used" no
`free`. Elas só inflam o RSS e o PSS do processo.

## 3. Mudanças aplicadas

### 3.1 ScreenCorners: 2 faixas por tela (QML)

`modules/ii/screenCorners/ScreenCorners.qml`: em vez de 4 janelas por tela, uma faixa de largura
total no topo e outra na base. Cada faixa desenha os dois cantos da sua borda, e a máscara de input
cobre só as regiões de corner-open, quando ativas. Com isso, a animação da camada passou de
`popin 120%` para `fade` (`Appearance.qml` e `hypr/hyprland/rules.lua`): um popin numa faixa de
1920 px faria os cantos virem do centro.

Sandbox: **515 → 487 MB (−27)**. É o caminho de fallback quando o binário não tem o 0017.

### 3.2 Patch 0017 `wlr-corner-surface`: cantos sem GL

`WlrExclusiveZone` (patch 0011) ganha `cornerRadius` e `cornerColor`. Com raio > 0:

- a superfície é um quadrado de `cornerRadius` px com buffer `wl_shm` próprio;
- o canto (a área fora do quarto de círculo, o mesmo desenho do `RoundCorner.qml`) é pintado uma vez
  com `QPainter` antialiasado, na escala inteira do output, virado para o canto ancorado;
- o input continua vazio, sem `QQuickWindow`, sem EGL, sem thread de render;
- mudar raio ou cor repinta e reanexa; o buffer anterior só é liberado na troca seguinte, porque
  pode ainda ser o *committed*.

No QML, `PanelSchedule.hasWlrCornerSurface` sonda o tipo com `cornerRadius`. Se existir e o
corner-open estiver desligado, `ScreenCorners` cria 4 superfícies nativas por tela via
`Qt.createQmlObject`, com `exclusiveZone: -1`, que equivale ao `ExclusionMode.Ignore`. A
visibilidade segue `fakeScreenRounding` (1 = sempre; 2 = esconde em tela cheia). Sem o patch, ou
com corner-open ligado, ficam as faixas do 3.1.

Verificação: no rastro `WAYLAND_DEBUG` do sandbox, `set_anchor(9)` e `set_size(22, 22)` vêm antes do
`configure`; depois vêm `create_buffer(22×22, ARGB8888)` e `attach` + `commit`.

Sandbox, 2 repetições: **515 → 447 MB (−68; GPU −37)**, o mesmo número de remover os cantos por
completo.

### 3.3 Patch 0018 `idle-release-file-pages`: páginas de arquivo em repouso

Entra no trim ocioso do patch 0007, depois do GC e do purge do jemalloc. Para cada mapeamento
**somente leitura** de `.qmlc`, `.ttf`, `.otf`, `.ttc` ou `.otc` em `/proc/self/maps`:

- `MADV_DONTNEED` tira as páginas da tabela do processo. Os dados continuam no page cache e voltam
  com uma *minor fault* quando um tipo é instanciado de novo ou um glifo novo é rasterizado;
- `MADV_RANDOM` em seguida evita que a leitura antecipada encha o arquivo inteiro de novo.

Só mapeamentos sem `w` são tocados, então não há página privada a perder. O boot só cria objetos
e não destrói, então nenhuma rajada armava o trim: o patch arma o trim uma vez 45 s após o início.
`QS_NO_FILE_PAGE_RELEASE=1` desliga.

Sandbox, Requiem, 2 repetições:

| | RSS | `.qmlc` RSS | fontes RSS | PSS |
|---|---:|---:|---:|---:|
| sem 0018 | 674 / 688 | 25 | 91 / 96 | 454 / 468 |
| com 0018 | 607 / 572 | 2 | 0,1 | 453 / 438 |

A passada custa 6–11 ms. Ao vivo o ganho de RSS deve ser maior: depois de horas de uso, o
`.qmlc` chega a 107 MB e as fontes a 127 MB. A memória usada pelo sistema não muda.

### 3.4 Build

`scripts/quickshell-build/revision`: `QS_RELEASE` 7 → 8. O carimbo de build muda com os patches
novos; `qs-build.sh check` responde `outdated` até o `qs-build.sh install`.

## 4. Testado e descartado

| Tentativa | Resultado | Motivo |
|---|---|---|
| Tiles da dock com `squareFace`/`wideFace` (Loader) no lugar de `visible: tile.wide` | **+9 a +11 MB** | As faces escondidas já eram baratas (Canvas invisível não pinta); Loader + Component custam mais. Revertido. |
| Um mapeamento por arquivo de fonte (interpor `FT_New_Face` → `FT_New_Memory_Face`) | RSS de fontes 91 → 41, **PSS 5 → 30** | Com um mapeamento único, as páginas deixam de ser divididas entre mapeamentos e processos, e todo arquivo aberto pelo fontconfig ficava mapeado para sempre. O 0018 já zera o RSS das fontes sem isso. |
| Arredondar eixos de fonte variável (interpor `QFont::setVariableAxis`; grades wght 50, wght 100 + wdth 10, wght 100 + wdth 25) | faces 91 → 85–93; PSS dentro do ruído | O boot usa poucas tuplas; cada face custa ~0,4 MB de anon. Não compensa perder variação de weight/width. |
| Tooltip da dock mapeado só no hover | não implementado | O *dwell* é de 70 ms, e o primeiro map custa ~100 ms durante o reveal da dock: o tooltip residente é proposital. |
| `QML_DISABLE_DISTANCEFIELD=1` | interrompido | Fora do escopo final. |

## 5. O que sobra (não atacado)

- Wallpaper (53 MB) já está perto do piso físico: textura RGBA por tela + cópia de upload.
- Os caches de sidebar mantidos carregados (39 MB) são escolha do usuário.
- Cada widget da barra custa de 3 a 12 MB, entre tipos, fontes e glyph caches. Não há duplicação
  estrutural; cortar exigiria mudar o design dos widgets.
- O tooltip da dock (8 MB) poderia ser desenhado dentro da janela da dock, mas isso mexe no envelope
  de hover/reveal.
