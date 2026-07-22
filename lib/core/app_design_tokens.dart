import 'package:flutter/material.dart';

abstract class AppSpacing {
  static const double xxs = 4.0;
  static const double xs = 8.0;
  static const double s = 12.0;
  static const double m = 16.0;
  static const double l = 20.0;
  static const double xl = 24.0;
  static const double xxl = 32.0;
  static const double xxxl = 40.0;

  // EdgeInsets predefiniti per velocizzare lo sviluppo
  static const EdgeInsets paddingXXS = EdgeInsets.all(xxs);
  static const EdgeInsets paddingXS = EdgeInsets.all(xs);
  static const EdgeInsets paddingS = EdgeInsets.all(s);
  static const EdgeInsets paddingM = EdgeInsets.all(m);
  static const EdgeInsets paddingL = EdgeInsets.all(l);
  static const EdgeInsets paddingXL = EdgeInsets.all(xl);
  static const EdgeInsets paddingXXL = EdgeInsets.all(xxl);
  
  static const EdgeInsets dialogContentPadding = EdgeInsets.symmetric(horizontal: xl, vertical: m);
}

abstract class AppBorderRadius {
  static const double xs = 4.0;
  static const double s = 6.0;
  static const double m = 10.0;
  static const double l = 12.0;
  static const double xl = 16.0;
  static const double xxl = 24.0;

  static final BorderRadius radiusXS = BorderRadius.circular(xs);
  static final BorderRadius radiusS = BorderRadius.circular(s);
  static final BorderRadius radiusM = BorderRadius.circular(m);
  static final BorderRadius radiusL = BorderRadius.circular(l);
  static final BorderRadius radiusXL = BorderRadius.circular(xl);
  static final BorderRadius radiusXXL = BorderRadius.circular(xxl);
}
