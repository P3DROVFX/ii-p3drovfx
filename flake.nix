{
  description = "ii-p3drovfx - a Material 3 Expressive desktop shell for Hyprland, based on illogical-impulse";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    # Only used by `checks` to evaluate the Home Manager module.
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Vendored in the shell as a git submodule at
    # dots/.config/quickshell/ii/modules/common/widgets/shapes. Tarball fetches
    # of this repository (github:) come without submodule contents, so the
    # package copies this input over that directory. It is pinned to the commit
    # the repository records for the submodule: bump both together.
    rounded-polygon-qmljs = {
      url = "github:end-4/rounded-polygon-qmljs/e31ec4cb4ebf6a46b267f5c42eabf6874916fa16";
      flake = false;
    };

    # The upstream Quickshell commit the fork's patches apply to: QS_COMMIT in
    # dots/.config/quickshell/ii/scripts/quickshell-build/revision. Bump both
    # together; evaluation fails while they differ.
    quickshell-src = {
      url = "git+https://git.outfoxxed.me/quickshell/quickshell?rev=9b0f339b19057f4731bf3b48293307d7ef241671&shallow=1";
      flake = false;
    };
  };

  outputs = {
    self,
    nixpkgs,
    home-manager,
    rounded-polygon-qmljs,
    quickshell-src,
  }: let
    inherit (nixpkgs) lib;
    systems = ["x86_64-linux" "aarch64-linux"];
    forAllSystems = lib.genAttrs systems;
    pkgsFor = system: nixpkgs.legacyPackages.${system};

    # The shell is installed as `ii`: every IPC call and launcher in the config
    # is written as `qs -c ii ...`, and $qsConfig in the Hyprland config is `ii`.
    # Renaming the directory breaks them, so the name is fixed here.
    configName = "ii";

    # Python for the shell. `python3` on PATH gets the packages the config
    # imports directly, and the colour generator runs from the virtual
    # environment the setup script used to build (see mkVenvLink), so the same
    # set is provided here. kde-material-you-colors is not in nixpkgs; it is
    # used only by the KDE theming step and is not included.
    pythonEnv = pkgs:
      pkgs.python3.withPackages (ps: [
        ps.pygobject3
        ps.dbus-python
        ps.pillow
        ps.materialyoucolor
        ps.numpy
        ps.opencv4
        ps.psutil
        ps.loguru
        ps.mutagen
        ps.google-auth
        ps.requests
        ps.ytmusicapi
        ps.setproctitle
        ps.click
        ps.tqdm
        ps.libsass
        ps.pywayland
        ps.pycairo
      ]);

    # QML modules the shell imports (Qt5Compat.GraphicalEffects, QtMultimedia,
    # QtPositioning, org.kde.kirigami, org.kde.syntaxhighlighting, ...). Quickshell
    # does not bring them, and without them the configuration fails to load.
    qmlModules = pkgs:
      with pkgs.kdePackages; [
        qt5compat
        qtmultimedia
        qtpositioning
        qtsvg
        qtsensors
        qtvirtualkeyboard
        qtimageformats
        qtquicktimeline
        kirigami
        syntax-highlighting
      ];

    # What scripts/brightness/ii-gamma-control needs to compile its helper when
    # it first starts. Night light and every gamma change go through that
    # helper, and services/Hyprsunset.qml wants it by default, so without these
    # it exited at once and was restarted every 1.5 s, forever. Its protocol
    # code is compiled without pkg-config's flags, hence CPATH. The ld wrapper
    # records the store paths it links in the binary.
    buildTools = pkgs: [pkgs.stdenv.cc pkgs.pkg-config pkgs.wayland-scanner];
    buildPkgConfigPath = pkgs: lib.makeSearchPath "lib/pkgconfig" [(lib.getDev pkgs.wayland)];
    buildCPath = pkgs: lib.makeSearchPath "include" [(lib.getDev pkgs.wayland)];

    # ii Music (scripts/ytmusic): its worker and sign-in window are
    # `uv run --script` programs, and yt-dlp solves YouTube's signatures with
    # node. On the wrapper's PATH rather than the profile: the app starts from
    # `qs -p`, and a node of the user's own would collide with this one.
    musicTools = pkgs: [pkgs.uv pkgs.nodejs];

    # A field of scripts/quickshell-build/revision, the fork's record of the
    # Quickshell its patches are for.
    qsRevision = name:
      lib.removePrefix "${name}="
      (lib.findFirst (lib.hasPrefix "${name}=")
        (throw "scripts/quickshell-build/revision has no ${name}")
        (lib.splitString "\n" (builtins.readFile ./dots/.config/quickshell/ii/scripts/quickshell-build/revision)));

    # The Quickshell the fork's Arch and Fedora packages build (qs-build.sh):
    # the pinned upstream commit with every patch in scripts/quickshell-build
    # (startup time, memory, crash fixes, and the exclusive-zone and corner
    # surfaces the shell probes for). nixpkgs' expression, moved to that
    # commit; built from the given pkgs, so its Qt is that of the modules
    # beside it.
    mkPatchedQuickshell = pkgs: let
      patchDir = ./dots/.config/quickshell/ii/scripts/quickshell-build/patches;
    in
      assert lib.assertMsg (quickshell-src.rev == qsRevision "QS_COMMIT")
      "the quickshell-src input is at ${quickshell-src.rev} but scripts/quickshell-build/revision at ${qsRevision "QS_COMMIT"}: set the input's rev and run `nix flake lock`";
        pkgs.quickshell.overrideAttrs (prev: {
          pname = "quickshell-ii-git";
          version = qsRevision "QS_VERSION";
          src = quickshell-src;
          # The fork's patches alone, in name order, as its own recipes apply
          # them: one nixpkgs carries for its release is not written for this
          # commit.
          patches =
            map (n: patchDir + "/${n}")
            (lib.sort lib.lessThan (builtins.filter (lib.hasSuffix ".patch") (builtins.attrNames (builtins.readDir patchDir))));
          cmakeFlags =
            # `qs --version` reports GIT_REVISION; nixpkgs sets it to the tag.
            builtins.filter (f: builtins.match "-DGIT_REVISION.*" f == null) prev.cmakeFlags
            ++ [
              (lib.cmakeFeature "GIT_REVISION" quickshell-src.rev)
              # qs-build.sh's QS_CMAKE_OPTIONS: modules nothing in the config imports.
              (lib.cmakeBool "X11" false)
              (lib.cmakeBool "I3" false)
              (lib.cmakeBool "SERVICE_GREETD" false)
            ];
        });

    # The Quickshell binaries (`qs` and `quickshell`) wrapped with the modules
    # above. wrapQtAppsHook's arguments carry both what they bring: QML imports,
    # and Qt plugins (QtMultimedia's playback backend, qtimageformats' WebP and
    # TIFF decoders), which an import path alone does not reach; nixpkgs'
    # Quickshell is wrapped with qtbase, qtdeclarative, qtwayland and qtsvg
    # only. gsettings, which the shell's scripts run, finds the desktop schemas
    # through XDG_DATA_DIRS. The shell starts `qs` by name, so it must be this one.
    mkQuickshell = pkgs: quickshell:
      pkgs.stdenv.mkDerivation {
        pname = "quickshell-ii";
        inherit (quickshell) version;
        dontUnpack = true;
        dontConfigure = true;
        dontBuild = true;
        dontWrapQtApps = true;
        nativeBuildInputs = [pkgs.makeWrapper pkgs.qt6.wrapQtAppsHook];
        buildInputs = qmlModules pkgs;
        installPhase = ''
          runHook preInstall
          mkdir -p "$out/bin"
          for b in qs quickshell; do
            makeWrapper ${quickshell}/bin/$b "$out/bin/$b" \
              "''${qtWrapperArgs[@]}" \
              --prefix PATH : ${lib.makeBinPath ([(pythonEnv pkgs)] ++ buildTools pkgs ++ musicTools pkgs)} \
              --prefix PKG_CONFIG_PATH : ${buildPkgConfigPath pkgs} \
              --prefix CPATH : ${buildCPath pkgs} \
              --prefix XDG_DATA_DIRS : ${pkgs.gsettings-desktop-schemas}/share/gsettings-schemas/${pkgs.gsettings-desktop-schemas.name}
          done
          runHook postInstall
        '';
      };

    # Packages the shell runs directly. Declared from defaults/dependencies.json
    # (tier "required"), the sdata/dist-arch meta packages that sdata/deps-info.md
    # marks as used by the Quickshell config, and the base utilities its scripts
    # call (flock, pkill, xdg-open, gio, ...). Not included: the compositor
    # (Hyprland), its companions (hypridle, hyprlock, hyprsunset), the portal and
    # audio/network stacks (pipewire, NetworkManager, systemd, polkit), fonts and
    # the GTK/KDE stack. Those belong to the system or the user's own
    # configuration; docs/nix.md lists them.
    runtimeDeps = pkgs: [
      # Base utilities (on NixOS these are already on the system PATH).
      pkgs.coreutils
      pkgs.findutils
      pkgs.gnugrep
      pkgs.gnused
      pkgs.gawk
      pkgs.diffutils
      pkgs.util-linux # flock, setsid, rfkill
      pkgs.procps # pkill, pgrep, pidof, ps
      pkgs.file
      pkgs.which
      pkgs.glib # gio, gsettings
      pkgs.xdg-utils # xdg-open, xdg-mime
      pkgs.fontconfig # fc-list
      pkgs.fd
      pkgs.git
      pkgs.zip
      pkgs.unzip
      pkgs.bluez # bluetoothctl
      # A python3 of the user's own in home.packages would otherwise fail the
      # switch on two bin/python3; theirs wins the profile, and the shell gets
      # this one first on its wrapper's PATH (mkQuickshell).
      (lib.lowPrio (pythonEnv pkgs))
      pkgs.bc
      pkgs.cava
      pkgs.cliphist
      pkgs.brightnessctl
      pkgs.ddcutil
      pkgs.curl
      pkgs.wget
      pkgs.jq
      pkgs.playerctl
      pkgs.xdg-user-dirs
      pkgs.wl-clipboard
      pkgs.matugen
      pkgs.imagemagick
      pkgs.hyprpicker
      pkgs.libqalculate
      pkgs.upower
      pkgs.translate-shell # trans, the translator sidebar
      pkgs.ffmpeg-headless # ffprobe, the recorder and file info
      pkgs.mpv # ii Music playback
      pkgs.libsecret # secret-tool, ii Music credentials
    ];

    # Copies the shell tree into a writable config directory. A store path is
    # read-only, and the shell writes into its own directory (the settings app's
    # .active-* state, Rust and C++ helper builds, .env for Google Drive), so the
    # config is copied, not linked. The manifest records what this package
    # shipped; a re-run updates shipped files, removes the ones a newer version
    # dropped, and leaves everything else alone. See docs/nix.md for the policy.
    mkSync = pkgs:
      pkgs.writeShellApplication {
        name = "ii-p3drovfx-sync";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.diffutils
          pkgs.findutils
          pkgs.gnused
        ];
        text = ''
          export LC_ALL=C
          dest=$1
          src=$2
          manifest=$3
          state=$dest/.ii-p3drovfx-manifest
          installed=$dest/.ii-p3drovfx-source

          # Refuse before writing anything if the package is incomplete.
          if [ ! -s "$manifest" ] || [ ! -d "$src" ]; then
            echo "ii-p3drovfx: the package is incomplete ($manifest or $src is missing or empty)." >&2
            exit 1
          fi

          # A link that ends up in the store is what an older version of this
          # module left behind: replace it. Any other link is the user's (for
          # example to a git checkout), so nothing is written through it. The
          # whole chain is resolved: a store link can point back out of the store.
          if [ -L "$dest" ]; then
            case "$(readlink -m -- "$dest")" in
              /nix/store/*) rm -f -- "$dest" ;;
              *)
                echo "ii-p3drovfx: $dest is a link to a directory Nix does not manage." >&2
                echo "ii-p3drovfx: Remove the link (or set ii-p3drovfx.enable = false), then switch again." >&2
                exit 1
                ;;
            esac
          fi

          # Refuse anything this module did not install. An empty directory has
          # nothing to lose and is accepted.
          if [ -e "$dest" ] && [ ! -f "$state" ]; then
            if [ ! -d "$dest" ] || [ -n "$(find "$dest" -mindepth 1 ! -name .ii-p3drovfx-manifest.tmp -print -quit)" ]; then
              echo "ii-p3drovfx: $dest already exists and was not installed by Nix." >&2
              echo "ii-p3drovfx: Move it aside (or remove it), then switch again." >&2
              exit 1
            fi
          fi

          # This exact package is in place already. Rewriting its files anyway
          # would make the running shell reload (it watches its directory) and
          # reset the caches that compare modification times.
          if [ -f "$state" ] && [ "$(cat -- "$installed" 2>/dev/null)" = "$src" ]; then
            exit 0
          fi

          work=$(mktemp -d)
          trap 'rm -rf -- "$work"' EXIT
          LC_ALL=C sort -u -- "$manifest" > "$work/new"
          mkdir -p -- "$dest"
          # Written again only once this run has finished, so a run that stops
          # partway is never taken for a complete one, rollbacks included.
          rm -f -- "$installed"

          # True if a directory between $dest and the file is a link.
          behind_link() {
            local p
            p=$(dirname -- "$1")
            while [ "$p" != . ]; do
              if [ -L "$dest/$p" ]; then
                return 0
              fi
              p=$(dirname -- "$p")
            done
            return 1
          }

          # A run killed mid-copy can leave shipped directories with the store's
          # read-only mode, which would block this one.
          (cd -- "$src" && find . -type d -print0) | while IFS= read -r -d "" d; do
            if [ -d "$dest/$d" ] && [ ! -L "$dest/$d" ]; then
              chmod u+w -- "$dest/$d"
            fi
          done

          record() {
            cp -f -- "$1" "$state.tmp"
            mv -f -- "$state.tmp" "$state"
          }

          : > "$work/old"
          if [ -f "$state" ]; then
            LC_ALL=C sort -u -- "$state" > "$work/old"
            # Shipped by the previous version and not by this one: delete them,
            # and the directories they leave empty.
            comm -23 "$work/old" "$work/new" | while IFS= read -r f; do
              # A directory now (an interrupted run), or reached through a
              # link of the user's: not ours to delete.
              if { [ -d "$dest/$f" ] && [ ! -L "$dest/$f" ]; } || behind_link "$f"; then
                continue
              fi
              rm -f -- "$dest/$f"
              d=$(dirname -- "$dest/$f")
              while [ "$d" != "$dest" ] && rmdir -- "$d" 2>/dev/null; do
                d=$(dirname -- "$d")
              done
            done
          fi

          # Claim the directory before writing into it, so that an interrupted
          # run (the first one included) is finished by the next. Old and new
          # are both listed, so dropped files are still known then.
          sort -u -- "$work/old" "$work/new" > "$work/pending"
          record "$work/pending"

          # Shipped files the copy is about to overwrite: changed upstream, or
          # edited locally. Named so that a local edit is never reverted silently.
          # Not through the links the tree ships (apps/ links into modules/):
          # each changed file is named once, under its own path.
          (cd -- "$src" && diff -rq --no-dereference -- . "$dest" 2>/dev/null) \
            | sed -n 's|^Files \./\(.*\) and .* differ$|\1|p' > "$work/changed" || true
          if [ -s "$work/changed" ]; then
            echo "ii-p3drovfx: restoring $(wc -l < "$work/changed") shipped file(s) to the package version:" >&2
            sed 's|^|ii-p3drovfx:   |' "$work/changed" >&2
          fi

          cp -rfT --remove-destination --preserve=mode -- "$src/." "$dest/"
          # The store's files are read-only; the shell writes into its directory.
          # Only shipped paths: the user's own files keep their permissions.
          (cd -- "$src" && find . ! -type l -print0) | (cd -- "$dest" && xargs -0r chmod u+w --)

          record "$work/new"
          printf '%s\n' "$src" > "$installed"
        '';
      };

    # Makes the Python virtual environment the shell expects at
    # $ILLOGICAL_IMPULSE_VIRTUAL_ENV (default $XDG_STATE_HOME/quickshell/.venv)
    # a link to the Nix Python environment, so `$venv/bin/python3` works. A real
    # venv made by the setup script is left alone.
    mkVenvLink = pkgs:
      pkgs.writeShellApplication {
        name = "ii-p3drovfx-venv";
        runtimeInputs = [pkgs.coreutils];
        text = ''
          venv=$1
          target=$2
          if [ -L "$venv" ]; then
            case "$(readlink -- "$venv")" in
              "$target") exit 0 ;;
              /nix/store/*) rm -f -- "$venv" ;;
              *)
                echo "ii-p3drovfx: $venv links somewhere else; leaving it alone." >&2
                exit 0
                ;;
            esac
          elif [ -e "$venv" ]; then
            echo "ii-p3drovfx: $venv is a virtual environment made by the installer; leaving it alone." >&2
            exit 0
          fi
          mkdir -p -- "$(dirname -- "$venv")"
          ln -s -- "$target" "$venv"
        '';
      };

    # What the venv link points to: a Python environment with an `activate`.
    # Several scripts source $venv/bin/activate as they would a virtualenv's,
    # hyprconfigurator.py (every Hyprland setting the shell writes) in its
    # shebang line; a Python environment has none, so they exited before
    # running. This one puts the environment first on PATH, and its
    # `deactivate` puts PATH back.
    mkVenv = pkgs: python:
      pkgs.symlinkJoin {
        name = "ii-p3drovfx-python-venv";
        paths = [python];
        postBuild = ''
          cat > "$out/bin/activate" <<EOF
          _ii_venv_path=\$PATH
          PATH=$out/bin:\$PATH
          export PATH
          deactivate() {
              PATH=\$_ii_venv_path
              export PATH
              unset _ii_venv_path
              unset -f deactivate
          }
          EOF
        '';
      };

    # Downloads or builds the native helpers as setup-ii-p3drovfx.sh's
    # deployment does: every installed one whose sources changed, and when
    # missing the ones on for everyone (all the C++ defaults; the two Rust ones
    # in its HELPERS_OFFERED_WHEN_MISSING). The other Rust helpers belong to
    # features, whose pages fetch them when turned on; app_stats_net is left to
    # its page because its installer asks for root. The C++ downloads are
    # generic Linux builds: the script's load check, run with Nix's ldd (an
    # activation's PATH has no other), rejects them on any system and compiles
    # them with this toolchain, so they link Nix's libraries.
    mkHelpers = pkgs:
      pkgs.writeShellApplication {
        name = "ii-p3drovfx-helpers";
        runtimeInputs =
          buildTools pkgs
          ++ (with pkgs; [cargo rustc curl file (lib.getBin glibc) coreutils findutils gawk gnugrep gnused git]);
        # Qt keeps its .pc files in its main output, not in dev.
        runtimeEnv.PKG_CONFIG_PATH =
          lib.makeSearchPath "lib/pkgconfig" (map lib.getDev [pkgs.glib pkgs.libxkbcommon] ++ [pkgs.qt6.qtbase]);
        text = ''
          rust=$1/scripts/rust-helpers.sh
          cpp=$1/scripts/cpp-helpers.sh
          rc=0

          mapfile -t names < <(bash "$rust" list | grep -vx app_stats_net)
          bash "$rust" install-outdated "''${names[@]}" || rc=1
          # Given no names, `install` takes every helper.
          mapfile -t names < <(bash "$rust" status sni_watcher health_watch | awk '$2 == "missing" { print $1 }')
          if ((''${#names[@]})); then bash "$rust" install "''${names[@]}" || rc=1; fi

          bash "$cpp" install-outdated || rc=1
          mapfile -t defaults < <(bash "$cpp" defaults)
          mapfile -t names < <(bash "$cpp" status "''${defaults[@]}" | awk '$2 == "missing" { print $1 }')
          if ((''${#names[@]})); then bash "$cpp" install "''${names[@]}" || rc=1; fi

          exit "$rc"
        '';
      };

    # Interpreters the upstream scripts name by absolute path that NixOS does
    # not provide. Rewritten to the env form, which works everywhere.
    fixShebangs = ''
      grep -rlI -e '^#!/bin/bash' -e '^#!/usr/bin/python3' "$shellDir" \
        | while IFS= read -r f; do
          sed -i \
            -e '1s|^#!/bin/bash|#!/usr/bin/env bash|' \
            -e '1s|^#!/usr/bin/python3|#!/usr/bin/env -S python3|' \
            -- "$f"
        done || true
    '';

    mkPackage = pkgs:
      pkgs.stdenv.mkDerivation {
        pname = "ii-p3drovfx";
        version = self.shortRev or self.dirtyShortRev or "dev";

        # Only the shell tree is an input, so edits elsewhere in the repository
        # (docs, CI, setup scripts) do not rebuild the package.
        src = lib.fileset.toSource {
          root = ./.;
          fileset = ./dots/.config/quickshell/ii;
        };

        dontConfigure = true;
        dontBuild = true;

        # Shebangs stay as shipped (`/usr/bin/env` ones are portable), so the
        # output has no store paths in its scripts. The two absolute ones that
        # NixOS does not have are rewritten in installPhase.
        dontPatchShebangs = true;

        installPhase = ''
          runHook preInstall

          shellDir="$out/share/${configName}"
          mkdir -p "$shellDir"
          # --preserve=mode keeps the executable bits git records.
          cp -r --preserve=mode dots/.config/quickshell/${configName}/. "$shellDir/"

          shapes="$shellDir/modules/common/widgets/shapes"
          rm -rf "$shapes"
          mkdir -p "$shapes"
          cp -r --preserve=mode ${rounded-polygon-qmljs}/. "$shapes/"
          test -f "$shapes/ShapeCanvas.qml" || {
            echo "rounded-polygon-qmljs did not copy into $shapes" >&2
            exit 1
          }

          # The repository commits three links under apps/settingsApp that point
          # at the installer's state files in the shell root (.active-branch,
          # .active-commit, .active-fork). Those files do not exist in a Nix
          # build, so the links would dangle; the shell reads them with existence
          # checks, so the links are dropped rather than shipped broken. These
          # three are the only links removed: any other dangling link fails the build.
          rm -f -- \
            "$shellDir/apps/settingsApp/.active-branch" \
            "$shellDir/apps/settingsApp/.active-commit" \
            "$shellDir/apps/settingsApp/.active-fork"
          dangling=$(find "$shellDir" -xtype l)
          if [ -n "$dangling" ]; then
            echo "dangling links in the shell tree:" >&2
            echo "$dangling" >&2
            exit 1
          fi

          ${fixShebangs}

          # The launchers run these directly, so they must stay executable.
          test -x "$shellDir/scripts/quickshell-guard/qs-guard.sh" || {
            echo "executable bits were lost in the copy" >&2
            exit 1
          }

          # Shipped files, relative to the tree. Read by the sync script.
          (cd "$shellDir" && find . -mindepth 1 \( -type f -o -type l \) -printf '%P\n' | LC_ALL=C sort) \
            > "$out/share/${configName}-manifest.txt"

          runHook postInstall
        '';

        meta = {
          description = "A Material 3 Expressive desktop shell for Hyprland (illogical-impulse fork by P3DROVFX)";
          homepage = "https://github.com/P3DROVFX/ii-p3drovfx";
          license = lib.licenses.gpl3Only;
          platforms = systems;
        };
      };
  in {
    packages = forAllSystems (system: {
      default = mkPackage (pkgsFor system);
      # The sync script on its own: `nix run .#sync -- DEST SRC MANIFEST`.
      sync = mkSync (pkgsFor system);
      quickshell-ii-git = mkPatchedQuickshell (pkgsFor system);
    });

    homeModules.default = {
      config,
      lib,
      pkgs,
      ...
    }: let
      cfg = config.ii-p3drovfx;
      configDir = "${config.xdg.configHome}/quickshell/${configName}";
      venvDir = "${config.xdg.stateHome}/quickshell/.venv";
    in {
      options.ii-p3drovfx = {
        enable = lib.mkEnableOption "the ii-p3drovfx Quickshell desktop shell";

        package = lib.mkOption {
          type = lib.types.package;
          default = self.packages.${pkgs.stdenv.hostPlatform.system}.default;
          defaultText = lib.literalExpression "inputs.ii-p3drovfx.packages.\${system}.default";
          description = "The ii-p3drovfx package: the shell tree as installed into the config directory.";
        };

        quickshell = lib.mkOption {
          type = lib.types.package;
          default = mkPatchedQuickshell pkgs;
          defaultText = lib.literalMD "`pkgs.quickshell` at the commit and with the patches of scripts/quickshell-build (this flake's `quickshell-ii-git`)";
          description = ''
            The Quickshell build that runs the shell. The default is compiled on
            the first switch (no binary cache has it); `pkgs.quickshell` also
            runs the shell, without the patches.
          '';
        };
      };

      config = lib.mkIf cfg.enable {
        home.packages = [(mkQuickshell pkgs cfg.quickshell)] ++ runtimeDeps pkgs;

        home.activation = {
          iiP3drovfxInstall = lib.hm.dag.entryAfter ["writeBoundary"] ''
            $DRY_RUN_CMD ${mkSync pkgs}/bin/ii-p3drovfx-sync \
              "${configDir}" \
              "${cfg.package}/share/${configName}" \
              "${cfg.package}/share/${configName}-manifest.txt"
          '';

          # The helpers live beside their sources in the shell's directory, so
          # after the install. A failure (offline, say) must not fail the
          # switch: the next one tries again.
          iiP3drovfxHelpers = lib.hm.dag.entryAfter ["iiP3drovfxInstall"] ''
            if ! $DRY_RUN_CMD ${mkHelpers pkgs}/bin/ii-p3drovfx-helpers "${configDir}"; then
              warnEcho "ii-p3drovfx: some native helpers were not installed; the next switch tries again"
            fi
          '';

          # A gamma helper compiled under an earlier generation links that
          # generation's libraries, which a garbage collection can remove.
          # Dropped here, it is compiled again when it next starts.
          iiP3drovfxGammaHelper = lib.hm.dag.entryAfter ["writeBoundary"] ''
            $DRY_RUN_CMD rm -rf -- "''${TMPDIR:-/tmp}/quickshell-''${USER:-$(id -un)}/ii-gamma-control"
          '';

          iiP3drovfxVenv = lib.hm.dag.entryAfter ["writeBoundary"] ''
            $DRY_RUN_CMD ${mkVenvLink pkgs}/bin/ii-p3drovfx-venv \
              "${venvDir}" \
              "${mkVenv pkgs (pythonEnv pkgs)}"
          '';
        };
      };
    };

    formatter = forAllSystems (system: (pkgsFor system).alejandra);

    checks = forAllSystems (system: let
      pkgs = pkgsFor system;
      pkg = self.packages.${system}.default;
      sync = "${mkSync pkgs}/bin/ii-p3drovfx-sync";
      venv = "${mkVenvLink pkgs}/bin/ii-p3drovfx-venv";
      shellDir = "${pkg}/share/${configName}";
      manifest = "${pkg}/share/${configName}-manifest.txt";
    in {
      # The package builds (installPhase asserts the submodule is present).
      package = pkg;

      # The sync logic, run against a scratch home directory.
      sync-behaviour =
        pkgs.runCommand "ii-p3drovfx-sync-behaviour" {
          nativeBuildInputs = [pkgs.coreutils pkgs.diffutils];
        } ''
          set -euo pipefail
          # The manifests are sorted in the C locale; comm needs the same order.
          export LC_ALL=C
          home=$(mktemp -d)
          dest="$home/quickshell/${configName}"

          # Fresh install: every shipped file is present, writable, and keeps
          # its executable bit.
          ${sync} "$dest" ${shellDir} ${manifest}
          test -f "$dest/shell.qml"
          test -w "$dest/shell.qml"
          test -f "$dest/modules/common/widgets/shapes/ShapeCanvas.qml"
          test -x "$dest/scripts/quickshell-guard/qs-guard.sh"
          diff -r ${shellDir} "$dest" --exclude=.ii-p3drovfx-manifest --exclude=.ii-p3drovfx-source
          cmp ${manifest} "$dest/.ii-p3drovfx-manifest"

          # A re-run with the same package writes nothing.
          before=$(stat -c %z "$dest/shell.qml")
          ${sync} "$dest" ${shellDir} ${manifest}
          test "$(stat -c %z "$dest/shell.qml")" = "$before"

          # An update (the same tree under another store path, as a new version
          # would be) keeps runtime state written by the shell.
          next="$home/next"
          cp -r ${shellDir} "$next"
          echo secret > "$dest/.env"
          chmod 400 "$dest/.env"
          echo local > "$dest/scripts/user-local-file"
          # The shell edited a shipped file, and a newer version dropped another.
          echo edited > "$dest/shell.qml"
          echo gone > "$dest/obsolete.qml"
          printf 'obsolete.qml\n' >> "$dest/.ii-p3drovfx-manifest"
          LC_ALL=C sort -o "$dest/.ii-p3drovfx-manifest" "$dest/.ii-p3drovfx-manifest"

          ${sync} "$dest" "$next" ${manifest}
          test "$(cat "$dest/.env")" = secret
          test "$(stat -c %a "$dest/.env")" = 400
          test "$(cat "$dest/scripts/user-local-file")" = local
          test ! -e "$dest/obsolete.qml"
          cmp "$dest/shell.qml" ${shellDir}/shell.qml
          cmp ${manifest} "$dest/.ii-p3drovfx-manifest"

          # A directory that is not ours is refused and left alone.
          other="$home/other/${configName}"
          mkdir -p "$other"
          echo mine > "$other/shell.qml"
          if ${sync} "$other" ${shellDir} ${manifest} 2>/dev/null; then
            echo "sync overwrote a directory it did not install" >&2
            exit 1
          fi
          test "$(cat "$other/shell.qml")" = mine
          test ! -e "$other/.ii-p3drovfx-manifest"

          # A link to a directory outside the store (a git checkout) is refused,
          # and nothing is written through it.
          mkdir "$home/checkout"
          echo mine > "$home/checkout/shell.qml"
          ln -s "$home/checkout" "$home/quickshell/linked"
          if ${sync} "$home/quickshell/linked" ${shellDir} ${manifest} 2>/dev/null; then
            echo "sync wrote through a link to a checkout" >&2
            exit 1
          fi
          test -L "$home/quickshell/linked"
          test "$(cat "$home/checkout/shell.qml")" = mine
          test "$(ls -A "$home/checkout")" = shell.qml

          # A first install that dies mid-copy is finished by the next run. An
          # unreadable source file makes the copy fail partway.
          mkdir -p "$home/broken/sub"
          echo a > "$home/broken/a"
          echo b > "$home/broken/sub/b"
          chmod 000 "$home/broken/sub/b"
          printf 'a\nsub/b\n' > "$home/broken.manifest"
          if ${sync} "$home/quickshell/partial" "$home/broken" "$home/broken.manifest" 2>/dev/null; then
            echo "the interrupted install did not fail" >&2
            exit 1
          fi
          chmod 644 "$home/broken/sub/b"
          ${sync} "$home/quickshell/partial" "$home/broken" "$home/broken.manifest"
          test "$(cat "$home/quickshell/partial/sub/b")" = b
          cmp "$home/broken.manifest" "$home/quickshell/partial/.ii-p3drovfx-manifest"

          # A dropped file is not deleted through a directory the user replaced
          # with a link, and a path that is a directory by now does not wedge
          # the run.
          mkdir -p "$home/v1/sub" "$home/v2" "$home/mine"
          echo a > "$home/v1/a"
          echo b > "$home/v1/sub/b"
          echo c > "$home/v1/c"
          printf 'a\nc\nsub/b\n' > "$home/v1.manifest"
          mkdir "$home/v2/c"
          echo a > "$home/v2/a"
          echo d > "$home/v2/c/d"
          printf 'a\nc/d\n' > "$home/v2.manifest"
          up="$home/quickshell/upgrade"
          ${sync} "$up" "$home/v1" "$home/v1.manifest"
          rm -r "$up/sub"
          echo keep > "$home/mine/b"
          ln -s "$home/mine" "$up/sub"
          # As left by an upgrade killed after it made the new directory.
          rm "$up/c"
          mkdir "$up/c"
          printf 'a\nc\nc/d\nsub/b\n' > "$up/.ii-p3drovfx-manifest"
          ${sync} "$up" "$home/v2" "$home/v2.manifest"
          test "$(cat "$home/mine/b")" = keep
          test "$(cat "$up/c/d")" = d

          # An empty manifest is refused before anything is written.
          : > "$home/empty.manifest"
          if ${sync} "$dest" ${shellDir} "$home/empty.manifest" 2>/dev/null; then
            echo "sync accepted an empty manifest" >&2
            exit 1
          fi

          # A dangling link is reported, not replaced.
          ln -s "$home/nowhere" "$home/quickshell/dangling"
          if ${sync} "$home/quickshell/dangling" ${shellDir} ${manifest} 2>/dev/null; then
            echo "sync replaced a dangling link" >&2
            exit 1
          fi
          test -L "$home/quickshell/dangling"
          rm "$home/quickshell/dangling"

          # A symlink into the store, left by an older module, is replaced.
          ln -s ${shellDir} "$home/quickshell/legacy"
          ${sync} "$home/quickshell/legacy" ${shellDir} ${manifest}
          test ! -L "$home/quickshell/legacy"
          test -f "$home/quickshell/legacy/shell.qml"

          # The venv link's target has an activate the shell's scripts can source
          # (as hyprconfigurator.py does in its shebang), and a deactivate.
          shim=${mkVenv pkgs pkgs.python3}
          sh -c ". $shim/bin/activate && command -v python3 && deactivate && command -v deactivate || true" > "$home/venv.out"
          test "$(cat "$home/venv.out")" = "$shim/bin/python3"

          # The venv link: created, kept on a re-run, and a real venv is left alone.
          ${venv} "$home/state/quickshell/.venv" ${pkgs.python3}
          test -L "$home/state/quickshell/.venv"
          ${venv} "$home/state/quickshell/.venv" ${pkgs.python3}
          mkdir -p "$home/state/quickshell/real/bin"
          ${venv} "$home/state/quickshell/real" ${pkgs.python3} 2>/dev/null
          test -d "$home/state/quickshell/real" && test ! -L "$home/state/quickshell/real"

          touch $out
        '';

      # The Home Manager module evaluates and its activation package builds.
      hm-module =
        (home-manager.lib.homeManagerConfiguration {
          inherit pkgs;
          modules = [
            self.homeModules.default
            {
              home = {
                username = "test";
                homeDirectory = "/home/test";
                stateVersion = "25.11";
              };
              ii-p3drovfx.enable = true;
            }
          ];
        }).activationPackage;
    });
  };
}
