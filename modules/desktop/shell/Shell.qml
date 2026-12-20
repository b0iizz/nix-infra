// The shell's entry point (shell.qml of the tree): the bar, the launcher and
// every overlay the host's modules registered, loaded by file name from
// ShellData.overlays (modules/desktop/shell/quickshell.nix). The pragma names
// the session's icon theme (modules/desktop/session/theme.nix) for the
// launcher's icons, whatever Qt platform theme the unit gets.
//@ pragma IconTheme Adwaita
import Quickshell
import ShellData

ShellRoot {
    Bar {}
    Launcher {}

    Variants {
        model: ShellData.overlays

        LazyLoader {
            required property string modelData

            source: modelData + ".qml"
            active: true
        }
    }
}
