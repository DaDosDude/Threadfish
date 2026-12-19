import QtQuick 2.0
import QtFeedback 5.0

// Short vibration for swipe thresholds and actions.
Item {
    function play(strong) { (strong ? press : weak).play() }
    ThemeEffect { id: weak; effect: ThemeEffect.PressWeak }
    ThemeEffect { id: press; effect: ThemeEffect.Press }
}
