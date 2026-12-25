# Liquid Glass do ii (motor calibrado pelo Figma)

**Settings → Windows → Transparency & Blur → Liquid Glass** controla o plugin [Hyprglass](https://github.com/hyprnux/hyprglass) com o patch óptico do `ii`.

- **Build local com 1 clique:** `scripts/hyprglass/build-hyprglass-plugin.sh` escolhe a revisão upstream e o patch a partir da versão ativa do Hyprland. Compila com os headers locais correspondentes e instala em `~/.local/share/ii/hyprglass/` com nomes versionados.
- **Segurança para quem já usa (ou não usa) Hyprglass:**
  - Sem o plugin instalado ou sem ativação explícita, o shell continua usando 100% o blur nativo do Hyprland sem erro nem sobrecarga.
  - Se o usuário já possui Hyprglass upstream (inclusive via `hyprpm`), o shell não sobrescreve a configuração dele automaticamente. Ao optar por **Compilar e trocar para ii** nas Configurações, o script descarrega a cópia anterior via `/proc/<pid>/maps` antes de carregar o binário do `ii`, detecta conflito com `hyprpm` e oferece botão para desabilitar a cópia upstream.
  - Se o Hyprland atualizar a ABI, o `--autoload` verifica o hash da ABI gravado em `meta.json` antes de carregar e cai de volta ao blur nativo até o usuário clicar em **Recompilar**.

| Hyprland | Base upstream | Patch do ii |
| --- | --- | --- |
| 0.56.x | [Hyprglass v0.11.0](https://github.com/hyprnux/hyprglass/releases/tag/v0.11.0) | [Patch para 0.56](patches/0001-smooth-contour-lens.patch) |
| 0.57.0–0.57.2 | [Hyprglass v1.2.0](https://github.com/hyprnux/hyprglass/releases/tag/v1.2.0) | [Patch para 0.57](patches/0001-smooth-contour-lens-hyprland-0.57.patch) |

## Óptica e controles

- **Frost** (`0–2`, padrão `0,25`): suavização do fundo; invalida o cache de blur ao vivo tanto em layers quanto em janelas.
- **Refraction** (`0–6`, padrão `3,20`): lente convexa cúbica apontando para o centro/eixo de estádio de cada painel ou janela.
- **Depth** (`0–1`, padrão `0,90`): alcance da lente a partir da borda (proporcional à profundidade de cada card, medida na linha central dele).
- **Dispersion** (`0–1`, padrão `0,15`): dispersão prismática espectral de 5 taps (quase nula no padrão, suave em valores altos sem faixas RGB artificiais).
- **Splay** (`0–1`, padrão `0,35`): espalhamento da luz especular direcional na borda em resolução total; `0` desliga a linha. Pixels de antialiasing só recebem vidro na proporção do painel que cobrem, então cards opacos não mostram a linha nos cantos.
- **Refracted light border** (`edgeLight`, `0–1`, padrão `0,5`, `0` desliga): comprime o fundo nos últimos pixels do vidro e o clareia, formando uma borda luminosa com as cores do que está atrás. A curva e o brilho são adaptados do [LiquidGlass de OverShifted](https://github.com/OverShifted/LiquidGlass) (licença abaixo).

## Máscara e transparência

O vidro dos painéis só cobre o que está acima de `mask_threshold` e entra gradualmente em `mask_feather`. `ii_set_liquid_glass_surface_alpha(painéis, widgets)` recebe a opacidade real das superfícies e `fitMask` encaixa os dois valores abaixo dela, por meio de `hg.ii_layer_mask`. Acima de ~29% de opacidade nada muda. Com valores fixos, painéis a 94% de transparência (alfa 0,06) ficavam sem vidro; janelas de apps não usam máscara e não eram afetadas.

## Campo de contorno

O campo diz, em cada ponto, a distância até a borda, a direção até a linha central do card e a profundidade dele. Ele é contínuo: um widget vizinho ou um tooltip que sobra do painel só altera o vidro no ponto de contato. Vãos de 1 px ou mais separam dois cards; encostados ou sobrepostos, eles formam uma única lente.

Ele tem 1/4 da resolução, mas a borda é medida em frações de px, para o vidro não tremer quando o painel se move. É refeito a cada mudança do conteúdo; depois de ~1 s sem parar, no máximo 60 vezes por segundo. O fundo desfocado segue a mesma regra, com `live_resample_fps` como limite.

## Superfícies cobertas (`panels.lua`)

- **Painéis do shell (`mask_mode = "contour"`):** barras (`bar`, `verticalBar`), `dock`, `floatingNotch`, modo Connect (`topLayer`), sidebars (`sidebarLeft`, `sidebarRight`), `controlCenter`, `cheatsheet`, `mediaControls`, `wallpaperSelector`, `desktopMenu`, `shellSwitcher`, `windowSwitcher`, `session`, `osk`, `overlay`, `backgroundWidgets:<monitor>`, popups/notificações/OSD do shell e painéis das famílias Waffle e Tablet.
- **Excluídos explicitamente (não são painéis):** `background`, `mediaMode`, `screenCorners`, `wrappedFrame`, `idleInhibitor`, `idleDim`, `sleepShade`, `oledSaver`, `bedtime`, `workspaceBlurOverlay`, `overview*`, `editMode`, `liveDraw*`, `presenterLaser`, `regionSelector`, `screenshotOverlay`, `policiesDismissCatcher`, `polkit`, `tiling_*`, `ii-alt-tab-*` e popups filhos Wayland (tooltips/menus/dialogs internos).
- **Janelas de apps (`ii_liquid_window`):** `org.quickshell` (Configurações e apps standalone do shell, opcional via toggle) + lista personalizável pelo usuário (ex.: `zen`, `kitty`, `code`, ou curingas como `zen*`) aplicada ao vivo via `hg.ii_window_classes(...)`, mantendo `skip_opaque_windows = true` para ignorar janelas opacas.

## Licença do código adaptado

A borda de luz refratada usa código adaptado de [OverShifted/LiquidGlass](https://github.com/OverShifted/LiquidGlass):

```text
MIT License

Copyright (c) 2026 Sepehr Kalanaki

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
