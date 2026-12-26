import Toybox.Graphics;
import Toybox.Math;
import Toybox.WatchUi;

class Pages extends WatchUi.View {
  var nav as Guidance;
  var layer as MapLayer;
  var icon = new ManeuverIcon();
  var page = 0;
  var average = false;
  var browse = 0;
  var scale = 1.0;
  var cx = 0;
  var cy = 0;
  var radius;
  const MINT = 0x58edaf;
  const GREY = 0x94a9a4;

  function initialize(model) {
    View.initialize();
    nav = model;
    layer = new MapLayer(model);
  }

  function label(dc, y, text, font, color) {
    dc.setColor(color, Graphics.COLOR_TRANSPARENT);
    dc.drawText(radius, radius + radius*y/100, font, text,
                Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
  }

  function metres(n) {
    return n < 1000 ? n.toString() + WatchUi.loadResource(Rez.Strings.Metres) :
           (n / 1000.0).format("%.1f") + WatchUi.loadResource(Rez.Strings.Km);
  }

  function onUpdate(dc) {
    radius = dc.getWidth()/2;
    dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
    dc.clear();
    var d = nav.hasGeometry() ? nav.data : null;
    var waiting = page == 0 && !nav.live && d == null;
    if (layer.canvas != null && (page != 1 || d == null || !nav.hasMap || nav.options[7] != 2)) {
      layer.releaseMap();
    }
    if (d == null && (browse != 0 || dragging)) { followPosition(); }
    if (boundsSession != null && (d == null || d[1] != boundsSession)) {
      boundsSession = null;
      bounds = [];
    }
    var smart = page == 0 && d != null && nav.preview == null && nav.live && !nav.off &&
                nav.displayMode() == 1 && nav.stage == 1 && (nav.angle.abs() >= 135 || nav.exitNumber > 0);
    if (page != 0 || smart) { icon.release(); }
    if (waiting) {
      label(dc, -15, WatchUi.loadResource(Rez.Strings.Name), Graphics.FONT_MEDIUM, MINT);
      label(dc, 12, WatchUi.loadResource(Rez.Strings.Waiting), Graphics.FONT_XTINY, GREY);
      label(dc, 38, WatchUi.loadResource(Rez.Strings.Start), Graphics.FONT_XTINY, MINT);
    } else if (page == 3) {
      drawTrip(dc);
    } else if (smart) {
      drawJunction(dc,d);
    } else if (page == 1 && d != null) {
      drawMap(dc, d);
    } else if (page == 1) {
      label(dc,-34,WatchUi.loadResource(Rez.Strings.Map),Graphics.FONT_MEDIUM,MINT);
      var statusId = nav.full ? Rez.Strings.Full :
                     (nav.store.manifest != null ? Rez.Strings.Receiving : Rez.Strings.NoGeometry);
      label(dc,0,WatchUi.loadResource(statusId),Graphics.FONT_SMALL,Graphics.COLOR_WHITE);
      if (nav.store.manifest == null) {
        label(dc,31,WatchUi.loadResource(Rez.Strings.Waiting),Graphics.FONT_XTINY,GREY);
      }
    } else if (page == 2) {
      label(dc, -68, WatchUi.loadResource(Rez.Strings.Left), Graphics.FONT_XTINY, GREY);
      label(dc, -45, nav.live || d != null ? metres(nav.left) : "—", Graphics.FONT_LARGE, Graphics.COLOR_WHITE);
      if (nav.live && nav.seconds >= 0) {
        label(dc, -20, ((nav.seconds+59)/60).toString() + WatchUi.loadResource(Rez.Strings.Minutes),
              Graphics.FONT_SMALL, MINT);
      }
      label(dc, 2, WatchUi.loadResource(Rez.Strings.Climb), Graphics.FONT_XTINY, GREY);
      label(dc, 21, d == null || d[7] < 0 ? "—" : d[7].toString() + " / " + d[8] +
            WatchUi.loadResource(Rez.Strings.Metres), Graphics.FONT_MEDIUM, Graphics.COLOR_WHITE);
      if (nav.canUseGps()) { statButton(dc,-1,nav.gps,WatchUi.loadResource(Rez.Strings.Gps)); }
      statButton(dc,1,nav.alerts.enabled,WatchUi.loadResource(Rez.Strings.Vibe));
    } else if (!nav.live) {
      label(dc, -18, metres(nav.left), Graphics.FONT_LARGE, MINT);
      var status = WatchUi.loadResource(nav.gps ? Rez.Strings.Fix : Rez.Strings.Stale);
      if (!nav.gps && nav.progress >= 0 && nav.progress < 100) { status = nav.progress.toString() + "%"; }
      if (nav.suspended != null && !nav.gps) { status = WatchUi.loadResource(Rez.Strings.SavedRoute); }
      if (nav.full) { status = WatchUi.loadResource(Rez.Strings.Full); }
      label(dc, 10, status, Graphics.FONT_SMALL, GREY);
      if (!nav.gps) {
        label(dc, 36, WatchUi.loadResource(Rez.Strings.Start), Graphics.FONT_XTINY, GREY);
      }
    } else if (nav.off && !nav.gps) {
      label(dc, 0, WatchUi.loadResource(Rez.Strings.Off), Graphics.FONT_MEDIUM, Graphics.COLOR_ORANGE);
    } else if (nav.gps ? nav.finishConfirmed : (nav.left <= 10 && !nav.off)) {
      icon.draw(dc,radius,radius*4/5,maneuverIcon(0,0,true,false));
      label(dc, 39, WatchUi.loadResource(Rez.Strings.End), Graphics.FONT_MEDIUM, MINT);
    } else {
      var large = nav.displayMode() == 2 || (nav.displayMode() == 1 && nav.stage == 2);
      if (nav.off || nav.bearingOnly) {
        drawBearing(dc,large);
      } else {
        var y = radius*73/100;
        icon.draw(dc,radius,y,maneuverIcon(nav.angle,nav.exitNumber,false,large));
        if (nav.exitNumber > 0) {
          label(dc,-27,nav.exitNumber.toString(),large ? Graphics.FONT_MEDIUM : Graphics.FONT_XTINY, Graphics.COLOR_WHITE);
        }
      }
      label(dc, 39, metres(nav.distance), large ? Graphics.FONT_LARGE : Graphics.FONT_MEDIUM,
            nav.stage == 2 ? Graphics.COLOR_WHITE : Graphics.COLOR_LT_GRAY);
      if (!nav.off && nav.flag(64) && nav.street.length() > 0 && nav.displayMode() != 0) {
        var street = nav.street;
        while (street.length() > 1 && dc.getTextWidthInPixels(street,Graphics.FONT_XTINY) > radius*1.35) {
          street = street.substring(0,street.length()-1);
        }
        label(dc,65,street,Graphics.FONT_XTINY,GREY);
      }
      if (nav.gps && !nav.off && (nav.street.length() == 0 || !nav.flag(64) || nav.displayMode() == 0)) {
        label(dc,65,WatchUi.loadResource(Rez.Strings.Gps),Graphics.FONT_XTINY,GREY);
      }
      if (nav.off) { label(dc, 68, WatchUi.loadResource(Rez.Strings.Off), Graphics.FONT_XTINY, GREY); }
    }
    if (browse == 0) {
      for (var i = 0; i < 4; i++) {
        dc.setColor(i == page ? MINT : 0x39413f, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(radius + i*14-21, radius*182/100, 4);
      }
    }
  }

  function metric(dc,side,row,title,value) {
    var x = radius + side*radius*39/100;
    var y = radius + row*radius/100;
    var align = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
    dc.setColor(GREY,Graphics.COLOR_TRANSPARENT);
    dc.drawText(x,y,Graphics.FONT_XTINY,WatchUi.loadResource(title),align);
    dc.setColor(side < 0 ? MINT : Graphics.COLOR_WHITE,Graphics.COLOR_TRANSPARENT);
    var font = dc.getTextWidthInPixels(value,Graphics.FONT_SMALL) > radius*0.74 ?
               Graphics.FONT_XTINY : Graphics.FONT_SMALL;
    dc.drawText(x,y+radius*17/100,font,value,align);
  }

  function drawTrip(dc) {
    var t = nav.trip;
    var unit = WatchUi.loadResource(Rez.Strings.Metres);
    var speed = average ? (t.elapsed > 0 ? t.distance/t.elapsed : null) : t.speed;
    var duration = t.elapsed < 3600 ? (t.elapsed/60).format("%02d")+":"+(t.elapsed%60).format("%02d") :
      (t.elapsed/3600).toString()+":"+(t.elapsed/60%60).format("%02d")+":"+(t.elapsed%60).format("%02d");
    metric(dc,-1,-64,Rez.Strings.Travelled,metres(t.distance.toNumber()));
    metric(dc,1,-64,Rez.Strings.Elapsed,duration);
    metric(dc,-1,-26,Rez.Strings.Height,t.altitude == null ? "—" : t.altitude.toString()+unit);
    metric(dc,1,-26,average ? Rez.Strings.Average : Rez.Strings.Speed,
           speed == null ? "—" : (speed*3.6).format("%.1f")+WatchUi.loadResource(Rez.Strings.Kmh));
    metric(dc,-1,12,Rez.Strings.Up,t.hasHeight ? t.ascent.toString()+unit : "—");
    metric(dc,1,12,Rez.Strings.Down,t.hasHeight ? t.descent.toString()+unit : "—");
    var w = radius*51/100;
    var h = radius*15/100;
    var y = radius*156/100;
    dc.setColor(0x361c1b,Graphics.COLOR_TRANSPARENT);
    dc.fillRoundedRectangle(radius-w,y-h,2*w,2*h,h);
    label(dc,56,WatchUi.loadResource(Rez.Strings.Clear),Graphics.FONT_XTINY,0xffada6);
  }

  function clearHit(x,y) {
    return (x-radius).abs() <= radius*51/100 && (y-radius*156/100).abs() <= radius*15/100;
  }

  function drawBearing(dc,large) {
    var a = nav.angle * Math.PI / 180;
    var u = Math.sin(a)*radius*(large ? 0.44 : 0.36);
    var v = Math.cos(a)*radius*(large ? 0.44 : 0.36);
    var y = radius*4/5;
    dc.setColor(nav.off ? Graphics.COLOR_ORANGE : MINT,Graphics.COLOR_BLACK);
    dc.setPenWidth(large ? 10 : 6);
    dc.drawLine(radius+u,y-v,radius-u*0.65+v*0.65,y+v*0.65+u*0.65);
    dc.drawLine(radius+u,y-v,radius-u*0.65-v*0.65,y+v*0.65-u*0.65);
    dc.drawLine(radius+u,y-v,radius-u,y+v);
  }

  function drawJunction(dc, d as Toybox.Lang.Array) {
    var span = nav.distance < 40 ? 80 : nav.distance*1.7;
    dc.setColor(MINT, Graphics.COLOR_BLACK);
    dc.setPenWidth(5);
    drawPath(dc,d,nav.x,nav.y,radius/span,true,radius,radius*1.2);
    dc.setColor(Graphics.COLOR_WHITE,Graphics.COLOR_BLACK);
    dc.fillCircle(radius,radius*1.2,8);
    var title = nav.exitNumber > 0 ? WatchUi.loadResource(Rez.Strings.Exit)+" "+nav.exitNumber :
                WatchUi.loadResource(nav.angle < 0 ? Rez.Strings.LeftTurn : Rez.Strings.RightTurn);
    label(dc,-65,title,Graphics.FONT_SMALL,Graphics.COLOR_WHITE);
    label(dc,60,metres(nav.distance),Graphics.FONT_SMALL,Graphics.COLOR_WHITE);
  }

  // Lazily index groups of 16 segments. Adjacent groups share one endpoint
  // so a segment crossing the viewport is kept even if both ends are outside.
  const STRIDE = 48;
  var bounds as Toybox.Lang.Array = [];
  var boundsSession;

  function indexPath(d as Toybox.Lang.Array,end) {
    boundsSession = d[1];
    bounds = [];
    for (var start = 10; start < end; start += STRIDE) {
      var west = d[start];
      var east = west;
      var south = d[start+1];
      var north = south;
      for (var j = start+3; j <= end && j <= start+STRIDE; j += 3) {
        var x = d[j];
        var y = d[j+1];
        if (x < west) { west = x; }
        if (x > east) { east = x; }
        if (y < south) { south = y; }
        if (y > north) { north = y; }
      }
      bounds.add(west);
      bounds.add(east);
      bounds.add(south);
      bounds.add(north);
    }
  }

  function drawPath(dc,d as Toybox.Lang.Array,mx,my,factor,rotate,ox,oy) {
    var end = 7+d[9]*3;
    if (boundsSession != d[1]) { indexPath(d,end); }
    var reach = (rotate ? radius*1.8 : radius+4)/factor;
    var left = mx-reach;
    var right = mx+reach;
    var bottom = my-reach;
    var top = my+reach;
    var co = rotate ? Math.cos(nav.heading)*factor : factor;
    var si = rotate ? Math.sin(nav.heading)*factor : 0;
    var size = radius*2+4;
    var start = 10;
    for (var k = 0; k < bounds.size(); k += 4) {
      var first = start;
      start += STRIDE;
      if (bounds[k] > right || bounds[k+1] < left || bounds[k+2] > top || bounds[k+3] < bottom) { continue; }
      var x = 0;
      var y = 0;
      for (var i = first; i <= start && i <= end; i += 3) {
        var dx = d[i]-mx;
        var dy = d[i+1]-my;
        var a = ox + co*dx - si*dy;
        var b = oy - si*dx - co*dy;
        if (i > first && !((a < -4 && x < -4) || (a > size && x > size) ||
                           (b < -4 && y < -4) || (b > size && y > size))) {
          dc.drawLine(x,y,a,b);
        }
        x = a;
        y = b;
      }
    }
  }

  function onHide() {
    icon.release();
    followPosition();
    layer.releaseMap();
  }

  // Visuals and hit targets share the same positions on all round displays.
  const BACK = 0;
  const PLUS = 1;
  const MINUS = 2;
  const FOLLOW = 3;
  const BUTTON_X = [-68,68,68,0];
  const BUTTON_Y = [0,-24,24,64];
  var dragging = false;
  var offsetX = 0;
  var offsetY = 0;

  function hitMapButton(x,y) {
    for (var i = 0; i < (browse == 0 ? 3 : 4); i++) {
      var dx = x - radius - radius*BUTTON_X[i]/100;
      var dy = y - radius - radius*BUTTON_Y[i]/100;
      var size = radius*22/100;
      if (dx*dx + dy*dy <= size*size) { return i; }
    }
    return -1;
  }

  function mapButtons(dc) {
    for (var i = 0; i < (browse == 0 ? 3 : 4); i++) {
      var x = radius + radius*BUTTON_X[i]/100;
      var y = radius + radius*BUTTON_Y[i]/100;
      var r = radius*17/100;
      var a = r*40/100;
      var active = i == FOLLOW;
      dc.setColor(active ? MINT : 0x182421,Graphics.COLOR_TRANSPARENT);
      dc.fillCircle(x,y,r);
      dc.setPenWidth(2);
      dc.setColor(active ? MINT : 0x627873,Graphics.COLOR_TRANSPARENT);
      dc.drawCircle(x,y,r);
      var disabled = (i == PLUS && scale >= 8) || (i == MINUS && scale <= 0.0625);
      dc.setColor(active ? 0x10201b : (disabled ? 0x627873 : Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
      dc.setPenWidth(4);
      if (i == BACK) {
        dc.drawLine(x+a/2,y-a,x-a/2,y);
        dc.drawLine(x-a/2,y,x+a/2,y+a);
      } else if (active) {
        dc.drawCircle(x,y,a);
        dc.fillCircle(x,y,4);
        dc.drawLine(x,y-a-6,x,y-a);
        dc.drawLine(x,y+a+6,x,y+a);
        dc.drawLine(x-a-6,y,x-a,y);
        dc.drawLine(x+a,y,x+a+6,y);
      } else {
        dc.drawLine(x-a,y,x+a,y);
        if (i == PLUS) { dc.drawLine(x,y-a,x,y+a); }
      }
    }
  }

  function statButton(dc,side,enabled,title) {
    var x = radius + side*radius*32/100;
    var y = radius + radius*51/100;
    var w = radius*29/100;
    var h = radius*17/100;
    dc.setColor(enabled ? MINT : 0x1d2927, Graphics.COLOR_TRANSPARENT);
    dc.fillRoundedRectangle(x-w,y-h,2*w,2*h,h);
    dc.setColor(enabled ? 0x0d211a : Graphics.COLOR_WHITE,Graphics.COLOR_TRANSPARENT);
    dc.drawText(x+10,y,Graphics.FONT_XTINY,title,Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    dc.setPenWidth(2);
    dc.drawCircle(x-w+20,y,7);
    if (enabled) { dc.fillCircle(x-w+20,y,4); }
  }

  function statHit(x,y) {
    var dx = x-radius;
    if ((dx.abs()-radius*32/100).abs() > radius*30/100 ||
        (y-radius-radius*51/100).abs() > radius*21/100) { return 0; }
    return dx < 0 ? -1 : 1;
  }

  function followPosition() {
    browse = 0;
    cx = nav.x;
    cy = nav.y;
    dragging = false;
    offsetX = 0;
    offsetY = 0;
  }

  function drawMap(dc, d as Toybox.Lang.Array) {
    if (browse == 0 && (layer.canvas == null || (cx-nav.x).abs()*scale >= 24 || (cy-nav.y).abs()*scale >= 24)) {
      cx = nav.x;
      cy = nav.y;
    }
    if (browse == 0) {
      scale = [0.5,1.0,2.0][nav.options[8]];
      if (nav.flag(128) && nav.stage > 0) { scale *= 2; }
    }
    var dark = true;
    if (nav.hasMap && nav.options[7] == 2) {
      if (dragging && layer.canvas != null) { dc.drawBitmap(offsetX,offsetY,layer.canvas); }
      else { layer.drawTiles(dc,cx,cy,scale,radius); }
      dark = layer.dark;
    }
    var route = dark ? MINT : 0x1265e5;
    var text = dark ? 0xffffff : 0x142235;
    dc.setPenWidth(6);
    dc.setColor(route, Graphics.COLOR_TRANSPARENT);
    var rotate = nav.flag(256) && nav.options[7] == 0 && browse == 0;
    drawPath(dc,d,cx-offsetX/scale,cy+offsetY/scale,scale,rotate,radius,radius);
    var px = radius+(nav.x-cx)*scale+offsetX;
    var py = radius+(cy-nav.y)*scale+offsetY;
    if ((px-radius).abs() < radius && (py-radius).abs() < radius) {
      dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
      dc.fillCircle(px,py,12);
      dc.setColor(0x1265e5, Graphics.COLOR_TRANSPARENT);
      dc.fillCircle(px,py,8);
    }
    dc.setColor(text, Graphics.COLOR_TRANSPARENT);
    dc.setPenWidth(2);
    dc.drawLine(radius-40, radius/4, radius+40, radius/4);
    label(dc, -64, metres((80/scale).toNumber()), Graphics.FONT_XTINY, text);
    mapButtons(dc);
  }
}
