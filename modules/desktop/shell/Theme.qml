// The wrapper's theme (modules/wrappers/theme.nix, in ShellData.theme) as
// typed properties: Theme.base0D, Theme.fontMonospace, Theme.sizePopups,
// Theme.radius, ...
pragma Singleton
import QtQuick
import Quickshell
import ShellData

Singleton {
    readonly property var t: ShellData.theme

    readonly property color base00: "#" + t.colors.base00
    readonly property color base01: "#" + t.colors.base01
    readonly property color base02: "#" + t.colors.base02
    readonly property color base03: "#" + t.colors.base03
    readonly property color base04: "#" + t.colors.base04
    readonly property color base05: "#" + t.colors.base05
    readonly property color base06: "#" + t.colors.base06
    readonly property color base07: "#" + t.colors.base07
    readonly property color base08: "#" + t.colors.base08
    readonly property color base09: "#" + t.colors.base09
    readonly property color base0A: "#" + t.colors.base0A
    readonly property color base0B: "#" + t.colors.base0B
    readonly property color base0C: "#" + t.colors.base0C
    readonly property color base0D: "#" + t.colors.base0D
    readonly property color base0E: "#" + t.colors.base0E
    readonly property color base0F: "#" + t.colors.base0F

    readonly property string fontMonospace: t.fonts.monospace
    readonly property string fontSansSerif: t.fonts.sansSerif
    readonly property string fontSerif: t.fonts.serif
    readonly property string fontEmoji: t.fonts.emoji

    readonly property int sizeApplications: t.sizes.applications
    readonly property int sizeDesktop: t.sizes.desktop
    readonly property int sizePopups: t.sizes.popups
    readonly property int sizeTerminal: t.sizes.terminal

    readonly property real opacityApplications: t.opacity.applications
    readonly property real opacityDesktop: t.opacity.desktop
    readonly property real opacityPopups: t.opacity.popups
    readonly property real opacityTerminal: t.opacity.terminal

    readonly property bool dark: t.polarity === "dark"

    // niri reads the same two (theme.geometry), so popups and windows match
    readonly property int radius: t.geometry.radius
    readonly property int gap: t.geometry.gap
    // the shell's own
    readonly property int pad: 12
    readonly property int barHeight: 32
}
