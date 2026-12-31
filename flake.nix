{
  description = "Drop BlueZ LE bonds the peer no longer holds and re-pair on its sync button";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

  outputs =
    { self, nixpkgs }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
      pkgbuildVersion = builtins.head (
        builtins.match ".*\npkgver=([^\n]+)\n.*" (builtins.readFile ./packaging/PKGBUILD)
      );
      bt-stale-bond-guard =
        {
          lib,
          stdenvNoCC,
          glib,
          gobject-introspection,
          libnotify,
          python3,
          wrapGAppsNoGuiHook,
        }:
        stdenvNoCC.mkDerivation {
          pname = "bt-stale-bond-guard";
          version = pkgbuildVersion;

          src = lib.fileset.toSource {
            root = ./.;
            fileset = lib.fileset.unions [
              ./bt-stale-bond-guard
              ./dist
              ./README.md
              ./LICENSE
            ];
          };

          strictDeps = true;
          nativeBuildInputs = [
            gobject-introspection
            wrapGAppsNoGuiHook
          ];
          buildInputs = [
            glib
            (python3.withPackages (ps: [ ps.pygobject3 ]))
          ];

          postPatch = ''
            substituteInPlace dist/bt-stale-bond-guard.service \
              --replace-fail /usr/bin/bt-stale-bond-guard $out/bin/bt-stale-bond-guard
          '';

          installPhase = ''
            runHook preInstall
            install -Dm755 -t $out/libexec/bt-stale-bond-guard bt-stale-bond-guard
            install -Dm644 -t $out/lib/systemd/user dist/*.service
            install -Dm644 -t $out/lib/systemd/user-preset dist/*.preset
            install -Dm644 README.md $out/share/doc/bt-stale-bond-guard/README.md
            install -Dm644 LICENSE $out/share/licenses/bt-stale-bond-guard/LICENSE
            runHook postInstall
          '';

          dontWrapGApps = true;
          preFixup = ''
            makeWrapper $out/libexec/bt-stale-bond-guard/bt-stale-bond-guard $out/bin/bt-stale-bond-guard \
              "''${gappsWrapperArgs[@]}" \
              --suffix PATH : ${lib.makeBinPath [ libnotify ]}
          '';

          doInstallCheck = stdenvNoCC.buildPlatform.canExecute stdenvNoCC.hostPlatform;
          installCheckPhase = ''
            runHook preInstallCheck
            env -i $out/bin/bt-stale-bond-guard --help | grep -F "usage: bt-stale-bond-guard"
            runHook postInstallCheck
          '';

          meta = {
            description = "Drop BlueZ LE bonds the peer no longer holds and re-pair on its sync button";
            homepage = "https://github.com/MasonRhodesDev/bt-stale-bond-guard";
            license = lib.licenses.mit;
            mainProgram = "bt-stale-bond-guard";
            platforms = lib.platforms.linux;
          };
        };
    in
    {
      overlays.default = final: _prev: {
        bt-stale-bond-guard = final.callPackage bt-stale-bond-guard { };
      };

      packages = forAllSystems (pkgs: {
        bt-stale-bond-guard = pkgs.callPackage bt-stale-bond-guard { };
        default = self.packages.${pkgs.stdenv.hostPlatform.system}.bt-stale-bond-guard;
      });

      checks = forAllSystems (pkgs: {
        bt-stale-bond-guard = self.packages.${pkgs.stdenv.hostPlatform.system}.bt-stale-bond-guard;
        lint =
          pkgs.runCommand "bt-stale-bond-guard-lint"
            {
              nativeBuildInputs = [
                pkgs.python3
                pkgs.ruff
              ];
            }
            ''
              export PYTHONPYCACHEPREFIX=$TMPDIR/pycache
              python -m py_compile ${./bt-stale-bond-guard}
              ruff check --no-cache --select E,F,W --line-length 120 ${./bt-stale-bond-guard}
              touch $out
            '';
      });

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          inputsFrom = [ self.packages.${pkgs.stdenv.hostPlatform.system}.bt-stale-bond-guard ];
          packages = [
            pkgs.libnotify
            pkgs.ruff
          ];
        };
      });

      formatter = forAllSystems (pkgs: pkgs.nixfmt);
    };
}
