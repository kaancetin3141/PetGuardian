import 'package:flutter/material.dart';

/// One of the app's own 3D objects (`images/art3d/<name>.webp`).
///
/// Decorative by default: the text next to it already says what it means, so
/// screen readers skip it.
class Art3D extends StatelessWidget {
  const Art3D(this.name, {super.key, this.size = 120});

  final String name;
  final double size;

  /// The object for a species label, or null when there is none for it.
  static String? forSpecies(String species) => switch (species) {
        'Kedi' => 'kedi',
        'Köpek' => 'kopek',
        'Kuş' => 'kus',
        'Balık' => 'balik',
        _ => null,
      };

  @override
  Widget build(BuildContext context) => Image.asset(
        'images/art3d/$name.webp',
        width: size,
        height: size,
        fit: BoxFit.contain,
        excludeFromSemantics: true,
      );
}
