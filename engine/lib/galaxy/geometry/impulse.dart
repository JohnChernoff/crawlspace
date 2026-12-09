import 'dart:math';
import 'package:crawlspace_engine/controllers/combat_controller.dart';
import 'package:crawlspace_engine/galaxy/galaxy.dart';
import 'package:crawlspace_engine/galaxy/geometry/coord_3d.dart';
import 'package:crawlspace_engine/galaxy/geometry/location.dart';
import 'package:crawlspace_engine/galaxy/geometry/orbital.dart';
import 'package:crawlspace_engine/galaxy/geometry/sector.dart';
import 'package:crawlspace_engine/ship/ship.dart';
import '../../controllers/scanner_controller.dart';
import '../beacon.dart';
import '../planet.dart';
import '../star.dart';
import 'grid.dart';
import '../hazards.dart';
import '../../item.dart';
import 'object.dart';

typedef OrbitalMap = MappedGrid<OrbitalCell>;

class ImpulseCell extends GridCell {
  final ImpulseLocation loc;
  SectorCell sector;
  Asteroid? asteroid;

  @override
  List<Planet> planets(Galaxy g) => g.planets.inImpulse(loc).toList();
  @override
  List<Star> stars(Galaxy g) => g.stars.inImpulse(loc).toList();
  @override
  List<GravBuoy> buoys(Galaxy g) => g.buoys.inImpulse(loc).toList();
  @override
  List<Ship> ships(Galaxy g) => g.ships.atLocation(loc).toList();
  @override
  List<Item> items(Galaxy g) => g.items.inImpulse(loc).toList();
  @override
  List<HazardEntity> hazards(Galaxy g) => g.hazards.inImpulse(loc).toList();

  Planet? getPlanet(Galaxy g) => g.planets.singleAtImpulse(loc);
  bool hasPlanet(Galaxy g) => getPlanet(g) != null;
  Star? getStar(Galaxy g) => g.stars.singleAtImpulse(loc);
  bool hasStar(Galaxy g) => getStar(g) != null;
  Beacon? getBeacon(Galaxy g) => g.beacons.singleAtImpulse(loc);
  bool hasBeacon(Galaxy g) => getBeacon(g) != null;

  Set<ImpulseSlug> slugs(Galaxy g) => g.slugs.inImpulse(loc);

  @override
  OrbitalMap get map => loc.system.orbitalCache.putIfAbsent(coord,
          () => loc.system.generateOrbitalMap(this,Random(sector.impulseSeed))); //orbitalSeed?

  ImpulseCell(
      this.sector, {
        required super.coord,
        this.asteroid
      }) : loc = ImpulseLocation(sector.system, sector.coord, coord);

  void hodgeTick(HazardType haz, Galaxy g, Random rnd, {jitter = .1}) {
    final parentMap = sector.map;
    final Map<Coord3D,double> tmpCells = {};
    for (final entry in parentMap.values) {
      int count = parentMap.getAdjacentCells(entry).where((n) => n.hasHaz(haz, g)).length;
      final h = entry.getHaz(haz, g);
      if (h != null) {
        if (count > 3 && count < 6) tmpCells[entry.coord] = h.intensity;
        else tmpCells[entry.coord] = 0;
      } else {
        if (count == 5 || (count == 0 && rnd.nextDouble() < jitter)) tmpCells[entry.coord] = rnd.nextDouble();
        else tmpCells[entry.coord] = 0;
      }
    }
    for (final entry in parentMap.values) {
      final h = entry.getHaz(haz, g); if (h != null) {
        h.intensity = tmpCells[entry.coord] ?? 0;
      }
    }
  }

  @override
  bool scannable(ScannerMode mode, Galaxy g) {
    if (mode == ScannerMode.all) return true;
    if (mode.scaningShips && g.ships.atCell(this).isNotEmpty) return true;
    if (mode.scaningStars && hasStar(g)) return true;
    if (mode.scaningPlanets && hasPlanet(g)) return true;
    if (mode.scaningNeb && hasHaz(HazardType.nebula,g)) return true;
    if (mode.scaningIons && hasHaz(HazardType.ion,g)) return true;
    if (mode.scaningRoids && asteroid != null) return true;
    if (mode.scaningItems && g.items.byLoc(loc).isNotEmpty) return true;
    if (mode.scaningSlugs && slugs(g).isNotEmpty) return true;
    if (mode.scaningBeacons && hasBeacon(g)) return true;
    return false;
  }

  @override
  bool isEmpty(Galaxy g, {countPlayer = true}) {
    final ships = g.ships.atCell(this);
    if (ships.isNotEmpty && (countPlayer || ships.any((s) => s.npc))) return false;
    if (hasPlanet(g)) return false;
    if (hasStar(g)) return false;
    if (hazLevel(g) > 0) return false;
    if (g.items.byLoc(loc).isNotEmpty) return false;
    if (asteroid != null) return false;
    if (slugs(g).isNotEmpty) return false;
    if (hasBeacon(g)) return false;
    return true;
  }

  @override
  String toScannerString(Galaxy g, {verbose = false}) {
    StringBuffer sb = StringBuffer(super.toScannerString(g, verbose: verbose));
    Planet? planet = getPlanet(g);
    if (planet != null) sb.write(verbose ? planet.shortString() : planet.name);
    Star? star = getStar(g);
    if (star != null) sb.write(verbose ? star.stellarClass : star.name);
    final beacon = g.beacons.singleAtImpulse(loc);
    if (beacon != null) sb.write("Beacon: ${beacon.number}");
    for (final slug in slugs(g)) sb.write("$slug ");
    return sb.toString();
  }

}

class EmptyOrbital extends OrbitalMap {
  static final instance = EmptyOrbital._();
  EmptyOrbital._() : super(GridDim(0, 0, 0), const {});
}
