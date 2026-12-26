import Toybox.Attention;
import Toybox.Communications;
import Toybox.Time;

class RouteReceipt extends Communications.ConnectionListener {
  function initialize() { Communications.ConnectionListener.initialize(); }
  function onComplete() as Void {}
  function onError() as Void {}
}

class Alerts {
  var turn = -1;
  var stage = 0;
  var off = false;
  var finished = false;
  var stamp = 0;
  var enabled = true;
  var flags = 15;
  var strength = 100;

  function fresh(timestamp) {
    var age = Time.now().value() - timestamp;
    if (age > 15 || age < -5 || timestamp < stamp) { return false; }
    stamp = timestamp;
    return true;
  }

  // At most one preparation and one immediate cue per maneuver.
  function cue(index, phase, angle, away, remaining, roundabout) {
    if (finished) { return 0; }
    if (away) {
      if (off) { return 0; }
      off = true;
      return 4;
    }
    off = false;
    if (remaining <= 10) {
      finished = true;
      return 5;
    }
    if (index != turn) {
      turn = index;
      stage = 0;
    }
    if (phase <= stage || (angle == 0 && !roundabout)) { return 0; }
    stage = phase;
    if (phase == 1) { return 1; }
    if (roundabout) { return 6; }
    return angle < 0 ? 2 : 3;
  }

  function play(pattern) {
    if (!enabled || (pattern == 1 && (flags & 2) == 0) || (pattern == 4 && (flags & 4) == 0) ||
        (pattern == 5 && (flags & 8) == 0)) { return; }
    test(pattern);
  }

  function test(pattern) {
    if (pattern == 0 || !(Attention has :vibrate)) { return; }
    var pulse = new Attention.VibeProfile(strength, 160);
    var pause = new Attention.VibeProfile(0, 110);
    switch (pattern) {
      case 6:
      case 1: Attention.vibrate([pulse]); break;
      case 2: Attention.vibrate([new Attention.VibeProfile(strength, 440)]); break;
      case 3: Attention.vibrate([pulse,pause,pulse]); break;
      case 4: Attention.vibrate([pulse,pause,pulse,pause,pulse]); break;
      case 5: Attention.vibrate([pulse,pause,new Attention.VibeProfile(strength, 560)]); break;
    }
  }
}
