// lib/features/migration/ui/import_wizard.dart
//
// İçe aktarma sihirbazı: Yükle → Veri kümeleri → Eşleme → Doğrulama → Önizleme ve onay → Yürütme → Sonuç.
// Tam taşıma (çok dosya, karışık biçim) ve tek kategori modları aynı motoru kullanır.
// Açık onay verilmeden hiçbir şey yazılmaz.

import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../core/i18n/i18n.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils.dart';
import '../../../providers/access_guard.dart';
import '../../../providers/provider1.dart';
import '../../../shared/widgets/toast.dart';
import '../data/migration_data.dart';
import '../engine/convert.dart';
import '../engine/executor.dart';
import '../engine/exporter.dart';
import '../engine/mapper.dart';
import '../engine/parsers.dart';
import '../engine/plan.dart';
import '../engine/profiles.dart';
import '../engine/schema.dart';
import '../engine/source.dart';
import 'migration_kit.dart';

enum _Step { upload, datasets, mapping, review, confirm, running, done }

const _stepLabels = ['Upload', 'Data', 'Mapping', 'Validation', 'Confirm', 'Import', 'Result'];

class ImportWizard extends ConsumerStatefulWidget {
  const ImportWizard({super.key});

  @override
  ConsumerState<ImportWizard> createState() => _ImportWizardState();
}

class _ImportWizardState extends ConsumerState<ImportWizard> {
  _Step step = _Step.upload;
  bool fullMode = true;
  MEntity singleEntity = MEntity.customers;

  final List<ParsedFile> files = [];
  final List<String> fileErrors = [];
  final List<DatasetPlan> plans = [];
  int mapIndex = 0;

  ExistingSnapshot? existing;
  MigrationAnalysis? analysis;
  final AnalysisOptions opts = AnalysisOptions();
  bool creditLoyalty = false;
  bool confirmed = false;
  String? reviewEntityFilter;

  MigrationProgress? progress;
  BatchResult? result;
  MigrationContext? ctx;
  String busy = '';

  // ───────────────────────── Akış ─────────────────────────

  void _reset() => setState(() {
        step = _Step.upload;
        files.clear();
        fileErrors.clear();
        plans.clear();
        mapIndex = 0;
        existing = null;
        analysis = null;
        opts.duplicatePolicy.clear();
        opts.overrides.clear();
        creditLoyalty = false;
        confirmed = false;
        progress = null;
        result = null;
      });

  Future<void> _pick() async {
    final res = await FilePicker.platform.pickFiles(
      allowMultiple: fullMode,
      withData: true,
      type: FileType.custom,
      allowedExtensions: const ['xlsx', 'csv', 'json'],
    );
    if (res == null) return;
    setState(() => busy = 'Reading files…');
    await Future<void>.delayed(const Duration(milliseconds: 30));
    var total = files.fold<int>(0, (s, f) => s + f.sizeBytes);
    for (final f in res.files) {
      if (files.length >= MigrationLimits.maxFiles) {
        fileErrors.add('Only ${MigrationLimits.maxFiles} files can be imported in one session.');
        break;
      }
      if (files.any((x) => x.fileName == f.name)) {
        fileErrors.add('"${f.name}" is already added.');
        continue;
      }
      final bytes = f.bytes;
      if (bytes == null) {
        fileErrors.add('"${f.name}" could not be read by the browser.');
        continue;
      }
      if (total + bytes.length > MigrationLimits.maxSessionBytes) {
        fileErrors.add('"${f.name}" was not added: one session can hold up to ${MigrationLimits.maxSessionBytes ~/ 1048576} MB. Import the rest in another session.');
        continue;
      }
      try {
        final parsed = parseSourceFile(f.name, Uint8List.fromList(bytes), idPrefix: 'f${DateTime.now().microsecondsSinceEpoch}');
        if (parsed.datasets.isEmpty) {
          fileErrors.add('"${f.name}" has no rows to import.');
          continue;
        }
        files.add(parsed);
        total += bytes.length;
      } catch (e) {
        fileErrors.add(mErr(e));
      }
    }
    final records = files.fold<int>(0, (s, f) => s + f.datasets.fold<int>(0, (a, d) => a + d.records.length));
    if (records > MigrationLimits.maxRecordsPerSession) {
      fileErrors.add('These files hold $records records; one session can import up to ${MigrationLimits.maxRecordsPerSession}. Remove a file or split it.');
    }
    if (mounted) setState(() => busy = '');
  }

  int get _recordCount => files.fold<int>(0, (s, f) => s + f.datasets.fold<int>(0, (a, d) => a + d.records.length));

  void _buildPlans() {
    plans.clear();
    final byId = <String, DatasetPlan>{};
    for (final f in files) {
      for (final ds in f.datasets) {
        final parent = ds.parentId == null ? null : byId[ds.parentId];
        final g = guessEntity(ds, parentEntity: parent?.entity);
        final p = DatasetPlan(ds: ds, guessReason: g.reason);
        if (fullMode) {
          p.entity = g.entity;
          p.include = g.entity != null;
        } else {
          p.entity = singleEntity;
          p.include = g.entity == singleEntity || (f.datasets.length == 1 && ds.parentId == null);
        }
        if (p.entity != null) p.mappings = suggestMappings(p.entity!, ds);
        byId[ds.id] = p;
        plans.add(p);
      }
    }
    if (!fullMode && !plans.any((p) => p.include) && plans.isNotEmpty) plans.first.include = true;
  }

  List<DatasetPlan> get _active => plans.where((p) => p.active).toList();

  String? get _datasetsProblem {
    if (_active.isEmpty) return 'Choose at least one sheet or collection to import.';
    final perms = {for (final p in _active) p.entity!};
    for (final e in perms) {
      if (!AccessGuard.can(importPermission(e))) return 'You do not have permission to add ${e.label.toLowerCase()}.';
    }
    return null;
  }

  String? _mappingProblem(DatasetPlan p) {
    if (p.mappings.any((m) => m.status.needsAttention)) return 'Confirm or change the highlighted columns.';
    final schema = schemaOf(p.entity!);
    for (final m in p.mappings.where((m) => m.status.isActive && m.target != null)) {
      final f = schema.field(m.target!);
      if (f != null && (f.type == FType.date || f.type == FType.dateTime) && _dateNeedsChoice(p, m.source)) {
        return tl('Choose the date format for the column "{0}".', [m.source]);
      }
    }
    final miss = missingRequired(p.entity!, p.mappings, hasParentLink: p.ds.parentId != null);
    if (miss.isNotEmpty) return 'Required: ${miss.map((f) => f.label).join(', ')}. Map a column to it or choose another sheet.';
    return null;
  }

  Future<void> _toReview() async {
    setState(() => busy = 'Checking your data against REVLINE…');
    await Future<void>.delayed(const Duration(milliseconds: 30));
    try {
      ctx ??= await buildMigrationContext(ref);
      final store = ref.read(migrationStoreProvider);
      final data = await loadCurrentData(ref);
      final refs = await loadRefs(store, ctx!);
      existing = snapshotFrom(data, refs);
      _analyze();
      if (mounted) setState(() => step = _Step.review);
    } catch (e) {
      if (mounted) Toast.show(context, title: 'Could not validate', message: mErr(e), tone: StatusTone.warning);
    } finally {
      if (mounted) setState(() => busy = '');
    }
  }

  void _analyze() {
    analysis = analyzePlan(plans, existing!, opts);
    confirmed = false;
  }

  Future<void> _reanalyze() async {
    setState(() => busy = 'Re-checking…');
    await Future<void>.delayed(const Duration(milliseconds: 30));
    _analyze();
    if (mounted) setState(() => busy = '');
  }

  Future<void> _run() async {
    final a = analysis!;
    for (final e in {for (final r in a.records) r.entity}) {
      AccessGuard.require(importPermission(e));
    }
    setState(() {
      step = _Step.running;
      progress = const MigrationProgress('Starting', 0, 1);
    });
    final store = ref.read(migrationStoreProvider);
    final exec = MigrationExecutor(store, ctx!);
    final profileIds = {for (final p in _active) ?p.profileId}.toList();
    final res = await exec.run(
      a,
      existing!,
      options: ExecOptions(creditLoyaltyForInvoices: creditLoyalty, mode: fullMode ? 'full' : 'single', profileIds: profileIds),
      fileNames: [for (final f in files) f.fileName],
      onProgress: (p) {
        if (mounted) setState(() => progress = p);
      },
    );
    final profiles = ref.read(mappingProfilesProvider).asData?.value ?? const <MappingProfile>[];
    unawaited(ProfileRepository(store, ctx!.merchantId).markUsed(profiles.where((p) => profileIds.contains(p.id))).catchError((_) {}));
    if (mounted) {
      setState(() {
        result = res;
        step = _Step.done;
      });
    }
  }

  // ───────────────────────── Raporlar ─────────────────────────

  void _downloadValidationReport() {
    final a = analysis!;
    final rows = <List<Object?>>[];
    for (final r in a.records) {
      for (final i in r.issues) {
        rows.add([r.plan.ds.fileName, r.plan.ds.label, mt(r.src.location), tr(r.entity.label), r.decision.name, i.severity.name, i.code, i.field, mt(i.message)]);
      }
      if (r.issues.isEmpty && r.decision != Decision.create) {
        rows.add([r.plan.ds.fileName, r.plan.ds.label, mt(r.src.location), tr(r.entity.label), r.decision.name, 'info', 'decision', '', mt(r.decisionReason)]);
      }
    }
    for (final u in a.unmapped) {
      rows.add([u.dataset.fileName, u.dataset.label, tl('column "{0}"', [u.field]), '', 'archived', 'info', u.status.name, '', mt(u.reason)]);
    }
    final t = ExportTable(null, 'Validation', ['file', 'sheet_or_collection', 'location', 'entity', 'decision', 'severity', 'code', 'field', 'message'], rows);
    downloadBytes(tableToCsvBytes(t), 'revline_import_validation.csv', 'text/csv');
  }

  void _downloadResultReport() {
    final r = result!;
    final t = ExportTable(null, 'Result', ['file', 'sheet_or_collection', 'location', 'entity', 'outcome', 'revline_id', 'message'], [
      for (final x in r.results)
        [x.record.plan.ds.fileName, x.record.plan.ds.label, mt(x.record.src.location), tr(x.record.entity.label), x.outcome.name, x.record.newId ?? x.record.duplicate?.existingId ?? '', mt(x.message)],
    ]);
    downloadBytes(tableToCsvBytes(t), 'revline_import_${r.batchId}.csv', 'text/csv');
  }

  // ───────────────────────── Arayüz ─────────────────────────

  @override
  Widget build(BuildContext context) {
    final body = switch (step) {
      _Step.upload => _upload(),
      _Step.datasets => _datasets(),
      _Step.mapping => _mapping(),
      _Step.review => _review(),
      _Step.confirm => _confirm(),
      _Step.running => _running(),
      _Step.done => _done(),
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _stepper(),
      const SizedBox(height: 14),
      if (busy.isNotEmpty) ...[
        MPanel(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: mRose)),
            const SizedBox(width: 12),
            Text(busy, style: mInter(12.5, c: AppColors.textPrimary)),
          ]),
        ),
        const SizedBox(height: 14),
      ],
      body,
    ]);
  }

  Widget _stepper() => Wrap(spacing: 6, runSpacing: 6, children: [
        for (var i = 0; i < _stepLabels.length; i++)
          MChip(
            '${i + 1}. ${_stepLabels[i]}',
            color: i == step.index ? mRose : (i < step.index ? AppColors.jade : mFaint),
          ),
      ]);

  Widget _nav({String? back, VoidCallback? onBack, required String next, Future<void> Function()? onNext, String? problem}) => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (problem != null) ...[MNote(problem, color: AppColors.amber, icon: Icons.warning_amber_rounded), const SizedBox(height: 10)],
          Row(children: [
            if (onBack != null) MBtn(label: back ?? 'Back', icon: Icons.chevron_left, color: AppColors.textSecondary, onTap: () async => onBack()),
            const Spacer(),
            MBtn(label: next, icon: Icons.chevron_right, filled: true, onTap: problem == null && busy.isEmpty ? onNext : null),
          ]),
        ]),
      );

  // 1) Yükle
  Widget _upload() {
    final canNext = files.isNotEmpty && _recordCount <= MigrationLimits.maxRecordsPerSession;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      MPanel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const MTitle('What do you want to import?'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            _modeTile(true, 'Full migration', 'Several files (Excel, CSV, JSON together). Customers, vehicles, history and invoices are linked across files.', Icons.all_inclusive),
            _modeTile(false, 'One category', 'A single file with one kind of data, for example only customers.', Icons.filter_1),
          ]),
          if (!fullMode) ...[
            const SizedBox(height: 12),
            MDropdown<MEntity>(
              width: 280,
              value: singleEntity,
              items: [for (final e in MEntity.values) (e, e.label)],
              onChanged: (v) => setState(() => singleEntity = v ?? singleEntity),
            ),
          ],
          const SizedBox(height: 16),
          Row(children: [
            MBtn(label: files.isEmpty ? 'Choose files' : 'Add files', icon: Icons.upload_file, filled: files.isEmpty, onTap: _pick),
            const SizedBox(width: 10),
            Expanded(child: Text('Excel .xlsx, CSV or JSON · up to ${MigrationLimits.maxFileBytes ~/ 1048576} MB per file. Files are read in your browser and are not sent to any outside service.', style: mInter(11, c: mFaint, h: 1.4))),
          ]),
        ]),
      ),
      if (files.isNotEmpty || fileErrors.isNotEmpty) ...[
        const SizedBox(height: 14),
        MPanel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            MTitle('Files (${files.length})'),
            for (final f in files)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(children: [
                  MChip(f.format.name.toUpperCase(), color: AppColors.cyan),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(f.fileName, style: mInter(12.5, c: AppColors.textPrimary, w: FontWeight.w600)),
                      Text('${f.datasets.length} ${f.datasets.length == 1 ? 'table' : 'tables'} · ${f.datasets.fold<int>(0, (s, d) => s + d.records.length)} records · ${(f.sizeBytes / 1024).toStringAsFixed(0)} KB', style: mInter(11, c: mMuted)),
                      for (final w in [...f.warnings, for (final d in f.datasets) ...d.warnings].take(4)) Text('• ${mt(w)}', style: mInter(10.5, c: AppColors.amber)),
                    ]),
                  ),
                  IconButton(
                    tooltip: 'Remove',
                    icon: const Icon(Icons.close, size: 16, color: mMuted),
                    onPressed: () => setState(() => files.remove(f)),
                  ),
                ]),
              ),
            for (final e in fileErrors) Padding(padding: const EdgeInsets.only(top: 6), child: MNote(e, color: AppColors.crimson, icon: Icons.error_outline)),
          ]),
        ),
      ],
      _nav(
        next: 'Continue',
        problem: files.isEmpty ? null : (canNext ? null : 'Too many records for one session.'),
        onNext: canNext
            ? () async {
                _buildPlans();
                setState(() {
                  fileErrors.clear();
                  step = _Step.datasets;
                });
              }
            : null,
      ),
    ]);
  }

  Widget _modeTile(bool full, String title, String sub, IconData icon) {
    final sel = fullMode == full;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: files.isNotEmpty ? null : () => setState(() => fullMode = full),
      child: Container(
        width: 290,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: sel ? mAccent.withValues(alpha: 0.16) : Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: sel ? mRose.withValues(alpha: 0.6) : Colors.transparent),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 18, color: sel ? mRose : mMuted),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: mOutfit(13.5)),
              const SizedBox(height: 2),
              Text(sub, style: mInter(11, c: mMuted, h: 1.4)),
            ]),
          ),
        ]),
      ),
    );
  }

  // 2) Veri kümeleri
  Widget _datasets() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      MPanel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const MTitle('What is in each sheet / collection?'),
          Text('We guessed the type of data from names and column headers. Change anything that is wrong. Records are imported in a safe order: customers, vehicles, suppliers, inventory, appointments, job orders, service history, invoices.',
              style: mInter(11.5, c: mMuted, h: 1.45)),
          const SizedBox(height: 12),
          for (final p in plans) _datasetRow(p),
        ]),
      ),
      _nav(
        onBack: () => setState(() => step = _Step.upload),
        next: 'Map columns',
        problem: _datasetsProblem,
        onNext: () async => setState(() {
          mapIndex = 0;
          step = _Step.mapping;
        }),
      ),
    ]);
  }

  Widget _datasetRow(DatasetPlan p) {
    final ds = p.ds;
    final isChild = ds.parentId != null;
    return Padding(
      padding: EdgeInsetsDirectional.only(top: 8, start: isChild ? 22 : 0),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: p.include ? 0.06 : 0.02), borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          Checkbox(
            value: p.include,
            activeColor: mAccent,
            onChanged: (v) => setState(() {
              p.include = v ?? false;
              if (p.include && p.entity == null) p.remap(fullMode ? MEntity.customers : singleEntity);
            }),
          ),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(ds.format == SourceFormat.csv ? ds.fileName : '${ds.fileName} › ${ds.label}', style: mInter(12.5, c: AppColors.textPrimary, w: FontWeight.w600)),
              Text('${ds.records.length} records · ${ds.headers.length} columns${isChild ? ' · nested inside its parent' : ''}', style: mInter(11, c: mMuted)),
              if (p.guessReason.isNotEmpty) Text(mt(p.guessReason), style: mInter(10.5, c: mFaint)),
            ]),
          ),
          const SizedBox(width: 10),
          MDropdown<MEntity>(
            width: 190,
            value: p.entity,
            hint: 'Not recognised',
            items: [for (final e in MEntity.values) (e, e.label)],
            onChanged: (v) {
              if (v == null) return;
              setState(() {
                p.remap(v);
                p.include = true;
              });
            },
          ),
        ]),
      ),
    );
  }

  // 3) Eşleme
  Widget _mapping() {
    final act = _active;
    if (mapIndex >= act.length) mapIndex = 0;
    final p = act[mapIndex];
    final schema = schemaOf(p.entity!);
    final profiles = ref.watch(mappingProfilesProvider).asData?.value ?? const <MappingProfile>[];
    final ranked = rankProfiles(profiles.where((x) => x.entity == p.entity), p);
    final problems = {for (final x in act) x: _mappingProblem(x)};
    final firstProblem = problems.entries.where((e) => e.value != null).firstOrNull;
    final used = activeTargets(p.mappings);
    final attention = p.mappings.where((m) => m.status == MapStatus.suggested).length;

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (var i = 0; i < act.length; i++)
          InkWell(
            onTap: () => setState(() => mapIndex = i),
            child: MChip(
              '${act[i].entity!.label} · ${act[i].ds.label}',
              color: i == mapIndex ? mRose : (problems[act[i]] == null ? AppColors.jade : AppColors.amber),
              icon: problems[act[i]] == null ? Icons.check : Icons.warning_amber_rounded,
            ),
          ),
      ]),
      const SizedBox(height: 12),
      MPanel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          MTitle(
            '${p.ds.format == SourceFormat.csv ? p.ds.fileName : '${p.ds.fileName} › ${p.ds.label}'} ${I18n.isArabic ? '←' : '→'} ${tr(p.entity!.label)}',
            trailing: attention > 0
                ? MBtn(
                    dense: true,
                    label: 'Confirm $attention suggestion${attention == 1 ? '' : 's'}',
                    icon: Icons.done_all,
                    onTap: () async => setState(() {
                      for (final m in p.mappings) {
                        confirmSuggestion(m);
                      }
                    }),
                  )
                : null,
          ),
          if (schema.notes.isNotEmpty) ...[MNote(schema.notes), const SizedBox(height: 10)],
          _profileBar(p, ranked),
          const SizedBox(height: 10),
          for (final m in p.mappings) _mappingRow(p, m, schema, used),
        ]),
      ),
      _nav(
        onBack: () => setState(() => step = _Step.datasets),
        next: 'Validate data',
        problem: firstProblem == null ? null : '${firstProblem.key.entity!.label} (${firstProblem.key.ds.label}): ${firstProblem.value}',
        onNext: _toReview,
      ),
    ]);
  }

  Widget _profileBar(DatasetPlan p, List<ProfileMatch> ranked) {
    return Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
      if (p.profileName != null) MChip('Profile: ${p.profileName}', color: AppColors.plasma, icon: Icons.bookmark),
      if (ranked.isNotEmpty)
        MDropdown<String>(
          width: 260,
          value: null,
          hint: 'Apply a saved mapping profile',
          items: [for (final r in ranked) (r.profile.id, '${r.profile.name} · ${(r.score * 100).round()}% match')],
          onChanged: (id) {
            final r = ranked.firstWhere((x) => x.profile.id == id);
            setState(() => applyProfile(p, r.profile));
            Toast.show(context,
                title: 'Profile applied',
                message: r.exact ? 'All columns matched.' : '${r.matched} columns matched. ${r.extra.length} new columns were suggested automatically.');
          },
        ),
      MBtn(
        dense: true,
        label: 'Save mapping as profile',
        icon: Icons.bookmark_add_outlined,
        color: AppColors.plasma,
        onTap: () async {
          if (!AccessGuard.can(importPermission(p.entity!))) return;
          final name = await _askName(p.profileName ?? '${p.entity!.label} — ${p.ds.fileName}');
          if (name == null) return;
          try {
            final mid = ref.read(currentMerchantIdProvider);
            final existing = (ref.read(mappingProfilesProvider).asData?.value ?? const <MappingProfile>[]).where((x) => x.id == p.profileId).firstOrNull;
            final saved = await ProfileRepository(ref.read(migrationStoreProvider), mid).save(p, name, replace: existing?.name == name ? existing : null);
            setState(() {
              p.profileId = saved.id;
              p.profileName = saved.name;
            });
            if (mounted) Toast.show(context, title: 'Profile saved', message: 'Use it next time you import from the same system.');
          } catch (e) {
            if (mounted) Toast.show(context, title: 'Could not save profile', message: mErr(e), tone: StatusTone.warning);
          }
        },
      ),
    ]);
  }

  Future<String?> _askName(String initial) async {
    final c = TextEditingController(text: initial);
    final r = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: mMenu,
        title: Text('Profile name', style: mOutfit(15)),
        content: TextField(controller: c, autofocus: true, style: mInter(13, c: AppColors.textPrimary)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text('Cancel', style: mInter(12.5))),
          TextButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: Text('Save', style: mInter(12.5, c: mRose, w: FontWeight.w600))),
        ],
      ),
    );
    c.dispose();
    return (r == null || r.isEmpty) ? null : r;
  }

  Color _statusColor(MapStatus s) => switch (s) {
        MapStatus.auto => AppColors.jade,
        MapStatus.confirmed => AppColors.jade,
        MapStatus.suggested => AppColors.amber,
        MapStatus.ambiguous => AppColors.crimson,
        MapStatus.unsupported => AppColors.plasma,
        MapStatus.unmapped || MapStatus.ignored => mMuted,
      };

  Widget _mappingRow(DatasetPlan p, FieldMapping m, EntitySchema schema, Set<String> used) {
    final samples = p.ds.samples(m.source);
    final f = m.target == null ? null : schema.field(m.target!);
    final col = p.ds.records.map((r) => r.values[m.source]);
    final isDate = f != null && (f.type == FType.date || f.type == FType.dateTime);
    final isNum = f != null && (f.type == FType.money || f.type == FType.decimal || f.type == FType.integer);
    final needNum = isNum && m.status.isActive && numberStyleAmbiguous(col);
    final targets = <(String?, String)>[
      (null, '— Do not import (keep in archive)'),
      for (final x in schema.fields.where((x) => !x.exportOnly))
        (x.key, '${tr(x.label)}${x.required ? ' *' : ''}'),
    ];
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: m.status.needsAttention ? AppColors.amber.withValues(alpha: 0.07) : Colors.white.withValues(alpha: 0.035),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            flex: 5,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(m.source, style: mInter(12.5, c: AppColors.textPrimary, w: FontWeight.w600)),
              if (samples.isNotEmpty) Text(samples.map((s) => '$s').join('  ·  '), maxLines: 1, overflow: TextOverflow.ellipsis, style: mMono(10.5, c: mFaint)),
            ]),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 5,
            child: MDropdown<String?>(
              value: m.status.isActive || m.status == MapStatus.suggested ? m.target : null,
              hint: m.status == MapStatus.ambiguous ? 'Choose: ${m.candidates.map((c) => schema.field(c)?.label ?? c).join(' / ')}' : 'Not imported',
              items: targets,
              onChanged: (v) => setState(() => setManualMapping(p.mappings, m.source, v)),
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 150,
            child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              MChip(m.status.label, color: _statusColor(m.status)),
              if (m.status.isActive || m.status == MapStatus.suggested) Text('${m.confidenceLabel} · level ${m.level}', style: mInter(10, c: mFaint)),
            ]),
          ),
        ]),
        if (m.reason.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(mt(m.reason), style: mInter(10.5, c: mMuted))),
        if (m.status == MapStatus.suggested)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              onPressed: () => setState(() => confirmSuggestion(m)),
              child: Text('Confirm', style: mInter(11.5, c: mRose, w: FontWeight.w600)),
            ),
          ),
        if (m.status.isActive && m.target != null && sourcesFor(p.mappings, m.target!).length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              tl('Also filled from: {0}. The first non-empty value is imported; different values are kept in the migration archive.', [
                sourcesFor(p.mappings, m.target!).where((x) => x != m.source).map((x) => '"$x"').join(', '),
              ]),
              style: mInter(10.5, c: AppColors.cyan),
            ),
          ),
        if (isDate && m.status.isActive) _dateControls(p, m),
        if (needNum || p.numberStyles.containsKey(m.source) && isNum)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(children: [
              Expanded(child: Text('Numbers like 1.250 or 1,250 are ambiguous. Which format does this column use?', style: mInter(11, c: AppColors.amber))),
              MDropdown<NumberStyle>(
                width: 220,
                value: p.numberStyles[m.source],
                hint: 'Choose number format',
                items: const [(NumberStyle.dotDecimal, '1,250.50 (dot decimals)'), (NumberStyle.commaDecimal, '1.250,50 (comma decimals)')],
                onChanged: (v) => setState(() => v == null ? p.numberStyles.remove(m.source) : p.numberStyles[m.source] = v),
              ),
            ]),
          ),
      ]),
    );
  }

  // ───────── Tarih biçimi ─────────

  Iterable<Object?> _col(DatasetPlan p, String source) => p.ds.records.map((r) => r.values[source]);

  bool _dateNeedsChoice(DatasetPlan p, String source) {
    if (p.dateFormats.containsKey(source)) return false;
    final col = _col(p, source);
    return inferDateOrder(col) == null && dateOrderNeeded(col);
  }

  String _fmtDate(DateTime d) {
    final hasTime = d.hour != 0 || d.minute != 0;
    return hasTime ? DateFormat.yMMMd().add_Hm().format(d) : DateFormat.yMMMd().format(d);
  }

  List<(DateFmt?, String)> _dateItems(DateOrder? inferred) => [
        (null, inferred == null ? tr('Automatic') : tl('Automatic ({0})', [DateFmt.ofOrder(inferred).pattern])),
        for (final f in DateFmt.values) (f, '${f.pattern}   ${f.example}'),
      ];

  Widget _dateControls(DatasetPlan p, FieldMapping m) {
    final col = _col(p, m.source);
    final inferred = inferDateOrder(col);
    final chosen = p.dateFormats[m.source];
    final need = _dateNeedsChoice(p, m.source);
    final order = chosen?.order ?? inferred;
    final seen = <String>{};
    final samples = <Object?>[];
    for (final v in col) {
      if (isBlankValue(v)) continue;
      if (seen.add('$v') && samples.length < 4) samples.add(v);
    }
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: (need ? AppColors.amber : AppColors.cyan).withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(
              need
                  ? 'Dates in this column can be read in more than one way (for example 01/02/2025). Choose how they are written.'
                  : 'Date format',
              style: mInter(11, c: need ? AppColors.amber : AppColors.textSecondary, w: FontWeight.w600),
            ),
          ),
          MDropdown<DateFmt?>(
            width: 230,
            value: chosen,
            hint: 'Choose date format',
            items: _dateItems(inferred),
            onChanged: (v) => setState(() => v == null ? p.dateFormats.remove(m.source) : p.dateFormats[m.source] = v),
          ),
        ]),
        const SizedBox(height: 6),
        Text('Preview', style: mInter(10, c: mFaint, w: FontWeight.w600)),
        Wrap(spacing: 12, runSpacing: 4, children: [
          for (final v in samples)
            () {
              final c = parseDateValue(v, order: order);
              final ok = c.value != null;
              return Text(
                '${v is DateTime ? _fmtDate(v) : '$v'}  →  ${ok ? _fmtDate(c.value!) : (c.review ? tr('choose a format') : mt(c.error ?? ''))}',
                textDirection: TextDirection.ltr,
                style: mMono(10.5, c: ok ? AppColors.jade : AppColors.amber),
              );
            }(),
        ]),
        if (chosen != null)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              onPressed: () => _applyDateFmtToAll(chosen),
              child: Text('Use this format for all date columns', style: mInter(11, c: mRose, w: FontWeight.w600)),
            ),
          ),
      ]),
    );
  }

  void _applyDateFmtToAll(DateFmt fmt) {
    var applied = 0;
    var skipped = 0;
    for (final p in _active) {
      final schema = schemaOf(p.entity!);
      for (final m in p.mappings.where((m) => m.status.isActive && m.target != null)) {
        final f = schema.field(m.target!);
        if (f == null || (f.type != FType.date && f.type != FType.dateTime)) continue;
        if (dateOrderFits(fmt.order, _col(p, m.source))) {
          p.dateFormats[m.source] = fmt;
          applied++;
        } else {
          skipped++;
        }
      }
    }
    setState(() {});
    Toast.show(context,
        title: 'Date format applied',
        message: skipped == 0
            ? tl('Applied to {0} date columns.', ['$applied'])
            : tl('Applied to {0} date columns. {1} columns contain dates in a different format and were left unchanged.', ['$applied', '$skipped']));
  }

  // 4) Doğrulama
  Widget _review() {
    final a = analysis!;
    final sum = a.summary;
    final unknown = _unknownValues(a);
    final ambiguousDates = _ambiguousDateColumns(a);
    final review = a.records.where((r) => r.decision == Decision.needsReview && r.entity != MEntity.invoiceLines).toList();
    final blocked = a.records.where((r) => r.decision == Decision.blocked).toList();
    final dupEntities = {for (final r in a.records) if (r.duplicate != null && !r.duplicate!.definitive) r.entity};

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      MPanel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          MTitle('Validation', trailing: MBtn(dense: true, label: 'Download report', icon: Icons.download, color: AppColors.cyan, onTap: () async => _downloadValidationReport())),
          Wrap(spacing: 8, runSpacing: 8, children: [
            MStat('records found', '${a.records.where((r) => r.entity != MEntity.invoiceLines).length}'),
            MStat('ready to create', '${a.toCreate}', color: AppColors.jade),
            MStat('need your decision', '${a.needsReview}', color: a.needsReview > 0 ? AppColors.amber : AppColors.textPrimary),
            MStat('will be skipped', '${a.blocked}', color: a.blocked > 0 ? AppColors.crimson : AppColors.textPrimary),
            MStat('unmapped columns (archived)', '${a.unmapped.length}'),
          ]),
          const SizedBox(height: 12),
          _summaryTable(sum),
        ]),
      ),
      if (ambiguousDates.isNotEmpty) ...[
        const SizedBox(height: 14),
        MPanel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const MTitle('Confirm date formats'),
            for (final e in ambiguousDates)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(children: [
                  Expanded(child: Text('${e.$1.ds.label} › "${e.$2}"', style: mInter(12, c: AppColors.textPrimary))),
                  MDropdown<DateFmt?>(
                    width: 240,
                    value: e.$1.dateFormats[e.$2],
                    hint: 'Choose date format',
                    items: _dateItems(null).skip(1).toList(),
                    onChanged: (v) {
                      if (v == null) return;
                      e.$1.dateFormats[e.$2] = v;
                      _reanalyze();
                    },
                  ),
                ]),
              ),
          ]),
        ),
      ],
      if (unknown.isNotEmpty) ...[
        const SizedBox(height: 14),
        MPanel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const MTitle('Unknown values'),
            Text('These values do not match a REVLINE option. Choose what each one means.', style: mInter(11.5, c: mMuted)),
            for (final u in unknown)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(children: [
                  Expanded(child: Text('${tr(u.field.label)}: "${u.raw}" (${u.count}×)', style: mInter(12, c: AppColors.textPrimary))),
                  MDropdown<String>(
                    width: 240,
                    value: null,
                    hint: 'Choose a value',
                    items: [
                      for (final v in u.field.enumValues.keys) (v, v),
                      ('', '— Leave empty'),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      for (final p in u.plans) {
                        p.valueMaps.putIfAbsent(u.field.key, () => {})[enumKey(u.raw)] = v;
                      }
                      _reanalyze();
                    },
                  ),
                ]),
              ),
          ]),
        ),
      ],
      if (dupEntities.isNotEmpty) ...[
        const SizedBox(height: 14),
        MPanel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const MTitle('Possible duplicates'),
            Text('Records that look like ones already in REVLINE (same phone, VIN, plate, SKU or invoice number). Names alone are never treated as a match. A matching phone may still be a different person — review when unsure.',
                style: mInter(11.5, c: mMuted, h: 1.45)),
            for (final e in dupEntities)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(children: [
                  Expanded(child: Text('${e.label}: ${sum[e]?.duplicates ?? 0} possible duplicates', style: mInter(12, c: AppColors.textPrimary))),
                  MDropdown<DuplicatePolicy>(
                    width: 280,
                    value: opts.duplicatePolicy[e] ?? DuplicatePolicy.review,
                    items: [for (final d in DuplicatePolicy.values) (d, d.label)],
                    onChanged: (v) {
                      if (v == null) return;
                      opts.duplicatePolicy[e] = v;
                      _reanalyze();
                    },
                  ),
                ]),
              ),
          ]),
        ),
      ],
      if (review.isNotEmpty) ...[
        const SizedBox(height: 14),
        MPanel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            MTitle('Needs your decision (${review.length})'),
            for (final r in review.take(60)) _reviewRow(r),
            if (review.length > 60) Text('…and ${review.length - 60} more. Use the duplicate options above to decide in bulk, or download the report.', style: mInter(11, c: mMuted)),
          ]),
        ),
      ],
      if (blocked.isNotEmpty) ...[
        const SizedBox(height: 14),
        MPanel(
          tint: AppColors.crimson,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            MTitle('Will be skipped (${blocked.length})'),
            for (final r in blocked.take(40))
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('${mt(r.location)} · ${tr(r.entity.singular)}: ${r.decisionReason.isNotEmpty ? mt(r.decisionReason) : r.issues.where((i) => i.severity == Severity.error).map((i) => mt(i.message)).join('; ')}',
                    style: mInter(11.5, c: AppColors.textSecondary, h: 1.4)),
              ),
            if (blocked.length > 40) Text('…and ${blocked.length - 40} more in the downloadable report.', style: mInter(11, c: mMuted)),
          ]),
        ),
      ],
      if (a.unmapped.isNotEmpty) ...[
        const SizedBox(height: 14),
        MPanel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const MTitle('Columns not imported into REVLINE fields'),
            Text('Nothing is thrown away: these values are stored with each record in the migration archive of this import.', style: mInter(11.5, c: mMuted)),
            const SizedBox(height: 6),
            for (final u in a.unmapped.take(80))
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('${u.dataset.label} › "${u.field}" — ${tr(u.status.label)}${u.reason.isEmpty ? '' : ': ${mt(u.reason)}'}', style: mInter(11, c: AppColors.textSecondary)),
              ),
          ]),
        ),
      ],
      _nav(
        onBack: () => setState(() => step = _Step.mapping),
        next: 'Preview import',
        problem: a.needsReview > 0
            ? '${a.needsReview} records still need a decision.'
            : (a.toCreate == 0 ? 'There is nothing new to import.' : null),
        onNext: () async => setState(() {
          confirmed = false;
          step = _Step.confirm;
        }),
      ),
    ]);
  }

  Widget _summaryTable(Map<MEntity, EntitySummary> sum) {
    final cols = ['Data', 'Found', 'Create', 'Existing', 'Decide', 'Skip', 'Warnings'];
    Widget cell(String s, {bool head = false, Color? c}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 4),
          child: Text(s, style: head ? mInter(10.5, c: mFaint, w: FontWeight.w600) : mInter(12, c: c ?? AppColors.textPrimary)),
        );
    return Table(
      columnWidths: const {0: FlexColumnWidth(2.2)},
      children: [
        TableRow(children: [for (final c in cols) cell(c, head: true)]),
        for (final e in MEntity.values.where(sum.containsKey))
          TableRow(children: [
            cell(e.label),
            cell('${sum[e]!.total}'),
            cell('${sum[e]!.create}', c: AppColors.jade),
            cell('${sum[e]!.useExisting}'),
            cell('${sum[e]!.needsReview}', c: sum[e]!.needsReview > 0 ? AppColors.amber : null),
            cell('${sum[e]!.blocked}', c: sum[e]!.blocked > 0 ? AppColors.crimson : null),
            cell('${sum[e]!.warnings}', c: sum[e]!.warnings > 0 ? AppColors.amber : null),
          ]),
      ],
    );
  }

  Widget _reviewRow(StagedRecord r) {
    final reasons = [
      if (r.duplicate != null)
        r.duplicate!.label.isEmpty
            ? tl('Looks like existing {0}: {1}', [tr(r.entity.singular), mt(r.duplicate!.reason)])
            : tl('Looks like existing {0} "{1}": {2}', [tr(r.entity.singular), r.duplicate!.label, mt(r.duplicate!.reason)]),
      for (final i in r.issues.where((i) => i.severity == Severity.review)) mt(i.message),
      if (r.decisionReason.isNotEmpty && r.duplicate == null) r.decisionReason,
    ];
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.04), borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${tr(r.entity.label)}: ${r.title}', style: mInter(12, c: AppColors.textPrimary, w: FontWeight.w600)),
            Text(mt(r.location), style: mInter(10.5, c: mFaint)),
            for (final s in reasons) Text(s, style: mInter(11, c: AppColors.amber, h: 1.35)),
          ]),
        ),
        if (r.duplicate != null)
          MBtn(dense: true, label: 'Keep existing', color: AppColors.cyan, onTap: () async {
            opts.overrides[r.uid] = Decision.useExisting;
            await _reanalyze();
          }),
        const SizedBox(width: 6),
        if (r.duplicate != null && !r.issues.any((i) => i.severity == Severity.review))
          MBtn(dense: true, label: 'Import as new', color: AppColors.jade, onTap: () async {
            opts.overrides[r.uid] = Decision.create;
            await _reanalyze();
          }),
        const SizedBox(width: 6),
        MBtn(dense: true, label: 'Skip', color: AppColors.textSecondary, onTap: () async {
          opts.overrides[r.uid] = Decision.blocked;
          await _reanalyze();
        }),
      ]),
    );
  }

  List<_Unknown> _unknownValues(MigrationAnalysis a) {
    final out = <String, _Unknown>{};
    for (final r in a.records) {
      for (final i in r.issues.where((i) => i.code == 'unknown_value')) {
        final f = schemaOf(r.entity).field(i.field);
        final raw = r.raw[i.field];
        if (f == null || raw == null) continue;
        final k = '${r.entity.name}|${f.key}|${enumKey('$raw')}';
        final u = out.putIfAbsent(k, () => _Unknown(f, '$raw'));
        u.count++;
        u.plans.add(r.plan);
      }
    }
    return out.values.toList();
  }

  List<(DatasetPlan, String)> _ambiguousDateColumns(MigrationAnalysis a) {
    final out = <String, (DatasetPlan, String)>{};
    for (final r in a.records) {
      for (final i in r.issues.where((i) => i.code == 'ambiguous_date')) {
        final m = r.plan.mappings.where((m) => m.target == i.field && m.status.isActive).firstOrNull;
        if (m != null) out['${r.plan.ds.id}|${m.source}'] = (r.plan, m.source);
      }
    }
    return out.values.toList();
  }

  // 5) Önizleme ve onay
  Widget _confirm() {
    final a = analysis!;
    final sum = a.summary;
    final branchId = ref.watch(activeBranchIdProvider);
    final branches = ref.watch(branchesProvider).asData?.value ?? const [];
    final branchName = branchId == null || branchId.isEmpty
        ? 'your main branch'
        : (branches.where((b) => b.id == branchId).firstOrNull?.name ?? 'the selected branch');
    final hasInvoices = a.records.any((r) => r.entity == MEntity.invoices && r.decision == Decision.create);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      MPanel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const MTitle('Preview'),
          Text('Nothing has been written yet. This is what will be added to $branchName:', style: mInter(12, c: mMuted)),
          const SizedBox(height: 10),
          for (final e in MEntity.values.where((e) => (sum[e]?.create ?? 0) > 0))
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${sum[e]!.create} ${tr(e.label)}', style: mOutfit(13.5, c: AppColors.jade)),
                for (final r in a.of(e).where((r) => r.decision == Decision.create).take(4))
                  Text('• ${r.title}  —  ${r.location}', maxLines: 1, overflow: TextOverflow.ellipsis, style: mInter(11.5, c: AppColors.textSecondary)),
              ]),
            ),
          if (a.records.any((r) => r.decision == Decision.useExisting))
            Text('${a.records.where((r) => r.decision == Decision.useExisting).length} records match existing REVLINE data and will be linked, not duplicated.', style: mInter(11.5, c: mMuted)),
          if (a.blocked > 0) Text('${a.blocked} records will be skipped (see the validation report).', style: mInter(11.5, c: AppColors.amber)),
          const SizedBox(height: 12),
          const MNote(
              'Imported customers are added to your customer list without a customer-app login. Every record is tagged with this import so it can be rolled back safely from History. Existing records are never overwritten.'),
          if (hasInvoices) ...[
            const SizedBox(height: 10),
            MCheck(
              value: creditLoyalty,
              onChanged: (v) => setState(() => creditLoyalty = v),
              label: 'Count paid historical invoices toward loyalty points and total spend (off by default: customer balances come from the customer file).',
            ),
          ],
          const SizedBox(height: 10),
          MCheck(
            value: confirmed,
            onChanged: (v) => setState(() => confirmed = v),
            label: 'I reviewed the preview and want to import ${a.toCreate} records into $branchName.',
          ),
        ]),
      ),
      _nav(
        onBack: () => setState(() => step = _Step.review),
        next: 'Start import',
        problem: confirmed ? null : 'Tick the confirmation to start.',
        onNext: _run,
      ),
    ]);
  }

  // 6) Yürütme
  Widget _running() {
    final p = progress;
    return MPanel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const MTitle('Importing'),
        Text(p?.phase ?? 'Starting', style: mInter(12.5, c: AppColors.textPrimary)),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(value: p == null || p.total == 0 ? null : p.fraction, minHeight: 7, color: mRose, backgroundColor: Colors.white.withValues(alpha: 0.08)),
        ),
        const SizedBox(height: 8),
        if (p != null && p.total > 0) Text('${p.done} / ${p.total}', style: mMono(11, c: mMuted)),
        const SizedBox(height: 10),
        Text('Keep this tab open. If the connection drops, run the same import again: records that were already written are recognised and not duplicated.', style: mInter(11, c: mFaint, h: 1.4)),
      ]),
    );
  }

  // 7) Sonuç
  Widget _done() {
    final r = result!;
    final ok = r.status == 'completed';
    final color = ok ? AppColors.jade : (r.status == 'failed' ? AppColors.crimson : AppColors.amber);
    final by = r.byEntity;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      MPanel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          MTitle(switch (r.status) {
            'completed' => 'Import complete',
            'completed_with_issues' => 'Import complete — some rows were skipped',
            'partial' => 'Import partially complete',
            _ => 'Import failed',
          }),
          if (r.fatal != null) ...[MNote(r.fatal!, color: AppColors.crimson, icon: Icons.error_outline), const SizedBox(height: 10)],
          Wrap(spacing: 8, runSpacing: 8, children: [
            MStat('created', '${r.count(RecordOutcome.created)}', color: AppColors.jade),
            MStat('linked to existing', '${r.count(RecordOutcome.usedExisting)}'),
            MStat('already imported', '${r.count(RecordOutcome.alreadyImported)}'),
            MStat('skipped', '${r.count(RecordOutcome.skipped)}', color: r.count(RecordOutcome.skipped) > 0 ? AppColors.amber : AppColors.textPrimary),
            MStat('failed', '${r.count(RecordOutcome.failed)}', color: r.count(RecordOutcome.failed) > 0 ? AppColors.crimson : AppColors.textPrimary),
          ]),
          const SizedBox(height: 12),
          for (final e in MEntity.values.where(by.containsKey))
            Text('${e.label}: ${by[e]!.entries.map((x) => '${x.value} ${x.key.name}').join(' · ')}', style: mInter(11.5, c: AppColors.textSecondary)),
          const SizedBox(height: 8),
          Text('Batch ${r.batchId}', style: mMono(10.5, c: mFaint)),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            MBtn(label: 'Download result report', icon: Icons.download, color: AppColors.cyan, onTap: () async => _downloadResultReport()),
            MBtn(label: 'New import', icon: Icons.refresh, color: color, filled: true, onTap: () async => _reset()),
          ]),
        ]),
      ),
    ]);
  }
}

class _Unknown {
  _Unknown(this.field, this.raw);
  final FieldDef field;
  final String raw;
  int count = 0;
  final Set<DatasetPlan> plans = {};
}
