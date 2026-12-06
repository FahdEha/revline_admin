import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../../core/constants.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/utils.dart';
import '../../../data/models/models.dart';
import '../../../providers/providers.dart';
import '../../../shared/widgets/kit.dart';
import '../../../shared/widgets/modal.dart';
import '../../../shared/widgets/premium_button.dart';
import '../../../shared/widgets/toast.dart';
import '../../../core/i18n/i18n.dart';

Future<void> showCreateAppointment(BuildContext context) {
  return showSpringDialog<void>(
    context,
    maxWidth: 640,
    builder: (_) => const _CreateAppointmentDialog(),
  );
}

class _CreateAppointmentDialog extends ConsumerStatefulWidget {
  const _CreateAppointmentDialog();

  @override
  ConsumerState<_CreateAppointmentDialog> createState() => _CreateAppointmentDialogState();
}

class _CreateAppointmentDialogState extends ConsumerState<_CreateAppointmentDialog> {
  String? _customerId;
  String? _vehicleId;
  String _service = serviceCatalogue.first;
  DateTime _date = DateTime.now().add(const Duration(days: 1));
  int _hour = 10;
  int _minutes = 60;
  final _notes = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final customers = ref.watch(customersProvider);
    final vehicles = ref.watch(vehiclesProvider);
    final customer = customers.firstWhere((c) => c.id == _customerId, orElse: () => customers.first);
    final customerVehicles = vehicles.where((v) => v.ownerId == customer.id).toList();
    final vehicle = customerVehicles.isNotEmpty
        ? customerVehicles.firstWhere((v) => v.id == _vehicleId, orElse: () => customerVehicles.first)
        : vehicles.first;

    return SpringDialog(
      eyebrow: 'New booking',
      title: 'Create appointment',
      subtitle: 'The customer gets an SMS and a push the moment you save.',
      icon: LucideIcons.calendarClock,
      maxWidth: 640,
      actions: [
        PremiumButton(
          label: 'Cancel',
          kind: ButtonKind.outline,
          dense: true,
          magnetic: false,
          onTap: () => Navigator.of(context).pop(),
        ),
        PremiumButton(
          label: _busy ? 'Saving…' : 'Create booking',
          dense: true,
          magnetic: false,
          onTap: _busy
              ? null
              : () async {
                  setState(() => _busy = true);
                  final start = DateTime(_date.year, _date.month, _date.day, _hour);
                  await ref.read(appointmentsProvider.notifier).add(
                        Appointment(
                          id: 'apt-${DateTime.now().microsecondsSinceEpoch}',
                          customerId: customer.id,
                          customerName: customer.name,
                          vehicleId: vehicle.id,
                          vehicleLabel: vehicle.title,
                          plate: vehicle.plate,
                          service: _service,
                          start: start,
                          durationMinutes: _minutes,
                          status: AppointmentStatus.pending,
                          technician: 'Unassigned',
                          branch: 'Smouha Flagship',
                          price: 1200 + _minutes * 14,
                          notes: _notes.text,
                        ),
                      );
                  if (!context.mounted) return;
                  Navigator.of(context).pop();
                  Toast.show(
                    context,
                    title: 'Appointment created',
                    message: '${customer.name} · ${Fmt.date(start)} at ${Fmt.time(start)}',
                  );
                },
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('CUSTOMER', style: AppTextStyles.micro.copyWith(fontSize: 9.5, letterSpacing: 1.2)),
          const SizedBox(height: 8),
          _Picker(
            value: customer.name,
            subtitle: customer.phone,
            onTap: () => _pickCustomer(customers),
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('VEHICLE', style: AppTextStyles.micro.copyWith(fontSize: 9.5, letterSpacing: 1.2)),
                    const SizedBox(height: 8),
                    _Picker(
                      value: customerVehicles.isEmpty ? vehicle.title : vehicle.title,
                      subtitle: customerVehicles.isEmpty ? vehicle.plate : vehicle.plate,
                      onTap: () => _pickVehicle(customerVehicles.isEmpty ? vehicles : customerVehicles),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('DURATION', style: AppTextStyles.micro.copyWith(fontSize: 9.5, letterSpacing: 1.2)),
                    const SizedBox(height: 8),
                    Segmented<int>(
                      value: _minutes,
                      dense: true,
                      options: const {45: '45m', 60: '1h', 90: '1h30', 120: '2h'},
                      onChanged: (v) => setState(() => _minutes = v),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text('SERVICE', style: AppTextStyles.micro.copyWith(fontSize: 9.5, letterSpacing: 1.2)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final s in serviceCatalogue.take(6))
                GestureDetector(
                  onTap: () => setState(() => _service = s),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                    decoration: BoxDecoration(
                      color: _service == s ? AppColors.aurum.withValues(alpha: 0.1) : Colors.white.withValues(alpha: 0.02),
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(color: _service == s ? AppColors.aurum.withValues(alpha: 0.4) : AppColors.hairline),
                    ),
                    child: Text(
                      s,
                      style: AppTextStyles.micro.copyWith(
                        fontSize: 10.5,
                        color: _service == s ? AppColors.textPrimary : AppColors.textSecondary,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('DATE', style: AppTextStyles.micro.copyWith(fontSize: 9.5, letterSpacing: 1.2)),
                    const SizedBox(height: 8),
                    GestureDetector(
                      onTap: _pickDate,
                      child: Container(
                        height: 44,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0A0D12),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.hairlineStrong),
                        ),
                        child: Row(
                          children: [
                            const Icon(LucideIcons.calendarDays, size: 14, color: AppColors.textTertiary),
                            const SizedBox(width: 9),
                            Text(Fmt.date(_date), style: AppTextStyles.body.copyWith(fontSize: 12.5)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('TIME', style: AppTextStyles.micro.copyWith(fontSize: 9.5, letterSpacing: 1.2)),
                    const SizedBox(height: 8),
                    Container(
                      height: 44,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0A0D12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.hairlineStrong),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<int>(
                          value: _hour,
                          isExpanded: true,
                          dropdownColor: AppColors.slate,
                          icon: const Icon(LucideIcons.chevronDown, size: 14, color: AppColors.textTertiary),
                          style: AppTextStyles.body.copyWith(fontSize: 12.5, color: AppColors.textPrimary),
                          items: [
                            for (var h = 8; h <= 19; h++)
                              DropdownMenuItem(value: h, child: Text(DateFormat('h:mm a').format(DateTime(2026, 1, 1, h)))),
                          ],
                          onChanged: (v) => setState(() => _hour = v ?? 10),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          AppField(controller: _notes, label: 'Notes for the technician', hint: 'Optional', maxLines: 2),
        ],
      ),
    );
  }

  Future<void> _pickCustomer(List<Customer> customers) async {
    final picked = await showSpringDialog<Customer>(
      context,
      maxWidth: 440,
      builder: (_) => _PickerDialog<Customer>(
        title: 'Select customer',
        items: customers.take(24).toList(),
        label: (c) => c.name,
        subtitle: (c) => '${prettyPhone(c.phone)} · ${c.vehicleCount} vehicles',
        onPick: (c) => Navigator.of(context).pop(c),
      ),
    );
    if (picked != null) {
      setState(() {
        _customerId = picked.id;
        _vehicleId = null;
      });
    }
  }

  Future<void> _pickVehicle(List<Vehicle> vehicles) async {
    final picked = await showSpringDialog<Vehicle>(
      context,
      maxWidth: 440,
      builder: (_) => _PickerDialog<Vehicle>(
        title: 'Select vehicle',
        items: vehicles.take(24).toList(),
        label: (v) => v.title,
        subtitle: (v) => '${v.plate} · ${Fmt.number(v.mileage)} km',
        onPick: (v) => Navigator.of(context).pop(v),
      ),
    );
    if (picked != null) setState(() => _vehicleId = picked.id);
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime.now().subtract(const Duration(days: 30)),
      lastDate: DateTime.now().add(const Duration(days: 120)),
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: const ColorScheme.dark(primary: AppColors.aurum, surface: AppColors.slate),
        ),
        child: child!,
      ),
    );
    if (picked != null) setState(() => _date = picked);
  }
}

class _Picker extends StatelessWidget {
  const _Picker({required this.value, required this.subtitle, required this.onTap});

  final String value;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 54,
        padding: const EdgeInsets.symmetric(horizontal: 13),
        decoration: BoxDecoration(
          color: const Color(0xFF0A0D12),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.hairlineStrong),
        ),
        child: Row(
          children: [
            Avatar(name: value, size: 26),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(value, style: AppTextStyles.bodyStrong.copyWith(fontSize: 12)),
                  Text(subtitle, style: AppTextStyles.micro.copyWith(fontSize: 9.5, color: AppColors.textTertiary)),
                ],
              ),
            ),
            const Icon(LucideIcons.chevronDown, size: 14, color: AppColors.textTertiary),
          ],
        ),
      ),
    );
  }
}

class _PickerDialog<T> extends StatelessWidget {
  const _PickerDialog({
    required this.title,
    required this.items,
    required this.label,
    required this.subtitle,
    required this.onPick,
  });

  final String title;
  final List<T> items;
  final String Function(T) label;
  final String Function(T) subtitle;
  final ValueChanged<T> onPick;

  @override
  Widget build(BuildContext context) {
    return SpringDialog(
      title: title,
      maxWidth: 440,
      actions: const [],
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 380),
        child: ListView.separated(
          shrinkWrap: true,
          itemCount: items.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (context, i) => GestureDetector(
            onTap: () => onPick(items[i]),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  Avatar(name: label(items[i]), size: 26),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label(items[i]), style: AppTextStyles.body.copyWith(fontSize: 12, color: AppColors.textPrimary)),
                        Text(subtitle(items[i]), style: AppTextStyles.micro.copyWith(fontSize: 9.5, color: AppColors.textTertiary)),
                      ],
                    ),
                  ),
                  const Icon(LucideIcons.arrowRight, size: 12, color: AppColors.textTertiary),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
