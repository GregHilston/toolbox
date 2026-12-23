# T3 Code's machine-wide settings, checked: T3 won't start on a bad file.
pkgs:
pkgs.runCommand "t3code-policy.json" {} ''
  export HOME=$TMPDIR
  ${pkgs.t3code.override {enableCodex = false;}}/bin/t3 policy check ${./t3code-policy.json}
  cp ${./t3code-policy.json} $out
''
