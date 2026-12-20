{
  description = "ii-p3drovfx - a Material 3 Expressive desktop shell for Hyprland, based on illogical-impulse";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    # The shell config vendors this as a git submodule at
    # modules/common/widgets/shapes. It is pinned as its own input because
    # tarball-based fetches (github:) drop submodule contents.
    rounded-polygon-qmljs = {
      url = "github:end-4/rounded-polygon-qmljs";
      flake = false;
    };
  };

  outputs = { self, nixpkgs, rounded-polygon-qmljs }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" ];
      forAllSystems = nixpkgs.lib.genAttrs systems;
      pkgsFor = system: nixpkgs.legacyPackages.${system};
    in
    {
      packages = forAllSystems (system:
        let
          pkgs = pkgsFor system;
        in
        {
          default = pkgs.stdenv.mkDerivation (finalAttrs: {
            pname = "ii-p3drovfx";
            version = self.shortRev or self.dirtyShortRev or "dev";

            src = ./.;

            dontConfigure = true;
            dontBuild = true;

            # Some shipped scripts use `env -S` shebangs that Nix's fixup
            # phase cannot patch. This is a config tree, not a set of
            # installed binaries, so leave shebangs untouched.
            dontPatchShebangs = true;

            installPhase = ''
              runHook preInstall

              outRoot="$out/lib/ii-p3drovfx"
              mkdir -p "$outRoot"
              cp -r dots/.config/quickshell/ii/. "$outRoot/"

              # Tarball fetches drop the git submodule; replace the empty
              # directory with the pinned rounded-polygon-qmljs input.
              rm -rf "$outRoot/modules/common/widgets/shapes"
              mkdir -p "$outRoot/modules/common/widgets/shapes"
              cp -r ${rounded-polygon-qmljs}/. "$outRoot/modules/common/widgets/shapes/"

              # The settings app ships dangling runtime-state symlinks
              # (.active-fork/.active-commit/.active-branch) whose targets
              # are created at runtime. Drop them so the store path is clean.
              find "$outRoot" -xtype l -delete

              runHook postInstall
            '';

            meta = with pkgs.lib; {
              description = "A Material 3 Expressive desktop shell for Hyprland (illogical-impulse fork by P3DROVFX)";
              homepage = "https://github.com/P3DROVFX/ii-p3drovfx";
              license = licenses.gpl3Only;
              platforms = systems;
              mainProgram = "qs";
            };
          });
        });

      homeManagerModules.default = { config, lib, pkgs, ... }: {
        options.ii-p3drovfx = {
          enable = lib.mkEnableOption "the ii-p3drovfx Quickshell desktop shell";

          package = lib.mkOption {
            type = lib.types.package;
            default = self.packages.${pkgs.stdenv.hostPlatform.system}.default;
            defaultText = lib.literalExpression "inputs.ii-p3drovfx.packages.\${system}.default";
            description = "The ii-p3drovfx package to install.";
          };
        };

        config = lib.mkIf config.ii-p3drovfx.enable {
          xdg.configFile."quickshell/ii-p3drovfx".source =
            config.ii-p3drovfx.package + "/lib/ii-p3drovfx";
        };
      };

      formatter = forAllSystems (system: (pkgsFor system).alejandra);
    };
}
