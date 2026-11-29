{ fetchFromGitHub }:
let
  owner = "IgneousRed";
  repo = "odin-lint";
  version = "0.7.8";
  rev = "5dfd2b313672ba7d6ad101e0151ae8826781dfd2";
  hash = "sha256-ml/mOm+p+hLbF1CSkB8o7O1GBcO2nPwnXo9IDEhSD0o=";
in {
  inherit owner repo version rev hash;
  src = fetchFromGitHub { inherit owner repo rev hash; };
}
