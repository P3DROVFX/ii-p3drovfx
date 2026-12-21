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
  };

  outputs = {
    self,
    nixpkgs,
    home-manager,
    rounded-polygon-qmljs,
  }: let
    lib = nixpkgs.lib;
    systems = ["x86_64-linux" "aarch64-linux"];
    forAllSystems = lib.genAttrs systems;
    pkgsFor = system: nixpkgs.legacyPackages.${system};

    # The shell is installed as `ii`: every IPC call and launcher in the config
    # is written as `qs -c ii ...`, and $qsConfig in the Hyprland config is `ii`.
    # Renaming the directory breaks them, so the name is fixed here.
    configName = "ii";

    # Packages the shell runs directly. Declared from defaults/dependencies.json
    # (tier "required") and the sdata/dist-arch meta packages that
    # sdata/deps-info.md marks as used by the Quickshell config. Not included:
    # the compositor (Hyprland), its companions (hypridle, hyprlock, hyprsunset),
    # fonts and the GTK/KDE stack. Those belong to the system or the user's own
    # configuration.
    runtimeDeps = pkgs: [
      pkgs.which
      pkgs.fd
      pkgs.git
      pkgs.zip
      pkgs.unzip
      pkgs.bluez # bluetoothctl
      (pkgs.python3.withPackages (ps: [
        ps.pygobject3
        ps.dbus-python
        ps.pillow
      ]))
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
    ];

    # Copies the shell tree into a writable config directory. A store path is
    # read-only, and the shell writes into its own directory (the settings app's
    # .active-* state, Rust and C++ helper builds, .env for Google Drive), so the
    # config is copied, not linked. The manifest records what this package
    # shipped; a re-run updates shipped files, removes the ones a newer version
    # dropped, and leaves everything else alone.
    mkSync = pkgs:
      pkgs.writeShellApplication {
        name = "ii-p3drovfx-sync";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.findutils
        ];
        text = ''
          export LC_ALL=C
          dest=$1
          src=$2
          manifest=$3
          state=$dest/.ii-p3drovfx-manifest

          # A symlink into the store is what an older version of this module
          # left behind. Replace that link; anything else is the user's own.
          if [ -L "$dest" ]; then
            case "$(readlink -- "$dest")" in
              /nix/store/*) rm -f -- "$dest" ;;
            esac
          fi

          if [ -e "$dest" ] && [ ! -f "$state" ]; then
            echo "ii-p3drovfx: $dest already exists and was not installed by Nix." >&2
            echo "ii-p3drovfx: Move it aside (or remove it), then switch again." >&2
            exit 1
          fi

          mkdir -p -- "$dest"

          if [ -f "$state" ]; then
            # Shipped by the previous version, not by this one.
            comm -23 "$state" "$manifest" | while IFS= read -r f; do
              rm -f -- "$dest/$f"
            done
          fi

          cp -rfT --remove-destination --no-preserve=mode,ownership -- "$src/." "$dest/"
          cp -f --no-preserve=mode,ownership -- "$manifest" "$state"
        '';
      };

    mkPackage = pkgs:
      pkgs.stdenv.mkDerivation (finalAttrs: {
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

        # The scripts run from the user's config directory and find their
        # interpreters through PATH, as they do on every other distro. Leave the
        # shebangs as shipped.
        dontPatchShebangs = true;

        installPhase = ''
          runHook preInstall

          shellDir="$out/share/${configName}"
          mkdir -p "$shellDir"
          cp -r --no-preserve=mode dots/.config/quickshell/${configName}/. "$shellDir/"

          shapes="$shellDir/modules/common/widgets/shapes"
          rm -rf "$shapes"
          mkdir -p "$shapes"
          cp -r --no-preserve=mode ${rounded-polygon-qmljs}/. "$shapes/"
          test -f "$shapes/ShapeCanvas.qml" || {
            echo "rounded-polygon-qmljs did not copy into $shapes" >&2
            exit 1
          }

          # The repository commits three links under apps/settingsApp that point
          # at the installer's state files in the shell root (.active-branch,
          # .active-commit, .active-fork). Those files do not exist in a Nix
          # build, so the links would dangle; the shell reads them with existence
          # checks, so the links are dropped rather than shipped broken.
          rm -f -- \
            "$shellDir/apps/settingsApp/.active-branch" \
            "$shellDir/apps/settingsApp/.active-commit" \
            "$shellDir/apps/settingsApp/.active-fork"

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
      });
  in {
    packages = forAllSystems (system: {
      default = mkPackage (pkgsFor system);
    });

    homeModules.default = {
      config,
      lib,
      pkgs,
      ...
    }: let
      cfg = config.ii-p3drovfx;
      configDir = "${config.xdg.configHome}/quickshell/${configName}";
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
          default = pkgs.quickshell;
          defaultText = lib.literalExpression "pkgs.quickshell";
          description = ''
            The Quickshell build that runs the shell. nixpkgs' build does not
            include the patches in scripts/quickshell-build; pass a patched build
            here if you use one.
          '';
        };
      };

      config = lib.mkIf cfg.enable {
        home.packages = [cfg.quickshell] ++ runtimeDeps pkgs;

        home.activation.iiP3drovfxInstall = lib.hm.dag.entryAfter ["writeBoundary"] ''
          $DRY_RUN_CMD ${mkSync pkgs}/bin/ii-p3drovfx-sync \
            "${configDir}" \
            "${cfg.package}/share/${configName}" \
            "${cfg.package}/share/${configName}-manifest.txt"
        '';
      };
    };

    formatter = forAllSystems (system: (pkgsFor system).alejandra);

    checks = forAllSystems (system: let
      pkgs = pkgsFor system;
      pkg = self.packages.${system}.default;
      sync = "${mkSync pkgs}/bin/ii-p3drovfx-sync";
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

          # Fresh install: every shipped file is present and writable.
          ${sync} "$dest" ${shellDir} ${manifest}
          test -f "$dest/shell.qml"
          test -w "$dest/shell.qml"
          test -f "$dest/modules/common/widgets/shapes/ShapeCanvas.qml"
          diff -r ${shellDir} "$dest" --exclude=.ii-p3drovfx-manifest
          cmp ${manifest} "$dest/.ii-p3drovfx-manifest"

          # Runtime state written by the shell is not touched by a re-run.
          echo secret > "$dest/.env"
          echo local > "$dest/scripts/user-local-file"
          # The shell edited a shipped file, and a newer version dropped another.
          echo edited > "$dest/shell.qml"
          echo gone > "$dest/obsolete.qml"
          printf 'obsolete.qml\n' >> "$dest/.ii-p3drovfx-manifest"
          LC_ALL=C sort -o "$dest/.ii-p3drovfx-manifest" "$dest/.ii-p3drovfx-manifest"

          ${sync} "$dest" ${shellDir} ${manifest}
          test "$(cat "$dest/.env")" = secret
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

          # A symlink into the store, left by an older module, is replaced.
          ln -s ${shellDir} "$home/quickshell/legacy"
          ${sync} "$home/quickshell/legacy" ${shellDir} ${manifest}
          test ! -L "$home/quickshell/legacy"
          test -f "$home/quickshell/legacy/shell.qml"

          touch $out
        '';

      # The Home Manager module evaluates and its activation package builds.
      hm-module =
        (home-manager.lib.homeManagerConfiguration {
          inherit pkgs;
          modules = [
            self.homeModules.default
            {
              home.username = "test";
              home.homeDirectory = "/home/test";
              home.stateVersion = "25.11";
              ii-p3drovfx.enable = true;
            }
          ];
        }).activationPackage;
    });
  };
}
