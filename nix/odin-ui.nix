{ pkgs, source }:
pkgs.callPackage "${source}/nix/source-package.nix" {
  version = "0.2.15";
  src = pkgs.fetchurl {
    url = "https://github.com/IgneousRed/odin-ui/releases/download/v0.2.15/odin_ui-v0.2.15.zip";
    sha256 = "21bf8f5a8d44451bb7dfe01ca3412cc708b1224d8ad97d99762c470c324e5802";
  };
}
