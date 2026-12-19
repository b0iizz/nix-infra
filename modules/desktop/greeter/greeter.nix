# The login screen: the shell's own tree (modules/desktop/shell)
# started at its second entry point, Greeter.qml, run by greetd inside cage (a
# kiosk compositor, so the greeter is a plain fullscreen window; patched for
# tap-to-click). It authenticates through greetd and then runs the session
# command. Besides what the shell has in ShellData (theme, `fingerprint`,
# `wallpaper`), it reads:
#
#   ShellData.users    names to offer: the host's normal users
#   ShellData.session  argv greetd runs as the user once they are in:
#                      `niri-session` of the wrapped niri
#                      (`programs.niri.package`), so logging in starts niri
#                      with its config, no session file involved
#
# cage takes no scale, so the role sets the scales of `wrappers.niri.settings.outputs` through wlr-randr
# before the greeter starts, for the same size as in the session.
#
# The screen is the lock screen's: Greeter.qml uses AuthView and AuthForm
# (modules/desktop/auth/) from the same tree.
{ self, lib, ... }:
{
  # Opt-in per host (`roles = [ "greeter" ]`), brings the `desktop` aspect.
  flake.modules.nixos.greeter =
    { config, pkgs, ... }:
    let
      # cage never turns tap-to-click on, the other compositors do (cage-tap.patch)
      cage = pkgs.cage.overrideAttrs (old: {
        patches = (old.patches or [ ]) ++ [ ./cage-tap.patch ];
        buildInputs = old.buildInputs ++ [ pkgs.libinput ];
      });
      # nothing in `desktop.data` may be called users or session: the lists would merge
      users = lib.attrNames (lib.filterAttrs (_: u: u.isNormalUser) config.users.users);
      session = [ (lib.getExe' config.programs.niri.package "niri-session") ];
      greeter = config.wrappers.quickshell.wrapper.wrap (
        { config, ... }:
        {
          flags."--path" = lib.mkForce "${config.configDir}/Greeter.qml";
          info = { inherit users session; };
        }
      );
      scaled = lib.filterAttrs (_: o: o ? scale) (config.wrappers.niri.settings.outputs or { });
      # ponytail: set once at start, a screen plugged in at the login screen keeps cage's guess
      scale = pkgs.writeShellApplication {
        name = "greeter-scale";
        runtimeInputs = [ pkgs.wlr-randr ];
        # `|| true`: a configured screen may be unplugged, the greeter must start anyway
        text = ''
          ${
            lib.concatStrings (
              lib.mapAttrsToList (
                n: o: "wlr-randr --output ${lib.escapeShellArg n} --scale ${builtins.toJSON o.scale} || true\n"
              ) scaled
            )
          }exec "$@"
        '';
      };
    in
    {
      imports = [ self.modules.nixos.desktop ];

      # greetd's stack is `auth substack login`, with the reader first. Swap
      # the substack for one of our own that has the password first, so that
      # the password prompt is there at once (the reason is in
      # modules/desktop/auth/polkit.nix). `login`, the console's, stays as it is.
      security.pam.services.quickshell-greeter-auth.rules.auth.fprintd.order =
        config.security.pam.services.quickshell-greeter-auth.rules.auth.unix.order + 10;
      security.pam.services.greetd.rules.auth.login.modulePath = lib.mkForce "quickshell-greeter-auth";
      # unlock the keyring with the login password, as `login` does
      # ponytail: a fingerprint login gives no password, so the keyring stays locked until it asks
      security.pam.services.quickshell-greeter-auth.enableGnomeKeyring =
        config.services.gnome.gnome-keyring.enable;

      services.greetd = {
        enable = true;
        settings.default_session = {
          user = "greeter";
          # -d: no title bar; cage asks clients to draw their own otherwise
          command = "${lib.getExe cage} -d -s -- ${
            lib.optionalString (scaled != { }) "${lib.getExe scale} "
          }${lib.getExe greeter}";
        };
      };
    };
}
