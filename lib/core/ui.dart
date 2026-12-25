import 'dart:async';
import 'dart:math' show max;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import 'session.dart';
import 'theme.dart';

export 'theme.dart';

/// A tube cap: the app's one recurring mark. Colour says what kind of thing
/// this is; it never carries meaning alone, a label is always beside it.
class CapMark extends StatelessWidget {
  const CapMark(this.color, {super.key, this.height = 36});
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 10,
        height: height,
        child: Column(children: [
          Container(
            height: height * .42,
            decoration: BoxDecoration(color: color, borderRadius: const BorderRadius.all(Radius.circular(3))),
          ),
          Expanded(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 1.5),
              decoration: BoxDecoration(
                color: color.withValues(alpha: context.isDark ? .34 : .2),
                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(4)),
              ),
            ),
          ),
        ]),
      );
}

class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.onTap, this.color});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final dc = context.dc;
    return Material(
      color: color ?? dc.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: color == null ? dc.line : Colors.transparent),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
    );
  }
}

/// Rows inside one panel, separated by hairlines.
class RowGroup extends StatelessWidget {
  const RowGroup({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Panel(
        padding: EdgeInsets.zero,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (i, c) in children.indexed) ...[
            if (i > 0) const Divider(indent: 16),
            c,
          ],
        ]),
      );
}

class RowItem extends StatelessWidget {
  const RowItem({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.titleStyle,
    this.maxSubtitleLines = 2,
  });
  final String title;
  final String? subtitle;
  final Widget? leading, trailing;
  final VoidCallback? onTap, onLongPress;
  final TextStyle? titleStyle;
  final int maxSubtitleLines;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(children: [
              if (leading != null) ...[leading!, const SizedBox(width: 14)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(title, style: titleStyle ?? context.t.bodyStrong, maxLines: 2, overflow: TextOverflow.ellipsis),
                    if (subtitle != null && subtitle!.isNotEmpty)
                      Text(subtitle!, style: context.t.small, maxLines: maxSubtitleLines, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 10), trailing!],
            ]),
          ),
        ),
      );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.action, this.onAction, this.top = 26});
  final String text;
  final String? action;
  final VoidCallback? onAction;
  final double top;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(top: top, bottom: 8, left: 2),
        child: Row(children: [
          Expanded(child: Semantics(header: true, child: Text(text, style: context.t.heading))),
          if (action != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 36),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                textStyle: context.t.smallStrong,
              ),
              child: Text(action!),
            ),
        ]),
      );
}

class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.color, this.icon});
  final String text;
  final Color? color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.dc.ink2;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: c.withValues(alpha: context.isDark ? .2 : .1), borderRadius: BorderRadius.circular(7)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, size: 14, color: c), const SizedBox(width: 4)],
        Flexible(child: Text(text, style: context.t.micro.copyWith(color: c), overflow: TextOverflow.ellipsis)),
      ]),
    );
  }
}

/// Says what will be here and offers the action that puts it there.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, required this.body, this.action, this.onAction});
  final IconData icon;
  final String title, body;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 36),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 34, color: context.dc.primary),
          const SizedBox(height: 14),
          Text(title, style: context.t.heading, textAlign: TextAlign.center),
          const SizedBox(height: 6),
          Text(body, style: context.t.small, textAlign: TextAlign.center),
          if (action != null) ...[
            const SizedBox(height: 18),
            OutlinedButton(onPressed: onAction, child: Text(action!)),
          ],
        ]),
      );
}

Color severityColor(BuildContext context, Severity s) => switch (s) {
      Severity.stable => context.dc.ok,
      Severity.watcher => context.dc.warn,
      Severity.unstable => context.dc.danger,
    };

class PatientBadge extends StatelessWidget {
  const PatientBadge(this.patient, {super.key, this.size = 42});
  final Patient patient;
  final double size;

  @override
  Widget build(BuildContext context) {
    final active = patient.status == PatientStatus.inpatient;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(clipBehavior: Clip.none, children: [
        Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(color: context.dc.tint, borderRadius: BorderRadius.circular(size * .3)),
          child: Text(patient.initials, style: context.t.smallStrong.copyWith(color: context.dc.primary, fontSize: size * .34)),
        ),
        if (active && patient.severity != Severity.stable)
          Positioned(
            right: -3,
            top: -3,
            child: Container(
              width: 13,
              height: 13,
              decoration: BoxDecoration(
                color: severityColor(context, patient.severity),
                shape: BoxShape.circle,
                border: Border.all(color: context.dc.surface, width: 2),
              ),
            ),
          ),
      ]),
    );
  }
}

/// Page body with consistent gutters, capped width on tablets.
class PageList extends StatelessWidget {
  const PageList({super.key, required this.children, this.bottom = 40, this.top = 4, this.controller});
  final List<Widget> children;
  final double bottom, top;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final side = c.maxWidth > 760 ? (c.maxWidth - 720) / 2 : 16.0;
        return ListView(
          controller: controller,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(side, top, side, bottom + MediaQuery.paddingOf(context).bottom),
          children: children,
        );
      });
}

/// Single-choice chips.
class Choice<T> extends StatelessWidget {
  const Choice({super.key, required this.options, required this.value, required this.onChanged, this.scroll = false});
  final Map<T, String> options;
  final T? value;
  final ValueChanged<T> onChanged;
  final bool scroll;

  @override
  Widget build(BuildContext context) {
    final chips = [
      for (final e in options.entries)
        ChoiceChip(
          label: Text(e.value),
          labelStyle: context.t.smallStrong.copyWith(color: e.key == value ? context.dc.onPrimary : context.dc.ink),
          selected: e.key == value,
          onSelected: (_) {
            HapticFeedback.selectionClick();
            onChanged(e.key);
          },
        ),
    ];
    if (!scroll) return Wrap(spacing: 8, runSpacing: 2, children: chips);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(children: [for (final c in chips) Padding(padding: const EdgeInsets.only(right: 8), child: c)]),
    );
  }
}

Future<T?> push<T>(BuildContext context, Widget page, {bool dialog = false}) =>
    Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => page, fullscreenDialog: dialog));

Future<T?> showDcSheet<T>(BuildContext context, {required String title, required List<Widget> children}) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .86),
          child: ListView(
            shrinkWrap: true,
            padding: EdgeInsets.fromLTRB(18, 0, 18, 24 + MediaQuery.paddingOf(context).bottom),
            children: [Text(title, style: context.t.title), const SizedBox(height: 14), ...children],
          ),
        ),
      ),
    );

OverlayEntry? _toast;

/// A short message. It sits above everything, because a sheet or dialog covers
/// the page's own snack bars and the message would be lost behind it.
void toast(BuildContext context, String message, {String? action, VoidCallback? onAction}) {
  final overlay = Navigator.maybeOf(context, rootNavigator: true)?.overlay;
  if (overlay == null) return;
  if (_toast?.mounted ?? false) _toast!.remove();
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _Toast(
      message: message,
      action: action,
      onAction: onAction,
      onDone: () {
        if (entry.mounted) entry.remove();
        if (identical(_toast, entry)) _toast = null;
      },
    ),
  );
  overlay.insert(_toast = entry);
}

class _Toast extends StatefulWidget {
  const _Toast({required this.message, required this.onDone, this.action, this.onAction});
  final String message;
  final String? action;
  final VoidCallback? onAction;
  final VoidCallback onDone;

  @override
  State<_Toast> createState() => _ToastState();
}

class _ToastState extends State<_Toast> with SingleTickerProviderStateMixin {
  late final _in = AnimationController(vsync: this, duration: const Duration(milliseconds: 180))..forward();

  // Long enough to read: longer messages, and ones with a button, stay longer.
  late final _timer = Timer(Duration(milliseconds: (2200 + widget.message.length * 45).clamp(3000, 8000) + (widget.action == null ? 0 : 2000)), () async {
    await _in.reverse();
    widget.onDone();
  });

  @override
  void initState() {
    super.initState();
    _timer;
  }

  @override
  void dispose() {
    _timer.cancel();
    _in.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final m = MediaQuery.of(context), dc = context.dc;
    return Positioned(
      left: 16,
      right: 16,
      // Clear of the tab bar, the main button on a page, and the keyboard.
      bottom: 88 + max(m.viewInsets.bottom, m.viewPadding.bottom),
      child: FadeTransition(
        opacity: _in,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Semantics(
              liveRegion: true,
              container: true,
              child: Material(
                color: dc.ink,
                elevation: 6,
                borderRadius: BorderRadius.circular(14),
                child: Padding(
                  padding: const EdgeInsets.only(left: 18, right: 8),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 52),
                    child: Row(children: [
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          child: Text(widget.message, style: context.t.body.copyWith(color: dc.bg)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (widget.action != null)
                        TextButton(
                          style: TextButton.styleFrom(foregroundColor: Theme.of(context).snackBarTheme.actionTextColor),
                          onPressed: () {
                            widget.onAction!();
                            widget.onDone();
                          },
                          child: Text(widget.action!),
                        ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<bool> confirm(BuildContext context,
    {required String title, required String body, required String action, bool danger = true}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          style: danger ? TextButton.styleFrom(foregroundColor: context.dc.danger) : null,
          child: Text(action),
        ),
      ],
    ),
  );
  return r ?? false;
}

Future<void> copyText(BuildContext context, String text, {String message = 'Copied'}) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) toast(context, message);
}

/// Returns the chosen patient id, `''` for "no patient", or null if dismissed.
Future<String?> pickPatient(BuildContext context, {bool allowNone = true}) {
  final db = context.db;
  final all = [
    for (final r in db.all("SELECT * FROM patients ORDER BY status = 'discharged', name COLLATE NOCASE")) Patient(r)
  ];
  var q = '';
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => StatefulBuilder(builder: (context, setState) {
      final hits = all.where((p) => '${p.name} ${p.mrn ?? ''} ${p.place}'.toLowerCase().contains(q)).toList();
      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .7,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: TextField(
                decoration: const InputDecoration(hintText: 'Name, record number or ward', prefixIcon: Icon(Icons.search)),
                onChanged: (v) => setState(() => q = v.toLowerCase()),
              ),
            ),
            Expanded(
              child: ListView(children: [
                if (allowNone && q.isEmpty)
                  RowItem(
                    title: 'No patient',
                    subtitle: 'Keep it unassigned for now',
                    leading: const SizedBox(width: 42, child: Icon(Icons.person_off_outlined)),
                    onTap: () => Navigator.pop(context, ''),
                  ),
                for (final p in hits)
                  RowItem(
                    title: p.name,
                    subtitle: [p.ageSex, p.place, p.mrn].where((s) => s != null && s.isNotEmpty).join(' · '),
                    leading: PatientBadge(p),
                    onTap: () => Navigator.pop(context, p.id),
                  ),
                if (q.trim().isNotEmpty)
                  RowItem(
                    title: 'Add “${q.trim()}” as a new patient',
                    leading: SizedBox(width: 42, child: Icon(Icons.person_add_alt, color: context.dc.primary)),
                    onTap: () {
                      final name = q.trim().split(' ').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1)).join(' ');
                      Navigator.pop(context, db.put('patients', {'name': name}));
                    },
                  ),
              ]),
            ),
          ]),
        ),
      );
    }),
  );
}

/// Tappable field showing which patient something belongs to.
class PatientField extends StatelessWidget {
  const PatientField({super.key, required this.patientId, required this.onChanged});
  final String? patientId;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final row = context.db.byId('patients', patientId);
    final p = row == null ? null : Patient(row);
    return Panel(
      padding: EdgeInsets.zero,
      onTap: () async {
        final r = await pickPatient(context);
        if (r != null) onChanged(r.isEmpty ? null : r);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(children: [
          if (p != null) PatientBadge(p, size: 34) else Icon(Icons.person_search_outlined, color: context.dc.ink2),
          const SizedBox(width: 12),
          Expanded(
            child: Text(p?.name ?? 'Assign to a patient',
                style: p == null ? context.t.body.copyWith(color: context.dc.ink2) : context.t.bodyStrong),
          ),
          Icon(Icons.expand_more, color: context.dc.ink2),
        ]),
      ),
    );
  }
}
