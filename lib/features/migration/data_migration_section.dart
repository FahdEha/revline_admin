// lib/features/migration/data_migration_section.dart
//
// Ayarlar → Veri Taşıma. Sekmeler: İçe aktar · Dışa aktar · Şablonlar · Geçmiş.
// Her şey tarayıcıda işlenir; dosyalar üçüncü taraf hizmetlere gönderilmez, yapay zekâ kullanılmaz.

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/i18n/i18n.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils.dart';
import '../../data/models/finance_models.dart';
import '../../providers/access_guard.dart';
import '../../providers/finance_providers.dart';
import '../../providers/provider1.dart';
import '../../shared/widgets/toast.dart';
import 'data/migration_data.dart';
import 'engine/executor.dart';
import 'engine/exporter.dart';
import 'engine/schema.dart';
import 'ui/import_wizard.dart';
import 'ui/migration_kit.dart';

class DataMigrationSection extends ConsumerStatefulWidget {
  const DataMigrationSection({super.key});

  @override
  ConsumerState<DataMigrationSection> createState() => _DataMigrationSectionState();
}

class _DataMigrationSectionState extends ConsumerState<DataMigrationSection> {
  int tab = 0;

  @override
  Widget build(BuildContext context) {
    ref.watch(accessScopeProvider);
    const tabs = [('Import', Icons.upload_file), ('Export', Icons.download), ('Templates', Icons.description_outlined), ('History', Icons.history)];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (var i = 0; i < tabs.length; i++)
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => tab = i),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: BoxDecoration(
                color: tab == i ? mAccent.withValues(alpha: 0.22) : Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(tabs[i].$2, size: 15, color: tab == i ? mRose : mMuted),
                const SizedBox(width: 7),
                Text(tabs[i].$1, style: mInter(12.5, c: tab == i ? AppColors.textPrimary : mMuted, w: FontWeight.w600)),
              ]),
            ),
          ),
      ]),
      const SizedBox(height: 16),
      // İçe aktarma durumu sekme değişiminde korunur.
      Offstage(offstage: tab != 0, child: const ImportWizard()),
      if (tab == 1) const _ExportTab(),
      if (tab == 2) const _TemplatesTab(),
      if (tab == 3) const _HistoryTab(),
    ]);
  }
}

// ───────────────────────── Dışa aktar ─────────────────────────

class _ExportTab extends ConsumerStatefulWidget {
  const _ExportTab();

  @override
  ConsumerState<_ExportTab> createState() => _ExportTabState();
}

enum _Fmt { xlsx, csv, json }

const _exportEntities = [
  MEntity.customers,
  MEntity.vehicles,
  MEntity.suppliers,
  MEntity.inventory,
  MEntity.appointments,
  MEntity.jobOrders,
  MEntity.invoices,
];

class _ExportTabState extends ConsumerState<_ExportTab> {
  final Set<MEntity> sel = {..._exportEntities};
  _Fmt fmt = _Fmt.xlsx;
  DateTime? from;
  DateTime? to;

  bool _allowed(MEntity e) => AccessGuard.can(exportPermission(e));

  Future<void> _pickDate(bool isFrom) async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDate: (isFrom ? from : to) ?? now,
    );
    if (d != null) setState(() => isFrom ? from = d : to = d);
  }

  String _ds(DateTime? d) => d == null ? 'Any' : '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _export() async {
    try {
      AccessGuard.require(Perms.reportsExport);
      final ents = sel.where(_allowed).toSet();
      for (final e in ents) {
        AccessGuard.require(exportPermission(e));
      }
      if (ents.isEmpty) throw StateError('Choose what to export.');
      if (from != null && to != null && to!.isBefore(from!)) throw StateError('The end date is before the start date.');
      final d = await loadCurrentData(ref);
      final tables = buildExportTables(
        ExportData(customers: d.customers, vehicles: d.vehicles, appointments: d.appointments, jobs: d.jobs, invoices: d.invoices, suppliers: d.suppliers, products: d.products),
        ents,
        from: from,
        to: to,
      );
      final bid = ref.read(activeBranchIdProvider);
      final scope = bid == null || bid.isEmpty ? 'main' : 'branch-$bid';
      final stamp = DateTime.now();
      final base = 'revline_export_${scope}_${_ds(stamp)}';
      switch (fmt) {
        case _Fmt.xlsx:
          downloadBytes(tablesToXlsx(tables), '$base.xlsx', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
        case _Fmt.csv:
          if (tables.length == 1) {
            downloadBytes(tableToCsvBytes(tables.first), '$base.csv', 'text/csv');
          } else {
            downloadBytes(
              zipFiles({for (final t in tables) '${t.name.toLowerCase().replaceAll(' ', '_')}.csv': tableToCsvBytes(t)}),
              '$base.zip',
              'application/zip',
            );
          }
        case _Fmt.json:
          final json = buildExportJson(tables, scope: scope, at: stamp);
          downloadBytes(Uint8List.fromList(utf8.encode(json)), '$base.json', 'application/json');
      }
      final rows = tables.fold<int>(0, (s, t) => s + t.rows.length);
      if (mounted) Toast.show(context, title: 'Export ready', message: '$rows rows in ${tables.length} tables.');
    } catch (e) {
      if (mounted) Toast.show(context, title: 'Could not export', message: mErr(e), tone: StatusTone.warning);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canExport = AccessGuard.can(Perms.reportsExport);
    return MPanel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const MTitle('Export your data'),
        Text('Exports only the workspace you are viewing (main branch or the selected branch). Column names match the import templates, so the file can be imported again.',
            style: mInter(11.5, c: mMuted, h: 1.45)),
        const SizedBox(height: 12),
        Wrap(spacing: 6, runSpacing: 2, children: [
          for (final e in _exportEntities)
            SizedBox(
              width: 200,
              child: MCheck(
                value: sel.contains(e) && _allowed(e),
                onChanged: _allowed(e) ? (v) => setState(() => v ? sel.add(e) : sel.remove(e)) : null,
                label: e == MEntity.invoices ? 'Invoices (with lines & payments)' : e.label,
              ),
            ),
        ]),
        const SizedBox(height: 12),
        Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text('Dates (appointments, job orders, invoices):', style: mInter(12, c: AppColors.textPrimary)),
          MBtn(dense: true, label: 'From: ${_ds(from)}', color: AppColors.cyan, onTap: () => _pickDate(true)),
          MBtn(dense: true, label: 'To: ${_ds(to)}', color: AppColors.cyan, onTap: () => _pickDate(false)),
          if (from != null || to != null) MBtn(dense: true, label: 'Clear', color: AppColors.textSecondary, onTap: () async => setState(() => from = to = null)),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          MDropdown<_Fmt>(
            width: 300,
            value: fmt,
            items: const [
              (_Fmt.xlsx, 'Excel workbook (.xlsx) — one sheet per type'),
              (_Fmt.csv, 'CSV (.zip with one file per type)'),
              (_Fmt.json, 'JSON with nested relationships'),
            ],
            onChanged: (v) => setState(() => fmt = v ?? fmt),
          ),
          const SizedBox(width: 12),
          MBtn(label: 'Export', icon: Icons.download, filled: true, onTap: canExport && sel.any(_allowed) ? _export : null),
        ]),
        if (!canExport) ...[const SizedBox(height: 10), const MNote('You need the “Export reports” permission to export data.', color: AppColors.amber)],
      ]),
    );
  }
}

// ───────────────────────── Şablonlar ─────────────────────────

class _TemplatesTab extends StatelessWidget {
  const _TemplatesTab();

  @override
  Widget build(BuildContext context) {
    const xlsxMime = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      MPanel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const MTitle('Complete migration template'),
          Text('One workbook (or JSON file) with every type of data and linked example rows. Keep your old system’s IDs in the external_id / *_id columns so records stay connected.',
              style: mInter(11.5, c: mMuted, h: 1.45)),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            MBtn(label: 'Excel workbook', icon: Icons.grid_on, filled: true, onTap: () async => downloadBytes(templateXlsx(kTemplateEntities, t: tr), 'revline_migration_template.xlsx', xlsxMime)),
            MBtn(
              label: 'JSON',
              icon: Icons.data_object,
              color: AppColors.plasma,
              onTap: () async => downloadBytes(Uint8List.fromList(utf8.encode(templateJson(kTemplateEntities, t: tr))), 'revline_migration_template.json', 'application/json'),
            ),
          ]),
        ]),
      ),
      const SizedBox(height: 14),
      MPanel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const MTitle('Single-category templates'),
          for (final e in kTemplateEntities)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(e.label, style: mInter(12.5, c: AppColors.textPrimary, w: FontWeight.w600)),
                    Text('Required: ${schemaOf(e).fields.where((f) => f.required && !f.exportOnly).map((f) => f.key).join(', ')}', style: mInter(10.5, c: mFaint)),
                  ]),
                ),
                MBtn(dense: true, label: 'Excel', color: AppColors.jade, onTap: () async => downloadBytes(templateXlsx([e], t: tr), '${templateFileBase(e)}.xlsx', xlsxMime)),
                const SizedBox(width: 6),
                MBtn(dense: true, label: 'CSV', color: AppColors.cyan, onTap: () async => downloadBytes(templateCsv(e), '${templateFileBase(e)}.csv', 'text/csv')),
                const SizedBox(width: 6),
                MBtn(
                  dense: true,
                  label: 'JSON',
                  color: AppColors.plasma,
                  onTap: () async => downloadBytes(Uint8List.fromList(utf8.encode(templateJson([e], t: tr))), '${templateFileBase(e)}.json', 'application/json'),
                ),
              ]),
            ),
        ]),
      ),
    ]);
  }
}

// ───────────────────────── Geçmiş ─────────────────────────

class _HistoryTab extends ConsumerWidget {
  const _HistoryTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final batches = ref.watch(migrationBatchesProvider);
    return batches.when(
      loading: () => const MPanel(child: Center(child: CircularProgressIndicator(color: mRose))),
      error: (e, _) => MPanel(child: MNote('Could not load import history: ${mErr(e)}', color: AppColors.amber)),
      data: (list) => MPanel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          MTitle('Import history (${list.length})'),
          if (list.isEmpty) Text('No imports yet in this workspace.', style: mInter(12, c: mMuted)),
          for (final b in list) _BatchTile(b),
        ]),
      ),
    );
  }
}

class _BatchTile extends ConsumerWidget {
  const _BatchTile(this.b);
  final MigrationBatchInfo b;

  Color get _color => switch (b.status) {
        'completed' => AppColors.jade,
        'rolled_back' || 'partially_rolled_back' => AppColors.plasma,
        'failed' => AppColors.crimson,
        _ => AppColors.amber,
      };

  String _date(int ms) {
    if (ms <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _errors(BuildContext context, WidgetRef ref) async {
    try {
      final ctx = await buildMigrationContext(ref);
      final rows = await loadBatchErrors(ref.read(migrationStoreProvider), ctx, b.id);
      final t = ExportTable(null, 'Errors', ['file', 'sheet_or_collection', 'location', 'entity', 'severity', 'code', 'field'], [
        for (final r in rows) [r['file'], r['src'], mt(r['loc'] ?? ''), tr(r['e'] ?? ''), r['sev'], r['code'], r['field']],
      ]);
      downloadBytes(tableToCsvBytes(t), 'revline_import_errors_${b.id}.csv', 'text/csv');
    } catch (e) {
      if (context.mounted) Toast.show(context, title: 'Could not download', message: mErr(e), tone: StatusTone.warning);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perEntity = b.perEntity;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.04), borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          MChip(b.statusLabel, color: _color),
          const SizedBox(width: 8),
          MChip(b.mode == 'single' ? 'One category' : 'Full migration', color: AppColors.cyan),
          const Spacer(),
          Text(_date(b.createdAt), style: mMono(10.5, c: mFaint)),
        ]),
        const SizedBox(height: 6),
        Text(b.files.join(', '), style: mInter(12, c: AppColors.textPrimary, w: FontWeight.w600)),
        Text(
          '${b.total('created')} created · ${b.total('usedExisting') + b.total('alreadyImported')} linked/already imported · ${b.total('skipped')} skipped · ${b.total('failed')} failed${b.userName.isEmpty ? '' : ' · by ${b.userName}'}',
          style: mInter(11, c: mMuted),
        ),
        if (perEntity.isNotEmpty)
          Text(
            perEntity.entries.map((e) => '${tr(MEntity.values.where((x) => x.name == e.key).firstOrNull?.label ?? e.key)}: ${e.value['created'] ?? 0}').join(' · '),
            style: mInter(10.5, c: mFaint),
          ),
        if (b.rollback.isNotEmpty) Text('Rolled back ${_date((b.rollback['at'] as num?)?.toInt() ?? 0)}: ${b.rollback['removed']} removed, ${b.rollback['kept']} kept.', style: mInter(10.5, c: AppColors.plasma)),
        if (b.fatal.isNotEmpty) Text(mt(b.fatal), style: mInter(11, c: AppColors.crimson)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          MBtn(dense: true, label: 'Error report', icon: Icons.download, color: AppColors.cyan, onTap: () => _errors(context, ref)),
          if (b.canRollBack && b.total('created') > 0)
            MBtn(
              dense: true,
              label: 'Roll back',
              icon: Icons.undo,
              color: AppColors.crimson,
              onTap: canRollback()
                  ? () async => showDialog<void>(context: context, barrierDismissible: false, builder: (_) => _RollbackDialog(b))
                  : null,
            ),
        ]),
      ]),
    );
  }
}

class _RollbackDialog extends ConsumerStatefulWidget {
  const _RollbackDialog(this.b);
  final MigrationBatchInfo b;

  @override
  ConsumerState<_RollbackDialog> createState() => _RollbackDialogState();
}

class _RollbackDialogState extends ConsumerState<_RollbackDialog> {
  RollbackPlan? plan;
  RollbackService? svc;
  String? error;
  bool sure = false;
  bool running = false;
  (int, int)? prog;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final ctx = await buildMigrationContext(ref);
      final data = await loadCurrentData(ref);
      svc = RollbackService(ref.read(migrationStoreProvider), ctx);
      final p = await svc!.analyze(widget.b.id, referenceIndexFrom(data));
      if (mounted) setState(() => plan = p);
    } catch (e) {
      if (mounted) setState(() => error = mErr(e));
    }
  }

  Future<void> _go() async {
    if (!canRollback()) return;
    setState(() => running = true);
    try {
      final r = await svc!.execute(plan!, onProgress: (d, t) {
        if (mounted) setState(() => prog = (d, t));
      });
      if (!mounted) return;
      Navigator.pop(context);
      Toast.show(context, title: 'Import rolled back', message: '${r.removed} records removed${r.kept > 0 ? ', ${r.kept} kept because they changed or are in use' : ''}.');
    } catch (e) {
      if (mounted) {
        setState(() {
          running = false;
          error = mErr(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = plan;
    final counts = <RollbackStatus, int>{};
    for (final i in p?.items ?? const <RollbackItem>[]) {
      counts[i.status] = (counts[i.status] ?? 0) + 1;
    }
    final removable = p?.removable.length ?? 0;
    return AlertDialog(
      backgroundColor: mMenu,
      title: Text('Roll back this import?', style: mOutfit(16)),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (error != null) MNote(error!, color: AppColors.crimson, icon: Icons.error_outline),
            if (p == null && error == null) const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator(color: mRose))),
            if (p != null) ...[
              Text('Only records created by this import are removed. Records that were edited afterwards or are used by newer records are kept. Nothing else in your workspace is touched.',
                  style: mInter(12, c: AppColors.textSecondary, h: 1.45)),
              const SizedBox(height: 12),
              for (final e in counts.entries) Text('${e.value} · ${tr(e.key.label)}', style: mInter(12, c: e.key == RollbackStatus.removable ? AppColors.crimson : AppColors.textPrimary)),
              if (p.conflicts.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text('Kept records:', style: mInter(11.5, c: mMuted, w: FontWeight.w600)),
                for (final c in p.conflicts.take(12)) Text('• ${tr(c.entity.singular)} ${c.id}: ${c.reason.isEmpty ? tr(c.status.label) : mt(c.reason)}', style: mInter(11, c: mMuted)),
              ],
              const SizedBox(height: 12),
              MCheck(
                value: sure,
                onChanged: running || removable == 0 ? null : (v) => setState(() => sure = v),
                label: 'I understand that $removable imported records will be permanently removed.',
              ),
              if (prog != null) ...[
                const SizedBox(height: 8),
                LinearProgressIndicator(value: prog!.$2 == 0 ? null : prog!.$1 / prog!.$2, color: mRose),
              ],
            ],
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: running ? null : () => Navigator.pop(context), child: Text('Cancel', style: mInter(12.5))),
        TextButton(
          onPressed: p != null && sure && !running && removable > 0 ? _go : null,
          child: Text(running ? 'Rolling back…' : 'Roll back', style: mInter(12.5, c: AppColors.crimson, w: FontWeight.w600)),
        ),
      ],
    );
  }
}
