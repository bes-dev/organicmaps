package app.organicmaps.settings;

import android.content.SharedPreferences;
import android.os.Bundle;
import android.text.InputType;
import android.widget.EditText;
import android.widget.Toast;
import androidx.annotation.Keep;
import androidx.appcompat.app.AlertDialog;
import androidx.preference.Preference;
import androidx.preference.PreferenceCategory;
import androidx.preference.SwitchPreferenceCompat;
import app.organicmaps.R;
import app.organicmaps.garmin.GarminBridge;
import app.organicmaps.sdk.Framework;
import com.garmin.android.connectiq.IQDevice;
import java.util.List;

@Keep
public final class GarminSettingsFragment extends BaseXmlSettingsFragment
{
  private final GarminBridge mBridge = GarminBridge.get();
  private final SharedPreferences mPrefs = mBridge.preferences();
  private PreferenceCategory mGroup;
  private Preference mWatch;
  private boolean mConnected;

  @Override
  protected int getXmlResources()
  {
    return R.xml.garmin_preferences;
  }

  @Override
  public void onCreatePreferences(Bundle state, String root)
  {
    super.onCreatePreferences(state, root);
    populate();
  }

  @Override
  public void onStart()
  {
    super.onStart();
    mBridge.observe(this::refresh);
    mBridge.connect();
    refresh();
  }

  @Override
  public void onStop()
  {
    mBridge.observe(null);
    super.onStop();
  }

  private void refresh()
  {
    if (mConnected != mBridge.connected())
      populate();
    else
      mWatch.setSummary(mBridge.status());
  }

  private void group(int title)
  {
    mGroup = new PreferenceCategory(requireContext());
    mGroup.setTitle(title);
    getPreferenceScreen().addPreference(mGroup);
  }

  private Preference row(int title, Runnable action)
  {
    Preference pref = new Preference(requireContext());
    pref.setTitle(title);
    pref.setPersistent(false);
    pref.setIconSpaceReserved(false);
    pref.setSingleLineTitle(false);
    if (action == null)
      pref.setSelectable(false);
    else
      pref.setOnPreferenceClickListener(p -> {
        action.run();
        return true;
      });
    mGroup.addPreference(pref);
    return pref;
  }

  private void toggle(int title, String key, boolean initial)
  {
    SwitchPreferenceCompat pref = new SwitchPreferenceCompat(requireContext());
    pref.setTitle(title);
    pref.setPersistent(false);
    pref.setIconSpaceReserved(false);
    pref.setSingleLineTitle(false);
    pref.setChecked(mPrefs.getBoolean(key, initial));
    pref.setOnPreferenceChangeListener((p, value) -> {
      mPrefs.edit().putBoolean(key, (boolean) value).apply();
      mBridge.sync();
      if ("adaptive".equals(key))
        requireView().post(() -> {
          if (isAdded())
            populate();
        });
      return true;
    });
    mGroup.addPreference(pref);
  }

  private void change(String key, int value)
  {
    int oldSource = mPrefs.getInt("source", 1);
    SharedPreferences.Editor editor = mPrefs.edit().putInt(key, value);
    if (key.equals("mode"))
    {
      editor.putInt("source", new int[] {0, 1, 1, 2}[value]);
      editor.putInt("power", new int[] {0, 1, 1, 0}[value]);
    }
    if (key.equals("profile"))
    {
      editor.putInt("early", new int[] {30, 60, 150, 300}[value]);
      editor.putInt("near", new int[] {8, 15, 35, 70}[value]);
    }
    editor.apply();
    mBridge.sync();
    if ((oldSource == 2) != (mPrefs.getInt("source", 1) == 2))
      mBridge.sendRoute();
    populate();
  }

  private void choice(int title, String key, int initial, int... options)
  {
    int current = mPrefs.getInt(key, initial);
    String[] labels = new String[options.length];
    for (int i = 0; i < labels.length; i++)
      labels[i] = getString(options[i]);
    row(title,
        ()
            -> new AlertDialog.Builder(requireContext())
                   .setTitle(title)
                   .setSingleChoiceItems(labels, current,
                                         (dialog, which) -> {
                                           dialog.dismiss();
                                           change(key, which);
                                         })
                   .setNegativeButton(R.string.garmin_action_cancel, null)
                   .show())
        .setSummary(labels[current]);
  }

  private void number(int title, String key, int initial, int min, int max, String unit)
  {
    int current = mPrefs.getInt(key, initial);
    row(title, () -> {
      EditText field = new EditText(requireContext());
      field.setInputType(InputType.TYPE_CLASS_NUMBER);
      field.setText(String.format(java.util.Locale.getDefault(), "%d", current));
      field.selectAll();
      String range = getString(R.string.garmin_range, min, max);
      AlertDialog dialog = new AlertDialog.Builder(requireContext())
                               .setTitle(title)
                               .setMessage(range)
                               .setView(field)
                               .setPositiveButton(R.string.garmin_action_ok, null)
                               .setNegativeButton(R.string.garmin_action_cancel, null)
                               .show();
      dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(v -> {
        try
        {
          int value = Integer.parseInt(field.getText().toString());
          if (value >= min && value <= max)
          {
            change(key, value);
            dialog.dismiss();
            return;
          }
        }
        catch (NumberFormatException ignored)
        {}
        field.setError(range);
      });
    }).setSummary(current + " " + unit);
  }

  private void choose()
  {
    List<IQDevice> devices = mBridge.devices();
    if (devices.isEmpty())
    {
      Toast.makeText(requireContext(), R.string.garmin_no_devices, Toast.LENGTH_LONG).show();
      return;
    }
    String[] names = new String[devices.size()];
    for (int i = 0; i < devices.size(); i++)
      names[i] = devices.get(i).getFriendlyName();
    new AlertDialog.Builder(requireContext())
        .setTitle(R.string.garmin_select)
        .setItems(names,
                  (dialog, index)
                      -> new AlertDialog.Builder(requireContext())
                             .setTitle(names[index])
                             .setMessage(R.string.garmin_help)
                             .setNegativeButton(R.string.garmin_action_cancel, null)
                             .setPositiveButton(R.string.garmin_pair,
                                                (d, w) -> {
                                                  mBridge.select(devices.get(index));
                                                  populate();
                                                })
                             .show())
        .setNegativeButton(R.string.garmin_action_cancel, null)
        .show();
  }

  private void populate()
  {
    getPreferenceScreen().removeAll();
    mConnected = mBridge.connected();
    group(R.string.garmin_device);
    mWatch = row(R.string.garmin_choose, this::choose);
    mWatch.setTitle(mPrefs.getString("name", getString(R.string.garmin_choose)));
    mWatch.setSummary(mBridge.status());
    row(R.string.garmin_check, () -> mBridge.test(0)).setEnabled(mConnected);
    row(R.string.garmin_resend, mBridge::sendRoute)
        .setEnabled(mBridge.selected() != 0 && Framework.nativeIsRouteBuilt());

    group(R.string.garmin_guidance);
    choice(R.string.garmin_mode, "mode", 1, R.string.garmin_companion, R.string.garmin_hybrid, R.string.garmin_solo,
           R.string.garmin_expedition);
    row(new int[] {R.string.garmin_android_mode0, R.string.garmin_android_mode1, R.string.garmin_mode2,
                   R.string.garmin_mode3}[mPrefs.getInt("mode", 1)],
        null);
    choice(R.string.garmin_profile, "profile", 0, R.string.garmin_walk, R.string.garmin_run, R.string.garmin_bike,
           R.string.garmin_car);
    toggle(R.string.garmin_auto, "auto", true);
    toggle(R.string.garmin_launch, "launch", false);

    group(R.string.garmin_alerts);
    String metres = getString(R.string.garmin_metres);
    String seconds = getString(R.string.garmin_seconds);
    toggle(R.string.garmin_buzz, "buzz", true);
    number(R.string.garmin_strength, "strength", 100, 10, 100, "%");
    toggle(R.string.garmin_prepare, "prepare", true);
    number(R.string.garmin_early, "early", 30, mPrefs.getInt("near", 8) + 1, 1500, metres);
    number(R.string.garmin_near, "near", 8, 1, mPrefs.getInt("early", 30) - 1, metres);
    toggle(R.string.garmin_adaptive, "adaptive", true);
    if (mPrefs.getBoolean("adaptive", true))
    {
      number(R.string.garmin_lead, "lead", 18, mPrefs.getInt("final", 5) + 1, 120, seconds);
      number(R.string.garmin_final, "final", 5, 1, mPrefs.getInt("lead", 18) - 1, seconds);
    }
    toggle(R.string.garmin_off, "off", true);
    number(R.string.garmin_radius, "radius", 50, 10, 250, metres);
    toggle(R.string.garmin_finish, "finish", true);
    group(R.string.garmin_appearance);
    choice(R.string.garmin_display, "display", 1, R.string.garmin_minimal, R.string.garmin_smart,
           R.string.garmin_large);
    toggle(R.string.garmin_names, "names", true);
    choice(R.string.garmin_source, "source", 1, R.string.garmin_trace, R.string.garmin_native, R.string.garmin_detail);
    row(R.string.garmin_android_source_hint, null);
    choice(R.string.garmin_zoom, "zoom", 1, R.string.garmin_wide, R.string.garmin_normal, R.string.garmin_close);
    toggle(R.string.garmin_auto_zoom, "zoomAuto", true);
    if (mPrefs.getInt("source", 1) == 0)
      toggle(R.string.garmin_heading, "heading", false);

    group(R.string.garmin_energy);
    choice(R.string.garmin_power, "power", 1, R.string.garmin_eco, R.string.garmin_balanced, R.string.garmin_frequent);
    toggle(R.string.garmin_fallback, "fallback", false);
    group(R.string.garmin_test);
    int[] patterns = {R.string.garmin_test1, R.string.garmin_test2, R.string.garmin_test3, R.string.garmin_test4,
                      R.string.garmin_test5};
    for (int i = 0; i < patterns.length; i++)
    {
      int pattern = i + 1;
      row(patterns[i], () -> mBridge.test(pattern)).setEnabled(mConnected);
    }
    if (mBridge.selected() != 0)
      row(R.string.garmin_disconnect,
          ()
              -> new AlertDialog.Builder(requireContext())
                     .setTitle(R.string.garmin_disconnect)
                     .setNegativeButton(R.string.garmin_action_cancel, null)
                     .setPositiveButton(R.string.garmin_action_ok,
                                        (d, w) -> {
                                          mBridge.select(null);
                                          populate();
                                        })
                     .show());
  }
}
