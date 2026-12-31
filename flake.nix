{
  description = "Studio lighting daemon, CLI, TUI, GUI, and MCP server for Elgato lights";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
    let
      # Preview follows each alpha, beta, RC and final. Stable advances only on finals.
      stable = builtins.fromJSON (builtins.readFile ./nix/release.json);
      preview = builtins.fromJSON (builtins.readFile ./nix/preview.json);
      archives = {
        aarch64-darwin = "macos-arm64";
        x86_64-darwin = "macos-x86_64";
        x86_64-linux = "linux-x86_64";
        aarch64-linux = "linux-arm64";
      };
      # Nixpkgs 26.11 dropped Intel Macs. Keep their archive available to
      # overlays and input overrides using a nixpkgs that still supports them.
      forEachSystem = nixpkgs.lib.genAttrs (
        builtins.filter (system: builtins.elem system nixpkgs.lib.systems.flakeExposed) (
          builtins.attrNames archives
        )
      );
      gafferAppFor =
        pkgs: pname: release:
        pkgs.stdenvNoCC.mkDerivation {
          inherit pname;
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
        pkgs: pname: release:
        let
          system = pkgs.stdenv.hostPlatform.system;
          archive = archives.${system};
          isLinux = pkgs.stdenv.hostPlatform.isLinux;
        in
        pkgs.stdenvNoCC.mkDerivation {
          inherit pname;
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
            substituteInPlace \
              $out/lib/systemd/user/gaffer.service \
              $out/share/dbus-1/services/io.mineiro.gaffer.service \
              --replace-fail '@BINDIR@' "$out/bin"
            # The Linux GUI archive supplies the launcher and icons with gaffer-gui.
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
      packagesFor =
        pkgs: system:
        {
          gaffer = gafferFor pkgs "gaffer" stable;
          gaffer-preview = gafferFor pkgs "gaffer-preview" preview;
        }
        // nixpkgs.lib.optionalAttrs (nixpkgs.lib.hasSuffix "darwin" system) {
          gaffer-app = gafferAppFor pkgs "gaffer-app" stable;
          gaffer-app-preview = gafferAppFor pkgs "gaffer-app-preview" preview;
        };
    in
    {
      packages = forEachSystem (
        system:
        let
          packages = packagesFor nixpkgs.legacyPackages.${system} system;
        in
        packages // { default = packages.gaffer; }
      );

      overlays.default = final: prev: packagesFor final prev.stdenv.hostPlatform.system;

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
