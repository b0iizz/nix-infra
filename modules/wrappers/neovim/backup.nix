# Backup and undo files in one place: ~/.local/state/nvim/{backup,undo}, which
# default.nix already persists (`.local/state/nvim`). Without this, 'backupdir'
# starts with "." and the backups land next to the files, in the repo.
#
#   backup   the previous version of a file, kept on every write
#   undo     the undo tree survives closing the file
#
# The trailing // makes the file name the full path, so same-named files from
# different directories don't collide. Nothing is ever deleted: prune the
# directories by hand when they grow.
# Extends `legacyWrappers.neovim` (default.nix) after its own definition.
{ lib, ... }:
{
  perSystem =
    { pkgs, config, ... }:
    {
      legacyWrappers.neovim = lib.mkAfter [
        {
          passthru.settings.init = old: ''
            ${old}
            local state = vim.fn.stdpath("state")
            vim.o.backup = true
            vim.o.backupdir = state .. "/backup//"
            vim.o.undofile = true
            vim.o.undodir = state .. "/undo//"
            for _, dir in ipairs({ vim.o.backupdir, vim.o.undodir }) do
              vim.fn.mkdir((dir:gsub("//$", "")), "p", "0700")
            end
          '';
        }
      ];

      # (backupskip normally exempts $TMPDIR.) A write leaves a backup and an undo file under the state directory.
      checks.neovim-backup = pkgs.runCommand "check-neovim-backup" { } ''
        export HOME=$TMPDIR XDG_STATE_HOME=$TMPDIR/state
        echo one > $TMPDIR/f
        ${lib.getExe config.packages.neovim} --headless $TMPDIR/f \
          -c 'set backupskip=' -c 'normal Atwo' -c 'silent write' -c 'normal Athree' -c 'silent write' -c 'qall!' 2> err || touch failed
        cat err
        [ ! -e failed ] && [ ! -s err ]
        [ -n "$(ls $XDG_STATE_HOME/nvim/backup)" ]
        [ -n "$(ls $XDG_STATE_HOME/nvim/undo)" ]
        [ ! -e $TMPDIR/f~ ]
        touch $out
      '';
    };
}
