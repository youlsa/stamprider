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

// Passport look
const C_NAVY = 0x203663;
const C_CREAM = 0xFAF3E4;
const C_INK = 0xBE1E2D;
const C_GOLD = 0xFFD54F;
const C_EMPTY = 0xC8B9A0;      // dashed circle of a booth not stamped yet
const C_EMPTY_TEXT = 0xA8987E;
const C_SUB = 0x786450;

// Stamp Rider data field: a passport page. The navy header points to the nearest booth not
// stamped yet; below it are the stamps of the current route. Riding within the stamp radius
// of a booth stamps it, with an ink-stamp alert.
class StampRiderView extends WatchUi.DataField {

    hidden var mTracker as StampTracker;
    hidden var mKorean as Boolean;
    hidden var mHasFix = false;
    hidden var mHeading = 0.0f;     // radians, direction of travel
    hidden var mRoute = -1;         // preferred route from settings, -1 = any
    hidden var mRideStamps = 0;     // booths stamped during this activity
    hidden var mRideField = null;   // FIT session fields (null where not supported)
    hidden var mTotalField = null;

    function initialize() {
        DataField.initialize();
        mTracker = new StampTracker();
        if (SHOT_GOT.size() > 0) {
            mTracker.preset(SHOT_GOT);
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
        if (mTotalField != null) {
            updateFit();
        }
    }

    function compute(info as Activity.Info) as Void {
        var lat;
        var lon;
        if (SHOT_LAT != 0) {
            lat = SHOT_LAT;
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
        }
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

    hidden function alertFor(id as Number, r as Number) as StampAlert {
        var p = mTracker.routeProgress(r);
        var title = mKorean ? "도장 쾅!" : "Stamped!";
        var line = routeName(r) + " " + p[0] + "/" + p[1];
        if (p[0] == p[1]) {
            // the last booth of a route
            title = mKorean ? routeName(r) + " 완주!" : routeName(r) + " done!";
            line = (mKorean ? "전체 " : "total ") + mTracker.totalGot() + "/" + Centers.COUNT;
        }
        return new StampAlert(label(id), dateText(StampTracker.today()), title, name(id), line);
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

        // full page when taller than wide, header + one row of stamps in a half field,
        // header only in smaller fields
        var hh;
        if (h > w) {
            hh = (h * 0.33).toNumber();
        } else if (h * 100 > w * 45) {
            hh = (h * 0.56).toNumber();
        } else {
            hh = h;
        }
        drawHeader(dc, w, hh);

        var r = mTracker.shownRoute;
        if (h > w) {
            var p = mTracker.routeProgress(r);
            var title = mKorean
                ? routeName(r) + " 자전거길  " + p[0] + "/" + p[1] + "   전체 " + mTracker.totalGot() + "/" + Centers.COUNT
                : routeName(r) + "  " + p[0] + "/" + p[1] + "   total " + mTracker.totalGot() + "/" + Centers.COUNT;
            var top = hh + (h - hh) * 0.11;
            var f = fit(dc, title, [Graphics.FONT_TINY, Graphics.FONT_XTINY], w * 0.94, h * 0.06);
            dc.setColor(C_SUB, Graphics.COLOR_TRANSPARENT);
            dc.drawText(w / 2, top, f, title, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
            drawGrid(dc, r, 0, (top + h * 0.04).toNumber(), w, h);
        } else if (hh < h) {
            drawRow(dc, r, hh, w, h);
        }
    }

    hidden function drawHeader(dc as Graphics.Dc, w as Number, hh as Number) as Void {
        dc.setColor(C_NAVY, C_NAVY);
        dc.fillRectangle(0, 0, w, hh);
        var tx = w * 0.33;
        var tw = w * 0.64;
        var line1;
        var line2;
        if (mTracker.target < 0) {
            line1 = mKorean ? "모든 도장 완료!" : "All stamped!";
            line2 = mTracker.totalGot() + "/" + Centers.COUNT;
        } else if (!mHasFix) {
            line1 = mKorean ? "GPS 기다리는 중" : "Waiting for GPS";
            line2 = "- - -";
        } else {
            line1 = name(mTracker.target);
            line2 = distanceText(mTracker.distance);
            var size = (hh * 0.30 < w * 0.12) ? hh * 0.30 : w * 0.12;
            drawArrow(dc, w * 0.17, hh * 0.52, size, mTracker.bearing - mHeading);
        }
        if (mTracker.target < 0 || !mHasFix) {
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

    // All stamps of a route in a grid filling x0..x1, y0..y1.
    hidden function drawGrid(dc as Graphics.Dc, r as Number, x0 as Number, y0 as Number, x1 as Number, y1 as Number) as Void {
        var ids = Centers.ROUTE_BOOTHS[r];
        var n = ids.size();
        var cols = (n <= 4) ? 2 : ((n <= 9) ? 3 : 4);
        var rows = (n + cols - 1) / cols;
        var cw = (x1 - x0) / cols;
        var ch = (y1 - y0) / rows;
        var d = ((cw < ch) ? cw : ch) * 0.88;
        var f = labelFont(dc, ids, d);
        for (var i = 0; i < n; i++) {
            var col = i % cols;
            var row = i / cols;
            // centre a short last row
            var inRow = (row == rows - 1) ? n - row * cols : cols;
            var cx = x0 + (x1 - x0) / 2 + (col - (inRow - 1) / 2.0) * cw;
            var cy = y0 + ch * (row + 0.5);
            drawStamp(dc, cx, cy, d, ids[i], f);
        }
    }

    // One row of stamps around the target, for half-height fields.
    hidden function drawRow(dc as Graphics.Dc, r as Number, y0 as Number, w as Number, h as Number) as Void {
        var ids = Centers.ROUTE_BOOTHS[r];
        var n = ids.size();
        var d = (h - y0) * 0.80;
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
