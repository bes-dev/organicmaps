#pragma once

#import <Foundation/Foundation.h>

#include "garmin/bridge/map.hpp"

namespace garmin
{
inline bool NeedsRoute(NSArray * hello, int session, bool sent)
{
  return session != 0 && ![hello[1] isEqual:@(session)] && ![hello[3] isEqual:@(session)] &&
         (sent || [hello[2] isEqual:@(session)]);
}

inline NSArray * ToArray(Packet const & message)
{
  NSMutableArray * packet = [NSMutableArray arrayWithCapacity:message.size()];
  for (auto const & word : message)
    if (auto const * number = std::get_if<int>(&word))
      [packet addObject:@(*number)];
    else
      [packet addObject:@(std::get<std::string>(word).c_str())];
  return packet;
}

inline NSArray * ToArrays(Packets const & messages)
{
  NSMutableArray * result = [NSMutableArray arrayWithCapacity:messages.size()];
  for (auto const & message : messages)
    [result addObject:ToArray(message)];
  return result;
}

inline NSArray * PackTile(DataSource const & source, Tile const & tile, Projection const & project, MapStyle style,
                          int8_t language, int session, int ordinal, int total)
{
  return ToArrays(TilePackets(source, tile, project, style, language, session, ordinal, total));
}

}  // namespace garmin
