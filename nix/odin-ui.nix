{ pkgs }:
pkgs.callPackage ./source-package.nix {
  version = "0.2.13";
  src = pkgs.fetchurl {
    url = "https://github.com/IgneousRed/odin-ui/releases/download/v0.2.13/odin_ui-v0.2.13.zip";
    sha256 = "2f22356d1c5c453dc115e4a6a56f419685d24c8501728e8b08242f54fcde035e";
  };
}
