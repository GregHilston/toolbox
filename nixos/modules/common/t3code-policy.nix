{pkgs, ...}: {
  environment.etc."t3code/policy.json".source = import ../../config/t3code-policy.nix pkgs;
}
