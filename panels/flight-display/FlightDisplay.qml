// SPDX-License-Identifier: Apache-2.0
//
// Flight display instrument panel for QGroundControl (written against 5.1.5).
//
// Loaded through the Fly View "instrumentQmlFile2" setting. It draws:
//   - a flight display (ground speed, attitude, altitude, climb/descent, compass tape)
//   - a status bar that runs along the bottom edge, to the right of the video window
//
// Colors follow QGC's Color Scheme setting: Outdoor = day, Indoor = night.

import QtQuick
import QtQuick.Shapes

import QGroundControl
import QGroundControl.Controls

Item {
    id: panel

    // ---- Settings you may want to change -------------------------------------------------

    property real climbFullScale:        3.0    // m/s at which the climb arrow reaches full length
    property real levelBand:             0.15   // m/s, climb rates below this show as LEVEL
    property real lowBatteryPercent:     20     // battery cell turns red at or below this
    property real   vtxHotTemp:          80     // degrees C, video transmitter cell turns red at or above this
    property string vtxTempUrl:          "http://10.5.0.10:8077/cgi-bin/temp"   // see wyvern/, "" turns it off
    property bool hideStockTelemetryBar: true   // QGC's own values bar sits where the status bar goes

    // ---- Interface that QGC's FlyViewInstrumentPanel reads -------------------------------

    property real extraInset:            0
    property real extraValuesWidth:      0

    width:  380 * u
    height: 320 * u - b     // 258 display + 62 bar, sharing one border

    // ---- Scale ---------------------------------------------------------------------------

    // The design is drawn on a grid where QGC's default text height is 18 units.
    readonly property real _wantedUnit: ScreenTools.defaultFontPixelHeight / 18
    readonly property real u: _layer ? Math.max(0.5, Math.min(_wantedUnit, _layer.width * 0.45 / 380, _layer.height * 0.6 / 320)) : _wantedUnit

    // Outer border and divider lines, in whole pixels so they stay sharp
    readonly property real b: Math.max(1, Math.round(2 * u))
    readonly property real g: Math.max(1, Math.round(u))

    // ---- Where the status bar starts -----------------------------------------------------

    // These ids belong to QGC's FlyView.qml and FlyViewWidgetLayer.qml. If a QGC update renames
    // them, the bar falls back to the width of the flight display.
    readonly property var  _row:      typeof bottomRightRowLayout !== "undefined" ? bottomRightRowLayout : null
    readonly property var  _layer:    _row ? _row.parent : null
    readonly property var  _pip:      typeof _pipView !== "undefined" ? _pipView : null
    readonly property real _pipRight: _pip && _pip.visible ? _pip.x + (_pip._isExpanded === false ? ScreenTools.defaultFontPixelHeight * 2.5 : _pip.width) : 0
    readonly property real _barLeft:  _layer && _pipRight > 0 ? Math.max(0, _pipRight + 12 * u - _layer.x) : 0
    readonly property real _barWidth: _layer ? Math.max(width, _layer.width - _barLeft) : width

    // ---- Vehicle data --------------------------------------------------------------------

    readonly property var  _vehicle:     QGroundControl.multiVehicleManager.activeVehicle
    readonly property bool _linkLost:    _vehicle ? _vehicle.vehicleLinkManager.communicationLost : false
    readonly property var  _battery:     _vehicle && _vehicle.batteries.count > 0 ? _vehicle.batteries.get(0) : null
    readonly property var  _gimbal:      _vehicle && _vehicle.gimbalController ? _vehicle.gimbalController.activeGimbal : null

    readonly property real _roll:        _num(_vehicle ? _vehicle.roll.rawValue : 0, 0)
    readonly property real _pitch:       _num(_vehicle ? _vehicle.pitch.rawValue : 0, 0)
    readonly property real _heading:     _num(_vehicle ? _vehicle.heading.rawValue : NaN, NaN)
    readonly property real _climb:       _num(_vehicle ? _vehicle.climbRate.rawValue : NaN, NaN)
    // QGC reports home as 0 ft away, due north, until it has both positions
    readonly property bool _homeKnown:   _vehicle ? _vehicle.homePosition.isValid && _vehicle.coordinate.isValid : false
    readonly property real _homeBearing: _num(_homeKnown ? _vehicle.headingToHome.rawValue : NaN, NaN)

    readonly property bool _climbKnown:  !isNaN(_climb)
    // QGC has one speed unit for everything, so climb would show in mph or km/h. Use the altitude unit per second.
    readonly property bool _feet:        _vehicle ? _vehicle.altitudeRelative.units === "ft" : false
    readonly property real _climbShown:  _climb * (_feet ? 3.28084 : 1)
    readonly property bool _level:       !_climbKnown || Math.abs(_climb) < levelBand
    readonly property bool _climbing:    !_level && _climb > 0

    readonly property int  _chargeState: _battery ? _num(_battery.chargeState.rawValue, 0) : 0
    readonly property real _batteryPct:  _battery ? _num(_battery.percentRemaining.rawValue, NaN) : NaN
    // Charge states 2 to 6 are Low, Critical, Emergency, Failed and Unhealthy.
    readonly property bool _lowBattery:  (_chargeState >= 2 && _chargeState <= 6) || _batteryPct <= lowBatteryPercent

    function _num(v, fallback) {
        const n = Number(v)
        return v === undefined || v === null || !isFinite(n) ? fallback : n
    }

    // Value in the units chosen in QGC, or "--" when the vehicle does not send it.
    function _text(fact, decimals) {
        if (!fact) return "--"
        const n = _num(fact.value, NaN)
        if (isNaN(n)) return "--"
        const s = n.toFixed(decimals)
        return Number(s) === 0 ? (0).toFixed(decimals) : s.replace("-", "\u2212")
    }

    function _unit(fact) {
        return fact ? fact.units : ""
    }

    function _time(t) {
        if (isNaN(t)) return "--"
        const s = Math.floor(t), h = Math.floor(s / 3600), m = Math.floor(s / 60) % 60
        const pad = (x) => (x < 10 ? "0" : "") + x
        return (h > 0 ? h + ":" + pad(m) : m) + ":" + pad(s % 60)
    }

    // Flight time, counted from arming as QGC does. QGC's own value can only be reached through
    // getFact(). Do not use that here: the script engine then takes ownership of the Fact, frees it,
    // and QGC crashes. NaN means the panel was loaded, or switched to this vehicle, after arming.
    property real _armedSeconds: NaN
    property real _lastTick:     0

    function _resetTimer() {
        _armedSeconds = _vehicle && !_vehicle.armed ? 0 : NaN
    }

    on_VehicleChanged: _resetTimer()

    Connections {
        target: panel._vehicle
        function onArmedChanged() {
            if (panel._vehicle.armed) {
                panel._lastTick = Date.now()
                panel._armedSeconds = 0
            }
        }
    }

    Timer {
        interval: 500; repeat: true
        running:  panel._vehicle !== null && panel._vehicle.armed && !isNaN(panel._armedSeconds)
        onTriggered: {
            // Adds up short steps, so a system clock correction in flight cannot jump the time
            const now = Date.now(), step = (now - panel._lastTick) / 1000
            panel._armedSeconds += step > 0 && step < 5 ? step : 0.5
            panel._lastTick = now
        }
    }

    // ---- Video transmitter temperature ---------------------------------------------------

    // The Wyvern Link answers with {"soc": 46, "radio": 39} over the WFB-ng tunnel. The hotter one is
    // shown. The cell appears after the first answer, then shows "--" when there is none for 5 seconds.
    property bool _vtxSeen:    false
    property real _vtxTemp:    NaN
    property int  _vtxAge:     0
    property var  _vtxRequest: null
    property int  _vtxWaiting: 0
    readonly property bool _vtxHot: _vtxTemp >= vtxHotTemp

    function _vtxReading(text) {
        try {
            const data = JSON.parse(text)
            const ok = [data.soc, data.radio].filter((t) => typeof t === "number" && t > -40 && t < 200)
            return ok.length > 0 ? Math.max(...ok) : NaN
        } catch (e) {
            return NaN
        }
    }

    function _vtxPoll() {
        const request = new XMLHttpRequest()
        _vtxRequest = request
        _vtxWaiting = 0
        request.onreadystatechange = function() {
            if (request.readyState !== XMLHttpRequest.DONE || panel._vtxRequest !== request) return
            panel._vtxRequest = null
            const reading = request.status === 200 ? panel._vtxReading(request.responseText) : NaN
            if (!isNaN(reading)) {
                panel._vtxTemp = reading
                panel._vtxAge  = 0
                panel._vtxSeen = true
            }
        }
        request.open("GET", vtxTempUrl)
        request.send()
    }

    Timer {
        interval: 1000; repeat: true; triggeredOnStart: true
        running:  panel.vtxTempUrl !== ""
        property bool pollNow: true
        onTriggered: {
            if (++panel._vtxAge > 5) panel._vtxTemp = NaN
            if (panel._vtxRequest && ++panel._vtxWaiting >= 4) {
                const stuck = panel._vtxRequest
                panel._vtxRequest = null    // first, so its handler ignores the abort
                stuck.abort()
            }
            if (pollNow && !panel._vtxRequest) panel._vtxPoll()
            pollNow = !pollNow
        }
    }

    // Shortest signed angle from the nose to a bearing, -180 to 180.
    function _relative(bearing) {
        return ((bearing - _heading) % 360 + 540) % 360 - 180
    }

    // ---- Colors --------------------------------------------------------------------------

    QGCPalette { id: qgcPal }

    readonly property bool _night: qgcPal.globalTheme === QGCPalette.Dark

    readonly property color cBg:         _night ? "#0A0A0A" : "#FFFFFF"
    readonly property color cInk:        _night ? "#D98A2B" : "#000000"
    readonly property color cFrame:      _night ? "#5A3A12" : "#000000"
    readonly property color cSky:        _night ? "#14202B" : "#CFE8FF"
    readonly property color cGround:     _night ? "#2E1C08" : "#3B2400"
    readonly property color cHorizon:    _night ? "#FFB347" : "#000000"
    readonly property color cPitchUp:    _night ? "#D98A2B" : "#000000"
    readonly property color cPitchDown:  _night ? "#D98A2B" : "#FFFFFF"
    readonly property color cCraft:      _night ? "#FFB347" : "#FFD400"
    readonly property color cHome:       _night ? "#D98A2B" : "#0047B3"
    readonly property color cHomeText:   _night ? "#0A0A0A" : "#FFFFFF"
    readonly property color cBox:        _night ? "#3A260C" : "#000000"
    readonly property color cBoxText:    _night ? "#FFB347" : "#FFFFFF"
    readonly property color cClimb:      _night ? "#3A260C" : "#0047B3"
    readonly property color cClimbText:  _night ? "#FFB347" : "#FFFFFF"
    readonly property color cDescent:    _night ? "#D98A2B" : "#FF9A1F"
    readonly property color cDescentText:_night ? "#0A0A0A" : "#000000"
    readonly property color cAlert:      _night ? "#A3211A" : "#B00000"
    readonly property color cAlertText:  _night ? "#FFE3CF" : "#FFFFFF"

    // ---- QGC's own values bar ------------------------------------------------------------

    property var _hiddenBar: null

    function _applyStockBar() {
        if (!hideStockTelemetryBar || !_row || _hiddenBar) return
        for (let i = 0; i < _row.children.length; i++) {
            const item = _row.children[i]
            if (item.factValueGrid !== undefined && item.visible) {
                item.visible = false
                _hiddenBar = item
                return
            }
        }
    }

    Component.onCompleted:   { _applyStockBar(); _resetTimer() }
    Component.onDestruction: {
        if (_hiddenBar) _hiddenBar.visible = true
        const pending = _vtxRequest
        _vtxRequest = null
        if (pending) pending.abort()
    }

    // ---- Building blocks -----------------------------------------------------------------

    // QGC ships Open Sans only up to semibold, and Qt fakes anything heavier by smearing the letters.
    // This loads the real bold. If the file is missing, the panel uses QGC's semibold instead.
    FontLoader { id: boldFont; source: "fonts/OpenSans-Bold.ttf" }

    component PanelText: Text {
        color:          panel.cInk
        font.family:    boldFont.status === FontLoader.Ready ? boldFont.name : ScreenTools.normalFontFamily
        font.weight:    boldFont.status === FontLoader.Ready ? Font.Bold : Font.DemiBold
        font.pixelSize: 15 * panel.u
        textFormat:     Text.PlainText
    }

    component Triangle: Shape {
        id: tri
        property color fill: panel.cInk
        property bool  down: false
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: tri.fill; strokeWidth: -1
            startX: 0; startY: tri.down ? 0 : tri.height
            PathLine { x: tri.width;     y: tri.down ? 0 : tri.height }
            PathLine { x: tri.width / 2; y: tri.down ? tri.height : 0 }
            PathLine { x: 0;             y: tri.down ? 0 : tri.height }
        }
    }

    // ======================================================================================
    // Flight display
    // ======================================================================================

    Rectangle {
        id:                display
        width:             380 * u
        height:            258 * u
        color:             cFrame
        topLeftRadius:     12 * u
        topRightRadius:    12 * u

        DeadMouseArea { anchors.fill: parent }

        // ---- Ground speed ----
        Rectangle {
            id:            speedCell
            x: b; y: b; width: 95 * u; height: 184 * u
            color:         cBg
            topLeftRadius: 12 * u - b

            readonly property var fact: _vehicle ? _vehicle.groundSpeed : null

            Column {
                x: 8 * u; width: parent.width - 12 * u
                anchors.verticalCenter: parent.verticalCenter
                PanelText { text: qsTr("GND SPD") }
                PanelText {
                    width:            parent.width
                    font.pixelSize:   52 * u
                    fontSizeMode:     Text.HorizontalFit
                    minimumPixelSize: 20 * u
                    text:             _text(speedCell.fact, speedCell.fact && speedCell.fact.units === "m/s" ? 1 : 0)
                }
                PanelText { font.pixelSize: 18 * u; text: _unit(speedCell.fact) }
            }
        }

        // ---- Attitude ----
        Rectangle {
            id:     attitude
            x: speedCell.x + speedCell.width + g; y: b; width: 139 * u; height: 184 * u
            color:  cSky
            clip:   true

            readonly property real perDegree: 3 * u

            Item {
                anchors.centerIn: parent
                rotation:         -panel._roll

                Item {
                    y: panel._pitch * attitude.perDegree

                    Rectangle { x: -200 * u; width: 400 * u; height: 600 * u; color: cGround }
                    Rectangle { x: -200 * u; y: -2 * u; width: 400 * u; height: 4 * u; color: cHorizon; antialiasing: true }

                    Repeater {
                        model: 18   // every 10 degrees from -90 to 90, without 0
                        Item {
                            required property int index
                            readonly property int  deg:   index < 9 ? (index + 1) * 10 : (8 - index) * 10
                            readonly property real reach: deg % 20 === 0 ? 30 : 18
                            y: -deg * attitude.perDegree
                            Rectangle {
                                x: -parent.reach * u; y: -2 * u
                                width: 2 * parent.reach * u; height: 4 * u
                                color: parent.deg > 0 ? cPitchUp : cPitchDown
                                antialiasing: true
                            }
                            PanelText {
                                visible:                parent.deg % 20 === 0
                                x:                      34 * u
                                anchors.verticalCenter: parent.verticalCenter
                                color:                  parent.deg > 0 ? cPitchUp : cPitchDown
                                text:                   Math.abs(parent.deg)
                            }
                        }
                    }
                }
            }

            // Aircraft symbol, fixed in the middle
            Shape {
                anchors.fill:          parent
                preferredRendererType: Shape.CurveRenderer
                component Wings: ShapePath {
                    property real cx: attitude.width / 2
                    property real cy: attitude.height / 2
                    property real span: 60
                    fillColor: "transparent"; capStyle: ShapePath.FlatCap; joinStyle: ShapePath.MiterJoin
                    startX: cx - span * u; startY: cy
                    PathLine { relativeX: (span - 20) * u; relativeY: 0 }
                    PathLine { relativeX: 20 * u;  relativeY: 15 * u }
                    PathLine { relativeX: 20 * u;  relativeY: -15 * u }
                    PathLine { relativeX: (span - 20) * u; relativeY: 0 }
                }
                Wings { span: 62; strokeWidth: 12 * u; strokeColor: "#000000" }
                Wings { strokeWidth: 7 * u; strokeColor: cCraft }
            }

            // Frozen data must not look live
            Rectangle {
                visible: !panel._vehicle || panel._linkLost
                width:   parent.width; height: 34 * u
                color:   panel._linkLost ? cAlert : cBox
                PanelText {
                    anchors.centerIn: parent
                    color:            panel._linkLost ? cAlertText : cBoxText
                    text:             panel._linkLost ? qsTr("LINK LOST") : qsTr("NO VEHICLE")
                }
            }
        }

        // ---- Altitude ----
        Rectangle {
            id:     altitudeCell
            x: attitude.x + attitude.width + g; y: b; width: 105 * u; height: 101 * u
            color:  cBg

            readonly property var fact: _vehicle ? _vehicle.altitudeRelative : null

            PanelText { x: 8 * u; y: 7 * u; text: qsTr("ALT") + " " + _unit(altitudeCell.fact) }
            PanelText {
                x: 8 * u; y: 26 * u; width: parent.width - 12 * u
                font.pixelSize:   50 * u
                fontSizeMode:     Text.HorizontalFit
                minimumPixelSize: 20 * u
                text:             _text(altitudeCell.fact, 0)
            }
        }

        // ---- Climb / descent ----
        Rectangle {
            id:     climbCell
            x: altitudeCell.x; y: b + 101 * u + g; width: 105 * u; height: 83 * u - g
            color:  _level ? cBg : _climbing ? cClimb : cDescent

            readonly property color textColor: _level ? cInk : _climbing ? cClimbText : cDescentText

            PanelText {
                x: 8 * u; y: 4 * u
                color: climbCell.textColor
                text:  !_climbKnown ? qsTr("CLIMB") : _level ? qsTr("LEVEL") : _climbing ? qsTr("CLIMB") : qsTr("DESCENT")
            }
            Triangle {
                id: climbMark
                visible: !_level
                x: 8 * u; y: 33 * u; width: 20 * u; height: 18 * u
                down: !_climbing; fill: climbCell.textColor
            }
            PanelText {
                x:              _level ? 8 * u : 34 * u
                y:              22 * u
                width:          parent.width - x - 4 * u
                color:          climbCell.textColor
                font.pixelSize: 29 * u
                fontSizeMode:   Text.HorizontalFit
                text:           !_climbKnown ? "--" : _level ? "0" : Math.abs(_climbShown).toFixed(1)
            }
            PanelText { x: 8 * u; y: 58 * u; font.pixelSize: 14 * u; color: climbCell.textColor; text: !_vehicle ? "" : _feet ? "ft/s" : "m/s" }
        }

        // ---- Climb arrow ----
        Rectangle {
            id:             climbBar
            x: altitudeCell.x + altitudeCell.width + g; y: b; width: display.width - b - x; height: 184 * u
            color:          cBg
            topRightRadius: 12 * u - b

            readonly property real mid: height / 2
            readonly property real len: _level ? 0 : Math.min(Math.abs(_climb) / climbFullScale, 1) * 80 * u

            Repeater {
                model: [-80, -40, 40, 80]
                Rectangle {
                    required property real modelData
                    y: climbBar.mid + (modelData - 2) * u; width: 10 * u; height: 4 * u; color: cInk
                }
            }
            Shape {
                visible:               !_level
                anchors.fill:          parent
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    readonly property real dir:  _climbing ? -1 : 1
                    readonly property real neck: climbBar.mid + dir * Math.max(climbBar.len - 14 * u, 0)
                    fillColor: _climbing ? cClimb : cDescent; strokeColor: cInk; strokeWidth: 3 * u
                    startX: 9 * u; startY: climbBar.mid
                    PathLine { x: 9 * u;  y: climbBar.mid + (_climbing ? -1 : 1) * Math.max(climbBar.len - 14 * u, 0) }
                    PathLine { x: 2 * u;  y: climbBar.mid + (_climbing ? -1 : 1) * Math.max(climbBar.len - 14 * u, 0) }
                    PathLine { x: 16 * u; y: climbBar.mid + (_climbing ? -1 : 1) * climbBar.len }
                    PathLine { x: 30 * u; y: climbBar.mid + (_climbing ? -1 : 1) * Math.max(climbBar.len - 14 * u, 0) }
                    PathLine { x: 23 * u; y: climbBar.mid + (_climbing ? -1 : 1) * Math.max(climbBar.len - 14 * u, 0) }
                    PathLine { x: 23 * u; y: climbBar.mid }
                }
            }
            Rectangle { y: climbBar.mid - 3 * u; width: parent.width; height: 6 * u; color: cInk }
        }

        // ---- Compass tape ----
        Rectangle {
            id:     tape
            x: b; y: b + 184 * u + g; width: display.width - 2 * b; height: display.height - b - y
            color:  cBg
            clip:   true

            readonly property bool known:     !isNaN(panel._heading)
            readonly property real perDegree: 3 * u

            Repeater {
                model: 36
                Item {
                    required property int index
                    readonly property int  deg:  index * 10
                    readonly property real rel:  tape.known ? panel._relative(deg) : 999
                    readonly property bool main: deg % 30 === 0
                    visible: Math.abs(rel) < 70
                    x:       tape.width / 2 + rel * tape.perDegree
                    Rectangle { x: -2.5 * u; width: 5 * u; height: (parent.main ? 20 : 12) * u; color: cInk }
                    PanelText {
                        // Hidden where the heading box, home marker or tape edge would cover part of it
                        visible:                  parent.main && Math.abs(parent.rel) > 23 && Math.abs(parent.rel) < 56
                                                  && !(homeMark.visible && Math.abs(parent.rel - homeMark.shown) < (homeMark.pegged ? 15 : 13))
                        anchors.horizontalCenter: parent.horizontalCenter
                        y:                        22 * u
                        font.pixelSize:           24 * u
                        text:                     parent.deg % 90 === 0 ? ["N", "E", "S", "W"][parent.deg / 90] : parent.deg
                    }
                }
            }

            // Home. Stays at the edge of the tape, with an arrow, when home is off to one side.
            Rectangle {
                id: homeMark
                readonly property real rel:    tape.known && !isNaN(panel._homeBearing) ? panel._relative(panel._homeBearing) : NaN
                readonly property real limit:  54
                readonly property bool pegged: Math.abs(rel) > limit
                readonly property bool behindBox: Math.abs(rel) < 22
                readonly property real shown:  Math.max(-limit, Math.min(limit, rel))
                visible: !isNaN(rel) && !behindBox
                x:       tape.width / 2 + shown * tape.perDegree - width / 2
                y:       (pegged ? 20 : 24) * u
                width:   (pegged ? 42 : 30) * u; height: (pegged ? 36 : 30) * u
                radius:  height / 2
                color:   cHome
                border.color: cBg; border.width: 2 * u
                PanelText {
                    anchors.centerIn:             parent
                    anchors.horizontalCenterOffset: homeMark.pegged ? (homeMark.rel > 0 ? -6 : 6) * u : 0
                    color: cHomeText; font.pixelSize: 19 * u; text: "H"
                }
                Triangle {
                    visible: homeMark.pegged
                    width: 12 * u; height: 9 * u
                    rotation: homeMark.rel > 0 ? 90 : -90
                    anchors.verticalCenter: parent.verticalCenter
                    x: homeMark.rel > 0 ? parent.width - 17 * u : 5 * u
                    fill: cHomeText
                }
            }

            // Heading box
            Triangle {
                visible: !homeDot.visible
                anchors.horizontalCenter: parent.horizontalCenter
                y: 2 * u; width: 26 * u; height: 15 * u; fill: cBox
            }
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                y: 16 * u; width: 100 * u; height: 48 * u; color: cBox
                PanelText {
                    anchors.centerIn: parent
                    color: cBoxText; font.pixelSize: 40 * u
                    text:  tape.known ? (Math.round(panel._heading) % 360) + "\u00B0" : "--"
                }
            }

            // Flying towards home: the marker moves above the heading box so it is never covered
            Rectangle {
                id: homeDot
                visible: !isNaN(homeMark.rel) && homeMark.behindBox
                x: tape.width / 2 + homeMark.rel * tape.perDegree - width / 2
                y: 0
                width: 24 * u; height: 18 * u; radius: 5 * u
                color: cHome; border.color: cBg; border.width: 1.5 * u
                PanelText { anchors.centerIn: parent; color: cHomeText; font.pixelSize: 14 * u; text: "H" }
            }
        }
    }

    // ======================================================================================
    // Status bar
    // ======================================================================================

    Rectangle {
        id:                bar
        x:                 panel.width - width
        y:                 258 * u - b
        width:             panel._barWidth
        height:            62 * u
        color:             cFrame
        topLeftRadius:     width > panel.width + 12 * u ? 12 * u : 0
        bottomLeftRadius:  12 * u
        bottomRightRadius: 12 * u

        DeadMouseArea { anchors.fill: parent }

        // In priority order: when space is short, fields drop off the right-hand end.
        readonly property var fields: {
            const v = _vehicle, b = _battery, list = [
                { label: _lowBattery ? qsTr("LOW BATT") : qsTr("BATT"), value: _text(b ? b.voltage : null, 1), unit: "V", alert: _lowBattery },
                { label: qsTr("USED"),      value: _text(b ? b.mahConsumed : null, 0),       unit: "mAh" },
                { label: qsTr("CURRENT"),   value: _text(b ? b.current : null, 1),           unit: "A" },
                { label: qsTr("TIME"),      value: _time(_armedSeconds),           unit: "" },
                { label: qsTr("HOME"),      value: _text(_homeKnown ? v.distanceToHome : null, 0), unit: _unit(v ? v.distanceToHome : null) },
                { label: qsTr("THROTTLE"),  value: _text(v ? v.throttlePct : null, 0),       unit: "%" },
                { label: qsTr("LINK LOSS"), value: v ? _num(v.mavlinkLossPercent, 0).toFixed(0) : "--", unit: "%" }
            ]
            if (_vtxSeen)
                list.splice(4, 0, { label: _vtxHot ? qsTr("VTX HOT") : qsTr("VTX"), value: isNaN(_vtxTemp) ? "--" : _vtxTemp.toFixed(0), unit: "\u00B0C", alert: _vtxHot })
            if (_gimbal) {
                const pitch = _text(_gimbal.absolutePitch, 0)
                list.push({ label: qsTr("GIMBAL"), value: pitch === "--" ? pitch : pitch + "\u00B0", unit: "" })
            }
            return list
        }
        readonly property int  count:     Math.max(1, Math.min(fields.length, Math.floor((width - 4 * u) / (112 * u))))
        readonly property real cellWidth: (width - 2 * b - (count - 1) * g) / count

        Repeater {
            model: bar.count    // a count, so cells update in place instead of being rebuilt
            Rectangle {
                required property int index
                readonly property var  field: bar.fields[index] || ({ label: "", value: "", unit: "" })
                readonly property bool alert: field.alert === true

                x:      b + index * (bar.cellWidth + g)
                y:      b
                width:  bar.cellWidth
                height: bar.height - 2 * b
                color:  alert ? cAlert : cBg
                topLeftRadius:     index === 0 ? Math.max(0, bar.topLeftRadius - b) : 0
                bottomLeftRadius:  index === 0 ? 12 * u - b : 0
                bottomRightRadius: index === bar.count - 1 ? 12 * u - b : 0

                PanelText {
                    x: 10 * u; y: 1 * u
                    font.pixelSize: 14 * u
                    color: parent.alert ? cAlertText : cInk
                    text:  parent.field.label
                }
                PanelText {
                    id: valueText
                    x: 10 * u; y: 17 * u
                    width:            Math.min(implicitWidth, parent.width - 14 * u - unitText.implicitWidth - 4 * u)
                    font.pixelSize:   28 * u
                    fontSizeMode:     Text.HorizontalFit
                    minimumPixelSize: 14 * u
                    color:            parent.alert ? cAlertText : cInk
                    text:             parent.field.value
                }
                PanelText {
                    id: unitText
                    anchors.left:       valueText.right
                    anchors.leftMargin: 4 * u
                    anchors.baseline:   valueText.baseline
                    font.pixelSize:     15 * u
                    color:              parent.alert ? cAlertText : cInk
                    text:               parent.field.unit
                }
            }
        }
    }
}
