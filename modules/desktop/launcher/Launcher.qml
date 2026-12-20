// Launcher: `quickshell ipc call launcher toggle` opens it, typing filters,
// Up/Down select, Enter runs, Escape or a click next to it closes. Its frame
// is the menus' (Menu.qml, modules/desktop/shell).
//
// It offers every desktop entry on the system (XDG_DATA_DIRS), so programs
// need not register anything, plus `desktop.launcher.entries` for what has no
// .desktop file (the power actions, for one). Entries that want a terminal
// are started with `xdg-terminal-exec` (Quickshell doesn't start one for
// them), which runs the terminal the terminal's role sets.
//
// Typing a formula (`2 * (3 + 4)`, `sqrt(2) ^ 10`) adds its result on top;
// Enter copies it. Rows show the application's icon (the icon theme is
// Shell.qml's pragma), or a tile with the first letter.
import QtQuick
import Quickshell
import Quickshell.Widgets
import ShellData

Menu {
    id: root

    readonly property int maxRows: 10

    // sorted once and again only when the applications change, not per key
    readonly property var all: entries()

    target: "launcher"
    menuWidth: 480

    // Arithmetic: + - * / % ^ (or **), parentheses, pi, e and the functions
    // below, as a number, or undefined for anything else so that the search
    // for an application is never taken for a sum. A lone number isn't one.
    function calc(text) {
        const tokens = text.toLowerCase().replace(/\*\*/g, "^").match(/(?:\d+\.?\d*|\.\d+)(?:e[+-]?\d+)?|[a-z]+|\S/g) ?? [];
        if (tokens.length < 2)
            return undefined;
        const fns = {
            sqrt: Math.sqrt,
            cbrt: Math.cbrt,
            sin: Math.sin,
            cos: Math.cos,
            tan: Math.tan,
            ln: Math.log,
            log: Math.log10,
            exp: Math.exp,
            abs: Math.abs,
            floor: Math.floor,
            ceil: Math.ceil,
            round: Math.round
        };
        const consts = {
            pi: Math.PI,
            e: Math.E
        };
        let i = 0;
        const fail = () => {
            throw new Error("not a formula");
        };
        const eat = t => {
            if (tokens[i] !== t)
                return false;
            i++;
            return true;
        };
        const expect = t => eat(t) || fail();
        const atom = () => {
            const t = tokens[i++];
            if (t === undefined)
                fail();
            if (/^[\d.]/.test(t))
                return parseFloat(t);
            if (t === "(") {
                const v = expr();
                expect(")");
                return v;
            }
            if (consts.hasOwnProperty(t))
                return consts[t];
            if (fns.hasOwnProperty(t)) {
                expect("(");
                const v = expr();
                expect(")");
                return fns[t](v);
            }
            return fail();
        };
        // the exponent binds to the right and takes a sign: 2 ^ -1, 2 ^ 3 ^ 2
        const power = () => {
            const base = atom();
            return eat("^") ? Math.pow(base, unary()) : base;
        };
        const unary = () => eat("-") ? -unary() : eat("+") ? unary() : power();
        const term = () => {
            let v = unary();
            for (; ; ) {
                if (eat("*"))
                    v *= unary();
                else if (eat("/"))
                    v /= unary();
                else if (eat("%"))
                    v %= unary();
                else
                    return v;
            }
        };
        const expr = () => {
            let v = term();
            for (; ; ) {
                if (eat("+"))
                    v += term();
                else if (eat("-"))
                    v -= term();
                else
                    return v;
            }
        };
        try {
            const v = expr();
            // toPrecision hides the float noise: 0.1 + 0.2
            return i === tokens.length && isFinite(v) ? Number(v.toPrecision(12)) : undefined;
        } catch (e) {
            return undefined;
        }
    }

    function entries() {
        const apps = DesktopEntries.applications.values.filter(e => !e.noDisplay).map(e => ({
                    name: e.name,
                    icon: e.icon,
                    search: [e.name, e.genericName, ...e.keywords].join(" ").toLowerCase(),
                    run: () => e.runInTerminal ? Quickshell.execDetached({
                            command: ["xdg-terminal-exec", ...e.command],
                            workingDirectory: e.workingDirectory
                        }) : e.execute()
                }));
        const extra = ShellData.launcherEntries.map(e => ({
                    name: e.name,
                    search: e.name.toLowerCase(),
                    confirm: e.confirm ?? false,
                    run: () => Quickshell.execDetached(e.exec)
                }));
        return extra.concat(apps).sort((a, b) => a.name.localeCompare(b.name));
    }

    Item {
        id: list

        property int current: 0
        // the entry that asked for a second Enter
        property string armed: ""
        readonly property var matches: {
            const q = input.text.toLowerCase();
            const found = root.all.filter(e => e.search.includes(q));
            const value = root.calc(input.text);
            const sum = value === undefined ? [] : [
                {
                    name: "= " + value,
                    result: true,
                    run: () => Quickshell.clipboardText = String(value)
                }
            ];
            return sum.concat(found).slice(0, root.maxRows);
        }

        function run() {
            if (matches.length === 0)
                return;
            const m = matches[Math.min(current, matches.length - 1)];
            if (m.confirm && armed !== m.name) {
                armed = m.name;
                return;
            }
            m.run();
            root.shown = false;
        }

        implicitHeight: column.implicitHeight

        Column {
            id: column

            width: parent.width
            spacing: 4

            // a box, so that it looks like something to type into
            Rectangle {
                width: parent.width
                height: input.implicitHeight + 16
                radius: Theme.radius / 2
                color: Theme.base01

                TextInput {
                    id: input

                    anchors.fill: parent
                    anchors.margins: 8
                    focus: true
                    color: Theme.base05
                    font.family: Theme.fontSansSerif
                    font.pointSize: Theme.sizePopups
                    onTextChanged: {
                        list.current = 0;
                        list.armed = "";
                    }
                    Keys.onReturnPressed: list.run()
                    Keys.onDownPressed: {
                        list.current = Math.min(list.current + 1, list.matches.length - 1);
                        list.armed = "";
                    }
                    Keys.onUpPressed: {
                        list.current = Math.max(list.current - 1, 0);
                        list.armed = "";
                    }
                }
            }

            Repeater {
                model: list.matches

                Rectangle {
                    id: row

                    required property var modelData
                    required property int index
                    readonly property bool selected: index === list.current

                    readonly property string icon: modelData.icon ? Quickshell.iconPath(modelData.icon, true) : ""

                    width: column.width
                    height: Math.max(label.implicitHeight, 24) + 12
                    radius: Theme.radius / 2
                    color: selected ? Theme.base02 : "transparent"

                    // the application's icon, or its first letter on a tile
                    IconImage {
                        id: image

                        anchors.verticalCenter: parent.verticalCenter
                        x: 8
                        implicitSize: 24
                        visible: row.icon !== ""
                        source: row.icon
                    }

                    Rectangle {
                        anchors.fill: image
                        visible: row.icon === ""
                        radius: Theme.radius / 2
                        color: Theme.base01

                        Text {
                            anchors.centerIn: parent
                            text: row.modelData.result ? "=" : row.modelData.name.charAt(0).toUpperCase()
                            color: Theme.base04
                            font.family: Theme.fontSansSerif
                            font.pointSize: Theme.sizePopups
                        }
                    }

                    Text {
                        id: label

                        anchors.verticalCenter: parent.verticalCenter
                        x: image.x + image.width + 10
                        width: parent.width - x - 8
                        elide: Text.ElideRight
                        text: row.selected && row.modelData.name === list.armed ? row.modelData.name + ": Enter again" : row.modelData.name
                        color: row.selected ? Theme.base0D : Theme.base05
                        font.family: row.modelData.result ? Theme.fontMonospace : Theme.fontSansSerif
                        font.pointSize: Theme.sizePopups
                    }
                }
            }
        }
    }
}
