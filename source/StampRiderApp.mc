import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

class StampRiderApp extends Application.AppBase {

    hidden var mView as StampRiderView?;

    function initialize() {
        AppBase.initialize();
    }

    function getInitialView() as [WatchUi.Views] or [WatchUi.Views, WatchUi.InputDelegates] {
        mView = new StampRiderView();
        return [mView];
    }

    function onSettingsChanged() as Void {
        if (mView != null) {
            mView.readSettings();
        }
        WatchUi.requestUpdate();
    }
}
