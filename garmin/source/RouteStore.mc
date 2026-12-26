import Toybox.Application.Storage;
import Toybox.Lang;
import Toybox.Timer;

// Keep the committed route readable while receiving its replacement. The active
// slot changes only after the last requested maneuver and map page was written.
class RouteStore {
  var prefix as String or Null;
  var manifest as Array or Null;
  var cancelled;
  var retired as Array = [];
  var tileIndex = 0;
  var pageIndex = 0;
  var cleanup;
  var obsolete;
  var journal as Array or Null;
  var groups = 0;

  function initialize() {
    cleanup = new Timer.Timer();
    restore();
  }

  function restore() {
    cleanup.stop();
    journal = null;
    prefix = Storage.getValue("active") as String or Null;
    var history = Storage.getValue("retired");
    retired = history instanceof Array ? history : [];
    manifest = Storage.getValue("header") as Array or Null;
    cancelled = null;
    if (manifest != null && manifest[0] == 12) {
      cancelled = manifest[1];
      manifest = null;
    }
    if (manifest != null) {
      var route = read("route") as Array or Null;
      if (isRetired(manifest[1]) || (route != null && route[1] == manifest[1])) { manifest = null; }
    }
  }

  // Session IDs are random. Never infer ordering from their numeric values.
  function isRetired(session) {
    return retired.indexOf(session) >= 0;
  }

  function retire(session) {
    if (session == null || isRetired(session)) { return; }
    if (retired.size() >= 16) { retired = retired.slice(1,null); }
    retired.add(session);
    Storage.setValue("retired",retired);
  }

  function cancel(session) {
    manifest = null;
    cancelled = session;
    // Ignore delayed packets from an abandoned transfer across restarts.
    try {
      Storage.setValue("header",[12,session]);
    } catch (ex instanceof Lang.StorageFullException) {
      // The old header still requires a complete transfer after a restart.
    }
  }

  function announce(header as Array) {
    retire(cancelled);
    cancelled = null;
    if (manifest != null && manifest[1] != header[1]) { retire(manifest[1]); }
    Storage.setValue("header",header);
    manifest = header;
  }

  function isStaging(session) { return manifest != null && manifest[1] == session; }

  function read(key) { return prefix == null ? null : Storage.getValue(prefix + key); }

  function begin() {
    cleanup.stop();
    var active = Storage.getValue("active");
    prefix = "a/".equals(active) ? "b/" : "a/";
    journal = null;
    tileIndex = 0;
    pageIndex = 0;

    Storage.setValue(prefix+"turnCount",0);
    Storage.setValue(prefix+"hasMap",false);
  }

  // Record names before writing pages. Eight names share a journal entry, so the
  // counter needs one write per group and cleanup stays bounded per timer tick.
  function writePage(key, value) {
    if (journal == null) {
      var count = read("count");
      groups = count == null ? 0 : count;
      journal = [];
    }
    if (journal.size() == 0 || journal.size() >= 8) {
      journal = [key];
      Storage.setValue(prefix+"entry"+groups,journal);
      groups++;
      Storage.setValue(prefix+"count",groups);
    } else if (journal.indexOf(key) < 0) {
      journal.add(key);
      Storage.setValue(prefix+"entry"+(groups-1),journal);
    }
    Storage.setValue(prefix+key,value);
  }

  function finish(route as Array, turns) {
    if (!isStaging(route[1]) || turns != manifest[3] || tileIndex != manifest[4]) { return false; }
    Storage.setValue(prefix+"route",route);
    Storage.setValue("active",prefix);
    manifest = null;
    scheduleCleanup();
    return true;
  }

  function scheduleCleanup() {
    cleanup.stop();
    obsolete = "a/".equals(prefix) ? "b/" : "a/";
    if (Storage.getValue(obsolete+"count") != null) {
      cleanup.start(method(:reclaim),100,true);
    }
  }

  function reclaim() as Void {
    if (obsolete.equals(prefix)) { cleanup.stop(); return; }
    var n = Storage.getValue(obsolete+"count");
    if (n == null) { cleanup.stop(); return; }
    for (var i = 0; n > 0 && i < 10; i++) {
      n--;
      var entry = obsolete+"entry"+n;
      var keys = Storage.getValue(entry);
      if (keys instanceof Array) {
        for (var j = 0; j < keys.size(); j++) { Storage.deleteValue(obsolete+keys[j]); }
        i += keys.size()-1;
      }
      Storage.deleteValue(entry);
    }
    if (n > 0) { Storage.setValue(obsolete+"count",n); }
    else {
      cleanup.stop();
      Storage.deleteValue(obsolete+"route");
      Storage.deleteValue(obsolete+"trip");
      Storage.deleteValue(obsolete+"count");
    }
  }
}

function tileKey(span,x,y,page) {
  return span.toString()+"/"+x+"/"+y+"/"+page;
}
