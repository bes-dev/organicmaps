import Toybox.Application;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Timer;
import Toybox.Time;
import Toybox.WatchUi;

class OrganicMaps extends Application.AppBase {
  var nav as Guidance;
  var pages as Pages or Null;
  var pending as Array or Null;
  var next = 0;
  var expiry;
  var tile as Array or Null;
  var part = 0;
  var pageHeader as Array or Null;
  var cueSession;
  var sequence = 0;
  var receipt;

  function initialize() {
    AppBase.initialize();
    nav = new Guidance();
    var prefs = Storage.getValue("watchPrefs");
    if (prefs instanceof Array) { nav.localPrefs = prefs; }
    nav.configure(Storage.getValue("options"));
    restoreRoute();
    expiry = new Timer.Timer();
  }

  function restoreRoute() {
    restoreOffline(false);
  }

  function restoreOffline(keepLive) {
    pending = null;
    tile = null;
    pageHeader = null;
    nav.store.restore();
    if (keepLive) {
      // Only the offline slot changed. Leave the live fix, alerts and trip intact.
      nav.preview = nav.trip.session;
      // Retain a received line in RAM if only its offline copy failed.
      if (nav.data != null && nav.data[1] != nav.preview) { nav.data = null; }
      nav.turnPage = null;
      nav.turnCount = 0;
    } else {
      nav.preview = null;
      nav.suspended = null;
      nav.resetAlerts();
      nav.load(nav.store.read("route"));
    }
    nav.hasMap = !keepLive && nav.store.read("hasMap") == true;
    nav.progress = -1;
    nav.revision++;
  }

  function abandonOffline(session) {
    if (nav.suspended != null && nav.suspended.session == session) {
      pending = null;
      tile = null;
      pageHeader = null;
      nav.store.cancel(session);
      return;
    }
    var keep = nav.live && !nav.gps && nav.trip.session == session;
    if (nav.gps) { nav.setGps(false); }
    restoreOffline(keep);
    nav.store.cancel(session);
    Toybox.System.println("OM offline cancelled / live=" + keep + " line=" + nav.hasGeometry());
    nav.store.scheduleCleanup();
    WatchUi.requestUpdate();
  }

  function commitIfComplete() {
    if (nav.store.finish(nav.data,nav.turnCount)) {
      receipt = [5,nav.data[1],1];
    }
  }

  (:phoneTransport)
  function reply(packet as Array) as Void {
    Communications.transmit(packet,null,new RouteReceipt());
  }

  (:localSimulation)
  function reply(packet as Array) as Void {}

  function getInitialView() {
    nav.store.scheduleCleanup();
    Toybox.System.println("OM start / line=" + nav.hasGeometry());
    Communications.registerForPhoneAppMessages(method(:receive));
    if (nav.canUseGps() && nav.options[2] >= 2) { nav.setGps(true); }
    if (Toybox.System.getDeviceSettings().phoneConnected) {
      var cleared = Storage.getValue("cleared");
      reply(hello(cleared));
    }
    pages = new Pages(nav);
    return [pages,new Controls(pages)];
  }

  function hello(cleared) as Array {
    var interrupted = nav.store.manifest == null ? 0 : nav.store.manifest[1];
    return [10,nav.data == null ? 0 : nav.data[1],interrupted,nav.data == null && cleared != null ? cleared : 0];
  }

  function routeId() {
    if (nav.preview != null) { return nav.preview; }
    if (nav.suspended != null) { return nav.suspended.session; }
    if (nav.store.manifest != null) { return nav.store.manifest[1]; }
    return nav.data == null ? null : nav.data[1];
  }

  function clearRoute(session) {
    // The confirmation may outlive a route replacement.
    if (session == null || session != routeId()) { return false; }
    expiry.stop();
    nav.store.cleanup.stop();
    nav.setGps(false);
    var history = nav.store.retired;
    if (history.size() >= 16) { history = history.slice(1,null); }
    history.add(session);
    Storage.clearValues();
    Storage.setValue("options",nav.options);
    nav.savePreferences();
    Storage.setValue("retired",history);
    Storage.setValue("cleared",session);
    nav.full = false;
    receipt = null;
    restoreRoute();
    if (Toybox.System.getDeviceSettings().phoneConnected) { reply([13,session]); }
    WatchUi.requestUpdate();
    return true;
  }

  function onStop(state) {
    if (nav.preview == null && !nav.gps) { nav.trip.save(nav.store,true); }
    expiry.stop();
    nav.store.cleanup.stop();
    nav.setGps(false);
  }

  function expire() as Void {
    if (nav.gps) { return; }
    if (nav.preview == null) { nav.trip.save(nav.store,true); }
    nav.trip.pause();
    var active = nav.live;
    nav.live = false;
    if (nav.preview != null) {
      // Offer the saved route for inspection, never follow it automatically.
      var paused = nav.trip;
      if (nav.store.cancelled == nav.preview) {
        restoreRoute();
        nav.store.scheduleCleanup();
      } else {
        nav.preview = null;
        nav.load(nav.data);
      }
      nav.suspended = paused;
      Toybox.System.println("OM preview expired");
    } else if (active && nav.data != null && nav.flag(32)) {
      nav.setGps(true);
      nav.automatic = true;
    }
    WatchUi.requestUpdate();
  }

  function receive(message as Communications.PhoneAppMessage) as Void {
    accept(message.data);
    if (receipt != null) { reply(receipt); }
  }

  function receiveTile(p as Array) as Void {
    if (nav.full || !nav.store.isStaging(p[1]) || p.size() < 13 || (p.size()-13)%4 != 0 || p.size() > 157 ||
        p[3] < 1 || p[3] > 31 || p[12] <= 0 || p[7] < 0 || p[7] >= p[8] ||
        p[11] < -1 || p[11] >= p[12]) { return; }
    var manifest = nav.store.manifest;
    var preview = p[11] == -1;
    if (preview && (p[7] != 0 || p[8] != 1)) { return; }
    if (p[12] != manifest[4] ||
        (!preview && (p[11] != nav.store.tileIndex || p[7] != nav.store.pageIndex))) { return; }
    if (!preview && p[7] > 0 && (pageHeader == null || pageHeader[0] != p[4] ||
        pageHeader[1] != p[5] || pageHeader[2] != p[6] || pageHeader[3] != p[8] ||
        pageHeader[4] != p[11])) { return; }
    if (p[2] == 0) {
      // Single-message pages need no assembly buffer.
      tile = p[3] == 1 ? p : p.slice(0,null);
      part = 1;
    } else {
      if (tile == null || p[2] != part || p[3] != tile[3] || p[4] != tile[4] || p[5] != tile[5] ||
          p[6] != tile[6] || p[7] != tile[7] || p[8] != tile[8] || p[11] != tile[11] || p[12] != tile[12]) { return; }
      tile.addAll(p.slice(13,null));
      part++;
    }
    if (part != p[3]) { return; }
    if (!preview && p[7] == 0 && p[8] > 1) { pageHeader = [p[4],p[5],p[6],p[8],p[11]]; }
    var key = tileKey(p[4],p[5],p[6],p[7]);
    if (preview) {
      var existing = nav.store.read(key) as Array or Null;
      if (existing != null && existing[1] == p[1]) { tile = null; return; }
    }
    nav.store.writePage(key,tile);
    if (!preview) { nav.store.pageIndex++; }
    if (p[7]+1 == p[8]) {
      var oldProgress = nav.progress;
      if (!preview) {
        pageHeader = null;
        nav.store.tileIndex++;
        nav.store.pageIndex = 0;
        nav.progress = (p[11]+1)*100/p[12];
      }
      if (!nav.hasMap) {
        nav.hasMap = true;
        Storage.setValue(nav.store.prefix+"hasMap",true);
      }
      if (!preview) { commitIfComplete(); }
      // A background tile must not wake the guidance or trip screens.
      if (pages != null && pages.page == 1 && nav.options[7] == 2 &&
          pages.layer.intersects(p[4],p[5],p[6])) {
        nav.revision++;
        WatchUi.requestUpdate();
      } else if (!nav.live && !nav.gps && oldProgress != nav.progress &&
                 pages != null && pages.page == 0) {
        WatchUi.requestUpdate();
      }
    }
    tile = null;
  }

  function accept(p) as Void {
    receipt = null;
    if (!(p instanceof Array) || p.size() < 2) { return; }
    try {
      processPacket(p);
    } catch (ex instanceof Lang.StorageFullException) {
      if (p[0] == 6) { return; }
      receipt = [5,p[1],0];
      nav.full = true;
      abandonOffline(p[1]);
    }
  }

  function processPacket(p as Array) as Void {
    if (p[0] == 6 && p.size() == 14) {
      if (p[1] < nav.options[1]) { return; }
      var mode = nav.options[2];
      nav.configure(p);
      Storage.setValue("options",p);
      if (nav.data != null && (mode != p[2] || (nav.automatic && !nav.flag(32)))) {
        nav.setGps(p[2] >= 2 && nav.canUseGps() && nav.suspended == null);
      }
      WatchUi.requestUpdate();
      return;
    }
    if (p[0] == 9 && p.size() == 3) {
      if ((Time.now().value()-p[1]).abs() <= 8) {
        if (p[2] > 0) { nav.alerts.test(p[2]); }
        receipt = [9,p[1]];
      }
      return;
    }
    var session = p[1];
    if (nav.store.isRetired(session)) { return; }
    if (nav.store.cancelled == session && p[0] != 7 && p[0] != 3) { return; }
    var current = nav.data == null ? null : nav.data[1];
    if (p[0] == 11) {
      if (nav.store.isStaging(session)) { return; }
      if (session == current) {
        receipt = [5,session,1];
        return;
      }
      if (p.size() != 5 || p[2] != 1 || p[3] < 0 || p[4] < 0) {
        nav.store.retire(session);
        receipt = [5,session,0];
        return;
      }
      retireSuspended(session);
      if (nav.preview != session) {
        nav.store.retire(nav.preview);
        nav.preview = null;
        if (!nav.gps) {
          expiry.stop();
          nav.live = false;
          WatchUi.requestUpdate();
        }
      }
      nav.store.retire(current);
      nav.store.announce(p);
      pageHeader = null;
      pending = null;
      tile = null;
      return;
    }
    if (p[0] == 12 && p.size() == 2) {
      if (!nav.store.isStaging(session) && nav.preview != session) { return; }
      abandonOffline(session);
      return;
    }
    if (p[0] == 8 && current == session && nav.store.isStaging(session) &&
        p.size() >= 9 && (p.size()-4)%5 == 0 && nav.store.manifest[3] == p[3]) {
      nav.storeTurns(p);
      commitIfComplete();
      return;
    }
    if ((p[0] == 2 || p[0] == 7) && p.size() == 16 && (!nav.gps || nav.automatic)) {
      if (p[0] == 2 ? current != session : nav.options[2] >= 2) { return; }
      if (p[15] <= 0 || (cueSession == session && p[15] <= sequence) || !nav.alerts.fresh(p[10])) { return; }
      cueSession = session;
      sequence = p[15];
      if (nav.preview != session && current != session) {
        if (nav.preview == null && nav.trip.session == current) { nav.trip.save(nav.store,true); }
        if (nav.store.manifest != null && !nav.store.isStaging(session)) {
          nav.store.retire(nav.store.manifest[1]);
        }
        retireSuspended(session);
        nav.store.retire(nav.preview);
        nav.store.retire(current);
        nav.resetAlerts();
        nav.alerts.stamp = p[10];
        nav.preview = session;
        Toybox.System.println("OM preview started / pending=" + nav.store.isStaging(session));
      }
      if (nav.automatic) { nav.setGps(false); }
      showLive(p);
      return;
    }
    if (p[0] == 1 && p.size() > 10) {
      if (session == current || !nav.store.isStaging(session)) { return; }
      // Keep using the previous route until all numbered chunks arrive.
      if (p.size() > 154 || p[3] < 1 || p[3] > 14) { return; }
      if (p[2] == 0) {
        pending = p.slice(0, 10);
        next = 0;
      }
      if (pending == null || p[1] != pending[1] || p[2] != next ||
          p[3] != pending[3]) { return; }
      pending.addAll(p.slice(10, null));
      next++;
      if (next == p[3]) {
        if (pending[9] >= 2 && pending[9] <= 640 && pending.size() == 10 + 3 * pending[9]) {
          nav.store.retire(current);
          retireSuspended(session);
          if (nav.preview != session) { nav.store.retire(nav.preview); }
          nav.store.begin();
          pageHeader = null;
          tile = null;
          nav.full = false;
          nav.progress = -1;
          nav.hasMap = false;
          var keep = nav.preview == pending[1] && nav.live;
          if (!keep) { nav.resetAlerts(); }
          nav.preview = null;
          nav.turnPage = null;
          nav.turnCount = 0;
          nav.lastTurnEnd = null;
          if (keep) {
            nav.data = pending;
            nav.lastSegment = -1;
            nav.lastTurnStart = 0;
          }
          else { nav.load(pending); }
          commitIfComplete();
          Toybox.System.println("OM geometry ready");
          if (nav.options[2] >= 2) { nav.setGps(true); }
          WatchUi.requestUpdate();
        }
        pending = null;
      }
    } else if (nav.data != null && p[1] == nav.data[1] && p[0] == 4) {
      receiveTile(p);
    } else if (p[0] == 3) {
      nav.store.retire(session);
      if (nav.suspended != null && nav.suspended.session == session) {
        nav.suspended = null;
        nav.store.manifest = null;
        WatchUi.requestUpdate();
        return;
      }
      if (nav.preview != session && current != session && !nav.store.isStaging(session)) { return; }
      expiry.stop();
      var wasPreview = nav.preview == session;
      nav.preview = null;
      if (nav.automatic) { nav.setGps(false); }
      if (!nav.gps) {
        if (!wasPreview && nav.trip.session == current) { nav.trip.save(nav.store,true); }
        nav.trip.pause();
        nav.live = false;
      }
      if (wasPreview || nav.store.isStaging(p[1])) {
        restoreRoute();
        nav.store.scheduleCleanup();
      }
      WatchUi.requestUpdate();
    }
  }

  function retireSuspended(session) {
    if (nav.suspended != null && nav.suspended.session != session) {
      nav.store.retire(nav.suspended.session);
      nav.suspended = null;
    }
  }

  function showLive(p as Array) {
    var dx = p[2]-nav.x;
    var dy = p[3]-nav.y;
    if (dx.abs()+dy.abs() >= 4) { nav.heading = Math.atan2(dx,dy); }
    nav.x = p[2];
    nav.y = p[3];
    nav.off = p[5] < 0;
    nav.angle = p[4];
    nav.bearingOnly = false;
    nav.distance = p[5];
    nav.left = p[6];
    nav.seconds = p[7];
    nav.live = true;
    nav.stage = p[9];
    nav.exitNumber = p[11];
    nav.street = p[12];
    nav.selectTrip(p[1]);
    nav.trip.sample(p[10],nav.x,nav.y,p[13] == -10000 ? null : p[13],p[14] < 0 ? null : p[14]/100.0);
    if (nav.preview == null) { nav.trip.save(nav.store,false); }
    nav.alerts.play(nav.alerts.cue(p[8],nav.stage,nav.angle,nav.off,nav.left,nav.exitNumber > 0));
    expiry.stop();
    expiry.start(method(:expire), 30000, false);
    WatchUi.requestUpdate();
  }
}
