package app.organicmaps.garmin;

import static org.junit.Assert.assertArrayEquals;
import static org.junit.Assert.assertEquals;
import static org.mockito.ArgumentMatchers.anyBoolean;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

import android.content.SharedPreferences;
import org.junit.Test;

public class GarminOptionsTest
{
  private static SharedPreferences defaults()
  {
    SharedPreferences prefs = mock(SharedPreferences.class);
    when(prefs.getBoolean(anyString(), anyBoolean())).thenAnswer(call -> call.getArgument(1));
    when(prefs.getInt(anyString(), anyInt())).thenAnswer(call -> call.getArgument(1));
    return prefs;
  }

  @Test
  public void defaultSettingsMatchWatchProtocol()
  {
    assertArrayEquals(new Object[] {6, 123, 1, 30, 8, 223, 1, 1, 1, 50, 1, 100, 18, 5},
                      GarminOptions.packet(defaults(), 123));
  }

  @Test
  public void independentFlagsPreserveOtherOptions()
  {
    SharedPreferences prefs = defaults();
    when(prefs.getBoolean("buzz", true)).thenReturn(false);
    when(prefs.getBoolean("fallback", false)).thenReturn(true);
    when(prefs.getBoolean("heading", false)).thenReturn(true);
    when(prefs.getInt("source", 1)).thenReturn(2);
    int[] packet = GarminOptions.settings(prefs, 123);
    assertEquals(510, packet[5]);
    assertEquals(2, packet[7]);
  }

  @Test
  public void warningsTakePriorityOverSavingPower()
  {
    assertEquals(14000, GarminOptions.interval(0, 0));
    assertEquals(8000, GarminOptions.interval(0, 1));
    assertEquals(3000, GarminOptions.interval(0, 2));
    for (int power = 0; power <= 2; power++)
    {
      assertEquals(3000, GarminOptions.interval(1, power));
      assertEquals(1000, GarminOptions.interval(2, power));
    }
  }
}
