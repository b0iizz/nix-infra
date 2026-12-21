// Restarts a PAM conversation that ended without success: the lock screen's
// reader and the login screen. Call begin() when the conversation starts and
// failed() when it ends; onTriggered starts the next one.
//
// A failure that comes back quickly (a reader that is missing, waking up,
// busy or has no prints) is retried soon a few times, then slowly, but never
// given up, so a reader that comes back late (after a sleep) works again. A
// slow one (the reader's 30 s timeout) is not a quick failure: a screen may
// wait for hours.
import QtQuick

Timer {
    id: retry

    property int quickFailures: 0
    property double started: 0

    function begin() {
        started = Date.now();
    }

    function failed() {
        quickFailures = (Date.now() - started > 5000 ? 0 : quickFailures) + 1;
        start();
    }

    function reset() {
        stop();
        quickFailures = 0;
    }

    interval: quickFailures > 5 ? 30000 : 1500
}
