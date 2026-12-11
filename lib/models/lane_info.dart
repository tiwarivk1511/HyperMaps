enum LaneType {
  leftOnly,
  leftStraight,
  straightOnly,
  rightStraight,
  rightOnly,
  busLane,
  reversibleLane, // Tidal lane (潮汐车道)
  uTurn,
}

class LaneInfo {
  final int laneIndex;
  final LaneType type;
  final bool isRecommended;
  final bool isBusOnly;
  final bool isTidal;
  final String label;

  const LaneInfo({
    required this.laneIndex,
    required this.type,
    required this.isRecommended,
    this.isBusOnly = false,
    this.isTidal = false,
    required this.label,
  });
}

enum JunctionDiagramType {
  multiLaneSplit,
  tunnelEntrance,
  elevatedRampLeft,
  elevatedRampRight,
  crossIntersection,
  tJunction,
  roundabout,
}

class JunctionLaneGuidance {
  final String junctionId;
  final String junctionTitle;
  final String instruction;
  final int distanceToManeuverMeters;
  final JunctionDiagramType diagramType;
  final List<LaneInfo> lanes;

  const JunctionLaneGuidance({
    required this.junctionId,
    this.junctionTitle = "Major Junction",
    required this.instruction,
    required this.distanceToManeuverMeters,
    this.diagramType = JunctionDiagramType.crossIntersection,
    required this.lanes,
  });
}
