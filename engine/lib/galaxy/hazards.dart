import 'package:crawlspace_engine/fugue_engine.dart';
import '../color.dart';
import 'geometry/grid.dart';
import 'geometry/impulse.dart';
import '../ship/ship.dart';
import '../ship/systems/weapons.dart';
import 'geometry/location.dart';
import 'geometry/object.dart';

enum HazardType {
  nebula("Nebula","Neb","~",[Domain.system],GameColors.purple),
  ion("Ion Storm","Ion","#",[Domain.system,Domain.impulse],GameColors.coral),
  roid("Asteroids","Roid","+",[Domain.system,Domain.impulse],GameColors.gray),
  gamma("Gamma Radiation","Rad","%",[Domain.impulse],GameColors.orange),
  wake("Relativistic Wake Turbulence","Turb","^",[Domain.impulse],GameColors.green);
  final String name;
  final String shortName;
  final String glyph;
  final List<Domain> domains;
  final GameColor color;
  const HazardType(this.name,this.shortName,this.glyph,this.domains,this.color);

}

class HazardEntity<T extends SpaceLocation> extends MassiveObject<T> {
  HazardType hazardType;
  double intensity;
  HazardEntity(this.hazardType, this.intensity) : super(hazardType.name);

  String? effectPerTurn(Ship ship, int turns, FugueEngine fm) {
    final cell = ship.loc.cell;
    if (fm.effectRnd.nextDouble() < (cell.hazards(fm.galaxy).  [this] ?? 0)) {
      if (this == HazardType.ion) {
        final system = ship.systemControl.getInstalledSystems().elementAt(
            fm.effectRnd.nextInt(ship.systemControl.getInstalledSystems().length));
        final dmg = (fm.effectRnd.nextDouble() * (cell is ImpulseCell ? .025 : .01)) * turns;
        system.takeDamage(dmg);
        return "${ship.name} takes ${(dmg * 100).round()}% ion damage to ${system.name}...";
      }
      if (this == HazardType.roid) { //TODO remove
        final dmg = fm.effectRnd.nextInt(cell is ImpulseCell ? 10 : 40) * turns;
        fm.combatController.damage(ship, dmg, DamageType.kinetic, details: "(asteroid)");
      }
    }
    return null;
  }

}

