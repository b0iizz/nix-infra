{ withInputs, ... }:
withInputs
  {
    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  }
  (
    {
      inputs,
      ...
    }:
    {
      imports = [
        inputs.treefmt-nix.flakeModule
      ];

      perSystem =
        { pkgs, ... }:
        {
          treefmt = {
            projectRootFile = "flake.nix";
            programs = {
              prettier.enable = true;
              ruff-format.enable = true;
              shfmt.enable = true;
              taplo.enable = true;
              nixfmt = {
                enable = pkgs.lib.meta.availableOn pkgs.stdenv.buildPlatform pkgs.nixfmt.compiler;
                package = pkgs.nixfmt;
              };
            };
            settings = {
              formatter.qmlformat = {
                command = "${pkgs.kdePackages.qtdeclarative}/bin/qmlformat";
                options = [ "-i" ];
                includes = [ "*.qml" ];
              };
              on-unmatched = "fatal";
              global.excludes = [
                "*.jpg"
                "*.png"
                "LICENSE"
                "*.pub"
                "*.age"
                "**/.gitkeep"
                "*.hmac"
                # data and tools for thebeast, installed by tools/thebeast-sync/install.sh
                "tools/thebeast-sync/*.txt"
                "tools/thebeast-sync/*.tsv"
                "tools/thebeast-sync/*.py"
                "tools/thebeast-sync/atlas-sync"
              ];
            };
          };
        };
    }
  )
