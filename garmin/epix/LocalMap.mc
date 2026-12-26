import Toybox.Graphics;
import Toybox.Position;
import Toybox.WatchUi;

// Render the route over the map installed on the watch. Preview mode never requests GPS.
function openLocalMap(pages) {
  var map = new LocalMap(pages.nav);
  WatchUi.pushView(map,new LocalControls(map,pages),WatchUi.SLIDE_IMMEDIATE);
}

class LocalMap extends WatchUi.MapView {
  var nav as Guidance;
  var session;
  var cx;
  var cy;
  var extent;

  function initialize(model) {
    MapView.initialize();
    nav = model;
    var screen = Toybox.System.getDeviceSettings();
    setScreenVisibleArea(0,0,screen.screenWidth,screen.screenHeight);
    setMapMode(WatchUi.MAP_MODE_PREVIEW);
    refresh();
  }

  function location(x,y) {
    var d = nav.data;
    var lon = (d[5]+x*1000.0d/d[6])/100000.0d;
    if (lon > 180) { lon -= 360; }
    if (lon < -180) { lon += 360; }
    return new Position.Location({:latitude=>(d[4]+y/1.112d)/100000.0d,
                                  :longitude=>lon, :format=>:degrees});
  }

  function refresh() {
    var d = nav.data;
    if (!nav.hasGeometry()) { return; }
    if (session != d[1]) {
      var line = new WatchUi.MapPolyline();
      line.setColor(0x1265e5);
      line.setWidth(5);
      for (var i = 10; i < 10+3*d[9]; i += 3) {
        line.addLocation(location(d[i],d[i+1]));
      }
      setPolyline(line);
      session = d[1];
      cx = null;
    }
    var width = [440,220,110][nav.options[8]];
    if (nav.flag(128) && nav.stage > 0) { width /= 2; }
    if (extent != width || cx == null || (nav.x-cx).abs() >= 25 || (nav.y-cy).abs() >= 25) {
      extent = width;
      cx = nav.x;
      cy = nav.y;
      setMapMarker(new WatchUi.MapMarker(location(cx,cy)));
      setMapVisibleArea(location(cx-width,cy+width),location(cx+width,cy-width));
    }
  }

  function onUpdate(dc) {
    if (!nav.hasGeometry()) {
      dc.setColor(Graphics.COLOR_WHITE,Graphics.COLOR_BLACK);
      dc.clear();
      dc.drawText(dc.getWidth()/2,dc.getHeight()/2,Graphics.FONT_SMALL,
                  WatchUi.loadResource(Rez.Strings.NoGeometry),
                  Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
      return;
    }
    if (session != nav.data[1]) { setMapMode(WatchUi.MAP_MODE_PREVIEW); }
    if (getMapMode() == WatchUi.MAP_MODE_PREVIEW) { refresh(); }
    MapView.onUpdate(dc);
  }
}

class LocalControls extends WatchUi.BehaviorDelegate {
  var map;
  var pages;
  function initialize(m,p) {
    BehaviorDelegate.initialize();
    map = m;
    pages = p;
  }
  function leave(page) {
    pages.page = page;
    WatchUi.popView(WatchUi.SLIDE_IMMEDIATE);
    return true;
  }
  function onMenu() {
    pages.page = 0;
    return new WatchSettings(pages).open(true);
  }
  function onNextPage() { return leave(2); }
  function onPreviousPage() { return leave(0); }
  function onBack() {
    if (map.getMapMode() == WatchUi.MAP_MODE_BROWSE) {
      map.setMapMode(WatchUi.MAP_MODE_PREVIEW);
      map.cx = null;
      WatchUi.requestUpdate();
      return true;
    }
    return leave(0);
  }
  function onSelect() {
    if (!pages.nav.hasGeometry()) { return leave(0); }
    map.setMapMode(WatchUi.MAP_MODE_BROWSE);
    return true;
  }
  function onTap(event) { return onSelect(); }
}
