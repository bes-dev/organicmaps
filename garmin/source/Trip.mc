import Toybox.Application.Storage;
import Toybox.Lang;
import Toybox.Math;

// Track only fixes already delivered for guidance. Do not retain a location history.
class Trip {
  var session;
  var distance = 0.0;
  var elapsed = 0;
  var ascent = 0;
  var descent = 0;
  var altitude;
  var speed;
  var hasHeight = false;
  var baseline;
  var lastHeight;
  var suspect;
  var last;
  var east;
  var north;
  var savedAt = 0;

  function initialize(id, saved) {
    session = id;
    if (saved instanceof Array && saved[0] == id) {
      distance = saved[1];
      elapsed = saved[2];
      ascent = saved[3];
      descent = saved[4];
      hasHeight = saved[5];
    }
  }

  function pause() {
    last = null;
    baseline = null; lastHeight = null; suspect = null;
    altitude = null;
    speed = null;
  }

  function sample(t,x,y,height,velocity) {
    if (last != null && t <= last) { return; }
    var gap = last == null ? 0 : t-last;
    last = t;
    speed = velocity;
    altitude = height;
    if (gap == 0 || gap > 30) {
      east = x;
      north = y;
      baseline = null;
    } else {
      elapsed += gap;
      var dx = (x-east).toFloat();
      var dy = (y-north).toFloat();
      var squared = dx*dx+dy*dy;
      // Accumulate short steps until outside the jitter radius.
      if (squared >= 16) {
        var delta = Math.sqrt(squared);
        if (delta <= gap*100+10 && (velocity == null || velocity >= 0.35)) {
          distance += delta;
        }
        east = x;
        north = y;
      }
    }
    if (height == null) { return; }
    hasHeight = true;
    var interval = lastHeight == null ? 0 : t-lastHeight;
    lastHeight = t;
    if (baseline == null || interval > 30) {
      baseline = height;
      suspect = null;
      return;
    }
    var change = height-baseline;
    if (change.abs() > interval*15+10) {
      // Ignore one spike, but accept a stable new reference after a sensor jump.
      if (suspect != null && (height-suspect).abs() <= 5) { baseline = height; }
      suspect = height;
      return;
    }
    suspect = null;
    if (change.abs() < 5) { return; }
    if (change > 0) { ascent += change; }
    else { descent -= change; }
    baseline = height;
  }

  function save(store,force) {
    if (session == null || last == null || last == savedAt || (!force && savedAt != 0 && last-savedAt < 60)) { return; }
    savedAt = last;
    try {
      Storage.setValue(store.prefix+"trip",[session,distance,elapsed,ascent,descent,hasHeight]);
    } catch (ex instanceof Lang.StorageFullException) {
      // A statistics checkpoint must never abort navigation or the map transfer.
    }
  }
}
