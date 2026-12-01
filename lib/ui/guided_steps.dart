import 'package:flutter/material.dart';

import 'kit.dart';

/// One question in a [GuidedSteps] flow.
class GuidedStep {
  /// Stable id (keys, and to keep the open step across rebuilds).
  final String id;
  final String title;

  /// The answer in a few words, shown when the step is collapsed; null
  /// while unanswered.
  final String? summary;

  /// Can be skipped (e.g. "Caught by"); shows a Skip link.
  final bool optional;

  /// What an optional step says once skipped.
  final String skippedSummary;

  /// The choices, shown while the step is open.
  final WidgetBuilder builder;

  const GuidedStep({
    required this.id,
    required this.title,
    required this.summary,
    required this.builder,
    this.optional = false,
    this.skippedSummary = 'Skipped',
  });
}

/// Questions answered one at a time, like an accordion: the first
/// unanswered step opens by itself; answering collapses it to a one-line
/// summary and opens the next; any summary can be tapped to change it.
/// Pass only the steps that apply right now; [GuidedSteps.complete] says
/// whether every required one is answered.
class GuidedSteps extends StatefulWidget {
  final List<GuidedStep> steps;
  const GuidedSteps({super.key, required this.steps});

  /// Every non-optional step has an answer.
  static bool complete(List<GuidedStep> steps) =>
      steps.every((s) => s.optional || s.summary != null);

  @override
  State<GuidedSteps> createState() => _GuidedStepsState();
}

class _GuidedStepsState extends State<GuidedSteps> {
  String? _open;
  final _skipped = <String>{};
  final _keys = <String, GlobalKey>{};

  bool _answered(GuidedStep s) => s.summary != null || _skipped.contains(s.id);

  /// The first unanswered step after [afterId] (or from the start).
  String? _nextOpen({String? afterId}) {
    final steps = widget.steps;
    var start = 0;
    if (afterId != null) {
      final i = steps.indexWhere((s) => s.id == afterId);
      if (i >= 0) start = i + 1;
    }
    for (var i = start; i < steps.length; i++) {
      if (!_answered(steps[i])) return steps[i].id;
    }
    // Wrap round to anything earlier still unanswered.
    for (var i = 0; i < start && i < steps.length; i++) {
      if (!_answered(steps[i])) return steps[i].id;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _open = _nextOpen();
  }

  @override
  void didUpdateWidget(GuidedSteps old) {
    super.didUpdateWidget(old);
    final open = _open;
    final now = widget.steps.where((s) => s.id == open).firstOrNull;
    if (open == null) {
      // Everything was answered; a newly shown step may need an answer.
      _setOpen(_nextOpen());
      return;
    }
    if (now == null) {
      // The open step no longer applies.
      _setOpen(_nextOpen());
      return;
    }
    final before = old.steps.where((s) => s.id == open).firstOrNull;
    if (now.summary != null && now.summary != before?.summary) {
      // Just answered (or changed): on to the next question.
      _skipped.remove(open);
      _setOpen(_nextOpen(afterId: open));
    }
  }

  Offset? _down;

  void _afterTap(String id) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _open != id) return;
      final now = widget.steps.where((s) => s.id == id).firstOrNull;
      if (now?.summary != null) {
        setState(() => _setOpen(_nextOpen(afterId: id)));
      }
    });
  }

  void _setOpen(String? id) {
    _open = id;
    if (id == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _keys[id]?.currentContext;
      if (ctx != null && ctx.mounted) {
        Scrollable.ensureVisible(
          ctx,
          duration: reduceMotion(ctx)
              ? Duration.zero
              : const Duration(milliseconds: 250),
          alignment: 0.05,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, s) in widget.steps.indexed)
          Container(
            key: _keys.putIfAbsent(s.id, GlobalKey.new),
            margin: const EdgeInsets.only(bottom: 6),
            decoration: ShapeDecoration(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(
                  color: s.id == _open
                      ? scheme.primary.withValues(alpha: .6)
                      : scheme.outlineVariant.withValues(alpha: .5),
                ),
              ),
              color: s.id == _open
                  ? scheme.surfaceContainerHigh
                  : scheme.surfaceContainerLow,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Header(
                  key: ValueKey('step-${s.id}'),
                  number: i + 1,
                  step: s,
                  open: s.id == _open,
                  answered: _answered(s),
                  skipped: _skipped.contains(s.id) && s.summary == null,
                  onTap: () => setState(
                    () => _setOpen(s.id == _open ? _nextOpen() : s.id),
                  ),
                ),
                AnimatedSize(
                  duration: reduceMotion(context)
                      ? const Duration(milliseconds: 1)
                      : const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: s.id != _open
                      ? const SizedBox(width: double.infinity)
                      : Padding(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Picking the same answer again (e.g. after
                              // reopening a step) still moves on.
                              Listener(
                                onPointerDown: (e) => _down = e.position,
                                onPointerUp: (e) {
                                  // A tap, not a scroll.
                                  final d = _down;
                                  if (d != null &&
                                      (e.position - d).distance < 18) {
                                    _afterTap(s.id);
                                  }
                                },
                                child: Builder(builder: s.builder),
                              ),
                              if (s.optional)
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton(
                                    key: ValueKey('skip-${s.id}'),
                                    onPressed: () => setState(() {
                                      _skipped.add(s.id);
                                      _setOpen(_nextOpen(afterId: s.id));
                                    }),
                                    child: Text('Skip', style: text.labelLarge),
                                  ),
                                ),
                            ],
                          ),
                        ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  final int number;
  final GuidedStep step;
  final bool open;
  final bool answered;
  final bool skipped;
  final VoidCallback onTap;
  const _Header({
    super.key,
    required this.number,
    required this.step,
    required this.open,
    required this.answered,
    required this.skipped,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final summary = skipped ? step.skippedSummary : step.summary;
    return Semantics(
      button: true,
      expanded: open,
      label:
          '${step.title}${summary == null ? (step.optional ? ', optional' : ', needs an answer') : ': $summary'}',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
          child: Row(
            children: [
              CircleAvatar(
                radius: 11,
                backgroundColor: answered && !open
                    ? scheme.primary
                    : scheme.surfaceContainerHighest,
                child: answered && !open
                    ? Icon(Icons.check, size: 14, color: scheme.onPrimary)
                    : Text(
                        '$number',
                        style: text.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
              ),
              const SizedBox(width: 10),
              Text(
                step.title,
                style: open
                    ? text.titleSmall
                    : text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
              if (step.optional && summary == null) ...[
                const SizedBox(width: 6),
                Text(
                  'optional',
                  style: text.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(width: 8),
              Expanded(
                child: !open && summary != null
                    ? Text(
                        summary,
                        textAlign: TextAlign.end,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleSmall,
                      )
                    : const SizedBox.shrink(),
              ),
              Icon(
                open ? Icons.expand_less : Icons.expand_more,
                size: 20,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
