import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The interface sounds: soft paper and pencil, quieter than the timer.
enum UiSound {
  /// Any button, list row or tab: a fingertip on kraft paper.
  tap,

  /// A practice entry saved: a pencil check mark.
  check,

  /// Settings, practices and alarms saved: a small stamp.
  save,

  /// Something deleted: paper crumpled in the hand.
  delete,

  /// The timer started: a wood knock and a tiny bell.
  start,

  /// Something could not be done: two dull knocks.
  error,
}

abstract final class UiSounds {
  static const _channel = MethodChannel('dev.sadhana.diary/ui_sounds');

  /// Plays [sound] unless the user switched interface sounds off. Never
  /// fails: a missing sound must not break what the user just did.
  static void play(UiSound sound) => unawaited(
    _channel
        .invokeMethod<void>('play', {'id': sound.name})
        .then<void>((_) {}, onError: (Object _) {}),
  );

  static Future<bool> enabled() async =>
      await _channel.invokeMethod<bool>('enabled') ?? true;

  static Future<void> setEnabled(bool enabled) =>
      _channel.invokeMethod('setEnabled', {'enabled': enabled});

  /// Ink splashes start on every tap of a button, row or tab, so the tap
  /// sound rides on them: one place for the whole app.
  static InteractiveInkFeatureFactory splashFactory(
    InteractiveInkFeatureFactory ink,
  ) => _SoundSplashFactory(ink);
}

/// Taps inside make no sound: for controls that play a sound themselves,
/// such as previews of the timer sounds, so the click does not cover them.
class QuietTaps extends StatelessWidget {
  const QuietTaps({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final splash = theme.splashFactory;
    if (splash is! _SoundSplashFactory) return child;
    return Theme(
      data: theme.copyWith(splashFactory: splash._ink),
      child: child,
    );
  }
}

class _SoundSplashFactory extends InteractiveInkFeatureFactory {
  const _SoundSplashFactory(this._ink);

  final InteractiveInkFeatureFactory _ink;

  @override
  InteractiveInkFeature create({
    required MaterialInkController controller,
    required RenderBox referenceBox,
    required Offset position,
    required Color color,
    required TextDirection textDirection,
    bool containedInkWell = false,
    RectCallback? rectCallback,
    BorderRadius? borderRadius,
    ShapeBorder? customBorder,
    double? radius,
    VoidCallback? onRemoved,
  }) {
    UiSounds.play(UiSound.tap);
    return _ink.create(
      controller: controller,
      referenceBox: referenceBox,
      position: position,
      color: color,
      textDirection: textDirection,
      containedInkWell: containedInkWell,
      rectCallback: rectCallback,
      borderRadius: borderRadius,
      customBorder: customBorder,
      radius: radius,
      onRemoved: onRemoved,
    );
  }
}
