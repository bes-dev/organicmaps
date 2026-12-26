#import "MWMGarmin.h"
NSNotificationName const MWMGarminStatusChanged = @"GarminStatusChanged";

NSString * GarminString(NSString * key)
{
  return NSLocalizedStringFromTable(key, @"Garmin", nil);
}

#ifdef OM_GARMIN
#import "MWMLocationManager.h"
#import "SwiftBridge.h"

#import <ConnectIQ/ConnectIQ.h>
#import <CoreApi/Framework.h>

#include "garmin_route.hpp"

#include <optional>

namespace
{
NSString * const kDevice = @"GarminDevice";
NSString * const kScheme = @"organicmaps-garmin";

}  // namespace

@interface MWMGarmin () <MWMGarminService, IQDeviceEventDelegate, IQAppMessageDelegate>
@property(nonatomic) IQApp * app;
@property(nonatomic) NSString * status;
@property(nonatomic) int session;
@property(nonatomic) NSArray * packets;
@property(nonatomic) NSUInteger index;
@property(nonatomic) NSArray * latest;
@property(nonatomic) BOOL sending;
@property(nonatomic) NSTimeInterval lastUpdate;
@property(nonatomic) int lastAngle;
@property(nonatomic) int lastStage;
@property(nonatomic) int lastTurn;
@property(nonatomic, copy) MWMGarminSelection selection;
@property(nonatomic) BOOL preparing;
@property(nonatomic) BOOL routeSent;
@property(nonatomic) BOOL connected;
@property(nonatomic) NSArray * configuration;
@property(nonatomic) NSArray * diagnostic;
@property(nonatomic) MWMGarminPreferences * preferences;
@property(nonatomic) NSString * diagnosticStatus;
@property(nonatomic) int requestTime;
@property(nonatomic) BOOL launchRequested;
@end

@implementation MWMGarmin
{
  std::optional<garmin::Projection> _project;
  std::vector<garmin::Tile> _tiles;
  size_t _tile;
  MapStyle _style;
  int8_t _language;
  NSUInteger _retries;
  BOOL _lastWasGuidance;
  BOOL _stored;
  int _sequence;
  BOOL _offlineFailed;
  BOOL _paused;
}

+ (BOOL)available
{
  return YES;
}

+ (id<MWMGarminService>)shared
{
  return self.instance;
}

+ (instancetype)instance
{
  static MWMGarmin * link;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    link = [[MWMGarmin alloc] init];
    link.preferences = [[MWMGarminPreferences alloc] init];
    [[ConnectIQ sharedInstance] initializeWithUrlScheme:kScheme uiOverrideDelegate:nil];
    NSData * data = [NSUserDefaults.standardUserDefaults dataForKey:kDevice];
    if (data)
      [link useDevice:[NSKeyedUnarchiver unarchivedObjectOfClass:IQDevice.class fromData:data error:nil]];
  });
  return link;
}

- (void)report:(NSString *)key
{
  self.status = GarminString(key);
  [NSNotificationCenter.defaultCenter postNotificationName:MWMGarminStatusChanged object:self];
}

- (void)useDevice:(IQDevice *)device
{
  ConnectIQ * sdk = ConnectIQ.sharedInstance;
  [sdk unregisterForAllDeviceEvents:self];
  [sdk unregisterForAllAppMessages:self];
  self.connected = NO;
  self.configuration = nil;
  self.diagnostic = nil;
  self.diagnosticStatus = nil;
  self.launchRequested = NO;
  self.session = 0;
  self.routeSent = NO;
  _tiles.clear();
  self.preparing = NO;
  self.packets = nil;
  self.latest = nil;
  self.app = nil;
  if (!device)
  {
    [NSUserDefaults.standardUserDefaults removeObjectForKey:kDevice];
    [self report:@"garmin_connect"];
    return;
  }
  NSData * data = [NSKeyedArchiver archivedDataWithRootObject:device requiringSecureCoding:YES error:nil];
  [NSUserDefaults.standardUserDefaults setObject:data forKey:kDevice];
  NSUUID * uuid = [[NSUUID alloc] initWithUUIDString:@"d952f977-7649-46fc-8de4-69ad23ce4ed9"];
  self.app = [IQApp appWithUUID:uuid storeUuid:nil device:device];
  [sdk registerForDeviceEvents:device delegate:self];
  [sdk registerForAppMessages:self.app delegate:self];
  [self report:@"garmin_offline"];
  [self deviceStatusChanged:device status:[sdk getDeviceStatus:device]];
}

- (void)deviceStatusChanged:(IQDevice *)device status:(IQDeviceStatus)status
{
  dispatch_async(dispatch_get_main_queue(), ^{
    if (![device.uuid isEqual:self.app.device.uuid])
      return;
    BOOL const wasConnected = self.connected;
    self.connected = status == IQDeviceStatus_Connected;
    if (!self.connected)
    {
      [self report:@"garmin_offline"];
      return;
    }
    if (!wasConnected)
    {
      self.configuration = [self.preferences packetAt:int(NSDate.date.timeIntervalSince1970)];
      self.lastUpdate = 0;
    }
    [self report:(self.packets || self.preparing) ? @"garmin_sending" : @"garmin_ready"];
    [self pump];
  });
}

- (void)cancelOffline:(BOOL)notifyWatch
{
  _offlineFailed = YES;
  _paused = NO;
  _tiles.clear();
  self.preparing = NO;
  self.packets = nil;
  self.index = 0;
  self.routeSent = NO;
  self.lastUpdate = 0;
  // A preview carries a complete cue even if the watch rolled back to another route.
  self.latest = notifyWatch ? @[@(garmin::CancelOffline), @(self.session)] : nil;
  [self pump];
}

- (void)receivedMessage:(id)message fromApp:(IQApp *)app
{
  dispatch_async(dispatch_get_main_queue(), ^{
    if (![self.app.device.uuid isEqual:app.device.uuid] || ![self.app.uuid isEqual:app.uuid] ||
        ![message isKindOfClass:NSArray.class] || [(NSArray *)message count] < 2)
      return;
    NSArray * reply = message;
    if ([reply[0] isEqual:@5] && reply.count == 3 && self.session && [reply[1] isEqual:@(self.session)] &&
        ([reply[2] isEqual:@0] || [reply[2] isEqual:@1]))
    {
      self->_stored = [reply[2] isEqual:@1];
      if (!self->_stored)
        [self cancelOffline:NO];
      [self report:self->_stored ? @"garmin_stored" : @"garmin_incomplete"];
    }
    else if ([reply[0] isEqual:@(garmin::ClearFromWatch)] && reply.count == 2 && self.session &&
             [reply[1] isEqual:@(self.session)])
    {
      [self clearRoute];
      [self report:@"garmin_cleared"];
    }
    else if ([reply[0] isEqual:@9] && [reply[1] isEqual:@(self.requestTime)])
    {
      self.diagnosticStatus = GarminString(@"garmin_verified");
      [NSNotificationCenter.defaultCenter postNotificationName:MWMGarminStatusChanged object:self];
    }
    else if ([reply[0] isEqual:@10] && reply.count == 4)
    {
      self.configuration = [self.preferences packetAt:int(NSDate.date.timeIntervalSince1970)];
      self.lastUpdate = 0;
      if (self.session && [reply[3] isEqual:@(self.session)])
      {
        [self clearRoute];
        [self report:@"garmin_cleared"];
      }
      else if (garmin::NeedsRoute(reply, self.session, self.routeSent))
        [self prepareRoute];
      else
        [self pump];
    }
  });
}

- (void)reportProgress
{
  if (_tile >= _tiles.size() || !self.packets.count)
    return;
  self.status = [NSString stringWithFormat:@"%@  %zu/%zu · %lu/%lu", GarminString(@"garmin_sending"), _tile + 1, _tiles.size(),
                                           (unsigned long)self.index, (unsigned long)self.packets.count];
  [NSNotificationCenter.defaultCenter postNotificationName:MWMGarminStatusChanged object:self];
}

- (void)prepareNextTile
{
  if (_tile >= _tiles.size())
  {
    _tiles.clear();
    [self report:_stored ? @"garmin_stored" : @"garmin_sent"];
    return;
  }
  self.preparing = YES;
  auto const * source = &GetFramework().GetDataSource();
  auto const tile = _tiles[_tile];
  auto const project = *_project;
  auto const style = _style;
  auto const language = _language;
  int const ordinal = int(_tile);
  int const total = int(_tiles.size());
  int const session = self.session;
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
    NSArray * packets = garmin::PackTile(*source, tile, project, style, language, session, ordinal, total);
    dispatch_async(dispatch_get_main_queue(), ^{
      if (session != self.session || self->_offlineFailed)
        return;
      self.packets = packets;
      self.index = 0;
      self.preparing = NO;
      [self reportProgress];
      [self pump];
    });
  });
}

- (void)syncPreferences
{
  self.preferences = [[MWMGarminPreferences alloc] init];
  self.configuration = [self.preferences packetAt:int(NSDate.date.timeIntervalSince1970)];
  self.lastUpdate = 0;
  [self pump];
}

- (void)testPattern:(int)pattern
{
  self.requestTime = int(NSDate.date.timeIntervalSince1970);
  self.diagnosticStatus = GarminString(@"garmin_checking");
  self.diagnostic = @[@9, @(self.requestTime), @(pattern)];
  int const token = self.requestTime;
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 8 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
    if (self.requestTime == token && [self.diagnosticStatus isEqual:GarminString(@"garmin_checking")])
    {
      self.diagnosticStatus = GarminString(@"garmin_retry");
      [NSNotificationCenter.defaultCenter postNotificationName:MWMGarminStatusChanged object:self];
    }
  });
  [NSNotificationCenter.defaultCenter postNotificationName:MWMGarminStatusChanged object:self];
  [self pump];
}

- (void)pump
{
  if (self.sending || !self.app || !self.connected)
    return;
  if (self.latest.count == 16 && NSDate.date.timeIntervalSince1970 - [self.latest[10] doubleValue] > 15)
    self.latest = nil;
  BOOL const dataWaiting = !_paused && self.index < self.packets.count;
  BOOL const guidance = self.latest && (!_lastWasGuidance || !dataWaiting || [self.latest[0] isEqual:@3]);
  NSArray * packet = self.diagnostic ?: self.configuration ?: (guidance ? self.latest : nil);
  BOOL const transferring = !packet && dataWaiting;
  if (transferring)
    packet = self.packets[self.index];
  if (!packet)
    return;
  if (packet == self.configuration)
    self.configuration = nil;
  if (packet == self.diagnostic)
    self.diagnostic = nil;
  _lastWasGuidance = packet == self.latest;
  if (_lastWasGuidance)
    self.latest = nil;
  self.sending = YES;
  int const session = self.session;
  IQSendMessageCompletion completion = ^(IQSendMessageResult result) {
    dispatch_async(dispatch_get_main_queue(), ^{
      self.sending = NO;
      if (session == self.session && !(transferring && self->_offlineFailed))
      {
        if (result != IQSendMessageResult_Success)
        {
          if (transferring && self->_retries < 3 &&
              (result == IQSendMessageResult_Failure_DeviceIsBusy || result == IQSendMessageResult_Failure_Timeout ||
               result == IQSendMessageResult_Failure_MaxRetries))
          {
            auto const delay = (1 << self->_retries++) * NSEC_PER_SEC;
            self->_paused = YES;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delay), dispatch_get_main_queue(), ^{
              if (session != self.session)
                return;
              self->_paused = NO;
              [self pump];
            });
            [self pump];
            return;
          }
          if (!transferring)
          {
            if ([packet[0] isEqual:@9])
              self.diagnosticStatus = GarminString(@"garmin_retry");
            [self report:@"garmin_retry"];
            [self pump];
            return;
          }
          [self cancelOffline:YES];
          [self report:@"garmin_retry"];
          return;
        }
        if (transferring)
          self->_retries = 0;
        if (transferring)
        {
          if ([packet[0] isEqual:@1] && [packet[2] intValue] + 1 == [packet[3] intValue])
            self.routeSent = YES;
          if (++self.index == self.packets.count)
          {
            self.packets = nil;
            if ([packet[0] isEqual:@4])
              ++self->_tile;
            [self prepareNextTile];
          }
          else if ([packet[0] isEqual:@4] && (self.index == 1 || self.index % 5 == 0))
            [self reportProgress];
        }
      }
      [self pump];
    });
  };
  [ConnectIQ.sharedInstance sendMessage:packet
                                  toApp:self.app
                               progress:nil
                             completion:completion
                            isTransient:[packet[0] isEqual:@2] || [packet[0] isEqual:@7] || [packet[0] isEqual:@9]];
}

- (void)prepareRoute
{
  auto const & framework = GetFramework();
  auto const & rm = framework.GetRoutingManager();
  if (!self.app || !rm.IsRouteValid())
    return;
  auto const & points = rm.GetRoutePolyline().GetPoints();
  if (points.size() < 2)
    return;
  _project.emplace(points.front());
  auto const project = *_project;
  auto const elevation = rm.GetRouteElevationData();
  int const up = elevation ? garmin::Rounded(elevation->m_statistics.m_ascent) : -1;
  int const down = elevation ? garmin::Rounded(elevation->m_statistics.m_descent) : -1;
  int const session = self.session = 1 + arc4random_uniform(INT_MAX - 1);
  self.latest = nil;
  self.lastUpdate = 0;
  self.packets = nil;
  self.index = 0;
  self.preparing = YES;
  self.configuration = [self.preferences packetAt:int(NSDate.date.timeIntervalSince1970)];
  auto const snapshot = std::make_shared<garmin::Snapshot>(*rm.RoutingSession().GetRoute(), up, down);
  BOOL const detailed = self.preferences.detailed;
  if (self.preferences.launch && !self.launchRequested && self.connected)
  {
    self.launchRequested = YES;
    [ConnectIQ.sharedInstance
        openAppRequest:self.app
            completion:^(IQSendMessageResult result) { dispatch_async(dispatch_get_main_queue(), ^{ [self pump]; }); }];
  }
  [self report:detailed ? @"garmin_sending" : @"garmin_sending_route"];
  _style = framework.GetMapStyle();
  _language = StringUtf8Multilang::GetLangIndex(Framework::GetMapLanguageCode());
  self.routeSent = NO;
  _retries = 0;
  _tile = 0;
  _stored = NO;
  _offlineFailed = NO;
  _sequence = 0;
  _paused = NO;
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
    auto const tiles = detailed ? garmin::Cover(snapshot->m_points, project) : std::vector<garmin::Tile>{};
    NSArray * packets = garmin::ToArrays(snapshot->Encode(session, int(tiles.size())));
    dispatch_async(dispatch_get_main_queue(), ^{
      if (session != self.session || self->_offlineFailed)
        return;
      self.preparing = NO;
      if (packets.count == 0)
      {
        [self cancelOffline:NO];
        [self report:@"garmin_too_complex"];
        return;
      }
      self->_tiles = tiles;
      self.packets = packets;
      [self pump];
    });
  });
}

- (void)updateWithValidTurn:(BOOL)validTurn
{
  auto const & rm = GetFramework().GetRoutingManager();
  if (!self.session || !rm.IsRoutingFollowing() || !rm.IsRouteValid() || self.preferences.mode >= 2)
    return;
  auto const now = NSProcessInfo.processInfo.systemUptime;
  if (now - self.lastUpdate < 0.8)
    return;
  auto const * route = rm.RoutingSession().GetRoute();
  CLLocation * position = [MWMLocationManager lastLocation];
  bool const fresh = position && fabs(position.timestamp.timeIntervalSinceNow) < 10;
  double const speed = fresh ? position.speed : -1;
  int const altitude = fresh && position.verticalAccuracy >= 0 && position.verticalAccuracy <= 15
                           ? garmin::Rounded(position.altitude)
                           : -10000;
  MWMGarminPreferences * prefs = self.preferences;
  garmin::CueSettings const options{prefs.early,        prefs.near,           prefs.lead,
                                    prefs.finalSeconds, bool(prefs.adaptive), bool(prefs.names)};
  auto const cue = garmin::CurrentCue(*route, validTurn, speed, options);
  NSInteger const power = prefs.power;
  double const interval = cue.m_stage == 2 ? 1 : (cue.m_stage == 1 ? 3 : (power == 0 ? 14 : power == 1 ? 8 : 3));
  if (cue.m_index == self.lastTurn && cue.m_angle == self.lastAngle && cue.m_stage == self.lastStage &&
      now - self.lastUpdate < interval)
    return;
  self.lastUpdate = now;
  self.lastAngle = cue.m_angle;
  self.lastStage = cue.m_stage;
  self.lastTurn = cue.m_index;
  self.latest = garmin::ToArray(cue.Encode(self.session, int(NSDate.date.timeIntervalSince1970), !self.routeSent,
                                           altitude, speed, ++_sequence));
  [self pump];
}

- (BOOL)paired
{
  return self.app != nil;
}
- (BOOL)hasRoute
{
  return self.session != 0;
}
- (BOOL)transferring
{
  return self.preparing || self.packets.count != 0;
}
- (NSString *)deviceName
{
  return self.app.device.friendlyName;
}
- (void)disconnect
{
  [self useDevice:nil];
}
- (void)chooseDevice:(MWMGarminSelection)selection
{
  self.selection = selection;
  [ConnectIQ.sharedInstance showConnectIQDeviceSelection];
}

+ (BOOL)handleURL:(NSURL *)url source:(NSString *)source
{
  if (![url.scheme.lowercaseString isEqualToString:kScheme])
    return NO;
  if (source && ![source isEqualToString:IQGCMBundle])
    return YES;
  MWMGarmin * link = MWMGarmin.instance;
  MWMGarminSelection selection = link.selection;
  if (!selection)
    return YES;
  link.selection = nil;
  NSArray * devices = [ConnectIQ.sharedInstance parseDeviceSelectionResponseFromURL:url];
  [link useDevice:nil];
  if (devices.count != 1)
  {
    [link report:@"garmin_select_one"];
    return YES;
  }
  IQDevice * device = devices.firstObject;
  selection(device.friendlyName, ^{
    [link useDevice:device];
    if (link.preferences.automatic)
      [link prepareRoute];
  });
  return YES;
}

- (void)clearRoute
{
  int const previous = self.session;
  self.session = 0;
  self.packets = nil;
  self.preparing = NO;
  self.routeSent = NO;
  self.launchRequested = NO;
  self.lastUpdate = 0;
  self.index = 0;
  _tiles.clear();
  _project.reset();
  _retries = 0;
  if (previous)
  {
    self.latest = @[@3, @(previous)];
    [self pump];
  }
}

+ (void)routeReady
{
  if ([NSUserDefaults.standardUserDefaults objectForKey:kDevice])
  {
    MWMGarmin * link = MWMGarmin.instance;
    if (link.preferences.automatic || GetFramework().GetRoutingManager().IsRoutingFollowing())
      [link prepareRoute];
    else
      [link clearRoute];
  }
}

+ (void)navigationStarted
{
  if (![NSUserDefaults.standardUserDefaults objectForKey:kDevice])
    return;
  MWMGarmin * link = MWMGarmin.instance;
  if (!link.session || !link.preferences.automatic)
    [link prepareRoute];
  link.lastUpdate = 0;
  [self updateCarPlayNavigation];
}

+ (void)updateNavigationWithValidTurn:(BOOL)validTurn
{
  if ([NSUserDefaults.standardUserDefaults objectForKey:kDevice])
    [MWMGarmin.instance updateWithValidTurn:validTurn];
}

+ (void)updateCarPlayNavigation
{
  if (![NSUserDefaults.standardUserDefaults objectForKey:kDevice])
    return;
  routing::FollowingInfo info;
  GetFramework().GetRoutingManager().GetRouteFollowingInfo(info);
  if (info.IsValid())
    [MWMGarmin.instance updateWithValidTurn:info.m_distToTurn.IsValid()];
}

+ (void)stopNavigation
{
  if ([NSUserDefaults.standardUserDefaults objectForKey:kDevice])
    [MWMGarmin.instance clearRoute];
}
@end
#else

@implementation MWMGarmin
+ (BOOL)available
{
  return NO;
}
+ (id<MWMGarminService>)shared
{
  return nil;
}
+ (BOOL)handleURL:(NSURL *)url source:(NSString *)source
{
  return NO;
}
+ (void)routeReady
{}
+ (void)navigationStarted
{}
+ (void)updateNavigationWithValidTurn:(BOOL)validTurn
{}
+ (void)updateCarPlayNavigation
{}
+ (void)stopNavigation
{}
@end
#endif
