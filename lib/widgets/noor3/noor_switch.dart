import 'package:flutter/material.dart';

import '../../theme/noor_look.dart';
import 'noor_tap.dart';

/// A switch that stands alone, with [label] for TalkBack. In a row of Settings
/// the whole row is the switch: that one draws a [NoorSwitchPicture].
class NoorSwitch extends StatelessWidget {
  const NoorSwitch({
    super.key,
    required this.on,
    required this.label,
    required this.onChanged,
  });

  final bool on;
  final String label;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final change = onChanged;
    return NoorTap(
      onTap: change == null ? null : () => change(!on),
      label: label,
      toggled: on,
      radius: 15,
      around: const EdgeInsets.symmetric(vertical: 9),
      child: NoorSwitchPicture(on: on),
    );
  }
}

/// What a switch looks like. It says nothing to TalkBack and takes no taps.
class NoorSwitchPicture extends StatelessWidget {
  const NoorSwitchPicture({super.key, required this.on});

  final bool on;

  @override
  Widget build(BuildContext context) {
    // Less motion asked by the phone: the knob is there at once.
    final time = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : NoorLook.switchTime;
    return AnimatedContainer(
      duration: time,
      curve: Curves.ease,
      width: 50,
      height: 30,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: on ? NoorLook.ink : NoorLook.switchOff,
        borderRadius: BorderRadius.circular(15),
      ),
      child: AnimatedAlign(
        duration: time,
        curve: Curves.ease,
        alignment: on ? Alignment.centerRight : Alignment.centerLeft,
        child: const SizedBox.square(
          dimension: 24,
          child: DecoratedBox(
            decoration:
                BoxDecoration(color: NoorLook.onInk, shape: BoxShape.circle),
          ),
        ),
      ),
    );
  }
}
