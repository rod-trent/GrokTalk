import Toybox.Activity;
import Toybox.ActivityMonitor;
import Toybox.Application;
import Toybox.SensorHistory;
import Toybox.UserProfile;

// Compact snapshot of what this watch can see. Full Garmin Connect history is not available here.
(:background)
class GrokToday {

    static function line() {
        var text = "";
        text += GrokToday.monitor();
        text += GrokToday.sensors();
        text += GrokToday.activities();
        return JsonUtil.clip(JsonUtil.trim(text), 360);
    }

    static function monitor() {
        var text = "";
        try {
            var info = ActivityMonitor.getInfo();
            if (info == null) {
                return text;
            }
            if (info.steps != null) {
                text += "Steps " + info.steps + ". ";
            }
            if (info.distance != null) {
                text += "Distance " + GrokToday.meters(info.distance / 100) + ". ";
            }
            if (info.calories != null) {
                text += "Calories " + info.calories + ". ";
            }
            if (info.floorsClimbed != null) {
                text += "Floors " + info.floorsClimbed + ". ";
            }
            if (info.activeMinutesDay != null && info.activeMinutesDay.total != null) {
                text += "Active minutes " + info.activeMinutesDay.total + ". ";
            }
            if (info.stressScore != null) {
                text += "Stress " + info.stressScore + ". ";
            }
            if (info.respirationRate != null) {
                text += "Respiration " + info.respirationRate + ". ";
            }
            if (info.timeToRecovery != null) {
                text += "Recovery " + info.timeToRecovery + " h. ";
            }
        } catch (ex) {
        }
        return text;
    }

    static function sensors() {
        var text = "";
        if (!(Toybox has :SensorHistory)) {
            return text;
        }
        var battery = GrokToday.sampleData(1);
        if (battery != null) {
            text += "Body Battery " + battery + ". ";
        }
        var heart = GrokToday.sampleData(2);
        if (heart != null) {
            text += "Heart rate " + heart + ". ";
        }
        return text;
    }

    static function sampleData(kind) {
        try {
            var history = null;
            if (kind == 1) {
                history = SensorHistory.getBodyBatteryHistory({:period => 1, :order => SensorHistory.ORDER_NEWEST_FIRST});
            } else {
                history = SensorHistory.getHeartRateHistory({:period => 1, :order => SensorHistory.ORDER_NEWEST_FIRST});
            }
            if (history == null) {
                return null;
            }
            var sample = history.next();
            if (sample == null || sample.data == null) {
                return null;
            }
            return sample.data;
        } catch (ex) {
            return null;
        }
    }

    static function activities() {
        var text = "";
        if (!(Toybox has :UserProfile)) {
            return text;
        }
        try {
            var history = UserProfile.getUserActivityHistory();
            var count = 0;
            while (count < 2) {
                var act = history.next();
                if (act == null) {
                    break;
                }
                var piece = GrokToday.sportName(act.type);
                if (act.duration != null) {
                    piece += " " + (act.duration.value() / 60) + " min";
                }
                if (act.distance != null) {
                    piece += " " + GrokToday.meters(act.distance);
                }
                text += piece + ". ";
                count += 1;
            }
        } catch (ex) {
        }
        return text;
    }

    static function meters(value) {
        if (value == null) {
            return "";
        }
        if (value >= 1000) {
            return (value / 1000) + " km";
        }
        return value + " m";
    }

    static function sportName(sport) {
        if (sport == Activity.SPORT_RUNNING) {
            return "run";
        }
        if (sport == Activity.SPORT_CYCLING) {
            return "ride";
        }
        if (sport == Activity.SPORT_SWIMMING) {
            return "swim";
        }
        if (sport == Activity.SPORT_WALKING) {
            return "walk";
        }
        if (sport == Activity.SPORT_HIKING) {
            return "hike";
        }
        if (sport == Activity.SPORT_TRAINING) {
            return "workout";
        }
        if (sport == Activity.SPORT_FITNESS_EQUIPMENT) {
            return "gym session";
        }
        return "workout";
    }

}

(:background)
class GrokKeys {

    static function current() {
        var phoneKey = "";
        var prop = Application.Properties.getValue("apiKey");
        if (prop instanceof String) {
            phoneKey = JsonUtil.trim(prop);
        }
        if (phoneKey.length() > 10) {
            return phoneKey;
        }
        var watchKey = "";
        var stored = Application.Storage.getValue("apiKey");
        if (stored instanceof String) {
            watchKey = JsonUtil.trim(stored);
        }
        if (watchKey.length() > 10) {
            return watchKey;
        }
        var bundled = (new LocalKey()).value();
        if (bundled instanceof String) {
            bundled = JsonUtil.trim(bundled);
            if (bundled.length() > 10) {
                return bundled;
            }
        }
        if (watchKey.length() > 0) {
            return watchKey;
        }
        return phoneKey;
    }

    static function modelName() {
        var stored = Application.Storage.getValue("model");
        if (stored instanceof String && JsonUtil.trim(stored).length() > 0) {
            return JsonUtil.trim(stored);
        }
        var prop = Application.Properties.getValue("model");
        if (prop instanceof String && JsonUtil.trim(prop).length() > 0) {
            return JsonUtil.trim(prop);
        }
        return "grok-4.7";
    }

}
