#pragma once

#include "route.hpp"

#include "drape_frontend/stylist.hpp"
#include "geometry/clipping.hpp"
#include "geometry/robust_orientation.hpp"
#include "geometry/triangle2d.hpp"
#include "indexer/data_source.hpp"

#include <array>
#include <map>
#include <optional>
#include <set>
#include <tuple>

namespace garmin
{
struct Tile
{
  int m_span, m_zoom, m_x, m_y;

  m2::PointD Center() const { return {double(m_x * m_span), double(m_y * m_span)}; }
};

// Send the default watch viewport first. Follow the route across all zoom levels
// instead of making the first detailed tile wait for the entire overview.
inline std::vector<Tile> Cover(std::vector<m2::PointD> const & points, Projection const & project)
{
  constexpr std::array<std::pair<int, int>, 3> kLevels = {{{384, 17}, {1024, 14}, {4096, 12}}};
  std::vector<Tile> tiles;
  std::set<std::tuple<int, int, int>> seen;
  auto add = [&](int span, int zoom, int x, int y)
  {
    if (seen.emplace(span, x, y).second)
      tiles.push_back({span, zoom, x, y});
  };
  for (auto const & [span, zoom] : kLevels)
    add(span, zoom, 0, 0);
  auto prev = project(points.front());
  for (auto const & p : points)
  {
    auto const end = project(p);
    int const steps = std::max(1, int(ceil((end - prev).Length() / 64)));
    for (int i = 0; i <= steps; ++i)
    {
      auto const q = prev + (end - prev) * (double(i) / steps);
      for (auto const & [span, zoom] : kLevels)
        for (int y = Rounded((q.y - 192) / span); y <= Rounded((q.y + 192) / span); ++y)
          for (int x = Rounded((q.x - 192) / span); x <= Rounded((q.x + 192) / span); ++x)
            add(span, zoom, x, y);
    }
    prev = end;
  }
  return tiles;
}

inline Packets TilePackets(DataSource const & source, Tile const & tile, Projection const & project, MapStyle style,
                           int8_t language, int session, int ordinal, int total)
{
  auto const center = tile.Center();
  auto const half = tile.m_span / 2;
  auto const zoom = static_cast<uint8_t>(tile.m_zoom);
  auto merc = [&](double offset)
  {
    double const lat = (project.m_lat + (center.y + offset) / 1.112) / 1e5;
    double const lon = (project.m_lon + (center.x + offset) * 1000 / project.m_scale) / 1e5;
    return mercator::FromLatLon(lat, lon);
  };
  m2::RectD const bounds(merc(-half), merc(half));
  auto local = [&](m2::PointD const & p) { return project(p) - center; };
  auto pack = [](m2::PointD const & p)
  {
    auto coord = [](double v) { return uint16_t(std::clamp(Rounded(v), -32767, 32767)); };
    return static_cast<int32_t>((uint32_t(coord(p.x)) << 16) | coord(p.y));
  };
  struct Shape
  {
    int m_priority, m_ink, m_a, m_b, m_c;
    double m_size;
  };
  std::vector<Shape> shapes;
  std::map<std::string, int> names;
  auto const rect = m2::RectD(-half, -half, half, half);
  source.ForEachInRect([&](FeatureType & ft)
  {
    df::Stylist const stylist(ft, zoom, language, style);
    std::optional<m2::PointD> anchor;
    if (ft.GetGeomType() == feature::GeomType::Point)
    {
      if (stylist.m_captionRule)
        anchor = local(ft.GetCenter());
    }
    else if (auto const * fill = stylist.m_areaRule)
    {
      auto const & triangles = ft.GetTrianglesAsPoints(zoom);
      double largest = 0;
      for (size_t i = 2; i < triangles.size(); i += 3)
      {
        auto const a = local(triangles[i - 2]);
        auto b = local(triangles[i - 1]);
        auto c = local(triangles[i]);
        auto const winding = m2::robust::OrientedS(a, b, c);
        if (winding == 0)
          continue;
        if (winding > 0)
          std::swap(b, c);
        m2::RectD box(a, b);
        box.Add(c);
        if (!rect.IsIntersect(box))
          continue;
        m2::ClipTriangleByRect(rect, a, b, c, [&](auto const & u, auto const & v, auto const & w)
        {
          double const area = m2::GetTriangleArea(u, v, w);
          if (area < 0.5)
            return;
          shapes.push_back({fill->priority, int(fill->color & 0xffffff), pack(u), pack(v), pack(w), area});
          if (area > largest)
          {
            largest = area;
            anchor = (u + v + w) / 3.0;
          }
        });
      }
    }
    else if (!stylist.m_lineRules.empty())
    {
      auto const & line = ft.GetPoints(zoom);
      double longest = 0;
      for (size_t i = 1; i < line.size(); ++i)
      {
        auto const a = local(line[i - 1]);
        auto const b = local(line[i]);
        if (!rect.IsIntersect(m2::RectD(a, b)))
          continue;
        for (auto const * stroke : stylist.m_lineRules)
        {
          if (stroke->width <= 0)
            continue;
          int const ink = (std::clamp(Rounded(stroke->width), 1, 24) << 24) | (stroke->color & 0xffffff);
          shapes.push_back({stroke->priority, ink, pack(a), pack(b), 0, (a - b).SquaredLength()});
        }
        auto const length = (a - b).SquaredLength();
        if (length > longest && rect.IsPointInside((a + b) / 2.0))
        {
          anchor = (a + b) / 2.0;
          longest = length;
        }
      }
    }
    auto const & name = stylist.m_captionDescriptor.GetMainText();
    if (anchor && rect.IsPointInside(*anchor) && !name.empty() && name.size() <= 38 && names.size() < 32)
      names.emplace(name, pack(*anchor));
  }, bounds, zoom);
  std::ranges::sort(shapes, [](Shape const & a, Shape const & b)
  { return std::pair(a.m_ink >> 24 != 0, a.m_priority) < std::pair(b.m_ink >> 24 != 0, b.m_priority); });
  Packet values;
  values.reserve((shapes.size() + names.size()) * 4);
  for (auto const & shape : shapes)
    values.insert(values.end(), {shape.m_ink, shape.m_a, shape.m_b, shape.m_c});
  // Spread strings across small messages. The SDK serializes text as UTF-8.
  for (auto const & [name, position] : names)
    values.insert(values.end(), {-1, position, name, 0});
  int const bg = drule::GetRules(style).GetBgColor(zoom) & 0xffffff;
  // Stay below the 32 KiB limit for a single Connect IQ storage value.
  constexpr int kMapChunk = 80;
  constexpr int kPage = 24 * kMapChunk;
  int const pages = std::max(1, (int(values.size()) + kPage - 1) / kPage);
  Packets packets;
  // Publish a complete, single-message preview at the same key. The watch
  // can display it while it assembles the high-detail replacement.
  if (tile.m_x == 0 && tile.m_y == 0 && values.size() > kMapChunk && !shapes.empty())
  {
    Packet preview{int(MapChunk), session, 0, 1, tile.m_span, 0, 0, 0, 1, bg, int(MapStyleIsDark(style)), -1, total};
    for (bool lines : {false, true})
    {
      std::vector<Shape const *> candidates;
      for (auto const & shape : shapes)
        if ((shape.m_ink >> 24 != 0) == lines)
          candidates.push_back(&shape);
      size_t const keep = std::min<size_t>(candidates.size(), lines ? 12 : 8);
      std::partial_sort(candidates.begin(), candidates.begin() + keep, candidates.end(),
                        [](auto a, auto b) { return a->m_size > b->m_size; });
      candidates.resize(keep);
      std::ranges::sort(candidates);
      for (auto const * shape : candidates)
        preview.insert(preview.end(), {shape->m_ink, shape->m_a, shape->m_b, shape->m_c});
    }
    packets.push_back(std::move(preview));
  }
  for (int page = 0; page < pages; ++page)
  {
    int const size = std::min(kPage, int(values.size()) - page * kPage);
    int const numeric = std::clamp(int(shapes.size()) * 4 - page * kPage, 0, size);
    int const geometryChunks = (numeric + kMapChunk - 1) / kMapChunk;
    constexpr int kLabelChunk = 24;
    int const chunks = std::max(1, geometryChunks + (size - numeric + kLabelChunk - 1) / kLabelChunk);
    for (int i = 0; i < chunks; ++i)
    {
      Packet packet{
          4,       session, i, chunks, tile.m_span, tile.m_x, tile.m_y, page, pages, bg, int(MapStyleIsDark(style)),
          ordinal, total};
      bool const geometry = i < geometryChunks;
      int const first = geometry ? i * kMapChunk : numeric + (i - geometryChunks) * kLabelChunk;
      int const count = geometry ? std::min(kMapChunk, numeric - first) : std::min(kLabelChunk, size - first);
      auto const start = values.begin() + page * kPage + first;
      packet.insert(packet.end(), start, start + count);
      packets.push_back(std::move(packet));
    }
  }
  return packets;
}
}  // namespace garmin
