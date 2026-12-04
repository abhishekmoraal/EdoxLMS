import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';
import 'package:printing/printing.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../../common/widgets/appbar/appbar.dart';
import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/custom_shapes/containers/rounded_container.dart';
import '../../../../common/widgets/loaders/async_view.dart';
import '../../../../common/widgets/popups/dialogs.dart';
import '../../../../routes/routes.dart';
import '../../../../utils/constants/colors.dart';
import '../../../../utils/constants/enums.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/file_saver/file_saver.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../../utils/popups/loaders.dart';
import '../../../biometric/controllers/biometric_controller.dart';
import '../../../biometric/screens/biometric/biometric.dart';
import '../../../library/controllers/library_controller.dart';
import '../../../library/models/library_model.dart';
import '../../../members/controllers/member_controller.dart';
import '../../../members/models/member_model.dart';
import '../../controllers/attendance_controller.dart';
import '../../models/attendance_models.dart';
import '../widgets/attendance_qr_pdf.dart';

/// -- Manage > Attendance: one tab per way of marking attendance (see [AttendanceType]):
/// Today (who is in, manual marking), QR code (owner: the gate QR and its rules) and Biometric (owner, while
/// Administration allows it).
class AttendanceScreen extends ConsumerWidget {
  const AttendanceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(currentLibraryProvider)!;
    final owner = library.isOwner && !library.isReadOnly;
    final types = [
      AttendanceType.manual,
      AttendanceType.qr,
      if (owner && (ref.watch(biometricAllowedProvider).value ?? false)) AttendanceType.biometric,
    ];

    return DefaultTabController(
      length: types.length,
      child: Scaffold(
        appBar: const XAppBar(title: Text('Attendance'), showBackArrow: true),
        body: Column(
          children: [
            TabBar(
              tabs: [for (final t in types) Tab(icon: Icon(t.icon, size: 20), text: t.label)],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  for (final t in types)
                    switch (t) {
                      AttendanceType.manual => const XTodayAttendance(),
                      AttendanceType.qr => const XQrAttendance(),
                      AttendanceType.biometric => const XBiometricSetup(),
                    },
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/* ---------------------------------------------------------------- Today */

/// -- Today's attendance of the active members: inside now, left, or not marked. Staff with "Mark attendance"
/// (and the owner) can check a member in or out by hand; every manual mark is logged in the member's history.
class XTodayAttendance extends ConsumerStatefulWidget {
  const XTodayAttendance({super.key});

  @override
  ConsumerState<XTodayAttendance> createState() => _XTodayAttendanceState();
}

class _XTodayAttendanceState extends ConsumerState<XTodayAttendance> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(currentLibraryProvider)!;
    final canMark = library.can(StaffPermission.markAttendance);
    final members = ref.watch(membersProvider);
    final today = ref.watch(attendanceTodayProvider);
    final textTheme = Theme.of(context).textTheme;

    return RefreshIndicator(
      onRefresh: () {
        ref.invalidate(membersProvider);
        return ref.refresh(attendanceTodayProvider.future);
      },
      child: XAsyncView<List<AttendanceRecord>>(
        value: today,
        onRetry: () => ref.invalidate(attendanceTodayProvider),
        builder: (records) => XAsyncView<List<MemberModel>>(
          value: members,
          onRetry: () => ref.invalidate(membersProvider),
          builder: (list) {
            final byMember = <String, List<AttendanceRecord>>{};
            for (final r in records) {
              byMember.putIfAbsent(r.memberId, () => []).add(r);
            }
            final inside = byMember.values.where((v) => v.last.isInside).length;
            // Active members, plus anyone who came today; inside first, then the others by name.
            final shown =
                list.where((m) => (m.isActive || byMember.containsKey(m.id)) && m.matchesSearch(_search)).toList()
                  ..sort((a, b) {
                    int rank(MemberModel m) {
                      final v = byMember[m.id];
                      if (v == null) return 2;
                      return v.last.isInside ? 0 : 1;
                    }

                    final byRank = rank(a).compareTo(rank(b));
                    return byRank != 0 ? byRank : a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase());
                  });

            return ListView(
              padding: const EdgeInsets.all(XSizes.defaultSpace),
              children: [
                /// Summary
                Row(
                  children: [
                    Expanded(
                      child: _Stat(label: 'Inside now', value: '$inside', color: XColors.success),
                    ),
                    const SizedBox(width: XSizes.sm),
                    Expanded(
                      child: _Stat(label: 'Came today', value: '${byMember.length}', color: XColors.primary),
                    ),
                  ],
                ),
                const SizedBox(height: XSizes.spaceBtwItems),
                Text(XHelperFunctions.formatInIndia(DateTime.now(), 'EEEE, d MMM yyyy'), style: textTheme.labelMedium),
                const SizedBox(height: XSizes.sm),

                /// Search
                TextField(
                  onChanged: (v) => setState(() => _search = v),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Iconsax.search_normal),
                    hintText: 'Search by name, mobile or seat',
                  ),
                ),
                const SizedBox(height: XSizes.spaceBtwItems),

                /// Members
                if (shown.isEmpty)
                  const XEmptyState(icon: Iconsax.people, title: 'No active members')
                else
                  for (final m in shown) ...[
                    _MemberAttendanceRow(member: m, visits: byMember[m.id] ?? const [], canMark: canMark),
                    const SizedBox(height: XSizes.sm),
                  ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, required this.color});

  final String label, value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return XRoundedContainer(
      backgroundColor: color.withValues(alpha: 0.10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: color)),
          Text(label, style: Theme.of(context).textTheme.labelMedium),
        ],
      ),
    );
  }
}

class _MemberAttendanceRow extends ConsumerWidget {
  const _MemberAttendanceRow({required this.member, required this.visits, required this.canMark});

  final MemberModel member;
  final List<AttendanceRecord> visits;
  final bool canMark;

  String get _status {
    if (visits.isEmpty) return 'Not marked today';
    final last = visits.last;
    if (last.isInside) return 'Inside since ${AttendanceRecord.time(last.checkInAt)}';
    return 'Left at ${AttendanceRecord.time(last.checkOutAt!)} · ${AttendanceRecord.formatDuration(last.duration!)}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inside = visits.isNotEmpty && visits.last.isInside;
    final textTheme = Theme.of(context).textTheme;

    return XRoundedContainer(
      showBorder: true,
      padding: const EdgeInsets.symmetric(horizontal: XSizes.md, vertical: XSizes.sm),
      child: Row(
        children: [
          Icon(
            inside ? Iconsax.login : (visits.isEmpty ? Iconsax.user : Iconsax.logout),
            color: inside ? XColors.success : (visits.isEmpty ? XColors.grey : XColors.info),
          ),
          const SizedBox(width: XSizes.md),
          Expanded(
            child: InkWell(
              onTap: () => context.push(XRoutes.member(member.id)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(member.fullName, style: textTheme.titleMedium, overflow: TextOverflow.ellipsis),
                  Text(_status, style: textTheme.labelMedium),
                ],
              ),
            ),
          ),
          if (canMark)
            TextButton(
              key: ValueKey('mark_${member.id}'),
              onPressed: () => xRun(() async {
                final action = await ref.read(attendanceControllerProvider).mark(member.id);
                XLoaders.successSnackBar(
                  title: action == 'check_out' ? '${member.fullName} checked out' : '${member.fullName} checked in',
                );
              }, errorTitle: 'Could not mark attendance'),
              child: Text(inside ? 'Check out' : 'Check in'),
            ),
        ],
      ),
    );
  }
}

/* ---------------------------------------------------------------- QR code */

/// -- The library's attendance QR (owner only): show, print or download it, regenerate it, and choose how near the
/// library a scan must be. Students scan it with the EDOX app; the server checks the signature, the distance, mock
/// location, the member's registered phone and the plan.
class XQrAttendance extends ConsumerWidget {
  const XQrAttendance({super.key});

  static const radiusOptions = [25, 50, 100];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(currentLibraryProvider)!;
    if (!library.isOwner || library.isReadOnly) {
      return const XEmptyState(
        icon: Iconsax.scan_barcode,
        title: 'Owner only',
        subTitle: 'Only the library owner can see and print the attendance QR.',
      );
    }
    final qr = ref.watch(attendanceQrProvider);
    final textTheme = Theme.of(context).textTheme;

    return RefreshIndicator(
      onRefresh: () => ref.refresh(attendanceQrProvider.future),
      child: ListView(
        padding: const EdgeInsets.all(XSizes.defaultSpace),
        children: [
          /// GPS location missing
          if (!library.hasGpsLocation) ...[
            XRoundedContainer(
              key: const ValueKey('qr_no_location'),
              backgroundColor: XColors.warning.withValues(alpha: 0.12),
              child: Row(
                children: [
                  const Icon(Iconsax.location_slash, color: XColors.warning),
                  const SizedBox(width: XSizes.sm),
                  Expanded(
                    child: Text(
                      'Set the library GPS location first. Without it every QR scan is refused.',
                      style: textTheme.titleSmall,
                    ),
                  ),
                  TextButton(onPressed: () => context.push(XRoutes.libraryProfile), child: const Text('Set')),
                ],
              ),
            ),
            const SizedBox(height: XSizes.spaceBtwItems),
          ],

          /// QR
          XAsyncView<AttendanceQr?>(
            value: qr,
            onRetry: () => ref.invalidate(attendanceQrProvider),
            builder: (code) => code == null
                ? const SizedBox.shrink()
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          padding: const EdgeInsets.all(XSizes.md),
                          decoration: BoxDecoration(
                            color: XColors.white,
                            borderRadius: BorderRadius.circular(XSizes.cardRadiusLg),
                          ),
                          child: QrImageView(
                            key: const ValueKey('attendance_qr'),
                            data: code.code,
                            size: 220,
                            backgroundColor: XColors.white,
                          ),
                        ),
                      ),
                      const SizedBox(height: XSizes.sm),
                      Text(
                        'Version ${code.version} · made on '
                        '${XHelperFunctions.getFormattedDate(XHelperFunctions.toIndiaTime(code.createdAt))}',
                        textAlign: TextAlign.center,
                        style: textTheme.labelMedium,
                      ),
                      const SizedBox(height: XSizes.spaceBtwItems),
                      Row(
                        children: [
                          Expanded(
                            child: XAsyncButton(
                              label: 'Print',
                              icon: Iconsax.printer,
                              outlined: true,
                              errorTitle: 'Could not print',
                              onPressed: () async {
                                final bytes = await _pdf(library, code);
                                await Printing.layoutPdf(onLayout: (_) async => bytes, name: _fileName(library));
                              },
                            ),
                          ),
                          const SizedBox(width: XSizes.sm),
                          Expanded(
                            child: XAsyncButton(
                              label: 'Download',
                              icon: Iconsax.document_download,
                              outlined: true,
                              errorTitle: 'Could not download',
                              onPressed: () async {
                                final bytes = await _pdf(library, code);
                                await XFileSaver.save(bytes, _fileName(library), mimeType: 'application/pdf');
                                XLoaders.successSnackBar(title: 'QR downloaded', message: _fileName(library));
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: XSizes.sm),
                      XAsyncButton(
                        key: const ValueKey('regenerate_qr'),
                        label: 'Regenerate QR',
                        icon: Iconsax.refresh,
                        errorTitle: 'Could not regenerate',
                        onPressed: () => _regenerate(context, ref),
                      ),
                    ],
                  ),
          ),
          const SizedBox(height: XSizes.spaceBtwSections),

          /// Radius
          Text('Scan only within', style: textTheme.titleMedium),
          const SizedBox(height: XSizes.sm),
          SegmentedButton<int>(
            key: const ValueKey('attendance_radius'),
            segments: [for (final r in radiusOptions) ButtonSegment(value: r, label: Text('$r m'))],
            selected: {library.attendanceRadiusM},
            onSelectionChanged: (s) => xRun(
              () => ref.read(attendanceControllerProvider).setRadius(s.first),
              errorTitle: 'Could not change the distance',
              success: 'Students must be within ${s.first} m',
            ),
          ),
          const SizedBox(height: XSizes.spaceBtwSections),

          /// Rules
          Text('How QR attendance works', style: textTheme.titleMedium),
          const SizedBox(height: XSizes.sm),
          for (final rule in const [
            'Students scan this QR in the EDOX app with the email saved in their member details.',
            'The first scan of the day checks in; the next scan checks out.',
            'Scans are refused away from the library, with a fake (mock) location, or when the location is not '
                'accurate enough.',
            'Each member can scan from one phone. Reset the phone on the member page if they change it.',
            'Members whose plan has ended see "Plan expired".',
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: XSizes.xs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 2),
                    child: Icon(Iconsax.tick_circle, size: 16, color: XColors.primary),
                  ),
                  const SizedBox(width: XSizes.sm),
                  Expanded(child: Text(rule, style: textTheme.bodyMedium)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  static String _fileName(LibraryModel library) =>
      'attendance-qr-${library.name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-')}.pdf';

  static Future<Uint8List> _pdf(LibraryModel library, AttendanceQr code) =>
      XAttendanceQrPdf.build(libraryName: library.name, code: code.code, version: code.version);

  Future<void> _regenerate(BuildContext context, WidgetRef ref) async {
    final ok = await XDialogs.confirm(
      context,
      title: 'Regenerate the QR?',
      message: 'Your old QR will become invalid. Print the new QR and replace the old one at the gate.',
      confirmLabel: 'Regenerate',
    );
    if (!ok) return;
    await ref.read(attendanceControllerProvider).regenerateQr();
    XLoaders.successSnackBar(title: 'New QR ready', message: 'The old QR no longer works.');
  }
}
