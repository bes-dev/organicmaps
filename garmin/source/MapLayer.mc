import Toybox.Graphics;
import Toybox.Math;
import Toybox.Timer;
import Toybox.WatchUi;

class MapLayer {
  var nav as Guidance;
  var scale;
  var radius;

  function initialize(model) {
    nav = model;
    work = new Timer.Timer();
    triangle = [pointA,pointB,pointC];
  }

  function signed16(n) {
    var v = n & 0xffff;
    return v >= 32768 ? v-65536 : v;
  }

  // A dense MWM tile can exceed a single Connect IQ callback's execution budget.
  // Cache the map separately so moving the location marker needs no MWM redraw.
  var canvas;
  var work;
  var mapScale;
  var mapSession;
  var mapRevision;
  var dark = true;
  var painted = false;
  var tiles as Toybox.Lang.Array = [];
  var labels = [];
  var block as Toybox.Lang.Array or Null;
  var cursor;
  var tileIndex;

  function releaseMap() {
    work.stop();
    canvas = null;
    block = null;
    tiles = [];
    labels = [];
  }

  function tileSpan(scale) {
    return scale >= 1 ? 384 : (scale >= 0.25 ? 1024 : 4096);
  }

  function intersects(span,col,row) {
    if (canvas == null) { return true; }
    var edge = span/2 + radius/mapScale;
    return tileSpan(mapScale) == span && (col*span-mapX).abs() <= edge && (row*span-mapY).abs() <= edge;
  }

  function drawTiles(dc, cx, cy, zoom, size) {
    scale = zoom;
    radius = size;
    var span = tileSpan(scale);
    if (canvas == null || mapScale != scale || mapSession != nav.data[1] ||
        mapRevision != nav.revision || mapX != cx || mapY != cy) {
      work.stop();
      mapScale = scale;
      mapSession = nav.data[1];
      mapRevision = nav.revision;
      mapX = cx;
      mapY = cy;
      if (canvas == null) {
        canvas = Graphics.createBufferedBitmap({:width=>radius*2, :height=>radius*2}).get();
      }
      var buffer = canvas.getDc();
      buffer.clearClip();
      buffer.setColor(Graphics.COLOR_WHITE,Graphics.COLOR_BLACK);
      buffer.clear();
      labels = [];
      tiles = [];
      block = null;
      painted = false;
      dark = true;
      tileIndex = 0;
      var r = radius/scale;
      var minX = Math.floor((cx-r)/span + 0.5).toNumber();
      var maxX = Math.floor((cx+r)/span + 0.5).toNumber();
      var minY = Math.floor((cy-r)/span + 0.5).toNumber();
      var maxY = Math.floor((cy+r)/span + 0.5).toNumber();
      for (var x = minX; x <= maxX; x++) {
        for (var y = minY; y <= maxY; y++) {
          tiles.add([span,x,y,0]);
        }
      }
      work.start(method(:paintBatch), 50, true);
    }
    dc.drawBitmap(0,0,canvas);
  }

  function paintBatch() as Void {
    if (canvas == null || nav.data == null || nav.data[1] != mapSession || nav.preview != null) {
      releaseMap();
      return;
    }
    var dc = canvas.getDc();
    var budget = 200;
    while (tileIndex < tiles.size() && budget > 0) {
      var t = tiles[tileIndex] as Toybox.Lang.Array;
      var span = t[0];
      var dx = t[1]*span - mapX;
      var dy = mapY - t[2]*span;
      if (block == null) {
        block = nav.store.read(tileKey(span,t[1],t[2],t[3]));
        if (!(block instanceof Toybox.Lang.Array) || block[1] != mapSession) {
          block = null;
          tileIndex++;
          continue;
        }
        if (!painted) {
          dark = block[10] == 1;
          dc.setColor(Graphics.COLOR_WHITE,block[9]);
          dc.clear();
          painted = true;
        }
        cursor = 13;
      }
      dc.setClip(radius+(dx-span/2)*scale, radius+(dy-span/2)*scale, span*scale+1, span*scale+1);
      var end = cursor + budget*4;
      if (end > block.size()) { end = block.size(); }
      drawFeatures(dc,block,dx,dy,labels,cursor,end);
      dc.clearClip();
      budget -= (end-cursor)/4;
      cursor = end;
      if (cursor == block.size()) {
        t[3]++;
        if (t[3] == block[8]) { tileIndex++; }
        block = null;
      }
    }
    if (tileIndex == tiles.size()) {
      work.stop();
      drawLabels(dc,labels,dark);
      labels = [];
    }
    WatchUi.requestUpdate();
  }

  var mapX;
  var mapY;

  function drawLabels(dc, names as Toybox.Lang.Array, dark) {
    var ink = dark ? 0xf1f3fc : 0x343543;
    var halo = dark ? 0x24262b : 0xffffff;
    var labels = [];
    for (var i = 0; i < names.size(); i++) {
      var item = names[i] as Toybox.Lang.Array;
      var name = item[0];
      var px = item[1];
      var py = item[2];
      var half = dc.getTextWidthInPixels(name, Graphics.FONT_XTINY)/2;
      if ((px.abs()+half)*(px.abs()+half) + py*py > (radius-12)*(radius-12) ||
          py.abs() > radius*0.57 || (py.abs() < 24 && px.abs() < half+24)) { continue; }
      var show = true;
      for (var k = 0; k < labels.size(); k++) {
        if ((py-labels[k]).abs() < 32) { show = false; break; }
      }
      if (!show) { continue; }
      labels.add(py);
      var align = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
      dc.setColor(halo, Graphics.COLOR_TRANSPARENT);
      dc.drawText(radius+px-1, radius+py, Graphics.FONT_XTINY, name, align);
      dc.drawText(radius+px+1, radius+py, Graphics.FONT_XTINY, name, align);
      dc.drawText(radius+px, radius+py+1, Graphics.FONT_XTINY, name, align);
      dc.setColor(ink, Graphics.COLOR_TRANSPARENT);
      dc.drawText(radius+px, radius+py, Graphics.FONT_XTINY, name, align);
    }
  }

  // Reuse the three vertices for every filled shape in a page.
  var pointA as Toybox.Lang.Array = [0,0];
  var pointB as Toybox.Lang.Array = [0,0];
  var pointC as Toybox.Lang.Array = [0,0];
  var triangle;

  function drawFeatures(dc, d as Toybox.Lang.Array, dx, dy, names, first, end) {
    var r = radius/scale;
    var ink = null;
    var factor = d[4]*scale/384.0;
    for (var i = first; i < end; i += 4) {
      var style = d[i];
      var x = signed16(d[i+1] >> 16) + dx;
      var y = dy - signed16(d[i+1]);
      if (style == -1) {
        if (x.abs() < r && y.abs() < r) { names.add([d[i+2],x*scale,y*scale]); }
        continue;
      }
      var a = signed16(d[i+2] >> 16) + dx;
      var b = dy - signed16(d[i+2]);
      var width = style >> 24;
      var u = width == 0 ? signed16(d[i+3] >> 16) + dx : a;
      var v = width == 0 ? dy - signed16(d[i+3]) : b;
      if ((x < -r && a < -r && u < -r) || (x > r && a > r && u > r) ||
          (y < -r && b < -r && v < -r) || (y > r && b > r && v > r)) { continue; }
      if (style != ink) {
        ink = style;
        dc.setColor(style & 0xffffff, Graphics.COLOR_TRANSPARENT);
        if (width != 0) {
          var w = width*factor;
          dc.setPenWidth(w < 1 ? 1 : (w > 24 ? 24 : w.toNumber()));
        }
      }
      if (width == 0) {
        pointA[0] = radius+x*scale;
        pointA[1] = radius+y*scale;
        pointB[0] = radius+a*scale;
        pointB[1] = radius+b*scale;
        pointC[0] = radius+u*scale;
        pointC[1] = radius+v*scale;
        dc.fillPolygon(triangle);
      } else {
        dc.drawLine(radius+x*scale,radius+y*scale,radius+a*scale,radius+b*scale);
      }
    }
  }
}
