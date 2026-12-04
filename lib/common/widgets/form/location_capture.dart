import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';

import '../../../utils/constants/colors.dart';
import '../../../utils/constants/sizes.dart';
import '../../../utils/device/location_helper.dart';
import '../custom_shapes/containers/rounded_container.dart';

/// -- The library's GPS point, captured only with "Use current location" (the owner stands in the library): no map
/// and no typing. Shows latitude, longitude and accuracy read-only, with "Recapture". Clear messages for location off,
/// permission refused / blocked (Open settings) and timeouts (Retry). Used by library setup and Settings.
class XLocationCapture extends ConsumerStatefulWidget {
  const XLocationCapture({super.key, required this.point, required this.onCaptured, this.errorText});

  /// The saved point (null = not captured yet).
  final XGpsPoint? point;
  final ValueChanged<XGpsPoint> onCaptured;

  /// Shown under the box (e.g. "Capture the library location to continue.").
  final String? errorText;

  @override
  ConsumerState<XLocationCapture> createState() => _XLocationCaptureState();
}

class _XLocationCaptureState extends ConsumerState<XLocationCapture> {
  bool _busy = false;
  XLocationException? _problem;

  Future<void> _capture() async {
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      final point = await ref.read(locationReaderProvider)();
      if (!point.isValid) throw const XLocationException(XLocationProblem.unavailable);
      widget.onCaptured(point);
    } on XLocationException catch (e) {
      if (mounted) setState(() => _problem = e);
    } catch (_) {
      if (mounted) setState(() => _problem = const XLocationException(XLocationProblem.unavailable));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final point = widget.point;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        /// Captured point (read-only)
        if (point != null)
          XRoundedContainer(
            key: const ValueKey('location_captured'),
            showBorder: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Iconsax.location_tick, color: XColors.success),
                    const SizedBox(width: XSizes.sm),
                    Expanded(child: Text('Location captured', style: textTheme.titleMedium)),
                  ],
                ),
                const SizedBox(height: XSizes.sm),
                _ReadOnly(label: 'Latitude', value: XGpsPoint.format(point.latitude)),
                _ReadOnly(label: 'Longitude', value: XGpsPoint.format(point.longitude)),
                _ReadOnly(
                  label: 'Accuracy',
                  value: point.accuracyM == null ? 'Saved earlier' : '±${point.accuracyM!.round()} m',
                ),
                if (!point.isAccurate)
                  Padding(
                    padding: const EdgeInsets.only(top: XSizes.xs),
                    child: Text(
                      'Accuracy is low. Move near a window or outside the door and tap Recapture.',
                      style: textTheme.labelMedium?.copyWith(color: XColors.warning),
                    ),
                  ),
              ],
            ),
          ),
        if (point != null) const SizedBox(height: XSizes.sm),

        /// Capture / Recapture
        if (_busy)
          XRoundedContainer(
            key: const ValueKey('location_busy'),
            backgroundColor: XColors.primary.withValues(alpha: 0.08),
            child: Row(
              children: [
                const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                const SizedBox(width: XSizes.md),
                Expanded(child: Text('Getting your location… stay inside the library.', style: textTheme.titleSmall)),
              ],
            ),
          )
        else
          SizedBox(
            width: double.infinity,
            child: point == null
                ? ElevatedButton.icon(
                    key: const ValueKey('use_current_location'),
                    onPressed: _capture,
                    icon: const Icon(Iconsax.gps),
                    label: const Text('Use current location'),
                  )
                : OutlinedButton.icon(
                    key: const ValueKey('recapture_location'),
                    onPressed: _capture,
                    icon: const Icon(Iconsax.refresh),
                    label: const Text('Recapture'),
                  ),
          ),

        /// Problem, with what to do next
        if (_problem != null) ...[
          const SizedBox(height: XSizes.sm),
          XRoundedContainer(
            key: ValueKey('location_problem_${_problem!.problem.name}'),
            backgroundColor: XColors.warning.withValues(alpha: 0.12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Iconsax.location_slash, color: XColors.warning),
                    const SizedBox(width: XSizes.sm),
                    Expanded(child: Text(_problem!.message, style: textTheme.titleSmall)),
                  ],
                ),
                const SizedBox(height: XSizes.xs),
                Wrap(
                  spacing: XSizes.sm,
                  children: [
                    TextButton.icon(
                      key: const ValueKey('location_retry'),
                      onPressed: _capture,
                      icon: const Icon(Iconsax.refresh, size: 18),
                      label: const Text('Retry'),
                    ),
                    if (!kIsWeb && _problem!.problem == XLocationProblem.deniedForever)
                      TextButton.icon(
                        key: const ValueKey('location_open_settings'),
                        onPressed: XLocationHelper.openAppSettings,
                        icon: const Icon(Iconsax.setting_2, size: 18),
                        label: const Text('Open settings'),
                      ),
                    if (!kIsWeb && _problem!.problem == XLocationProblem.serviceOff)
                      TextButton.icon(
                        key: const ValueKey('location_turn_on'),
                        onPressed: XLocationHelper.openLocationSettings,
                        icon: const Icon(Iconsax.gps, size: 18),
                        label: const Text('Turn on location'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],

        /// Validation message (never clears what was captured)
        if (widget.errorText != null && point == null) ...[
          const SizedBox(height: XSizes.xs),
          Text(
            widget.errorText!,
            key: const ValueKey('location_error_text'),
            style: textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error),
          ),
        ],
        const SizedBox(height: XSizes.xs),
        Text(
          'Stand inside the library. Students can mark QR attendance only near this point.',
          style: textTheme.labelMedium,
        ),
      ],
    );
  }
}

class _ReadOnly extends StatelessWidget {
  const _ReadOnly({required this.label, required this.value});

  final String label, value;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(width: 90, child: Text(label, style: textTheme.labelMedium)),
          Expanded(child: SelectableText(value, style: textTheme.titleSmall)),
        ],
      ),
    );
  }
}
