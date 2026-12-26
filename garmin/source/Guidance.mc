import Toybox.Application.Storage;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.Time;
import Toybox.WatchUi;

class Guidance {
  var store as RouteStore = new RouteStore();
  var data as Array or Null;
  var alerts = new Alerts();
  var trip as Trip = new Trip(null,null);
  var options as Array = [6,0,1,30,8,223,1,1,1,50,1,100,18,5];
  var preview;
  var suspended as Trip or Null;
  var automatic = false;
  var street = "";
  var heading = 0.0;
  var stage = 0;
  var bearingOnly = false;
  var turnPage as Array or Null;
  var turnCount = 0;
  var lastTurnStart = 0;
  var lastTurnEnd = null;
  var nearFinish = false;
  var finishConfirmed = false;
  var matchedDistance = 0;
  var fixTime = 0;
  var previousX = 0;
  var previousY = 0;
  var travel = 0;
  var uncertainty = 12;

  // Keep the last phone packet intact. Override only fields edited on the watch.
  var localPrefs as Array = [0,0,-1];

  // A phone preview has coordinates relative to the new route's origin.
  // Never draw it against a different route left in the offline slot.
  function hasGeometry() {
    if (data == null) { return false; }
    if (preview != null) { return data[1] == preview; }
    return gps || suspended != null || store.manifest == null || store.isStaging(data[1]);
  }

  function canUseGps() {
    return data != null && preview == null &&
           (suspended != null || store.manifest == null || store.isStaging(data[1]));
  }

  function flag(bit) {
    return ((localPrefs[0] & bit) != 0 ? localPrefs[1] & bit : options[5] & bit) != 0;
  }

  function displayMode() { return localPrefs[2] == -1 ? options[6] : localPrefs[2]; }

  function savePreferences() {
    try {
      Storage.setValue("watchPrefs",localPrefs);
    } catch (ex instanceof Lang.StorageFullException) {
      // The switch still applies to the current run while storage is full.
    }
  }

  function setDisplay(mode) {
    localPrefs[2] = mode == options[6] ? -1 : mode;
    savePreferences();
  }

  function setFlag(bit,enabled) {
    var overrideBit = enabled != ((options[5] & bit) != 0);
    localPrefs[0] = (localPrefs[0] & ~bit) | (overrideBit ? bit : 0);
    localPrefs[1] = (localPrefs[1] & ~bit) | (enabled ? bit : 0);
    configure(options);
    savePreferences();
    if (bit == 1 && enabled) { alerts.test(1); }
  }

  function resetPreferences() {
    localPrefs = [0,0,-1];
    configure(options);
    Storage.deleteValue("watchPrefs");
  }

  function configure(settings) {
    if (settings instanceof Array && settings.size() == 14) {
      options = settings;
    }
    alerts.enabled = flag(1);
    alerts.flags = (options[5] & ~localPrefs[0]) | (localPrefs[1] & localPrefs[0]);
    alerts.strength = options[11];
  }

  function resetAlerts() {
    var enabled = alerts.enabled;
    alerts = new Alerts();
    configure(options);
    alerts.enabled = enabled;
  }

  function storeTurns(p as Array) {
    if (p[2] != turnCount || p[2] >= p[3]) { return; }
    store.writePage("turn"+p[2],p);
    turnCount++;
    lastTurnEnd = null;
    Storage.setValue(store.prefix+"turnCount",turnCount);
    if (turnPage == null) { turnPage = p; }
  }

  function nextTurn(along, speed) {
    if (turnCount == 0 || (lastTurnEnd != null && along >= lastTurnEnd)) { return; }
    if (turnPage == null) { turnPage = store.read("turn0") as Array; }
    // Binary search only on initial acquisition or crossing a page boundary.
    if (turnPage[turnPage.size()-5] <= along || along < lastTurnStart) {
      var low = 0;
      var high = turnCount;
      while (low < high) {
        var mid = (low+high)/2;
        var item = store.read("turn"+mid) as Array;
        var pageEnd = item[item.size()-5];
        if (mid == turnCount-1) { lastTurnEnd = pageEnd; }
        if (pageEnd <= along) { low = mid+1; }
        else { high = mid; }
      }
      if (low >= turnCount) { return; }
      turnPage = store.read("turn"+low) as Array;
      lastTurnStart = 0;
      if (low > 0) {
        var before = store.read("turn"+(low-1)) as Array;
        lastTurnStart = before[before.size()-5];
      }
    }
    for (var i = 4; i < turnPage.size(); i+=5) {
      if (turnPage[i] <= along) { continue; }
      distance = (turnPage[i]-along).toNumber();
      angle = turnPage[i+1];
      bearingOnly = false;
      exitNumber = turnPage[i+2];
      street = turnPage[i+4];
      var seconds = flag(16) && speed != null && speed > 0.3 ? distance/speed : 99999;
      stage = distance <= options[4] || (seconds <= options[13] && distance <= 180) ? 2 :
              (distance <= options[3] || (seconds <= options[12] && distance <= 650) ? 1 : 0);
      alerts.play(alerts.cue(turnPage[i+3],stage,angle,false,left,exitNumber > 0));
      break;
    }
  }
  var hasMap = false;
  var exitNumber = 0;
  var x = 0;
  var y = 0;
  var angle = 0;
  var distance = 0;
  var left = 0;
  var seconds = -1;
  var gps = false;
  var live = false;
  var off = false;
  var lastSegment = -1;
  var progress = -1;
  var full = false;
  var revision = 0;

  function selectTrip(session) {
    if (trip.session != session) {
      trip = suspended != null && suspended.session == session ? suspended : new Trip(session,store.read("trip"));
      suspended = null;
    }
  }

  function load(route as Array or Null) {
    selectTrip(route == null ? null : route[1]);
    trip.pause();
    off = false;
    exitNumber = 0;
    data = route;
    street = "";
    stage = 0;
    turnPage = null;
    lastTurnStart = 0;
    lastTurnEnd = null;
    var saved = store.read("turnCount");
    turnCount = saved == null ? 0 : saved;
    live = false;
    lastSegment = -1;
    matchedDistance = 0;
    nearFinish = false; finishConfirmed = false;
    fixTime = 0;
    seconds = -1;
    if (route != null) {
      x = route[10];
      y = route[11];
      left = route[9 + 3 * route[9]];
    }
  }

  function setGps(enable) {
    automatic = false;
    if (enable == gps) { return; }
    trip.save(store,true);
    gps = enable;
    if (enable && !live) { resetAlerts(); }
    load(data);
    Position.enableLocationEvents(enable ? Position.LOCATION_CONTINUOUS : Position.LOCATION_DISABLE,
                                  method(:locate));
    WatchUi.requestUpdate();
  }

  function locate(info as Position.Info) as Void {
    if (!gps || data == null) { return; }
    if (info.position == null || info.accuracy < Position.QUALITY_USABLE) {
      nearFinish = false; finishConfirmed = false;
      if (live) {
        trip.save(store,true);
        trip.pause();
        live = false;
        WatchUi.requestUpdate();
      }
      return;
    }
    var now = Time.now().value();
    if (options[10] == 0 && live && now-fixTime < 3 && stage == 0) { return; }
    var elapsed = now-fixTime;
    travel = info.speed == null || elapsed > 15 ? 0 : info.speed * elapsed;
    uncertainty = info.accuracy == Position.QUALITY_USABLE ? 22 : 12;
    if (info.heading != null) { heading = info.heading; }
    var ll = info.position.toDegrees();
    var lon = ll[1] * 100000.0d - data[5];
    if (lon > 18000000) { lon -= 36000000; }
    if (lon < -18000000) { lon += 36000000; }
    var east = (lon * data[6] / 1000).toNumber();
    var north = ((ll[0] * 100000.0d - data[4]) * 1.112d).toNumber();
    trip.sample(now,east,north,info.altitude == null ? null : Math.round(info.altitude).toNumber(),info.speed);
    trip.save(store,false);
    if (live && (!nearFinish || finishConfirmed) && (x-east).abs() < 3 && (y-north).abs() < 3) { return; }
    if (elapsed > 15 && !live) { lastSegment = -1; }
    fixTime = now;
    x = east;
    y = north;
    follow(heading);
    street = "";
    exitNumber = 0;
    stage = 0;
    if (off || finishConfirmed) { alerts.play(alerts.cue(-1,0,0,off,left,false)); }
    else if (!nearFinish) { alerts.off = false; nextTurn(matchedDistance,info.speed); }
    WatchUi.requestUpdate();
  }

  function follow(heading) {
    var end = 7 + data[9] * 3;
    var best = 1.0e20;
    var progress = matchedDistance;
    var mx = (x-previousX).toFloat();
    var my = (y-previousY).toFloat();
    var movement = Math.sqrt(mx*mx + my*my);
    var limitMeters = (movement > travel ? movement : travel) * 1.6 + uncertainty;
    var directed = heading != null && movement > 3 && lastSegment >= 0;
    var east = directed ? Math.sin(heading) : 0;
    var north = directed ? Math.cos(heading) : 0;
    var atStart = lastSegment < 0 && data[end+2] > 50 &&
                  (x-data[10]).abs() <= uncertainty && (y-data[11]).abs() <= uncertainty;
    var along = 0;
    var segment = 10;
    var nearestX = 0;
    var nearestY = 0;
    // Prefer continuity at crossings. Reacquire globally after leaving the local section.
    for (var pass = 0; pass < 2; pass++) {
      var local = pass == 0 && lastSegment >= 0;
      // A global reacquisition must not inherit the local continuity penalty.
      var score = 1.0e20;
      best = score;
      var first = local && lastSegment > 16 ? lastSegment - 6 : 10;
      var limit = local && lastSegment + 27 < end ? lastSegment + 27 : end;
      // The previous segment supplies an early bound. Skip distant segments
      // before projecting, including during a full-route reacquisition.
      var origin = local ? lastSegment : first;
      for (var k = first; k < limit; k += 3) {
        var i = k == first ? origin : (k <= origin ? k-3 : k);
        var ax = data[i];
        var ay = data[i+1];
        var bx = data[i+3];
        var by = data[i+4];
        if (local && (data[i+2] > progress+limitMeters || data[i+5] < progress-limitMeters)) { continue; }
        var ex = 0;
        if (x < ax && x < bx) { ex = (ax < bx ? ax : bx)-x; }
        else if (x > ax && x > bx) { ex = x-(ax > bx ? ax : bx); }
        if (ex.toFloat()*ex >= score) { continue; }
        var ey = 0;
        if (y < ay && y < by) { ey = (ay < by ? ay : by)-y; }
        else if (y > ay && y > by) { ey = y-(ay > by ? ay : by); }
        if (ey.toFloat()*ey >= score) { continue; }
        var dx = (bx-ax).toFloat();
        var dy = (by-ay).toFloat();
        var len = dx*dx + dy*dy;
        if (len == 0) { continue; }
        var u = ((x-ax)*dx + (y-ay)*dy) / len;
        u = u < 0 ? 0 : (u > 1 ? 1 : u);
        var a = x-ax-u*dx;
        var b = y-ay-u*dy;
        var error = a*a + b*b;
        var candidate = data[i+2] + u*(data[i+5] - data[i+2]);
        var cost = error;
        if (local) {
          // Parallel roads and hairpins can be closer than the GPS error.
          if ((candidate-progress).abs() > limitMeters) { continue; }
          if (directed && dx*east + dy*north < 0) { cost += 36; }
        }
        // A loop may start within GPS error of its finish.
        if (atStart && data[end+2]-candidate <= 10) {
          cost += 2*uncertainty*uncertainty;
        }
        if (cost < score) {
          score = cost;
          best = error;
          nearestX = -a; nearestY = -b;
          segment = i;
          along = candidate;
        }
      }
      if (!local || best <= options[9]*options[9] || best <= 4*uncertainty*uncertainty) { break; }
    }
    previousX = x;
    previousY = y;
    lastSegment = segment;
    var threshold = off ? options[9]*0.75 : options[9];
    off = best > threshold*threshold;
    matchedDistance = along.toNumber();
    left = (data[end+2] - along).toNumber();
    // Projection alone can report arrival while the destination is across a road.
    if (left <= 10) {
      var fx = (x-data[end]).toFloat();
      var fy = (y-data[end+1]).toFloat();
      var direct = Math.ceil(Math.sqrt(fx*fx+fy*fy)).toNumber();
      if (direct > left) { left = direct; }
    }
    var close = !off && left <= 10;
    finishConfirmed = close && nearFinish;
    nearFinish = close;
    var j = segment + 3;
    while (j < end && data[j+2] - along < 20) { j += 3; }
    var bearing = x == data[j] && y == data[j+1] ? 0.0 : Math.atan2(data[j]-x, data[j+1]-y);
    if (off) { bearing = Math.atan2(nearestX,nearestY); }
    bearingOnly = true;
    angle = ((bearing - (heading == null ? 0 : heading)) * 180 / Math.PI).toNumber();
    distance = off ? Math.sqrt(best).toNumber() : left;
    live = true;
  }
}
