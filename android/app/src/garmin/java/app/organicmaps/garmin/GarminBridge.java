package app.organicmaps.garmin;

import android.content.Context;
import android.content.SharedPreferences;
import android.location.Location;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import androidx.annotation.NonNull;
import androidx.preference.Preference;
import androidx.preference.PreferenceCategory;
import app.organicmaps.MwmApplication;
import app.organicmaps.R;
import app.organicmaps.sdk.Framework;
import app.organicmaps.sdk.garmin.GarminNative;
import app.organicmaps.sdk.location.LocationListener;
import app.organicmaps.sdk.routing.RoutingController;
import app.organicmaps.settings.GarminSettingsFragment;
import com.garmin.android.connectiq.ConnectIQ;
import com.garmin.android.connectiq.IQApp;
import com.garmin.android.connectiq.IQDevice;
import com.garmin.android.connectiq.exception.InvalidStateException;
import com.garmin.android.connectiq.exception.ServiceUnavailableException;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.ThreadLocalRandom;

// All state is owned by the main looper. A worker prepares only the next requested map tile.
public final class GarminBridge
    implements ConnectIQ.ConnectIQListener, LocationListener, RoutingController.NavigationStateListener
{
  private static final IQApp WATCH = new IQApp("d952f977764946fc8de469ad23ce4ed9");
  private static GarminBridge sInstance;
  private final MwmApplication mApp;
  private final Handler mMain = new Handler(Looper.getMainLooper());
  private final ExecutorService mWorker = Executors.newSingleThreadExecutor();
  private final SharedPreferences mPrefs;
  private final GarminTransfer mTransfer = new GarminTransfer();
  private ConnectIQ mSdk;
  private IQDevice mDevice;
  private Runnable mObserver;
  private boolean mReady, mInitializing, mConnected, mSending;
  private boolean mStored;
  private int mRetry, mLastIndex, mLastStage, mTest;
  private long mUpdated;
  private Object[] mConfig, mDiagnostic;
  private String mStatus;

  public static void init(MwmApplication app)
  {
    sInstance = new GarminBridge(app);
    RoutingController.get().addNavigationStateListener(sInstance);
    if (sInstance.selected() != 0)
      sInstance.connect();
  }

  private GarminBridge(MwmApplication app)
  {
    mApp = app;
    mPrefs = app.getSharedPreferences("garmin", Context.MODE_PRIVATE);
    mStatus = app.getString(R.string.garmin_connect_hint);
  }

  public static GarminBridge get()
  {
    return sInstance;
  }

  public static void addSettings(PreferenceCategory category)
  {
    Preference pref = new Preference(category.getContext());
    pref.setTitle(R.string.garmin_title);
    pref.setKey("garmin_watch");
    pref.setOrder(6);
    pref.setFragment(GarminSettingsFragment.class.getName());
    pref.setPersistent(false);
    category.addPreference(pref);
  }

  public SharedPreferences preferences()
  {
    return mPrefs;
  }
  public long selected()
  {
    return mPrefs.getLong("device", 0);
  }
  public boolean connected()
  {
    return mConnected;
  }
  public String status()
  {
    return mStatus;
  }
  public void observe(Runnable listener)
  {
    mObserver = listener;
  }

  private void report(int id, Object... args)
  {
    mStatus = mApp.getString(id, args);
    if (mObserver != null)
      mObserver.run();
  }

  public void connect()
  {
    if (mReady || mInitializing)
      return;
    mInitializing = true;
    report(R.string.garmin_waiting);
    mSdk = ConnectIQ.getInstance(mApp, ConnectIQ.IQConnectType.WIRELESS);
    mSdk.initialize(mApp, false, this);
  }

  @Override
  public void onSdkReady()
  {
    mMain.post(() -> {
      mInitializing = false;
      mReady = true;
      for (IQDevice device : devices())
      {
        if (device.getDeviceIdentifier() == selected())
        {
          bind(device);
          return;
        }
      }
      report(selected() == 0 ? R.string.garmin_connect_hint : R.string.garmin_offline);
    });
  }

  private void unavailable()
  {
    mInitializing = mReady = mConnected = false;
    mSending = false;
    report(R.string.garmin_service);
  }

  @Override
  public void onInitializeError(ConnectIQ.IQSdkErrorStatus error)
  {
    mMain.post(this::unavailable);
  }
  @Override
  public void onSdkShutDown()
  {
    mMain.post(this::unavailable);
  }

  public List<IQDevice> devices()
  {
    if (!mReady)
    {
      connect();
      return Collections.emptyList();
    }
    try
    {
      List<IQDevice> devices = mSdk.getKnownDevices();
      return devices != null ? devices : Collections.emptyList();
    }
    catch (InvalidStateException | ServiceUnavailableException e)
    {
      unavailable();
      return Collections.emptyList();
    }
  }

  public void select(IQDevice device)
  {
    if (mDevice != null && mReady)
    {
      try
      {
        mSdk.unregisterForEvents(mDevice);
      }
      catch (InvalidStateException e)
      {
        unavailable();
      }
    }
    if (RoutingController.get().isNavigating())
      mApp.getLocationHelper().removeListener(this);
    mTransfer.begin(0);
    mConnected = false;
    mConfig = mDiagnostic = null;
    mDevice = null;
    if (device == null)
    {
      mPrefs.edit().remove("device").remove("name").apply();
      report(R.string.garmin_connect_hint);
      return;
    }
    mPrefs.edit().putLong("device", device.getDeviceIdentifier()).putString("name", device.getFriendlyName()).apply();
    bind(device);
    if (Framework.nativeIsRouteBuilt())
      onRouteBuilt();
    if (RoutingController.get().isNavigating())
      mApp.getLocationHelper().addListener(this);
  }

  private void bind(IQDevice device)
  {
    mDevice = device;
    try
    {
      mSdk.registerForEvents(
          device,
          (d, state) -> mMain.post(() -> connection(d, state)), WATCH, (d, app, messages, state) -> mMain.post(() -> {
            if (state == ConnectIQ.IQMessageStatus.SUCCESS && d.getDeviceIdentifier() == selected()
                && WATCH.getApplicationId().equalsIgnoreCase(app.getApplicationId()))
              received(messages);
          }));
      connection(device, mSdk.getDeviceStatus(device));
    }
    catch (InvalidStateException | ServiceUnavailableException e)
    {
      unavailable();
    }
  }

  private void connection(IQDevice device, IQDevice.IQDeviceStatus state)
  {
    if (device.getDeviceIdentifier() != selected())
      return;
    mConnected = state == IQDevice.IQDeviceStatus.CONNECTED;
    report(mConnected ? R.string.garmin_ready : R.string.garmin_offline);
    if (mConnected)
      sync();
  }

  private void received(List<?> message)
  {
    if (message == null || message.isEmpty())
      return;
    if (message.get(0) instanceof List<?>)
    {
      for (Object item : message)
        if (item instanceof List<?> row)
          received(row);
      return;
    }
    if (message.size() < 2 || !(message.get(0) instanceof Number type) || !(message.get(1) instanceof Number value))
      return;
    if (type.intValue() == 5 && value.intValue() == mTransfer.session() && mTransfer.session() != 0
        && message.size() == 3 && message.get(2) instanceof Number saved)
    {
      if (saved.intValue() != 0 && saved.intValue() != 1)
        return;
      mStored = saved.intValue() == 1;
      if (!mStored)
        mTransfer.cancelOffline(false);
      report(mStored ? R.string.garmin_stored : R.string.garmin_incomplete);
      pump();
    }
    boolean hello = type.intValue() == 10 && message.size() == 4;
    int cleared = hello && message.get(3) instanceof Number id ? id.intValue() : 0;
    if (type.intValue() == 13 && message.size() == 2)
      cleared = value.intValue();
    if (cleared != 0 && mTransfer.clearFromWatch(cleared))
    {
      mStored = false;
      mRetry = 0;
      mUpdated = 0;
      report(R.string.garmin_cleared);
    }
    if (type.intValue() == 9 && value.intValue() == mTest)
      report(R.string.garmin_verified);
    if (hello && message.get(2) instanceof Number interrupted)
    {
      if (mTransfer.needsRoute(value.intValue(), interrupted.intValue()) && Framework.nativeIsRouteBuilt())
        sendRoute();
      else
        sync();
    }
  }

  private static int now()
  {
    return (int) (System.currentTimeMillis() / 1000);
  }

  public void sync()
  {
    mConfig = GarminOptions.packet(mPrefs, now());
    mUpdated = 0;
    pump();
  }

  public void test(int pattern)
  {
    mTest = now();
    mDiagnostic = new Object[] {9, mTest, pattern};
    report(R.string.garmin_checking);
    pump();
    int token = mTest;
    mMain.postDelayed(() -> {
      if (mTest == token && mStatus.equals(mApp.getString(R.string.garmin_checking)))
        report(R.string.garmin_retry);
    }, 8000);
  }

  @Override
  public void onRouteBuilt()
  {
    if (selected() == 0)
      return;
    if (mPrefs.getBoolean("auto", true) || RoutingController.get().isNavigating())
      sendRoute();
    else
      onRouteCleared();
  }

  @Override
  public void onRouteCleared()
  {
    mTransfer.stop();
    mRetry = 0;
    mUpdated = 0;
    pump();
  }

  public void sendRoute()
  {
    if (selected() == 0 || !Framework.nativeIsRouteBuilt())
      return;
    connect();
    boolean detailed = mPrefs.getInt("source", 1) == 2;
    int session = ThreadLocalRandom.current().nextInt(1, Integer.MAX_VALUE);
    if (!GarminNative.plan(session, detailed, packets -> mMain.post(() -> {
          if (session != mTransfer.session())
            return;
          mTransfer.prepared(session, packets);
          if (packets.length == 0)
            report(R.string.garmin_too_complex);
          pump();
        })))
      return;
    mTransfer.begin(session);
    mStored = false;
    mRetry = 0;
    report(detailed ? R.string.garmin_sending : R.string.garmin_sending_route);
    if (mConnected && mPrefs.getBoolean("launch", false))
    {
      try
      {
        mSdk.openApplication(mDevice, WATCH, (device, app, state) -> mMain.post(this::pump));
      }
      catch (InvalidStateException | ServiceUnavailableException e)
      {
        unavailable();
      }
    }
    sync();
  }

  @Override
  public void onNavigationStateChanged(boolean active)
  {
    if (active)
    {
      if (selected() != 0 && mTransfer.session() == 0)
        sendRoute();
      if (selected() != 0)
        mApp.getLocationHelper().addListener(this);
    }
    else
    {
      mApp.getLocationHelper().removeListener(this);
      onRouteCleared();
    }
  }

  @Override
  public void onLocationUpdated(@NonNull Location location)
  {
    if (mTransfer.session() == 0 || !mConnected || mPrefs.getInt("mode", 1) >= 2
        || !RoutingController.get().isNavigating())
      return;
    long elapsed = SystemClock.elapsedRealtime() - mUpdated;
    if (elapsed < 800)
      return;
    int timestamp = now();
    int[] settings = GarminOptions.settings(mPrefs, timestamp);
    boolean altitude = location.hasAltitude()
                    && (android.os.Build.VERSION.SDK_INT < 26 || !location.hasVerticalAccuracy()
                        || location.getVerticalAccuracyMeters() <= 15);
    Object[] data = GarminNative.guidance(
        mTransfer.session(), settings, location.hasSpeed() ? location.getSpeed() : -1, timestamp,
        !mTransfer.routeSent(), altitude ? (int) Math.round(location.getAltitude()) : -10000, mTransfer.nextSequence());
    if (data == null)
      return;
    int index = (int) data[8];
    int stage = (int) data[9];
    if (index == mLastIndex && stage == mLastStage && elapsed < GarminOptions.interval(stage, settings[10]))
      return;
    mLastIndex = index;
    mLastStage = stage;
    mUpdated = SystemClock.elapsedRealtime();
    mTransfer.update(data);
    pump();
  }

  private void prepareTile(Object[] item)
  {
    int[] args = new int[item.length];
    for (int i = 0; i < args.length; i++)
      args[i] = (int) item[i];
    report(R.string.garmin_sending_tiles, args[11] + 1, args[12]);
    mWorker.execute(() -> {
      Object[][] packets = GarminNative.tile(args);
      mMain.post(() -> {
        mTransfer.prepared(args[1], packets);
        pump();
      });
    });
  }

  private void pump()
  {
    if (!mReady || !mConnected || mSending || mDevice == null)
      return;
    Object[] request = mTransfer.takeTileRequest();
    if (request != null)
      prepareTile(request);
    final Object[] packet = mDiagnostic != null ? mDiagnostic : mConfig != null ? mConfig : mTransfer.next(now());
    if (packet == null)
      return;
    final int session = mTransfer.session();
    if (packet == mDiagnostic)
      mDiagnostic = null;
    if (packet == mConfig)
      mConfig = null;
    int type = (int) packet[0];
    mSending = true;
    try
    {
      mSdk.sendMessage(mDevice, WATCH, new ArrayList<>(Arrays.asList(packet)),
                       (device, app, state)
                           -> mMain.post(() -> sent(session, packet, state)),
                       type == GarminTransfer.GUIDANCE || type == GarminTransfer.PREVIEW || type == 9);
    }
    catch (InvalidStateException | ServiceUnavailableException e)
    {
      unavailable();
    }
  }

  private void sent(int session, Object[] packet, ConnectIQ.IQMessageStatus status)
  {
    mSending = false;
    if (session != mTransfer.session())
    {
      pump();
      return;
    }
    if (status != ConnectIQ.IQMessageStatus.SUCCESS)
    {
      if (mTransfer.isCurrent(packet) && (int) packet[0] != GarminTransfer.CANCEL_OFFLINE && mRetry < 3)
      {
        mTransfer.pause(packet, true);
        mMain.postDelayed(() -> {
          mTransfer.pause(packet, false);
          pump();
        }, 1000L << mRetry++);
        pump();
        return;
      }
      report(R.string.garmin_retry);
      if (mTransfer.isCurrent(packet))
      {
        mTransfer.cancelOffline((int) packet[0] != GarminTransfer.CANCEL_OFFLINE);
        mUpdated = 0;
      }
      pump();
      return;
    }
    if (mTransfer.isCurrent(packet))
      mRetry = 0;
    if (mTransfer.delivered(packet))
      report(mStored ? R.string.garmin_stored : R.string.garmin_sent);
    pump();
  }
}
