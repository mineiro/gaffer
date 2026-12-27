{
  description = "Studio lighting daemon, CLI, TUI, GUI, and MCP server for Elgato lights";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
    let
      # The latest release, written by scripts/publish.sh.
      release = builtins.fromJSON (builtins.readFile ./nix/release.json);
      archives = {
        aarch64-darwin = "macos-arm64";
        x86_64-darwin = "macos-x86_64";
        x86_64-linux = "linux-x86_64";
        aarch64-linux = "linux-arm64";
      };
      forEachSystem = nixpkgs.lib.genAttrs (builtins.attrNames archives);
      hasApp = system: release ? app && nixpkgs.lib.hasSuffix "darwin" system;

      gafferAppFor =
        pkgs:
        pkgs.stdenvNoCC.mkDerivation {
          pname = "gaffer-app";
          inherit (release) version;
          src = pkgs.fetchurl {
            url = "https://github.com/mineiro/gaffer/releases/download/v${release.version}/Gaffer-${release.version}.zip";
            sha256 = release.app;
          };
          nativeBuildInputs = [ pkgs.unzip ];
          sourceRoot = ".";
          dontConfigure = true;
          dontBuild = true;
          # Any change would break Apple's signature.
          dontFixup = true;
          installPhase = ''
            runHook preInstall
            mkdir -p $out/Applications
            cp -R Gaffer.app $out/Applications/
            runHook postInstall
          '';
          meta = {
            description = "Native desktop studio lighting desk for Elgato lights";
            homepage = "https://github.com/mineiro/gaffer";
            license = pkgs.lib.licenses.gpl3Plus;
            sourceProvenance = [ pkgs.lib.sourceTypes.binaryNativeCode ];
            platforms = [
              "aarch64-darwin"
              "x86_64-darwin"
            ];
          };
        };

      gafferFor =
        pkgs:
        let
          system = pkgs.stdenv.hostPlatform.system;
          archive = archives.${system};
          isLinux = pkgs.stdenv.hostPlatform.isLinux;
        in
        pkgs.stdenvNoCC.mkDerivation {
          pname = "gaffer";
          inherit (release) version;
          src = pkgs.fetchurl {
            url = "https://github.com/mineiro/gaffer/releases/download/v${release.version}/gaffer-${archive}.tar.gz";
            sha256 = release.sha256.${archive};
          };
          sourceRoot = ".";
          dontConfigure = true;
          dontBuild = true;
          installPhase = ''
            runHook preInstall
            for bin in gafferd gaffer gaffer-tui gaffer-mcp gaffer-sim; do
              install -Dm755 "bin/$bin" "$out/bin/$bin"
            done
            mkdir -p $out/share/doc/gaffer
            cp -r COPYING licenses $out/share/doc/gaffer/
          ''
          + pkgs.lib.optionalString isLinux ''
            install -Dm644 data/gaffer.service.in \
              $out/lib/systemd/user/gaffer.service
            install -Dm644 data/io.mineiro.gaffer.service.in \
              $out/share/dbus-1/services/io.mineiro.gaffer.service
            install -Dm644 data/io.mineiro.gaffer.desktop.in \
              $out/share/applications/io.mineiro.gaffer.desktop
            substituteInPlace \
              $out/lib/systemd/user/gaffer.service \
              $out/share/dbus-1/services/io.mineiro.gaffer.service \
              $out/share/applications/io.mineiro.gaffer.desktop \
              --replace-fail '@BINDIR@' "$out/bin"
            if [ -d icons ]; then
              for sz in 16 32 64 128 256 512; do
                if [ -f "icons/gaffer_''${sz}.png" ]; then
                  install -Dm644 "icons/gaffer_''${sz}.png" \
                    "$out/share/icons/hicolor/''${sz}x''${sz}/apps/gaffer.png"
                fi
              done
            fi
          ''
          + ''
            runHook postInstall
          '';
          meta = {
            description = "Studio lighting daemon, CLI, TUI, and MCP server for Elgato lights";
            homepage = "https://github.com/mineiro/gaffer";
            license = pkgs.lib.licenses.gpl3Plus;
            sourceProvenance = [ pkgs.lib.sourceTypes.binaryNativeCode ];
            platforms = builtins.attrNames archives;
            mainProgram = "gaffer";
          };
        };
    in
    {
      packages = forEachSystem (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        rec {
          gaffer = gafferFor pkgs;
          default = gaffer;
        }
        // nixpkgs.lib.optionalAttrs (hasApp system) { gaffer-app = gafferAppFor pkgs; }
      );

      overlays.default =
        final: prev:
        { gaffer = gafferFor final; }
        // nixpkgs.lib.optionalAttrs (hasApp prev.stdenv.hostPlatform.system) {
          gaffer-app = gafferAppFor final;
        };

      nixosModules = {
        gaffer = import ./nix/module.nix;
        default = self.nixosModules.gaffer;
      };

      checks = forEachSystem (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        nixpkgs.lib.optionalAttrs (system == "x86_64-linux") {
          activation = import ./nix/test.nix { inherit pkgs self; };
        }
      );

      formatter = forEachSystem (system: nixpkgs.legacyPackages.${system}.nixfmt-rfc-style);
    };
}
