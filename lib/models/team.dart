class Team {
  static const int minPlayers = 3;
  static const int maxPlayers = 12;

  final String id;
  String name;
  List<String> playerIds;

  Team({required this.id, required this.name, required this.playerIds});

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'playerIds': playerIds,
  };

  factory Team.fromJson(Map<String, dynamic> j) => Team(
    id: j['id'] as String,
    name: j['name'] as String,
    playerIds: List<String>.from(j['playerIds'] as List),
  );
}
