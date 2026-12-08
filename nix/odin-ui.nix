{ pkgs, source }:
pkgs.callPackage "${source}/nix/source-package.nix" {
  version = "0.2.16";
  src = pkgs.fetchurl {
    url = "https://github.com/IgneousRed/odin-ui/releases/download/v0.2.16/odin_ui-v0.2.16.zip";
    sha256 = "dce67b2bb676f8e51682b6c5e5da89e69e02721d6d8d42a37dd31701b6c1e2cb";
  };
}
