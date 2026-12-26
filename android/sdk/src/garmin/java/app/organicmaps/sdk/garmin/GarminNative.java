package app.organicmaps.sdk.garmin;

import androidx.annotation.Keep;

@Keep
public final class GarminNative
{
  @Keep
  public interface PlanListener {
    void onReady(Object[][] packets);
  }

  // Capture on the main thread. The encoded result is delivered on a worker thread.
  public static native boolean plan(int session, boolean map, PlanListener listener);
  public static native Object[][] tile(int[] descriptor);
  public static native Object[] guidance(int session, int[] settings, double speed, int timestamp, boolean preview,
                                         int altitude, int sequence);
}
