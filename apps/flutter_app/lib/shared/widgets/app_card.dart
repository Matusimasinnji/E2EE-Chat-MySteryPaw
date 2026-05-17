import 'package:flutter/material.dart';

class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final BorderRadius? borderRadius;

  const AppCard(
      {super.key,
      required this.child,
      this.padding = const EdgeInsets.all(20),
      this.radius = 16,
      this.borderRadius});

  @override
  Widget build(BuildContext context) {
    final effectiveBorder = borderRadius ?? BorderRadius.circular(radius);
    final shape = RoundedRectangleBorder(
      borderRadius: effectiveBorder,
      side: const BorderSide(color: Color.fromRGBO(162, 180, 193, 0.18)),
    );

    return Card(
      shape: shape,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: padding,
        child: child,
      ),
    );
  }
}
