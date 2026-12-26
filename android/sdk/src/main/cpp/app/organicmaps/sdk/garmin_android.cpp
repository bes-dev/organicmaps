#include "app/organicmaps/sdk/Framework.hpp"
#include "app/organicmaps/sdk/core/jni_helper.hpp"

#include "map.hpp"
#include "platform/platform.hpp"

#include <memory>
#include <string>
#include <vector>

namespace garmin::android
{
namespace
{
jobjectArray ToArray(JNIEnv * env, Packet const & data)
{
  static jclass const object = jni::GetGlobalClassRef(env, "java/lang/Object");
  static jclass const integer = jni::GetGlobalClassRef(env, "java/lang/Integer");
  static jmethodID const valueOf = env->GetStaticMethodID(integer, "valueOf", "(I)Ljava/lang/Integer;");
  auto result = env->NewObjectArray(static_cast<jsize>(data.size()), object, nullptr);
  for (size_t i = 0; i < data.size(); ++i)
  {
    auto const * value = std::get_if<int>(&data[i]);
    jobject const item = value ? env->CallStaticObjectMethod(integer, valueOf, *value)
                               : jni::ToJavaStringWithSupplementalCharsFix(env, std::get<std::string>(data[i]));
    env->SetObjectArrayElement(result, static_cast<jsize>(i), item);
    env->DeleteLocalRef(item);
  }
  return result;
}

jobjectArray ToArrays(JNIEnv * env, Packets const & packets)
{
  jni::TScopedLocalClassRef row(env, env->FindClass("[Ljava/lang/Object;"));
  auto result = env->NewObjectArray(static_cast<jsize>(packets.size()), row, nullptr);
  for (size_t i = 0; i < packets.size(); ++i)
  {
    auto const packet = ToArray(env, packets[i]);
    env->SetObjectArrayElement(result, static_cast<jsize>(i), packet);
    env->DeleteLocalRef(packet);
  }
  return result;
}

void Prepare(std::shared_ptr<Snapshot const> const & snapshot, int session, bool detailed, MapStyle style,
             int8_t language, std::shared_ptr<jobject> const & callback)
{
  Projection const project(snapshot->m_points.front());
  auto const tiles = detailed ? Cover(snapshot->m_points, project) : std::vector<Tile>{};
  auto packets = snapshot->Encode(session, int(tiles.size()));
  if (!packets.empty() && detailed)
  {
    // Local work descriptors never go on the wire. Prepare only the next tile requested by the sender.
    for (size_t i = 0; i < tiles.size(); ++i)
    {
      auto const & t = tiles[i];
      packets.push_back({0, session, t.m_span, t.m_zoom, t.m_x, t.m_y, project.m_lat, project.m_lon, project.m_scale,
                         int(style), int(language), int(i), int(tiles.size())});
    }
  }
  JNIEnv * env = jni::GetEnv();
  jni::TScopedLocalObjectArrayRef data(env, ToArrays(env, packets));
  env->CallVoidMethod(*callback, jni::GetMethodID(env, *callback, "onReady", "([[Ljava/lang/Object;)V"), data.get());
}
}  // namespace

extern "C"
{
JNIEXPORT jboolean JNICALL Java_app_organicmaps_sdk_garmin_GarminNative_plan(JNIEnv *, jclass, jint session,
                                                                             jboolean map, jobject listener)
{
  auto const & manager = frm()->GetRoutingManager();
  if (!manager.IsRouteValid() || manager.GetRoutePolyline().GetPoints().size() < 2)
    return false;
  auto const elevation = manager.GetRouteElevationData();
  auto const snapshot = std::make_shared<Snapshot>(*manager.RoutingSession().GetRoute(),
                                                   elevation ? Rounded(elevation->m_statistics.m_ascent) : -1,
                                                   elevation ? Rounded(elevation->m_statistics.m_descent) : -1);
  auto const style = frm()->GetMapStyle();
  auto const language = StringUtf8Multilang::GetLangIndex(Framework::GetMapLanguageCode());
  GetPlatform().RunTask(Platform::Thread::Background,
                        [snapshot, session, map, style, language, callback = jni::make_global_ref_safe(listener)]
  { Prepare(snapshot, session, map, style, language, callback); });
  return true;
}

JNIEXPORT jobjectArray JNICALL Java_app_organicmaps_sdk_garmin_GarminNative_tile(JNIEnv * env, jclass,
                                                                                 jintArray descriptor)
{
  jint d[13];
  env->GetIntArrayRegion(descriptor, 0, 13, d);
  auto const packets = TilePackets(frm()->GetDataSource(), {d[2], d[3], d[4], d[5]}, Projection(d[6], d[7], d[8]),
                                   static_cast<MapStyle>(d[9]), static_cast<int8_t>(d[10]), d[1], d[11], d[12]);
  return ToArrays(env, packets);
}

JNIEXPORT jobjectArray JNICALL Java_app_organicmaps_sdk_garmin_GarminNative_guidance(JNIEnv * env, jclass, jint session,
                                                                                     jintArray options, jdouble speed,
                                                                                     jint timestamp, jboolean preview,
                                                                                     jint altitude, jint sequence)
{
  auto const & manager = frm()->GetRoutingManager();
  if (!manager.IsRouteValid() || !manager.IsRoutingFollowing())
    return nullptr;
  routing::FollowingInfo info;
  manager.GetRouteFollowingInfo(info);
  if (!info.IsValid())
    return nullptr;
  jint settings[14];
  env->GetIntArrayRegion(options, 0, 14, settings);
  CueSettings const prefs{
      settings[3], settings[4], settings[12], settings[13], (settings[5] & 16) != 0, (settings[5] & 64) != 0};
  auto const cue = CurrentCue(*manager.RoutingSession().GetRoute(), info.m_distToTurn.IsValid(), speed, prefs);
  return ToArray(env, cue.Encode(session, timestamp, preview, altitude, speed, sequence));
}
}
}  // namespace garmin::android
