import 'package:crawlspace_engine/controllers/scanner_controller.dart';
import 'package:crawlspace_engine/galaxy/galaxy.dart';
import 'package:crawlspace_engine/galaxy/geometry/impulse.dart';
import 'package:crawlspace_engine/galaxy/geometry/location.dart';
import 'package:crawlspace_engine/galaxy/planet.dart';
import 'package:crawlspace_engine/galaxy/star.dart';
import '../../item.dart';
import '../../ship/ship.dart';
import '../hazards.dart';
import 'grid.dart';
import 'object.dart';

typedef SubOrbitalMap = MappedGrid<OrbitalCell>;

class OrbitalCell extends GridCell {
  final OrbitalLocation loc;
  SubOrbitalMap map;
  //planet is always at center
  Planet? planet(Galaxy g) => (this == loc.map.centerCell) ? impulseCell.getPlanet(g) : null;
  ImpulseCell impulseCell;
  @override
  List<Ship> ships(Galaxy g) => g.ships.atLocation(loc).toList();
  @override
  List<Item> items(Galaxy g) {
    final item = g.items.singleByLoc(loc);
    return [if (item != null) item];
  }
  @override
  List<HazardEntity> hazards(Galaxy g) => [];

  OrbitalCell(
      this.impulseCell, {
        required super.coord,
      }) : map = EmptySubOrbital.instance, loc = OrbitalLocation(
        impulseCell.sector.system,
        impulseCell.sector.coord,
        impulseCell.coord,
        coord);

  @override
  bool isEmpty(Galaxy g, {countPlayer = true}) {
    return planet(g) == null;
  }

  @override
  List<Planet> planets(Galaxy g) => planet(g) != null ? [planet(g)!] : [];

  @override
  bool scannable(ScannerMode mode, Galaxy g) => true;

  @override
  List<Star> stars(Galaxy g) => [];
  @override
  List<GravBuoy> buoys(Galaxy g) => [];

}

class EmptySubOrbital extends SubOrbitalMap {
  static final instance = EmptySubOrbital._();
  EmptySubOrbital._() : super(GridDim(0, 0, 0), const {});
}