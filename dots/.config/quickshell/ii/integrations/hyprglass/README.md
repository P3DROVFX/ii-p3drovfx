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
- **Depth** (`0–1`, padrão `0,90`): alcance da lente a partir da borda (proporcional ao `localHalfSpanPx` de cada cartão).
- **Dispersion** (`0–1`, padrão `0,15`): dispersão prismática espectral de 5 taps (quase nula no padrão, suave em valores altos sem faixas RGB artificiais).
- **Splay** (`0–1`, padrão `0,35`): espalhamento da luz especular direcional na borda em resolução total.

## Superfícies cobertas (`panels.lua`)

- **Painéis do shell (`mask_mode = "contour"`):** barras (`bar`, `verticalBar`), `dock`, `floatingNotch`, modo Connect (`topLayer`), sidebars (`sidebarLeft`, `sidebarRight`), `controlCenter`, `cheatsheet`, `mediaControls`, `wallpaperSelector`, `desktopMenu`, `shellSwitcher`, `windowSwitcher`, `session`, `osk`, `overlay`, `backgroundWidgets:<monitor>`, popups/notificações/OSD do shell e painéis das famílias Waffle e Tablet.
- **Excluídos explicitamente (não são painéis):** `background`, `mediaMode`, `screenCorners`, `wrappedFrame`, `idleInhibitor`, `idleDim`, `sleepShade`, `oledSaver`, `bedtime`, `workspaceBlurOverlay`, `overview*`, `editMode`, `liveDraw*`, `presenterLaser`, `regionSelector`, `screenshotOverlay`, `policiesDismissCatcher`, `polkit`, `tiling_*`, `ii-alt-tab-*` e popups filhos Wayland (tooltips/menus/dialogs internos).
- **Janelas de apps (`ii_liquid_window`):** `org.quickshell` (Configurações e apps standalone do shell, opcional via toggle) + lista personalizável pelo usuário (ex.: `zen`, `kitty`, `code`, ou curingas como `zen*`) aplicada ao vivo via `hg.ii_window_classes(...)`, mantendo `skip_opaque_windows = true` para ignorar janelas opacas.
