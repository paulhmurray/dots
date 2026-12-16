pragma Singleton
import Quickshell

// "I'm reading": while on, the machine does not lock or blank itself.
//
// Only the state lives here. The inhibitor is in Bar.qml because a Wayland
// idle inhibitor counts only while its window is on screen, and the Dashboard
// is closed for the whole time you are reading. Deliberately not saved: a new
// session starts with locking back on.
Singleton {
    property bool on: false
    function toggle() { on = !on; }
}
