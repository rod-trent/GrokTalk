import Toybox.Application;
import Toybox.Background;
import Toybox.WatchUi;

class GrokApp extends Application.AppBase {

    (:glance :background)
    function initialize() {
        AppBase.initialize();
    }

    (:glance :background)
    function onStart(state) {
        if (Toybox has :Background) {
            try {
                Background.registerForActivityCompletedEvent();
            } catch (ex) {
            }
        }
    }

    (:glance :background)
    function onStop(state) {
    }

    function getInitialView() {
        var view = new GrokView();
        return [view, new GrokDelegate(view)];
    }

    (:glance)
    function getGlanceView() {
        return [new GrokGlance()];
    }

    (:background)
    function getServiceDelegate() {
        return [new GrokService()];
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
