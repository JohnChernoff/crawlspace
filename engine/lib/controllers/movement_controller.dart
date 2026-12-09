import 'dart:async';
import 'dart:math';
import 'package:crawlspace_engine/controllers/xeno_controller.dart';
import '../fugue_engine.dart';
import '../galaxy/geometry/coord_3d.dart';
import '../galaxy/geometry/grid.dart';
import '../galaxy/geometry/location.dart';
import '../rng/rng.dart';
import '../ship/nav/move_ctx.dart';
import '../ship/nav/nav.dart';
import '../ship/ship.dart';
import '../ship/systems/engines.dart';
import 'fugue_controller.dart';
import 'layer_transit_controller.dart';
import 'pilot_controller.dart';

class MoveResult {
  final MoveResultType resultType;
  final MovementPreview? preview;
  const MoveResult(this.preview,this.resultType);
  @override
  String toString() =>
      "[Result Type: ${resultType.name}\n, $preview]";

}

enum MoveResultType {
  moved,
  impCollision,
  impEnter,
  noEngine,
  inactiveEngine,
  outOfEnergy,
  badDestination,
  unsafeDestination,
  heldPosition,
  rejected,
  mapDoink,
  error;
  bool get moving => this == moved || this == unsafeDestination;
}

enum BoundaryResult {
  none,
  clamped,
}

class MovementPreview {
  final GridCell? desiredCell;
  final GridCell? actualCell;
  final int auts;
  final double energyRequired;
  final bool engineFail;
  final bool energyFail;
  final double? emergencyDecel;
  final NavState newState;
  final BoundaryResult doinked;

  const MovementPreview({
    this.desiredCell,
    this.actualCell,
    this.auts = 1,
    this.energyRequired = 0,
    this.engineFail = false,
    this.energyFail = false,
    this.emergencyDecel,
    this.doinked = BoundaryResult.none,
    required this.newState,
  });

  String dump(Ship ship) =>
    "${ship.name}, aut: ${auts}, loc: ${ship.loc.cell.coord}, energy: $energyRequired}";

  @override
  String toString() =>
      "Desired Cell Coord: ${desiredCell?.coord}\n"
      "Actual Cell Coord: ${actualCell?.coord}\n"
      "Auts: ${auts}\n"
      "Energy Required: ${energyRequired}\n"
      "Engine Fail: ${engineFail}\n"
      "Emergency Stop: ${emergencyDecel}\n"
      "Nav State: ${newState.pos},${newState.vel}\n"
      "Doinked: ${doinked.name}\n";
}

class MovementController extends FugueController {
  bool npcFreeMovement = true;

  MovementController(super.fm);

  void setThrottle(ThrottleMode mode, Ship ship) {
    ship.nav.throttle = mode;
    fm.msg("Throttle: $mode");
    fm.update();
  }

  Future<SpaceLocation?> acquireTarget(Coord3D v) {
    final loc = fm.player.loc;
    final c = loc.cell.coord.add(v);
    if (!loc.map.containsCoord(c)) return Future.value(null);
    fm.player.targetLoc = loc.withCell(loc.map[c]!);
    fm.setInputMode(InputMode.movementTarget);
    fm.msg("Select movement target (arrows to adjust, Enter to confirm)");
    targetCompleter = Completer();
    return targetCompleter!.future;
  }

  void vectorTarget(Coord3D v) {
    final loc = fm.player.targetLoc;
    if (loc == null) return;
    final c = loc.cell.coord.add(v);
    if (loc.map.containsCoord(c)) {
      fm.player.targetLoc = loc.withCell(loc.map[c]!);
      fm.update();
    }
  }

  void handleMove(Ship ship, Coord3D vec) {
    if (fm.inputMode == InputMode.main) {
      if (ship.nav.effectiveNewt) {
        if (ship.nav.autoPilotMode == AutoPilotMode.enhanced) {
          acquireTarget(vec).then((loc) {
            if (loc != null) {
              ship.nav.autoPilot.heading = loc;
              glog("Engine: ${ship.systemControl.engine?.name}");
              glog("Current Loc: ${ship.loc.cell.coord} , New Heading: ${loc.cell.coord}");
              glog("Mass: ${ship.currentMass}, ""Vol: ${ship.volume}, Thrust: ${ship.systemControl.engine?.thrust}, Throttle: ${ship.nav.throttle}");
              // Don't call moveShip directly — set the heading and hand off to the turn engine.  tick() will call cruise()/moveShip when it runs.
              loiter(ship);
            }
          });
        } else {
          manualThrust(ship, direction: vec);
        }
      } else {
        final r = vectorShip(ship,vec);
        if (r?.preview?.energyFail ?? false) {
          final e = ship.ticker.tick().energy;
          if (e > 0) {
            final auts = (r!.preview!.energyRequired / e).ceil();
            if (auts < 100) {
              fm.msg("Waiting $auts turns to replenish energy: ${ship.status.displayEnergy(r.preview!.energyRequired)}",level: DebugLevel.Info);
              loiter(ship,auts: auts.ceil()); //handleMove(ship, vec);
            }
          }
        }
      }
    }
    else if (fm.inputMode.targeting) {
      vectorTarget(vec);
    }
  }

  void moveNPC(Ship ship) {
    if (ship.npc) {
      final MoveResult? result;
      if (ship.nav.currentPath.isNotEmpty) {
        final newLoc = ship.nav.currentPath.removeAt(0).loc;
        //print("${ship.loc.cell.coord} -> ${newLoc.cell.coord}");
        result = moveShip(ship, newLoc);
        //print("${ship.name} moved, $result, tick: ${fm.auTick}");
      } else {
        result = vectorShip(ship, Rng.rndUnitVector(fm.aiRnd));
        if (result != null) {
          glog("Moving: ${ship.name}, Tick: ${fm.auTick}, Result: ${result.resultType.moving}",level: DebugLevel.Fine);
        } else {
          glog("Doink: ${ship.name}",level: DebugLevel.Fine);
        }
      }
      fm.pilotController.action(ship.pilot, ActionType.movement, actionAuts: result?.preview?.auts ?? 1);
    }
  }

  MoveResult? vectorShip(Ship ship, Coord3D v, {noHaz = true}) { //normalize v?
    final loc = ship.loc.map[ship.loc.cell.coord.add(v)]?.loc;
    return (loc != null && (!noHaz || loc.cell.hazLevel == 0)) ? moveShip(ship, loc) : null;
  }

  MoveResult moveShip(Ship ship, SpaceLocation desiredLocation, {
    ThrottleMode? throttleOverride, Vec3? preGravVel, bool drift = false}) {
    final ctx = MoveContext.fromShip(ship,
      throttleOverride: throttleOverride,
      preGravVel: preGravVel,
      drift: drift,
    );
    final report = reportMove(ship, desiredLocation, ctx: ctx);
    final newLoc = report.preview?.actualCell?.loc;
    if (newLoc != null && ship.loc != newLoc) {
      glog("Moving ship: ${report.preview?.dump(ship)}, tick: ${fm.auTick}",level: DebugLevel.Debug);
      ship.move(newLoc, fm);
      if (!ship.nav.effectiveNewt) { //print("Ergh: ${ report.preview?.auts}");
        if (ship.npc && ship.loc == fm.playerShip?.loc && ship.pilot.hostile) {
          fm.layerTransitController.changeDomain(fm.playerShip!,DomainDir.down, interdiction: true);
        } else {
          fm.pilotController.action(ship.pilot, ActionType.movement, actionAuts: report.preview?.auts ?? 1);
        }
      }
    } else { //does not call pilotController.action because newtonian movement relies on ship.tick
      if (!ship.nav.moving) {
        ship.nav.autoStop = false; //print("Handbrake off");
      }
      if (report.resultType == MoveResultType.mapDoink) {
        fm.msg("Doink!");
      }
    }
    return report;
  }

  MoveResult reportMove(Ship ship, SpaceLocation? desiredLocation, {
    required MoveContext ctx,
    bool ignoreEngineFail = false,
  }) {
    if (desiredLocation == null)
      return MoveResult(null, MoveResultType.badDestination);

   final preview = finalizePreview(ship, desiredLocation, ctx: ctx, ignoreEngineFail: ignoreEngineFail);

    ship.nav.setVelocity(
        preview.newState.vel.x,
        preview.newState.vel.y,
        preview.newState.vel.z);
    ship.nav.pos = preview.newState.pos;

    final bool arrived = preview.actualCell == desiredLocation.cell;
    if (arrived && ctx.throttle == ThrottleMode.stop && !preview.engineFail) {
      if (ship.playship) fm.msg("Arrived..."); //ship.nav.resetMotionState();
    }

    if (preview.doinked == BoundaryResult.clamped) {
      return MoveResult(preview, MoveResultType.mapDoink);
    }

    final newCell = preview.actualCell;
    if (newCell == null) return MoveResult(preview,MoveResultType.error);

    if (ship.loc.domain == Domain.impulse) {
      final ships = fm.galaxy.ships.atCell(newCell);
      if (ship.loc.cell != newCell && ships.isNotEmpty) {
        return MoveResult(preview,MoveResultType.impCollision); //TODO: fix
      }
      if (ship.pilot.safeMovement &&
          newCell.hazards(fm.galaxy).any((e) =>
          !ship.pilot.safeList.contains(e.hazardType) && e.intensity > 0)) {
        return MoveResult(preview,MoveResultType.unsafeDestination);
      }
    } else if (ship.loc.domain == Domain.system) {
      final playerEncounter =
          (ship.playship && fm.galaxy.ships.atCell(newCell).any((s) => s.npc)) ||
              (ship.npc && fm.galaxy.ships.atCell(newCell).contains(fm.playerShip));
      if (playerEncounter) {
        if (ship.npc && fm.playerShip!.activeEffect(ShipEffect.folding)) {
          return MoveResult(preview, MoveResultType.rejected);
        }
        return MoveResult(preview, MoveResultType.impEnter);
      }
    }
    if (newCell != ship.loc.cell) {
      return MoveResult(preview,MoveResultType.moved);
    }
    return MoveResult(preview, MoveResultType.heldPosition);
  }

  MovementPreview finalizePreview(Ship ship, SpaceLocation desiredLocation, {
    required MoveContext ctx, bool ignoreEngineFail = false}) {
    var preview = ctx.newtonian
        ? ship.nav.movePreviewer.previewFixedStep(
        state: NavState.fromShip(ship),
        ctx: ctx,
        desiredCell: desiredLocation.cell)
        : ship.nav.movePreviewer.moveUntilNextCell(
        desiredLocation.cell,
        ctx: ctx);

    glog("Tick: ${fm.auTick}, Energy: ${ship.systemControl.getCurrentEnergy()} ${preview.energyRequired}",level: DebugLevel.Fine);
    if (ctx.newtonian && (!ship.npc || !npcFreeMovement)) {
      final double available = ship.systemControl.getCurrentEnergy();
      if (available <= 0 && !ignoreEngineFail) {
        // Completely out of energy — coast as pure drift, engine flagged as failed.
        // In stop mode this means the ship can no longer brake; it will overshoot.
        preview = ship.nav.movePreviewer.previewFixedStep(
            state: NavState.fromShip(ship),
            ctx: ctx.withoutEngine(),
            desiredCell: desiredLocation.cell);
        if (ctx.throttle == ThrottleMode.stop) {
          fm.msg("Warning: out of energy, cannot complete braking burn!");
        }
      } else if (available < preview.energyRequired && preview.energyRequired > 0 && !ignoreEngineFail) {
        // Partial energy — scale thrust proportionally, cost is exactly what's available.
        final double thrustFraction = available / preview.energyRequired;
        preview = ship.nav.movePreviewer.previewFixedStep(
            state: NavState.fromShip(ship),
            ctx: ctx.copyWith(thrustFraction: thrustFraction),
            desiredCell: desiredLocation.cell);
        ship.systemControl.burnEnergy(available);
      } else {
        ship.systemControl.burnEnergy(preview.energyRequired);
      }
    } else if (!ship.npc || !npcFreeMovement) {
      // Non-Newtonian: binary — either afford it or stay put.
      if (!ship.systemControl.burnEnergy(preview.energyRequired)) {
        fm.msg("Insufficient energy: ${preview.energyRequired.round()} required");
        preview = MovementPreview(
            desiredCell: desiredLocation.cell,
            actualCell: ship.loc.cell,
            energyRequired: preview.energyRequired,
            newState: NavState.fromShip(ship),
            energyFail: true,
            auts: 0
        );
      }
    } else { // NPC free movement — burn what we can, don't penalise.
      //print("NPC movement");
      ship.systemControl.burnEnergy(preview.energyRequired);
    }
    return preview;
  }

  void loiter(Ship? ship, {int? auts}) {
    if (ship != null) fm.pilotController.action(ship.pilot, ActionType.movement, actionAuts: auts ?? (ship.nav.moving
        ? 100
        : ship.inCombat(fm.galaxy) ? 1 : 10));
  }

  void manualThrust(Ship ship, {Coord3D? direction, awaitNextCell = true}) {
    final engine = ship.systemControl.engine;
    final thrust = engine?.thrust ?? 0;
    final accel = ship.nav.forwardAccel(thrust);
    final dir = direction != null
        ? ship.nav.effectiveThrustVector(direction)
        : ship.nav.vel;

    if (ship.shipClass.engineArch == EngineArch.center) {
      final thrustVec = dir * accel;
      final energyCost = ship.nav.thrustEnergyCost(engine, thrustVec.mag);

      if (!ship.systemControl.burnEnergy(energyCost)) {
        fm.msg("Insufficient energy for thrust");
        return;
      }

      ship.nav.applyForce(thrustVec);
      //fm.pilotController.action(ship.pilot, ActionType.movement, actionAuts: 10);
    } else {
      final targetFacing = direction != null ? _dirToFacing(direction) : ship.nav.facing;
      final thrustVec = dir * accel;
      ship.nav.targetFacing = targetFacing;
      ship.nav.pendingThrust = thrustVec;
    }

    if (awaitNextCell) loiter(ship);
  }

  void fullStop(Ship ship, {awaitNextCell = true}) {
    ship.nav.autoStop = true;
    if (awaitNextCell) loiter(ship, auts: 10);
  }

  double _dirToFacing(Coord3D dir) {
    // convert grid direction to degrees
    // matches _facingToVec: 0 = up = positive y, 90 = right = positive x
    return (atan2(dir.x.toDouble(), dir.y.toDouble()) * 180 / pi) % 360;
  }
}
