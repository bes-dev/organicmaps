package app.organicmaps.garmin;

import static org.junit.Assert.assertArrayEquals;
import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertSame;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

public class GarminTransferTest
{
  @Test
  public void stopInvalidatesPlanAndDropsLateCompletion()
  {
    var transfer = new GarminTransfer();
    transfer.begin(1);
    transfer.prepared(1, new Object[][] {{1, 1, 0, 1}, {8, 1, 0, 1}});
    Object[] old = transfer.next(0);
    transfer.stop();
    transfer.stop();
    assertArrayEquals(new Object[] {3, 1}, transfer.next(0));
    transfer.begin(2);
    transfer.prepared(1, new Object[][] {{1, 1, 0, 1}});
    assertNull(transfer.next(0));
    transfer.prepared(2, new Object[][] {{1, 2, 0, 1}});
    assertFalse(transfer.delivered(old));
    assertFalse(transfer.routeSent());
    assertTrue(transfer.delivered(transfer.next(0)));
    assertTrue(transfer.routeSent());
  }

  @Test
  public void latestGuidanceCanInterruptButCannotStarveData()
  {
    var transfer = new GarminTransfer();
    transfer.begin(5);
    transfer.update(new Object[] {7, 5, 0});
    transfer.update(new Object[] {7, 5, 1});
    transfer.update(new Object[] {7, 4, 2});
    assertArrayEquals(new Object[] {7, 5, 1}, transfer.next(1));
    Object[] chunk = {1, 5, 0, 1};
    transfer.prepared(5, new Object[][] {chunk, {0, 5}});
    transfer.update(new Object[] {7, 5, 3});
    assertSame(chunk, transfer.next(2));
    assertFalse(transfer.delivered(chunk));
    assertArrayEquals(new Object[] {0, 5}, transfer.takeTileRequest());
    assertArrayEquals(new Object[] {7, 5, 3}, transfer.next(2));
    transfer.stop();
    transfer.prepared(5, new Object[][] {{4, 5}});
    assertArrayEquals(new Object[] {3, 5}, transfer.next(2));
  }

  @Test
  public void staleInstructionIsNeverReplayed()
  {
    var transfer = new GarminTransfer();
    transfer.begin(1);
    transfer.update(new Object[] {2, 1, 0, 0, 90, 10, 20, 1, 7, 2, 100, 0, "", -10000, -1, 1});
    assertNull(transfer.next(116));
  }

  @Test
  public void offlineFailureKeepsGuidanceAndRejectsLateTileWorker()
  {
    var transfer = new GarminTransfer();
    transfer.begin(42);
    transfer.prepared(42, new Object[][] {{1, 42, 0, 1}, {0, 42}});
    transfer.delivered(transfer.next(1));
    assertTrue(transfer.routeSent());
    transfer.takeTileRequest();
    transfer.cancelOffline(false);
    transfer.prepared(42, new Object[][] {{4, 42}});
    assertFalse(transfer.routeSent());
    transfer.update(new Object[] {7, 42, 1});
    assertArrayEquals(new Object[] {7, 42, 1}, transfer.next(2));
    transfer.stop();
    assertArrayEquals(new Object[] {3, 42}, transfer.next(3));
  }

  @Test
  public void backoffOnlyPausesBulkPackets()
  {
    var transfer = new GarminTransfer();
    transfer.begin(7);
    Object[] tile = {4, 7};
    transfer.prepared(7, new Object[][] {tile});
    transfer.pause(tile, true);
    for (int i = 0; i < 2; i++)
    {
      transfer.update(new Object[] {7, 7, i});
      assertArrayEquals(new Object[] {7, 7, i}, transfer.next(0));
      assertNull(transfer.next(0));
    }
    transfer.cancelOffline(true);
    transfer.pause(tile, false);
    assertFalse(transfer.delivered(tile));
    Object[] cancel = transfer.next(0);
    assertArrayEquals(new Object[] {12, 7}, cancel);
    assertFalse(transfer.delivered(cancel));
    assertNull(transfer.next(0));
  }

  @Test
  public void sequenceIsScopedToTheRoute()
  {
    var transfer = new GarminTransfer();
    transfer.begin(1);
    assertEquals(1, transfer.nextSequence());
    transfer.cancelOffline(false);
    assertEquals(2, transfer.nextSequence());
    transfer.begin(2);
    assertEquals(1, transfer.nextSequence());
  }

  @Test
  public void watchStatsAndResetAreSessionScoped()
  {
    var transfer = new GarminTransfer();
    transfer.begin(17);
    Object[] cue = {2, 17, 4, -3, 90, 35, 100, 60, 2, 1, 100, 0, "", -5, 230, 1};
    transfer.update(cue);
    assertFalse(transfer.clearFromWatch(16));
    assertSame(cue, transfer.next(100));
    transfer.update(cue);
    assertTrue(transfer.clearFromWatch(17));
    transfer.prepared(17, new Object[][] {{4, 17}});
    assertNull(transfer.next(100));
  }

  @Test
  public void reconnectAndSequence()
  {
    var transfer = new GarminTransfer();
    transfer.begin(42);
    assertFalse(transfer.needsRoute(0, 0));
    assertTrue(transfer.needsRoute(0, 42));
    transfer.prepared(42, new Object[][] {{1, 42, 0, 1}});
    transfer.delivered(transfer.next(1));
    assertFalse(transfer.needsRoute(42, 0));
    assertTrue(transfer.needsRoute(41, 0));
    assertTrue(transfer.clearFromWatch(42));
    assertFalse(transfer.needsRoute(41, 42));
  }
}
