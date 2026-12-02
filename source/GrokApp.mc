import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

class GrokApp extends Application.AppBase {

    function initialize() {
        AppBase.initialize();
    }

    function onStart(state) {
    }

    function onStop(state) {
    }

    function getInitialView() {
        var view = new GrokView();
        return [view, new GrokDelegate(view)];
    }

    function onSettingsChanged() {
        var current = WatchUi.getCurrentView();
        if (current instanceof Array && current[0] instanceof GrokView) {
            current[0].onPhoneSettings();
            return;
        }
        WatchUi.requestUpdate();
    }

}
