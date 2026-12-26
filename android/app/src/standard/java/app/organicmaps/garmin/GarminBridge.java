package app.organicmaps.garmin;

import androidx.preference.PreferenceCategory;
import app.organicmaps.MwmApplication;

// Standard builds have no Connect IQ dependency.
public final class GarminBridge
{
  public static void init(MwmApplication application) {}
  public static void addSettings(PreferenceCategory category) {}
}
