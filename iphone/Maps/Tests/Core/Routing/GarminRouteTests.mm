#import <XCTest/XCTest.h>

#import <CoreApi/Framework.h>
#include "garmin_route.hpp"
#include "platform/local_country_file.hpp"

#include <tuple>

@interface GarminRouteTests : XCTestCase
@end

@implementation GarminRouteTests

- (void)testProfileThresholds
{
  XCTAssertEqual(garmin::AlertStage(60, -1, 150, 35), 1);
  XCTAssertEqual(garmin::AlertStage(95, 10, 30, 8, 24, 11), 2);
  XCTAssertEqual(garmin::AlertStage(95, 10, 30, 8, 9, 3), 0);
  XCTAssertEqual(garmin::AlertStage(36, -1, 30, 8), 0);
  XCTAssertEqual(garmin::AlertStage(35, -1, 150, 35), 2);
}

- (void)testManeuverPaging
{
  std::vector<garmin::Maneuver> turns;
  XCTAssertTrue(garmin::ManeuverPackets(turns, 42).empty());
  for (int i = 0; i < 6; ++i)
    turns.push_back({100 * i, -90, 0, 10 + i, "Straße"});
  NSArray * pages = garmin::ToArrays(garmin::ManeuverPackets(turns, 42));
  XCTAssertEqual(pages.count, 2u);
  XCTAssertEqual([pages.firstObject count], 29u);
  NSArray * expected = @[@8, @42, @1, @2, @500, @(-90), @0, @15, @"Straße"];
  XCTAssertEqualObjects(pages.lastObject, expected);
}

- (void)testGuidanceAndPreview
{
  garmin::Cue const cue{4, -3, 90, 35, 100, 60, 2, 1, 0, "Elm"};
  NSArray * expected = @[@2, @17, @4, @(-3), @90, @35, @100, @60, @2, @1, @100, @0, @"Elm", @(-5), @230, @1];
  XCTAssertEqualObjects(garmin::ToArray(cue.Encode(17, 100, false, -5, 2.3, 1)), expected);
  NSArray * preview = @[@7, @17, @4, @(-3), @90, @35, @100, @60, @2, @1, @100, @0, @"Elm", @(-10000), @(-1), @2];
  XCTAssertEqualObjects(garmin::ToArray(cue.Encode(17, 100, true, -10000, -1, 2)), preview);
}

- (void)testWatchReconnection
{
  XCTAssertFalse(garmin::NeedsRoute(@[@10, @0, @0, @0], 42, false));
  XCTAssertTrue(garmin::NeedsRoute(@[@10, @0, @42, @0], 42, false));
  XCTAssertFalse(garmin::NeedsRoute(@[@10, @0, @0, @42], 42, true));
  XCTAssertTrue(garmin::NeedsRoute(@[@10, @0, @0, @41], 42, true));
  XCTAssertFalse(garmin::NeedsRoute(@[@10, @41, @42, @0], 0, true));
}

- (void)testTripMetrics
{
  garmin::Cue const cue{4, -3, 90, 35, 100, 60, 2, 1, 0, ""};
  NSArray * expected = @[@2, @17, @4, @(-3), @90, @35, @100, @60, @2, @1, @100, @0, @"", @0, @0, @3];
  XCTAssertEqualObjects(garmin::ToArray(cue.Encode(17, 100, false, 0, 0, 3)), expected);
}

- (void)testRoutePacket
{
  std::vector<m2::PointD> const points = {mercator::FromLatLon(0, 0), mercator::FromLatLon(0, 0.0005),
                                          mercator::FromLatLon(0, 0.001), mercator::FromLatLon(0.001, 0.001)};
  NSArray * packets = garmin::ToArrays(garmin::RoutePackets(points, garmin::Projection(points.front()), 23, 10, 4));
  XCTAssertEqual(packets.count, 1u);
  NSArray * expected = @[@1, @23, @0, @1, @0, @0, @1112, @10, @4, @3, @0, @0, @0, @111, @0, @111, @111, @111, @223];
  XCTAssertEqualObjects(packets.firstObject, expected);
}

- (void)testChunkOrderAndBounds
{
  std::vector<m2::PointD> points;
  for (int i = 0; i < 100; ++i)
    points.push_back(mercator::FromLatLon(i % 2 * 0.0001, i * 0.0001));
  NSArray * packets = garmin::ToArrays(garmin::RoutePackets(points, garmin::Projection(points.front()), 42, -1, -1));
  XCTAssertEqual(packets.count, 3u);
  NSUInteger index = 0;
  NSUInteger size = 0;
  for (NSArray * packet in packets)
  {
    XCTAssertEqualObjects(packet[2], @(index++));
    XCTAssertEqualObjects(packet[3], @3);
    XCTAssertLessThanOrEqual(packet.count, 154u);
    size += packet.count - 10;
  }
  XCTAssertEqual(size, 300u);
}

- (void)testDoNotShortcutLongSwitchbacks
{
  std::vector<m2::PointD> points;
  for (int i = 0; i < 700; ++i)
    points.push_back(mercator::FromLatLon(i % 2 * 0.0005, i * 0.0002));
  XCTAssertTrue(garmin::RoutePackets(points, garmin::Projection(points.front()), 42, -1, -1).empty());
}

- (void)testCorridorCoversLongSegment
{
  std::vector<m2::PointD> const points = {mercator::FromLatLon(0, 0), mercator::FromLatLon(0, 0.12)};
  auto const tiles = garmin::Cover(points, garmin::Projection(points.front()));
  XCTAssertEqual(tiles.front().m_zoom, 17);
  for (size_t i = 0; i < 3; ++i)
  {
    XCTAssertEqual(tiles[i].m_x, 0);
    XCTAssertEqual(tiles[i].m_y, 0);
  }
  std::set<std::tuple<int, int, int>> keys;
  for (auto const & tile : tiles)
    keys.emplace(tile.m_span, tile.m_x, tile.m_y);
  XCTAssertEqual(keys.size(), tiles.size());
  for (int span : {384, 1024, 4096})
    for (int meters = 0; meters <= 13330; meters += 100)
      XCTAssertTrue(keys.contains(std::make_tuple(span, garmin::Rounded(double(meters) / span), 0)));
}

#if TARGET_OS_SIMULATOR
- (void)testOrganicMap
{
  NSString * directory = [@(__FILE__) stringByDeletingLastPathComponent];
  directory = [[directory stringByAppendingPathComponent:@"../../../../../data"] stringByStandardizingPath];
  FrozenDataSource source;
  platform::LocalCountryFile file(directory.UTF8String, platform::CountryFile("minsk-pass"), 0);
  file.SyncWithDisk();
  auto const result = source.RegisterMap(file);
  XCTAssertTrue(result.second == MwmSet::RegResult::Success);
  std::vector<m2::PointD> const points = {mercator::FromLatLon(53.89815, 27.54265),
                                          mercator::FromLatLon(53.899, 27.544)};
  garmin::Projection const project(points.front());
  auto const tiles = garmin::Cover(points, project);
  NSMutableSet * levels = [NSMutableSet set];
  for (auto const & tile : tiles)
  {
    if (tile.m_x != 0 || tile.m_y != 0)
      continue;
    NSArray * packets =
        garmin::PackTile(source, tile, project, GetFramework().GetMapStyle(), 0, 23, int(levels.count), 3);
    [levels addObject:@(tile.m_zoom)];
    NSArray * preview = packets.firstObject;
    XCTAssertEqualObjects(preview[2], @0);
    XCTAssertEqualObjects(preview[3], @1);
    XCTAssertEqualObjects(preview[8], @1);
    XCTAssertGreaterThan(preview.count, 13u);
    NSUInteger areas = 0, lines = 0, labels = 0;
    for (NSArray * packet in packets)
    {
      XCTAssertLessThanOrEqual(packet.count, 93u);
      XCTAssertLessThanOrEqual([packet[3] intValue], 31);
      if (packet == preview)
        continue;
      XCTAssertEqualObjects(packet[4], @(tile.m_span));
      for (NSUInteger i = 13; i < packet.count; i += 4)
      {
        int const ink = [packet[i] intValue];
        if (ink == -1)
          ++labels;
        else if (ink >> 24)
          ++lines;
        else
          ++areas;
      }
    }
    XCTAssertGreaterThan(areas, 0u);
    XCTAssertGreaterThan(lines, 0u);
    if (tile.m_zoom == 17)
      XCTAssertGreaterThan(labels, 0u);
  }
  XCTAssertEqual(levels.count, 3u);
}
#endif

- (void)testTurnWarningStages
{
  XCTAssertEqual(garmin::AlertStage(-1, 0), 0);
  XCTAssertEqual(garmin::AlertStage(500, 0), 0);
  XCTAssertEqual(garmin::AlertStage(500, 16), 1);
  XCTAssertEqual(garmin::AlertStage(100, 4), 2);
  XCTAssertEqual(garmin::AlertStage(40, 30), 1);
  XCTAssertEqual(garmin::AlertStage(12, 9), 2);
}

- (void)testTurnDirections
{
  routing::turns::TurnItem info;
  info.m_turn = routing::turns::CarDirection::TurnSlightLeft;
  XCTAssertEqual(garmin::TurnAngle(info), -45);
  info.m_pedestrianTurn = routing::turns::PedestrianDirection::TurnRight;
  XCTAssertEqual(garmin::TurnAngle(info), 90);
}
@end
