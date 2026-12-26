import Toybox.Application;
import Toybox.Test;
import Toybox.WatchUi;
import Toybox.Lang;
import Toybox.Time;
import Toybox.Math;

(:test)
function guidanceTest(logger) {
  var nav = new Guidance();
  nav.load([1, 23, 0, 1, 4700000, 1900000, 758, 10, 4, 3,
            0, 0, 0, 0, 100, 100, 100, 100, 200]);
  nav.y = 25;
  nav.follow(0.0);
  Test.assertEqual(175, nav.left);
  Test.assertEqual(0, nav.angle);
  Test.assert(!nav.off);
  nav.x = 50;
  nav.y = 100;
  nav.follow(0.0);
  Test.assertEqual(50, nav.left);
  Test.assert((nav.angle - 90).abs() <= 1);
  nav.y = 180;
  nav.follow(0.0);
  Test.assert(nav.off);
  Test.assertEqual(80, nav.distance);
  nav.x = 100;
  nav.y = 100;
  nav.follow(null);
  Test.assertEqual(0, nav.left);
  return true;
}

(:test)
function transferTest(logger) {
  var app = Application.getApp() as OrganicMaps;
  app.accept([11,22,1,0,0]);
  app.accept([1, 22, 0, 1, 0, 0, 1112, -1, -1, 2, 0, 0, 0, 0, 40, 40]);
  app.accept([11,23,1,0,0]);
  app.accept([1, 23, 0, 2, 0, 0, 1112, -1, -1, 2, 0, 0, 0]);
  app.accept([1, 99, 1, 2, 0, 0, 1112, -1, -1, 2, 0, 60, 60]);
  Test.assertEqual(40, app.nav.left);
  app.accept([1, 23, 1, 2, 0, 0, 1112, -1, -1, 2, 0, 70, 70]);
  Test.assertEqual(70, app.nav.left);
  var saved = app.nav.store.read("route") as Toybox.Lang.Array;
  Test.assertEqual(16, saved.size());
  app.accept([2,22,3,5,90,12,65,50,-1,0,Time.now().value(),0,"",-10000,-1,1]);
  Test.assert(!app.nav.live);
  app.accept([2,23,3,5,90,12,65,50,-1,0,Time.now().value(),0,"",-10000,-1,1]);
  Test.assert(app.nav.live && !app.nav.gps);
  Test.assertEqual(90, app.nav.angle);
  app.accept([3, 23]);
  Test.assert(!app.nav.live);
  Storage.clearValues();
  return true;
}

(:test)
function controlsTest(logger) {
  var pages = new Pages(new Guidance());
  pages.nav.load([1,75,0,1,0,0,1112,0,0,2,0,0,0,0,75,75]);
  pages.nav.options[7] = 0;
  var controls = new Controls(pages);
  controls.onPreviousPage();
  Test.assertEqual(3, pages.page);
  controls.onNextPage();
  Test.assertEqual(0, pages.page);
  controls.onSelect();
  Test.assertEqual(1, pages.page);
  controls.onSelect();
  controls.onPreviousPage();
  Test.assertEqual(2.0, pages.scale);
  controls.onBack();
  Test.assertEqual(0, pages.browse);
  return true;
}

(:test)
function largestRouteTest(logger) {
  var app = Application.getApp() as OrganicMaps;
  app.accept([11,567,1,0,0]);
  for (var i = 0; i < 14; i++) {
    var p = [1, 567, i, 14, 0, 0, 1112, 12, 20, 640];
    for (var j = 0; j < (i == 13 ? 48 : 144); j++) {
      p.add(i * 144 + j);
    }
    app.accept(p);
  }
  var saved = app.nav.store.read("route") as Toybox.Lang.Array;
  Test.assertEqual(1930, saved.size());
  Test.assertEqual(1919, saved[1929]);
  Storage.clearValues();
  return true;
}

(:test)
function mapLevelsTest(logger) {
  var app = Application.getApp() as OrganicMaps;
  app.accept([11,41,1,0,1]);
  app.accept([1, 41, 0, 1, 0, 0, 1112, -1, -1, 2, 0, 0, 0, 0, 40, 40]);
  var pages = new Pages(app.nav);
  var key = tileKey(384, -1, 2, 0);
  Test.assertEqual(384, pages.layer.tileSpan(pages.scale));
  pages.scale = 0.5;
  Test.assertEqual(1024, pages.layer.tileSpan(pages.scale));
  pages.scale = 0.125;
  Test.assertEqual(4096, pages.layer.tileSpan(pages.scale));
  app.accept([4, 41, 0, 2, 384, -1, 2, 0, 1, 0xffffff, 0, 0, 1, 0x78a984, 0, 5, 65536]);
  app.accept([4, 40, 1, 2, 384, -1, 2, 0, 1, 0xffffff, 0, 0, 1, -1, 5, "Park", 0]);
  Test.assert(app.nav.store.read(key) == null);
  app.accept([2,41,2,1,45,50,90,30,-1,0,Time.now().value(),0,"",-10000,-1,1]);
  app.accept([4, 41, 1, 2, 384, -1, 2, 0, 1, 0xffffff, 0, 0, 1, -1, 5, "Park", 0]);
  var tile = app.nav.store.read(key) as Toybox.Lang.Array;
  Test.assertEqual("Park", tile[19]);
  Test.assertEqual(100, app.nav.progress);
  Test.assertEqual(45, app.nav.angle);
  Test.assertEqual(-1, pages.layer.signed16(65535));
  app.expire();
  Test.assert(!app.nav.live);
  Storage.clearValues();
  return true;
}

(:test)
function maneuverAlertsTest(logger) {
  var alerts = new Alerts();
  var now = Toybox.Time.now().value();
  Test.assert(!alerts.fresh(now-30));
  Test.assert(alerts.fresh(now));
  Test.assert(!alerts.fresh(now-1));
  Test.assertEqual(0,alerts.cue(1,0,-90,false,310,false));
  Test.assertEqual(1,alerts.cue(1,1,-90,false,220,false));
  Test.assertEqual(0,alerts.cue(1,1,-90,false,210,false));
  Test.assertEqual(2,alerts.cue(1,2,-90,false,200,false));
  Test.assertEqual(0,alerts.cue(1,1,-90,false,204,false));
  Test.assertEqual(2,alerts.cue(2,2,-90,false,170,false));
  Test.assertEqual(3,alerts.cue(3,2,90,false,98,false));
  Test.assertEqual(4,alerts.cue(-1,0,0,true,92,false));
  Test.assertEqual(0,alerts.cue(-1,0,0,true,92,false));
  Test.assertEqual(5,alerts.cue(4,2,0,false,6,false));
  Test.assertEqual(0,alerts.cue(4,2,0,false,4,false));
  return true;
}

(:test)
function freshGuidanceTest(logger) {
  var app = Application.getApp() as OrganicMaps;
  app.accept([11,76,1,0,0]);
  app.accept([1, 76, 0, 1, 0, 0, 1112, -1, -1, 2, 0, 0, 0, 0, 80, 80]);
  app.nav.alerts.enabled = false;
  var now = Toybox.Time.now().value();
  app.accept([2,76,0,20,-90,10,60,55,7,2,now-30,0,"",-10000,-1,1]);
  Test.assert(!app.nav.live);
  app.accept([2,76,0,20,-90,10,60,55,7,2,now,0,"",-10000,-1,2]);
  Test.assert(app.nav.live);
  Test.assertEqual(7,app.nav.alerts.turn);
  Test.assertEqual(2,app.nav.alerts.stage);
  Test.assert(!app.nav.hasMap);
  Storage.clearValues();
  return true;
}

(:test)
function settingsAndOfflineTest(logger) {
  var app = Application.getApp() as OrganicMaps;
  var now = Toybox.Time.now().value();
  app.accept([6,now,0,60,15,78,2,0,2,25,0,70,18,5]);
  app.accept([7,91,0,0,-90,26,200,130,1,1,now,0,"Hill",-10000,-1,1]);
  Test.assert(app.nav.live);
  Test.assertEqual(91,app.nav.preview);
  app.accept([11,91,1,2,0]);
  app.accept([1,91,0,1,0,0,1112,9,10,2,0,0,0,0,200,200]);
  Test.assert(app.nav.live && app.nav.preview == null);
  Test.assertEqual("Hill",app.nav.street);
  Test.assertEqual(70,app.nav.alerts.strength);
  Test.assert(!app.nav.alerts.enabled);
  app.accept([8,91,0,2,50,-90,0,1,"Hill"]);
  app.accept([8,91,1,2,120,90,0,3,"Market"]);
  app.nav.load(app.nav.store.read("route"));
  Test.assertEqual(2,app.nav.turnCount);
  app.nav.nextTurn(33,8);
  Test.assertEqual(17,app.nav.distance);
  Test.assertEqual(1,app.nav.stage);
  app.accept([6,now,0,60,15,94,2,0,2,25,0,70,20,10]);
  app.nav.nextTurn(10,5);
  Test.assertEqual(2,app.nav.stage);
  app.nav.nextTurn(40,8);
  Test.assertEqual(2,app.nav.stage);
  app.nav.nextTurn(60,8);
  Test.assertEqual(90,app.nav.angle);
  Test.assertEqual("Market",app.nav.street);
  app.nav.nextTurn(5,null);
  Test.assertEqual("Hill",app.nav.street);
  app.nav.x = 35;
  app.nav.y = 70;
  app.nav.follow(0.0);
  Test.assert(app.nav.off);
  Test.assert((app.nav.angle + 90).abs() <= 1);
  Storage.clearValues();
  return true;
}

(:test)
function touchNavigationTest(logger) {
  var nav = new Guidance();
  nav.configure([6,0,0,30,8,223,1,0,1,50,1,100,18,5]);
  var page = new Pages(nav);
  page.radius = 195;
  var input = new Controls(page);
  input.tap(195,195);
  Test.assertEqual(0,page.page);
  nav.load([1,75,0,1,0,0,1112,0,0,2,0,0,0,0,75,75]);
  input.tap(195,195);
  Test.assertEqual(1,page.page);
  input.swipe(Toybox.WatchUi.SWIPE_UP);
  Test.assertEqual(2,page.page);
  input.tap(257,294);
  Test.assert(!nav.alerts.enabled && !nav.gps);
  input.tap(195,125);
  Test.assertEqual(0,page.page);
  Test.assert(!nav.alerts.enabled && !nav.gps);
  input.swipe(Toybox.WatchUi.SWIPE_RIGHT);
  Test.assertEqual(3,page.page);
  input.tap(270,162);
  Test.assert(page.average);
  input.swipe(Toybox.WatchUi.SWIPE_DOWN);
  Test.assertEqual(2,page.page);
  input.swipe(Toybox.WatchUi.SWIPE_DOWN);
  Test.assertEqual(1,page.page);
  input.tap(63,195);
  Test.assertEqual(0,page.page);
  return true;
}

(:test)
function touchMapTest(logger) {
  var nav = new Guidance();
  nav.load([1,75,0,1,0,0,1112,0,0,2,0,0,0,0,75,75]);
  var page = new Pages(nav);
  page.page = 1;
  page.radius = 195;
  var input = new Controls(page);
  Test.assert(!input.drag(Toybox.WatchUi.DRAG_TYPE_START,195,195));
  input.tap(328,148);
  Test.assertEqual(2.0,page.scale);
  input.drag(Toybox.WatchUi.DRAG_TYPE_START,180,180);
  input.drag(Toybox.WatchUi.DRAG_TYPE_CONTINUE,210,165);
  Test.assert(page.dragging && page.offsetX == 30 && page.offsetY == -15);
  input.drag(Toybox.WatchUi.DRAG_TYPE_STOP,240,140);
  Test.assert(!page.dragging && page.cx == -30 && page.cy == -20);
  input.tap(328,242);
  Test.assertEqual(1.0,page.scale);
  for (var n=0; n<9; n++) { input.tap(328,242); }
  Test.assertEqual(0.0625,page.scale);
  for (var m=0; m<12; m++) { input.tap(328,148); }
  Test.assertEqual(8.0,page.scale);
  nav.x = 11;
  nav.y = -7;
  input.tap(195,320);
  Test.assert(page.cx == 11 && page.cy == -7 && page.browse == 0);
  return true;
}

(:test)
function roundHitTargetsTest(logger) {
  var view = new Pages(new Guidance());
  var radii = [195,208,227];
  for (var i=0; i<radii.size(); i++) {
    var r = radii[i];
    view.radius = r;
    view.browse = 0;
    Test.assertEqual(-1,view.hitMapButton(r,r));
    Test.assertEqual(-1,view.hitMapButton(r+r*68/100,r));
    Test.assertEqual(-1,view.hitMapButton(r,r+r*64/100));
    view.browse = 1;
    Test.assertEqual(3,view.hitMapButton(r,r+r*64/100));
    Test.assertEqual(-1,view.statHit(r-r*32/100,r+r*51/100));
    Test.assertEqual(1,view.statHit(r+r*32/100,r+r*51/100));
    Test.assertEqual(0,view.statHit(r,r+r*51/100));
  }
  return true;
}

(:test)
function transactionalRouteTest(logger) {
  Storage.clearValues();
  var app = Application.getApp() as OrganicMaps;
  app.accept([11,50,1,0,0]);
  app.accept([1,50,0,1,0,0,1112,0,0,2,0,0,0,0,100,100]);
  app.accept([11,51,1,1,1]);
  app.accept([1,51,0,1,0,0,1112,0,0,2,0,0,0,0,200,200]);
  var restart = new RouteStore();
  var old = restart.read("route") as Toybox.Lang.Array;
  Test.assertEqual(50,old[1]);
  app.accept([8,51,0,1,50,90,0,2,"Road"]);
  app.accept([4,51,0,1,384,0,0,0,1,0,1,-1,1,10,20,30,40]);
  restart.restore();
  old = restart.read("route") as Toybox.Lang.Array;
  Test.assertEqual(50,old[1]);
  app.accept([4,51,0,1,384,0,0,0,1,0,1,0,1,11,22,33,44]);
  restart.restore();
  var saved = restart.read("route") as Toybox.Lang.Array;
  Test.assertEqual(51,saved[1]);
  Test.assertEqual(1,restart.read("turnCount"));
  var tile = restart.read(tileKey(384,0,0,0)) as Toybox.Lang.Array;
  Test.assertEqual(11,tile[13]);
  app.accept([11,52,1,2,0]);
  app.accept([1,52,0,1,0,0,1112,0,0,2,0,0,0,0,300,300]);
  app.accept([8,52,1,2,20,90,0,2,"Lost"]);
  app.accept([3,52]);
  Test.assertEqual(51,app.nav.data[1]);
  Storage.clearValues();
  return true;
}

(:test)
function turnIconsTest(logger) {
  Test.assertEqual(Rez.Drawables.SimpleLeft2,maneuverIcon(-90,0,false,false));
  Test.assertEqual(Rez.Drawables.SimpleRight3,maneuverIcon(90,0,false,true));
  Test.assertEqual(Rez.Drawables.UturnLeft3,maneuverIcon(-180,0,false,true));
  Test.assertEqual(Rez.Drawables.UturnRight3,maneuverIcon(180,0,false,true));
  Test.assertEqual(Rez.Drawables.Round2,maneuverIcon(0,3,false,false));
  Test.assertEqual(Rez.Drawables.FinishPoint2,maneuverIcon(0,0,true,false));
  return true;
}

function baselineRoute(session) as OrganicMaps {
  Storage.clearValues();
  var app = Application.getApp() as OrganicMaps;
  app.expiry.stop();
  app.cueSession = null;
  app.restoreRoute();
  app.nav.configure([6,0,0,30,8,222,1,1,1,50,1,100,18,5]);
  app.accept([11,session,1,0,0]);
  app.accept([1,session,0,1,0,0,1112,0,0,2,0,0,0,0,100,100]);
  return app;
}

(:test)
function stopThenLateLiveTest(logger) {
  var app = baselineRoute(50);
  var t = Time.now().value();
  app.accept([2,50,0,10,90,30,90,50,3,1,t-2,0,"",-10000,-1,1]);
  app.accept([3,50]);
  Test.assert(!app.nav.live);
  app.accept([2,50,0,11,90,29,89,49,3,1,t-1,0,"",-10000,-1,2]);
  Test.assert(!app.nav.live);
  return true;
}

(:test)
function restartBeforeGeometryTest(logger) {
  var app = baselineRoute(50);
  app.accept([11,51,1,2,1]);
  app.restoreRoute();
  app.accept([1,51,0,1,0,0,1112,0,0,2,0,0,0,0,200,200]);
  var restart = new RouteStore();
  var saved = restart.read("route") as Array;
  Test.assertEqual(50,saved[1]);
  return true;
}

(:test)
function oldPreviewOverNewRouteTest(logger) {
  var app = baselineRoute(50);
  app.accept([11,51,1,0,0]);
  app.accept([1,51,0,1,0,0,1112,0,0,2,0,0,0,0,200,200]);
  app.accept([7,50,0,50,90,15,50,30,1,1,Time.now().value()-1,0,"Old turn",-10000,-1,1]);
  Test.assert(app.nav.preview == null);
  return true;
}

(:test)
function firstPreviewTimeTest(logger) {
  var app = baselineRoute(50);
  var t = Time.now().value();
  app.accept([7,51,0,10,90,20,90,50,3,1,t,0,"New",-10000,-1,1]);
  app.accept([7,51,0,5,-90,40,95,55,2,1,t-5,0,"Old",-10000,-1,2]);
  Test.assertEqual("New",app.nav.street);
  return true;
}

(:test)
function latePreviewTileTest(logger) {
  var app = baselineRoute(50);
  app.accept([11,51,1,0,1]);
  app.accept([1,51,0,1,0,0,1112,0,0,2,0,0,0,0,200,200]);
  app.accept([4,51,0,1,384,0,0,0,1,0,1,0,1,11,22,33,44]);
  app.accept([4,51,0,1,384,0,0,0,1,0,1,-1,1,10,20,30,40]);
  var saved = app.nav.store.read(tileKey(384,0,0,0)) as Array;
  Test.assertEqual(11,saved[13]);
  return true;
}

(:test)
function parallelReturnTest(logger) {
  var nav = new Guidance();
  nav.load([1,12,0,1,0,0,1112,0,0,4,0,0,0,0,200,200,8,200,208,8,0,408]);
  nav.x = 0;
  nav.y = 5;
  nav.follow(0.0);
  Test.assertEqual(403,nav.left);
  nav.x = 5;
  nav.y = 7;
  nav.follow(0.0);
  Test.assertEqual(401,nav.left);
  nav.x = 0;
  nav.y = 200;
  nav.follow(0.0);
  nav.x = 8;
  nav.follow(Math.PI/2);
  nav.y = 180;
  nav.follow(Math.PI);
  Test.assertEqual(180,nav.left);
  return true;
}

(:test)
function cancelOfflineTest(logger) {
  var app = baselineRoute(50);
  app.accept([11,51,1,1,1]);
  var geometry = [1,51,0,1,0,0,1112,0,0,2,0,0,0,0,200,200];
  app.accept(geometry);
  app.accept([12,51]);
  app.restoreRoute();
  app.accept(geometry);
  Test.assertEqual(50,app.nav.data[1]);
  app.accept([7,51,0,10,90,20,90,50,3,1,Time.now().value(),0,"Elm",-10000,-1,1]);
  Test.assert(app.nav.live);
  Test.assertEqual("Elm",app.nav.street);
  app.accept([3,51]);
  Test.assert(!app.nav.live);
  return true;
}

(:test)
function retiredAndUnknownSessionsTest(logger) {
  var app = baselineRoute(50);
  app.accept([3,50]);
  app.restoreRoute();
  app.accept([2,50,0,10,90,30,90,50,-1,0,Time.now().value(),0,"",-10000,-1,1]);
  Test.assert(!app.nav.live);
  app.accept([11,20,2,0,0]);
  app.accept([1,20,0,1,0,0,1112,0,0,2,0,0,0,0,200,200]);
  Test.assertEqual(50,app.nav.data[1]);
  app.accept([11,19,1,0,0]);
  app.accept([1,19,0,1,0,0,1112,0,0,2,0,0,0,0,100,100]);
  app.accept([2,19,0,10,90,30,90,50,-1,0,Time.now().value(),0,"",-10000,-1,1]);
  Test.assert(app.nav.live && app.nav.data[1] == 19);
  return true;
}

(:test)
function roundaboutAlertTest(logger) {
  var alerts = new Alerts();
  alerts.flags = 1;
  Test.assertEqual(1,alerts.cue(1,1,0,false,150,true));
  Test.assertEqual(6,alerts.cue(1,2,0,false,100,true));
  Test.assertEqual(0,alerts.cue(1,2,0,false,98,true));
  return true;
}

(:test)
function multiPageMapTest(logger) {
  var app = baselineRoute(50);
  app.accept([11,51,1,0,1]);
  app.accept([1,51,0,1,0,0,1112,0,0,2,0,0,0,0,200,200]);
  app.accept([4,51,0,1,384,0,0,0,2,0,1,0,1,11,22,33,44]);
  app.accept([4,51,0,1,384,0,0,0,1,0,1,-1,1,10,20,30,40]);
  Test.assertEqual(11,(app.nav.store.read(tileKey(384,0,0,0)) as Array)[13]);
  Test.assert(app.nav.store.manifest != null && app.receipt == null);
  app.accept([4,51,0,1,384,0,0,1,2,0,1,0,1,12,23,34,45]);
  Test.assert(app.nav.store.manifest == null && (app.receipt as Array)[2] == 1);
  app.restoreRoute();
  Test.assertEqual(51,app.nav.data[1]);
  Test.assertEqual(12,(app.nav.store.read(tileKey(384,0,0,1)) as Array)[13]);
  return true;
}

(:test)
function loopStartTest(logger) {
  var nav = new Guidance();
  nav.load([1,12,0,1,0,0,1112,0,0,4,0,0,0,0,200,200,8,200,208,8,0,408]);
  nav.x = 7;
  nav.y = 3;
  nav.follow(0.0);
  Test.assertEqual(405,nav.left);
  return true;
}

(:test)
function interleavedChunksTest(logger) {
  var app = baselineRoute(50);
  app.accept([11,51,1,0,1]);
  app.accept([1,51,0,1,0,0,1112,0,0,2,0,0,0,0,200,200]);
  app.accept([4,51,0,2,384,0,0,0,1,0,1,0,1,11,22,33,44]);
  app.accept([4,51,1,2,384,1,0,0,1,0,1,0,1,12,23,34,45]);
  Test.assert(app.nav.store.manifest != null && app.receipt == null);
  app.accept([4,51,1,2,384,0,0,0,1,0,1,0,1,12,23,34,45]);
  Test.assert(app.nav.store.manifest == null && (app.receipt as Array)[2] == 1);
  app.accept([12,51]);
  Test.assertEqual(51,app.nav.data[1]);
  return true;
}

(:test)
function reclaimJournalTest(logger) {
  Storage.clearValues();
  var app = Application.getApp() as OrganicMaps;
  app.expiry.stop();
  app.restoreRoute();
  var store = app.nav.store;
  store.announce([11,33,1,0,0]);
  store.begin();
  var old = store.prefix;
  for (var i = 0; i < 17; i++) { store.writePage("page"+i,[i]); }
  Test.assertEqual(3,store.read("count"));
  Test.assert(store.finish([1,33],0));
  store.announce([11,34,1,0,0]);
  store.begin();
  Test.assert(!store.prefix.equals(old));
  store.writePage("page0",[99]);
  Test.assert(store.read("page0") != null);
  Test.assert(store.finish([1,34],0));
  Test.assert(store.read("page0") != null);
  store.restore();
  store.scheduleCleanup();
  Test.assertEqual(old,store.obsolete);
  store.reclaim();
  store.reclaim();
  for (var j = 0; j < 17; j++) { Test.assert(Storage.getValue(old+"page"+j) == null); }
  Test.assertEqual(99,(store.read("page0") as Array)[0]);
  Storage.clearValues();
  return true;
}

(:test)
function rollbackRetainsTurnsAndMapTest(logger) {
  var app = baselineRoute(50);
  app.accept([11,9,1,1,1]);
  app.accept([1,9,0,1,0,0,1112,0,0,2,0,0,0,0,100,100]);
  app.accept([8,9,0,1,40,90,0,1,"Home"]);
  app.accept([4,9,0,1,384,0,0,0,1,0,1,0,1,11,22,33,44]);
  app.accept([11,8,1,1,1]);
  app.accept([1,8,0,1,0,0,1112,0,0,2,0,0,0,0,200,200]);
  app.accept([8,8,0,1,35,-90,0,1,"Away"]);
  app.accept([4,8,0,1,384,0,0,0,1,0,1,-1,1,10,20,30,40]);
  app.restoreRoute();
  app.nav.store.scheduleCleanup();
  app.nav.store.reclaim();
  Test.assertEqual(9,app.nav.data[1]);
  Test.assertEqual("Home",(app.nav.store.read("turn0") as Array)[8]);
  Test.assertEqual(11,(app.nav.store.read(tileKey(384,0,0,0)) as Array)[13]);
  return true;
}

(:test)
function tripMetricsTest(logger) {
  var trip = new Trip(3,null);
  trip.sample(100,0,0,-12,1.5);
  trip.sample(102,1,1,-10,0);
  trip.sample(105,6,8,-5,2);
  trip.sample(105,100,100,50,8);
  trip.sample(110,6,18,-11,2);
  Test.assertEqual(20,trip.distance.toNumber());
  Test.assertEqual(10,trip.elapsed);
  Test.assertEqual(7,trip.ascent);
  Test.assertEqual(6,trip.descent);
  trip.sample(150,0,800,null,null);
  Test.assertEqual(20,trip.distance.toNumber());
  Test.assert(trip.altitude == null);
  trip.sample(155,0,810,100,2);
  Test.assertEqual(7,trip.ascent);
  Test.assertEqual(30,trip.distance.toNumber());
  return true;
}

(:test)
function clearAndCheckpointTest(logger) {
  var app = baselineRoute(50);
  var now = Time.now().value();
  app.accept([2,50,0,0,90,30,90,50,3,1,now-5,0,"Hill",120,180,1]);
  app.accept([2,50,0,10,90,20,80,40,3,1,now,0,"Hill",126,200,2]);
  Test.assertEqual(126,app.nav.trip.altitude);
  Test.assertEqual(6,app.nav.trip.ascent);
  Test.assertEqual(10,app.nav.trip.distance.toNumber());
  app.nav.trip.save(app.nav.store,true);
  app.restoreRoute();
  Test.assertEqual(6,app.nav.trip.ascent);
  Test.assertEqual(5,app.nav.trip.elapsed);
  var page = new Pages(app.nav);
  page.page = 3;
  page.radius = 195;
  Test.assert(page.clearHit(195,304) && !page.clearHit(195,100));
  var confirm = new ClearRouteDelegate(page,50);
  confirm.onResponse(WatchUi.CONFIRM_NO);
  Test.assert(app.nav.data != null);
  app.accept([11,51,1,1,1]);
  confirm.onResponse(WatchUi.CONFIRM_YES);
  Test.assert(app.nav.data != null);
  var replace = new ClearRouteDelegate(page,51);
  replace.onResponse(WatchUi.CONFIRM_YES);
  Test.assert(app.nav.data == null && !app.nav.gps && !app.nav.live && page.page == 0);
  Test.assert(Storage.getValue("active") == null && Storage.getValue("options") != null);
  app.accept([7,51,0,10,90,20,80,40,3,1,now,0,"Hill",-10000,-1,1]);
  Test.assert(!app.nav.live);
  app.restoreRoute();
  Test.assert(app.nav.data == null);
  return true;
}

(:test)
function tripSourcesTest(logger) {
  var app = baselineRoute(50);
  var t = Time.now().value();
  app.accept([2,50,0,0,90,30,90,50,3,1,t-10,0,"Hill",-10000,-1,1]);
  Test.assert(!app.nav.trip.hasHeight && app.nav.trip.speed == null);
  app.accept([2,50,0,20,90,10,70,40,3,1,t-5,0,"Hill",-15,400,2]);
  Test.assertEqual(20,app.nav.trip.distance.toNumber());
  Test.assertEqual(-15,app.nav.trip.altitude);
  app.accept([7,40,0,0,90,10,80,40,3,1,t-3,0,"Preview",-10000,-1,1]);
  Test.assertEqual(0,app.nav.trip.distance.toNumber());
  app.accept([3,40]);
  Test.assertEqual(20,app.nav.trip.distance.toNumber());
  app.accept([11,39,1,0,0]);
  app.accept([1,39,0,1,0,0,1112,0,0,2,0,0,0,0,200,200]);
  Test.assertEqual(0,app.nav.trip.distance.toNumber());
  Test.assert(!app.nav.trip.hasHeight);
  return true;
}

(:test)
function watchMenuTest(logger) {
  var app = baselineRoute(50);
  var nav = app.nav;
  nav.resetPreferences();
  nav.configure([6,0,0,30,8,223,1,0,1,50,1,100,18,5]);
  var page = new Pages(nav);
  var delegate = new WatchSettings(page);
  var menu = delegate.build();
  Test.assert(menu.getItem(0).getId() == :gps);
  var vibe = menu.getItem(1) as WatchUi.ToggleMenuItem;
  Test.assert(vibe.isEnabled());
  vibe.setEnabled(false);
  delegate.onSelect(vibe);
  Test.assert(!nav.alerts.enabled);
  var display = menu.getItem(2);
  delegate.onSelect(display);
  Test.assertEqual(2,nav.displayMode());
  var early = menu.getItem(3) as WatchUi.ToggleMenuItem;
  early.setEnabled(false);
  delegate.onSelect(early);
  Test.assert(!nav.flag(2) && (nav.alerts.flags & 2) == 0);
  nav.configure([6,1,0,60,8,223,1,0,1,50,1,90,18,5]);
  Test.assert(!nav.alerts.enabled && nav.displayMode() == 2);
  Test.assertEqual(60,nav.options[3]);
  Test.assertEqual(90,nav.alerts.strength);
  app.clearRoute(50);
  Test.assert(Storage.getValue("watchPrefs") != null);
  Test.assert(!nav.canUseGps());
  var empty = new WatchSettings(page).build();
  Test.assertEqual(1,empty.getItem(0).getId());
  Test.assert(empty.getItem(8).getId() == :defaults);
  nav.resetPreferences();
  Test.assert(nav.alerts.enabled && nav.flag(2) && nav.displayMode() == 1);
  Test.assert(Storage.getValue("watchPrefs") == null);
  return true;
}

(:test)
function watchGpsMenuTest(logger) {
  var app = baselineRoute(50);
  var page = new Pages(app.nav);
  var delegate = new WatchSettings(page);
  var gps = delegate.build().getItem(0) as WatchUi.ToggleMenuItem;
  gps.setEnabled(true);
  delegate.onSelect(gps);
  Test.assert(app.nav.gps);
  gps.setEnabled(false);
  delegate.onSelect(gps);
  Test.assert(!app.nav.gps);
  app.accept([11,51,1,1,1]);
  gps.setEnabled(true);
  delegate.onSelect(gps);
  Test.assert(!app.nav.gps && !gps.isEnabled());
  Test.assert(!app.nav.canUseGps());
  return true;
}

(:test)
function lateralFinish(logger) {
  var nav = baselineRoute(100).nav;
  nav.x = 0;
  nav.y = 70;
  nav.follow(0.0);
  nav.x = 40;
  nav.y = 99;
  nav.follow(0.0);
  var pattern = nav.alerts.cue(-1,0,0,nav.off,nav.left,false);
  Test.assert(pattern != 5);
  return true;
}

(:test)
function widerHairpin(logger) {
  var nav = baselineRoute(100).nav;
  nav.load([1,12,0,1,0,0,1112,0,0,4,0,0,0,0,200,200,8,200,208,8,0,408]);
  nav.x = 0;
  nav.y = 5;
  nav.follow(0.0);
  nav.x = 16;
  nav.y = 7;
  nav.follow(0.0);
  Test.assert(nav.left > 300 || nav.off);
  return true;
}

(:test)
function mapAbortPreservesTrip(logger) {
  var app = baselineRoute(100);
  var t = Time.now().value();
  app.accept([11,101,1,0,1]);
  app.accept([1,101,0,1,0,0,1112,0,0,2,0,0,0,0,200,200]);
  app.accept([2,101,0,0,90,30,200,50,3,1,t-10,0,"Hill",120,180,1]);
  app.accept([2,101,0,20,90,10,180,40,3,1,t-5,0,"Hill",128,400,2]);
  Test.assertEqual(20,app.nav.trip.distance.toNumber());
  Test.assertEqual(8,app.nav.trip.ascent);
  app.accept([12,101]);
  app.accept([7,101,0,22,90,8,178,38,3,1,t,0,"Hill",128,40,3]);
  Test.assert(app.nav.live && app.nav.trip.distance >= 20 && app.nav.trip.ascent >= 8);
  return true;
}

(:test)
function mixedTilePages(logger) {
  var app = baselineRoute(100);
  app.accept([11,101,1,0,1]);
  app.accept([1,101,0,1,0,0,1112,0,0,2,0,0,0,0,200,200]);
  app.accept([4,101,0,1,384,0,0,0,2,0,1,0,1,11,22,33,44]);
  app.accept([4,101,0,1,384,1,0,1,2,0,1,0,1,12,23,34,45]);
  var restart = new RouteStore();
  var saved = restart.read("route") as Array;
  Test.assertEqual(100,saved[1]);
  app.accept([4,101,0,1,384,0,0,1,3,0,1,0,1,12,23,34,45]);
  Test.assert(app.nav.store.manifest != null && app.receipt == null);
  app.accept([4,101,0,1,384,0,0,1,2,0,1,0,1,12,23,34,45]);
  Test.assert(app.nav.store.manifest == null && (app.receipt as Array)[2] == 1);
  return true;
}

(:test)
function expiredPreview(logger) {
  var app = baselineRoute(100);
  app.accept([7,101,0,10,90,8,178,38,3,1,Time.now().value(),0,"Hill",-10000,-1,1]);
  app.expire();
  app.nav.options[7] = 0;
  var page = new Pages(app.nav);
  var controls = new Controls(page);
  controls.onNextPage();
  Test.assertEqual(1,page.page);
  return true;
}

(:test)
function altitudeGap(logger) {
  var trip = new Trip(1,null);
  trip.sample(1,0,0,100,2);
  for (var i=2;i<61;i++) { trip.sample(i,0,i*2,null,2); }
  trip.sample(61,0,122,140,2);
  trip.sample(62,0,124,145,2);
  trip.sample(63,0,126,150,2);
  Test.assert(trip.ascent >= 10);
  return true;
}

(:test)
function duplicateTime(logger) {
  var app = baselineRoute(100);
  var t = Time.now().value();
  app.accept([2,100,0,40,90,5,60,30,3,2,t,0,"Turn",-10000,-1,2]);
  app.accept([2,100,0,20,90,25,80,40,3,1,t,0,"Prepare",-10000,-1,1]);
  Test.assertEqual(2,app.nav.stage);
  return true;
}

(:test)
function oldAbortAfterNewRoute(logger) {
  var app = baselineRoute(100);
  app.accept([2,100,0,40,90,5,60,30,3,2,Time.now().value(),0,"Turn",-10000,-1,1]);
  app.accept([12,99]);
  Test.assert(app.nav.live && app.nav.left == 60);
  return true;
}

(:test)
function arrivalConfirmationTest(logger) {
  var nav = baselineRoute(100).nav;
  nav.y = 95;
  nav.follow(0.0);
  Test.assert(!nav.finishConfirmed);
  nav.x = 20;
  nav.follow(0.0);
  Test.assert(!nav.nearFinish && nav.left > 10);
  nav.x = 0;
  nav.y = 100;
  nav.follow(null);
  Test.assert(!nav.finishConfirmed);
  nav.follow(null);
  Test.assert(nav.finishConfirmed);
  Test.assertEqual(5,nav.alerts.cue(-1,0,0,nav.off,nav.left,false));
  Test.assertEqual(0,nav.alerts.cue(-1,0,0,nav.off,nav.left,false));
  return true;
}

(:test)
function orderedCueTest(logger) {
  var app = baselineRoute(100);
  var t = Time.now().value();
  app.accept([11,100,1,0,0]);
  Test.assertEqual(1,(app.receipt as Array)[2]);
  app.accept([2,100,0,20,90,25,80,40,3,1,t,0,"Prepare",120,200,1]);
  app.accept([2,100,0,40,90,5,60,30,3,2,t,0,"Turn",121,210,3]);
  app.accept([2,100,0,30,90,15,70,35,3,1,t,0,"Late",120,205,2]);
  app.accept([2,100,0,30,90,15,70,35]);
  Test.assertEqual("Turn",app.nav.street);
  Test.assertEqual(2,app.nav.stage);
  app.accept([2,100,0,45,-90,20,55,26,4,1,t,0,"Next",122,210,4]);
  Test.assertEqual("Next",app.nav.street);
  return true;
}

(:test)
function requireManifestAndSequenceTest(logger) {
  var app = baselineRoute(100);
  var t = Time.now().value();
  app.accept([1,101,0,1,0,0,1112,0,0,2,0,0,0,0,200,200]);
  Test.assertEqual(100,app.nav.data[1]);
  Test.assert(app.receipt == null);
  app.accept([2,100,0,20,90,25,80,40,3,1,t,0,"Prepare",120,200]);
  Test.assert(!app.nav.live);
  app.accept([6,t,2,60,15,78,2,0,2,25,0,70]);
  Test.assertEqual(0,app.nav.options[2]);
  app.accept([2,100,0,20,90,25,80,40,3,1,t,0,"Prepare",120,200,1]);
  Test.assertEqual(1,app.nav.stage);
  app.accept([2,100,0,40,90,5,60,30,3,2,t,0,"Turn",121,210,2]);
  Test.assertEqual(2,app.nav.stage);
  return true;
}

(:test)
function reconnectTest(logger) {
  var app = baselineRoute(100);
  app.accept([11,101,1,0,2]);
  app.restoreRoute();
  var hello = app.hello(null);
  Test.assertEqual(100,hello[1]);
  Test.assertEqual(101,hello[2]);
  Test.assertEqual(0,hello[3]);
  app.clearRoute(101);
  hello = app.hello(Storage.getValue("cleared"));
  Test.assertEqual(10,hello[0]);
  Test.assertEqual(0,hello[1]);
  Test.assertEqual(0,hello[2]);
  Test.assertEqual(101,hello[3]);
  return true;
}

(:test)
function resumePreviewTest(logger) {
  var app = baselineRoute(100);
  var t = Time.now().value();
  app.accept([7,105,0,10,90,80,150,45,2,0,t-10,0,"Road",125,100,1]);
  app.accept([7,105,0,20,90,70,140,40,2,0,t-5,0,"Road",132,200,2]);
  app.expire();
  Test.assertEqual(100,app.nav.data[1]);
  Test.assert(!app.nav.gps && app.nav.canUseGps());
  app.accept([7,105,0,30,90,60,130,35,2,0,t,0,"Road",135,200,3]);
  Test.assertEqual(10,app.nav.trip.distance.toNumber());
  Test.assertEqual(7,app.nav.trip.ascent);
  return true;
}

(:test)
function altitudeSpikeTest(logger) {
  var trip = new Trip(1,null);
  trip.sample(1,0,0,100,1);
  trip.sample(2,1,0,200,1);
  trip.sample(3,2,0,105,1);
  Test.assertEqual(5,trip.ascent);
  Test.assertEqual(0,trip.descent);
  trip.sample(4,3,0,150,1);
  trip.sample(5,4,0,151,1);
  trip.sample(6,5,0,156,1);
  Test.assertEqual(10,trip.ascent);
  return true;
}

(:test)
function turnCacheReverseAndAppendTest(logger) {
  var nav = baselineRoute(100).nav;
  nav.storeTurns([8,100,0,2,30,90,0,1,"First"]);
  nav.nextTurn(40,1);
  nav.nextTurn(20,1);
  Test.assertEqual("First",nav.street);
  nav.storeTurns([8,100,1,2,60,-90,0,2,"Second"]);
  nav.nextTurn(40,1);
  Test.assertEqual("Second",nav.street);
  return true;
}

(:test)
function pathIndexTest(logger) {
  var page = new Pages(new Guidance());
  var route = [1,20,0,1,0,0,1112,0,0,18];
  for (var i = 0; i < 18; i++) { route.add(0); route.add(i*10); route.add(i*10); }
  page.indexPath(route,7+18*3);
  Test.assertEqual(8,page.bounds.size());
  Test.assertEqual(160,page.bounds[3]);
  Test.assertEqual(160,page.bounds[6]);
  Test.assertEqual(170,page.bounds[7]);
  return true;
}

(:test)
function mapViewportTest(logger) {
  var app = baselineRoute(100);
  var layer = new MapLayer(app.nav);
  var image = Toybox.Graphics.createBufferedBitmap({:width=>96,:height=>96}).get();
  var dc = image.getDc();
  layer.canvas = image;
  layer.radius = 48;
  layer.scale = 1.0;
  layer.mapScale = 1.0;
  layer.mapX = 0;
  layer.mapY = 0;
  Test.assert(layer.intersects(384,0,0));
  Test.assert(!layer.intersects(384,1,0));
  Test.assert(!layer.intersects(4096,0,0));
  var d = [4,100,0,1,384,0,0,0,1,0,1,0,1,0xff0000,0,655360,10,
           0xff0000,655360,10,655370,0x0200ff00,0,655370,0];
  layer.drawFeatures(dc,d,0,0,[],13,d.size());
  layer.releaseMap();
  Test.assert(layer.intersects(384,0,0));
  return true;
}

(:test)
function resumeAfterDelayedCancelTest(logger) {
  var app = baselineRoute(100);
  var t = Time.now().value();
  app.accept([11,102,1,0,1]);
  app.accept([7,102,0,0,90,90,180,60,2,0,t-10,0,"Hill",120,200,1]);
  app.accept([7,102,0,10,90,80,170,50,2,0,t-5,0,"Hill",130,200,2]);
  app.expire();
  app.accept([12,102]);
  app.accept([7,102,0,20,90,70,160,40,2,0,t,0,"Hill",135,200,3]);
  Test.assertEqual(10,app.nav.trip.distance.toNumber());
  Test.assertEqual(10,app.nav.trip.ascent);
  return true;
}

(:test)
function livePreviewPagingTest(logger) {
  var app = baselineRoute(100);
  var t = Time.now().value();
  app.accept([7,101,0,10,90,25,120,90,1,1,t-4,0,"Hill",-10000,-1,1]);
  Test.assert(app.nav.live && app.nav.preview == 101);
  var page = new Pages(app.nav);
  var input = new Controls(page);
  var canvas = Toybox.Graphics.createBufferedBitmap({:width=>390,:height=>390}).get();
  var dc = canvas.getDc();
  input.onNextPage();
  logger.debug("DOWN from guidance="+page.page);
  Test.assertEqual(1,page.page);
  app.accept([7,101,0,20,90,15,110,85,1,1,t-3,0,"Hill",-10000,-1,2]);
  page.onUpdate(dc);
  Test.assertEqual(1,page.page);
  input.onNextPage();
  app.accept([7,101,0,25,90,10,105,80,1,2,t-2,0,"Hill",-10000,-1,3]);
  page.onUpdate(dc);
  Test.assertEqual(2,page.page);
  input.onNextPage();
  Test.assertEqual(3,page.page);
  input.onNextPage();
  Test.assertEqual(0,page.page);
  input.onPreviousPage();
  Test.assertEqual(3,page.page);
  input.onPreviousPage();
  Test.assertEqual(2,page.page);
  input.swipe(WatchUi.SWIPE_DOWN);
  Test.assertEqual(1,page.page);
  input.swipe(WatchUi.SWIPE_DOWN);
  Test.assertEqual(0,page.page);
  input.tap(195,195);
  Test.assertEqual(1,page.page);
  input.onBack();
  input.onSelect();
  Test.assertEqual(1,page.page);
  return true;
}

(:test)
function previewRouteReplacementTest(logger) {
  var app = baselineRoute(100);
  var t = Time.now().value();
  var page = new Pages(app.nav);
  var input = new Controls(page);
  app.nav.options[7] = 0;
  input.onNextPage();
  input.onSelect();
  Test.assertEqual(1,page.browse);
  app.accept([7,101,0,10,90,25,120,90,1,1,t-4,0,"Hill",-10000,-1,1]);
  Test.assert(!app.nav.hasGeometry());
  input.onNextPage();
  Test.assertEqual(2,page.page);
  Test.assertEqual(0,page.browse);
  app.accept([11,101,1,0,1]);
  app.accept([1,101,0,1,0,0,1112,5,7,2,0,0,0,0,200,200]);
  Test.assert(app.nav.hasGeometry() && app.nav.live);
  Test.assertEqual(101,app.nav.data[1]);
  app.accept([12,101]);
  Test.assert(app.nav.hasGeometry() && !app.nav.hasMap);
  Test.assert(!app.nav.canUseGps());
  Test.assertEqual(101,app.nav.data[1]);
  input.onPreviousPage();
  Test.assertEqual(1,page.page);
  app.expire();
  Test.assertEqual(100,app.nav.data[1]);
  Test.assert(!app.nav.live);
  return true;
}

(:test)
function noGeometryPagesTest(logger) {
  var app = baselineRoute(100);
  app.clearRoute(100);
  var page = new Pages(app.nav);
  var input = new Controls(page);
  var canvas = Toybox.Graphics.createBufferedBitmap({:width=>390,:height=>390}).get();
  var dc = canvas.getDc();
  for (var i = 0; i < 4; i++) {
    page.onUpdate(dc);
    Test.assertEqual(i,page.page);
    input.onNextPage();
  }
  app.accept([7,101,0,10,90,25,120,90,1,1,Time.now().value(),0,"Hill",-10000,-1,1]);
  input.onSelect();
  page.onUpdate(dc);
  Test.assertEqual(1,page.page);
  input.swipe(WatchUi.SWIPE_LEFT);
  page.onUpdate(dc);
  Test.assertEqual(2,page.page);
  Test.assert(!app.nav.canUseGps());
  return true;
}
