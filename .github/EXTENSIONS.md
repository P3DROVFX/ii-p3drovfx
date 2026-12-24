# ii Shell Extensions

An extension adds a feature to the shell from its own repository. It can run code inside the shell, keep its own settings, and add a page to Settings, without a single line changing in ii.

Desktop widgets have their own, simpler system: see [WIDGETS.md](WIDGETS.md).

> [!WARNING]
> Extensions are third-party code. An enabled extension runs with your user's permissions, with no sandbox. Only turn on the ones whose source you trust.

## Does it belong in ii or in an extension?

Ask what the feature changes:

- **The shell itself** (bar, dock, panels, their look and behaviour): open a pull request.
- **Something else, with ii as its control panel** (a Hyprland plugin, another app, a device, a service): make an extension.

Extensions keep patches, build scripts and compatibility fixes with the people who know that project, and nobody downloads code for a feature they do not use.

## Installing

Open **Settings → Hyprland → Extensions**. Published extensions are listed under **Discover**; click one to see its source, or press **Install**. For anything else, paste a GitHub URL, `user/repo`, or the path of a local folder.

- Anyone can publish, so being listed is not an endorsement. **Verified** means the ii maintainer reviewed the repository once; later commits are not covered.
- A new extension is **off**. None of its code runs until you turn it on.
- ii records the installed commit. Extensions never update by themselves; **Update** fetches the latest commit.
- An update to an enabled extension reloads the shell. Reopen Settings to see changes to its page.
- If a new version is not valid, the previous one is restored.

| What | Where |
|---|---|
| Installed repositories | `~/.local/share/ii/extensions/<id>/` |
| Which are installed and enabled | `~/.config/illogical-impulse/extensions.json` |
| Settings of each extension | `~/.config/illogical-impulse/extensions/<id>.json` |

Removing an extension keeps its settings file, so installing it again restores your choices. A local folder is used in place and is never deleted.

## Quick start

```
my-extension/
├── extension.json
├── Service.qml
├── Options.qml
└── SettingsPage.qml
```

**`extension.json`**

```json
{
  "api": 1,
  "id": "my-extension",
  "name": "My Extension",
  "description": "Says hello after every Hyprland reload",
  "version": "1.0.0",
  "author": "yourhandle",
  "icon": "waving_hand",
  "service": "Service.qml",
  "config": "Options.qml",
  "settings": "SettingsPage.qml"
}
```

**`Options.qml`**: the settings and their defaults.

```qml
import Quickshell.Io

JsonAdapter {
    property bool greet: true
    property string message: "Hello"
}
```

**`Service.qml`**: runs in the shell while the extension is on.

```qml
import QtQuick
import Quickshell

Scope {
    id: root
    required property var extension

    Connections {
        target: root.extension
        function onHyprlandReloaded() {
            if (root.extension.config.greet)
                Quickshell.execDetached(["notify-send", root.extension.config.message]);
        }
    }
}
```

**`SettingsPage.qml`**: opened by **Configure** on the extension's tile.

```qml
import qs.services
import qs.modules.common.widgets
import qs.modules.settings.configs.windows

WindowsSubPage {
    id: page
    required property var extension
    title: Translation.tr("My Extension")

    AppSettingsSection {
        title: Translation.tr("Greeting")
        symbol: "waving_hand"

        AppToggleRow {
            title: Translation.tr("Greet after a reload")
            checked: page.extension.config.greet
            onToggled: value => page.extension.config.greet = value
        }
    }
}
```

Install the folder by its path to try it. After editing, press **Reload** on its tile.

## `extension.json`

| Field | Required | Description |
|---|---|---|
| `api` | **Yes** | Extension API version. Currently `1`. |
| `name` | **Yes** | Name shown in Settings. |
| `id` | No | Letters, numbers, `-` and `_`. Defaults to the repository name. Never change it after publishing: it names the settings file. |
| `service` | One of these two | QML file created in the shell while the extension is on. |
| `settings` | One of these two | QML file of the settings page. |
| `config` | No | QML file whose root is a `JsonAdapter`. |
| `translations` | No | Folder with `<language>.json` files, such as `pt_BR.json`. |
| `cleanup` | No | Command, as a list of strings, run from the extension folder when the user turns off or removes an enabled extension. It has 60 seconds. |
| `description`, `version`, `author` | No | Shown on the tile. |
| `icon` | No | [Material Symbols](https://fonts.google.com/icons) name. |

Paths are relative to the repository root and cannot leave it. `extension.json` must be at the root.

## The `extension` object

The root of the service and of the settings page must declare `required property var extension`. Pass it on to your own components explicitly.

| Member | Description |
|---|---|
| `extension.config` | Your `JsonAdapter`. Read it and write to it directly; it is saved for you. |
| `extension.resolve("scripts/run.sh")` | Absolute path of one of your files, for commands. |
| `extension.path` | Absolute path of the extension folder. |
| `extension.manifest` | The contents of `extension.json`. |
| `hyprlandReloaded()` | Signal: Hyprland reloaded its config. Apply again anything you set with `hyprctl`. |

### Two processes

Settings is a separate process from the shell. Your page runs in Settings, your service in the shell, and they share only the config file: a change made in one reaches the other in a fraction of a second. So:

- To make the service do something, change a config value and react to it there.
- Do not start background work from the page.

### Translations

Use `Translation.tr("English text")` as the shell does. Strings the shell already translates work without doing anything. For your own, add `translations/<language>.json` with `{ "English text": "Translated text" }`. English needs no file.

### Shell modules

You can import the shell's modules, such as `qs.services`, `qs.modules.common` and `qs.modules.common.widgets`. Only this page's `extension` object and manifest are a stable API; anything else in the shell can change between versions.

## Hyprland plugins

- Load the plugin from the service, not from the user's Hyprland config. The service starts a few seconds after login.
- Apply settings with `hyprctl eval` when the service starts, when the config changes, and on `hyprlandReloaded()`. Nothing needs to be added to `general.lua` or `execs.lua`.
- Unload the plugin in `cleanup`.
- `hyprctl plugin load` exits with 0 even when it fails. Check `hyprctl plugin list`.
- Pin the plugin's commit, and build in your own cache folder.

## Moving a pull request to an extension

Most of the code moves as it is:

| In the pull request | In the extension |
|---|---|
| Options added to `Config.qml` | The same properties, inside a `JsonAdapter` in your `config` file |
| Code added to `Appearance.qml` or a service | Your `service` file |
| Settings page and its components | Your `settings` file and its siblings; read `extension.config` instead of `Config.options.…` |
| `scripts/` and `integrations/` | The same folders; use `extension.resolve(…)` instead of `Directories.scriptPath` |
| Keys added to `translations/*.json` | Your `translations/` folder, with only your keys |
| Blocks in `execs.lua` and `general.lua` | Not needed: service start and `hyprlandReloaded()` |
| Entry in `SettingsPageRegistry.qml` | Not needed |

Components in the same folder need no import. Those that stay in the shell do: `WindowsTuner`, for example, needs `import qs.modules.settings.configs.windows`.

## Publishing

1. Push the repository to GitHub, public, with `extension.json` at its root on the default branch.
2. Say in your README what it runs, what it installs outside its folder, and which versions it supports.
3. Add the topic **`ii-extension`** to the repository. On its GitHub page, click the gear next to **About** and type it under **Topics**, or run this inside your clone:

   ```bash
   gh repo edit --add-topic ii-extension
   ```

The shell then lists it under **Discover** by itself; there is nothing to submit. The name, description and icon come from `extension.json`. GitHub can take a few minutes to index a new topic, and the shell keeps its list for an hour.

It is not listed if the repository is private, archived or a fork, if `extension.json` is missing or has no `name`, or if its `api` is not the one the shell provides. Installing by URL still works for forks.

Verified extensions are in [`verified-extensions.json`](verified-extensions.json). To ask for a review, open an issue.

Report problems with the extension system [here](https://github.com/P3DROVFX/ii-p3drovfx/issues). Problems with an extension go to its author.
