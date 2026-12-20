# The launcher, part of the `desktop` aspect: Launcher.qml is one of the
# shell's own files (modules/desktop/shell/quickshell.nix), opened with
# Mod+Space. It lists the desktop entries and `desktop.launcher.entries`, and
# runs the applications that want a terminal with `xdg-terminal-exec`; the
# terminal's role (alacritty) picks the terminal.
{ self, ... }:
{
  flake.modules.nixos.desktop = {
    key = "modules/desktop/launcher/launcher.nix";

    wrappers.niri.settings.binds."Mod+Space" = self.lib.niriSpawn "Launcher" (
      self.lib.quickshellIpc "launcher" "toggle"
    );
    xdg.terminal-exec.enable = true;
  };

  perSystem.desktopTests.testTerminal = h: {
    expr = {
      shell = h.shell.xdg.terminal-exec.enable;
      alacritty = h.full.xdg.terminal-exec.settings.default;
      data = (h.quickshell h.full).data ? terminal;
      bind = (h.niri h.shell).binds."Mod+Space" null;
    };
    expected = {
      shell = true;
      alacritty = [ "Alacritty.desktop" ];
      data = false;
      bind = self.lib.niriSpawn "Launcher" (self.lib.quickshellIpc "launcher" "toggle") null;
    };
  };
}
