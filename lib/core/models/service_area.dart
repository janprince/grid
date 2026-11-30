/// A place GRID serves: a named neighbourhood with a centre and a radius.
class ServiceArea {
  const ServiceArea({
    required this.id,
    required this.name,
    required this.region,
    required this.latitude,
    required this.longitude,
    required this.radiusKm,
  });

  factory ServiceArea.fromJson(Map<String, dynamic> json) => ServiceArea(
    id: json['id'] as String,
    name: json['name'] as String,
    region: json['region'] as String,
    latitude: (json['latitude'] as num).toDouble(),
    longitude: (json['longitude'] as num).toDouble(),
    radiusKm: (json['radiusKm'] as num).toDouble(),
  );

  final String id;
  final String name;
  final String region;
  final double latitude;
  final double longitude;
  final double radiusKm;

  /// The city to suggest for a home in this area.
  String get city => switch (name) {
    'Tema' => 'Tema',
    'Kasoa' => 'Kasoa',
    _ => switch (region) {
      'Greater Accra' => 'Accra',
      'Ashanti' => 'Kumasi',
      'Western' => 'Takoradi',
      'Central' => 'Cape Coast',
      'Eastern' => 'Koforidua',
      'Northern' => 'Tamale',
      _ => '',
    },
  };
}

/// Where a phone's location falls: the area GRID serves there, if any.
class AreaMatch {
  const AreaMatch({required this.served, this.area, this.distanceKm});

  final bool served;
  final ServiceArea? area;
  final double? distanceKm;
}
