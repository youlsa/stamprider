import Toybox.Activity;
import Toybox.Application;
import Toybox.Attention;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.System;
import Toybox.WatchUi;

// Stamp Rider data field: points to the nearest booth not yet stamped and stamps it when
// you ride by. Layout here is a plain working draft; the final look is chosen from the
// design options in art/designs.
// Debug only: pretend to be at this position (1/100000 degree), heading SHOT_HEADING degrees.
// 0 = use the real GPS. Must be 0 in a release.
const SHOT_LAT = 0;
const SHOT_LON = 0;
const SHOT_HEADING = 0;

class StampRiderView extends WatchUi.DataField {

    hidden var mTracker as StampTracker;
    hidden var mKorean as Boolean;
    hidden var mHasFix = false;
    hidden var mHeading = 0.0f;     // radians, direction of travel
    hidden var mRoute = -1;         // preferred route from settings, -1 = any

    function initialize() {
        DataField.initialize();
        mTracker = new StampTracker();
        mKorean = System.getDeviceSettings().systemLanguage == System.LANGUAGE_KOR;
        readSettings();
    }

    function readSettings() as Void {
        var r = Application.Properties.getValue("route");
        mRoute = (r instanceof Number) ? r - 1 : -1;   // setting 0 = any route
        var m = Application.Properties.getValue("radius");
        mTracker.setRadius((m instanceof Number && m >= 30) ? m : 100);
    }

    function compute(info as Activity.Info) as Void {
        if (SHOT_LAT != 0) {
            mHasFix = true;
            mHeading = Math.toRadians(SHOT_HEADING).toFloat();
            var s = mTracker.update(SHOT_LAT, SHOT_LON, mRoute);
            if (s >= 0) {
                celebrate(s);
            }
            return;
        }
        var loc = info.currentLocation;
        if (loc == null || info.currentLocationAccuracy == null
                || info.currentLocationAccuracy < Position.QUALITY_POOR) {
            mHasFix = false;
            return;
        }
        mHasFix = true;
        var deg = loc.toDegrees();
        var lat = Math.round((deg[0] as Double) * 100000).toNumber();
        var lon = Math.round((deg[1] as Double) * 100000).toNumber();

        // GPS course while moving, compass heading when standing still
        var speed = info.currentSpeed;
        if (info.track != null && speed != null && speed > 1.0) {
            mHeading = info.track as Float;
        } else if (info.currentHeading != null) {
            mHeading = info.currentHeading as Float;
        }

        var stamped = mTracker.update(lat, lon, mRoute);
        if (stamped >= 0) {
            celebrate(stamped);
        }
    }

    hidden function name(id as Number) as String {
        return mKorean ? Centers.NAME_KO[id] : Centers.NAME_EN[id];
    }

    hidden function routeName(r as Number) as String {
        return mKorean ? Centers.ROUTE_KO[r] : Centers.ROUTE_EN[r];
    }

    hidden function celebrate(id as Number) as Void {
        if (WatchUi.DataField has :showAlert) {
            var r = StampTracker.routeOf(id);
            var p = mTracker.routeProgress(r);
            showAlert(new StampAlert(name(id), routeName(r) + " " + p[0] + "/" + p[1],
                mKorean ? "도장 쾅!" : "Stamped!"));
        }
        if (Attention has :playTone) {
            Attention.playTone(Attention.TONE_SUCCESS);
        }
        if (Attention has :vibrate) {
            Attention.vibrate([new Attention.VibeProfile(80, 300), new Attention.VibeProfile(0, 150),
                new Attention.VibeProfile(80, 300)]);
        }
    }

    static function distanceText(m as Float) as String {
        if (m < 1000) {
            return m.toNumber() + " m";
        }
        if (m < 100000) {
            return (m / 1000).format("%.1f") + " km";
        }
        return (m / 1000).toNumber() + " km";
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var bg = getBackgroundColor();
        var fg = (bg == Graphics.COLOR_BLACK) ? Graphics.COLOR_WHITE : Graphics.COLOR_BLACK;
        dc.setColor(fg, bg);
        dc.clear();
        var cx = w / 2;

        if (mTracker.target < 0) {
            dc.drawText(cx, h / 2, Graphics.FONT_SMALL, mKorean ? "모든 도장 완료!" : "All stamped!",
                Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
            return;
        }
        if (!mHasFix) {
            dc.drawText(cx, h / 2, Graphics.FONT_SMALL, mKorean ? "GPS 기다리는 중" : "Waiting for GPS",
                Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
            return;
        }

        var id = mTracker.target;
        var r = (mTracker.targetRoute >= 0) ? mTracker.targetRoute : StampTracker.routeOf(id);
        var p = mTracker.routeProgress(r);

        // arrow relative to the direction of travel
        var a = mTracker.bearing - mHeading;
        var size = (w < h ? w : h) * 0.18;
        var ay = h * 0.32;
        drawArrow(dc, cx, ay, size, a);

        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.60, Graphics.FONT_MEDIUM, distanceText(mTracker.distance),
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.drawText(cx, h * 0.76, Graphics.FONT_SMALL, name(id),
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.drawText(cx, h * 0.89, Graphics.FONT_XTINY,
            routeName(r) + " " + p[0] + "/" + p[1] + "   " + mTracker.totalGot() + "/" + Centers.COUNT,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    static function drawArrow(dc as Graphics.Dc, cx as Number, cy as Float, size as Float, a as Float) as Void {
        var s = Math.sin(a);
        var c = Math.cos(a);
        // tip, right wing, notch, left wing (y up = ahead)
        var pts = [[0.0, -1.0], [0.6, 0.8], [0.0, 0.4], [-0.6, 0.8]];
        var poly = [];
        for (var i = 0; i < pts.size(); i++) {
            var x = pts[i][0] * size;
            var y = pts[i][1] * size;
            poly.add([cx + x * c - y * s, cy + x * s + y * c]);
        }
        dc.setColor(0xE53935, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon(poly);
    }
}

// Shown for a few seconds when a booth is stamped (CIQ 3.2+).
class StampAlert extends WatchUi.DataFieldAlert {

    hidden var mName as String;
    hidden var mLine as String;
    hidden var mTitle as String;

    function initialize(name as String, line as String, title as String) {
        DataFieldAlert.initialize();
        mName = name;
        mLine = line;
        mTitle = title;
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        dc.setColor(Graphics.COLOR_WHITE, 0xC62828);
        dc.clear();
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2, h * 0.30, Graphics.FONT_LARGE, mTitle, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.drawText(w / 2, h * 0.55, Graphics.FONT_SMALL, mName, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.drawText(w / 2, h * 0.72, Graphics.FONT_SMALL, mLine, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }
}
