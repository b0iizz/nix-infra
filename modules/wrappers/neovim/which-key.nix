# Which-key (which-key.nvim): a popup with the continuations of a half-typed
# mapping, after 'timeoutlen'. Loaded once the UI is up.
#
#   <Leader>?   the mappings of the current buffer
#
# Icons come from mini.icons (the theme font is a Nerd Font), set up at startup
# because which-key looks for it only once it is loaded.
# Extends `legacyWrappers.neovim` (default.nix) after its own definition.
{ lib, ... }:
{
  perSystem =
    { pkgs, config, ... }:
    {
      legacyWrappers.neovim = lib.mkAfter [
        {
          passthru.settings.plugins.mini-icons = _: {
            package = pkgs.vimPlugins.mini-icons;
            config = ''require("mini.icons").setup()'';
          };
          passthru.settings.plugins.which-key = _: {
            package = pkgs.vimPlugins.which-key-nvim;
            event = "DeferredUIEnter";
            keys = [
              {
                lhs = "<leader>?";
                rhs = lib.generators.mkLuaInline "function() require('which-key').show({ global = false }) end";
                desc = "Buffer mappings";
              }
            ];
            config = ''require("which-key").setup({})'';
          };
        }
      ];

      # The UI event loads the plugin and runs its setup.
      checks.neovim-which-key = pkgs.runCommand "check-neovim-which-key" { } ''
        export HOME=$TMPDIR
        ${lib.getExe config.packages.neovim} --headless \
          -c 'lua assert(not package.loaded["which-key"], "loaded at startup")' \
          -c 'lua assert(_G.MiniIcons, "mini.icons not set up")' \
          -c 'doautocmd User DeferredUIEnter' \
          -c 'lua assert(package.loaded["which-key"] and require("which-key.config").options, "not set up")' \
          -c 'qall!' 2> err || touch failed
        cat err
        [ ! -e failed ] && [ ! -s err ]
        touch $out
      '';
    };
}
