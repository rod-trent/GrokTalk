import Toybox.Application;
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

    // Phone settings sync on their own. The next request reads them.
    function onSettingsChanged() {
        WatchUi.requestUpdate();
    }

}
