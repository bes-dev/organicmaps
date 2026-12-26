import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

class ClearRouteDelegate extends WatchUi.ConfirmationDelegate {
  var view as Pages;
  var session;

  function initialize(pages,id) {
    ConfirmationDelegate.initialize();
    view = pages;
    session = id;
  }

  function onResponse(value as WatchUi.Confirm) as Boolean {
    var app = Application.getApp() as OrganicMaps;
    if (value == WatchUi.CONFIRM_YES && app.clearRoute(session)) {
      view.page = 0;
      view.average = false;
      view.followPosition();
      view.layer.releaseMap();
    }
    return true;
  }
}

// Take raw events so a tap cannot be consumed as START before we see its coordinates.
class Controls extends WatchUi.InputDelegate {
  var view as Pages;
  var startX = 0;
  var startY = 0;
  var lastDrag;

  function initialize(v) {
    InputDelegate.initialize();
    view = v;
  }

  function showPage(page) {
    view.followPosition();
    view.page = page;
    if (view.nav.preview != null) { Toybox.System.println("OM preview page=" + page); }
    if (page == 1 && view.nav.hasGeometry() && view.nav.options[7] == 1) {
      $.openLocalMap(view);
    }
    WatchUi.requestUpdate();
    return true;
  }

  function zoom(delta) {
    view.browse = 1;
    if (delta < 0 && view.scale < 8) { view.scale *= 2; }
    if (delta > 0 && view.scale > 0.0625) { view.scale /= 2; }
    WatchUi.requestUpdate();
    return true;
  }

  function move(delta) {
    if (view.browse == 0 || !view.nav.hasGeometry()) {
      return showPage((view.page+delta+4)%4);
    }
    if (view.browse == 1) { return zoom(delta); }
    if (view.browse == 2) { view.cx += delta*80/view.scale; }
    else { view.cy -= delta*80/view.scale; }
    WatchUi.requestUpdate();
    return true;
  }

  function onNextPage() { return move(1); }
  function onPreviousPage() { return move(-1); }
  function askClear() {
    var app = Application.getApp() as OrganicMaps;
    var id = app.routeId();
    if (id != null) {
      var text = WatchUi.loadResource(Rez.Strings.ConfirmClear) as String;
      WatchUi.pushView(new WatchUi.Confirmation(text),new ClearRouteDelegate(view,id),WatchUi.SLIDE_IMMEDIATE);
    }
    return true;
  }

  function toggleSpeed() {
    view.average = !view.average;
    WatchUi.requestUpdate();
    return true;
  }

  function onMenu() { return new WatchSettings(view).open(false); }

  function onSelect() {
    if (view.page == 2 || view.page == 3) { return onMenu(); }
    if (view.page == 0) { return view.nav.live || view.nav.hasGeometry() ? showPage(1) : onMenu(); }
    if (!view.nav.hasGeometry()) { return onMenu(); }
    view.browse = view.browse%3 + 1;
    WatchUi.requestUpdate();
    return true;
  }
  function onBack() {
    if (view.browse > 0) {
      view.followPosition();
      WatchUi.requestUpdate();
      return true;
    }
    if (view.page != 0) { return showPage(0); }
    return false;
  }

  function onKey(event) {
    switch (event.getKey()) {
      case WatchUi.KEY_ENTER:
      case WatchUi.KEY_START: return onSelect();
      case WatchUi.KEY_ESC: return onBack();
      case WatchUi.KEY_MENU: return onMenu();
      case WatchUi.KEY_UP: return onPreviousPage();
      case WatchUi.KEY_DOWN: return onNextPage();
    }
    return false;
  }

  function onHold(event) {
    if (view.page == 1 && view.nav.hasGeometry()) {
      if (!view.dragging) { view.followPosition(); WatchUi.requestUpdate(); }
      return true;
    }
    return onMenu();
  }

  function onSwipe(event) { return swipe(event.getDirection()); }

  function swipe(direction) {
    if (lastDrag != null && Toybox.System.getTimer()-lastDrag < 200) { return true; }
    if (view.browse != 0 && view.nav.hasGeometry()) {
      if (view.dragging) { return true; }
      // Some firmware reports only a swipe for short, fast strokes.
      var step = view.radius*0.55/view.scale;
      if (direction == WatchUi.SWIPE_LEFT) { view.cx += step; }
      if (direction == WatchUi.SWIPE_RIGHT) { view.cx -= step; }
      if (direction == WatchUi.SWIPE_UP) { view.cy -= step; }
      if (direction == WatchUi.SWIPE_DOWN) { view.cy += step; }
      WatchUi.requestUpdate();
      return true;
    }
    if (direction == WatchUi.SWIPE_UP || direction == WatchUi.SWIPE_LEFT) { return onNextPage(); }
    if (direction == WatchUi.SWIPE_DOWN || direction == WatchUi.SWIPE_RIGHT) { return onPreviousPage(); }
    return false;
  }

  function onDrag(event) {
    var point = event.getCoordinates();
    return drag(event.getType(),point[0],point[1]);
  }

  function drag(type,x,y) {
    if (view.page != 1 || view.browse == 0 || !view.nav.hasGeometry()) { return false; }
    if (type == WatchUi.DRAG_TYPE_START) {
      view.dragging = true;
      startX = x;
      startY = y;
      return true;
    }
    if (!view.dragging) { return false; }
    view.offsetX = x-startX;
    view.offsetY = y-startY;
    if (type == WatchUi.DRAG_TYPE_STOP) {
      view.cx -= view.offsetX/view.scale;
      view.cy += view.offsetY/view.scale;
      view.dragging = false;
      view.offsetX = 0;
      view.offsetY = 0;
      lastDrag = Toybox.System.getTimer();
    }
    WatchUi.requestUpdate();
    return true;
  }

  function onTap(event) {
    var point = event.getCoordinates();
    return tap(point[0],point[1]);
  }

  function tap(x,y) {
    if (view.page == 3) {
      if (view.clearHit(x,y)) { return askClear(); }
      if (x > view.radius && y > view.radius*6/10 && y < view.radius*11/10) { return toggleSpeed(); }
      return showPage(0);
    }
    if (view.page == 2) {
      var hit = view.statHit(x,y);
      if (hit == -1) {
        if (view.nav.canUseGps()) { view.nav.setGps(!view.nav.gps); }
        return true;
      }
      if (hit == 1) {
        view.nav.setFlag(1,!view.nav.alerts.enabled);
        WatchUi.requestUpdate();
        return true;
      }
      return showPage(0);
    }
    if (view.page == 0) { return view.nav.live || view.nav.hasGeometry() ? showPage(1) : true; }
    if (!view.nav.hasGeometry()) { return showPage(0); }
    switch (view.hitMapButton(x,y)) {
      case 0: return showPage(0);
      case 1: return zoom(-1);
      case 2: return zoom(1);
      case 3: return onBack();
    }
    // Center on a tapped point. Ignore small offsets when simply unlocking panning.
    var dx = (x-view.radius)/view.scale;
    var dy = (y-view.radius)/view.scale;
    if ((x-view.radius).abs() > 25 || (y-view.radius).abs() > 25) {
      if (view.nav.flag(256) && view.nav.options[7] == 0 && view.browse == 0) {
        var co = Math.cos(view.nav.heading);
        var si = Math.sin(view.nav.heading);
        view.cx += dx*co-dy*si;
        view.cy -= dx*si+dy*co;
      } else {
        view.cx += dx;
        view.cy -= dy;
      }
    }
    view.browse = 2;
    WatchUi.requestUpdate();
    return true;
  }
}
