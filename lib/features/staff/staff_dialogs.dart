// lib/features/staff/staff_dialogs.dart
//
// Personel profili düzenleyici, ücret hareketi (maaş / prim / avans / kesinti) düzenleyici,
// "Create Sign In" hesap oluşturma diyaloğu ve ayrıntılı izin düzenleyici.

import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../core/cloudinary_service.dart';
import '../../core/i18n/i18n.dart';
import '../../core/theme/app_colors.dart';
import '../../data/models/finance_models.dart';
import '../../data/models/model1.dart';
import '../../providers/finance_providers.dart';
import '../../providers/provider1.dart';
import '../../shared/widgets/rv_kit.dart';
import '../../shared/widgets/toast.dart';
import '../expenses/expenses_page.dart' show rvMoney, paymentMethodLabel;

String staffStatusLabel(String s) => StaffStatus.label(s);

Color staffStatusColor(String s) => switch (s) {
      StaffStatus.onLeave => RvC.amber,
      StaffStatus.inactive => const Color(0xFF8E8B95),
      _ => RvC.mint,
    };

String frequencyLabel(String f) => switch (f) {
      SalaryFrequency.weekly => 'Weekly',
      SalaryFrequency.biweekly => 'Every 2 weeks',
      _ => 'Monthly',
    };

const _weekdayNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

String payDayLabel(AppStaff s) {
  if (s.frequency == SalaryFrequency.monthly) {
    return s.payDay >= 1 ? '${tr('Day')} ${s.payDay}' : tr('Last day of the month');
  }
  if (s.frequency == SalaryFrequency.weekly) {
    final d = s.payDay >= 1 && s.payDay <= 7 ? s.payDay : DateTime.thursday;
    return tr(_weekdayNames[d - 1]);
  }
  return tr('Every 14 days from start date');
}

/// Şube anahtarı → görünen ad.
String branchLabel(String key, List<AppBranch> branches) {
  if (key == kMainBranchKey) return tr('Main branch');
  for (final b in branches) {
    if (b.id == key) return b.name;
  }
  return tr('Unknown branch');
}

class StaffAvatar extends StatelessWidget {
  const StaffAvatar({super.key, required this.staff, this.size = 44});
  final AppStaff staff;
  final double size;
  @override
  Widget build(BuildContext context) {
    final parts = staff.name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    final initials = parts.isEmpty ? '?' : (parts.length == 1 ? parts[0][0] : '${parts[0][0]}${parts[1][0]}').toUpperCase();
    final c = staffStatusColor(staff.status);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [RvC.red.withValues(alpha: 0.45), const Color(0xFF3F0B1C)]),
        border: Border.all(color: c.withValues(alpha: 0.55), width: 1.4),
      ),
      clipBehavior: Clip.antiAlias,
      child: staff.avatarUrl.isNotEmpty
          ? Image.network(staff.avatarUrl, fit: BoxFit.cover, errorBuilder: (_, _, _) => Center(child: Text(initials, style: rvPj(size * 0.34, c: Colors.white, w: FontWeight.w700))))
          : Center(child: Text(initials, style: rvPj(size * 0.34, c: Colors.white, w: FontWeight.w700))),
    );
  }
}

Widget _twoCol(Widget a, Widget b) => LayoutBuilder(builder: (context, c) {
      if (c.maxWidth < 520) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [a, const SizedBox(height: 14), b]);
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: a), const SizedBox(width: 12), Expanded(child: b)]);
    });

Widget _col(String label, Widget child, {bool required = false}) =>
    Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [RvLabel(label, required: required), child]);

// ───────────────────────── Staff profile editor ─────────────────────────

Future<void> showStaffEditor(BuildContext context, {AppStaff? edit}) =>
    showRvSheet<void>(context, (_) => _StaffEditor(edit: edit), dismissible: false);

class _StaffEditor extends ConsumerStatefulWidget {
  const _StaffEditor({this.edit});
  final AppStaff? edit;
  @override
  ConsumerState<_StaffEditor> createState() => _StaffEditorState();
}

class _StaffEditorState extends ConsumerState<_StaffEditor> {
  late final AppStaff? _s = widget.edit;
  late final _name = TextEditingController(text: _s?.name ?? '');
  late final _phone = TextEditingController(text: _s?.phone ?? '');
  late final _email = TextEditingController(text: _s?.email ?? '');
  late final _title = TextEditingController(text: _s?.title ?? '');
  late final _dept = TextEditingController(text: _s?.department ?? '');
  late final _salary = TextEditingController(text: _s == null || _s.salary <= 0 ? '' : _s.salary.toStringAsFixed(2));
  late final _notes = TextEditingController(text: _s?.notes ?? '');
  late final _emName = TextEditingController(text: _s?.emergencyName ?? '');
  late final _emPhone = TextEditingController(text: _s?.emergencyPhone ?? '');
  late String _status = _s?.status ?? StaffStatus.active;
  late String _freq = _s?.frequency ?? SalaryFrequency.monthly;
  late int _payDay = _s?.payDay ?? 0;
  late int _start = _s?.startDate ?? 0;
  late int _payrollFrom = _s?.payrollFrom ?? 0;
  late int _salaryFrom = DateTime.now().millisecondsSinceEpoch;
  late bool _allBranches = _s?.allBranches ?? true;
  late final Set<String> _branches = {...?_s?.branches};
  late String _home = _s?.homeBranch ?? kMainBranchKey;
  late String _avatar = _s?.avatarUrl ?? '';
  String? _newId;
  bool _busy = false;
  bool _uploading = false;
  final Map<String, String> _errors = {};

  @override
  void initState() {
    super.initState();
    if (_s == null) {
      _newId = ref.read(staffActionsProvider).newStaffId();
      final n = DateTime.now();
      _payrollFrom = DateTime(n.year, n.month, 1).millisecondsSinceEpoch;
    }
  }

  @override
  void dispose() {
    for (final c in [_name, _phone, _email, _title, _dept, _salary, _notes, _emName, _emPhone]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _salaryChanged {
    if (_s == null) return false;
    final v = _salary.text.trim().isEmpty ? 0.0 : (parseAmount(_salary.text) ?? -1);
    return toCents(v) != toCents(_s.salary) || _freq != _s.frequency;
  }

  Future<void> _pickAvatar() async {
    if (_uploading) return;
    setState(() => _uploading = true);
    try {
      final res = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
      if (res == null || res.files.isEmpty) return;
      final f = res.files.first;
      final bytes = f.bytes;
      if (bytes == null) throw const CloudinaryException('Could not read the selected file.');
      final url = await CloudinaryService.uploadLogo(bytes: bytes, filename: f.name);
      if (mounted) setState(() => _avatar = url);
    } catch (e) {
      if (mounted) Toast.show(context, title: 'Upload failed', message: tr('$e'), tone: StatusTone.warning);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  bool _validate() {
    _errors.clear();
    if (_name.text.trim().length < 2) _errors['name'] = 'Enter the staff member’s full name.';
    final email = _email.text.trim();
    if (email.isNotEmpty && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) _errors['email'] = 'Enter a valid email address.';
    final phone = _phone.text.trim();
    if (phone.isNotEmpty && !RegExp(r'^\+?[0-9 ]{7,16}$').hasMatch(phone)) _errors['phone'] = 'Enter a valid phone number.';
    if (_salary.text.trim().isNotEmpty && parseAmount(_salary.text) == null) _errors['salary'] = 'Enter a valid salary amount.';
    if (!_allBranches && _branches.isEmpty) _errors['branches'] = 'Select at least one branch or allow all branches.';
    if (!_allBranches && !_branches.contains(_home)) _errors['home'] = 'The payroll branch must be one of the assigned branches.';
    setState(() {});
    return _errors.isEmpty;
  }

  StaffInput _input() => StaffInput(
        name: _name.text,
        phone: _phone.text,
        email: _email.text,
        title: _title.text,
        department: _dept.text,
        avatarUrl: _avatar,
        startDate: _start,
        status: _status,
        salary: _salary.text.trim().isEmpty ? 0 : (parseAmount(_salary.text) ?? 0),
        frequency: _freq,
        payDay: _payDay,
        payrollFrom: _payrollFrom,
        notes: _notes.text,
        emergencyName: _emName.text,
        emergencyPhone: _emPhone.text,
        allBranches: _allBranches,
        branches: _branches,
        homeBranch: _home,
      );

  Future<void> _save() async {
    if (_busy || !_validate()) return;
    setState(() => _busy = true);
    final actions = ref.read(staffActionsProvider);
    try {
      if (_s == null) {
        final ok = await actions.create(_newId!, _input());
        if (!mounted) return;
        Navigator.of(context).pop();
        Toast.show(context, title: ok ? 'Staff member added' : 'Already saved', message: _name.text.trim(), tone: StatusTone.positive);
      } else {
        await actions.update(_s, _input(), salaryEffectiveFrom: _salaryChanged ? _salaryFrom : null);
        if (!mounted) return;
        Navigator.of(context).pop();
        Toast.show(context, title: 'Profile updated', tone: StatusTone.positive);
      }
    } catch (e) {
      if (mounted) Toast.show(context, title: 'Could not save', message: tr('$e'), tone: StatusTone.warning);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final branches = (ref.watch(branchesProvider).asData?.value ?? const <AppBranch>[]).where((b) => !b.isCenter).toList();
    final keys = [kMainBranchKey, for (final b in branches) b.id];
    final scope = ref.watch(accessScopeProvider);
    final canComp = scope.can(Perms.staffCompensation) || _s == null;
    final canDeactivate = scope.can(Perms.staffDeactivate);
    final preview = AppStaff(id: '', name: _name.text.isEmpty ? '?' : _name.text, avatarUrl: _avatar, status: _status);

    return RvDialogShell(
      maxWidth: 720,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        RvSheetHeader(icon: _s == null ? LucideIcons.userPlus : LucideIcons.userCog, title: _s == null ? 'Add staff member' : 'Edit staff profile', subtitle: 'Profile, employment, salary and branch assignment'),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 10, 22, 22),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              StaffAvatar(staff: preview, size: 62),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Profile photo', style: rvPj(13, c: Colors.white, w: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text('PNG, JPG or WebP up to 5 MB', style: rvInter(11.5, c: AppColors.textTertiary)),
                ]),
              ),
              RvBtn(label: _uploading ? 'Uploading…' : 'Upload', icon: LucideIcons.upload, color: AppColors.textSecondary, onTap: _uploading ? null : _pickAvatar),
              if (_avatar.isNotEmpty) ...[const SizedBox(width: 6), RvIconAction(icon: LucideIcons.x, tooltip: 'Remove photo', onTap: () => setState(() => _avatar = ''))],
            ]),
            const SizedBox(height: 18),
            _col('Full name', RvField(controller: _name, hint: 'e.g. Ahmed Hassan', icon: LucideIcons.user, error: _errors['name'], onChanged: (_) => setState(() {})), required: true),
            const SizedBox(height: 14),
            _twoCol(
              _col('Phone number', RvField(controller: _phone, hint: '+20 1xx xxx xxxx', icon: LucideIcons.phone, keyboard: TextInputType.phone, error: _errors['phone'])),
              _col('Email address', RvField(controller: _email, hint: 'name@example.com', icon: LucideIcons.mail, keyboard: TextInputType.emailAddress, error: _errors['email'])),
            ),
            const SizedBox(height: 14),
            _twoCol(
              _col('Job title / position', RvField(controller: _title, hint: 'e.g. Senior technician', icon: LucideIcons.briefcase)),
              _col('Department', RvField(controller: _dept, hint: 'e.g. Workshop', icon: LucideIcons.layers)),
            ),
            const SizedBox(height: 14),
            _twoCol(
              _col('Employment start date', RvDateBox(ms: _start, placeholder: 'Select date', onPick: (v) => setState(() => _start = v), onClear: () => setState(() => _start = 0))),
              _col(
                'Employment status',
                RvSelect<String>(
                  value: _status,
                  items: StaffStatus.values,
                  labelOf: (s) => tr(staffStatusLabel(s)),
                  icon: LucideIcons.badgeCheck,
                  enabled: _s == null || canDeactivate || _status != StaffStatus.inactive,
                  onChanged: (v) {
                    if (v == StaffStatus.inactive && _s != null && !canDeactivate) {
                      Toast.show(context, title: 'Not allowed', message: tr('You do not have permission to deactivate staff.'), tone: StatusTone.warning);
                      return;
                    }
                    setState(() => _status = v);
                  },
                ),
              ),
            ),
            const SizedBox(height: 20),
            RvPanel(
              title: 'Salary',
              icon: LucideIcons.wallet,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (!canComp)
                  const Padding(padding: EdgeInsets.only(bottom: 10), child: RvMiniNote(icon: LucideIcons.lock, text: 'You need the “Manage compensation” permission to change salary details.')),
                _twoCol(
                  _col('Salary amount', RvField(controller: _salary, hint: '0.00', prefix: 'EGP ', enabled: canComp, keyboard: const TextInputType.numberWithOptions(decimal: true), formatters: moneyInputFormatters, error: _errors['salary'], onChanged: (_) => setState(() {}))),
                  _col(
                    'Payment frequency',
                    RvSelect<String>(
                      value: _freq,
                      items: SalaryFrequency.values,
                      labelOf: (f) => tr(frequencyLabel(f)),
                      icon: LucideIcons.repeat,
                      enabled: canComp,
                      onChanged: (v) => setState(() {
                        _freq = v;
                        _payDay = 0;
                      }),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                _twoCol(
                  _col(
                    'Salary payment day',
                    _freq == SalaryFrequency.biweekly
                        ? Container(
                            height: 46,
                            alignment: AlignmentDirectional.centerStart,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.02), borderRadius: BorderRadius.circular(13), border: Border.all(color: AppColors.hairline)),
                            child: Text('Every 14 days from start date', style: rvInter(12.5, c: AppColors.textTertiary)),
                          )
                        : RvSelect<int>(
                            value: _payDay,
                            items: _freq == SalaryFrequency.weekly ? [0, 1, 2, 3, 4, 5, 6, 7] : [0, for (var d = 1; d <= 31; d++) d],
                            labelOf: (d) {
                              if (_freq == SalaryFrequency.weekly) return d == 0 ? '${tr('Default')} (${tr('Thursday')})' : tr(_weekdayNames[d - 1]);
                              return d == 0 ? tr('Last day of the month') : '${tr('Day')} $d';
                            },
                            icon: LucideIcons.calendarClock,
                            enabled: canComp,
                            onChanged: (v) => setState(() => _payDay = v),
                          ),
                  ),
                  _col('Track payroll from', RvDateBox(ms: _payrollFrom, placeholder: 'Profile creation date', onPick: (v) => setState(() => _payrollFrom = v), onClear: () => setState(() => _payrollFrom = 0))),
                ),
                if (_salaryChanged) ...[
                  const SizedBox(height: 14),
                  _col('New salary effective from', RvDateBox(ms: _salaryFrom, onPick: (v) => setState(() => _salaryFrom = v))),
                  const SizedBox(height: 8),
                  const RvMiniNote(icon: LucideIcons.history, text: 'Earlier periods keep the previous salary. Payments already recorded are never changed.'),
                ],
                const SizedBox(height: 10),
                Text('Saving a salary does not record a payment or an expense. Expenses are created only when you record an actual payment.', style: rvInter(11, c: AppColors.textTertiary, h: 1.45)),
              ]),
            ),
            const SizedBox(height: 14),
            RvPanel(
              title: 'Branch assignment',
              icon: LucideIcons.building2,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                RvSwitchRow(
                  icon: LucideIcons.globe,
                  title: tr('Center-wide (all branches)'),
                  subtitle: tr('Turn off to limit this person to specific branches'),
                  value: _allBranches,
                  onChanged: (v) => setState(() => _allBranches = v),
                ),
                AnimatedSize(
                  duration: RvC.med,
                  curve: RvC.ease,
                  child: _allBranches
                      ? const SizedBox(width: double.infinity)
                      : Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Wrap(spacing: 6, runSpacing: 6, children: [
                              for (final k in keys)
                                RvPickChip(
                                  label: branchLabel(k, branches),
                                  icon: LucideIcons.mapPin,
                                  selected: _branches.contains(k),
                                  onTap: () => setState(() => _branches.contains(k) ? _branches.remove(k) : _branches.add(k)),
                                ),
                            ]),
                            if (_errors['branches'] != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_errors['branches']!, style: rvInter(11, c: RvC.down))),
                          ]),
                        ),
                ),
                const SizedBox(height: 12),
                _col(
                  'Payroll branch',
                  RvSelect<String>(
                    value: keys.contains(_home) ? _home : kMainBranchKey,
                    items: keys,
                    labelOf: (k) => branchLabel(k, branches),
                    icon: LucideIcons.receipt,
                    enabled: canComp,
                    onChanged: (v) => setState(() => _home = v),
                  ),
                ),
                if (_errors['home'] != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_errors['home']!, style: rvInter(11, c: RvC.down))),
                const SizedBox(height: 6),
                Text('Salary and reward expenses are booked to this branch, so each amount is counted exactly once.', style: rvInter(11, c: AppColors.textTertiary, h: 1.45)),
              ]),
            ),
            const SizedBox(height: 14),
            RvPanel(
              title: 'Emergency contact',
              icon: LucideIcons.heartPulse,
              child: _twoCol(
                RvField(controller: _emName, hint: 'Contact name', icon: LucideIcons.user),
                RvField(controller: _emPhone, hint: 'Contact phone', icon: LucideIcons.phone, keyboard: TextInputType.phone),
              ),
            ),
            const SizedBox(height: 14),
            _col('Notes', RvField(controller: _notes, hint: 'Internal notes about this staff member', maxLines: 3)),
            const SizedBox(height: 22),
            Row(children: [
              Expanded(child: RvBtn(label: 'Cancel', color: AppColors.textSecondary, onTap: _busy ? null : () => Navigator.of(context).pop())),
              const SizedBox(width: 10),
              Expanded(child: RvBtn(label: _busy ? 'Saving…' : (_s == null ? 'Add staff member' : 'Save changes'), icon: LucideIcons.check, filled: true, onTap: _busy ? null : _save)),
            ]),
          ]),
        ),
      ]),
    );
  }
}

// ───────────────────────── Compensation transaction editor ─────────────────────────

Future<void> showTxEditor(BuildContext context, {required AppStaff staff, String type = StaffTxType.salary, StaffTx? edit, double? suggested}) =>
    showRvSheet<void>(context, (_) => _TxEditor(staff: staff, type: edit?.type ?? type, edit: edit, suggested: suggested), dismissible: false);

class _TxEditor extends ConsumerStatefulWidget {
  const _TxEditor({required this.staff, required this.type, this.edit, this.suggested});
  final AppStaff staff;
  final String type;
  final StaffTx? edit;
  final double? suggested;
  @override
  ConsumerState<_TxEditor> createState() => _TxEditorState();
}

class _TxEditorState extends ConsumerState<_TxEditor> {
  late String _type = widget.type;
  late final _amount = TextEditingController(
    text: widget.edit != null ? widget.edit!.amount.toStringAsFixed(2) : (widget.suggested != null && widget.suggested! > 0 ? widget.suggested!.toStringAsFixed(2) : ''),
  );
  late final _reason = TextEditingController(text: widget.edit?.reason ?? '');
  late final _notes = TextEditingController(text: widget.edit?.notes ?? '');
  late int _date = widget.edit?.date ?? DateTime.now().millisecondsSinceEpoch;
  late bool _paid = widget.edit?.paid ?? true;
  late String _method = widget.edit?.method.isNotEmpty == true ? widget.edit!.method : 'cash';
  late String _period = widget.edit?.period ?? _periodOf(DateTime.now());
  String? _txId;
  bool _busy = false;
  final Map<String, String> _errors = {};

  static String _periodOf(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';

  @override
  void initState() {
    super.initState();
    if (widget.edit == null) _txId = ref.read(staffActionsProvider).newTxId();
  }

  @override
  void dispose() {
    _amount.dispose();
    _reason.dispose();
    _notes.dispose();
    super.dispose();
  }

  bool get _needsReason => _type != StaffTxType.salary;

  Future<void> _save() async {
    if (_busy) return;
    _errors.clear();
    final amount = parseAmount(_amount.text);
    if (amount == null) _errors['amount'] = 'Enter an amount greater than zero.';
    if (_needsReason && _reason.text.trim().isEmpty) _errors['reason'] = 'Add a short reason for this adjustment.';
    setState(() {});
    if (_errors.isNotEmpty) return;
    setState(() => _busy = true);
    final actions = ref.read(staffActionsProvider);
    try {
      if (widget.edit == null) {
        final ok = await actions.recordTx(
          StaffTx(
            id: _txId!,
            staffId: widget.staff.id,
            type: _type,
            amount: amount!,
            date: _date,
            paid: StaffTxType.alwaysPaid(_type) || _paid,
            method: _method,
            period: _type == StaffTxType.salary ? _period : '',
            reason: _reason.text,
            notes: _notes.text,
          ),
          widget.staff,
        );
        if (!mounted) return;
        Navigator.of(context).pop();
        Toast.show(context, title: ok ? '${tr(StaffTxType.label(_type))} ${tr('recorded')}' : 'Already saved', message: '${widget.staff.name} · ${rvMoney(amount)}', tone: StatusTone.positive);
      } else {
        await actions.updateTx(widget.edit!, amount: amount!, date: _date, reason: _reason.text, notes: _notes.text, method: _method);
        if (!mounted) return;
        Navigator.of(context).pop();
        Toast.show(context, title: 'Record updated', tone: StatusTone.positive);
      }
    } catch (e) {
      if (mounted) Toast.show(context, title: 'Could not save', message: tr('$e'), tone: StatusTone.warning);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.edit != null;
    final cat = StaffTxType.expenseCategory(_type);
    final canChoosePaid = !StaffTxType.alwaysPaid(_type) && _type != StaffTxType.deduction;
    final effect = switch (_type) {
      StaffTxType.salary => 'Creates a paid expense under Salaries and reduces this person’s outstanding salary.',
      StaffTxType.advance => 'Creates a paid expense under Staff Advances. The advance is recovered from outstanding salary.',
      StaffTxType.deduction => 'Reduces the salary owed. No cash moves, so no expense is created.',
      StaffTxType.adjustment => 'Creates an expense under Staff Deductions / Adjustments.',
      _ => 'Creates an expense under Staff Bonuses & Rewards — exactly once.',
    };
    return RvDialogShell(
      maxWidth: 560,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        RvSheetHeader(
          icon: _type == StaffTxType.deduction ? LucideIcons.minusCircle : (StaffTxType.isReward(_type) ? LucideIcons.award : LucideIcons.wallet),
          title: editing ? 'Edit compensation record' : tr(StaffTxType.label(_type)),
          subtitle: widget.staff.name,
          color: _type == StaffTxType.deduction ? RvC.amber : RvC.up,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 10, 22, 22),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (!editing) ...[
              const RvLabel('Type'),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final t in StaffTxType.values)
                  RvPickChip(label: tr(StaffTxType.label(t)), selected: _type == t, onTap: () => setState(() => _type = t), color: t == StaffTxType.deduction ? RvC.amber : RvC.up),
              ]),
              const SizedBox(height: 14),
            ],
            _twoCol(
              _col('Amount', RvField(controller: _amount, hint: '0.00', prefix: 'EGP ', keyboard: const TextInputType.numberWithOptions(decimal: true), formatters: moneyInputFormatters, error: _errors['amount']), required: true),
              _col('Date', RvDateBox(ms: _date, onPick: (v) => setState(() => _date = v)), required: true),
            ),
            if (_type == StaffTxType.salary && !editing) ...[
              const SizedBox(height: 14),
              _col(
                'Salary period',
                RvSelect<String>(
                  value: _period,
                  items: [
                    for (var i = -6; i <= 1; i++)
                      () {
                        final n = DateTime.now();
                        return _periodOf(DateTime(n.year, n.month + i, 1));
                      }(),
                  ],
                  labelOf: (p) {
                    final parts = p.split('-');
                    const mo = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
                    final m = int.tryParse(parts.length > 1 ? parts[1] : '') ?? 1;
                    return tr('${mo[m - 1]} ${parts[0]}');
                  },
                  icon: LucideIcons.calendar,
                  onChanged: (v) => setState(() => _period = v),
                ),
              ),
            ],
            if (canChoosePaid && !editing) ...[
              const SizedBox(height: 14),
              RvSwitchRow(
                icon: LucideIcons.checkCircle2,
                title: tr('Paid now'),
                subtitle: tr(_paid ? 'Counted as paid cash out' : 'Recorded as an outstanding payable until marked paid'),
                value: _paid,
                onChanged: (v) => setState(() => _paid = v),
              ),
            ],
            if (_type != StaffTxType.deduction && (_paid || StaffTxType.alwaysPaid(_type))) ...[
              const SizedBox(height: 14),
              const RvLabel('Payment method'),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final m in expensePaymentMethods) RvPickChip(label: tr(paymentMethodLabel(m)), selected: _method == m, onTap: () => setState(() => _method = m), color: RvC.up),
              ]),
            ],
            const SizedBox(height: 14),
            _col(_needsReason ? 'Reason' : 'Reason (optional)', RvField(controller: _reason, hint: 'e.g. Excellent customer feedback in November', error: _errors['reason']), required: _needsReason),
            const SizedBox(height: 14),
            _col('Notes', RvField(controller: _notes, hint: 'Optional internal notes', maxLines: 2)),
            const SizedBox(height: 14),
            RvMiniNote(
              icon: cat == null ? LucideIcons.info : LucideIcons.link,
              color: cat == null ? null : RvC.sky,
              text: '${tr(effect)}${cat == null ? '' : '  ${tr('Category')}: ${tr(ExpenseCategories.of(cat).label)}.'}',
            ),
            const SizedBox(height: 20),
            Row(children: [
              Expanded(child: RvBtn(label: 'Cancel', color: AppColors.textSecondary, onTap: _busy ? null : () => Navigator.of(context).pop())),
              const SizedBox(width: 10),
              Expanded(child: RvBtn(label: _busy ? 'Saving…' : (editing ? 'Save changes' : 'Record'), icon: LucideIcons.check, filled: true, color: RvC.up, onTap: _busy ? null : _save)),
            ]),
          ]),
        ),
      ]),
    );
  }
}

/// Ters kayıt (iptal) onayı — gerekçe zorunlu.
Future<void> confirmVoidTx(BuildContext context, WidgetRef ref, StaffTx t) async {
  final ctl = TextEditingController();
  final ok = await showRvSheet<bool>(
    context,
    (ctx) => StatefulBuilder(builder: (ctx, set) {
      return RvDialogShell(
        maxWidth: 460,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          RvSheetHeader(icon: LucideIcons.rotateCcw, title: 'Reverse this record?', subtitle: '${tr(StaffTxType.label(t.type))} · ${rvMoney(t.amount)}', color: RvC.down),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 8, 22, 20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(
                t.expenseId.isEmpty
                    ? tr('The record will be marked as reversed and excluded from payroll totals. It stays in the history for audit.')
                    : tr('The record and its linked expense will be marked as reversed and excluded from every total. Both stay in the history for audit.'),
                style: rvInter(12.5, c: AppColors.textSecondary, h: 1.5),
              ),
              const SizedBox(height: 14),
              const RvLabel('Reason', required: true),
              RvField(controller: ctl, hint: 'Why is this being reversed?', onChanged: (_) => set(() {})),
              const SizedBox(height: 18),
              Row(children: [
                Expanded(child: RvBtn(label: 'Cancel', color: AppColors.textSecondary, onTap: () => Navigator.of(ctx).pop(false))),
                const SizedBox(width: 10),
                Expanded(child: RvBtn(label: 'Reverse', filled: true, onTap: ctl.text.trim().isEmpty ? null : () => Navigator.of(ctx).pop(true))),
              ]),
            ]),
          ),
        ]),
      );
    }),
  );
  final reason = ctl.text;
  ctl.dispose();
  if (ok != true) return;
  try {
    await ref.read(staffActionsProvider).voidTx(t, reason);
    if (context.mounted) Toast.show(context, title: 'Record reversed', tone: StatusTone.positive);
  } catch (e) {
    if (context.mounted) Toast.show(context, title: 'Action failed', message: tr('$e'), tone: StatusTone.warning);
  }
}

// ───────────────────────── Permission editor ─────────────────────────

class PermissionEditor extends StatelessWidget {
  const PermissionEditor({super.key, required this.value, required this.onChanged, required this.grantable, this.readOnly = false});
  final Set<String> value;
  final ValueChanged<Set<String>> onChanged;

  /// Düzenleyenin verebileceği izinler (sahip: hepsi; personel: yalnızca kendi izinleri).
  final Set<String> grantable;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text('${value.length} / ${Perms.all.length} ${tr('permissions selected')}', style: rvInter(11.5, c: AppColors.textTertiary))),
        if (!readOnly) ...[
          RvTap(
            radius: 8,
            onTap: () => onChanged({...value, ...grantable}),
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6), child: Text('Select all', style: rvInter(11.5, c: RvC.mint, w: FontWeight.w500))),
          ),
          RvTap(
            radius: 8,
            onTap: () => onChanged(value.difference(grantable)),
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6), child: Text('Clear all', style: rvInter(11.5, c: RvC.down, w: FontWeight.w500))),
          ),
        ],
      ]),
      const SizedBox(height: 8),
      for (final g in Perms.groups) _GroupTile(group: g, value: value, onChanged: onChanged, grantable: grantable, readOnly: readOnly),
    ]);
  }
}

class _GroupTile extends StatefulWidget {
  const _GroupTile({required this.group, required this.value, required this.onChanged, required this.grantable, required this.readOnly});
  final PermissionGroup group;
  final Set<String> value;
  final ValueChanged<Set<String>> onChanged;
  final Set<String> grantable;
  final bool readOnly;
  @override
  State<_GroupTile> createState() => _GroupTileState();
}

class _GroupTileState extends State<_GroupTile> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final g = widget.group;
    final keys = [for (final p in g.items) p.key];
    final on = keys.where(widget.value.contains).length;
    final all = on == keys.length;
    final editableKeys = keys.where(widget.grantable.contains).toSet();
    return AnimatedContainer(
      duration: RvC.fast,
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: on > 0 ? RvC.red.withValues(alpha: 0.06) : Colors.white.withValues(alpha: 0.02),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: on > 0 ? RvC.red.withValues(alpha: 0.25) : AppColors.hairline),
      ),
      child: Column(children: [
        RvTap(
          radius: 14,
          onTap: () => setState(() => _open = !_open),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(children: [
              AnimatedRotation(turns: _open ? 0.25 : 0, duration: RvC.fast, child: Icon(isRtl(context) ? LucideIcons.chevronLeft : LucideIcons.chevronRight, size: 14, color: AppColors.textTertiary)),
              const SizedBox(width: 8),
              Expanded(child: Text(g.label, style: rvInter(12.5, c: AppColors.textPrimary, w: FontWeight.w500))),
              Text('$on/${keys.length}', style: rvMono(11, c: on > 0 ? RvC.redHi : AppColors.textTertiary)),
              const SizedBox(width: 10),
              Tooltip(
                message: tr(all ? 'Deselect group' : 'Select group'),
                child: GestureDetector(
                  onTap: widget.readOnly || editableKeys.isEmpty
                      ? null
                      : () {
                          final next = {...widget.value};
                          if (all) {
                            next.removeAll(editableKeys);
                          } else {
                            next.addAll(editableKeys);
                          }
                          widget.onChanged(next);
                        },
                  child: RvToggle(value: all, small: true, color: RvC.redHi),
                ),
              ),
            ]),
          ),
        ),
        AnimatedSize(
          duration: RvC.med,
          curve: RvC.ease,
          child: !_open
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                  child: Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final p in g.items)
                      Tooltip(
                        message: widget.grantable.contains(p.key) ? '' : tr('You can only grant permissions you hold yourself.'),
                        child: RvPickChip(
                          label: p.label,
                          icon: widget.value.contains(p.key) ? LucideIcons.check : null,
                          selected: widget.value.contains(p.key),
                          onTap: widget.readOnly || !widget.grantable.contains(p.key)
                              ? null
                              : () {
                                  final next = {...widget.value};
                                  next.contains(p.key) ? next.remove(p.key) : next.add(p.key);
                                  // Bir işlem izni verilirse görüntüleme izni de gerekir.
                                  final view = '${p.key.split('.').first}.view';
                                  if (next.contains(p.key) && p.key != view && Perms.isKnown(view) && widget.grantable.contains(view)) next.add(view);
                                  widget.onChanged(next);
                                },
                        ),
                      ),
                  ]),
                ),
        ),
      ]),
    );
  }
}

// ───────────────────────── Create Sign In ─────────────────────────

Future<void> showCreateSignIn(BuildContext context, AppStaff staff) =>
    showRvSheet<void>(context, (_) => _CreateSignIn(staff: staff), dismissible: false);

class _CreateSignIn extends ConsumerStatefulWidget {
  const _CreateSignIn({required this.staff});
  final AppStaff staff;
  @override
  ConsumerState<_CreateSignIn> createState() => _CreateSignInState();
}

class _CreateSignInState extends ConsumerState<_CreateSignIn> {
  late final _email = TextEditingController(text: widget.staff.email);
  final _pass = TextEditingController();
  final _pass2 = TextEditingController();
  bool _show = false;
  bool _busy = false;
  late Set<String> _perms = {Perms.dashboardView, Perms.appointmentsView, Perms.jobsView, Perms.liveView, Perms.customersView, Perms.vehiclesView}
      .where((p) => ref.read(accessScopeProvider).can(p))
      .toSet();
  final Map<String, String> _errors = {};
  StaffAccountResult? _result;
  String _shownPassword = '';

  @override
  void dispose() {
    _email.dispose();
    _pass.dispose();
    _pass2.dispose();
    super.dispose();
  }

  void _generate() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!@#%*?';
    final r = math.Random.secure();
    final p = List.generate(14, (_) => chars[r.nextInt(chars.length)]).join();
    setState(() {
      _pass.text = p;
      _pass2.text = p;
      _show = true;
    });
  }

  Future<void> _create() async {
    if (_busy) return;
    _errors.clear();
    final mail = _email.text.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(mail)) _errors['email'] = 'Enter a valid email address.';
    if (_pass.text.length < 8) _errors['pass'] = 'Password must be at least 8 characters.';
    if (_pass.text != _pass2.text) _errors['pass2'] = 'Passwords do not match.';
    if (_perms.isEmpty) _errors['perms'] = 'Select at least one permission.';
    setState(() {});
    if (_errors.isNotEmpty) return;
    setState(() => _busy = true);
    try {
      final res = await ref.read(staffActionsProvider).createAccount(widget.staff, email: mail, password: _pass.text, permissions: _perms);
      if (!mounted) return;
      setState(() {
        _result = res;
        // Şifre yalnızca bu ekranda bir kez gösterilir; hiçbir yere kaydedilmez.
        _shownPassword = _pass.text;
      });
      _pass.clear();
      _pass2.clear();
    } catch (e) {
      if (mounted) Toast.show(context, title: 'Could not create sign-in', message: tr('$e'), tone: StatusTone.warning);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = ref.watch(accessScopeProvider);
    final grantable = scope.isOwner ? Perms.all : scope.permissions;
    final r = _result;
    return RvDialogShell(
      maxWidth: 680,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        RvSheetHeader(icon: LucideIcons.keyRound, title: 'Create Sign In', subtitle: widget.staff.name),
        AnimatedSwitcher(
          duration: RvC.med,
          child: r != null
              ? Padding(
                  key: const ValueKey('done'),
                  padding: const EdgeInsets.fromLTRB(22, 10, 22, 22),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    const RvMiniNote(icon: LucideIcons.checkCircle2, color: RvC.up, text: 'Sign-in created and linked to this staff profile. Your owner session was not changed.'),
                    const SizedBox(height: 14),
                    _CredLine(label: 'Email', value: r.email),
                    const SizedBox(height: 8),
                    _CredLine(label: 'Password', value: _shownPassword, secret: true),
                    const SizedBox(height: 12),
                    const RvMiniNote(
                      icon: LucideIcons.eyeOff,
                      color: RvC.gold,
                      text: 'This password is shown only once and is not stored anywhere in Revline. Share it with the staff member privately now.',
                    ),
                    const SizedBox(height: 18),
                    RvBtn(
                      label: 'Done',
                      filled: true,
                      onTap: () {
                        _shownPassword = '';
                        Navigator.of(context).pop();
                      },
                    ),
                  ]),
                )
              : Padding(
                  key: const ValueKey('form'),
                  padding: const EdgeInsets.fromLTRB(22, 10, 22, 22),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    _col('Sign-in email', RvField(controller: _email, hint: 'staff@example.com', icon: LucideIcons.mail, keyboard: TextInputType.emailAddress, error: _errors['email'], autofillHints: const [AutofillHints.email]), required: true),
                    const SizedBox(height: 14),
                    _twoCol(
                      _col(
                        'Password',
                        RvField(
                          controller: _pass,
                          hint: 'At least 8 characters',
                          icon: LucideIcons.lock,
                          obscure: !_show,
                          error: _errors['pass'],
                          autofillHints: const [AutofillHints.newPassword],
                          trailing: IconButton(
                            tooltip: tr(_show ? 'Hide password' : 'Show password'),
                            icon: Icon(_show ? LucideIcons.eyeOff : LucideIcons.eye, size: 15, color: AppColors.textTertiary),
                            onPressed: () => setState(() => _show = !_show),
                          ),
                        ),
                        required: true,
                      ),
                      _col('Confirm password', RvField(controller: _pass2, hint: 'Repeat password', icon: LucideIcons.lock, obscure: !_show, error: _errors['pass2']), required: true),
                    ),
                    const SizedBox(height: 8),
                    Align(alignment: AlignmentDirectional.centerStart, child: RvBtn(label: 'Generate strong password', icon: LucideIcons.sparkles, color: AppColors.textSecondary, onTap: _generate)),
                    const SizedBox(height: 18),
                    const RvLabel('Permissions', required: true),
                    if (_errors['perms'] != null) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(_errors['perms']!, style: rvInter(11, c: RvC.down))),
                    PermissionEditor(value: _perms, grantable: grantable, onChanged: (v) => setState(() => _perms = v)),
                    const SizedBox(height: 12),
                    const RvMiniNote(
                      icon: LucideIcons.shieldCheck,
                      text: 'The account is created in Firebase Authentication with a separate app instance, so you stay signed in. The password is never written to the database. Staff use it from “Switch user”.',
                    ),
                    const SizedBox(height: 20),
                    Row(children: [
                      Expanded(child: RvBtn(label: 'Cancel', color: AppColors.textSecondary, onTap: _busy ? null : () => Navigator.of(context).pop())),
                      const SizedBox(width: 10),
                      Expanded(child: RvBtn(label: _busy ? 'Creating…' : 'Create Sign In', icon: LucideIcons.keyRound, filled: true, onTap: _busy ? null : _create)),
                    ]),
                  ]),
                ),
        ),
      ]),
    );
  }
}

class _CredLine extends StatefulWidget {
  const _CredLine({required this.label, required this.value, this.secret = false});
  final String label;
  final String value;
  final bool secret;
  @override
  State<_CredLine> createState() => _CredLineState();
}

class _CredLineState extends State<_CredLine> {
  bool _reveal = false;
  @override
  Widget build(BuildContext context) {
    final shown = widget.secret && !_reveal ? '•' * math.min(14, widget.value.length) : widget.value;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.03), borderRadius: BorderRadius.circular(13), border: Border.all(color: AppColors.hairline)),
      child: Row(children: [
        SizedBox(width: 90, child: Text(widget.label, style: rvInter(11.5, c: AppColors.textTertiary))),
        Expanded(child: SelectableText(shown, style: rvMono(13, c: Colors.white))),
        if (widget.secret) RvIconAction(icon: _reveal ? LucideIcons.eyeOff : LucideIcons.eye, tooltip: _reveal ? 'Hide' : 'Show', onTap: () => setState(() => _reveal = !_reveal)),
        const SizedBox(width: 6),
        RvIconAction(
          icon: LucideIcons.copy,
          tooltip: 'Copy',
          onTap: () async {
            await Clipboard.setData(ClipboardData(text: widget.value));
            if (context.mounted) Toast.show(context, title: 'Copied', tone: StatusTone.positive);
          },
        ),
      ]),
    );
  }
}
