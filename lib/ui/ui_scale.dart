/// How much smaller the whole app is drawn.
///
/// A TV gives the app a 960x540 canvas, where normal sizes look huge.
/// Drawing on a 1280x720 canvas instead (scale 0.75) gives the density the
/// big streaming apps have. 1 on phones.
class UiScale {
  static double value = 1;
}
