package app.organicmaps.garmin;

import java.util.ArrayDeque;

/** Main-thread state for one route. Worker results and SDK completions can outlive that route. */
final class GarminTransfer
{
  static final int TILE_REQUEST = 0;
  static final int ROUTE = 1;
  static final int GUIDANCE = 2;
  static final int STOP = 3;
  static final int PREVIEW = 7;
  static final int CANCEL_OFFLINE = 12;

  private final ArrayDeque<Object[]> mPackets = new ArrayDeque<>();
  private int mSession;
  private boolean mPreparing, mRouteSent, mLastLive;
  private Object[] mLive;
  private boolean mPaused;
  private int mSequence;

  int session()
  {
    return mSession;
  }
  boolean routeSent()
  {
    return mRouteSent;
  }

  void begin(int session)
  {
    mSession = session;
    mPackets.clear();
    mLive = null;
    mRouteSent = mLastLive = mPaused = false;
    mSequence = 0;
    mPreparing = session != 0;
  }

  int nextSequence()
  {
    return ++mSequence;
  }

  boolean needsRoute(int saved, int interrupted)
  {
    return mSession != 0 && saved != mSession && (mRouteSent || interrupted == mSession);
  }

  boolean clearFromWatch(int session)
  {
    if (session == 0 || session != mSession)
      return false;
    begin(0);
    return true;
  }

  void cancelOffline(boolean notifyWatch)
  {
    mPackets.clear();
    mPreparing = mRouteSent = mPaused = false;
    if (mLive != null && (int) mLive[0] == GUIDANCE)
      mLive = null;
    if (notifyWatch)
      mPackets.add(new Object[] {CANCEL_OFFLINE, mSession});
  }

  void pause(Object[] packet, boolean paused)
  {
    if (isCurrent(packet))
      mPaused = paused;
  }

  void stop()
  {
    if (mSession == 0)
      return;
    int previous = mSession;
    begin(0);
    mLive = new Object[] {STOP, previous};
  }

  void prepared(int session, Object[][] packets)
  {
    if (session != mSession || !mPreparing)
      return;
    mPreparing = false;
    for (int i = packets.length - 1; i >= 0; --i)
      mPackets.addFirst(packets[i]);
  }

  void update(Object[] live)
  {
    if ((int) live[1] == mSession)
      mLive = live;
  }

  Object[] takeTileRequest()
  {
    if (mPreparing || mPackets.isEmpty() || (int) mPackets.peek()[0] != TILE_REQUEST)
      return null;
    mPreparing = true;
    return mPackets.remove();
  }

  Object[] next(int now)
  {
    if (mLive != null && mLive.length == 16 && now - (int) mLive[10] > 15)
      mLive = null;
    if (mLive != null && (!mLastLive || mPaused || mPreparing || mPackets.isEmpty() || (int) mLive[0] == STOP))
    {
      Object[] packet = mLive;
      mLive = null;
      mLastLive = true;
      return packet;
    }
    mLastLive = false;
    return mPreparing || mPaused ? null : mPackets.peek();
  }

  boolean isCurrent(Object[] packet)
  {
    return packet != null && packet == mPackets.peek();
  }

  boolean delivered(Object[] packet)
  {
    if (!isCurrent(packet))
      return false;
    mPackets.remove();
    if ((int) packet[0] == ROUTE && (int) packet[2] + 1 == (int) packet[3])
      mRouteSent = true;
    return mPackets.isEmpty() && (int) packet[0] != CANCEL_OFFLINE;
  }
}
