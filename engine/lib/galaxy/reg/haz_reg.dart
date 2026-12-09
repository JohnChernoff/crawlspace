import 'package:collection/collection.dart';
import 'package:crawlspace_engine/galaxy/reg/reg.dart';
import '../galaxy.dart';
import '../geometry/location.dart';
import '../hazards.dart';
import '../system.dart';

class HazRegistry<T extends HazardEntity<L>, L extends SpaceLocation> extends OmniRegistry<T,L> {
  MapEntry<L, T> nearestItem(System sys, Galaxy galaxy) {
    final entry = all
        .sorted((a, b) => galaxy.topo
        .distance(a.value.system, sys)
        .compareTo(galaxy.topo.distance(b.value.system, sys)))
        .first;
    return MapEntry(entry.value, entry.key);
  }

  HazardEntity? byType(SpaceLocation loc, HazardType type) => byLoc(loc).singleWhereOrNull((h) => h.hazardType == type);
}