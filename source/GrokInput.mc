import Toybox.WatchUi;

class GrokDelegate extends WatchUi.BehaviorDelegate {

    var view;

    function initialize(screen) {
        BehaviorDelegate.initialize();
        view = screen;
    }

    function onSelect() {
        if (view.speaking) {
            view.session.haltSpeech();
            view.setStatus("Ready", 0);
        }
        if (view.listening) {
            view.session.finishVoice();
            return true;
        }
        if (!view.session.hasKey()) {
            view.openKeyPicker();
            return true;
        }
        view.openPromptPicker();
        return true;
    }

    function onTap(clickEvent) {
        // Touch watches deliver the tap here. Button watches use onSelect.
        if (clickEvent == null) {
            return false;
        }
        return onSelect();
    }

    function onMenu() {
        if (view.speaking) {
            view.session.haltSpeech();
            view.setStatus("Ready", 0);
        }
        if (view.listening) {
            view.session.cancelVoice();
            return true;
        }
        view.openMenu();
        return true;
    }

    function onBack() {
        if (view.listening) {
            view.session.cancelVoice();
            return true;
        }
        if (view.speaking) {
            view.session.haltSpeech();
            view.setStatus("Ready", 0);
            return true;
        }
        return false;
    }

    function onNextPage() {
        view.scrollBy(1);
        return true;
    }

    function onPreviousPage() {
        view.scrollBy(-1);
        return true;
    }

    function onSwipe(swipeEvent) {
        var direction = swipeEvent.getDirection();
        if (direction == WatchUi.SWIPE_UP) {
            view.scrollBy(1);
            return true;
        }
        if (direction == WatchUi.SWIPE_DOWN) {
            view.scrollBy(-1);
            return true;
        }
        return false;
    }

}

class GrokMenuDelegate extends WatchUi.Menu2InputDelegate {

    var view;

    function initialize(screen) {
        Menu2InputDelegate.initialize();
        view = screen;
    }

    function onSelect(item) {
        var id = item.getId();
        if (id == :clear) {
            view.session.clearChat();
            WatchUi.popView(WatchUi.SLIDE_IMMEDIATE);
            return true;
        }
        view.pendingAction = id;
        WatchUi.popView(WatchUi.SLIDE_IMMEDIATE);
        return true;
    }

    function onBack() {
        WatchUi.popView(WatchUi.SLIDE_IMMEDIATE);
        return true;
    }

}

class GrokTextDelegate extends WatchUi.TextPickerDelegate {

    var view;
    var mode;

    function initialize(screen, pickerMode) {
        TextPickerDelegate.initialize();
        view = screen;
        mode = pickerMode;
    }

    function onTextEntered(text, changed) {
        view.onText(mode, text, changed);
        return true;
    }

    function onCancel() {
        view.onPickerCancel();
        return true;
    }

}
