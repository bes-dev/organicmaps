#pragma once

#include "geometry/mercator.hpp"
#include "geometry/simplification.hpp"
#include "routing/route.hpp"

#include <algorithm>
#include <cmath>
#include <string>
#include <variant>
#include <vector>

namespace garmin
{
using Word = std::variant<int, std::string>;
using Packet = std::vector<Word>;
using Packets = std::vector<Packet>;

// Message IDs shared with the watch application.
enum Message : int
{
  RouteChunk = 1,
  Guidance = 2,
  Stop = 3,
  MapChunk = 4,
  RouteReceipt = 5,
  Settings = 6,
  Preview = 7,
  Turns = 8,
  Diagnostic = 9,
  Hello = 10,
  Manifest = 11,
  CancelOffline = 12,
  ClearFromWatch = 13
};

constexpr int kChunk = 144;

inline int Rounded(double value)
{
  return static_cast<int>(lround(value));
}

struct Projection
{
  int m_lat, m_lon, m_scale;

  Projection(int lat, int lon, int scale) : m_lat(lat), m_lon(lon), m_scale(scale) {}

  explicit Projection(m2::PointD const & origin)
  {
    auto const ll = mercator::ToLatLon(origin);
    m_lat = Rounded(ll.m_lat * 1e5);
    m_lon = Rounded(ll.m_lon * 1e5);
    m_scale = Rounded(1112 * cos(ll.m_lat * M_PI / 180));
  }

  m2::PointD operator()(m2::PointD const & p) const
  {
    auto const ll = mercator::ToLatLon(p);
    return {remainder(ll.m_lon * 1e5 - m_lon, 36e6) * m_scale / 1000, (ll.m_lat * 1e5 - m_lat) * 1.112};
  }
};

inline Packets RoutePackets(std::vector<m2::PointD> const & points, Projection const & project, int session, int up,
                            int down)
{
  struct Sample
  {
    m2::PointD m_point;
    double m_distance;
  };
  std::vector<Sample> samples;
  samples.reserve(points.size());
  double distance = 0;
  auto prev = points.front();
  for (auto const & p : points)
  {
    distance += mercator::DistanceOnEarth(prev, p);
    samples.push_back({project(p), distance});
    prev = p;
  }
  std::vector<int> payload;
  for (double tolerance = 2;; tolerance *= 2)
  {
    payload.clear();
    SimplifyDP(samples.begin(), samples.end(), tolerance * tolerance,
               [](Sample const & a, Sample const & b, Sample const & p)
    { return m2::ParametrizedSegment(a.m_point, b.m_point).SquaredDistanceToPoint(p.m_point); }, [&](Sample const & s)
    { payload.insert(payload.end(), {Rounded(s.m_point.x), Rounded(s.m_point.y), Rounded(s.m_distance)}); });
    if (payload.size() <= 640 * 3)
      break;
    // Keep simplification error below the smallest configurable deviation radius (10 m).
    if (tolerance >= 8)
      return {};
  }
  int const count = int(payload.size() / 3);
  int const total = (int(payload.size()) + kChunk - 1) / kChunk;
  Packets packets;
  for (int i = 0; i < total; ++i)
  {
    Packet packet{int(RouteChunk), session, i, total, project.m_lat, project.m_lon, project.m_scale, up, down, count};
    auto const first = i * kChunk;
    packet.insert(packet.end(), payload.begin() + first,
                  payload.begin() + std::min(first + kChunk, int(payload.size())));
    packets.push_back(std::move(packet));
  }
  return packets;
}

// 0 = cruising, 1 = prepare, 2 = turn now. Do not treat missing travel time as imminent.
inline int AlertStage(double metres, double seconds, int early = 40, int near = 12, int lead = 18, int finalSeconds = 5)
{
  if (metres < 0)
    return 0;
  if (metres <= near || (seconds > 0 && seconds <= finalSeconds && metres <= 180))
    return 2;
  if (metres <= early || (seconds > 0 && seconds <= lead && metres <= 650))
    return 1;
  return 0;
}

inline int TurnAngle(routing::turns::TurnItem const & info)
{
  using namespace routing::turns;
  if (info.m_pedestrianTurn == PedestrianDirection::TurnLeft)
    return -90;
  if (info.m_pedestrianTurn == PedestrianDirection::TurnRight)
    return 90;
  switch (info.m_turn)
  {
  case CarDirection::TurnLeft: return -90;
  case CarDirection::TurnRight: return 90;
  case CarDirection::TurnSharpLeft: return -135;
  case CarDirection::TurnSharpRight: return 135;
  case CarDirection::ExitHighwayToLeft:
  case CarDirection::TurnSlightLeft: return -45;
  case CarDirection::ExitHighwayToRight:
  case CarDirection::TurnSlightRight: return 45;
  case CarDirection::UTurnLeft: return -180;
  case CarDirection::UTurnRight: return 180;
  default: return 0;
  }
}

inline std::string Street(routing::Route const & route, size_t index)
{
  auto const & segments = route.GetRouteSegments();
  if (index >= segments.size())
    return {};
  auto const & name = segments[index].GetRoadNameInfo().m_name;
  // Bound the encoded message, keeping the last UTF-8 character intact.
  if (name.size() <= 60)
    return name;
  size_t end = 57;
  while ((name[end] & 0xc0) == 0x80)
    --end;
  return name.substr(0, end) + "…";
}

struct Maneuver
{
  int m_distance, m_angle, m_exit, m_index;
  std::string m_name;
};

inline Packets ManeuverPackets(std::vector<Maneuver> const & turns, int session)
{
  constexpr size_t kPerPacket = 5;
  auto const count = (turns.size() + kPerPacket - 1) / kPerPacket;
  Packets result;
  result.reserve(count);
  for (size_t i = 0; i < turns.size(); ++i)
  {
    if (i % kPerPacket == 0)
      result.push_back({int(Turns), session, int(i / kPerPacket), int(count)});
    auto const & turn = turns[i];
    auto & packet = result.back();
    packet.insert(packet.end(), {turn.m_distance, turn.m_angle, turn.m_exit, turn.m_index, turn.m_name});
  }
  return result;
}

// Capture on the routing thread. Workers never retain the live Route or its iterators.
struct Snapshot
{
  std::vector<m2::PointD> m_points;
  std::vector<Maneuver> m_turns;
  int m_up, m_down;

  Snapshot(routing::Route const & route, int up, int down)
    : m_points(route.GetPoly().GetPoints())
    , m_up(up)
    , m_down(down)
  {
    auto const & segments = route.GetRouteSegments();
    for (size_t i = 0; i < segments.size(); ++i)
    {
      auto const & turn = segments[i].GetTurn();
      int const angle = TurnAngle(turn);
      if (angle || turn.m_exitNum)
        m_turns.push_back({Rounded(segments[i].GetDistFromBeginningMeters()), angle, int(turn.m_exitNum),
                           int(turn.m_index), Street(route, i + 1)});
    }
  }

  Packets Encode(int session, int tileCount) const
  {
    auto result = RoutePackets(m_points, Projection(m_points.front()), session, m_up, m_down);
    if (result.empty())
      return {};
    auto turns = ManeuverPackets(m_turns, session);
    result.insert(result.begin(), Packet{int(Manifest), session, 1, int(turns.size()), tileCount});
    for (auto & packet : turns)
      result.push_back(std::move(packet));
    return result;
  }
};

struct CueSettings
{
  int m_early, m_near, m_lead, m_final;
  bool m_adaptive, m_names;
};

struct Cue
{
  int m_x, m_y, m_angle, m_metres, m_remaining, m_seconds, m_index, m_stage, m_exit;
  std::string m_street;

  Packet Encode(int session, int timestamp, bool preview, int altitude, double speed, int sequence) const
  {
    return {int(preview ? Preview : Guidance),
            session,
            m_x,
            m_y,
            m_angle,
            m_metres,
            m_remaining,
            m_seconds,
            m_index,
            m_stage,
            timestamp,
            m_exit,
            m_street,
            altitude,
            speed < 0 ? -1 : Rounded(speed * 100),
            sequence};
  }
};

inline Cue CurrentCue(routing::Route const & route, bool validTurn, double speed, CueSettings const & prefs)
{
  double metres = -1;
  double seconds = -1;
  routing::turns::TurnItem turn;
  if (validTurn)
  {
    route.GetNearestTurn(metres, turn);
    if (prefs.m_adaptive)
      seconds = speed > 0.3 ? metres / speed : route.GetCurrentTimeToSegmentSec(turn.m_index - 1);
  }
  auto const position = Projection(route.GetPoly().GetPoints().front())(route.GetCurrentIter().m_pt);
  int const stage = AlertStage(metres, seconds, prefs.m_early, prefs.m_near, prefs.m_lead, prefs.m_final);
  return {Rounded(position.x),
          Rounded(position.y),
          TurnAngle(turn),
          Rounded(metres),
          Rounded(route.GetCurrentDistanceToEndMeters()),
          Rounded(route.GetCurrentTimeToEndSec()),
          validTurn ? int(turn.m_index) : -1,
          stage,
          int(turn.m_exitNum),
          validTurn && prefs.m_names ? Street(route, turn.m_index) : std::string{}};
}
}  // namespace garmin
