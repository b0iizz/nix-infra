# git, wrapped (modules/wrappers/modules.nix): defaults that apply
# to every user, and the state git keeps in the home directory.
#
#   settings   git config options (nested attrs, as in a gitconfig), merged
#              over the defaults below
#
# The defaults are the *system* config, so `programs.git.config` (which NixOS
# writes to /etc/gitconfig) is included after them and wins over them, and a
# user's own config wins over both.
#
# `git config --global` always writes to ~/.config/git/config, a directory that
# is kept across reboots on hosts with `disko-root-impermanence`. (~/.gitconfig
# would have to be a bind-mounted file, which git can't replace when it saves.)
#
# Only bin/git is wrapped, but git-upload-pack, git-receive-pack and
# git-upload-archive are relative links to it, so they run the wrapper too.
#
# `checks.git` runs the wrapper and checks that `.config/git` reaches the persist
# list of prometheus.
{
  self,
  lib,
  config,
  ...
}:
let
  inherit (config) theme;
in
{
  flake.wrappers.git =
    {
      config,
      wlib,
      pkgs,
      ...
    }:
    {
      imports = [
        wlib.modules.default
        self.modules.wrapper.default
      ];

      options.settings = lib.mkOption {
        inherit (pkgs.formats.gitIni { }) type;
        default = { };
      };

      config = {
        package = lib.mkDefault pkgs.git;
        settings = {
          init.defaultBranch = lib.mkDefault "main";
          pull.ff = lib.mkDefault "only";
        };
        constructFiles.gitconfig = {
          relPath = "etc/gitconfig";
          content = ''
            ${lib.generators.toGitINI config.settings}
            [include]
            	path = /etc/gitconfig
          '';
        };
        env.GIT_CONFIG_SYSTEM = config.constructFiles.gitconfig.path;
        runShell = [ ''export GIT_CONFIG_GLOBAL="''${XDG_CONFIG_HOME:-$HOME/.config}/git/config"'' ];
        persist.directories = [ ".config/git" ];
      };
    };

  perSystem =
    { config, pkgs, ... }:
    {

      checks.git =
        let
          git = config.packages.git;
          host = self.nixosConfigurations.prometheus.config;
          # preservation turns the entries into { directory = "/home/<user>/..."; ... }
          persisted = lib.concatMap (u: map (d: d.directory) u.directories) (
            lib.attrValues host.preservation.preserveAt.${host.disko-layouts.impermanence.persistDir}.users
          );
          restyled = (git.wrap { theme.colors.base05 = "123456"; }).configuration.theme.colors;
          failed = lib.runTests {
            testPersist = {
              expr = git.passthru.persist.directories;
              expected = [ ".config/git" ];
            };
            testPersistReachesHost = {
              expr = lib.any (lib.hasSuffix "/.config/git") persisted;
              expected = true;
            };
            testThemeLeaf = {
              expr = [
                restyled.base05
                restyled.base00
              ];
              expected = [
                "123456"
                theme.colors.base00
              ];
            };
          };
        in
        pkgs.runCommand "check-git" { } ''
          ${lib.optionalString (failed != [ ]) ''
            echo ${lib.escapeShellArg (builtins.toJSON failed)} >&2
            exit 1
          ''}
          export HOME=$TMPDIR
          unset XDG_CONFIG_HOME
          # on hosts persistence creates it; git does not
          mkdir -p "$HOME/.config/git"
          git=${lib.getExe git}
          $git --version
          [ "$($git config init.defaultBranch)" = main ]
          $git config --global user.name tester
          grep -q tester "$HOME/.config/git/config"
          touch $out
        '';
    };
}
