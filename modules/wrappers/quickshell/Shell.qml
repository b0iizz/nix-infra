// The shell's entry point (shell.qml of the tree): the bar, the launcher and
// every overlay the host's modules registered, loaded by file name from
// ShellData.overlays (modules/wrappers/quickshell/default.nix).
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
