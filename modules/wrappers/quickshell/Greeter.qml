// Login screen for greetd. It runs as an ordinary fullscreen window inside a
// kiosk compositor (cage), asks greetd to authenticate the chosen user and
// starts `ShellData.session` once that worked. What it shows is the AuthView
// of the lock screen.
//
// With a fingerprint reader greetd's PAM stack asks for the password first and
// the reader second (modules/wrappers/quickshell/greeter.nix): an empty answer
// moves on to the reader.
import QtQuick
import Quickshell
import Quickshell.Services.Greetd
import ShellData

FloatingWindow {
    id: window

    property string user: ShellData.users[0] ?? ""
    property string message: ""
    property bool isError: false
    property bool failed: false
    property bool inputEnabled: false
    property bool echo: false

    function begin(name) {
        restart.stop();
        user = name;
        message = "";
        isError = false;
        inputEnabled = false;
        Greetd.cancelSession();
        Greetd.createSession(name);
    }

    visible: true
    color: Theme.base00
    Component.onCompleted: begin(user)

    Connections {
        target: Greetd

        function onAuthMessage(text, error, responseRequired, echoResponse) {
            window.message = text;
            window.isError = error;
            window.echo = echoResponse;
            window.inputEnabled = responseRequired;
        }

        function onAuthFailure(text) {
            window.failed = true;
            window.inputEnabled = false;
            // not at once: a PAM error that returns immediately would spin
            restart.start();
        }

        function onReadyToLaunch() {
            Greetd.launch(ShellData.session, ["XDG_SESSION_TYPE=wayland"]);
        }
    }

    Timer {
        id: restart

        interval: 1000
        onTriggered: window.begin(window.user)
    }

    // cage stretches this one window over all screens; each screen gets the
    // whole view, as on the lock screen, instead of a form across the gap.
    // The last form created takes the keyboard (AuthForm), like one
    // lock-screen surface does.
    Repeater {
        model: Quickshell.screens

        AuthView {
            required property ShellScreen modelData

            // cage lays the screens out from (0, 0), the window's corner
            x: modelData.x
            y: modelData.y
            width: modelData.width
            height: modelData.height
            wallpaper: ShellData.wallpaper ? "file://" + ShellData.wallpaper.saved + "/" + window.user : ""
            fallback: ShellData.wallpaper?.default ? "file://" + ShellData.wallpaper.default : ""
            users: ShellData.users
            user: window.user
            message: (window.failed ? "Login failed. " : "") + window.message
            isError: window.isError || window.failed
            echo: window.echo
            inputEnabled: window.inputEnabled
            hint: ShellData.fingerprint ? "Password, or press Enter and use the fingerprint reader" : ""
            onSubmitted: text => {
                window.failed = false;
                Greetd.respond(text);
            }
            onUserChosen: name => {
                window.failed = false;
                window.begin(name);
            }
        }
    }
}
