import Toybox.Graphics;
import Toybox.WatchUi;

// Use the phone's original turn silhouettes at native resolution. Only the current
// bitmap stays resident. A course bearing is continuous and must not be quantized.
function maneuverIcon(angle, exitNumber, finish, large) {
  if (finish) { return large ? Rez.Drawables.FinishPoint3 : Rez.Drawables.FinishPoint2; }
  if (exitNumber > 0) { return large ? Rez.Drawables.Round3 : Rez.Drawables.Round2; }
  switch (angle) {
    case -45: return large ? Rez.Drawables.SlightLeft3 : Rez.Drawables.SlightLeft2;
    case 45: return large ? Rez.Drawables.SlightRight3 : Rez.Drawables.SlightRight2;
    case -90: return large ? Rez.Drawables.SimpleLeft3 : Rez.Drawables.SimpleLeft2;
    case 90: return large ? Rez.Drawables.SimpleRight3 : Rez.Drawables.SimpleRight2;
    case -135: return large ? Rez.Drawables.SharpLeft3 : Rez.Drawables.SharpLeft2;
    case 135: return large ? Rez.Drawables.SharpRight3 : Rez.Drawables.SharpRight2;
    case -180: return large ? Rez.Drawables.UturnLeft3 : Rez.Drawables.UturnLeft2;
    case 180: return large ? Rez.Drawables.UturnRight3 : Rez.Drawables.UturnRight2;
  }
  return large ? Rez.Drawables.Straight3 : Rez.Drawables.Straight2;
}

class ManeuverIcon {
  var selected;
  var bitmap;

  function draw(dc, x, y, id) {
    if (selected != id) {
      bitmap = WatchUi.loadResource(id);
      selected = id;
    }
    var left = x-bitmap.getWidth()/2;
    var top = y-bitmap.getHeight()/2;
    dc.drawBitmap(left,top,bitmap);
  }

  function release() {
    bitmap = null;
    selected = null;
  }
}
