# Git changes in the sign column (gitsigns.nvim), loaded when a buffer is read:
#
#   ]c [c           next / previous hunk (ä c / ö c on the German layout)
#   <Leader>hs hr   stage / reset the hunk (also on a visual selection)
#   <Leader>hp      preview the hunk
#   <Leader>hb      blame the line
#   <Leader>hd      diff the file against the index
#
# It runs `git`, which the wrapper appends to PATH (runtimeDeps).
# Extends `legacyWrappers.neovim` (default.nix) after its own definition.
{ lib, ... }:
let
  inherit (lib.generators) mkLuaInline;

  gs = fn: mkLuaInline "function() require('gitsigns').${fn} end";
  key = lhs: fn: desc: {
    inherit lhs desc;
    rhs = gs fn;
  };
in
{
  perSystem =
    { pkgs, config, ... }:
    {
      legacyWrappers.neovim = lib.mkAfter [
        {
          passthru.settings.plugins.gitsigns = _: {
            package = pkgs.vimPlugins.gitsigns-nvim.overrideAttrs (old: {
              runtimeDeps = (old.runtimeDeps or [ ]) ++ [ pkgs.git ];
            });
            event = [
              "BufReadPre"
              "BufNewFile"
            ];
            keys = [
              (key "]c" "nav_hunk('next')" "Next hunk")
              (key "[c" "nav_hunk('prev')" "Previous hunk")
              (key "<leader>hs" "stage_hunk()" "Stage hunk")
              (key "<leader>hr" "reset_hunk()" "Reset hunk")
              (key "<leader>hp" "preview_hunk()" "Preview hunk")
              (key "<leader>hb" "blame_line()" "Blame line")
              (key "<leader>hd" "diffthis()" "Diff against the index")
            ];
            config = ''require("gitsigns").setup({})'';
          };
        }
      ];

      # Reading a buffer loads the plugin and runs its setup.
      checks.neovim-gitsigns = pkgs.runCommand "check-neovim-gitsigns" { } ''
        export HOME=$TMPDIR
        ${lib.getExe config.packages.neovim} --headless \
          -c 'lua assert(not package.loaded.gitsigns, "loaded at startup")' \
          -c 'doautocmd BufReadPre' \
          -c 'lua assert(package.loaded.gitsigns and require("gitsigns.config").config, "not set up")' \
          -c 'qall!' 2> err || touch failed
        cat err
        [ ! -e failed ] && [ ! -s err ]
        touch $out
      '';
    };
}
