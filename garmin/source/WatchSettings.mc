import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

// Use the same switches as the route overview. The native menu handles focus,
// scrolling, START/BACK and touch on both two-button and five-button watches.
class WatchSettings extends WatchUi.Menu2InputDelegate {
  var view as Pages;
  var session;

  function initialize(pages) {
    Menu2InputDelegate.initialize();
    view = pages;
    session = (Application.getApp() as OrganicMaps).routeId();
  }

  function displayName() as String {
    var names = [Rez.Strings.Minimal, Rez.Strings.Smart, Rez.Strings.Large];
    return WatchUi.loadResource(names[view.nav.displayMode()]) as String;
  }

  function build() as WatchUi.Menu2 {
    var menu = new WatchUi.Menu2({:title=>Rez.Strings.Settings});
    var nav = view.nav;
    var state = {:enabled=>Rez.Strings.Enabled, :disabled=>Rez.Strings.Disabled};
    if (nav.canUseGps()) {
      menu.addItem(new WatchUi.ToggleMenuItem(Rez.Strings.WatchGps,state,:gps,nav.gps,null));
    }
    menu.addItem(new WatchUi.ToggleMenuItem(Rez.Strings.Vibration,state,1,nav.alerts.enabled,null));
    menu.addItem(new WatchUi.MenuItem(Rez.Strings.Guidance,displayName(),:display,null));
    menu.addItem(new WatchUi.ToggleMenuItem(Rez.Strings.Advance,state,2,nav.flag(2),null));
    menu.addItem(new WatchUi.ToggleMenuItem(Rez.Strings.Deviation,state,4,nav.flag(4),null));
    menu.addItem(new WatchUi.ToggleMenuItem(Rez.Strings.Arrival,state,8,nav.flag(8),null));
    menu.addItem(new WatchUi.ToggleMenuItem(Rez.Strings.Streets,state,64,nav.flag(64),null));
    menu.addItem(new WatchUi.ToggleMenuItem(Rez.Strings.AutoZoom,state,128,nav.flag(128),null));
    menu.addItem(new WatchUi.ToggleMenuItem(Rez.Strings.AverageSpeed,state,:average,view.average,null));
    menu.addItem(new WatchUi.MenuItem(Rez.Strings.Defaults,null,:defaults,null));
    if (session != null) {
      menu.addItem(new WatchUi.MenuItem(Rez.Strings.Clear,null,:clear,null));
    }
    return menu;
  }

  function open(replace) {
    var menu = build();
    if (replace) { WatchUi.switchToView(menu,self,WatchUi.SLIDE_IMMEDIATE); }
    else { WatchUi.pushView(menu,self,WatchUi.SLIDE_UP); }
    return true;
  }

  function onSelect(item as WatchUi.MenuItem) as Void {
    var id = item.getId();
    var nav = view.nav;
    if (id == :display) {
      nav.setDisplay((nav.displayMode()+1)%3);
      item.setSubLabel(displayName());
    } else if (id == :defaults) {
      nav.resetPreferences();
      if (session == (Application.getApp() as OrganicMaps).routeId() && nav.canUseGps()) {
        nav.setGps(nav.options[2] >= 2);
      }
      view.average = false;
      WatchUi.popView(WatchUi.SLIDE_DOWN);
    } else if (id == :clear) {
      var text = WatchUi.loadResource(Rez.Strings.ConfirmClear) as String;
      WatchUi.switchToView(new WatchUi.Confirmation(text),new ClearRouteDelegate(view,session),WatchUi.SLIDE_IMMEDIATE);
    } else if (item instanceof WatchUi.ToggleMenuItem) {
      var enabled = item.isEnabled();
      if (id == :gps) {
        if (session == (Application.getApp() as OrganicMaps).routeId() && nav.canUseGps()) {
          nav.setGps(enabled);
        }
        item.setEnabled(nav.gps);
      } else if (id == :average) {
        view.average = enabled;
      } else if (id instanceof Number) {
        nav.setFlag(id,enabled);
      }
    }
    WatchUi.requestUpdate();
  }
}
