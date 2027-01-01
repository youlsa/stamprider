import Toybox.Activity;
import Toybox.Application;
import Toybox.Attention;
import Toybox.FitContributor;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.WatchUi;

// Debug only: pretend to be at this position (1/100000 degree), heading SHOT_HEADING degrees,
// with the booths in SHOT_GOT already stamped. SHOT_LAT = 0 uses the real GPS.
// Must be 0 / empty in a release.
const SHOT_LAT = 0;
const SHOT_LON = 0;
const SHOT_HEADING = 0;
const SHOT_GOT = [] as Array<Number>;
const SHOT_ALERT = -1;         // >= 0: draw the stamp alert for this booth instead of the page
const SHOT_KOREAN = 0;         // 1: show Korean names whatever the device language
const SHOT_FIELD_H = 0;        // > 0: lay out as a field this many pixels tall (top of the screen)
const SHOT_MODE = 0;           // 1: always the summary page, 2: always the navigation page
const SHOT_TIMER = 0;          // 1: act as if the ride timer runs
const SHOT_GPS_OFF = 0;        // > 0: with SHOT_LAT, lose the fix this many ms after start
const SHOT_DAY0 = 0;           // > 0: SHOT_GOT stamped from this local day on, a week apart
const SHOT_DLAT = 0;           // != 0: with SHOT_LAT, move north this many 1/100000 degree a second

// Approach alerts: a short buzz when the next booth is this close (metres)
const WARN_FAR_M = 1000;
const WARN_NEAR_M = 200;

// How long the summary stays up: counted down once the ride timer runs and GPS has a fix,
// and after a stamp
const SUMMARY_START_MS = 10000;
const SUMMARY_STAMP_MS = 12000;

// Passport look
const C_NAVY = 0x203663;
const C_CREAM = 0xFAF3E4;
const C_INK = 0xBE1E2D;
const C_GOLD = 0xFFD54F;
const C_EMPTY = 0xC8B9A0;      // dashed circle of a booth not stamped yet
const C_EMPTY_TEXT = 0xA8987E;
const C_SUB = 0x786450;
const C_MEDAL_RIM = 0xB8860B;  // dark gold rim of the route medal

// Stamp Rider data field: a passport page with two faces.
// Summary: stamps collected so far and every route's progress. Shown until the ride timer
// runs with a GPS fix plus a short countdown, and for a while after each stamp. Once the
// navigation page is up it stays during the ride, even when GPS drops out.
// Navigation: a big arrow and distance to the nearest booth not stamped yet, with a row of
// the current route's stamps. Riding within the stamp radius of a booth stamps it, with an
// ink-stamp alert.
class StampRiderView extends WatchUi.DataField {

    hidden var mTracker as StampTracker;
    hidden var mKorean as Boolean;
    hidden var mHasFix = false;
    hidden var mHeading = 0.0f;     // radians, direction of travel
    hidden var mRoute = -1;         // preferred route from settings, -1 = any
    hidden var mRideStamps = 0;     // booths stamped during this activity
    hidden var mRideField = null;   // FIT session fields (null where not supported)
    hidden var mTotalField = null;
    hidden var mNavAt = 0;          // System.getTimer() at which the countdown ends, 0 = not counting
    hidden var mNavStarted = false; // navigation page reached in this ride
    hidden var mStartMs = System.getTimer();   // debug: SHOT_GPS_OFF
    hidden var mSummaryUntil = 0;   // System.getTimer() until which the summary is shown
    hidden var mApproach = true;    // setting: buzz at WARN_FAR_M and WARN_NEAR_M
    hidden var mWarnTarget = -1;    // booth the approach alerts are counting for
    hidden var mWarnStage = 0;      // 0: none given yet, 1: far one given, 2: near one given

    function initialize() {
        DataField.initialize();
        mTracker = new StampTracker();
        if (SHOT_GOT.size() > 0) {
            mTracker.preset(SHOT_GOT, SHOT_DAY0);
        }
        mKorean = SHOT_KOREAN == 1 || System.getDeviceSettings().systemLanguage == System.LANGUAGE_KOR;
        readSettings();
        // stamps of this ride and the collection total, shown in the Garmin Connect summary
        if (self has :createField) {
            mRideField = createField("Stamps", 0, FitContributor.DATA_TYPE_UINT8,
                {:mesgType => FitContributor.MESG_TYPE_SESSION, :units => "stamps"});
            mTotalField = createField("Stamp collection", 1, FitContributor.DATA_TYPE_UINT8,
                {:mesgType => FitContributor.MESG_TYPE_SESSION, :units => "stamps"});
            updateFit();
        }
    }

    hidden function updateFit() as Void {
        if (mRideField != null) {
            mRideField.setData(mRideStamps);
        }
        if (mTotalField != null) {
            mTotalField.setData(mTracker.totalGot());
        }
    }

    function readSettings() as Void {
        var r = Application.Properties.getValue("route");
        mRoute = (r instanceof Number && r > 0 && r <= Centers.ROUTE_BOOTHS.size()) ? r - 1 : -1;
        if (mRoute >= 0) {
            mTracker.shownRoute = mRoute;
        }
        mApproach = Application.Properties.getValue("approachAlert") != false;
        var m = Application.Properties.getValue("radius");
        mTracker.setRadius((m instanceof Number && m >= 30) ? m : 100);

        // "erase all stamps": acts once each time the switch is turned on
        var erase = Application.Properties.getValue("eraseStamps") == true;
        var was = Application.Storage.getValue("eraseSeen") == true;
        if (erase && !was) {
            mTracker.eraseAll();
        }
        if (erase != was) {
            Application.Storage.setValue("eraseSeen", erase);
        }

        // restore from a backup code: acts once per code; the setting then shows the result
        // (the phone may send an old value again later: a code or result seen before is skipped)
        var rc = Application.Properties.getValue("restoreCode");
        if (rc instanceof String && rc.length() > 0 && !rc.equals(Application.Storage.getValue("restoreSeen"))
                && !rc.equals(Application.Storage.getValue("restoreResult"))) {
            var n = mTracker.restore(rc);
            var result = (n < 0) ? (mKorean ? "코드 오류" : "Invalid code") : (mKorean ? "복원됨 +" : "Restored +") + n;
            Application.Storage.setValue("restoreSeen", rc);
            Application.Storage.setValue("restoreResult", result);
            Application.Properties.setValue("restoreCode", result);
        }

        // routes finished before the app
        var n = Centers.ROUTE_BOOTHS.size();
        var done = new Array<Boolean>[n];
        for (var i = 0; i < n; i++) {
            done[i] = Application.Properties.getValue("done" + (i + 1)) == true;
        }
        mTracker.doneRoutes = done;
        for (var i = 0; i < n; i++) {
            mTracker.setDoneBefore(i, done[i]);
        }
        mTracker.writeBackup();
        if (mTotalField != null) {
            updateFit();
        }
    }

    function compute(info as Activity.Info) as Void {
        var timer = (SHOT_TIMER == 1) ? 1000 : ((info.timerTime != null) ? info.timerTime as Number : 0);
        if (timer <= 0) {
            // no ride running (or a new one): start over with the summary
            mNavStarted = false;
            mNavAt = 0;
        }
        locate(info);
        if (mHasFix) {
            approach(timer > 0);
        }
        if (!mNavStarted) {
            if (timer > 0 && mHasFix && mTracker.target >= 0) {
                var now = System.getTimer();
                if (mNavAt == 0) {
                    mNavAt = now + SUMMARY_START_MS;
                } else if (now >= mNavAt) {
                    mNavStarted = true;
                }
            } else {
                mNavAt = 0;     // lost the fix during the countdown: count again from the top
            }
        }
    }

    hidden function locate(info as Activity.Info) as Void {
        var lat;
        var lon;
        if (SHOT_LAT != 0 && SHOT_GPS_OFF > 0 && System.getTimer() - mStartMs > SHOT_GPS_OFF) {
            mHasFix = false;
            return;
        }
        if (SHOT_LAT != 0) {
            lat = SHOT_LAT + SHOT_DLAT * (System.getTimer() - mStartMs) / 1000;
            lon = SHOT_LON;
            mHeading = Math.toRadians(SHOT_HEADING).toFloat();
        } else {
            var loc = info.currentLocation;
            if (loc == null || info.currentLocationAccuracy == null
                    || info.currentLocationAccuracy < Position.QUALITY_POOR) {
                mHasFix = false;
                return;
            }
            var deg = loc.toDegrees();
            lat = Math.round((deg[0] as Double) * 100000).toNumber();
            lon = Math.round((deg[1] as Double) * 100000).toNumber();
            // GPS course while moving, compass heading when standing still
            var speed = info.currentSpeed;
            if (info.track != null && speed != null && speed > 1.0) {
                mHeading = info.track as Float;
            } else if (info.currentHeading != null) {
                mHeading = info.currentHeading as Float;
            }
        }
        mHasFix = true;
        var stamped = mTracker.update(lat, lon, mRoute);
        if (stamped >= 0) {
            mRideStamps++;
            updateFit();
            celebrate(stamped);
            mSummaryUntil = System.getTimer() + SUMMARY_STAMP_MS;
        }
    }

    // A short buzz (and tone) when the next booth comes within WARN_FAR_M, two when within
    // WARN_NEAR_M; each once per booth. A new target starts at the stage its distance is
    // already at, silently, so starting a ride next to a booth or a target change gives no buzz.
    hidden function approach(riding as Boolean) as Void {
        var t = mTracker.target;
        if (t < 0) {
            return;
        }
        var d = mTracker.distance;
        if (t != mWarnTarget) {
            mWarnTarget = t;
            mWarnStage = (d <= WARN_NEAR_M) ? 2 : ((d <= WARN_FAR_M) ? 1 : 0);
            return;
        }
        var stage = mWarnStage;
        if (d <= WARN_NEAR_M) {
            stage = 2;
        } else if (d <= WARN_FAR_M && stage < 1) {
            stage = 1;
        }
        if (stage > mWarnStage) {
            mWarnStage = stage;
            if (riding && mApproach) {
                warn(stage);
            }
        }
    }

    hidden function warn(stage as Number) as Void {
        if (Attention has :playTone) {
            Attention.playTone(stage == 2 ? Attention.TONE_ALERT_HI : Attention.TONE_ALERT_LO);
        }
        if (Attention has :vibrate) {
            var buzz = [new Attention.VibeProfile(60, 200)];
            if (stage == 2) {
                buzz.add(new Attention.VibeProfile(0, 150));
                buzz.add(new Attention.VibeProfile(60, 200));
            }
            Attention.vibrate(buzz);
        }
    }

    hidden function showSummary() as Boolean {
        if (SHOT_MODE != 0) {
            return SHOT_MODE == 1;
        }
        return !mNavStarted || mTracker.target < 0 || System.getTimer() < mSummaryUntil;
    }

    hidden function routesDone() as Number {
        var n = 0;
        for (var r = 0; r < Centers.ROUTE_BOOTHS.size(); r++) {
            var p = mTracker.routeProgress(r);
            if (p[0] == p[1]) {
                n++;
            }
        }
        return n;
    }

    // ------------------------------------------------------------------ text helpers

    hidden function name(id as Number) as String {
        return mKorean ? Centers.NAME_KO[id] : Centers.NAME_EN[id];
    }

    hidden function label(id as Number) as String {
        return mKorean ? Centers.LABEL_KO[id] : Centers.LABEL_EN[id];
    }

    hidden function routeName(r as Number) as String {
        return mKorean ? Centers.ROUTE_KO[r] : Centers.ROUTE_EN[r];
    }

    hidden function routeShort(r as Number) as String {
        return mKorean ? Centers.ROUTE_SHORT_KO[r] : Centers.ROUTE_SHORT_EN[r];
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

    // Month.day of a stored local day number.
    static function dateText(day as Number) as String {
        var g = Gregorian.utcInfo(new Time.Moment(day * 86400), Time.FORMAT_SHORT);
        return g.month + "." + g.day.format("%02d");
    }

    // Largest font of the list whose text fits w x h, or the last one.
    static function fit(dc as Graphics.Dc, text as String, fonts as Array<Graphics.FontType>, w as Numeric, h as Numeric) as Graphics.FontType {
        for (var i = 0; i < fonts.size(); i++) {
            var d = dc.getTextDimensions(text, fonts[i]);
            if (d[0] <= w && d[1] * 0.8 <= h) {
                return fonts[i];
            }
        }
        return fonts[fonts.size() - 1];
    }

    // The text cut down (by characters) until it fits w in the font.
    static function cut(dc as Graphics.Dc, text as String, font as Graphics.FontType, w as Numeric) as String {
        var t = text;
        while (t.length() > 1 && dc.getTextWidthInPixels(t, font) > w) {
            t = t.substring(0, t.length() - 1);
        }
        return t;
    }

    // ------------------------------------------------------------------ alert

    hidden function alertFor(id as Number, r as Number) as WatchUi.DataFieldAlert {
        var p = mTracker.routeProgress(r);
        var date = dateText(StampTracker.today());
        if (p[0] == p[1]) {
            // the last booth of a route: a medal instead of the stamp
            var all = mTracker.totalGot() >= Centers.COUNT;
            var title = all ? (mKorean ? "모든 노선 완주!" : "Every route done!")
                : (mKorean ? routeName(r) + " 완주!" : routeName(r) + " done!");
            var line = (mKorean ? "완주 " : "Routes ") + routesDone() + "/" + Centers.ROUTE_BOOTHS.size()
                + (mKorean ? ", 도장 " : " · stamps ") + mTracker.totalGot() + "/" + Centers.COUNT;
            return new MedalAlert(routeShort(r), date, title, name(id), line);
        }
        return new StampAlert(label(id), date, mKorean ? "도장 쾅!" : "Stamped!", name(id),
            routeName(r) + " " + p[0] + "/" + p[1]);
    }

    hidden function celebrate(id as Number) as Void {
        if (WatchUi.DataField has :showAlert) {
            showAlert(alertFor(id, mTracker.stampedRoute));
        }
        if (Attention has :playTone) {
            Attention.playTone(Attention.TONE_SUCCESS);
        }
        if (Attention has :vibrate) {
            Attention.vibrate([new Attention.VibeProfile(80, 300), new Attention.VibeProfile(0, 150),
                new Attention.VibeProfile(80, 300)]);
        }
    }

    // ------------------------------------------------------------------ drawing

    function onUpdate(dc as Graphics.Dc) as Void {
        if (SHOT_ALERT >= 0) {
            alertFor(SHOT_ALERT, StampTracker.routeOf(SHOT_ALERT)).onUpdate(dc);
            return;
        }
        var w = dc.getWidth();
        var h = dc.getHeight();
        if (dc has :setAntiAlias) {
            dc.setAntiAlias(true);
        }
        if (SHOT_FIELD_H > 0) {
            dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
            dc.clear();
            h = SHOT_FIELD_H;
            dc.setClip(0, 0, w, h);
        }
        dc.setColor(C_CREAM, C_CREAM);
        dc.fillRectangle(0, 0, w, h);

        // full page when taller than wide, header + a strip below it in a half field,
        // header only in smaller fields
        var full = h > w;
        var half = !full && h * 100 > w * 45;
        if (showSummary()) {
            var hh = full ? (h * 0.30).toNumber() : (half ? (h * 0.56).toNumber() : h);
            drawSummaryHeader(dc, w, hh);
            if (full) {
                drawRouteList(dc, (hh + h * 0.02).toNumber(), w, h);
            } else if (half) {
                drawRouteDots(dc, hh, w, h);
            }
            return;
        }

        var hh = full ? (h * 0.58).toNumber() : (half ? (h * 0.56).toNumber() : h);
        drawHeader(dc, w, hh);
        var r = mTracker.shownRoute;
        if (full) {
            var p = mTracker.routeProgress(r);
            var title = mKorean
                ? routeName(r) + " 자전거길  " + p[0] + "/" + p[1]
                : routeName(r) + "  " + p[0] + "/" + p[1];
            var top = hh + (h - hh) * 0.13;
            var f = fit(dc, title, [Graphics.FONT_SMALL, Graphics.FONT_TINY, Graphics.FONT_XTINY], w * 0.94, h * 0.06);
            dc.setColor(C_SUB, Graphics.COLOR_TRANSPARENT);
            dc.drawText(w / 2, top, f, title, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
            drawRow(dc, r, (top + h * 0.03).toNumber(), w, h);
        } else if (half) {
            drawRow(dc, r, hh, w, h);
        }
    }

    // Navy header of the summary: stamps so far, routes finished.
    hidden function drawSummaryHeader(dc as Graphics.Dc, w as Number, hh as Number) as Void {
        dc.setColor(C_NAVY, C_NAVY);
        dc.fillRectangle(0, 0, w, hh);
        var got = mTracker.totalGot();
        var line1 = (got >= Centers.COUNT) ? (mKorean ? "모든 도장 완료!" : "All stamped!")
            : (mKorean ? "지금까지 받은 도장" : "Stamps so far");
        var count = got + "/" + Centers.COUNT;
        var routes = (mKorean ? "완주 " : "Routes ") + routesDone() + "/" + Centers.ROUTE_BOOTHS.size();
        var x = w * 0.06;
        var tw = w * 0.88;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        var f1 = fit(dc, line1, [Graphics.FONT_MEDIUM, Graphics.FONT_SMALL, Graphics.FONT_TINY, Graphics.FONT_XTINY], tw * 0.80, hh * 0.24);
        // top right: GPS not found yet, or seconds left before the navigation page
        var note = null;
        if (!mHasFix) {
            note = mKorean ? "GPS 찾는 중" : "Finding GPS";
        } else if (mNavAt != 0 && !mNavStarted) {
            var left = (mNavAt - System.getTimer() + 999) / 1000;
            note = ((left > 0) ? left : 1).toString();
        }
        if (note != null) {
            var fnote = fit(dc, note, [Graphics.FONT_SMALL, Graphics.FONT_TINY, Graphics.FONT_XTINY], tw * 0.40, hh * 0.22);
            dc.setColor(C_GOLD, Graphics.COLOR_TRANSPARENT);
            dc.drawText(w - x, hh * 0.28, fnote, note, Graphics.TEXT_JUSTIFY_RIGHT | Graphics.TEXT_JUSTIFY_VCENTER);
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            f1 = fit(dc, line1, [Graphics.FONT_MEDIUM, Graphics.FONT_SMALL, Graphics.FONT_TINY, Graphics.FONT_XTINY],
                tw - dc.getTextWidthInPixels(note, fnote) - w * 0.04, hh * 0.24);
        }
        dc.drawText(x, hh * 0.28, f1, line1, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        var fr = fit(dc, routes, [Graphics.FONT_MEDIUM, Graphics.FONT_SMALL, Graphics.FONT_TINY], tw * 0.45, hh * 0.24);
        var rw = dc.getTextWidthInPixels(routes, fr);
        var f2 = fit(dc, count, [Graphics.FONT_LARGE, Graphics.FONT_MEDIUM, Graphics.FONT_SMALL, Graphics.FONT_TINY], tw - rw - w * 0.04, hh * 0.44);
        dc.drawText(x, hh * 0.68, f2, count, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setColor(C_GOLD, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w - x, hh * 0.68, fr, routes, Graphics.TEXT_JUSTIFY_RIGHT | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    // Every route in two columns: badge, short name, stamps of the route; a finished route
    // shows the day it was finished instead, like a dated passport stamp.
    hidden function drawRouteList(dc as Graphics.Dc, y0 as Number, w as Number, h as Number) as Void {
        var n = Centers.ROUTE_BOOTHS.size();
        var rows = (n + 1) / 2;
        var ch = (h - y0).toFloat() / rows;
        var cw = w / 2.0;
        var d = ch * 0.72;
        if (d > cw * 0.30) {
            d = cw * 0.30;
        }
        // one font for every name, the largest that fits
        var fonts = [Graphics.FONT_SMALL, Graphics.FONT_TINY, Graphics.FONT_XTINY];
        var best = 0;
        for (var r = 0; r < n; r++) {
            var t = routeShort(r) + " 00/00";
            while (best < fonts.size() - 1) {
                var dim = dc.getTextDimensions(t, fonts[best]);
                if (dim[0] <= cw - d - w * 0.07 && dim[1] * 0.8 <= ch * 0.72) {
                    break;
                }
                best++;
            }
        }
        var f = fonts[best];
        for (var r = 0; r < n; r++) {
            var col = r / rows;
            var row = r % rows;
            var cx = col * cw + w * 0.03 + d / 2;
            var cy = y0 + ch * (row + 0.5);
            var p = mTracker.routeProgress(r);
            drawBadge(dc, cx, cy, d, p[0], p[1]);
            var done = p[0] == p[1];
            dc.setColor(done ? C_INK : C_NAVY, Graphics.COLOR_TRANSPARENT);
            var tx = cx + d / 2 + w * 0.02;
            dc.drawText(tx, cy, f, routeShort(r), Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
            dc.setColor(done ? C_INK : C_SUB, Graphics.COLOR_TRANSPARENT);
            var day = done ? mTracker.routeDoneDay(r) : 0;
            var right = (day > 1) ? dateText(day) : p[0] + "/" + p[1];
            dc.drawText((col + 1) * cw - w * 0.03, cy, f, right, Graphics.TEXT_JUSTIFY_RIGHT | Graphics.TEXT_JUSTIFY_VCENTER);
        }
    }

    // A row of route badges, for half-height fields.
    hidden function drawRouteDots(dc as Graphics.Dc, y0 as Number, w as Number, h as Number) as Void {
        var n = Centers.ROUTE_BOOTHS.size();
        var step = w.toFloat() / n;
        var d = (h - y0) * 0.70;
        if (d > step * 0.86) {
            d = step * 0.86;
        }
        for (var r = 0; r < n; r++) {
            var p = mTracker.routeProgress(r);
            drawBadge(dc, step * (r + 0.5), y0 + (h - y0) / 2.0, d, p[0], p[1]);
        }
    }

    // A route's badge: a red stamp when finished, otherwise a pale ring with the share of
    // stamps collected drawn over it in red.
    hidden function drawBadge(dc as Graphics.Dc, cx as Numeric, cy as Numeric, d as Numeric, got as Number, all as Number) as Void {
        var pw = (d / 9).toNumber();
        if (pw < 2) {
            pw = 2;
        }
        var r = d / 2 - pw / 2;
        if (got >= all) {
            dc.setColor(C_INK, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(cx, cy, d / 2);
            dc.setColor(C_CREAM, Graphics.COLOR_TRANSPARENT);
            dc.setPenWidth(pw);
            // check mark
            dc.drawLine(cx - d * 0.22, cy, cx - d * 0.05, cy + d * 0.17);
            dc.drawLine(cx - d * 0.05, cy + d * 0.17, cx + d * 0.24, cy - d * 0.16);
            dc.setPenWidth(1);
            return;
        }
        dc.setColor(C_EMPTY, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(pw);
        dc.drawCircle(cx, cy, r);
        if (got > 0) {
            var deg = 360 * got / all;
            dc.setColor(C_INK, Graphics.COLOR_TRANSPARENT);
            dc.drawArc(cx, cy, r, Graphics.ARC_CLOCKWISE, 90, 90 - deg);
        }
        dc.setPenWidth(1);
    }

    hidden function drawHeader(dc as Graphics.Dc, w as Number, hh as Number) as Void {
        dc.setColor(C_NAVY, C_NAVY);
        dc.fillRectangle(0, 0, w, hh);
        var tx = w * 0.36;
        var tw = w * 0.61;
        var line1;
        var line2;
        var all = mTracker.totalGot() >= Centers.COUNT;
        if (all) {
            line1 = mKorean ? "모든 도장 완료!" : "All stamped!";
            line2 = mTracker.totalGot() + "/" + Centers.COUNT;
        } else if (mTracker.target < 0) {
            line1 = mKorean ? "지금까지 받은 도장" : "Stamps so far";
            line2 = mTracker.totalGot() + "/" + Centers.COUNT;
        } else if (!mHasFix) {
            // GPS dropped out during the ride: keep the booth, no arrow or distance
            line1 = name(mTracker.target);
            line2 = mKorean ? "GPS 찾는 중" : "Finding GPS";
        } else {
            line1 = name(mTracker.target);
            line2 = distanceText(mTracker.distance);
            var size = (hh * 0.30 < w * 0.15) ? hh * 0.30 : w * 0.15;
            drawArrow(dc, w * 0.18, hh * 0.56, size, mTracker.bearing - mHeading);
        }
        if (all || mTracker.target < 0 || !mHasFix) {
            tx = w * 0.06;
            tw = w * 0.88;
        }
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        var f1 = fit(dc, line1, [Graphics.FONT_LARGE, Graphics.FONT_MEDIUM, Graphics.FONT_SMALL, Graphics.FONT_TINY, Graphics.FONT_XTINY], tw, hh * 0.26);
        dc.drawText(tx, hh * 0.30, f1, cut(dc, line1, f1, tw), Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        var sp = line2.find(" ");
        if (mTracker.target >= 0 && mHasFix && sp != null) {
            // distance: digits in a number font, unit after it in a text font
            var num = line2.substring(0, sp);
            var unit = line2.substring(sp + 1, line2.length());
            var fu = fit(dc, unit, [Graphics.FONT_MEDIUM, Graphics.FONT_SMALL, Graphics.FONT_TINY], tw * 0.25, hh * 0.22);
            var uw = dc.getTextWidthInPixels(" " + unit, fu);
            var fn = fit(dc, num, [Graphics.FONT_NUMBER_HOT, Graphics.FONT_NUMBER_MEDIUM, Graphics.FONT_NUMBER_MILD,
                Graphics.FONT_LARGE, Graphics.FONT_MEDIUM], tw - uw, hh * 0.46);
            var nw = dc.getTextWidthInPixels(num, fn);
            dc.drawText(tx, hh * 0.68, fn, num, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
            // unit sits on the digits' baseline
            var nh = Graphics.getFontAscent(fn);
            dc.drawText(tx + nw, hh * 0.68 + nh / 2 - Graphics.getFontAscent(fu), fu, " " + unit, Graphics.TEXT_JUSTIFY_LEFT);
        } else {
            var f2 = fit(dc, line2, [Graphics.FONT_LARGE, Graphics.FONT_MEDIUM, Graphics.FONT_SMALL, Graphics.FONT_TINY], tw, hh * 0.42);
            dc.drawText(tx, hh * 0.68, f2, line2, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        }
    }

    static function drawArrow(dc as Graphics.Dc, cx as Numeric, cy as Numeric, size as Numeric, a as Float) as Void {
        var s = Math.sin(a);
        var c = Math.cos(a);
        // tip, right wing, notch, left wing (y up = ahead)
        var pts = [[0.0, -1.0], [0.62, 0.8], [0.0, 0.42], [-0.62, 0.8]];
        var poly = [];
        for (var i = 0; i < pts.size(); i++) {
            var x = pts[i][0] * size;
            var y = pts[i][1] * size;
            poly.add([cx + x * c - y * s, cy + x * s + y * c]);
        }
        dc.setColor(C_GOLD, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon(poly);
    }

    // One row of stamps around the target, for half-height fields.
    hidden function drawRow(dc as Graphics.Dc, r as Number, y0 as Number, w as Number, h as Number) as Void {
        var ids = Centers.ROUTE_BOOTHS[r];
        var n = ids.size();
        var d = (h - y0) * 0.80;
        if (d > w / 4.8) {
            d = w / 4.8;
        }
        var k = (w / (d * 1.12)).toNumber();
        if (k > n) {
            k = n;
        }
        if (k < 1) {
            return;
        }
        // window of k booths, keeping the target in view
        var t = ids.indexOf(mTracker.target);
        var first = (t < 0) ? 0 : t - k / 2;
        if (first > n - k) {
            first = n - k;
        }
        if (first < 0) {
            first = 0;
        }
        var step = w.toFloat() / k;
        var f = labelFont(dc, ids, d);
        for (var i = 0; i < k; i++) {
            drawStamp(dc, step * (i + 0.5), y0 + (h - y0) / 2.0, d, ids[first + i], f);
        }
    }

    // One font for every label of a route, so the stamps match: the largest that fits the
    // longest label inside the inner ring of a stamp of diameter d.
    hidden function labelFont(dc as Graphics.Dc, ids as Array<Number>, d as Numeric) as Graphics.FontType {
        var fonts = [Graphics.FONT_MEDIUM, Graphics.FONT_SMALL, Graphics.FONT_TINY, Graphics.FONT_XTINY];
        var wmax = InkStamp.innerWidth(d);
        var best = 0;
        for (var i = 0; i < ids.size(); i++) {
            var t = label(ids[i]);
            while (best < fonts.size() - 1) {
                var dim = dc.getTextDimensions(t, fonts[best]);
                if (dim[0] <= wmax && dim[1] * 0.8 <= d * 0.34) {
                    break;
                }
                best++;
            }
        }
        return fonts[best];
    }

    // A booth's stamp: worn red ink when stamped, a dashed circle when not.
    hidden function drawStamp(dc as Graphics.Dc, cx as Numeric, cy as Numeric, d as Numeric, id as Number, f as Graphics.FontType) as Void {
        var got = mTracker.got[id];
        var label = label(id);
        var pw = (d / 22).toNumber();
        if (pw < 2) {
            pw = 2;
        }
        var r = d / 2 - pw;
        if (got != 0) {
            var date = (d >= 50 && got > 1) ? dateText(got) : null;   // 1: stamped before the app
            InkStamp.draw(dc, cx, cy, d, label, date, id, f);
        } else {
            dc.setColor(C_EMPTY, Graphics.COLOR_TRANSPARENT);
            dc.setPenWidth(pw);
            for (var a = 0; a < 360; a += 15) {
                dc.drawArc(cx, cy, r, Graphics.ARC_COUNTER_CLOCKWISE, a, a + 8);
            }
            dc.setPenWidth(1);
            dc.setColor(C_EMPTY_TEXT, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, cy, f, cut(dc, label, f, d * 0.78), Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        }
        if (id == mTracker.target && mHasFix) {
            // the booth we are heading to
            dc.setColor(C_GOLD, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(cx + r * 0.75, cy - r * 0.75, pw * 2.2);
        }
    }
}

// Worn rubber-stamp drawing shared by the page and the alert.
module InkStamp {

    // Ring, label and optional date in C_INK, then specks of paper colour knocked out of
    // the ring so it looks hand-stamped. seed keeps the specks the same between frames.
    // Width available for the label inside the inner ring.
    function innerWidth(d as Numeric) as Float {
        var pw = (d / 20).toNumber();
        if (pw < 2) {
            pw = 2;
        }
        return ((d / 2 - pw * 3) * 2 * 0.80).toFloat();
    }

    // font: label font, or null to pick the largest that fits.
    function draw(dc as Graphics.Dc, cx as Numeric, cy as Numeric, d as Numeric, label as String,
            date as String?, seed as Number, font as Graphics.FontType?) as Void {
        var ink = C_INK;
        var paper = C_CREAM;
        var pw = (d / 20).toNumber();
        if (pw < 2) {
            pw = 2;
        }
        var r = d / 2 - pw;
        var ri = r - pw * 2;
        dc.setColor(ink, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(pw);
        dc.drawCircle(cx, cy, r);
        dc.setPenWidth((pw / 2 > 1) ? pw / 2 : 1);
        dc.drawCircle(cx, cy, ri);
        dc.setPenWidth(1);

        var inner = ri * 2 * 0.80;
        var ly = (date != null) ? cy - d * 0.06 : cy;
        var f = (font != null) ? font : StampRiderView.fit(dc, label, [Graphics.FONT_LARGE, Graphics.FONT_MEDIUM,
            Graphics.FONT_SMALL, Graphics.FONT_TINY, Graphics.FONT_XTINY], inner, d * 0.34);
        dc.drawText(cx, ly, f, StampRiderView.cut(dc, label, f, inner), Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        if (date != null) {
            var fd = StampRiderView.fit(dc, date, [Graphics.FONT_SMALL, Graphics.FONT_TINY, Graphics.FONT_XTINY], inner * 0.8, d * 0.16);
            dc.drawText(cx, cy + d * 0.22, fd, date, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        }

        // worn ink: small paper-coloured specks on the rings
        dc.setColor(paper, Graphics.COLOR_TRANSPARENT);
        var n = (d / 3).toNumber();
        var h = seed * 7919 + 17;
        for (var i = 0; i < n; i++) {
            h = (h * 1103515245 + 12345) & 0x7FFFFFFF;
            var a = (h % 3600) / 3600.0 * 2 * Math.PI;
            var rr = ((h / 3600) % 2 == 0) ? r + ((h / 7200) % 3 - 1) * pw * 0.3 : ri;
            var s = 1 + (h / 21600) % ((pw > 3) ? 3 : 2);
            dc.fillRectangle(cx + rr * Math.cos(a) - s / 2, cy + rr * Math.sin(a) - s / 2, s, s);
        }
    }
}

// Shown for a few seconds when a booth is stamped (CIQ 3.2+): a big ink stamp on cream paper.
class StampAlert extends WatchUi.DataFieldAlert {

    hidden var mName as String;
    hidden var mDate as String;
    hidden var mTitle as String;
    hidden var mFull as String;
    hidden var mLine as String;

    // name: stamp label, full: full booth name, line: route progress
    function initialize(name as String, date as String, title as String, full as String, line as String) {
        DataFieldAlert.initialize();
        mName = name;
        mDate = date;
        mTitle = title;
        mFull = full;
        mLine = line;
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        if (dc has :setAntiAlias) {
            dc.setAntiAlias(true);
        }
        dc.setColor(C_CREAM, C_CREAM);
        dc.clear();
        var d = (w < h * 0.56) ? w * 0.74 : h * 0.44;
        InkStamp.draw(dc, w / 2, h * 0.34, d, mName, mDate, 7, null);
        dc.setColor(C_INK, Graphics.COLOR_TRANSPARENT);
        var f = StampRiderView.fit(dc, mTitle, [Graphics.FONT_LARGE, Graphics.FONT_MEDIUM], w * 0.9, h * 0.12);
        dc.drawText(w / 2, h * 0.68, f, mTitle, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setColor(C_SUB, Graphics.COLOR_TRANSPARENT);
        var f2 = StampRiderView.fit(dc, mFull, [Graphics.FONT_SMALL, Graphics.FONT_TINY, Graphics.FONT_XTINY], w * 0.92, h * 0.08);
        dc.drawText(w / 2, h * 0.80, f2, StampRiderView.cut(dc, mFull, f2, w * 0.92), Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.drawText(w / 2, h * 0.89, Graphics.FONT_SMALL, mLine, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }
}

// Shown instead of the stamp when a route is finished: a gold medal on a ribbon.
class MedalAlert extends WatchUi.DataFieldAlert {

    hidden var mRoute as String;
    hidden var mDate as String;
    hidden var mTitle as String;
    hidden var mFull as String;
    hidden var mLine as String;

    // route: short route name on the medal, full: booth stamped last, line: routes and stamps
    function initialize(route as String, date as String, title as String, full as String, line as String) {
        DataFieldAlert.initialize();
        mRoute = route;
        mDate = date;
        mTitle = title;
        mFull = full;
        mLine = line;
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        if (dc has :setAntiAlias) {
            dc.setAntiAlias(true);
        }
        dc.setColor(C_CREAM, C_CREAM);
        dc.clear();
        var d = (w < h * 0.56) ? w * 0.62 : h * 0.38;
        var cx = w / 2.0;
        var cy = h * 0.38;
        var r = d / 2;

        // ribbon: two bands from the top edge down behind the medal
        var bw = d * 0.30;
        dc.setColor(C_NAVY, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon([[cx - d * 0.62, 0], [cx - d * 0.62 + bw, 0], [cx + bw * 0.5, cy - r * 0.5], [cx - bw * 0.5, cy - r * 0.5]]);
        dc.setColor(C_INK, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon([[cx + d * 0.62 - bw, 0], [cx + d * 0.62, 0], [cx + bw * 0.5, cy - r * 0.5], [cx - bw * 0.5, cy - r * 0.5]]);

        // medal: dark gold rim, gold face, thin inner ring, route name and date
        dc.setColor(C_MEDAL_RIM, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(cx, cy, r);
        dc.setColor(C_GOLD, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(cx, cy, r * 0.86);
        var pw = (d / 40).toNumber();
        dc.setPenWidth(pw > 1 ? pw : 1);
        dc.setColor(C_MEDAL_RIM, Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(cx, cy, r * 0.74);
        dc.setPenWidth(1);
        var inner = r * 0.74 * 2 * 0.82;
        dc.setColor(C_NAVY, Graphics.COLOR_TRANSPARENT);
        var f = StampRiderView.fit(dc, mRoute, [Graphics.FONT_LARGE, Graphics.FONT_MEDIUM, Graphics.FONT_SMALL,
            Graphics.FONT_TINY, Graphics.FONT_XTINY], inner, d * 0.26);
        dc.drawText(cx, cy - d * 0.05, f, StampRiderView.cut(dc, mRoute, f, inner), Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        var fd = StampRiderView.fit(dc, mDate, [Graphics.FONT_SMALL, Graphics.FONT_TINY, Graphics.FONT_XTINY], inner * 0.7, d * 0.14);
        dc.setColor(C_MEDAL_RIM, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, cy + d * 0.20, fd, mDate, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        dc.setColor(C_INK, Graphics.COLOR_TRANSPARENT);
        var ft = StampRiderView.fit(dc, mTitle, [Graphics.FONT_LARGE, Graphics.FONT_MEDIUM, Graphics.FONT_SMALL], w * 0.92, h * 0.12);
        dc.drawText(w / 2, h * 0.68, ft, StampRiderView.cut(dc, mTitle, ft, w * 0.92), Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setColor(C_SUB, Graphics.COLOR_TRANSPARENT);
        var f2 = StampRiderView.fit(dc, mFull, [Graphics.FONT_SMALL, Graphics.FONT_TINY, Graphics.FONT_XTINY], w * 0.92, h * 0.08);
        dc.drawText(w / 2, h * 0.80, f2, StampRiderView.cut(dc, mFull, f2, w * 0.92), Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        var f3 = StampRiderView.fit(dc, mLine, [Graphics.FONT_SMALL, Graphics.FONT_TINY, Graphics.FONT_XTINY], w * 0.94, h * 0.08);
        dc.drawText(w / 2, h * 0.89, f3, mLine, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }
}
