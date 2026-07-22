class Household {
  final String id;
  final String name;
  final String address;
  final String ownerId;

  const Household({
    required this.id,
    required this.name,
    required this.address,
    required this.ownerId,
  });

  Household copyWith({
    String? id,
    String? name,
    String? address,
    String? ownerId,
  }) {
    return Household(
      id: id ?? this.id,
      name: name ?? this.name,
      address: address ?? this.address,
      ownerId: ownerId ?? this.ownerId,
    );
  }
}
