// Login screen for greetd. It runs as an ordinary fullscreen window inside a
// kiosk compositor (cage), asks greetd to authenticate the chosen user and
// starts `ShellData.session` once that worked. What it shows is the AuthView
// of the lock screen.
//
// greetd runs one PAM conversation, which asks for the password first and the
// reader second (modules/desktop/auth/fingerprint.nix): an empty answer moves
// on to the reader. While nothing is typed, the screen gives that answer
// itself, so a finger logs in without a key press. greetd reads nothing while
// the reader waits, not even a cancel, so a password submitted then is kept
// and answers the next conversation's prompt; the greeter's scans are short
// (5 s) for that. After a minute without input the scans stop, so an idle
// screen does not log a failed login every few seconds; Enter starts them again.
//
// ponytail: choosing another user during a scan sends greetd's cancel too
// late, and the late reply confuses Quickshell's Greetd for a moment; Retry
// starts a clean conversation after it.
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
    property bool echo: false
    // greetd waits for an answer
    property bool asked: false
    // this conversation had its first prompt
    property bool prompted: false
    // the user answered with a password in this conversation
    property bool answered: false
    // a password submitted while greetd was not asking; null for none
    property var pending: null
    // a minute without input: the reader waits for Enter
    property bool idle: false

    function begin(name) {
        retry.stop();
        if (name !== user)
            message = "";
        user = name;
        isError = false;
        asked = false;
        prompted = false;
        answered = false;
        retry.begin();
        Greetd.cancelSession();
        Greetd.createSession(name);
    }

    function respond(text) {
        asked = false;
        answered = answered || text !== "";
        Greetd.respond(text);
    }

    function wake() {
        idle = false;
        idleTimer.restart();
    }

    visible: true
    color: Theme.base00
    Component.onCompleted: begin(user)

    Connections {
        target: Greetd

        function onAuthMessage(text, error, responseRequired, echoResponse) {
            // the first prompt is the password's
            if (responseRequired && !window.prompted) {
                window.prompted = true;
                if (window.pending !== null) {
                    const typed = window.pending;
                    window.pending = null;
                    window.respond(typed);
                    return;
                }
                if (ShellData.fingerprint && !window.idle) {
                    window.respond("");
                    return;
                }
            }
            // the end of every short scan, not news
            if (text === "Verification timed out")
                return;
            window.message = text;
            window.isError = error;
            window.echo = echoResponse;
            window.asked = responseRequired;
        }

        function onAuthFailure(text) {
            window.failed = window.answered;
            window.asked = false;
            if (window.pending !== null)
                window.begin(window.user);
            else
                retry.failed();
        }

        function onReadyToLaunch() {
            Greetd.launch(ShellData.session, ["XDG_SESSION_TYPE=wayland"]);
        }
    }

    Retry {
        id: retry

        onTriggered: window.begin(window.user)
    }

    Timer {
        id: idleTimer

        interval: 60000
        running: true
        onTriggered: window.idle = true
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
            // typing is always possible, also while the reader waits
            inputEnabled: true
            hint: !ShellData.fingerprint ? "" : window.idle ? "Password, or press Enter and use the fingerprint reader" : "Password, or touch the fingerprint reader"
            onSubmitted: text => {
                window.failed = false;
                window.wake();
                if (window.asked)
                    window.respond(text);
                else if (text !== "") {
                    // used once the current scan is over
                    window.pending = text;
                    window.message = "One moment…";
                    window.isError = false;
                }
            }
            onUserChosen: name => {
                window.failed = false;
                window.pending = null;
                window.wake();
                window.begin(name);
            }
        }
    }
}
