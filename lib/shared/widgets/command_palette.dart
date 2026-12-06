import 'dart:ui';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../core/animations.dart';
import '../../core/constants.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../providers/providers.dart';
import '../../providers/provider1.dart' as branch_scope;
import '../../providers/finance_providers.dart';
import '../../core/i18n/i18n.dart';

class _Command {
  const _Command({
    required this.label,
    required this.group,
    this.icon,
    this.hint,
    this.path,
    this.action,
  });

  final String label;
  final String group;
  final IconData? icon;
  final String? hint;
  final String? path;
  final void Function(BuildContext, WidgetRef)? action;
}

/// ⌘K palette.
///
/// Opens as an overlay (see `AppShell`), traps focus in its field, and supports
/// arrow keys, enter and escape. Jump targets are generated from the same
/// navigation model as the sidebar, so a new page appears here for free.
class CommandPalette extends ConsumerStatefulWidget {
  const CommandPalette({super.key});

  @override
  ConsumerState<CommandPalette> createState() => _CommandPaletteState();
}

class _CommandPaletteState extends ConsumerState<CommandPalette> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  int _index = 0;
  String _query = '';

  late final List<_Command> _all = [
    for (final item in allNavItems)
      _Command(label: item.label, group: 'Navigate', icon: item.icon, hint: item.hint, path: item.path),
    const _Command(
      label: 'Upgrade subscription',
      group: 'Actions',
      icon: LucideIcons.sparkles,
      hint: 'Plans & billing',
      path: '/app/subscription',
    ),
    const _Command(
      label: 'Copy service code',
      group: 'Actions',
      icon: LucideIcons.qrCode,
      hint: 'Share with customers',
      path: '/app/code',
    ),
    const _Command(
      label: 'Create appointment',
      group: 'Actions',
      icon: LucideIcons.plus,
      hint: 'New booking',
      path: '/app/appointments',
    ),
    const _Command(
      label: 'Export monthly report',
      group: 'Actions',
      icon: LucideIcons.download,
      hint: 'Excel / PDF',
      path: '/app/reports',
    ),
    _Command(
      label: 'Switch user',
      group: 'Session',
      icon: LucideIcons.repeat,
      hint: 'Staff or owner sign-in',
      action: (context, ref) async => ref.read(staffSignInOpenProvider.notifier).state = true,
    ),
    _Command(
      label: 'Sign out',
      group: 'Session',
      icon: LucideIcons.logOut,
      action: (context, ref) async {
        // Önceden yalnızca demo oturumu kapatılıyordu; Firebase oturumu açık kaldığı için
        // yönlendirici kullanıcıyı panele geri gönderiyordu.
        ref.read(sessionProvider.notifier).signOut();
        await branch_scope.signOutAndReset(ref);
        if (context.mounted) context.go('/login');
      },
    ),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Personel modunda yalnızca izinli sayfalara giden komutlar listelenir.
  List<_Command> get _visible {
    final scope = ref.read(accessScopeProvider);
    return [for (final c in _all) if (c.path == null || scope.canRoute(c.path!)) c];
  }

  List<_Command> get _results {
    final all = _visible;
    if (_query.trim().isEmpty) return all.take(9).toList();
    final q = _query.toLowerCase();
    final scored = <(int, _Command)>[];
    for (final c in all) {
      final label = c.label.toLowerCase();
      var score = -1;
      if (label.startsWith(q)) {
        score = 100;
      } else if (label.contains(q)) {
        score = 70 - label.indexOf(q);
      } else if ((c.hint ?? '').toLowerCase().contains(q)) {
        score = 30;
      } else if (c.group.toLowerCase().contains(q)) {
        score = 10;
      }
      if (score > 0) scored.add((score, c));
    }
    scored.sort((a, b) => b.$1.compareTo(a.$1));
    return scored.map((e) => e.$2).toList();
  }

  void _run(_Command c) {
    ref.read(shellProvider.notifier).setPalette(false);
    if (c.path != null) context.go(c.path!);
    c.action?.call(context, ref);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final results = _results;
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      ref.read(shellProvider.notifier).setPalette(false);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      setState(() => _index = (min(_index + 1, results.length - 1)));
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      setState(() => _index = (_index - 1).clamp(0, results.length - 1));
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter) {
      if (results.isNotEmpty) _run(results[_index]);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  int min(int a, int b) => a < b ? a : b;

  @override
  Widget build(BuildContext context) {
    final results = _results;
    final width = MediaQuery.sizeOf(context).width.clamp(320.0, 640.0);

    final content = Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: () => ref.read(shellProvider.notifier).setPalette(false),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 9, sigmaY: 9),
                child: Container(color: Colors.black.withValues(alpha: 0.45)),
              ),
            ),
          ),
          Align(
            alignment: const Alignment(0, -0.55),
            child: Focus(
              onKeyEvent: _onKey,
              child: SizedBox(
                width: width,
                child: Material(
                  color: Colors.transparent,
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFF12161D), Color(0xFF0A0C11)],
                      ),
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(color: AppColors.hairlineStrong),
                      boxShadow: [
                        BoxShadow(color: Colors.black.withValues(alpha: 0.7), blurRadius: 70, offset: const Offset(0, 30)),
                        BoxShadow(color: AppColors.aurum.withValues(alpha: 0.06), blurRadius: 90, spreadRadius: -30),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
                          child: Row(
                            children: [
                              const Icon(LucideIcons.search, size: 15, color: AppColors.textTertiary),
                              const SizedBox(width: 11),
                              Expanded(
                                child: TextField(
                                  controller: _controller,
                                  focusNode: _focus,
                                  cursorColor: AppColors.aurum,
                                  style: AppTextStyles.body.copyWith(fontSize: 14, color: AppColors.textPrimary),
                                  decoration: InputDecoration(
                                    isDense: true,
                                    filled: false,
                                    border: InputBorder.none,
                                    hintText: tr('Jump to a page, run an action…'),
                                    hintStyle: AppTextStyles.body.copyWith(fontSize: 14, color: AppColors.textDisabled),
                                    contentPadding: EdgeInsets.zero,
                                  ),
                                  onChanged: (v) => setState(() {
                                    _query = v;
                                    _index = 0;
                                  }),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                decoration: BoxDecoration(
                                  border: Border.all(color: AppColors.hairlineStrong),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text('ESC', style: AppTextStyles.monoSmall.copyWith(fontSize: 8.5)),
                              ),
                            ],
                          ),
                        ),
                        const Divider(height: 1),
                        if (results.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 34),
                            child: Column(
                              children: [
                                const Icon(LucideIcons.search, size: 18, color: AppColors.textDisabled),
                                const SizedBox(height: 10),
                                Text('No results for "$_query"', style: AppTextStyles.small.copyWith(fontSize: 12)),
                              ],
                            ),
                          )
                        else
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 372),
                            child: ListView.builder(
                              shrinkWrap: true,
                              padding: const EdgeInsets.fromLTRB(6, 6, 6, 8),
                              itemCount: results.length,
                              itemBuilder: (context, i) {
                                final c = results[i];
                                final selected = i == _index;
                                return MouseRegion(
                                  onEnter: (_) => setState(() => _index = i),
                                  child: GestureDetector(
                                    onTap: () => _run(c),
                                    child: AnimatedContainer(
                                      duration: Motion.fast,
                                      height: 42,
                                      padding: const EdgeInsets.symmetric(horizontal: 10),
                                      decoration: BoxDecoration(
                                        color: selected ? AppColors.aurum.withValues(alpha: 0.10) : Colors.transparent,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: selected ? AppColors.aurum.withValues(alpha: 0.25) : Colors.transparent,
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(
                                            c.icon ?? LucideIcons.arrowRight,
                                            size: 14,
                                            color: selected ? AppColors.aurum : AppColors.textTertiary,
                                          ),
                                          const SizedBox(width: 11),
                                          Expanded(
                                            child: Text(
                                              c.label,
                                              style: AppTextStyles.body.copyWith(
                                                fontSize: 12.5,
                                                color: selected ? AppColors.textPrimary : AppColors.textSecondary,
                                              ),
                                            ),
                                          ),
                                          if (c.hint != null)
                                            Text(
                                              c.hint!,
                                              style: AppTextStyles.micro.copyWith(fontSize: 10, color: AppColors.textDisabled),
                                            ),
                                          const SizedBox(width: 10),
                                          Text(
                                            c.group.toUpperCase(),
                                            style: AppTextStyles.monoSmall.copyWith(fontSize: 8, letterSpacing: 0.8),
                                          ),
                                          if (selected) ...[
                                            const SizedBox(width: 8),
                                            const Icon(LucideIcons.arrowRight, size: 12, color: AppColors.aurum),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        const Divider(height: 1),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                          child: Row(
                            children: [
                              _key('↑'), _key('↓'),
                              const SizedBox(width: 6),
                              Text('navigate', style: AppTextStyles.micro.copyWith(fontSize: 9.5, color: AppColors.textDisabled)),
                              const SizedBox(width: 12),
                              _key('ENTER'),
                              const SizedBox(width: 6),
                              Text('open', style: AppTextStyles.micro.copyWith(fontSize: 9.5, color: AppColors.textDisabled)),
                              const Spacer(),
                              Text(
                                '${results.length} results',
                                style: AppTextStyles.monoSmall.copyWith(fontSize: 8.5, color: AppColors.textDisabled),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );

    return Positioned.fill(
      child: content
          .animate()
          .fadeIn(duration: const Duration(milliseconds: 170), curve: Motion.out)
          .scale(
            begin: const Offset(0.97, 0.97),
            end: const Offset(1, 1),
            duration: const Duration(milliseconds: 340),
            curve: Motion.out,
          ),
    );
  }

  Widget _key(String label) => Container(
        margin: const EdgeInsets.only(right: 4),
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        decoration: BoxDecoration(
          border: Border.all(color: AppColors.hairlineStrong),
          borderRadius: BorderRadius.circular(3),
        ),
        child: Text(label, style: AppTextStyles.monoSmall.copyWith(fontSize: 8.5, color: AppColors.textTertiary)),
      );
}
