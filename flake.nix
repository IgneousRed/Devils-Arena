{
  description = "Locked development tools for Devil's Arena";
  inputs = {
    nix-deps.url = "github:IgneousRed/nix-deps/0d2b4c7d450a71fed63451317389c0278f60bd01";
    nixpkgs.follows = "nix-deps/nixpkgs";
    odin-lint = { url = "github:IgneousRed/odin-lint/7f25135cc9c686f70200f26e63a104dd25ff836b"; flake = false; };
    odin-fuzz = { url = "github:IgneousRed/odin-fuzz/3dcac262fd40b90ff08cc287472c6eab8d379311"; flake = false; };
    odin-ui = { url = "github:IgneousRed/odin-ui/cf938c1af20c3f38e508967b8297ca851b430cbb"; flake = false; };
  };

  outputs = { nixpkgs, nix-deps, odin-lint, odin-fuzz, odin-ui, ... }:
    let
      systems = [ "aarch64-darwin" "x86_64-linux" ];
      projects = nixpkgs.lib.genAttrs systems (system:
        let
          pkgs = nix-deps.lib.pkgs.${system};
          inherit (pkgs) lib;
          toolchain = nix-deps.lib.toolchain.${system};
          inherit (toolchain) odin llvmPackages python git raylib;
          lintLock = lib.importJSON ./odin-lint.lock.json;
          odinLint = assert lintLock.revision == odin-lint.rev;
            pkgs.callPackage "${odin-lint}/nix/package.nix" {
              inherit odin;
              stdenv = if system == "aarch64-darwin" then llvmPackages.stdenv else pkgs.stdenv;
              src = odin-lint; version = "0.8.1"; revision = odin-lint.rev;
            };
          odinFuzz = pkgs.callPackage "${odin-fuzz}/nix/package.nix" {
            inherit odin llvmPackages;
            python3 = python;
            src = odin-fuzz; version = "0.7.1"; patches = [];
          };
          odinUi = import ./nix/odin-ui.nix { inherit pkgs; source = odin-ui; };
          nodejs = pkgs.nodejs_26;
          emscripten = pkgs.callPackage "${odin-ui}/nix/emscripten.nix" { inherit nodejs; python3 = python; };
          webRaylib = pkgs.callPackage "${odin-ui}/nix/web-raylib.nix" { inherit emscripten nodejs raylib; };
          browser = pkgs.callPackage "${odin-ui}/nix/browser-toolchain.nix" { inherit nodejs; };
          maintenance = [ nix-deps.packages.${system}.check-deps nix-deps.packages.${system}.check-publication ];
          variables = {
            ODIN = "${odin}/bin/odin";
            ODIN_ROOT = "${odin}/share";
            ODIN_UI_SOURCE = "${odinUi}";
            EMCC = "${emscripten}/bin/emcc";
            NODE = "${nodejs}/bin/node";
            EM_FROZEN_CACHE = "1";
            RAYLIB_WEB_LIB = "${webRaylib}/lib/libraylib.web.a";
            RAYLIB_WEB_LICENSE = "${webRaylib}/share/licenses/raylib/LICENSE";
          } // lib.optionalAttrs (system == "aarch64-darwin") browser.environment;
          fuzzVariables = {
            ODIN = "${odin}/bin/odin";
            ODIN_ROOT = "${odin}/share";
            ODIN_UI_SOURCE = "${odinUi}";
            ODIN_FUZZ = "${odinFuzz}/bin/odin-fuzz";
            ODIN_FUZZ_SCANNER = "${odinFuzz}/libexec/odin-fuzz-scan";
            FUZZ_ODIN = "${odin}/bin/odin";
            FUZZ_ODIN_ROOT = "${odin}/share";
          };
          unset = [ "EMSDK" "EMSDK_NODE" "EMSDK_PYTHON" "EM_CONFIG" "EM_LLVM_ROOT"
            "EM_BINARYEN_ROOT" "EM_CACHE" "ODIN_LINT_CACHE" "DEV_POOL_ROOT"
            "ODIN_FUZZ" "ODIN_FUZZ_SCANNER" "FUZZ_ODIN" "FUZZ_ODIN_ROOT" ]
            ++ lib.optionals (system != "aarch64-darwin") [ "PLAYWRIGHT_MODULE" "PLAYWRIGHT_PACKAGE"
              "PLAYWRIGHT_NODE_MODULES" "PLAYWRIGHT_BROWSERS_PATH" "PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD"
              "CHROMIUM_BIN" "WEBKIT_BIN" ];
          manifest = pkgs.writeTextDir "share/project-environment.json" (builtins.toJSON {
            schema = 1; inherit variables unset;
          });
          fuzzManifest = pkgs.writeTextDir "share/project-environment.json" (builtins.toJSON {
            schema = 1; variables = fuzzVariables;
            unset = lib.subtractLists (builtins.attrNames fuzzVariables) (unset ++ builtins.attrNames variables);
          });
          commonTools = maintenance ++ [ python git pkgs.gnumake pkgs.bash pkgs.coreutils pkgs.curl ];
          mkEnvironment = name: metadata: paths: pkgs.buildEnv {
            inherit name;
            paths = commonTools ++ paths ++ [ metadata ];
            pathsToLink = [ "/bin" ];
            postBuild = ''
              mkdir -p "$out/share"
              ln -s ${metadata}/share/project-environment.json "$out/share/project-environment.json"
            '';
          };
          environment = mkEnvironment "devils-arena-dev-environment" manifest
            ([ odin llvmPackages.clang llvmPackages.llvm emscripten nodejs odinLint ]
              ++ lib.optionals (system == "aarch64-darwin") [ browser.playwright browser.browsers ]);
          fuzzEnvironment = mkEnvironment "devils-arena-fuzz-environment" fuzzManifest
            [ odin llvmPackages.clang llvmPackages.llvm odinFuzz ];
        in {
          inherit environment fuzzEnvironment;
          # Metadata-only identity comparison before any realization.
          identities = { inherit odin odinLint odinUi emscripten webRaylib nodejs python git; }
            // lib.optionalAttrs (system == "aarch64-darwin") { inherit odinFuzz; inherit (browser) playwright browsers; };
          shell = pkgs.mkShell {
            packages = [ environment ];
            shellHook = lib.concatStringsSep "\n" (
              map (name: "unset ${name}") unset
              ++ lib.mapAttrsToList (name: value: "export ${name}=${lib.escapeShellArg value}") variables
              ++ [ "export PROJECT_ROOT=\"$PWD\"" "export PROJECT_NIX_ENVIRONMENT=${environment}"
                "python3 tool/prepare_dependencies.py" ]);
          };
        });
    in {
      lib.identities = nixpkgs.lib.mapAttrs (_: project: project.identities) projects;
      packages = nixpkgs.lib.mapAttrs (system: project:
        { dev-environment = project.environment; }
        // nixpkgs.lib.optionalAttrs (system == "aarch64-darwin") { fuzz-environment = project.fuzzEnvironment; }) projects;
      devShells = nixpkgs.lib.mapAttrs (_: project: { default = project.shell; }) projects;
    };
}
