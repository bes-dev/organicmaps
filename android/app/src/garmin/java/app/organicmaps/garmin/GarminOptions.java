package app.organicmaps.garmin;

import android.content.SharedPreferences;

final class GarminOptions
{
  private static final String[] FLAGS = {"buzz",     "prepare", "off",      "finish", "adaptive",
                                         "fallback", "names",   "zoomAuto", "heading"};

  static int[] settings(SharedPreferences prefs, int timestamp)
  {
    int flags = 0;
    for (int i = 0; i < FLAGS.length; i++)
      if (prefs.getBoolean(FLAGS[i], i != 5 && i != 8))
        flags |= 1 << i;
    return new int[] {6,
                      timestamp,
                      prefs.getInt("mode", 1),
                      prefs.getInt("early", 30),
                      prefs.getInt("near", 8),
                      flags,
                      prefs.getInt("display", 1),
                      prefs.getInt("source", 1),
                      prefs.getInt("zoom", 1),
                      prefs.getInt("radius", 50),
                      prefs.getInt("power", 1),
                      prefs.getInt("strength", 100),
                      prefs.getInt("lead", 18),
                      prefs.getInt("final", 5)};
  }

  static Object[] packet(SharedPreferences prefs, int timestamp)
  {
    int[] values = settings(prefs, timestamp);
    Object[] packet = new Object[values.length];
    for (int i = 0; i < values.length; i++)
      packet[i] = values[i];
    return packet;
  }

  static int interval(int stage, int power)
  {
    if (stage == 2)
      return 1000;
    if (stage == 1)
      return 3000;
    return power == 0 ? 14000 : power == 1 ? 8000 : 3000;
  }
}
